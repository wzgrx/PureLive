part of 'translation_session_controller.dart';

/// Lifecycle, endpoint configuration, preference updates, MultiView lease
/// handling, guardrail evaluation, and coalesced runtime reconciliation.
extension TranslationSessionLifecycle on TranslationSessionController {
  /// Binds providers & media adapters without tearing down live speech when only
  /// [textTranslator] or [subtitleSource] changes.
  Future<void> configureEndpoints({
    TextTranslator? textTranslator,
    SpeechProvider? speechProvider,
    String? effectiveAsrLanguage,
    bool deferReconcile = false,
    AudioSource? audioSource,
    SubtitleTrackSource? subtitleSource,
    String? playerId,
    String? textModel,
  }) async {
    final epGen = ++_endpointTransitionGen;
    final textChanged = !identical(textTranslator, _textTranslator);
    String resolved(String? hint) => hint == null || hint.isEmpty ? _prefs.sourceLanguage : hint;
    final speechChanged =
        !identical(speechProvider, _speechProvider) ||
        (speechProvider != null && resolved(effectiveAsrLanguage) != resolved(_effectiveAsrLanguage));
    final audioChanged = !identical(audioSource, _audioSource);
    final subtitleChanged = !identical(subtitleSource, _subtitleSource);
    final playerChanged = playerId != null && playerId.isNotEmpty && playerId != _playerId;

    if (textChanged) {
      _textProviderEpoch++;
      _cancelInFlightCaptionTranslations();
      _messageBatcher.suspendAndClear();
    }
    if (subtitleChanged || playerChanged) {
      _subtitleSourceEpoch++;
      _cancelInFlightSubtitleCaptionTranslations();
    }

    if (speechChanged || audioChanged || playerChanged) {
      await _teardownSpeechPipeline();
      if (_disposed || epGen != _endpointTransitionGen) return;
    }
    if (subtitleChanged || playerChanged) {
      await _teardownSubtitlePipeline(releaseRenderOwnership: true);
      if (_disposed || epGen != _endpointTransitionGen) return;
    }

    _textTranslator = textTranslator;
    _speechProvider = speechProvider;
    _effectiveAsrLanguage = effectiveAsrLanguage;
    _audioSource = audioSource;
    _subtitleSource = subtitleSource;
    if (playerId != null && playerId.isNotEmpty) _playerId = playerId;
    if (textModel != null) _activeTextModel = textModel;

    if (speechChanged || audioChanged) {
      timeline.onProviderChanged();
      _propagateSubtitleEpoch();
    } else if (subtitleChanged) {
      _propagateSubtitleEpoch();
    }
    if (!deferReconcile) await _requestReconcile();
  }

  /// Updates user preferences with synchronous OFF cancellation & per-channel chat cleanup.
  Future<void> updatePreferences(TranslationPreferences next, {bool deferReconcile = false}) async {
    final prev = _prefs;
    final wasEnabled = prev.enabled;
    final modeChanged = prev.mode != next.mode;
    final langChanged = prev.sourceLanguage != next.sourceLanguage || prev.targetLanguage != next.targetLanguage;
    final inputChanged =
        prev.inputSource != next.inputSource || prev.preferExistingSubtitles != next.preferExistingSubtitles;

    final profileChanged = prev.latencyProfile != next.latencyProfile;
    if (profileChanged) {
      _stabilizer = TranslationSessionController._createStabilizer(next.latencyProfile, _lowLatencyStabilizer);
      _resetSpeculation();
    }
    _prefs = next;
    _resolvedGlossary = null;
    _resolvedGlossaryEntries = null;
    _silenceGate.level = next.silenceGateLevel;

    if (next.contextWindowSize <= 0) {
      _contextWindow.clear();
    } else {
      while (_contextWindow.length > next.contextWindowSize) {
        _contextWindow.removeAt(0);
      }
    }

    if (prev.translateSuperChat && !next.translateSuperChat) {
      _messageBatcher.clearChannel(superChat: true);
    }
    if (prev.translateVisibleChat && !next.translateVisibleChat) {
      _messageBatcher.clearChannel(superChat: false);
    }

    if (modeChanged) {
      if (_textTranslator != null && _textTranslator!.mode != next.mode) _textTranslator = null;
      if (_speechProvider != null && _speechProvider!.mode != next.mode) _speechProvider = null;
      if (next.mode != TranslationMode.localOffline) {
        _offlineAsrWaitingForBudget = false;
        _resetOfflineGuardrailFlags();
      }
      timeline.onProviderChanged();
      _propagateSubtitleEpoch();
    } else if (langChanged) {
      subtitleNormalizer.reset();
      timeline.onProviderChanged();
      _propagateSubtitleEpoch();
    }

    if (!next.enabled) {
      _captionSyncScheduler.clear();
      _dispatchGeneration++;
      _speechStartupGen++;
      _subtitleStartupGen++;
      timeline.onProviderChanged();
      _propagateSubtitleEpoch();
      _cancelInFlightCaptionTranslations();
      _pendingSpeechOpenCancelToken?.cancel();
      _activeSpeechCancelToken?.cancel();
      _messageBatcher.suspendAndClear();
      _setActiveCaption(null);
      _emitSnapshot(_computeSnapshot());
      if (wasEnabled || _speechSession != null || _subtitleSub != null) {
        await _teardownActivePipelines(releaseRenderOwnership: true);
      }
      _emitSnapshot(_computeSnapshot());
      return;
    }

    if (prev.speechOffsetMs != next.speechOffsetMs) _captionSyncScheduler.onOffsetOrRateChanged();
    if (modeChanged || langChanged) {
      _dispatchGeneration++;
      _cancelInFlightCaptionTranslations();
      _pendingSpeechOpenCancelToken?.cancel();
      _messageBatcher.suspendAndClear();
      await _teardownSpeechPipeline();
    } else if (profileChanged && _speechProvider != null) {
      // Local Sherpa (both pure offline and hybrid cloud-text + local-ASR) reads
      // endpoint thresholds when opening the speech stream.
      await _teardownSpeechPipeline();
    }
    if (inputChanged && next.inputSource == TranslationInputSource.speechOnly) {
      await _teardownSubtitlePipeline(releaseRenderOwnership: true);
    }

    if (!deferReconcile) await _requestReconcile();
  }

