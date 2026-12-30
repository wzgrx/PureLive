part of 'translation_session_controller.dart';

final class _SpeechReconnect {
  int failures = 0;
  int startedUs = 0;
  Timer? timer;
}

final _speechReconnects = Expando<_SpeechReconnect>();

/// Speech capture startup, serial audio dispatch, event stabilization,
/// direct speech translation correlation, and synchronous teardown.
extension _SessionSpeechInternal on TranslationSessionController {
  _SpeechReconnect get _reconnect => _speechReconnects[this] ??= _SpeechReconnect();

  Future<void> _startSpeechPipeline() async {
    if (_reconnect.timer != null) return;
    if (_disposed || !_prefs.enabled || _speechSession != null || _audioSub != null || _openingSpeech) {
      return;
    }
    final provider = _compatibleSpeechProvider;
    final source = _audioSource;
    if (provider == null || source == null) return;

    final plan = _negotiateSpeechPlan(source: source, provider: provider);
    if (plan == null) {
      _emitSnapshot(
        _computeSnapshot(
          overrideState: TranslationRuntimeState.unavailable,
          overrideReason: TranslationStateReason.noAudioSource,
          overrideMessage: '当前音源格式与语音识别引擎不兼容',
        ),
      );
      return;
    }

    OfflineThreadPermit? offlineAsrToken;
    var offlineThreads = OfflineGuardrailSpec.maxSharedThreads;
    if (_prefs.mode == TranslationMode.localOffline) {
      offlineAsrToken = offlineExecutionBudget.acquirePermit('$_playerId:offline_asr');
      if (offlineAsrToken == null) {
        _offlineAsrWaitingForBudget = true;
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.degraded,
            overrideReason: TranslationStateReason.thermalOrRtf,
            overrideMessage: '离线共享线程预算已满',
          ),
        );
        return;
      }
      _offlineAsrWaitingForBudget = false;
      offlineThreads = offlineAsrToken.threads;
      _ownedOfflinePermits.add(offlineAsrToken);
    }

    _openingSpeech = true;
    final startupGen = ++_speechStartupGen;
    final epoch = timeline.epoch;
    final capturedLease = _leaseResolver.activeLease;
    final capturedRoom = _roomKey;
    final openCancelToken = TranslationCancelToken();
    _pendingSpeechOpenCancelToken = openCancelToken;
    final effectiveSpeechCaps = provider.capabilities.forMode(plan.mode);

    MediaResourcePermit? permit;
    SpeechSession? openedSession;
    StreamSubscription<SpeechEvent>? localSpeechSub;
    StreamSubscription<AudioEvent>? localAudioSub;
    SerialAudioSender? localSender;
    var installed = false;
    var abortedByStaleTransition = false;

    try {
      permit = resourceArbiter.acquire(
        kind: MediaResourceKind.liveSpeechTranslation,
        ownerId: '$_playerId:$capturedRoom:g$startupGen',
        onPreempt: (_) {
          if (_disposed || startupGen != _speechStartupGen) {
            openCancelToken.cancel();
            return;
          }
          _speechStartupGen++;
          unawaited(_teardownSpeechPipeline());
          _emitSnapshot(
            _computeSnapshot(
              overrideState: TranslationRuntimeState.degraded,
              overrideReason: TranslationStateReason.recordPreempted,
            ),
          );
        },
      );
      if (permit == null) {
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.degraded,
            overrideReason: TranslationStateReason.recordPreempted,
          ),
        );
        return;
      }

      openedSession = await provider.open(
        SpeechRequest(
          epoch: epoch,
          mode: plan.mode,
          format: plan.format,
          sourceLanguage: _prefs.sourceLanguage,
          effectiveAsrLanguage: _effectiveAsrLanguage,
          targetLanguage: _prefs.targetLanguage,
          glossary: _resolveCurrentGlossary(),
          silenceGateLevel: _prefs.silenceGateLevel,
          maxThreads: offlineThreads,
          cancelToken: openCancelToken,
        ),
      );

      final latestSnapshot = _computeSnapshot();
      final leaseStillValid =
          !_multiViewMode ||
          (_leaseResolver.activeLease != null &&
              _leaseResolver.activeLease == capturedLease &&
              _leaseMatchesCurrentRoom(_leaseResolver.activeLease!));

      final stillValid =
          !_disposed &&
          !openCancelToken.isCancelled &&
          startupGen == _speechStartupGen &&
          permit.isActive &&
          _prefs.enabled &&
          !_isSuspended() &&
          latestSnapshot.authorization.effectiveSpeech &&
          timeline.isCurrentEpoch(epoch) &&
          (timeline.isLiveEdge || _isAudioSourceEligibleOffLiveEdge()) &&
          _roomKey == capturedRoom &&
          identical(_speechProvider, provider) &&
          identical(_audioSource, source) &&
          provider.mode == _prefs.mode &&
          leaseStillValid &&
          _isBudgetGranted();

      if (!stillValid) {
        abortedByStaleTransition = !_disposed && _prefs.enabled;
        return;
      }

      final sessionGen = ++_speechSessionGen;
      final activeSession = openedSession;
      final activePermit = permit;
      localSender = SerialAudioSender(
        session: activeSession,
        onFrameDispatched: (f) => _activeSpeechUnbilledAudioUs += f.durationUs,
        onDropGap: (_) {
          _silenceGate.reset();
          stabilizer.reset();
          unawaited(localSender?.enqueueReset());
        },
        onError: (_) {
          if (!_disposed && startupGen == _speechStartupGen) {
            unawaited(_teardownSpeechPipeline());
          }
        },
        onBackpressureChanged: (paused) {
          if (_disposed || startupGen != _speechStartupGen) return;
          if (paused) {
            _audioSub?.pause();
          } else {
            _audioSub?.resume();
          }
        },
      );

      localSpeechSub = activeSession.events.listen(
        (ev) => unawaited(
          _handleSpeechEvent(
            ev,
            epoch: epoch,
            sessionGen: sessionGen,
            startupGen: startupGen,
            speechMode: plan.mode,
            caps: effectiveSpeechCaps,
          ),
        ),
        onError: (Object _) {
          if (!_disposed && startupGen == _speechStartupGen) {
            unawaited(_teardownSpeechPipeline());
            _emitSnapshot(
              _computeSnapshot(
                overrideState: TranslationRuntimeState.failed,
                overrideReason: TranslationStateReason.networkError,
              ),
            );
          }
        },
        onDone: () {
          if (_gracefulIdleCompleter != null && !_gracefulIdleCompleter!.isCompleted) {
            _gracefulIdleCompleter!.complete();
          }
          if (!_disposed && startupGen == _speechStartupGen) {
            unawaited(_teardownSpeechPipeline());
          }
        },
      );

      final senderRef = localSender;
      localAudioSub = source
          .open(AudioRequest(epoch: epoch, preferredFormat: plan.format, roomId: capturedRoom))
          .listen(
            (ev) => _handleAudioEvent(
              ev,
              epoch: epoch,
              startupGen: startupGen,
              expectedFormat: plan.format,
              caps: effectiveSpeechCaps,
              sender: senderRef,
            ),
            onError: (Object _) {
              if (!_disposed && startupGen == _speechStartupGen) {
                unawaited(_teardownSpeechPipeline());
                _emitSnapshot(
                  _computeSnapshot(
                    overrideState: TranslationRuntimeState.unavailable,
                    overrideReason: TranslationStateReason.noAudioSource,
                  ),
                );
              }
            },
            onDone: () {
              if (!_disposed && startupGen == _speechStartupGen) {
                unawaited(_gracefulFinishSpeech(startupGen, senderRef));
              }
            },
          );

      _speechPermit = activePermit;
      _speechSession = activeSession;
      _audioSender = localSender;
      _speechSub = localSpeechSub;
      _audioSub = localAudioSub;
      _offlineAsrPermit = offlineAsrToken;
      _negotiatedAudioFormat = plan.format;
      _activeSpeechMode = plan.mode;
      _activeSpeechBillingMode = provider.mode;
      _activeSpeechCentsPerMinute = provider is CostEstimatingSpeechProvider ? provider.estimatedCentsPerMinute : 0.6;
      _activeSpeechReservedCents = 0;
      _activeSpeechUnbilledAudioUs = 0;
      _activeSpeechCancelToken = openCancelToken;
      if (identical(_pendingSpeechOpenCancelToken, openCancelToken)) {
        _pendingSpeechOpenCancelToken = null;
      }
      _reconnect.startedUs = _monotonicClockUs();
      installed = true;
    } on TranslationError catch (e) {
      if (!_disposed && startupGen == _speechStartupGen) {
        final reason = e.kind == TranslationErrorKind.authentication
            ? TranslationStateReason.authFailed
            : e.kind == TranslationErrorKind.modelUnavailable
            ? TranslationStateReason.modelLoadFailed
            : TranslationStateReason.networkError;
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.failed,
            overrideReason: reason,
            overrideMessage: e.message,
          ),
        );
      }
    } on Object {
      if (!_disposed && startupGen == _speechStartupGen) {
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.failed,
            overrideReason: TranslationStateReason.networkError,
          ),
        );
      }
    } finally {
      _openingSpeech = false;
      if (identical(_pendingSpeechOpenCancelToken, openCancelToken)) {
        _pendingSpeechOpenCancelToken = null;
      }
      if (!installed) {
        localSender?.close();
        if (localAudioSub != null) unawaited(localAudioSub.cancel().catchError((Object _) {}));
        if (localSpeechSub != null) unawaited(localSpeechSub.cancel().catchError((Object _) {}));
        if (openedSession != null) unawaited(openedSession.cancel().catchError((Object _) {}));
        resourceArbiter.release(permit);
        if (offlineAsrToken != null) {
          _ownedOfflinePermits.remove(offlineAsrToken);
          offlineAsrToken.release();
        }
        if (abortedByStaleTransition) unawaited(_requestReconcile());
      }
    }
  }

  Future<void> _gracefulFinishSpeech(int startupGen, SerialAudioSender sender) async {
    if (_gracefulFinishingStartupGen == startupGen) return;
    _gracefulFinishingStartupGen = startupGen;
    final idleCompleter = Completer<void>();
    _gracefulIdleCompleter = idleCompleter;
    try {
      await sender.enqueueFinishInput().timeout(const Duration(seconds: 8));
      await idleCompleter.future.timeout(const Duration(milliseconds: 500));
    } on TimeoutException {
      if (!_disposed && startupGen == _speechStartupGen) {
        _emitSnapshot(_computeSnapshot(overrideMessage: '尾音排空超时，已结束当前语音片段'));
      }
    } on Object {
      // Session closed; proceed to teardown.
    } finally {
      if (identical(_gracefulIdleCompleter, idleCompleter)) _gracefulIdleCompleter = null;
      if (_gracefulFinishingStartupGen == startupGen) _gracefulFinishingStartupGen = null;
    }
    if (!_disposed && startupGen == _speechStartupGen) {
      await _teardownSpeechPipeline();
    }
  }

  void _handleAudioEvent(
    AudioEvent event, {
    required TranslationEpoch epoch,
    required int startupGen,
    required AudioFormat expectedFormat,
    required SpeechCapabilities caps,
    required SerialAudioSender sender,
  }) {
    if (_disposed ||
        startupGen != _speechStartupGen ||
        !timeline.isCurrentEpoch(epoch) ||
        !_prefs.enabled ||
        _isSuspended()) {
      return;
    }

    switch (event) {
      case AudioAnchorEvent():
        if (timeline.isCurrentEpoch(event.anchor.epoch)) {
          timeline.establishSourceAnchor(
            sourceTimeUs: event.anchor.sourceTimeUs,
            mediaTimeUs: event.anchor.mediaTimeUs,
            monotonicTimeUs: event.anchor.monotonicTimeUs,
          );
        }
      case AudioGap():
        _silenceGate.reset();
        stabilizer.reset();
        unawaited(sender.enqueueReset());
        final isUnsupportedOrEmptyGap =
            event.reason.startsWith('unsupported_') ||
            event.reason == 'missing_aac_config' ||
            event.reason == 'no_audio_track_in_ts' ||
            event.reason == 'no_adts_frames_in_ts' ||
            event.reason == 'invalid_adts_stream' ||
            event.reason == 'empty_segment';
        if (isUnsupportedOrEmptyGap) {
          final wasBelow = _consecutiveUnsupportedAudioGaps < 3;
          _consecutiveUnsupportedAudioGaps += event.droppedFrames > 0 ? event.droppedFrames : 1;
          _unsupportedAudioReason = event.reason;
          if (wasBelow && _consecutiveUnsupportedAudioGaps >= 3) {
            _emitSnapshot(_computeSnapshot());
          }
        }
      case AudioSourceEnded():
        if (!event.unexpected) {
          unawaited(_gracefulFinishSpeech(startupGen, sender));
        } else {
          unawaited(_teardownSpeechPipeline());
          _emitSnapshot(
            _computeSnapshot(
              overrideState: TranslationRuntimeState.unavailable,
              overrideReason: TranslationStateReason.noAudioSource,
            ),
          );
        }
      case AudioFrameEvent():
        final frame = event.frame;
        if (!timeline.isCurrentEpoch(frame.epoch)) return;
        if (_consecutiveUnsupportedAudioGaps > 0) {
          final wasDegraded = _consecutiveUnsupportedAudioGaps >= 3;
          _consecutiveUnsupportedAudioGaps = 0;
          _unsupportedAudioReason = '';
          if (wasDegraded) _emitSnapshot(_computeSnapshot());
        }
        final activeExpected = _negotiatedAudioFormat ?? expectedFormat;
        if (frame.format != activeExpected) {
          final provider = _compatibleSpeechProvider;
          final dynamicSupported =
              provider is DynamicAudioFormatSpeechProvider && provider.supportsDynamicAudioFormat(frame.format);
          final explicitlyAccepted = caps.acceptedFormats.contains(frame.format);
          if (dynamicSupported || explicitlyAccepted) {
            _negotiatedAudioFormat = frame.format;
          } else {
            unawaited(_teardownSpeechPipeline());
            _emitSnapshot(
              _computeSnapshot(
                overrideState: TranslationRuntimeState.unavailable,
                overrideReason: TranslationStateReason.noAudioSource,
                overrideMessage:
                    '音频帧格式 (${frame.format.encoding.name} ${frame.format.sampleRate}Hz ${frame.format.channels}ch) 与当前语音会话不匹配',
              ),
            );
            return;
          }
        }
        if (timeline.anchor == null && frame.anchor != null && timeline.isCurrentEpoch(frame.anchor!.epoch)) {
          timeline.establishSourceAnchor(
            sourceTimeUs: frame.anchor!.sourceTimeUs,
            mediaTimeUs: frame.anchor!.mediaTimeUs,
            monotonicTimeUs: frame.anchor!.monotonicTimeUs,
          );
        }
        bool? externalVad;
        if (_vadEvaluator != null) {
          if (_prefs.mode == TranslationMode.localOffline) {
            final vadPermit = offlineExecutionBudget.acquirePermit('offline_vad');
            if (vadPermit != null) {
              _ownedOfflinePermits.add(vadPermit);
              try {
                externalVad = _vadEvaluator(frame);
              } finally {
                _ownedOfflinePermits.remove(vadPermit);
                vadPermit.release();
              }
            }
          } else {
            externalVad = _vadEvaluator(frame);
          }
        }
        final gate = _silenceGate.evaluateAudio(frame, capabilities: caps, externalVadSpeech: externalVad);
        switch (gate.action) {
          case AudioGateAction.forwardSpeech:
          case AudioGateAction.forwardSilenceContext:
            if (_activeSpeechBillingMode == TranslationMode.cloudByok && frame.durationUs > 0) {
              final frameCostCents = (frame.durationUs / 60000000.0) * _activeSpeechCentsPerMinute;
              final ok = budgetGuard.tryReserve(
                sessionBudgetCents: _prefs.sessionBudgetCents,
                dailyBudgetCents: _prefs.dailyBudgetCents,
                estimatedCents: frameCostCents,
              );
              if (!ok) {
                _speechStartupGen++;
                unawaited(_teardownSpeechPipeline());
                _emitSnapshot(
                  _computeSnapshot(
                    overrideState: TranslationRuntimeState.degraded,
                    overrideReason: TranslationStateReason.budgetExhausted,
                  ),
                );
                return;
              }
              _activeSpeechReservedCents += frameCostCents;
            }
            sender.enqueueFrame(frame);
          case AudioGateAction.emitEndOfSpeech:
            unawaited(sender.enqueueFinishInput());
          case AudioGateAction.dropSilence:
            break;
        }
    }
  }

  Future<void> _handleSpeechEvent(
    SpeechEvent event, {
    required TranslationEpoch epoch,
    required int sessionGen,
    required int startupGen,
    required SpeechMode speechMode,
    required SpeechCapabilities caps,
  }) async {
    if (_disposed || startupGen != _speechStartupGen) return;

    if (event is SpeechUsage) {
      final billedSec = event.billedAudioSeconds > 0 ? event.billedAudioSeconds : event.audioSeconds;
      final billedUs = (billedSec * 1000000).round();
      if (billedUs > 0) {
        _activeSpeechUnbilledAudioUs = (_activeSpeechUnbilledAudioUs - billedUs).clamp(0, _activeSpeechUnbilledAudioUs);
      }
      final expectedReserve = _activeSpeechBillingMode == TranslationMode.cloudByok && billedSec > 0
          ? (billedSec / 60.0) * _activeSpeechCentsPerMinute
          : event.estimatedCostCents;
      final settledReserve = expectedReserve > _activeSpeechReservedCents
          ? _activeSpeechReservedCents
          : expectedReserve;
      _activeSpeechReservedCents = (_activeSpeechReservedCents - settledReserve).clamp(0.0, double.infinity);
      budgetGuard.settleUsage(
        costCents: event.estimatedCostCents,
        isServerConfirmed: event.isServerConfirmed,
        reservedCents: settledReserve,
      );
      if (!_isBudgetGranted()) {
        _speechStartupGen++;
        await _teardownSpeechPipeline();
        await _requestReconcile();
      }
      return;
    }

    if (startupGen != _speechStartupGen || !timeline.isCurrentEpoch(epoch) || !_prefs.enabled || _isSuspended()) {
      return;
    }

    final now = _nowMonotonic();
    final fallbackMediaUs = timeline.currentMediaUs(now);

    switch (event) {
      case SpeechUsage():
      case SpeechEndpoint():
        break;
      case SpeechFailure():
        final transient = HttpEndpointCooldownRegistry.isReconnectableSpeechError(event.error);
        final stable = now.us - _reconnect.startedUs >= const Duration(seconds: 30).inMicroseconds;
        final failures = stable ? 1 : _reconnect.failures + 1;
        await _teardownSpeechPipeline();
        if (_disposed || _speechStartupGen != startupGen + 1 || !_prefs.enabled || _isSuspended()) return;
        if (transient) {
          _reconnect.failures = failures;
          _reconnect.timer = Timer(HttpEndpointCooldownRegistry.speechReconnectBackoff(failures), () {
            _reconnect.timer = null;
            if (!_disposed && _prefs.enabled && !_isSuspended()) {
              // Recheck authorization and leases before starting speech again.
              unawaited(_requestReconcile());
            }
          });
        }
        final reason = event.error.kind == TranslationErrorKind.authentication
            ? TranslationStateReason.authFailed
            : event.error.kind == TranslationErrorKind.quotaExceeded
            ? TranslationStateReason.budgetExhausted
            : event.error.kind == TranslationErrorKind.modelUnavailable
            ? TranslationStateReason.modelLoadFailed
            : event.error.kind == TranslationErrorKind.audioSourceLost ||
                  event.error.kind == TranslationErrorKind.unsupportedFormat
            ? TranslationStateReason.noAudioSource
            : TranslationStateReason.networkError;
        _emitSnapshot(
          _computeSnapshot(
            overrideState: transient ? TranslationRuntimeState.degraded : TranslationRuntimeState.failed,
            overrideReason: reason,
            overrideMessage: event.error.message,
          ),
        );
      case SpeechPartial():
        await _handleSpeechPartial(
          event,
          epoch: epoch,
          sessionGen: sessionGen,
          speechMode: speechMode,
          caps: caps,
          now: now,
          fallbackMediaUs: fallbackMediaUs,
        );
      case SpeechFinal():
        _reconnect.failures = 0;
        await _handleSpeechFinal(
          event,
          epoch: epoch,
          sessionGen: sessionGen,
          speechMode: speechMode,
          caps: caps,
          now: now,
          fallbackMediaUs: fallbackMediaUs,
        );
      case SpeechTranslation():
        _handleDirectSpeechTranslation(
          event,
          epoch: epoch,
          sessionGen: sessionGen,
          caps: caps,
          now: now,
          fallbackMediaUs: fallbackMediaUs,
        );
    }
  }

  Future<void> _teardownSpeechPipeline() async {
    _reconnect.timer?.cancel();
    _reconnect.timer = null;
    _reconnect.failures = 0;
    _speechStartupGen++;
    final pendingOpenToken = _pendingSpeechOpenCancelToken;
    _pendingSpeechOpenCancelToken = null;
    pendingOpenToken?.cancel();

    final activeCancelToken = _activeSpeechCancelToken;
    _activeSpeechCancelToken = null;
    activeCancelToken?.cancel();

    final audioSub = _audioSub;
    final speechSub = _speechSub;
    final session = _speechSession;
    final sender = _audioSender;
    final permit = _speechPermit;
    final asrToken = _offlineAsrPermit;
    final unbilledAudioUs = _activeSpeechUnbilledAudioUs;
    final billingMode = _activeSpeechBillingMode;
    final centsPerMinute = _activeSpeechCentsPerMinute;
    final reservedCents = _activeSpeechReservedCents;

    _audioSub = null;
    _speechSub = null;
    _speechSession = null;
    _audioSender = null;
    _speechPermit = null;
    _offlineAsrPermit = null;
    _negotiatedAudioFormat = null;
    _activeSpeechMode = null;
    _activeSpeechBillingMode = null;
    _activeSpeechCentsPerMinute = 0.6;
    _activeSpeechReservedCents = 0;
    _activeSpeechUnbilledAudioUs = 0;
    _offlineAsrWaitingForBudget = false;
    _consecutiveUnsupportedAudioGaps = 0;
    _unsupportedAudioReason = '';
    _pendingDirectSpeechSource.clear();
    _directTranslationState.clear();
    _evictedDirectTranslationIds.clear();
    _evictedDirectTranslationMaxSeq = 0;

    if (_gracefulIdleCompleter != null && !_gracefulIdleCompleter!.isCompleted) {
      _gracefulIdleCompleter!.complete();
    }
    _gracefulIdleCompleter = null;
    _gracefulFinishingStartupGen = null;

    if (billingMode == TranslationMode.cloudByok && (unbilledAudioUs > 0 || reservedCents > 0)) {
      final audioSeconds = unbilledAudioUs / 1000000.0;
      budgetGuard.settleUsage(
        costCents: (audioSeconds / 60.0) * centsPerMinute,
        isServerConfirmed: false,
        reservedCents: reservedCents,
      );
    }

    resourceArbiter.release(permit);
    if (asrToken != null) {
      _ownedOfflinePermits.remove(asrToken);
      asrToken.release();
    }
    sender?.close();

    try {
      await audioSub?.cancel();
    } on Object {
      // Best-effort cancel.
    }
    try {
      await speechSub?.cancel();
    } on Object {
      // Best-effort cancel.
    }
    try {
      await session?.cancel();
    } on Object {
      // Best-effort cancel.
    }
  }
}
