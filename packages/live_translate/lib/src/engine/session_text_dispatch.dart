part of 'translation_session_controller.dart';

/// Chat/SuperChat dispatch, speech event stabilization helpers, and text translation dispatch.
extension TranslationSessionChatDispatch on TranslationSessionController {
  /// Submits a read-only chat or SuperChat message for sidecar translation.
  Future<bool> handleChatMessage(TranslatableChatMessage message, String presentationId) {
    if (!_prefs.enabled || _isSuspended()) return Future.syncValue(false);
    final translator = _compatibleTextTranslator;
    if (translator == null) return Future.syncValue(false);
    final capturedTextEpoch = _textProviderEpoch;
    final glossary = _resolveCurrentGlossary();
    return _messageBatcher.enqueue(
      message: message,
      presentationId: presentationId,
      roomKey: _roomKey,
      epoch: timeline.epoch,
      authorization: _snapshot.authorization,
      translator: translator,
      sourceLanguage: _prefs.sourceLanguage,
      targetLanguage: _prefs.targetLanguage,
      model: _activeTextModel,
      glossary: glossary,
      glossaryRevision: _prefs.glossaryRevision,
      isEpochCurrent: timeline.isCurrentEpoch,
      isAuthorized: () =>
          !_disposed &&
          _prefs.enabled &&
          !_isSuspended() &&
          capturedTextEpoch == _textProviderEpoch &&
          identical(_textTranslator, translator),
      isAuthorizedForChannel: ({required isSuperChat}) =>
          isSuperChat ? _snapshot.authorization.effectiveSuperChat : _snapshot.authorization.effectiveVisibleChat,
      canSpendBudget: _isBudgetGranted,
      reserveBudget: (chars, itemCount) => _tryReserveTextCost(chars, itemCount: itemCount, translator: translator),
      onSettleUsage: (u, reserved) {
        budgetGuard.settleUsage(
          costCents: u.estimatedCostCents,
          isServerConfirmed: u.isServerConfirmed,
          reservedCents: reserved,
        );
        if (!_isBudgetGranted()) unawaited(_requestReconcile());
      },
      acquireOfflinePermit: translator.mode == TranslationMode.localOffline
          ? () {
              final permit = offlineExecutionBudget.acquirePermit('offline_chat');
              if (permit != null) _ownedOfflinePermits.add(permit);
              return permit;
            }
          : null,
      releaseOfflinePermit: translator.mode == TranslationMode.localOffline
          ? (permit) {
              _ownedOfflinePermits.remove(permit);
              permit.release();
              _drainNextPendingOfflineMt();
            }
          : null,
    );
  }
}

extension _SessionTextDispatchInternal on TranslationSessionController {
  Future<void> _handleSpeechPartial(
    SpeechPartial event, {
    required TranslationEpoch epoch,
    required int sessionGen,
    required SpeechMode speechMode,
    required SpeechCapabilities caps,
    required MonotonicTimeUs now,
    required MediaTimeUs fallbackMediaUs,
  }) async {
    final textGate = _silenceGate.evaluateTranscript(
      text: event.text,
      capabilities: caps,
      isFinal: false,
      noSpeechProb: event.noSpeechProb,
      avgLogProb: event.avgLogProb,
      compressionRatio: event.compressionRatio,
    );
    if (!textGate.accepted) {
      if (textGate.shouldResetContext) {
        stabilizer.reset();
        _resetSpeculation();
      }
      return;
    }
    final namespaced = SpeechPartial(
      utteranceId: 's$sessionGen:${event.utteranceId}',
      revision: event.revision,
      text: event.text,
      startUs: event.startUs,
      endUs: event.endUs,
      noSpeechProb: event.noSpeechProb,
      avgLogProb: event.avgLogProb,
      compressionRatio: event.compressionRatio,
    );
    final stabilized = stabilizer.onPartial(
      epoch: epoch,
      event: namespaced,
      nowMonotonicUs: now,
      fallbackMediaStartUs: fallbackMediaUs,
      previewAllowed: !_isPreviewDisabled(),
    );
    if (stabilized == null) return;

    final id = stabilized.identity.utteranceId;
    final previous = _activeCaption;
    final priorTranslation = previous?.identity.utteranceId == id && previous?.identity.epoch == epoch
        ? previous?.translatedText
        : null;
    // Update the source immediately, retaining the last preview while a newer one is in flight.
    _setOverlayCaptionIfNewer(
      LiveCaptionEntry(
        identity: stabilized.identity,
        phase: priorTranslation == null ? stabilized.phase : CaptionPhase.stabilized,
        translationStatus: priorTranslation == null ? CaptionTranslationStatus.empty : CaptionTranslationStatus.preview,
        sourceText: stabilized.sourceText,
        stableSourcePrefix: stabilized.stablePrefix,
        unstableSourceTail: stabilized.unstableTail,
        translatedText: priorTranslation,
        sourceLanguage: _prefs.sourceLanguage,
        targetLanguage: _prefs.targetLanguage,
        updatedAtMonotonicUs: now,
      ),
      ++_latestDisplaySeq,
    );
    _previewTimer?.cancel();
    _previewTimer = null;
    if (speechMode != SpeechMode.directTranslation) {
      await _maybeDispatchPreviewTranslation(stabilized, now);
    }
  }