  /// Room switch: synchronously detaches both pipelines and fences overlapping calls.
  Future<void> enterRoom({
    required String roomKey,
    String roomTitle = '',
    String streamerName = '',
    String category = '',
    int? inputGeneration,
  }) async {
    final previousRoom = _roomKey;
    final transitionGen = ++_roomTransitionGen;

    _dispatchGeneration++;
    _speechStartupGen++;
    _subtitleStartupGen++;
    _cancelInFlightCaptionTranslations();
    _messageBatcher.suspendAndClear();
    await _teardownActivePipelines(releaseRenderOwnership: true);

    if (_disposed || transitionGen != _roomTransitionGen) return;

    _roomKey = roomKey;
    _roomTitle = roomTitle;
    _streamerName = streamerName;
    _resolvedGlossary = null;
    _resolvedGlossaryEntries = null;
    _category = category;
    _roomInputGeneration = inputGeneration ?? (_roomInputGeneration + 1);

    timeline.onRoomChanged(monotonicTimeUs: _nowMonotonic());
    _captionSyncScheduler.clear();
    _propagateSubtitleEpoch();
    subtitleNormalizer.reset();
    stabilizer.reset();
    _silenceGate.reset();
    _contextWindow.clear();
    _consecutiveTranslationFailures = 0;
    _consecutiveUnsupportedAudioGaps = 0;
    _unsupportedAudioReason = '';
    _activeOverlayDisplaySeq = 0;
    _activeCommittedDisplaySeq = 0;
    _activeStreamingCommittedIds.clear();
    _latestSpeechUtteranceId = null;
    _latestSpeechEpoch = null;
    _latestSpeechCommitted = false;
    _hasUsableTextSubtitleTrack = false;
    _selectedSubtitleTrackId = null;
    _previewTranslations.clear();
    budgetGuard.resetSession();

    if (previousRoom.isNotEmpty && previousRoom != roomKey) {
      transcriptStore.clearRoom(previousRoom);
      messageStore.clearRoom(previousRoom);
    }
    _setActiveCaption(null);
    if (_prefs.enabled && roomKey.isNotEmpty) {
      final translator = _compatibleTextTranslator;
      if (translator is OpenAiCompatibleTextTranslator) {
        unawaited(translator.warmUp());
      }
    }
    await _requestReconcile();
  }

  /// Updates the canonical room identity in place when a platform resolves a
  /// short ID or video ID to a canonical channel/room ID after initial room
  /// entry (e.g. YouTube `videoId -> channelId`), migrating stored sidecar
  /// translations and transcripts without tearing down live ASR.
  void syncCanonicalRoomKey({required String roomKey, String? roomTitle, String? streamerName}) {
    if (_disposed || roomKey.isEmpty) return;
    final previous = _roomKey;
    if (roomTitle != null && roomTitle.isNotEmpty) _roomTitle = roomTitle;
    if (streamerName != null && streamerName.isNotEmpty && _streamerName != streamerName) {
      _streamerName = streamerName;
      _resolvedGlossary = null;
      _resolvedGlossaryEntries = null;
    }
    if (previous == roomKey) return;
    _roomKey = roomKey;
    _resolvedGlossary = null;
    _resolvedGlossaryEntries = null;
    if (previous.isNotEmpty) {
      messageStore.migrateRoom(previous, roomKey);
      transcriptStore.migrateRoom(previous, roomKey);
    }
  }

  /// Records a player tick using the session's monotonic clock.
  void updatePlaybackClock({required MediaTimeUs mediaTimeUs, double? playbackRate, bool? isLiveEdge}) {
    if (_disposed) return;
    timeline.updatePlaybackPosition(
      mediaTimeUs: mediaTimeUs,
      monotonicTimeUs: _nowMonotonic(),
      playbackRate: playbackRate,
      isLiveEdge: isLiveEdge,
    );
    _captionSyncScheduler.onPlaybackClockUpdated();
  }

  /// Requires a fresh player tick without dropping the source mapping.
  void invalidatePlaybackClock() {
    if (_disposed) return;
    timeline.invalidatePlaybackClock();
    _captionSyncScheduler.onPlaybackClockInvalidated();
  }

