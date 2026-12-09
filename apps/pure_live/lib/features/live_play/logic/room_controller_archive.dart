part of 'room_controller.dart';

extension _RoomArchiveOps on LiveRoomController {
  void _handleArchiveChanged() {
    if (_disposed || _interrupted || _archive == null) return;
    final archive = _archive!;
    _failure = archive.error;
    _stage = archive.error != null
        ? RoomStage.unplayable
        : archive.video == null
        ? RoomStage.loading
        : RoomStage.playing;
    _qualities = [
      for (final q in archive.qualities)
        if (q.playable) LivePlayQuality(quality: q.label, id: q.id),
    ];
    _qualityIndex = _qualities
        .indexWhere((q) => '${q.id}' == archive.qualityId)
        .clamp(0, _qualities.isEmpty ? 0 : _qualities.length - 1);
    _switching = archive.busy;
    _watchJournal.observeCurrent();
    _notify();
  }

  Future<void> _releaseArchive() async {
    final archive = _archive;
    _archive = null;
    archive?.removeListener(_archiveChanged);
    // Dispose fences the archive's own URL resolver synchronously, before any
    // stream-cancellation await can let a late source through.
    if (archive != null) {
      archive.dispose();
      _archiveRetirement = archive.retirement;
    }
    final messages = _archiveMessages;
    final clears = _archiveClears;
    _archiveMessages = null;
    _archiveClears = null;
    await Future.wait<void>([
      if (messages != null) messages.cancel(),
      if (clears != null) clears.cancel(),
      if (archive != null) _archiveRetirement,
    ]);
  }

  Future<void> _playArchive(ArchiveSelection selection, {String? partId, Duration? start}) {
    if (_interrupted) return Future.value();
    _watchJournal.end(WatchStopReason.closed);
    final generation = ++_archiveGeneration;
    _archiveSelection = selection;
    _filter.shapeOf = chatTextShaper(emotes, selection.recording.platform);
    _opens++;
    _epoch++;
    _cancelRefreshTimer();
    _superChatTimer?.cancel();
    _superChatTimer = null;
    _stage = RoomStage.loading;
    _notify();
    return _archiveTransition = _archiveTransition.catchError((Object _) {}).then((_) async {
      if (_disposed || generation != _archiveGeneration) return;
      await _syncDanmaku();
      await _releaseArchive();
      await session.stop();
      if (_disposed || generation != _archiveGeneration) return;
      chat.clear();
      _clearSuperChats();
      _retractions.add(const LiveRetraction.all());
      _setChat(ChatConnection.unsupported);
      final factory = archiveFactory;
      if (factory == null) throw StateError('Replay factory unavailable');
      final archive = factory(selection.recording)..addListener(_archiveChanged);
      _archive = archive;
      _setChat(archive.supportsDanmaku ? ChatConnection.connected : ChatConnection.unsupported);
      _archiveMessages = archive.messages.listen(_onMessage);
      _archiveClears = archive.retractions.listen((event) {
        if (_disposed) return;
        chat.clear();
        _retractions.add(event);
      });
      await archive.open(partId ?? selection.recording.id, start: start);
      if (_disposed || generation != _archiveGeneration) return;
      if (_audioOnly) await session.setAudioOnly(enabled: true);
      _archiveChanged();
    });
  }

  Future<void> _leaveArchive() async {
    if (!isArchive || _disposed) return;
    _watchJournal.end(WatchStopReason.closed);
    final generation = ++_archiveGeneration;
    await _archiveTransition.catchError((Object _) {});
    if (_disposed || generation != _archiveGeneration) return;
    await _releaseArchive();
    await session.stop();
    if (_disposed || generation != _archiveGeneration) return;
    _archiveSelection = null;
    _filter.shapeOf = chatTextShaper(emotes, _room.platform);
    await session.setRate(1);
    chat.clear();
    _retractions.add(const LiveRetraction.all());
    _armRefresh();
    await load();
  }
}