  bool get _canPreview =>
      !_disposed &&
      _prefs.enabled &&
      !_isSuspended() &&
      !_isPreviewDisabled() &&
      _compatibleTextTranslator != null &&
      _snapshot.capabilities.supportsTextTranslation &&
      _snapshot.activeDisplayMode != TranslationDisplayMode.sourceOnly &&
      _isBudgetGranted();

  Future<void> _maybeDispatchPreviewTranslation(StabilizedHypothesis hypothesis, MonotonicTimeUs now) async {
    if (!_canPreview) return;
    final speculative =
        _prefs.mode == TranslationMode.localOffline && _prefs.latencyProfile != TranslationLatencyProfile.accurate;
    if (!speculative && !hypothesis.shouldTriggerPreviewTranslation) return;

    final identity = hypothesis.identity;
    final text = speculative ? hypothesis.sourceText : hypothesis.stablePrefix;
    if (!text.startsWith(hypothesis.stablePrefix)) return;

    Future<void> dispatch() {
      if (speculative) {
        _lastSpeculation = (id: identity.utteranceId, text: text, timeUs: _nowMonotonic().us);
      }
      return _translateUtterance(
        identity: identity,
        phase: CaptionPhase.stabilized,
        sourceText: hypothesis.sourceText,
        stablePrefix: hypothesis.stablePrefix,
        unstableTail: hypothesis.unstableTail,
        previewText: text,
        isPreview: true,
        isFromExistingSubtitle: false,
      );
    }

    if (speculative) {
      final last = _lastSpeculation;
      final same = last != null && last.id == identity.utteranceId;
      if (!_changedByThree(same ? last.text : '', text)) return;
      if (same) {
        final remaining = stabilizer.minPreviewIntervalUs - (now.us - last.timeUs);
        if (remaining > 0) {
          // Sherpa suppresses duplicate hypotheses. Flush the latest change even if speech pauses.
          final generation = _speechStartupGen;
          _previewTimer = Timer(Duration(microseconds: remaining), () {
            _previewTimer = null;
            if (generation == _speechStartupGen &&
                _canPreview &&
                timeline.isCurrentEpoch(identity.epoch) &&
                _activeCaption?.identity == identity &&
                _activeCaption?.phase != CaptionPhase.committed) {
              unawaited(dispatch());
            }
          });
          return;
        }
      }
    }
    await dispatch();
  }