  /// Handles stream/line switch or upstream renewal.
  Future<void> onSourceChanged() async {
    _dispatchGeneration++;
    _speechStartupGen++;
    _cancelInFlightCaptionTranslations();
    timeline.onSourceChanged();
    _captionSyncScheduler.clear();
    _propagateSubtitleEpoch();
    subtitleNormalizer.reset();
    stabilizer.reset();
    _silenceGate.reset();
    _setActiveCaption(null);
    if (_prefs.enabled) {
      await _teardownSpeechPipeline();
      await _requestReconcile();
    }
  }

  /// Handles seek or live-rewind jump.
  Future<void> onSeek(MediaTimeUs targetMediaUs, {bool isLiveEdge = false}) async {
    _dispatchGeneration++;
    _speechStartupGen++;
    _cancelInFlightCaptionTranslations();
    timeline.onSeek(targetMediaUs, _nowMonotonic(), isLiveEdge: isLiveEdge);
    _captionSyncScheduler.clear();
    _propagateSubtitleEpoch();
    subtitleNormalizer.reset();
    stabilizer.reset();
    _silenceGate.reset();

    await _teardownSpeechPipeline();
    if (!_prefs.enabled) return;

    final canCaptureOffLiveEdge = _isAudioSourceEligibleOffLiveEdge();
    if (!isLiveEdge && !canCaptureOffLiveEdge) {
      final hit = transcriptStore.lookupAt(
        roomKey: _roomKey,
        mediaTimeUs: targetMediaUs,
        subtitleOffsetMs: _prefs.subtitleOffsetMs,
        speechOffsetMs: _prefs.speechOffsetMs,
      );
      _setActiveCaption(hit);
      _emitSnapshot(
        _computeSnapshot().copyWith(
          state: hit != null ? TranslationRuntimeState.historical : TranslationRuntimeState.active,
          reason: TranslationStateReason.none,
          message: hit == null ? '当前时间段暂无语音字幕' : '',
        ),
      );
      return;
    }

    _setActiveCaption(null);
    await _requestReconcile();
  }

  /// Handles player audio track switch.
  Future<void> onAudioTrackChanged() async {
    _speechStartupGen++;
    timeline.onAudioTrackChanged();
    _captionSyncScheduler.clear();
    _propagateSubtitleEpoch();
    stabilizer.reset();
    _silenceGate.reset();
    _setActiveCaption(null);
    if (_prefs.enabled) {
      await _teardownSpeechPipeline();
      await _requestReconcile();
    }
  }

  /// Handles playback pause/resume.
  Future<void> onPlaybackPaused({required bool paused}) async {
    _playbackPaused = paused;
    _captionSyncScheduler.setPaused(paused);
    timeline.setPaused(paused: paused, monotonicTimeUs: _nowMonotonic());
    if (!_prefs.enabled) return;
    if (paused) {
      _speechStartupGen++;
      await _teardownSpeechPipeline();
    }
    await _requestReconcile();
  }

  /// Handles playback speed changes.
  Future<void> onPlaybackRateChanged(double rate) async {
    timeline.setPlaybackRate(rate, _nowMonotonic());
    _captionSyncScheduler.onOffsetOrRateChanged();
    if (!_prefs.enabled) return;
    await _requestReconcile();
  }

  /// Circuit-breaks translation immediately when app moves to background.
  Future<void> onAppBackgrounded({required bool backgrounded}) async {
    _backgrounded = backgrounded;
    if (!_prefs.enabled) return;
    if (backgrounded) {
      _dispatchGeneration++;
      _speechStartupGen++;
      _subtitleStartupGen++;
      _cancelInFlightCaptionTranslations();
      _pendingSpeechOpenCancelToken?.cancel();
      _messageBatcher.suspendAndClear();
      await _teardownActivePipelines(releaseRenderOwnership: false);
    }
    await _requestReconcile();
  }

  /// Circuit-breaks translation immediately when device screen locks.
  Future<void> onScreenLocked({required bool locked}) async {
    _screenLocked = locked;
    if (!_prefs.enabled) return;
    if (locked) {
      _dispatchGeneration++;
      _speechStartupGen++;
      _subtitleStartupGen++;
      _cancelInFlightCaptionTranslations();
      _pendingSpeechOpenCancelToken?.cancel();
      _messageBatcher.suspendAndClear();
      await _teardownActivePipelines(releaseRenderOwnership: false);
    }
    await _requestReconcile();
  }

  /// Suspends speech when standalone window or DLNA cast has no synchronized audio.
  Future<void> onSpecialPlaybackMode({required bool noSyncAudio}) async {
    _standaloneOrCastWithoutSyncAudio = noSyncAudio;
    if (!_prefs.enabled) return;
    if (noSyncAudio) {
      _speechStartupGen++;
      await _teardownSpeechPipeline();
    }
    await _requestReconcile();
  }

  /// Updates MultiView sound/mix/muted focus and resolves single speech lease `<= 1`.
  Future<TranslationLease?> updateMultiViewState(MultiViewLeaseInput input, {bool immediate = false}) async {
    final mvGen = ++_multiViewTransitionGen;
    final enteringMultiView = !_multiViewMode;
    _multiViewMode = true;
    if (!_prefs.enabled) {
      _leaseResolver.revokeImmediate(TranslationStateReason.userDisabled);
      return null;
    }
    if (enteringMultiView && (_speechSession != null || _openingSpeech)) {
      await _teardownSpeechPipeline();
      if (_disposed || mvGen != _multiViewTransitionGen || !_prefs.enabled) return null;
    }
    final lease = _leaseResolver.update(
      input,
      audioTrackEpoch: timeline.epoch.audioTrackEpoch,
      providerEpoch: timeline.epoch.providerEpoch,
      immediate: immediate,
    );
    if (enteringMultiView && lease == null) {
      await _teardownSpeechPipeline();
      if (_disposed || mvGen != _multiViewTransitionGen) return null;
      await _requestReconcile();
    }
    return lease;
  }

