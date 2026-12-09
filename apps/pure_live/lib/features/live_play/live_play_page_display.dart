part of 'live_play_page.dart';

extension _LivePlayPageDisplay on _LivePlayPageState {
  /// Whether the stream is laid out as portrait: the room's orientation
  /// choice over what the player found, with portrait adaptation on.
  bool _portraitStream(_LayoutSettings settings) =>
      settings.adaptation &&
      isPortraitLayout(_orientation?.value ?? RoomOrientation.automatic, detected: _detectedPortrait.value);

  _LayoutSettings _layoutSettings() => (
    adaptation: ref.read(storeProvider).settings.get(Settings.enablePortraitStreamAdaptation),
    adaptiveHeight: ref.read(storeProvider).settings.get(Settings.portraitAdaptiveHeight),
    mode: ref.read(storeProvider).settings.get(Settings.portraitLayoutMode),
    policy: ref.read(storeProvider).settings.get(Settings.portraitFullscreenPolicy),
    collapsed: ref.read(storeProvider).settings.get(Settings.livePlayChatCollapsed),
    wideFooter: ref.read(storeProvider).settings.get(Settings.livePlayWideFooter),
    pickersInVideo: ref.read(storeProvider).settings.get(Settings.livePlayPickersInVideo),
    swipe: ref.read(storeProvider).settings.get(Settings.portraitFullscreenSwipeSwitch),
  );

  /// Enters fullscreen: the portrait fullscreen for a portrait stream on a
  /// phone (U.2b change 5, whatever the room layout), else the landscape
  /// one; [landscape] forces a one-off landscape fullscreen ("横屏全屏") that
  /// turns the phone back upright when it ends.
  Future<void> _enterFullscreen({bool landscape = false}) async {
    if (_display != RoomDisplay.inline && _display != RoomDisplay.windowFullscreen) return;
    final settings = _layoutSettings();
    final orientation = FullscreenOrientation.of(settings.policy);
    final mobile = _platform.mobile;
    final portrait =
        !landscape &&
        portraitFullscreenEligible(
          mobile: mobile,
          portraitStream: _portraitStream(settings),
          adaptation: settings.adaptation,
          policy: settings.policy,
        );
    _mutate(() {
      _display = portrait ? RoomDisplay.portraitFullscreen : RoomDisplay.fullscreen;
      _entryHint = portrait;
    });
    if (!mobile) {
      // The whole window on desktops (3.x `WindowHelper`; window_manager).
      await DesktopWindow.setFullScreen(on: true);
      return;
    }
    _restorePortrait = landscape;
    _sidewaysBefore = mounted && MediaQuery.orientationOf(context) == Orientation.landscape;
    await SystemUiVisibility.fullscreen();
    if (portrait) {
      await ScreenOrientation.portrait();
    } else if (!landscape && orientation == FullscreenOrientation.followSystem) {
      await ScreenOrientation.free();
    } else {
      await ScreenOrientation.landscape();
    }
  }

  /// The portrait room's panel pulled down or its handle tapped: the
  /// portrait fullscreen, whatever the fullscreen orientation setting (3.x
  /// `enterPortraitFullScreen`).
  Future<void> _enterPortraitFullscreen() async {
    if (_display != RoomDisplay.inline || !_platform.mobile) return;
    _mutate(() {
      _display = RoomDisplay.portraitFullscreen;
      _entryHint = true;
    });
    _restorePortrait = false;
    _sidewaysBefore = mounted && MediaQuery.orientationOf(context) == Orientation.landscape;
    await SystemUiVisibility.fullscreen();
    await ScreenOrientation.portrait();
  }

  /// The window went into or out of the screen's full screen by itself
  /// (A18.2 c8): leaving it any way (the Mac's green button, ⌃⌘F, Esc of
  /// the system) leaves the room's full screen too; on a Mac the green
  /// button in the room fills the screen with the picture, as the room's
  /// full screen button does.
  void _handleWindowFullScreenChanged() {
    if (!mounted || !_platform.desktop || _presentationHeld) return;
    final on = DesktopWindow.fullScreen.value;
    final filling = _display == RoomDisplay.fullscreen || _display == RoomDisplay.portraitFullscreen;
    if (!on && filling) {
      _mutate(() {
        _display = RoomDisplay.inline;
        _entryHint = false;
      });
    } else if (on &&
        _display == RoomDisplay.inline &&
        DesktopWindow.macStyle &&
        (ModalRoute.isCurrentOf(context) ?? true)) {
      _mutate(() => _display = RoomDisplay.fullscreen);
    }
  }

