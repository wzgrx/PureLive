part of 'multiview_controller.dart';

extension _MultiviewControllerMedia on MultiviewController {
  /// Cancels fresh restoration work when its original foreground owner is lost.
  void _reevaluateForegroundPolicy() {
    if (_disposed) return;
    final allowed = mayActInForeground?.call() ?? true;
    final maySwitch = mayAutomaticallySwitch?.call() ?? true;
    if (!allowed && _restoringMediaCells.isNotEmpty) {
      final cells = _restoringMediaCells.toList();
      _restoringMediaCells.clear();
      for (final cell in cells) {
        cell
          .._epoch += 1
          .._opens += 1
          .._interruptionNeedsReload = true
          .._stage = cell._session == null ? CellStage.failed : CellStage.playing;
        cell._scope?.cancel();
        cell._scope = null;
        cell._watchJournal?.end(WatchStopReason.interrupted);
        if (cell._session case final session?) unawaited(session.stop());
      }
      _notify();
    }
    for (final cell in _cells) {
      cell._autoSwitch.suspend(value: _interrupted || _overlay.isHidden(cell) || !allowed || !maySwitch);
    }
    unawaited(_syncDanmaku());
    unawaited(_overlay.reconcile());
  }

  void _syncRoomGains() {
    for (final cell in _cells) {
      final room = cell.room;
      if (room != null) {
        unawaited(
          _guard(
            () => cell._session?.setVolumeGainDb(RoomGain.effective(store.settings, room)) ?? Future<void>.value(),
            'room gain',
          ),
        );
      }
    }
  }

  /// Fences resolving cells before awaiting any native release. The returned
  /// lease restores only the same cell/room/session/generation, never bare IDs.
  Future<PlaybackInterruptionRestore?> _suspendPlayback() async {
    if (_disposed || _interrupted) return null;
    _interrupted = true;
    final snapshots = <_CellInterruption>[];
    final barriers = <Future<void>>[];
    for (final cell in _cells) {
      cell._autoSwitch.suspend(value: true);
      final room = cell.room;
      if (room == null) continue;
      final session = cell._session;
      final stage = cell._stage;
      final paused =
          session?.state.status == PlaybackStatus.paused || session?.state.status == PlaybackStatus.completed;
      final quality = cell._qualities.elementAtOrNull(cell._qualityIndex) ?? cell._requestedQuality;
      final position = session?.state.position ?? Duration.zero;
      final lineId = session?.state.line?.lineId;
      cell
        .._epoch += 1
        .._opens += 1
        .._switching = false
        .._interruptionNeedsReload = true;
      final hold = session?.beginInterruption();
      if (hold != null) {
        final endObservation = cell._watchJournal?.captureEnd(WatchStopReason.interrupted);
        if (endObservation != null) {
          unawaited(
            hold.barrier.then<void>((_) => endObservation(), onError: (Object _, StackTrace _) => endObservation()),
          );
        }
      }
      snapshots.add(
        _CellInterruption(
          cell: cell,
          epoch: cell._epoch,
          key: room.identityKey,
          session: session,
          token: hold?.token,
          room: room,
          stage: stage,
          paused: paused,
          reload: stage == CellStage.resolving || cell.playing,
          quality: quality,
          position: position,
          lineId: lineId,
        ),
      );
      if (hold != null) barriers.add(hold.barrier);
      if (cell._scope case final scope?) {
        barriers.add(scope.close());
        cell._scope = null;
      }
    }
    final snapshot = _MultiviewInterruption(snapshots);
    _interruptionSnapshot = snapshot;
    for (final cell in _cells) {
      barriers.add(cell._chat.suspend());
    }
    _notify();
    try {
      await Future.wait(barriers);
    } on Object {
      await _restoreInterruption(snapshot, false);
      rethrow;
    }
    Future<void> restore(bool resume) => _restoreInterruption(snapshot, resume);
    return restore;
  }

