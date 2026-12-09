part of 'multiview_page.dart';

extension _MultiviewPageActions on _MultiviewPageState {
  // ---- selection and the picker's target ----

  /// The cell whose controls show: the one tapped or long-pressed last,
  /// else the controller's (the large cell in 1+3, else the audible one).
  int get _selectedIndex {
    final cells = _controller.cells;
    final index = cells.indexWhere(
      (cell) =>
          cell.id == _selectedId && cell.stage != CellStage.empty && _controller.isCellPresented(cells.indexOf(cell)),
    );
    return index >= 0 ? index : _controller.selectedIndex;
  }

  bool get _hasSelection {
    final cells = _controller.cells;
    final index = _selectedIndex;
    return index < cells.length && cells[index].stage != CellStage.empty;
  }

  /// The cell the picker fills: the one the user chose, else the first
  /// empty one, else one that failed or is offline, else the selected one
  /// (its room is replaced, "第 1 格换台").
  int get _targetIndex {
    // A cell panel's direct picker replaces that cell, even while another
    // cell is empty or a previous picker had a different target.
    if (_cellPickerVisible) return _selectedIndex;
    final cells = _controller.cells;
    final chosen = cells.indexWhere((cell) => cell.id == _targetId);
    if (chosen >= 0 && _controller.isCellPresented(chosen)) return chosen;
    final empty = cells.indexWhere(
      (cell) => cell.stage == CellStage.empty && _controller.isCellPresented(cells.indexOf(cell)),
    );
    if (empty >= 0) return empty;
    final assignable = cells.indexWhere((cell) => cell.assignable && _controller.isCellPresented(cells.indexOf(cell)));
    if (assignable >= 0) return assignable;
    return _selectedIndex;
  }

  /// A side panel or a wide upright panel keeps the picker below volume.
  /// Compact upright phones retain the shorter controls-only sheet.
  bool get _cellPickerVisible => _overlay == _Overlay.cell && _arrangement != _Arrangement.portrait;

  /// The picker is on screen (its target cell gets the dashed frame).
  bool get _pickerVisible => switch (_mode) {
    _DisplayMode.normal => switch (_arrangement) {
      _Arrangement.portrait => true,
      _Arrangement.wide => !_folded && _overlay != _Overlay.danmaku,
      _Arrangement.landscape => !_folded && _overlay != _Overlay.danmaku && (_columnPicker || !_hasSelection),
    },
    _ => _overlay == _Overlay.picker || _cellPickerVisible,
  };

  int? _shownIn(LiveRoom room) {
    final index = _controller.indexOfRoom(room);
    return index < 0 ? null : index + 1;
  }

  void _pick(LiveRoom room) {
    final cells = _controller.cells;
    final shown = _controller.indexOfRoom(room);
    if (shown >= 0) {
      // W4: the same stream twice only costs a decoder; select its cell.
      AppNavigator.toast(i18n('multiview_already_shown', args: {'index': '${shown + 1}'}));
      _select(shown);
      return;
    }
    final target = _targetIndex.clamp(0, cells.length - 1);
    final cell = cells[target];
    final smallCell = _controller.layout == MultiviewLayout.focus && target != _controller.focusedIndex;
    unawaited(_controller.assign(target, room));
    _mutate(() {
      // The next empty cell becomes the target, so rooms can be picked in a row.
      _targetId = null;
      if (!smallCell) _selectedId = cell.id;
      // A landscape phone keeps picking while cells are empty, then shows
      // the controls.
      _columnPicker = _controller.cells.any((other) => other.stage == CellStage.empty);
      if (_overlay == _Overlay.picker || _cellPickerVisible) _overlay = _Overlay.none;
    });
  }

  void _select(int index) {
    final cell = _controller.cells[index];
    _mutate(() {
      _selectedId = cell.id;
      _columnPicker = false;
      if (_overlay == _Overlay.picker || _cellPickerVisible) _overlay = _Overlay.none;
    });
    if (!cell.playing) return;
    if (_controller.overlayConfig.enabled) {
      unawaited(_controller.setAudioFocus(index));
    } else if (_controller.layout == MultiviewLayout.focus) {
      unawaited(_controller.promote(index));
    } else {
      unawaited(_controller.setAudioFocus(index));
    }
  }

  bool _remoteSelect(int delta) {
    final playing = _controller.cells.indexed
        .where((entry) => entry.$2.playing && _controller.isCellPresented(entry.$1))
        .map((entry) => entry.$1)
        .toList();
    if (playing.length < 2) return false;
    final at = playing.indexOf(_selectedIndex);
    final target = playing[(at + delta) % playing.length];
    _select(target);
    if (_controller.cells[target].room case final room?) _project(room);
    return true;
  }

  /// Makes cell [index] the picker's target and shows the picker.
  void _openPicker(int index) {
    _mutate(() {
      _targetId = _controller.cells[index].id;
      if (_mode == _DisplayMode.normal) {
        _folded = false;
        _columnPicker = true;
        if (_overlay == _Overlay.danmaku) _overlay = _Overlay.none;
      } else {
        _overlay = _Overlay.picker;
      }
    });
  }