  // Compare Unicode characters in the changed span, including same-length corrections.
  bool _changedByThree(String before, String after) {
    if (before == after) return false;
    if (after.startsWith(before)) return after.substring(before.length).runes.length >= 3;
    final a = before.runes.toList();
    final b = after.runes.toList();
    var start = 0;
    while (start < a.length && start < b.length && a[start] == b[start]) {
      start++;
    }
    var endA = a.length;
    var endB = b.length;
    while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
      endA--;
      endB--;
    }
    return endA - start >= 3 || endB - start >= 3;
  }

  void _resetSpeculation() {
    _previewTimer?.cancel();
    _previewTimer = null;
    _lastSpeculation = null;
    _latestPreviewSeq = 0;
  }

  Future<void> _handleSpeechFinal(
    SpeechFinal event, {
    required TranslationEpoch epoch,
    required int sessionGen,
    required SpeechMode speechMode,
    required SpeechCapabilities caps,
    required MonotonicTimeUs now,
    required MediaTimeUs fallbackMediaUs,
  }) async {
    final textGate = _silenceGate.evaluateTranscript(
      text: event.text,
      capabilities: caps,
      consumeEvidence: false,
      noSpeechProb: event.noSpeechProb,
      avgLogProb: event.avgLogProb,
      compressionRatio: event.compressionRatio,
      segmentStartUs: event.startUs,
      segmentEndUs: event.endUs,
    );
    if (!textGate.accepted) {
      if (_activeCaption?.identity.utteranceId == 's$sessionGen:${event.utteranceId}') _resetSpeculation();
      if (textGate.shouldResetContext) stabilizer.reset();
      return;
    }
    if (speechMode != SpeechMode.directTranslation) {
      _scheduleSpeechEvidenceConsume(event.endUs ?? event.startUs);
    }
    final namespaced = SpeechFinal(
      utteranceId: 's$sessionGen:${event.utteranceId}',
      text: event.text,
      startUs: event.startUs,
      endUs: event.endUs,
      isNativeFinal: event.isNativeFinal,
      noSpeechProb: event.noSpeechProb,
      avgLogProb: event.avgLogProb,
      compressionRatio: event.compressionRatio,
      detectedLanguage: event.detectedLanguage,
    );
    final finalized = stabilizer.onFinal(epoch: epoch, event: namespaced, fallbackMediaStartUs: fallbackMediaUs);
    if (finalized == null) return;
    if (_activeCaption?.identity.utteranceId == finalized.identity.utteranceId) _resetSpeculation();

    if (speechMode == SpeechMode.directTranslation) {
      _pendingDirectSpeechSource[finalized.identity.utteranceId] = finalized.sourceText;
      if (_pendingDirectSpeechSource.length > 32) {
        _pendingDirectSpeechSource.remove(_pendingDirectSpeechSource.keys.first);
      }
      return;
    }

    final effectiveDisplay = _snapshot.activeDisplayMode;
    if (_compatibleTextTranslator != null &&
        _snapshot.capabilities.supportsTextTranslation &&
        effectiveDisplay != TranslationDisplayMode.sourceOnly &&
        _isBudgetGranted()) {
      await _translateUtterance(
        identity: finalized.identity,
        phase: CaptionPhase.committed,
        sourceText: finalized.sourceText,
        stablePrefix: finalized.stablePrefix,
        unstableTail: '',
        isPreview: false,
        isFromExistingSubtitle: false,
      );
    } else {
      final existingTarget = _activeCaption?.identity.utteranceId == finalized.identity.utteranceId
          ? _activeCaption?.translatedText
          : null;
      final committed = LiveCaptionEntry(
        identity: finalized.identity,
        phase: CaptionPhase.committed,
        translationStatus: existingTarget != null ? CaptionTranslationStatus.ready : CaptionTranslationStatus.empty,
        sourceText: finalized.sourceText,
        stableSourcePrefix: finalized.sourceText,
        translatedText: existingTarget,
        sourceLanguage: event.detectedLanguage.isNotEmpty ? event.detectedLanguage : _prefs.sourceLanguage,
        targetLanguage: _prefs.targetLanguage,
        updatedAtMonotonicUs: now,
      );
      final seq = ++_latestDisplaySeq;
      _setOverlayCaptionIfNewer(committed, seq);
      transcriptStore.upsertCommitted(_roomKey, committed);
    }
    if (_gracefulIdleCompleter != null && !_gracefulIdleCompleter!.isCompleted) {
      _gracefulIdleCompleter!.complete();
    }
  }

  void _handleDirectSpeechTranslation(
    SpeechTranslation event, {
    required TranslationEpoch epoch,
    required int sessionGen,
    required SpeechCapabilities caps,
    required MonotonicTimeUs now,
    required MediaTimeUs fallbackMediaUs,
  }) {
    final namespacedId = 's$sessionGen:${event.utteranceId}';
    final tracked = _directTranslationState[namespacedId];
    if (tracked != null) {
      if (event.revision <= tracked.lastRev) return;
      if (tracked.committed && !event.isFinal) return;
    }
    LiveCaptionEntry? evictedMatch;
    if (tracked == null) {
      for (final e in transcriptStore.entriesFor(_roomKey)) {
        if (e.identity.utteranceId == namespacedId) {
          evictedMatch = e;
          break;
        }
      }
    }
    if (evictedMatch != null && (!event.isFinal || event.revision <= evictedMatch.identity.translationRevision)) {
      return;
    }
    final alreadyInTranscript = evictedMatch != null;
    final wasEvicted = _evictedDirectTranslationIds.contains(namespacedId);
    if (wasEvicted && !event.isFinal) return;
    if (tracked == null &&
        !alreadyInTranscript &&
        !wasEvicted &&
        _evictedDirectTranslationMaxSeq > 0 &&
        event.revision > 1) {
      return;
    }

    final isAcceptedCorrection =
        event.isFinal && ((tracked != null && tracked.committed) || alreadyInTranscript || wasEvicted);
    if (!isAcceptedCorrection) {
      final textGate = _silenceGate.evaluateTranscript(
        text: event.sourceText ?? event.targetText,
        capabilities: caps,
        isFinal: event.isFinal,
        consumeEvidence: false,
        noSpeechProb: event.noSpeechProb,
        segmentStartUs: event.startUs,
        segmentEndUs: event.endUs,
      );
      if (!textGate.accepted) return;
      if (event.isFinal) _scheduleSpeechEvidenceConsume(event.endUs ?? event.startUs);
    }

    final utteranceSeq =
        tracked?.displaySeq ??
        (wasEvicted || alreadyInTranscript ? _evictedDirectTranslationMaxSeq : ++_latestDisplaySeq);
    if (!wasEvicted) {
      _directTranslationState.remove(namespacedId);
      _directTranslationState[namespacedId] = (
        lastRev: event.revision,
        committed: (tracked?.committed ?? false) || event.isFinal,
        displaySeq: utteranceSeq,
      );
      while (_directTranslationState.length > 4096) {
        final oldestKey = _directTranslationState.keys.first;
        final evicted = _directTranslationState.remove(oldestKey);
        _evictedDirectTranslationIds.add(oldestKey);
        if (evicted != null && evicted.displaySeq > _evictedDirectTranslationMaxSeq) {
          _evictedDirectTranslationMaxSeq = evicted.displaySeq;
        }
      }
    }

    final correlatedSource = event.isFinal
        ? _pendingDirectSpeechSource.remove(namespacedId)
        : _pendingDirectSpeechSource[namespacedId];
    final priorSource = _activeCaption?.identity.utteranceId == namespacedId ? _activeCaption?.sourceText : null;
    final resolvedSource = (event.sourceText != null && event.sourceText!.isNotEmpty)
        ? event.sourceText!
        : (correlatedSource ?? priorSource ?? '');
    final identity = CaptionIdentity(
      epoch: epoch,
      utteranceId: namespacedId,
      sourceRevision: event.revision,
      translationRevision: event.revision,
      mediaStartUs: event.startUs ?? fallbackMediaUs,
      mediaEndUs: event.endUs,
    );
    final entry = LiveCaptionEntry(
      identity: identity,
      phase: event.isFinal ? CaptionPhase.committed : CaptionPhase.stabilized,
      translationStatus: event.isFinal ? CaptionTranslationStatus.ready : CaptionTranslationStatus.preview,
      sourceText: resolvedSource,
      stableSourcePrefix: resolvedSource,
      translatedText: event.targetText,
      sourceLanguage: _prefs.sourceLanguage,
      targetLanguage: _prefs.targetLanguage,
      updatedAtMonotonicUs: now,
    );

    final isActiveOnScreen = _activeCaption?.identity.utteranceId == namespacedId;
    final olderThanActiveMediaTime =
        !isActiveOnScreen &&
        _activeCaption != null &&
        event.startUs != null &&
        event.startUs!.us < _activeCaption!.identity.mediaStartUs.us;
    if (isAcceptedCorrection || alreadyInTranscript || wasEvicted) {
      if (isActiveOnScreen) _setActiveCaption(entry);
    } else if (isActiveOnScreen ||
        (!olderThanActiveMediaTime &&
            utteranceSeq >= _activeOverlayDisplaySeq &&
            utteranceSeq > _evictedDirectTranslationMaxSeq)) {
      _setOverlayCaptionIfNewer(entry, utteranceSeq);
    }
    if (event.isFinal) {
      transcriptStore.upsertCommitted(_roomKey, entry);
      if (_gracefulIdleCompleter != null && !_gracefulIdleCompleter!.isCompleted) {
        _gracefulIdleCompleter!.complete();
      }
    }
  }

  Future<void> _translateUtterance({
    required CaptionIdentity identity,
    required CaptionPhase phase,
    required String sourceText,
    required String stablePrefix,
    required String unstableTail,
    required bool isPreview,
    required bool isFromExistingSubtitle,
    String? previewText,
  }) async {
    final translator = _compatibleTextTranslator;
    if (translator == null) return;
    final epoch = identity.epoch;
    final dispatchGen = _dispatchGeneration;
    final textEpoch = _textProviderEpoch;
    final subSourceEpoch = _subtitleSourceEpoch;
    final displaySeq = ++_latestDisplaySeq;
    final now = _nowMonotonic();

    final speechPreview = isPreview && !isFromExistingSubtitle;
    final textToSend = previewText ?? (isPreview ? stablePrefix : sourceText);

    // Never roll the source back to an older partial or overwrite a final with a late preview.
    void publish(LiveCaptionEntry entry) {
      if (!speechPreview) {
        _setOverlayCaptionIfNewer(entry, displaySeq);
        return;
      }
      final current = _activeCaption;
      if (_latestPreviewSeq != displaySeq ||
          current == null ||
          current.identity.epoch != epoch ||
          current.identity.utteranceId != identity.utteranceId ||
          current.phase == CaptionPhase.committed ||
          !current.sourceText.startsWith(textToSend) ||
          !_canPreview) {
        return;
      }
      _setActiveCaption(
        current.copyWith(
          phase: CaptionPhase.stabilized,
          translationStatus: CaptionTranslationStatus.preview,
          translatedText: entry.translatedText,
          updatedAtMonotonicUs: entry.updatedAtMonotonicUs,
        ),
      );
    }

    final glossary = _resolveCurrentGlossary();
    final glossaryFingerprint = GlossaryResolver.fingerprint(glossary);
    final cacheKey = UtteranceTranslationCache.buildKey(
      text: textToSend,
      sourceLanguage: _prefs.sourceLanguage,
      targetLanguage: _prefs.targetLanguage,
      providerId: translator.id,
      model: _activeTextModel,
      glossaryRevision: _prefs.glossaryRevision,
      roomKey: _roomKey,
      glossaryFingerprint: glossaryFingerprint,
    );

    void commitInstantTranslation(String instantText) {
      if (speechPreview) _latestPreviewSeq = displaySeq;
      recordLatencySample(0, fastPath: true);
      final entry = LiveCaptionEntry(
        identity: identity,
        phase: phase,
        translationStatus: phase == CaptionPhase.committed
            ? CaptionTranslationStatus.ready
            : CaptionTranslationStatus.preview,
        sourceText: sourceText,
        stableSourcePrefix: stablePrefix,
        unstableSourceTail: unstableTail,
        translatedText: instantText,
        sourceLanguage: _prefs.sourceLanguage,
        targetLanguage: _prefs.targetLanguage,
        updatedAtMonotonicUs: now,
        isFromExistingSubtitle: isFromExistingSubtitle,
      );
      publish(entry);
      if (phase == CaptionPhase.committed) {
        _previewTranslations.remove(identity.utteranceId);
        transcriptStore.upsertCommitted(_roomKey, entry);
        if (_prefs.contextWindowSize > 0) {
          _contextWindow
            ..add(
              CommittedSentence(
                utteranceId: identity.utteranceId,
                sourceText: sourceText,
                translatedText: instantText,
                mediaStartUs: identity.mediaStartUs,
              ),
            )
            ..sort((a, b) => a.mediaStartUs.us.compareTo(b.mediaStartUs.us));
          while (_contextWindow.length > _prefs.contextWindowSize) {
            _contextWindow.removeAt(0);
          }
        }
      }
    }

    // 0 ms fast-path 1: exact single-term glossary match.
    final exactGlossaryHit = UtteranceTranslationCache.matchExactGlossary(textToSend, glossary);
    if (exactGlossaryHit != null) {
      _latencyTracker.recordGlossaryFastPath();
      commitInstantTranslation(exactGlossaryHit);
      return;
    }

    // 0 ms fast-path 2: committed utterance matches already-translated preview text verbatim.
    if (!isPreview) {
      final previewHit = _previewTranslations[identity.utteranceId];
      if (previewHit != null &&
          UtteranceTranslationCache.normalizeText(previewHit.sourceText) ==
              UtteranceTranslationCache.normalizeText(textToSend)) {
        _latencyTracker.recordPreviewReuse();
        utteranceCache.put(cacheKey, previewHit.translatedText);
        commitInstantTranslation(previewHit.translatedText);
        return;
      }
    }

    // 0 ms fast-path 3: bounded TTL LRU utterance cache hit (repeated catchphrases / VOD seeks).
    final cachedHit = utteranceCache.get(cacheKey);
    if (cachedHit != null) {
      _latencyTracker.recordCacheHit();
      commitInstantTranslation(cachedHit);
      return;
    }

    void commitSourceOnly() {
      _previewTranslations.remove(identity.utteranceId);
      final entry = LiveCaptionEntry(
        identity: identity,
        phase: CaptionPhase.committed,
        translationStatus: CaptionTranslationStatus.empty,
        sourceText: sourceText,
        stableSourcePrefix: sourceText,
        sourceLanguage: _prefs.sourceLanguage,
        targetLanguage: _prefs.targetLanguage,
        updatedAtMonotonicUs: now,
        isFromExistingSubtitle: isFromExistingSubtitle,
      );
      publish(entry);
      transcriptStore.upsertCommitted(_roomKey, entry);
    }

    // Reuse the on-device dictionary and ML Kit cache before acquiring an inference permit.
    final instant = _messageBatcher.instantResolver?.call(textToSend, _prefs.targetLanguage);
    if (instant != null) {
      if (instant.isNotEmpty) {
        _latencyTracker.recordCacheHit();
        commitInstantTranslation(instant);
      } else if (!isPreview) {
        commitSourceOnly();
      }
      return;
    }

    final reservedCents = _tryReserveTextCost(textToSend.runes.length, translator: translator);
    if (reservedCents == null) {
      if (!isPreview) commitSourceOnly();
      _emitSnapshot(
        _computeSnapshot(
          overrideState: TranslationRuntimeState.degraded,
          overrideReason: TranslationStateReason.budgetExhausted,
        ),
      );
      return;
    }

    OfflineThreadPermit? offlineMtToken;
    var offlineThreads = OfflineGuardrailSpec.maxSharedThreads;
    if (_prefs.mode == TranslationMode.localOffline) {
      offlineMtToken = offlineExecutionBudget.acquirePermit('$_playerId:offline_mt');
      if (offlineMtToken == null) {
        budgetGuard.settleUsage(costCents: 0, isServerConfirmed: false, reservedCents: reservedCents);
        if (phase == CaptionPhase.committed) {
          commitSourceOnly();
          if (_pendingOfflineMtQueue.length >= TranslationSessionController._maxPendingOfflineMtJobs) {
            _pendingOfflineMtQueue.removeFirst();
          }
          _pendingOfflineMtQueue.add(
            _PendingOfflineMtJob(
              identity: identity,
              sourceText: sourceText,
              stablePrefix: stablePrefix,
              isFromExistingSubtitle: isFromExistingSubtitle,
              dispatchGen: dispatchGen,
              textEpoch: textEpoch,
            ),
          );
        }
        return;
      }
      offlineThreads = offlineMtToken.threads;
      _ownedOfflinePermits.add(offlineMtToken);
    }

    if (phase == CaptionPhase.committed) {
      final sameUtterancePreview = _activeCaption?.identity.utteranceId == identity.utteranceId
          ? _activeCaption?.translatedText
          : null;
      _setOverlayCaptionIfNewer(
        LiveCaptionEntry(
          identity: identity,
          phase: CaptionPhase.committed,
          translationStatus: CaptionTranslationStatus.pending,
          sourceText: sourceText,
          stableSourcePrefix: sourceText,
          translatedText: sameUtterancePreview,
          sourceLanguage: _prefs.sourceLanguage,
          targetLanguage: _prefs.targetLanguage,
          updatedAtMonotonicUs: now,
          isFromExistingSubtitle: isFromExistingSubtitle,
        ),
        displaySeq,
      );
    }

    final cancelToken = TranslationCancelToken();
    final req = TranslationRequest(
      requestId: 'cap_${++_requestSeq}',
      epoch: epoch,
      items: [TranslationItem(id: identity.utteranceId, text: textToSend)],
      sourceLanguage: _prefs.sourceLanguage,
      targetLanguage: _prefs.targetLanguage,
      context: TranslationContext(
        roomId: _roomKey,
        roomTitle: _prefs.includeRoomMetadata ? _roomTitle : '',
        category: _prefs.includeRoomMetadata ? _category : '',
        streamerName: _prefs.includeRoomMetadata ? _streamerName : '',
        recentSentences: List.unmodifiable(_contextWindow),
        glossary: glossary,
        glossaryRevision: _prefs.glossaryRevision,
      ),
      isPreview: isPreview,
      maxThreads: offlineThreads,
      cancelToken: cancelToken,
    );

    String? translated;
    var failed = false;
    var usageSettled = false;
    var usedStreaming = false;
    int? firstTokenMs;
    if (speechPreview) _latestPreviewSeq = displaySeq;
    final latencySw = Stopwatch()..start();

    final completer = Completer<void>();
    late final _InFlightCaptionTranslation handle;
    // Cancelled via `handle.cancelSynchronously()` on teardown, epoch change, or stream done.
    // ignore: cancel_subscriptions
    late final StreamSubscription<TranslationEvent> sub;

    sub = translator
        .translate(req)
        .listen(
          (ev) {
            if (ev is TranslationUsage) {
              usageSettled = true;
              budgetGuard.settleUsage(
                costCents: ev.estimatedCostCents,
                isServerConfirmed: ev.isServerConfirmed,
                reservedCents: reservedCents,
              );
              return;
            }
            if (_disposed ||
                dispatchGen != _dispatchGeneration ||
                textEpoch != _textProviderEpoch ||
                (isFromExistingSubtitle && subSourceEpoch != _subtitleSourceEpoch) ||
                !timeline.isCurrentEpoch(epoch) ||
                !_prefs.enabled ||
                _isSuspended()) {
              _inFlightCaptionTranslations.remove(handle);
              handle.cancelSynchronously();
              return;
            }
            switch (ev) {
              case TranslationPartial():
                if (ev.itemId == identity.utteranceId) {
                  final partial = ev.text.trim();
                  if (partial.isNotEmpty) {
                    usedStreaming = true;
                    firstTokenMs ??= latencySw.elapsedMilliseconds;
                    final partialEntry = LiveCaptionEntry(
                      identity: identity,
                      phase: phase,
                      translationStatus: CaptionTranslationStatus.preview,
                      sourceText: sourceText,
                      stableSourcePrefix: stablePrefix,
                      unstableSourceTail: unstableTail,
                      translatedText: partial,
                      sourceLanguage: _prefs.sourceLanguage,
                      targetLanguage: _prefs.targetLanguage,
                      updatedAtMonotonicUs: _nowMonotonic(),
                      isFromExistingSubtitle: isFromExistingSubtitle,
                    );
                    publish(partialEntry);
                  }
                }
              case TranslationResult():
                if (ev.itemId == identity.utteranceId) {
                  firstTokenMs ??= latencySw.elapsedMilliseconds;
                  translated = ev.translatedText.trim();
                }
              case TranslationFailure():
                failed = true;
              case TranslationUsage():
                break;
            }
          },
          onError: (Object _) {
            failed = true;
            _inFlightCaptionTranslations.remove(handle);
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            _inFlightCaptionTranslations.remove(handle);
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );

    handle = _InFlightCaptionTranslation(
      subscription: sub,
      completer: completer,
      cancelToken: cancelToken,
      isFromExistingSubtitle: isFromExistingSubtitle,
    );
    _inFlightCaptionTranslations.add(handle);

    try {
      await completer.future;
      latencySw.stop();
    } finally {
      _inFlightCaptionTranslations.remove(handle);
      if (offlineMtToken != null) {
        _ownedOfflinePermits.remove(offlineMtToken);
        offlineMtToken.release();
        _drainNextPendingOfflineMt();
      }
      if (!usageSettled) {
        budgetGuard.settleUsage(
          costCents: failed ? 0.0 : reservedCents,
          isServerConfirmed: false,
          reservedCents: reservedCents,
        );
      }
    }

    if (_disposed ||
        dispatchGen != _dispatchGeneration ||
        textEpoch != _textProviderEpoch ||
        (isFromExistingSubtitle && subSourceEpoch != _subtitleSourceEpoch) ||
        !timeline.isCurrentEpoch(epoch) ||
        !_prefs.enabled ||
        _isSuspended()) {
      return;
    }

    if (speechPreview && (_latestPreviewSeq != displaySeq || !_canPreview)) return;
    final current = _activeCaption;
    if (!speechPreview &&
        current != null &&
        current.identity.utteranceId == identity.utteranceId &&
        current.identity.translationRevision > identity.translationRevision) {
      return;
    }

    if (failed || translated == null || translated!.isEmpty) {
      _consecutiveTranslationFailures++;
      if (phase == CaptionPhase.committed) {
        final fallback = LiveCaptionEntry(
          identity: identity,
          phase: CaptionPhase.committed,
          translationStatus: CaptionTranslationStatus.failed,
          sourceText: sourceText,
          stableSourcePrefix: sourceText,
          sourceLanguage: _prefs.sourceLanguage,
          targetLanguage: _prefs.targetLanguage,
          updatedAtMonotonicUs: _nowMonotonic(),
          isFromExistingSubtitle: isFromExistingSubtitle,
        );
        _setOverlayCaptionIfNewer(fallback, displaySeq);
        transcriptStore.upsertCommitted(_roomKey, fallback);
      }
      if (_consecutiveTranslationFailures >= 3) {
        _emitSnapshot(
          _computeSnapshot(
            overrideState: TranslationRuntimeState.failed,
            overrideReason: TranslationStateReason.networkError,
          ),
        );
      }
      return;
    }

    _consecutiveTranslationFailures = 0;
    recordLatencySample(latencySw.elapsedMilliseconds, fastPath: false);
    final resolvedTranslation = translated!;
    _latencyTracker.recordNetworkTranslation(
      ttftMs: firstTokenMs ?? latencySw.elapsedMilliseconds,
      totalMs: latencySw.elapsedMilliseconds,
      usedStreaming: usedStreaming,
    );
    utteranceCache.put(cacheKey, resolvedTranslation);
    if (isPreview) {
      _previewTranslations[identity.utteranceId] = (sourceText: textToSend, translatedText: resolvedTranslation);
      if (_previewTranslations.length > 32) {
        _previewTranslations.remove(_previewTranslations.keys.first);
      }
    } else {
      _previewTranslations.remove(identity.utteranceId);
    }

    final entry = LiveCaptionEntry(
      identity: identity,
      phase: phase,
      translationStatus: phase == CaptionPhase.committed
          ? CaptionTranslationStatus.ready
          : CaptionTranslationStatus.preview,
      sourceText: sourceText,
      stableSourcePrefix: stablePrefix,
      unstableSourceTail: unstableTail,
      translatedText: resolvedTranslation,
      sourceLanguage: _prefs.sourceLanguage,
      targetLanguage: _prefs.targetLanguage,
      updatedAtMonotonicUs: _nowMonotonic(),
      isFromExistingSubtitle: isFromExistingSubtitle,
    );

    publish(entry);

    if (phase == CaptionPhase.committed) {
      transcriptStore.upsertCommitted(_roomKey, entry);
      if (_prefs.contextWindowSize > 0) {
        _contextWindow
          ..add(
            CommittedSentence(
              utteranceId: identity.utteranceId,
              sourceText: sourceText,
              translatedText: resolvedTranslation,
              mediaStartUs: identity.mediaStartUs,
            ),
          )
          ..sort((a, b) => a.mediaStartUs.us.compareTo(b.mediaStartUs.us));
        while (_contextWindow.length > _prefs.contextWindowSize) {
          _contextWindow.removeAt(0);
        }
      }
    }

    if (!_isBudgetGranted()) await _requestReconcile();
  }

  double? _tryReserveTextCost(int charCount, {int itemCount = 1, TextTranslator? translator}) {
    if (_prefs.mode != TranslationMode.cloudByok) return 0;
    final est = translator is CostEstimatingTextTranslator
        ? translator.estimateRequestCostCents(inputChars: charCount, itemCount: itemCount)
        : (charCount.clamp(1, 4000) / 100.0) * 0.005;
    final ok = budgetGuard.tryReserve(
      sessionBudgetCents: _prefs.sessionBudgetCents,
      dailyBudgetCents: _prefs.dailyBudgetCents,
      estimatedCents: est,
    );
    return ok ? est : null;
  }

  void _scheduleSpeechEvidenceConsume(MediaTimeUs? endUs) {
    if (endUs != null) {
      if (_pendingConsumeEndUs == null || endUs.us > _pendingConsumeEndUs!.us) {
        _pendingConsumeEndUs = endUs;
      }
    }
    if (_evidenceConsumeScheduled) return;
    _evidenceConsumeScheduled = true;
    scheduleMicrotask(() {
      _evidenceConsumeScheduled = false;
      final cutoff = _pendingConsumeEndUs;
      _pendingConsumeEndUs = null;
      if (!_disposed) _silenceGate.consumeSpeechEvidence(upToEndUs: cutoff);
    });
  }

  void _drainNextPendingOfflineMt() {
    if (_disposed ||
        !_prefs.enabled ||
        _isSuspended() ||
        _prefs.mode != TranslationMode.localOffline ||
        _localMtDisabledByGuardrail ||
        _compatibleTextTranslator == null ||
        !_snapshot.capabilities.supportsTextTranslation ||
        _snapshot.activeDisplayMode == TranslationDisplayMode.sourceOnly) {
      _pendingOfflineMtQueue.clear();
      return;
    }
    while (_pendingOfflineMtQueue.isNotEmpty) {
      final job = _pendingOfflineMtQueue.removeFirst();
      if (job.dispatchGen != _dispatchGeneration ||
          job.textEpoch != _textProviderEpoch ||
          !timeline.isCurrentEpoch(job.identity.epoch)) {
        continue;
      }
      unawaited(
        _translateUtterance(
          identity: job.identity,
          phase: CaptionPhase.committed,
          sourceText: job.sourceText,
          stablePrefix: job.stablePrefix,
          unstableTail: '',
          isPreview: false,
          isFromExistingSubtitle: job.isFromExistingSubtitle,
        ),
      );
      break;
    }
  }

  void _cancelInFlightSubtitleCaptionTranslations() {
    _pendingOfflineMtQueue.removeWhere((j) => j.isFromExistingSubtitle);
    final subtitleJobs = _inFlightCaptionTranslations.where((h) => h.isFromExistingSubtitle).toList(growable: false);
    for (final h in subtitleJobs) {
      _inFlightCaptionTranslations.remove(h);
      h.cancelSynchronously();
    }
  }

  void _cancelInFlightCaptionTranslations() {
    _resetSpeculation();
    _previewTranslations.clear();
    _pendingOfflineMtQueue.clear();
    final active = _inFlightCaptionTranslations.toList(growable: false);
    _inFlightCaptionTranslations.clear();
    for (final h in active) {
      h.cancelSynchronously();
    }
  }
}