  Future<void> _restoreInterruption(_MultiviewInterruption snapshot, bool resume) async {
    if (!identical(_interruptionSnapshot, snapshot)) return;
    final pending = <_CellInterruption>[];
    for (final saved in snapshot.cells) {
      final allowed = saved.token == null || saved.session!.endInterruption(saved.token!);
      final cell = saved.cell;
      final current =
          !_disposed &&
          _cells.contains(cell) &&
          cell._epoch == saved.epoch &&
          cell.room?.identityKey == saved.key &&
          identical(cell._session, saved.session);
      if (current &&
          resume &&
          allowed &&
          saved.reload &&
          !_overlay.isHidden(cell) &&
          (mayActInForeground?.call() ?? true)) {
        pending.add(saved);
        _interruptionVolumes[cell] = 0;
        cell._stage = CellStage.resolving;
      } else if (current && !saved.reload) {
        cell._stage = saved.stage;
      }
    }
    final deferred = _deferredAssignments.toList();
    _deferredAssignments.clear();
    _interruptionSnapshot = null;
    _interrupted = false;
    if (_disposed) return;
    try {
      for (final saved in pending) {
        final cell = saved.cell;
        final index = _cells.indexOf(cell);
        if (index < 0 || cell._epoch != saved.epoch || cell.room?.identityKey != saved.key) continue;
        _restoringMediaCells.add(cell);
        await assign(index, saved.room, automatic: true, preferredQuality: saved.quality);
        final session = cell._session;
        if (_disposed ||
            _interrupted ||
            !_cells.contains(cell) ||
            cell._epoch != saved.epoch + 1 ||
            cell.room?.identityKey != saved.key ||
            session == null ||
            !(mayActInForeground?.call() ?? true)) {
          continue;
        }
        if (saved.room.isRecord && saved.position > Duration.zero) await session.seek(saved.position);
        if (saved.lineId case final id?) {
          final sources = session.plan?.sources ?? const <PlaybackSource>[];
          final line = sources.indexWhere((source) => source is LineSource && source.line.lineId == id);
          if (line > 0) await session.selectLine(line);
        }
        if (saved.paused) await session.pause();
        cell._interruptionNeedsReload = false;
      }
      if (resume) {
        for (final cell in deferred) {
          final index = _cells.indexOf(cell);
          final room = cell.room;
          if (index >= 0 && room != null) await assign(index, room);
        }
      }
    } finally {
      _restoringMediaCells.clear();
      _interruptionVolumes.clear();
      if (!_disposed && !_interrupted) {
        for (final cell in _cells) {
          cell._autoSwitch.suspend(value: false);
        }
        _applyVolumes();
        _notify();
        await _syncDanmaku();
      }
    }
  }

  // ---- sound ----

  double _roomVolume(LiveRoom room) {
    final settings = store.settings;
    final saved = <String, double>{
      for (final MapEntry(:key, :value) in settings.get(Settings.roomVolumes).entries)
        if (value is num) key: value.toDouble(),
    };
    return roomVolume(
      platform: room.platform,
      roomId: room.roomId,
      saved: saved,
      globalMute: settings.get(Settings.globalVolumeMute),
      mobile: mobile,
      defaultMobile: settings.get(Settings.defaultMobileVolume),
      defaultDesktop: settings.get(Settings.defaultDesktopVolume),
    );
  }

  double _audibleVolume(MultiviewCell cell) => _overlay.isHidden(cell)
      ? 0
      : _interruptionVolumes[cell] ?? (!_allMuted && (_mixAudio || _cells.indexOf(cell) == _audio) ? cell._volume : 0);

  void _updateMixAudio(bool enabled) {
    if (_disposed || enabled == _mixAudio) return;
    _mixAudio = enabled;
    _applyVolumes();
    _notify();
  }

  /// Persists the opt-in audio mode without rewriting the last arrangement.
  Future<void> _setMixAudio({required bool enabled}) async {
    if (!allowAudioMix || _disposed || enabled == _mixAudio) return;
    await _guard(() async {
      await store.settings.set(Settings.multiviewMixAudio, enabled);
      _updateMixAudio(enabled);
    }, 'multiview audio mode');
  }

  void _applyVolumes() {
    for (final cell in _cells) {
      final session = cell._session;
      if (session != null && cell.playing) unawaited(session.setVolume(_audibleVolume(cell)));
    }
  }

  /// Selects cell [index]; other cells stay audible only in mixed audio mode.
  Future<void> _setAudioFocus(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    _audio = index;
    _applyVolumes();
    _notify();
    unawaited(_syncDanmaku());
  }

  /// Silences every cell, or restores the chosen single/multiple audio mode.
  void _toggleMuteAll() {
    if (_disposed) return;
    _allMuted = !_allMuted;
    _applyVolumes();
    _notify();
  }

