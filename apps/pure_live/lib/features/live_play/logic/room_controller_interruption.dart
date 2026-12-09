part of 'room_controller.dart';

extension _RoomInterruptionOps on LiveRoomController {
  void _reevaluateInterruptionRestoration() {
    if (_interruptionRestoring != null && mayRestoreInterruption?.call() == false) {
      _cancelInterruptionRestore();
      _notify();
    }
  }

  Future<PlaybackInterruptionRestore?> _suspendForInterruption() async {
    if (_disposed || _interrupted) return null;
    final state = session.state;
    final selection = _archiveSelection;
    final part = _archive?.video?.id;
    final position = _archive?.position ?? state.position;
    final rate = _archive?.rate ?? 1.0;
    final paused = state.status == PlaybackStatus.paused || state.status == PlaybackStatus.completed;
    final reload =
        _stage == RoomStage.loading ||
        selection != null ||
        _stage == RoomStage.playing &&
            state.status != PlaybackStatus.error &&
            state.status != PlaybackStatus.idle &&
            state.status != PlaybackStatus.stopped;
    final originalStage = _stage;
    final originalKey = room.identityKey;
    _interrupted = true;
    _epoch++;
    _opens++;
    _archiveGeneration++;
    _cancelRefreshTimer();
    _superChatTimer?.cancel();
    _superChatTimer = null;
    final hold = session.beginInterruption();
    final endObservation = _watchJournal.captureEnd(WatchStopReason.interrupted);
    unawaited(hold.barrier.then<void>((_) => endObservation(), onError: (Object _, StackTrace _) => endObservation()));
    final snapshot = _RoomInterruption(
      token: hold.token,
      epoch: _epoch,
      key: originalKey,
      stage: originalStage,
      selection: selection,
      part: part,
      position: position,
      rate: rate,
      paused: paused,
      reload: reload,
      volume: state.volume,
      volumeRevision: _volumeIntentRevision,
      lineId: state.line?.lineId,
    );
    _interruptionSnapshot = snapshot;
    _notify();
    try {
      await _qualityScope.close();
      await setDanmakuSuspended(suspended: true);
      if (_archive case final archive?) await archive.record().catchError((Object _) {});
      await _releaseArchive();
      await hold.barrier;
    } on Object {
      await _restoreInterruption(snapshot, false);
      rethrow;
    }
    Future<void> restore(bool resume) => _restoreInterruption(snapshot, resume);
    return restore;
  }

  Future<void> _restoreInterruption(_RoomInterruption snapshot, bool resume) async {
    if (!identical(_interruptionSnapshot, snapshot)) return;
    final current = !_disposed && _epoch == snapshot.epoch && room.identityKey == snapshot.key;
    final allowed = session.endInterruption(snapshot.token);
    _interruptionSnapshot = null;
    _interrupted = false;
    if (_disposed) return;
    _interruptionNeedsReload = true;
    if (!current || !resume || !allowed || sleepTimerFinished) {
      _notify();
      return;
    }
    if (!snapshot.reload) {
      _stage = snapshot.stage;
      _armRefresh();
      await setDanmakuSuspended(suspended: false);
      _notify();
      return;
    }
    if (mayAutoStart?.call() == false) {
      _pendingInterruptionRestore = snapshot;
      _startWhenBack = true;
      _notify();
      return;
    }
    await _restoreInterruptedMedia(snapshot);
  }

  Future<void> _restoreInterruptedMedia(_RoomInterruption snapshot) async {
    if (_disposed || _interrupted || sleepTimerFinished) return;
    final token = Object();
    _interruptionRestoring = token;
    final revision = _volumeIntentRevision;
    final requestedVolume = revision == snapshot.volumeRevision
        ? snapshot.volume
        : _heldVolumeIntent ?? session.state.volume;
    final volume = store.settings.get(Settings.globalVolumeMute) ? 0.0 : requestedVolume;
    _interruptionVolumeOverride = snapshot.paused ? 0.0 : volume;
    final expectedEpoch = _epoch + 1;
    bool current() =>
        !_disposed &&
        !_interrupted &&
        identical(_interruptionRestoring, token) &&
        !sleepTimerFinished &&
        _epoch == expectedEpoch &&
        (mayRestoreInterruption?.call() ?? true);
    try {
      await session.setVolume(_interruptionVolumeOverride!);
      if (!_initialized) {
        await start();
      } else if (snapshot.selection case final selection?) {
        await playArchive(selection, partId: snapshot.part, start: snapshot.position);
      } else {
        await load(preservePause: snapshot.paused);
      }
      if (!current()) return;
      if (snapshot.lineId case final lineId?) {
        final index = (session.plan?.sources ?? const <PlaybackSource>[]).indexWhere(
          (source) => source is LineSource && source.line.lineId == lineId,
        );
        if (index >= 0 && session.state.line?.lineId != lineId) await session.selectLine(index);
      }
      if (!current()) return;
      if (_archive case final archive?) {
        if (snapshot.position > Duration.zero) await archive.seek(snapshot.position);
        if (!current()) return;
        await archive.setRate(snapshot.rate);
      } else if (_room.isRecord && snapshot.position > Duration.zero) {
        await session.seek(snapshot.position);
      }
      if (!current()) return;
      if (snapshot.paused) await session.pause();
      if (!current()) return;
      if (_volumeIntentRevision == revision) await session.setVolume(volume);
      _interruptionNeedsReload = false;
      await setDanmakuSuspended(suspended: false);
    } finally {
      if (identical(_interruptionRestoring, token)) {
        _interruptionRestoring = null;
        _interruptionVolumeOverride = null;
        if (mayRestoreInterruption?.call() == false) _interruptionNeedsReload = true;
      }
    }
  }

  void _cancelInterruptionRestore() {
    if (_interruptionRestoring == null) return;
    _interruptionRestoring = null;
    _interruptionVolumeOverride = null;
    _epoch++;
    _opens++;
    _archiveGeneration++;
    _qualityScope.cancel();
    _interruptionNeedsReload = true;
    _watchJournal.end(WatchStopReason.interrupted);
    unawaited(session.stop());
    unawaited(_releaseArchive());
  }

  void _armRefresh() {
    if (_disposed || _interrupted || isArchive || refreshInterval <= Duration.zero) return;
    if (_refreshTimer?.isActive == true) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(refreshInterval, (_) => unawaited(refreshDetail()));
  }

  void _cancelRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }
}

final class _RoomInterruption {
  const new({
    required this.token,
    required this.epoch,
    required this.key,
    required this.stage,
    required this.selection,
    required this.part,
    required this.position,
    required this.rate,
    required this.paused,
    required this.reload,
    required this.volume,
    required this.volumeRevision,
    required this.lineId,
  });
  final int volumeRevision;
  final String? lineId;
  final Object token;
  final int epoch;
  final String key;
  final RoomStage stage;
  final ArchiveSelection? selection;
  final String? part;
  final Duration position;
  final double rate;
  final bool paused;
  final bool reload;
  final double volume;
}