  /// Exits MultiView mode and clears MultiView lease binding.
  Future<void> exitMultiViewMode() async {
    if (!_multiViewMode) return;
    _multiViewTransitionGen++;
    _multiViewMode = false;
    _leaseResolver.revokeImmediate();
    await _teardownSpeechPipeline();
    if (_prefs.enabled) await _requestReconcile();
  }

  /// Reports offline AI memory, RTF, and thermal telemetry to enforce read-only guardrails.
  ///
  /// When [inferenceDurationUs] and [audioDurationUs] are supplied, computes a sliding-window
  /// RTF over real decode work so empty zero-work chunks never reset the sustained-overload timer.
  Future<void> reportOfflineTelemetry({
    int? estimatedAiMemoryBytes,
    double? rtf,
    int? inferenceDurationUs,
    int? audioDurationUs,
    ThermalSeverity? thermalSeverity,
    bool? deviceLowMemory,
  }) async {
    if (_prefs.mode != TranslationMode.localOffline) return;

    if (estimatedAiMemoryBytes != null) _estimatedAiMemoryBytes = estimatedAiMemoryBytes;
    if (deviceLowMemory != null) _deviceLowMemory = deviceLowMemory;

    final now = _nowMonotonic();
    double? effectiveRtf;
    if (inferenceDurationUs != null && audioDurationUs != null) {
      if (inferenceDurationUs > 0 && audioDurationUs > 0) {
        _rtfWindow.addLast((timeUs: now.us, inferUs: inferenceDurationUs, audioUs: audioDurationUs));
        while (_rtfWindow.isNotEmpty &&
            now.us - _rtfWindow.first.timeUs > TranslationSessionController._rtfWindowSpanUs) {
          _rtfWindow.removeFirst();
        }
        var sumInfer = 0;
        var sumAudio = 0;
        for (final s in _rtfWindow) {
          sumInfer += s.inferUs;
          sumAudio += s.audioUs;
        }
        if (sumAudio > 0) {
          effectiveRtf = sumInfer / sumAudio;
        }
      }
    } else if (rtf != null && rtf.isFinite && rtf > 0) {
      effectiveRtf = rtf;
    }

    if (effectiveRtf != null) {
      _currentRtf = effectiveRtf;
      _lastRtfSampleAtUs = now;
      if (effectiveRtf > OfflineGuardrailSpec.maxSustainedRtf) {
        _rtfOverloadSinceUs ??= now;
        if (now.us - _rtfOverloadSinceUs!.us >= OfflineGuardrailSpec.rtfSustainWindow.inMicroseconds) {
          _previewDisabledByGuardrail = true;
        }
      } else {
        _rtfOverloadSinceUs = null;
      }
    }
    if (thermalSeverity != null) {
      _thermalSeverity = thermalSeverity;
      if (thermalSeverity == ThermalSeverity.serious || thermalSeverity == ThermalSeverity.critical) {
        _previewDisabledByGuardrail = true;
        if (thermalSeverity == ThermalSeverity.critical) {
          _localMtDisabledByGuardrail = true;
          _pendingOfflineMtQueue.clear();
        }
      }
    }

    final targetAiMem = OfflineGuardrailSpec.targetAiMemoryBytesForRam(_deviceProfile.totalRamBytes);
    final degradeAiMem = OfflineGuardrailSpec.degradeAiMemoryBytesForRam(_deviceProfile.totalRamBytes);
    if (_deviceLowMemory || _estimatedAiMemoryBytes > degradeAiMem) {
      _previewDisabledByGuardrail = true;
      _localMtDisabledByGuardrail = true;
      _pendingOfflineMtQueue.clear();
      if (_estimatedAiMemoryBytes > degradeAiMem + 100 * 1024 * 1024) {
        _localAsrDisabledByGuardrail = true;
        await _teardownSpeechPipeline();
      }
    } else if (_estimatedAiMemoryBytes > targetAiMem) {
      _previewDisabledByGuardrail = true;
    }

    if (_prefs.enabled) await _requestReconcile();
  }

  /// Rechecks offline guardrails with hysteresis so recovered hardware can resume cleanly.
  Future<bool> recheckOfflineGuardrails() async {
    final targetAiMem = OfflineGuardrailSpec.targetAiMemoryBytesForRam(_deviceProfile.totalRamBytes);
    final memorySafe = !_deviceLowMemory && _estimatedAiMemoryBytes <= (targetAiMem * 0.85).round();
    final now = _nowMonotonic();
    final rtfStale =
        _localAsrDisabledByGuardrail || (_lastRtfSampleAtUs != null && now.us - _lastRtfSampleAtUs!.us > 30 * 1000000);
    if (rtfStale) {
      _currentRtf = 0;
      _lastRtfSampleAtUs = null;
      _rtfOverloadSinceUs = null;
      _rtfWindow.clear();
    }
    final rtfSafe = rtfStale || _currentRtf <= OfflineGuardrailSpec.maxSustainedRtf * 0.85;
    final thermalSafe = _thermalSeverity == ThermalSeverity.nominal || _thermalSeverity == ThermalSeverity.fair;
    if (memorySafe && rtfSafe && thermalSafe) {
      _resetOfflineGuardrailFlags();
      await _requestReconcile();
      return true;
    }
    return false;
  }