  /// Sets the volume of cell [index]; [save] keeps it for the room (the
  /// live room opens with it too). While a slider moves ([save] false) the
  /// page is not told: the slider shows its own value, so the cells and the
  /// picker do not rebuild on every step (docs/A-界面设计/A13-网络电视和多画面界面/A13.2-多画面 性能要点).
  Future<void> _setVolume(int index, double volume, {bool save = false}) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final cell = _cells[index].._volume = volume.isFinite ? volume.clamp(0, 1).toDouble() : 1;
    final session = cell._session;
    if (session != null && cell.playing) await session.setVolume(_audibleVolume(cell));
    if (!save) return;
    _notify();
    final room = cell.room;
    if (room == null) return;
    await _guard(() async {
      final saved = Map<String, Object?>.of(store.settings.get(Settings.roomVolumes));
      saved[roomVolumeKey(room.platform, room.roomId)] = cell._volume;
      await store.settings.set(Settings.roomVolumes, saved);
    }, 'room volume');
  }

  // ---- quality saver ----

  /// Turns the small-cell saver on or off (focus layout); playing small
  /// cells switch at once (3.x `_reconcileSmallCellQualities`).
  Future<void> _setSmallCellsLowQuality({required bool enabled}) async {
    if (_disposed || enabled == _smallCellsLowQuality) return;
    _smallCellsLowQuality = enabled;
    _notify();
    unawaited(_save());
    if (_layout != MultiviewLayout.focus || _overlay.config.enabled) return;
    for (var i = 0; i < _cells.length; i++) {
      if (_disposed) return;
      final cell = _cells[i];
      if (i == _focused || !cell.playing || cell.qualities.isEmpty) continue;
      final target = enabled ? defaultQualityIndex(cell.qualities, '流畅') : _normalQuality(cell);
      if (cell.qualityIndex != target) await _switchQuality(cell, target, manual: false);
    }
  }

  // ---- danmaku ----

  /// Shows or hides the danmaku of the selected cell.
  void _setDanmakuEnabled({required bool enabled}) {
    if (_disposed || enabled == _danmakuEnabled) return;
    _danmakuEnabled = enabled;
    _notify();
    unawaited(_save());
    if (enabled) {
      final room = _cells.isEmpty ? null : _cells[selectedIndex].room;
      if (room != null && !danmakuSupports(room.platform)) toast?.call(i18n('live_play_danmaku_unsupported'));
    }
    unawaited(_syncDanmaku());
  }

  /// Chooses the network/visibility scope without changing audio focus.
  void _setDanmakuScope(MultiviewDanmakuScope scope) {
    if (_disposed || scope == _danmakuScope) return;
    _danmakuScope = scope;
    _notify();
    unawaited(_syncDanmaku());
    unawaited(_save());
  }

  /// Each cell can independently opt out while all-cell scope is active.
  void _setCellDanmakuEnabled(int index, {required bool enabled}) {
    if (_disposed || index < 0 || index >= _cells.length || _cells[index]._danmakuEnabled == enabled) return;
    _cells[index]._danmakuEnabled = enabled;
    _notify();
    unawaited(_syncDanmaku());
    unawaited(_save());
  }

  LiveRoom? _danmakuTargetFor(MultiviewCell cell) {
    if (!_danmakuEnabled ||
        _disposed ||
        _interrupted ||
        !_cells.contains(cell) ||
        _overlay.isHidden(cell) ||
        !cell._danmakuEnabled ||
        !(mayActInForeground?.call() ?? true)) {
      return null;
    }
    if (_danmakuScope == MultiviewDanmakuScope.selected && !identical(cell, _cells[selectedIndex])) return null;
    final room = cell.room;
    if (!cell.playing ||
        room == null ||
        room.danmakuData == null ||
        !danmakuSupports(room.platform) ||
        room.platform == SiteIds.iptv) {
      return null;
    }
    return room;
  }

  /// Reconciles independent cell owners; same keys keep their live connection.
  Future<void> _syncDanmaku() => Future.wait<void>([
    for (final cell in _cells) _guard(() => cell._chat.sync(_danmakuTargetFor(cell)), 'cell danmaku synchronization'),
  ]);

  void _onCellDanmaku(MultiviewCell cell, _CellDanmaku chat, DanmakuEvent event) {
    if (_disposed || event is! DanmakuReceived) return;
    final message = event.message;
    switch (message.type) {
      case LiveMessageType.chat:
        if (chat.filter.accepts(message)) chat.emit(message);
      case LiveMessageType.retraction:
        if (message.data case final LiveRetraction retraction) {
          if (!chat.retractions.isClosed) chat.retractions.add(retraction);
          if (_cells.isNotEmpty && identical(cell, _cells[selectedIndex]) && !_retractions.isClosed) {
            _retractions.add(retraction);
          }
        }
      case LiveMessageType.gift:
        if (store.settings.get(Settings.danmakuShowGifts) && chat.filter.accepts(message)) chat.gifts.add(message);
      case LiveMessageType.roomInfo:
        if (message.data case final LiveRoomInfoUpdate update) {
          final room = cell.room;
          if (room == null) return;
          final key = '${update.broadcastId}:${update.section.name}';
          final previous = cell._roomInfoVersions[key];
          if (previous != null && update.version > 0 && update.version <= previous) return;
          if (cell._roomInfoVersions.length >= 32 && !cell._roomInfoVersions.containsKey(key)) {
            cell._roomInfoVersions.clear();
          }
          cell._roomInfoVersions[key] = update.version;
          cell._room = room.copyWith(broadcastInfo: update.applyTo(room.broadcastInfo));
          _notify();
        }
      case LiveMessageType.online || LiveMessageType.superChat || LiveMessageType.notice:
        return;
    }
  }
}

final class _MultiviewInterruption {
  const new(this.cells);
  final List<_CellInterruption> cells;
}

final class _CellInterruption {
  const new({
    required this.cell,
    required this.epoch,
    required this.key,
    required this.session,
    required this.token,
    required this.room,
    required this.stage,
    required this.paused,
    required this.reload,
    required this.quality,
    required this.position,
    required this.lineId,
  });
  final MultiviewCell cell;
  final int epoch;
  final String key;
  final PlaybackSession? session;
  final Object? token;
  final LiveRoom room;
  final CellStage stage;
  final bool paused;
  final bool reload;
  final LivePlayQuality? quality;
  final Duration position;
  final String? lineId;
}
