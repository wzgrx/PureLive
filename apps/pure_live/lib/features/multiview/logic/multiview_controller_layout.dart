part of 'multiview_controller.dart';

extension _MultiviewControllerLayout on MultiviewController {
  /// Changes only layout geometry; source scaling remains a per-cell choice.
  void _setFillAvailable({required bool enabled}) {
    if (_disposed || _fillAvailable == enabled) return;
    _fillAvailable = enabled;
    _notify();
    unawaited(_save());
  }

  /// Geometry-only layout opt-in; it never calls the old shrinking setLayout.
  Future<void> _setOverlayEnabled({required bool enabled}) async {
    var next = _overlay.config.copyWith(enabled: enabled);
    if (enabled && !_overlay.initialized) {
      final main = selectedIndex;
      final before = next.mainIndex;
      next = next.copyWith(
        mainIndex: main,
        slots: [
          for (final slot in next.slots)
            if (slot.cellIndex == main) slot.copyWith(cellIndex: before) else slot,
        ],
      );
    }
    await _overlay.setConfig(next);
  }

  /// Changes geometry without reopening or replacing the native session.
  void _setCellFit(int index, int? value) {
    if (_disposed || index < 0 || index >= _cells.length) return;
    final fit = value == null ? null : Settings.videoFitIndex.read(value);
    if (_cells[index]._fitIndex == fit) return;
    _cells[index]._fitIndex = fit;
    _notify();
    unawaited(_save());
  }

  // ---- layout ----

  /// Changes the arrangement (3.x `setLayout`): cells beyond the new size are
  /// released; the first ones keep playing.
  Future<void> _setLayout(MultiviewLayout next, {bool save = true}) async {
    if (_disposed || next.capacity > maxCells) return;
    if (_overlay.config.enabled) {
      _layout = next;
      while (_cells.length < next.capacity) {
        _cells.add(_newCell());
      }
      await _overlay.setConfig(_overlay.config.copyWith(enabled: false), save: save);
      return;
    }
    if (next == _layout) return;
    final capacity = next.capacity;
    final removed = _cells.length > capacity ? _cells.sublist(capacity) : const <MultiviewCell>[];
    if (removed.isNotEmpty) _cells.removeRange(capacity, _cells.length);
    while (_cells.length < capacity) {
      _cells.add(_newCell());
    }
    _layout = next;
    // Keep the selected cell large; the explicit audio mode controls small cells.
    if (next == MultiviewLayout.focus) _focused = _audio.clamp(0, capacity - 1);
    if (_focused >= capacity) _focused = capacity - 1;
    if (_audio >= capacity) _refocus(fallback: 0);
    _notify();
    unawaited(_syncDanmaku());
    if (save) unawaited(_save());
    await Future.wait(removed.map(_release));
    await _overlay.reconcile();
  }

  /// Adds an empty small cell to the focus layout.
  void _addCell() {
    if (!canAddCell) return;
    _cells.add(_newCell());
    _notify();
  }

  /// Shows cell [index] large in the focus layout; its sound plays. With
  /// [smallCellsLowQuality] the new large cell gets the normal quality and
  /// the previous one the lowest (3.x `promoteCell`).
  Future<void> _promote(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    if (_overlay.config.enabled) {
      await _overlay.setMain(index);
      return;
    }
    final previous = _focused;
    _focused = index;
    await setAudioFocus(index);
    if (_disposed || !_smallCellsLowQuality || _layout != MultiviewLayout.focus || index >= _cells.length) return;
    final promoted = _cells[index];
    final normal = _normalQuality(promoted);
    if (promoted.playing && promoted.qualityIndex != normal) await _switchQuality(promoted, normal, manual: false);
    if (_disposed || previous == index || previous < 0 || previous >= _cells.length) return;
    final demoted = _cells[previous];
    if (demoted.playing && demoted.qualityIndex != demoted.qualities.length - 1) {
      await _switchQuality(demoted, demoted.qualities.length - 1, manual: false);
    }
  }

  /// The cell that already shows [room], or -1.
  int _indexOfRoom(LiveRoom room) =>
      _cells.indexWhere((cell) => cell.stage != CellStage.empty && (cell.room?.hasSameIdentity(room) ?? false));

  /// The cells whose video is out of sight ([MultiviewCell.offscreen], by
  /// [MultiviewCell.id]); the others are on screen. A cell out of sight
  /// stops decoding its video and its stalled-picture watchdog (UI_PLAN
  /// §9.3, 3.x `focus_rail_visibility.dart`); its sound, if any, goes on.
  void _setOffscreen(Set<int> ids) {
    if (_disposed) return;
    for (final cell in _cells) {
      final offscreen = ids.contains(cell.id);
      if (offscreen == cell._offscreen) continue;
      cell._offscreen = offscreen;
      final session = cell._session;
      if (session == null) continue;
      final suppressed = offscreen || _overlay.isHidden(cell);
      session.setPresentationVisible(visible: !suppressed);
      if (cell.playing) unawaited(_guard(() => session.setAudioOnly(enabled: suppressed), 'video output'));
    }
  }

  /// Empties cell [index] and releases its player (3.x `removeCell`).
  Future<void> _remove(int index) async {
    if (_disposed || index < 0 || index >= _cells.length) return;
    if (!_restoring) _savedRooms = const [];
    final cell = _cells[index];
    final session = _clear(cell);
    if (_audio == index) _refocus(fallback: index);
    if (_focused == index) _focused = _firstPlaying() ?? 0;
    _notify();
    unawaited(_syncDanmaku());
    unawaited(_save());
    if (session != null) await session.dispose();
  }

  PlaybackSession? _clear(MultiviewCell cell) {
    _overlay.forget(cell);
    _closeWatchJournal(cell);
    cell._autoSwitch.clear();
    unawaited(cell._chat.suspend());
    cell._cancelAutoPlayback();
    cell._epoch++;
    cell._scope?.cancel();
    cell._scope = null;
    _deferredAssignments.remove(cell);
    final session = cell._session;
    cell
      .._requestedQuality = null
      .._interruptionNeedsReload = false
      .._session = null
      .._room = null
      .._site = null
      .._stage = CellStage.empty
      .._failure = null
      .._qualities = const []
      .._qualityIndex = 0
      .._switching = false;
    return session;
  }

  Future<void> _release(MultiviewCell cell) async {
    final session = _clear(cell);
    cell._autoSwitch.dispose();
    await Future.wait<void>([cell._chat.dispose(), if (session != null) session.dispose()]);
  }

  int? _firstPlaying() {
    final index = _cells.indexWhere((cell) => cell.playing);
    return index < 0 ? null : index;
  }

  void _refocus({required int fallback}) {
    final target = _firstPlaying();
    if (target != null) {
      unawaited(setAudioFocus(target));
    } else {
      _audio = fallback.clamp(0, math.max(0, _cells.length - 1));
    }
  }
}