  /// Computes current negotiated capabilities from preferences, hardware profile, and endpoints.
  TranslationCapabilities computeCapabilities() {
    if (!_prefs.enabled) return TranslationCapabilities.disabled;

    final isOffline = _prefs.mode == TranslationMode.localOffline;
    if (isOffline) {
      if (_deviceProfile.buildFlavor != TranslationBuildFlavor.pureLiveAi) {
        return const TranslationCapabilities(
          supportsExistingSubtitles: false,
          unavailableReason: 'PureLive Standard 不包含离线运行时，请使用云端或局域网翻译主机',
        );
      }
      final eligible = _prefs.guardrails.isHardwareEligible(
        totalRamBytes: _deviceProfile.totalRamBytes,
        isArm64: _deviceProfile.isArm64,
        hardwareVideoDecodeVerified: _deviceProfile.hardwareVideoDecodeVerified,
      );
      if (!eligible) {
        return const TranslationCapabilities(
          supportsExistingSubtitles: false,
          unavailableReason: '设备内存低于 6GB 或未满足本机离线准入条件',
        );
      }
    }

    final text = _compatibleTextTranslator;
    final speech = _compatibleSpeechProvider;
    final audio = _audioSource;

    final textCaps = text?.capabilities;
    final speechCaps = speech?.capabilities;
    final audioAvailable = audio?.capabilities.isAvailable ?? false;

    final speechPlan = (audio != null && speech != null) ? _negotiateSpeechPlan(source: audio, provider: speech) : null;
    final resolvedSpeechCaps = speechCaps == null
        ? null
        : (speechPlan != null ? speechCaps.forMode(speechPlan.mode) : speechCaps);

    final textAvailable = text != null && !(isOffline && _localMtDisabledByGuardrail);
    final speechAvailable =
        speech != null &&
        audioAvailable &&
        speechPlan != null &&
        !(isOffline && _localAsrDisabledByGuardrail) &&
        !_standaloneOrCastWithoutSyncAudio;

    final existingSubtitlesSupported = _subtitleSource != null;
    final supportsSource =
        (_prefs.inputSource != TranslationInputSource.speechOnly && existingSubtitlesSupported) ||
        (speechAvailable && (resolvedSpeechCaps?.emitsSourceText ?? false));
    final supportsTranslated = textAvailable || (speechAvailable && (resolvedSpeechCaps?.emitsTranslatedText ?? false));

    return TranslationCapabilities(
      supportsTextTranslation: textAvailable,
      supportsSpeech: speechAvailable,
      supportsSourceText: supportsSource,
      supportsTranslatedText: supportsTranslated,
      supportsExistingSubtitles: existingSubtitlesSupported,
      supportsRecordingSrt: textAvailable || speechAvailable,
      supportsNativeFinal: resolvedSpeechCaps?.supportsNativeFinal ?? false,
      supportsGlossary: textCaps?.supportsGlossary ?? false,
      supportsContextWindow: textCaps?.supportsContextWindow ?? false,
      maxInputRealtimeFactor: resolvedSpeechCaps?.maxRealtimeFactor ?? 2.0,
      unavailableReason: (audio != null && speech != null && speechPlan == null) ? '当前音源格式与语音引擎不兼容，暂不支持语音识别' : '',
    );
  }
}

extension _SessionReconcileInternal on TranslationSessionController {
  Duration _batchWindow() {
    final windows = switch (_prefs.mode) {
      TranslationMode.localOffline => (ultraLow: 0, balanced: 35, accurate: 100),
      TranslationMode.companion => (ultraLow: 45, balanced: 100, accurate: 160),
      TranslationMode.cloudByok => (ultraLow: 70, balanced: 150, accurate: 220),
    };
    return Duration(
      milliseconds: switch (_prefs.latencyProfile) {
        TranslationLatencyProfile.ultraLow => windows.ultraLow,
        TranslationLatencyProfile.balanced => windows.balanced,
        TranslationLatencyProfile.accurate => windows.accurate,
      },
    );
  }

  void _handleLeaseChanged(TranslationLease? lease, TranslationStateReason reason) {
    _speechStartupGen++;
    if (lease == null) {
      unawaited(_teardownSpeechPipeline());
      if (_activeCaption?.phase != CaptionPhase.committed) _setActiveCaption(null);
      _emitSnapshot(_computeSnapshot(overrideReason: reason != TranslationStateReason.none ? reason : null));
      return;
    }
    unawaited(() async {
      if (_speechSession != null || _audioSub != null) {
        await _teardownSpeechPipeline();
      }
      await _requestReconcile();
    }());
  }

  void _onArbiterAvailable() {
    if (_disposed || !_prefs.enabled) return;
    unawaited(_requestReconcile());
  }

  void _onOfflineBudgetAvailable() {
    if (_disposed || !_prefs.enabled) return;
    _scheduleOfflineBudgetDrain();
    if (_offlineAsrWaitingForBudget &&
        _prefs.mode == TranslationMode.localOffline &&
        _speechSession == null &&
        !_openingSpeech &&
        _roomKey.isNotEmpty &&
        _compatibleSpeechProvider != null &&
        _audioSource != null) {
      _offlineAsrWaitingForBudget = false;
      unawaited(_requestReconcile());
    }
  }