  /// Hands the room to the in-app floating window as the page begins to
  /// close (A07.25 M1): the window comes out of the picture and goes to its
  /// corner while the page leaves under it (the page goes on drawing the
  /// same player until it is gone). Waiting for the page's end would show the
  /// picture again where it was after the page had slid away.
  void _handOver() {
    final runtime = _runtime;
    if (_handedOver || !mounted || runtime == null) return;
    final floating = FloatingRoom.instance;
    final float =
        _intoMini ||
        _intoOverlay ||
        shouldFloatOnLeave(
          enabled: _settings.get(Settings.floatPlay),
          stage: runtime.controller.stage,
          suppressed:
              _closingOnPurpose ||
              (widget.route.arguments is LiveRoomArgs && (widget.route.arguments! as LiveRoomArgs).appointment),
          topRoute: liveRouteObserver.currentRoute.value,
        );
    if (!float || !floating.canShow) return;
    _handedOver = true;
    floating.show(runtime, from: _leavingPicture);
  }

  /// The mini window button (A07.25 c7): the room shrinks into the in-app
  /// floating window and the page before it shows; the app stays.
  void _shrinkToMini() {
    if (!mounted) return;
    _intoMini = true;
    _leavingPicture = _mini?.pictureRect;
    _handOver();
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      AppNavigator.offAllNamed(RoutePath.kInitial);
    }
  }

  /// The app's floating window over other apps showed while this room was
  /// on top (A07.25): the room goes on in the in-app floating window, which
  /// fills it, and this page opens again when the app comes back.
  void _handleOverlayShown() {
    if (!mounted || !OverlayWindow.active.value || _intoOverlay) return;
    final runtime = _runtime;
    if (!(ModalRoute.isCurrentOf(context) ?? false) || runtime == null || FloatingRoom.instance.runtime != null) {
      return;
    }
    _intoOverlay = true;
    _leavingPicture = null;
    OverlayWindow.fromRoomPage = runtime.controller.room;
    AppNavigator.back<void>();
  }

  /// Back to the room page.
  Future<void> _exitFullscreen() async {
    final was = _display;
    if (was == RoomDisplay.inline) return;
    _mutate(() {
      _display = RoomDisplay.inline;
      _entryHint = false;
    });
    if (was == RoomDisplay.windowFullscreen) return;
    if (_platform.desktop) {
      await DesktopWindow.setFullScreen(on: false);
      return;
    }
    final upright = _restorePortrait;
    _restorePortrait = false;
    await _restoreSystemUi(upright: upright);
  }

  /// The system bars back; the phone upright first while auto-rotate is off,
  /// [upright] whatever (O05.3; 3.x `exitFullscreenWithOrientationRestore`).
  Future<void> _restoreSystemUi({bool upright = false}) async {
    await SystemUiVisibility.restore();
    await ScreenOrientation.restore(upright: upright, sideways: _sidewaysBefore);
  }

  /// The fullscreen button, double tap and F; in the in-window fullscreen
  /// they leave it (3.x).
  void _toggleFullscreen() => unawaited(_display == RoomDisplay.inline ? _enterFullscreen() : _exitFullscreen());

  /// Windows middle click switches the system fullscreen independently of
  /// the in-window layout; F and double tap keep their existing behavior.
  void _toggleSystemFullscreen() =>
      unawaited(_display == RoomDisplay.fullscreen ? _exitFullscreen() : _enterFullscreen());

  /// Desktops: the in-window fullscreen (3.x `toggleWindowFullScreen`).
  void _toggleWindowFullscreen() {
    if (_display == RoomDisplay.windowFullscreen) {
      unawaited(_exitFullscreen());
    } else if (_display == RoomDisplay.inline) {
      _mutate(() => _display = RoomDisplay.windowFullscreen);
    }
  }

  void _toggleChat(bool collapsed) =>
      unawaited(ref.read(storeProvider).settings.set(Settings.livePlayChatCollapsed, !collapsed));

  void _toggleDetails() {
    _panels.close();
    _mutate(() => _details = !_details);
  }

  void _openDetails() {
    _panels.close();
    if (!_details) _mutate(() => _details = true);
  }

  void _closeDetails() {
    if (_details) _mutate(() => _details = false);
  }

  /// Whether back closes the room: nothing of the room's own is open.
  bool get _poppable =>
      _display == RoomDisplay.inline && !_details && _panels.value == null && !(_mini?.desktop ?? false);

  /// Android's back held by the room (F.1c, 3.x `LivePlayBackScope`): a
  /// dialog or sheet over the room closes first; then the room's own chain
  /// ([_back]); else the room closes, or the app goes back to the system
  /// when the room is the first page.
  Future<void> _nativeBack() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (ModalRoute.of(context)?.isCurrent == false) {
      await navigator.maybePop();
      return;
    }
    if (!_poppable) {
      _back();
      return;
    }
    if (!await navigator.maybePop()) await SystemNavigator.pop();
  }

  /// Back and Esc: a panel first, then the fullscreen, then the details,
  /// then the room.
  void _back() {
    final mini = _mini;
    if (mini != null && mini.desktop) {
      unawaited(mini.backToRoom());
    } else if (_panels.value != null) {
      _panels.close();
    } else if (_replayRemote.cancelInteraction()) {
      _roomKeys.requestFocus();
    } else if (_display != RoomDisplay.inline) {
      unawaited(_exitFullscreen());
    } else if (_details) {
      _closeDetails();
    }
  }

  /// The guide button and the replay mark (U.2g 按钮 8, 11): in fullscreen
  /// the guide opens on the right; on a wide window a folded column
  /// unfolds; then the guide scrolls to the programme being watched.
  void _revealGuide() {
    if (_display != RoomDisplay.inline) {
      _panels.open(RoomPanelKind.guide);
    } else if (_guideFolded) {
      _mutate(() => _guideFolded = false);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _guideReveal.value++;
    });
  }

  void _closeReplayPanel() {
    _panels.close();
    _roomKeys.requestFocus();
  }

  KeyEventResult _roomShortcut(FocusNode node, KeyEvent event) {
    final controller = _controller;
    final directionalReplay =
        controller?.isArchive == true && MediaQuery.navigationModeOf(context) == NavigationMode.directional;
    if (directionalReplay && ModalRoute.of(context)?.isCurrent == true) {
      final key = event.logicalKey;
      if (_panels.value != null) {
        if (event is KeyDownEvent &&
            {LogicalKeyboardKey.escape, LogicalKeyboardKey.goBack, LogicalKeyboardKey.contextMenu}.contains(key)) {
          _closeReplayPanel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent &&
          (key == LogicalKeyboardKey.contextMenu ||
              node.hasPrimaryFocus && {LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.arrowDown}.contains(key))) {
        _panels.open(RoomPanelKind.archiveCatalog);
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          {LogicalKeyboardKey.escape, LogicalKeyboardKey.goBack}.contains(key) &&
          _replayRemote.cancelInteraction()) {
        _roomKeys.requestFocus();
        return KeyEventResult.handled;
      }
      final handled = _replayRemote.handle(event, surfaceFocused: node.hasPrimaryFocus);
      if (handled == KeyEventResult.handled) return handled;
    }

    if (event is KeyDownEvent &&
        _controller?.isArchive == true &&
        node.hasPrimaryFocus &&
        {LogicalKeyboardKey.select, LogicalKeyboardKey.enter}.contains(event.logicalKey)) {
      unawaited(_controller!.togglePlayback());
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyM) return KeyEventResult.ignored;
    if (ModalRoute.of(context)?.isCurrent != true) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isAltPressed || keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.widget is EditableText || focused?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    if (controller == null) return KeyEventResult.ignored;
    unawaited(controller.toggleMute());
    return KeyEventResult.handled;
  }
}
