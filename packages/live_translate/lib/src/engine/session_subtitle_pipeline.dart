part of 'translation_session_controller.dart';

/// Subtitle track observation, single-owner render arbitration, and cue handling.
extension TranslationSessionSubtitlePipeline on TranslationSessionController {
  /// Processes an incoming [SubtitleCueEvent] with epoch & roll-up normalization.
  Future<void> handleSubtitleCue(SubtitleCueEvent cue) async {
    if (_disposed || !_prefs.enabled || _isSuspended()) return;
    if (!_snapshot.authorization.effectiveCaption) return;
    if (!timeline.isCurrentEpoch(cue.epoch)) return;
    if (_prefs.inputSource == TranslationInputSource.speechOnly) return;

    final normalized = subtitleNormalizer.normalize(cue);
    if (normalized == null) return;

    final now = _nowMonotonic();
    final identity = CaptionIdentity(
      epoch: cue.epoch,
      utteranceId: normalized.utteranceId,
      sourceRevision: normalized.sourceRevision,
      translationRevision: normalized.translationRevision,
      previewRevisionCount: normalized.previewRevisionCount,
      mediaStartUs: normalized.startUs,
      mediaEndUs: normalized.endUs,
    );

    final translator = _compatibleTextTranslator;
    final effectiveDisplay = _snapshot.activeDisplayMode;
    final canTranslate =
        translator != null &&
        _snapshot.capabilities.supportsTextTranslation &&
        effectiveDisplay != TranslationDisplayMode.sourceOnly &&
        _isBudgetGranted();

    if (!canTranslate ||
        (!normalized.isFinal && (!normalized.shouldTriggerPreviewTranslation || _isPreviewDisabled()))) {
      final sameUtterancePreview = _activeCaption?.identity.utteranceId == identity.utteranceId
          ? _activeCaption?.translatedText
          : null;
      final entry = LiveCaptionEntry(
        identity: identity,
        phase: normalized.isFinal ? CaptionPhase.committed : CaptionPhase.stabilized,
        translationStatus: sameUtterancePreview != null
            ? CaptionTranslationStatus.preview
            : CaptionTranslationStatus.empty,
        sourceText: normalized.fullText,
        stableSourcePrefix: normalized.fullText,
        translatedText: sameUtterancePreview,
        sourceLanguage: cue.language,
        targetLanguage: _prefs.targetLanguage,
        updatedAtMonotonicUs: now,
        isFromExistingSubtitle: true,
      );
      final displaySeq = ++_latestDisplaySeq;
      _setOverlayCaptionIfNewer(entry, displaySeq);
      if (entry.phase == CaptionPhase.committed) {
        transcriptStore.upsertCommitted(_roomKey, entry);
      }
      return;
    }

    await _translateUtterance(
      identity: identity,
      phase: normalized.isFinal ? CaptionPhase.committed : CaptionPhase.stabilized,
      sourceText: normalized.fullText,
      stablePrefix: normalized.fullText,
      unstableTail: '',
      isPreview: !normalized.isFinal,
      isFromExistingSubtitle: true,
      detectedSourceLanguage: cue.language,
    );
  }
}

extension _SessionSubtitleInternal on TranslationSessionController {
  Future<void> _startSubtitlePipeline() async {
    final source = _subtitleSource;
    if (source == null || _subtitleSub != null || _startingSubtitle) return;
    _startingSubtitle = true;
    final gen = ++_subtitleStartupGen;
    final capturedPlayer = _playerId;

    try {
      source.updateSubtitleEpoch(timeline.epoch);
      final tracks = await source.listSubtitleTracks().timeout(
        const Duration(seconds: 2),
        onTimeout: () => const <SubtitleTrackInfo>[],
      );
      if (_disposed ||
          gen != _subtitleStartupGen ||
          !_prefs.enabled ||
          _isSuspended() ||
          !identical(_subtitleSource, source) ||
          _playerId != capturedPlayer) {
        return;
      }

      await _reconcileSubtitleTrackOwnership(tracks, source: source, playerId: capturedPlayer, gen: gen);
      if (_disposed || gen != _subtitleStartupGen) return;

      _subtitleTrackSub = source.subtitleTracks.listen((updatedTracks) {
        if (_disposed || gen != _subtitleStartupGen) return;
        unawaited(_handleSubtitleTracksChanged(updatedTracks, source: source, playerId: capturedPlayer, gen: gen));
      }, onError: (Object _) {});

      _subtitleSub = source.subtitleCues.listen(
        (cue) {
          if (_disposed || gen != _subtitleStartupGen) return;
          unawaited(handleSubtitleCue(cue));
        },
        onError: (Object _) {
          if (!_disposed && gen == _subtitleStartupGen) {
            unawaited(_teardownSubtitlePipeline(releaseRenderOwnership: true));
          }
        },
        onDone: () {
          if (!_disposed && gen == _subtitleStartupGen) {
            unawaited(_teardownSubtitlePipeline(releaseRenderOwnership: true));
          }
        },
      );
    } finally {
      _startingSubtitle = false;
    }
  }