  void _resetOfflineGuardrailFlags() {
    _previewDisabledByGuardrail = false;
    _localMtDisabledByGuardrail = false;
    _localAsrDisabledByGuardrail = false;
    _currentRtf = 0;
    _lastRtfSampleAtUs = null;
    _rtfOverloadSinceUs = null;
    _rtfWindow.clear();
  }

  Future<void> _requestReconcile() async {
    if (_disposed) return;
    if (_reconciling) {
      _reconcilePending = true;
      return;
    }
    _reconciling = true;
    try {
      do {
        _reconcilePending = false;
        await _reconcileRuntimeOnce();
      } while (_reconcilePending && !_disposed);
    } finally {
      _reconciling = false;
    }
  }

  Future<void> _reconcileRuntimeOnce() async {
    if (_disposed) return;

    if (!_prefs.enabled) {
      await _teardownActivePipelines(releaseRenderOwnership: true);
      _emitSnapshot(_computeSnapshot());
      return;
    }

    if (_prefs.mode == TranslationMode.localOffline) {
      final eligible =
          _deviceProfile.buildFlavor == TranslationBuildFlavor.pureLiveAi &&
          _prefs.guardrails.isHardwareEligible(
            totalRamBytes: _deviceProfile.totalRamBytes,
            isArm64: _deviceProfile.isArm64,
            hardwareVideoDecodeVerified: _deviceProfile.hardwareVideoDecodeVerified,
          );
      if (!eligible) {
        await _teardownActivePipelines(releaseRenderOwnership: true);
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.unavailable,
            overrideReason: TranslationStateReason.hardwareUnsupported,
          ),
        );
        return;
      }
    }

    final wantExistingSubtitles =
        _roomKey.isNotEmpty &&
        _subtitleSource != null &&
        _prefs.inputSource != TranslationInputSource.speechOnly &&
        !_isSuspended();

    if (wantExistingSubtitles) {
      await _startSubtitlePipeline();
    } else {
      await _teardownSubtitlePipeline(
        releaseRenderOwnership: !_prefs.enabled || _prefs.inputSource == TranslationInputSource.speechOnly,
      );
    }
    if (_disposed) return;

    final nextSnapshot = _computeSnapshot();
    _emitSnapshot(nextSnapshot);

    final canRunSpeech =
        !_disposed &&
        _prefs.enabled &&
        _roomKey.isNotEmpty &&
        (timeline.isLiveEdge || _isAudioSourceEligibleOffLiveEdge()) &&
        !_isSuspended() &&
        nextSnapshot.authorization.effectiveSpeech &&
        !(_prefs.mode == TranslationMode.localOffline && _localAsrDisabledByGuardrail);

    if (canRunSpeech) {
      if (_speechSession != null && _audioSource != null && _compatibleSpeechProvider != null) {
        final desired = _negotiateSpeechPlan(source: _audioSource!, provider: _compatibleSpeechProvider!);
        if (desired == null || desired.mode != _activeSpeechMode || desired.format != _negotiatedAudioFormat) {
          await _teardownSpeechPipeline();
          if (_disposed || !_prefs.enabled || _isSuspended()) return;
          final postSnapshot = _computeSnapshot();
          _emitSnapshot(postSnapshot);
          final stillCanRunSpeech =
              _roomKey.isNotEmpty &&
              (timeline.isLiveEdge || _isAudioSourceEligibleOffLiveEdge()) &&
              postSnapshot.authorization.effectiveSpeech &&
              !(_prefs.mode == TranslationMode.localOffline && _localAsrDisabledByGuardrail);
          if (!stillCanRunSpeech) return;
        }
      }
      await _startSpeechPipeline();
    } else {
      await _teardownSpeechPipeline();
    }
  }

  bool _isAudioSourceEligibleOffLiveEdge() {
    final caps = _audioSource?.capabilities;
    if (caps == null || !caps.isAvailable) return false;
    return caps.kind == AudioSourceKind.localMedia || caps.supportsTimeshift;
  }

  bool _isSuspended() => _backgrounded || _screenLocked || _playbackPaused || _standaloneOrCastWithoutSyncAudio;

  bool _isPreviewDisabled() => _prefs.mode == TranslationMode.localOffline && _previewDisabledByGuardrail;

  bool _leaseMatchesCurrentRoom(TranslationLease lease) {
    if (_roomKey.isEmpty) return true;
    return lease.roomId == _roomKey && (_roomInputGeneration == 0 || lease.inputGeneration == _roomInputGeneration);
  }

  // Resolve room/streamer precedence once per preference or room change.
  List<GlossaryEntry> _resolveCurrentGlossaryEntries() => _resolvedGlossaryEntries ??= GlossaryResolver.resolveEntries(
    entries: _prefs.glossary,
    sourceLanguage: _prefs.sourceLanguage,
    targetLanguage: _prefs.targetLanguage,
    roomKey: _roomKey,
    streamerKey: _streamerName,
  );

  Map<String, String> _resolveCurrentGlossary() => _resolvedGlossary ??= Map.unmodifiable({
    for (final entry in _resolveCurrentGlossaryEntries())
      entry.sourceTerm: entry.matchMode == GlossaryMatchMode.keepOriginal ? entry.sourceTerm : entry.targetTerm,
  });

  bool _isBudgetGranted() {
    if (_prefs.mode == TranslationMode.localOffline || _prefs.mode == TranslationMode.companion) return true;
    return budgetGuard.isWithinBudget(
      sessionBudgetCents: _prefs.sessionBudgetCents,
      dailyBudgetCents: _prefs.dailyBudgetCents,
    );
  }

  TranslationRuntimeSnapshot _computeSnapshot({
    TranslationRuntimeState? overrideState,
    TranslationStateReason? overrideReason,
    String? overrideMessage,
  }) {
    final caps = computeCapabilities();
    final budgetGranted = _isBudgetGranted();
    final resourceGranted = !resourceArbiter.hasActiveRecording;
    final leaseGranted =
        !_multiViewMode ||
        (_leaseResolver.activeLease != null && _leaseMatchesCurrentRoom(_leaseResolver.activeLease!));

    final existingSubtitleSatisfies =
        _prefs.inputSource == TranslationInputSource.autoPreferExisting &&
        _prefs.preferExistingSubtitles &&
        _hasUsableTextSubtitleTrack;

    final speechWanted =
        _prefs.inputSource != TranslationInputSource.existingSubtitleOnly && !existingSubtitleSatisfies;
    final rateOk = timeline.playbackRate <= caps.maxInputRealtimeFactor;
    final suspended = _isSuspended();

    final auth = TranslationAuthorization.evaluate(
      sessionEnabled: _prefs.enabled && !suspended,
      captionEnabled: _prefs.enabled,
      scPreference: _prefs.translateSuperChat,
      chatPreference: _prefs.translateVisibleChat,
      speechRequired: speechWanted && rateOk,
      capabilities: caps,
      leaseGranted: leaseGranted,
      resourceGranted: resourceGranted,
      budgetGranted: budgetGranted,
    );

    TranslationRuntimeState state;
    TranslationStateReason reason;

    if (!_prefs.enabled) {
      state = TranslationRuntimeState.off;
      reason = TranslationStateReason.userDisabled;
    } else if (_prefs.mode == TranslationMode.localOffline &&
        (_deviceProfile.buildFlavor != TranslationBuildFlavor.pureLiveAi ||
            !_prefs.guardrails.isHardwareEligible(
              totalRamBytes: _deviceProfile.totalRamBytes,
              isArm64: _deviceProfile.isArm64,
              hardwareVideoDecodeVerified: _deviceProfile.hardwareVideoDecodeVerified,
            ))) {
      state = TranslationRuntimeState.unavailable;
      reason = TranslationStateReason.hardwareUnsupported;
    } else if (_backgrounded) {
      state = TranslationRuntimeState.suspended;
      reason = TranslationStateReason.backgrounded;
    } else if (_screenLocked) {
      state = TranslationRuntimeState.suspended;
      reason = TranslationStateReason.screenLocked;
    } else if (_playbackPaused) {
      state = TranslationRuntimeState.suspended;
      reason = TranslationStateReason.userPaused;
    } else if (_standaloneOrCastWithoutSyncAudio) {
      state = TranslationRuntimeState.suspended;
      reason = TranslationStateReason.standaloneOrCastNoAudio;
    } else if (!budgetGranted) {
      state = TranslationRuntimeState.degraded;
      reason = TranslationStateReason.budgetExhausted;
    } else if (!resourceGranted && speechWanted) {
      state = TranslationRuntimeState.degraded;
      reason = TranslationStateReason.recordPreempted;
    } else if (!rateOk && speechWanted) {
      state = TranslationRuntimeState.degraded;
      reason = TranslationStateReason.speedExceeded;
    } else if (_prefs.mode == TranslationMode.localOffline &&
        (_previewDisabledByGuardrail || _localMtDisabledByGuardrail || _localAsrDisabledByGuardrail)) {
      final targetAiMem = OfflineGuardrailSpec.targetAiMemoryBytesForRam(_deviceProfile.totalRamBytes);
      state = TranslationRuntimeState.degraded;
      reason = (_deviceLowMemory || _estimatedAiMemoryBytes > targetAiMem)
          ? TranslationStateReason.memoryLimit
          : TranslationStateReason.thermalOrRtf;
    } else if (!caps.supportsSpeech && _prefs.inputSource == TranslationInputSource.speechOnly) {
      state = TranslationRuntimeState.unavailable;
      reason = _compatibleSpeechProvider == null
          ? TranslationStateReason.modelLoadFailed
          : TranslationStateReason.noAudioSource;
    } else if (_roomKey.isNotEmpty &&
        _consecutiveUnsupportedAudioGaps >= 3 &&
        !_hasUsableTextSubtitleTrack &&
        !(_prefs.translateVisibleChat && caps.supportsTextTranslation)) {
      // Sustained unsupported container (e.g. fMP4-only HLS or missing AAC ASC) with 0 valid frames.
      state = TranslationRuntimeState.unavailable;
      reason = TranslationStateReason.noAudioSource;
    } else if (_roomKey.isNotEmpty &&
        _prefs.inputSource == TranslationInputSource.autoPreferExisting &&
        !_hasUsableTextSubtitleTrack &&
        !caps.supportsSpeech &&
        !(_prefs.translateVisibleChat && caps.supportsTextTranslation)) {
      // Do not treat the default `translateSuperChat = true` setting as an active
      // live caption/speech source when there is no subtitle track and no speech ASR.
      state = TranslationRuntimeState.unavailable;
      reason = _compatibleSpeechProvider == null
          ? TranslationStateReason.modelLoadFailed
          : TranslationStateReason.noAudioSource;
    } else {
      state = TranslationRuntimeState.active;
      reason = TranslationStateReason.none;
    }

    final resolvedMessage =
        overrideMessage ??
        (_consecutiveUnsupportedAudioGaps >= 3 && _unsupportedAudioReason.isNotEmpty
            ? '当前流音频封装暂不支持离线提取（$_unsupportedAudioReason）'
            : caps.unavailableReason);

    final requestedSpeechDisplay = _prefs.displayMode != TranslationDisplayMode.sourceOnly
        ? _prefs.displayMode
        : _prefs.effectiveLandscapeCaptionDisplayMode;
    return TranslationRuntimeSnapshot(
      state: overrideState ?? state,
      reason: overrideReason ?? reason,
      epoch: timeline.epoch,
      activeMode: _prefs.mode,
      activeInputSource: _prefs.inputSource,
      activeDisplayMode: caps.resolveDisplayMode(requestedSpeechDisplay),
      capabilities: caps,
      authorization: auth,
      activeLease: _leaseResolver.activeLease,
      renderOwner: renderArbiter.ownerFor(_playerId),
      previewDisabledByGuardrail: _isPreviewDisabled(),
      localMtDisabledByGuardrail: _prefs.mode == TranslationMode.localOffline && _localMtDisabledByGuardrail,
      localAsrDisabledByGuardrail: _prefs.mode == TranslationMode.localOffline && _localAsrDisabledByGuardrail,
      sessionCostCents: budgetGuard.sessionCostCents,
      dailyCostCents: budgetGuard.dailyCostCents,
      serverUsageAvailable: budgetGuard.serverUsageAvailable,
      currentRtf: _currentRtf,
      estimatedAiMemoryBytes: _estimatedAiMemoryBytes,
      thermalSeverity: _thermalSeverity,
      message: resolvedMessage,
    );
  }

  void _emitSnapshot(TranslationRuntimeSnapshot next) {
    _snapshot = next;
    if (!_stateController.isClosed) _stateController.add(next);
  }

  void _setActiveCaption(LiveCaptionEntry? entry) {
    _latestLogicalCaption = entry;
    if (entry == null && !_playbackPaused) _captionSyncScheduler.clear();
    _commitDisplayedCaption(entry);
  }

  void _commitDisplayedCaption(LiveCaptionEntry? entry) {
    _activeCaption = entry;
    if (!_captionController.isClosed) _captionController.add(entry);
  }

  bool _isActivelyStreamingCommitted(LiveCaptionEntry? entry) =>
      entry != null &&
      entry.phase == CaptionPhase.committed &&
      entry.translationStatus == CaptionTranslationStatus.preview &&
      (entry.translatedText?.isNotEmpty ?? false) &&
      _activeStreamingCommittedIds.contains(entry.identity.utteranceId);

  void _setOverlayCaptionIfNewer(LiveCaptionEntry entry, int displaySeq) {
    final current = _latestLogicalCaption ?? _activeCaption;
    final isTranslatedCommitted =
        entry.phase == CaptionPhase.committed && entry.translatedText != null && entry.translatedText!.isNotEmpty;
    if (isTranslatedCommitted) {
      // Unconditionally reject strictly older committed translations (even after caption clear/fade).
      // Same-utterance streaming updates reuse the same displaySeq and pass `displaySeq >= _activeCommittedDisplaySeq`.
      if (displaySeq < _activeCommittedDisplaySeq) {
        return;
      }
      _activeCommittedDisplaySeq = math.max(_activeCommittedDisplaySeq, displaySeq);
      _activeOverlayDisplaySeq = math.max(_activeOverlayDisplaySeq, displaySeq);
      _publishOverlay(entry);
      return;
    }
    if (displaySeq < _activeOverlayDisplaySeq && current?.identity.utteranceId != entry.identity.utteranceId) {
      return;
    }
    // Do not interrupt an actively running committed streaming translation (e.g. Hy-MT3 1.8B)
    // with a non-translated draft or pending placeholder of the next fast-speech utterance.
    if (_isActivelyStreamingCommitted(current) && current!.identity.utteranceId != entry.identity.utteranceId) {
      return;
    }
    _activeOverlayDisplaySeq = math.max(_activeOverlayDisplaySeq, displaySeq);
    _publishOverlay(entry);
  }

  void _publishOverlay(LiveCaptionEntry entry) {
    if (entry.isFromExistingSubtitle) return _setActiveCaption(entry);
    _latestLogicalCaption = entry;
    _captionSyncScheduler.enqueue(entry);
  }

  void _propagateSubtitleEpoch() => _subtitleSource?.updateSubtitleEpoch(timeline.epoch);

  Future<void> _teardownActivePipelines({required bool releaseRenderOwnership}) async {
    final speechDone = _teardownSpeechPipeline();
    final subtitleDone = _teardownSubtitlePipeline(releaseRenderOwnership: releaseRenderOwnership);
    await Future.wait([speechDone, subtitleDone]);
  }
}