  void _onCellTap(int index) {
    final cell = _controller.cells[index];
    if (cell.stage == CellStage.playing && cell.room != null) _project(cell.room!);
    switch (cell.stage) {
      case CellStage.playing:
        final overlay = _controller.overlayProjection;
        if (overlay != null) {
          _show(cell);
          if (_mode != _DisplayMode.normal && index == overlay.mainIndex) _setChromeVisible(!_barVisible);
          unawaited(_controller.setAudioFocus(index));
          _armChromeTimer();
          return;
        }
        if (_controller.layout == MultiviewLayout.focus) {
          if (_controller.focusedIndex != index) {
            _mutate(() {
              _barVisible = false;
              _selectedId = cell.id;
              _columnPicker = false;
            });
            unawaited(_controller.promote(index));
          } else {
            _mutate(() {
              _selectedId = cell.id;
              _columnPicker = false;
              // c14: the large cell's bar only where the controls are hidden.
              if (_mode != _DisplayMode.normal) _barVisible = !_barVisible;
            });
          }
          _armChromeTimer();
          return;
        }
        if (_mode != _DisplayMode.normal) {
          _mutate(() => _selectedId = cell.id);
          _setChromeVisible(!_barVisible);
        } else {
          _show(cell);
        }
        unawaited(_controller.setAudioFocus(index));
      case CellStage.resolving:
        _show(cell);
      case CellStage.empty || CellStage.offline || CellStage.failed:
        _openPicker(index);
    }
  }

  void _project(LiveRoom room) {
    final display = _projectionDisplay;
    if (display == null) return;
    final channel = _projection ??= ProjectionChannel(ref.read(appServicesProvider).dataRoot);
    unawaited(
      channel.select(ProjectionSelection(room, display: display)).catchError((Object error) {
        if (mounted) AppNavigator.toast(i18n('projection_failed'));
      }),
    );
  }

  Future<void> _toggleProjection() async {
    if (_projectionChoosing) return;
    if (_projectionDisplay != null) {
      await _applyProjection('off');
      return;
    }
    final saved = ref.read(storeProvider).settings.get(Settings.multiviewProjectionDisplay);
    if (saved.isEmpty) {
      await _applyProjection(saved);
      return;
    }
    try {
      if (saved != 'unset' &&
          ref.read(projectionDisplaysProvider)().any((display) => display.persistenceKey == saved)) {
        await _applyProjection(saved);
        return;
      }
    } on Object {
      // A disconnected display must not be silently replaced by another.
    }
    await _chooseProjection();
  }

  Future<void> _chooseProjection() async {
    if (_projectionChoosing) return;
    _projectionChoosing = true;
    try {
      await _chooseProjectionDisplay();
    } finally {
      _projectionChoosing = false;
    }
  }

  Future<void> _applyProjection(String selection) async {
    _mutate(() => _projectionDisplay = selection == 'off' ? null : selection);
    if (selection == 'off') {
      final channel = _projection;
      _projection = null;
      await channel?.close();
    } else if (_hasSelection) {
      final room = _controller.cells[_selectedIndex].room;
      if (room != null) _project(room);
    }
  }

  /// Shows [cell]'s controls (the landscape column leaves the picker).
  void _show(MultiviewCell cell) => _mutate(() {
    _selectedId = cell.id;
    _columnPicker = false;
  });

  /// Long press and right click (3.x's cell menu): the cell's controls, in
  /// place on the page, in a panel in the immersive and fullscreen modes.
  void _onCellLongPress(int index) {
    _mutate(() {
      _selectedId = _controller.cells[index].id;
      if (_mode == _DisplayMode.normal) {
        _columnPicker = false;
        _folded = false;
        if (_overlay == _Overlay.danmaku) _overlay = _Overlay.none;
      } else {
        _overlay = _Overlay.cell;
      }
    });
  }

  void _toggleDanmakuSettings() => _mutate(() {
    _overlay = _overlay == _Overlay.danmaku ? _Overlay.none : _Overlay.danmaku;
    _folded = false;
  });

  Future<void> _openLiveRoom(LiveRoom room) async {
    if (AppNavigator.foregroundRoomOpen case final open?) {
      await open(room);
      return;
    }
    final lease = await PlaybackInterruptionRegistry.instance.acquire();
    try {
      if (!mounted) return;
      await navigateRoomWithRetirement(room).retired;
    } finally {
      await lease.release(resume: mounted && (ModalRoute.isCurrentOf(context) ?? true));
    }
  }

  Future<PlaybackInterruptionRestore?> _suspendPresentation() async {
    if (!mounted || _presentationHeld) return null;
    _presentationHeld = true;
    final mode = _mode;
    final fullscreen = DesktopWindow.fullScreen.value;
    final sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
    Future<void> restore(bool resume) async {
      try {
        bool current() => resume && mounted && !_appHidden && liveRouteObserver.isPageVisible(ModalRoute.of(context));
        if (!current()) return;
        if (_mode != mode) _mutate(() => _mode = mode);
        if (!_mobile) {
          await DesktopWindow.setFullScreen(on: fullscreen);
          return;
        }
        if (mode == _DisplayMode.fullscreen) {
          await SystemUiVisibility.fullscreen();
          if (current()) await ScreenOrientation.landscape();
        } else {
          await SystemUiVisibility.restore();
          if (current()) await ScreenOrientation.restore(sideways: sideways);
        }
      } finally {
        _presentationHeld = false;
      }
    }

    return restore;
  }

  void _setLayout(MultiviewLayout layout) {
    _mutate(() => _barVisible = false);
    _armChromeTimer();
    unawaited(_controller.setLayout(layout));
  }

  /// The rail's cells out of sight ([indexes]); every cell while the app
  /// is hidden. They decode no video (UI_PLAN §9.3).
  void _setOffscreen(Set<int> indexes) {
    _railOffscreen = indexes;
    final cells = _controller.cells;
    _controller.setOffscreen({
      for (final (index, cell) in cells.indexed)
        if (_appHidden || indexes.contains(index)) cell.id,
    });
  }

  void _setAppHidden(bool hidden) {
    if (hidden == _appHidden) return;
    _appHidden = hidden;
    _foregroundPolicyChanged();
    _setOffscreen(_railOffscreen);
  }
}