  Future<void> _handleSubtitleTracksChanged(
    List<SubtitleTrackInfo> updatedTracks, {
    required SubtitleTrackSource source,
    required String playerId,
    required int gen,
  }) async {
    final prevUsable = _hasUsableTextSubtitleTrack;
    final prevTrackId = _selectedSubtitleTrackId;
    await _reconcileSubtitleTrackOwnership(updatedTracks, source: source, playerId: playerId, gen: gen);
    if (_disposed || gen != _subtitleStartupGen) return;
    if (prevUsable != _hasUsableTextSubtitleTrack || prevTrackId != _selectedSubtitleTrackId) {
      await _requestReconcile();
    }
  }

  Future<void> _reconcileSubtitleTrackOwnership(
    List<SubtitleTrackInfo> tracks, {
    required SubtitleTrackSource source,
    required String playerId,
    required int gen,
  }) async {
    final prevTrackId = _selectedSubtitleTrackId;
    final selected = _findSelectedTextTrack(tracks);
    _hasUsableTextSubtitleTrack = selected != null;
    _selectedSubtitleTrackId = selected?.id;
    if (prevTrackId != null && prevTrackId != _selectedSubtitleTrackId) {
      _subtitleSourceEpoch++;
      _cancelInFlightSubtitleCaptionTranslations();
    }

    if (selected != null) {
      final acquireGen = ++_nextSubtitleAcquireGen;
      _subtitleOwnershipAcquireGenByPlayer[playerId] = acquireGen;
      final lease = await renderArbiter.acquireTranslationOverlay(
        playerId: playerId,
        trackId: selected.id,
        source: source,
        previousTrackId: selected.id,
        nowMonotonicUs: _nowMonotonic(),
      );
      if (_disposed ||
          gen != _subtitleStartupGen ||
          !_prefs.enabled ||
          _isSuspended() ||
          !identical(_subtitleSource, source)) {
        if (lease != null && acquireGen == (_subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0)) {
          await renderArbiter.release(playerId, source: source);
        }
        return;
      }
      _emitSnapshot(_computeSnapshot());
    } else if (renderArbiter.ownerFor(playerId) == SubtitleRenderOwner.translationOverlay) {
      final capturedAcquireGen = _subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0;
      if (capturedAcquireGen == (_subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0)) {
        await renderArbiter.release(playerId, source: source);
      }
      if (!_disposed && capturedAcquireGen == (_subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0)) {
        _emitSnapshot(_computeSnapshot());
      }
    }
  }

  SubtitleTrackInfo? _findSelectedTextTrack(List<SubtitleTrackInfo> tracks) {
    for (final t in tracks) {
      if (t.isSelected && !t.isImageBased) return t;
    }
    return null;
  }

  Future<void> _teardownSubtitlePipeline({required bool releaseRenderOwnership}) async {
    final hadPipeline = _subtitleSub != null || _subtitleTrackSub != null || _selectedSubtitleTrackId != null;
    if (!hadPipeline && !releaseRenderOwnership) return;
    _subtitleStartupGen++;
    _subtitleSourceEpoch++;
    _cancelInFlightSubtitleCaptionTranslations();
    final sub = _subtitleSub;
    final trackSub = _subtitleTrackSub;
    final source = _subtitleSource;
    final playerId = _playerId;
    final capturedAcquireGen = _subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0;

    _subtitleSub = null;
    _subtitleTrackSub = null;
    _hasUsableTextSubtitleTrack = false;
    _selectedSubtitleTrackId = null;

    try {
      await sub?.cancel();
    } on Object {
      // Best-effort cancel.
    }
    try {
      await trackSub?.cancel();
    } on Object {
      // Best-effort cancel.
    }
    if (releaseRenderOwnership && capturedAcquireGen == (_subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0)) {
      await renderArbiter.release(playerId, source: source);
      if (!_disposed && capturedAcquireGen == (_subtitleOwnershipAcquireGenByPlayer[playerId] ?? 0)) {
        _emitSnapshot(_computeSnapshot());
      }
    }
  }
}
