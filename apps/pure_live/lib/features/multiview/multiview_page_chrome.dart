part of 'multiview_page.dart';

extension _MultiviewPageChrome on _MultiviewPageState {
  // ---- display modes and leaving ----

  /// Closes what is open, one step at a time (7. 返回链): a panel, the
  /// landscape column's picker, the immersive or fullscreen mode. False when
  /// nothing was open.
  bool _stepBack() {
    if (_overlay != _Overlay.none) {
      _closeOverlay();
      return true;
    }
    if (_mode == _DisplayMode.normal && _arrangement == _Arrangement.landscape && _columnPicker && _hasSelection) {
      _mutate(() => _columnPicker = false);
      return true;
    }
    if (_mode != _DisplayMode.normal) {
      unawaited(_setMode(_DisplayMode.normal));
      return true;
    }
    return false;
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape) return _stepBack();
    if (_overlay != _Overlay.none) return false;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isAltPressed || keyboard.isShiftPressed) {
      return false;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.widget is EditableText || focused?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return false;
    }
    if (const [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
    ].contains(event.logicalKey)) {
      _keyboardChromeFocus = true;
      _armChromeTimer();
    }
    if (event.logicalKey == LogicalKeyboardKey.keyM) {
      _controller.toggleMuteAll();
    } else if (event.logicalKey == LogicalKeyboardKey.keyF || event.logicalKey == LogicalKeyboardKey.f11) {
      unawaited(_setMode(_mode == _DisplayMode.fullscreen ? _DisplayMode.normal : _DisplayMode.fullscreen));
    } else if (event.logicalKey == LogicalKeyboardKey.keyI) {
      unawaited(_setMode(_mode == _DisplayMode.immersive ? _DisplayMode.normal : _DisplayMode.immersive));
    } else {
      return false;
    }
    return true;
  }

  void _setChromeVisible(bool visible) {
    if (!mounted) return;
    _mutate(() => _barVisible = visible);
    _armChromeTimer();
  }

  void _closeOverlay() {
    if (!mounted) return;
    _mutate(() => _overlay = _Overlay.none);
    _armChromeTimer();
  }

  void _onChromeMenu(bool open) {
    if (!mounted) return;
    _chromeMenus = (_chromeMenus + (open ? 1 : -1)).clamp(0, 8);
    _armChromeTimer();
  }

  void _onChromePointer(int pointer, {required bool down}) {
    _keyboardChromeFocus = false;
    if (down) {
      _chromePointers.add(pointer);
    } else {
      _chromePointers.remove(pointer);
    }
    _wakePointer();
    _armChromeTimer();
  }

  void _wakePointer({bool arm = true}) {
    _pointerIdleTimer?.cancel();
    _pointerIdleTimer = null;
    if (_pointerIdle && mounted) {
      _mutate(() => _pointerIdle = false);
    } else {
      _pointerIdle = false;
    }
    if (arm) _armPointerIdleTimer();
  }

  void _armPointerIdleTimer() {
    _pointerIdleTimer?.cancel();
    _pointerIdleTimer = null;
    if (!mounted || _mobile || _mode == _DisplayMode.normal || _holdingChrome) return;
    _pointerIdleTimer = Timer(const Duration(seconds: 3), () {
      _pointerIdleTimer = null;
      if (!mounted || _mobile || _mode == _DisplayMode.normal || _holdingChrome) return;
      if (!_pointerIdle) _mutate(() => _pointerIdle = true);
    });
  }

  bool get _holdingChrome {
    if (_overlay != _Overlay.none ||
        _pointerOverChrome ||
        _pointerOverFocusControls ||
        _chromePointers.isNotEmpty ||
        _chromeMenus > 0 ||
        ModalRoute.of(context)?.isCurrent == false) {
      return true;
    }
    // A mouse click may leave a button focused after the pointer leaves.
    // Only actual keyboard navigation should pin controls through focus.
    if (!_keyboardChromeFocus) return false;
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.findAncestorWidgetOfExactType<_BareControlCapsule>() != null ||
        focused?.findAncestorWidgetOfExactType<FocusControlBar>() != null ||
        focused?.findAncestorWidgetOfExactType<RecordButton>() != null;
  }

  void _armChromeTimer() {
    _chromeTimer?.cancel();
    _chromeTimer = null;
    if (!mounted) return;
    if (_mode == _DisplayMode.normal || _holdingChrome) {
      _wakePointer(arm: false);
    } else if (!_pointerIdle && _pointerIdleTimer == null) {
      _armPointerIdleTimer();
    }
    if (!_barVisible) _pointerOverFocusControls = false;
    if (_mode == _DisplayMode.normal || !_barVisible) return;
    final focus = _controller.layout == MultiviewLayout.focus || _controller.overlayConfig.enabled;
    if (!focus && !ref.read(storeProvider).settings.get(Settings.multiviewAutoHideControls)) return;
    if (_holdingChrome) return;
    // The main picture's transport is transient even when the optional
    // corner controls keep their original, default-visible preference.
    _chromeTimer = Timer(Duration(seconds: focus ? 3 : 5), () {
      _chromeTimer = null;
      if (!mounted || _mode == _DisplayMode.normal || _holdingChrome) return;
      _setChromeVisible(false);
    });
  }

  Future<void> _setMode(_DisplayMode mode) async {
    if (!mounted || mode == _mode) return;
    final previous = _mode;
    if (mode == _DisplayMode.fullscreen) {
      _sidewaysBefore = MediaQuery.orientationOf(context) == Orientation.landscape;
    }
    _mutate(() {
      _mode = mode;
      _pointerIdle = false;
      _pointerOverChrome = false;
      _pointerOverFocusControls = false;
      _chromePointers.clear();
      _chromeMenus = 0;
      _keyboardChromeFocus = false;
      _overlay = _Overlay.none;
      _barVisible =
          mode != _DisplayMode.normal &&
          _controller.layout != MultiviewLayout.focus &&
          !_controller.overlayConfig.enabled;
    });
    _armChromeTimer();
    _armPointerIdleTimer();
    if (!_mobile) {
      // The whole window on desktops (window_manager).
      if (mode == _DisplayMode.fullscreen || previous == _DisplayMode.fullscreen) {
        await DesktopWindow.setFullScreen(on: mode == _DisplayMode.fullscreen);
      }
      return;
    }
    try {
      if (mode == _DisplayMode.fullscreen) {
        await SystemUiVisibility.fullscreen();
        await ScreenOrientation.landscape();
      } else if (previous == _DisplayMode.fullscreen) {
        await _restoreSystemUi();
      }
    } on Object {
      // The page keeps working without the system bars change.
    }
  }

  /// The system bars back; the phone upright first while auto-rotate is off
  /// (O05.3).
  Future<void> _restoreSystemUi() async {
    await SystemUiVisibility.restore();
    await ScreenOrientation.restore(sideways: _sidewaysBefore);
  }

  void _onBack(bool didPop) {
    if (didPop || _stepBack()) return;
    unawaited(_exitSafely());
  }

  /// Takes every video off the screen, lets two frames pass, then closes
  /// (3.x: the compositor must not draw a texture the engine is releasing).
  Future<void> _exitSafely() async {
    if (_exiting) return;
    _mutate(() => _exiting = true);
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final popped = await Navigator.of(context).maybePop();
    // Nothing to go back to (the first page): show the videos again.
    if (!popped && mounted) _mutate(() => _exiting = false);
  }
}
