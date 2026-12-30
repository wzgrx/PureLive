part of 'live_play_page.dart';

extension _LivePlayPageLayouts on _LivePlayPageState {
  Widget _page(BuildContext context, LiveRoomController controller, _LayoutSettings settings) {
    final page = PopScope(
      canPop: _poppable,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          // A07.25 M1: where the picture is, while it still is; the window
          // takes over once the page below is known (the next frame).
          _leavingPicture ??= _mini?.pictureRect;
          SchedulerBinding.instance.addPostFrameCallback((_) => _handOver());
        } else {
          _back();
        }
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _back,
          const SingleActivator(LogicalKeyboardKey.keyF, includeRepeats: false): () {
            if (!(_mini?.desktop ?? false)) _toggleFullscreen();
          },
          const SingleActivator(LogicalKeyboardKey.f11, includeRepeats: false): () {
            if (!(_mini?.desktop ?? false)) _toggleSystemFullscreen();
          },
          const SingleActivator(LogicalKeyboardKey.space): () => unawaited(controller.togglePlayback()),
          // 3.x `VideoKeyboard`: arrows change the room's volume, R reloads.
          if (!(controller.isArchive && MediaQuery.navigationModeOf(context) == NavigationMode.directional)) ...{
            const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                unawaited(controller.setVolume(controller.volume + 0.05, save: true)),
            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                unawaited(controller.setVolume(controller.volume - 0.05, save: true)),
          },
          const SingleActivator(LogicalKeyboardKey.keyR): () => unawaited(controller.load()),
          // F.1d: a keyboard's media keys (3.x `VideoKeyboard`).
          const SingleActivator(LogicalKeyboardKey.mediaPlay): () => unawaited(controller.session.resume()),
          const SingleActivator(LogicalKeyboardKey.mediaPause): () => unawaited(controller.session.pause()),
          const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () => unawaited(controller.togglePlayback()),
        },
        child: Focus(
          focusNode: _roomKeys,
          autofocus: true,
          onKeyEvent: _roomShortcut,
          // iOS's back swipe is off while the room holds its back (A18.1 c3).
          child: EdgeSwipeBack(
            enabled: defaultTargetPlatform == TargetPlatform.iOS && !_poppable && !_pip,
            onBack: _back,
            child: _pip
                ? _player(controller, settings, arrangement: ControlsArrangement.inline)
                : _display == RoomDisplay.inline
                ? _buildInline(context, controller, settings)
                : _buildFullscreen(controller, settings),
          ),
        ),
      ),
    );
    return PlaybackKeyboardScope(child: page);
  }

  Widget _player(
    LiveRoomController controller,
    _LayoutSettings settings, {
    required ControlsArrangement arrangement,
    PicturePresentation presentation = PicturePresentation.plain,
    double covered = 0,
    WideBarActions? wide,
    VoidCallback? onBack,
    RoomSwipeController? swipe,
    Widget? edge,
    VoidCallback? onTitle,
    bool pickersInBar = false,
    bool replayActionsInBar = false,
    Alignment alignment = Alignment.center,
  }) => RoomPlayer(
    key: _playerKey,
    controller: controller,
    display: _display,
    arrangement: arrangement,
    platform: _platform,
    pip: _pip,
    portraitStream: _portraitStream(settings),
    presentation: presentation,
    overlayBottom: covered,
    wide: wide,
    orientation: _orientation!,
    reconnect: _reconnect,
    onToggleFullscreen: _toggleFullscreen,
    onWindowFullscreen: _platform.desktop ? _toggleWindowFullscreen : null,
    onSystemFullscreen: _platform.platform == TargetPlatform.windows ? _toggleSystemFullscreen : null,
    onBack: onBack ?? () => unawaited(_exitFullscreen()),
    onSwipeUp: _display == RoomDisplay.portraitFullscreen ? () => unawaited(_exitFullscreen()) : null,
    entryHint: _entryHint,
    onOpenGuide: _revealGuide,
    swipe: swipe,
    edge: edge,
    onTitle: onTitle,
    pickersInBar: pickersInBar,
    replayActionsInBar: replayActionsInBar,
    replayRemote: _replayRemote,
    alignment: alignment,
  );

  Widget _buildFullscreen(LiveRoomController controller, _LayoutSettings settings) =>
      _toastsAboveBars(_fullscreen(controller, settings));

  // The keyboard's height is read above the Scaffold, whose body no longer
  // sees it (A07.18).
  Widget _fullscreen(LiveRoomController controller, _LayoutSettings settings) => Builder(
    builder: (context) => _fullscreenScaffold(controller, settings, keyboard: MediaQuery.viewInsetsOf(context).bottom),
  );

  Widget _fullscreenScaffold(LiveRoomController controller, _LayoutSettings settings, {required double keyboard}) =>
      Builder(
        builder: (context) {
          final darkOverlay = LiveTheme.forcedDarkOverlay(context);
          final darkTheme = darkOverlay.copyWith(
            snackBarTheme: darkOverlay.snackBarTheme.copyWith(
              insetPadding: Theme.of(context).snackBarTheme.insetPadding,
            ),
          );
          return Theme(
            data: darkTheme,
            child: Scaffold(
              backgroundColor: OnVideoColors.ground,
              body: LayoutBuilder(
                builder: (context, constraints) {
                  final arrangement = controlsArrangement(
                    display: _display,
                    page: RoomPageLayout.landscape,
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    mobile: _platform.mobile,
                  );
                  final portrait = _portraitStream(settings);
                  final upright = arrangement == ControlsArrangement.portraitFullscreen;
                  // U.2b2: the portrait fullscreen swipes through the list the room
                  // came from, with its setting on.
                  final playlist = _playlist;
                  final swipe =
                      upright &&
                          _display == RoomDisplay.portraitFullscreen &&
                          settings.swipe &&
                          _platform.mobile &&
                          playlist != null &&
                          playlist.swipeable
                      ? (_swipe..neighbours(previous: playlist.neighbour(-1), next: playlist.neighbour(1)))
                      : null;
                  final player = _player(
                    controller,
                    settings,
                    arrangement: arrangement,
                    presentation: portrait
                        ? (upright ? PicturePresentation.portraitModes : PicturePresentation.ambient)
                        // A landscape stream in the portrait fullscreen (swiped to, or
                        // forced landscape) sits in the middle over the ambient
                        // background (U.2b2).
                        : _display == RoomDisplay.portraitFullscreen && upright
                        ? PicturePresentation.ambient
                        : PicturePresentation.plain,
                    swipe: swipe,
                  );
                  final picture = swipe == null
                      ? player
                      : RoomSwipeStage(key: const ValueKey('live-play-swipe-stage'), controller: swipe, child: player);
                  // Panels in the portrait fullscreen rise from the bottom (U.2b →
                  // U.2f), elsewhere they come in from the right.
                  return upright
                      ? _withPanelAtBottom(controller, picture, keyboard: keyboard, fullscreen: true)
                      : _withSidePanel(controller, picture, fullscreen: true);
                },
              ),
            ),
          );
        },
      );

  /// The details over [below] (the chat), sliding in unless the system asks
  /// for less motion.
  Widget _withDetails(LiveRoomController controller, Widget below, {bool showReplayEntry = true}) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        below,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          reverseDuration: const Duration(milliseconds: 160),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: still
                ? child
                : SlideTransition(
                    position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(animation),
                    child: child,
                  ),
          ),
          child: _details
              ? RoomDetailsPanel(
                  key: const ValueKey('details'),
                  controller: controller,
                  showReplayEntry: showReplayEntry,
                  onClose: _closeDetails,
                  onSwitchRoom: _pickRoom,
                )
              : const SizedBox.shrink(key: ValueKey('no-details')),
        ),
      ],
    );
  }

  /// The chat with the details over it; with [composerCollapsed] the local
  /// composer is a star on the chat list (the portrait room's panel, A07.17
  /// c3). Live rooms retire the redundant 48 px info bar (RM-005 / RM-010)
  /// because heat/uptime/details live in [RoomHeader] and quality/line live
  /// in the dark video bar; archive rooms keep [RoomReplayInfo].
  Widget _chatColumn(
    LiveRoomController controller, {
    bool composerCollapsed = false,
    bool pickersInVideo = true,
    bool showReplayEntry = true,
    bool onScreen = true,
  }) => ListenableSelector<bool>(
    listenable: controller,
    selector: () => controller.isArchive,
    builder: (context, archive, _) => Column(
      children: [
        if (archive) ...[
          RoomReplayInfo(controller: controller, showPickers: !pickersInVideo),
          const Divider(height: 1),
        ],
        Expanded(
          child: _withDetails(
            controller,
            ChatPanel(
              controller: controller,
              detailsOpen: _details,
              memory: _memory,
              composerCollapsed: composerCollapsed,
              visible: onScreen,
            ),
            showReplayEntry: showReplayEntry,
          ),
        ),
      ],
    ),
  );

  Widget _buildInline(BuildContext context, LiveRoomController controller, _LayoutSettings settings) => LayoutBuilder(
    builder: (context, page) {
      final opaqueBackground = CustomBackgroundFrame.baseBackgroundColorOf(context);
      if (controller.isArchive && page.maxHeight < 300 && page.maxWidth < 600 && page.maxWidth > page.maxHeight) {
        return Scaffold(
          backgroundColor: opaqueBackground,
          body: SafeArea(
            child: _withSidePanel(
              controller,
              _player(controller, settings, arrangement: ControlsArrangement.landscape, onBack: _back),
            ),
          ),
        );
      }
      final portrait = _portraitStream(settings);
      // Above the Scaffold, whose body no longer sees it (A07.18).
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final layout = roomPageLayout(
        width: page.maxWidth,
        height: page.maxHeight,
        mobile: _platform.mobile,
        portraitPanel: portraitPanelEligible(
          portraitStream: portrait,
          adaptation: settings.adaptation,
          adaptiveHeight: settings.adaptiveHeight,
          layoutMode: settings.mode,
        ),
      );
      return Scaffold(
        backgroundColor: opaqueBackground,
        appBar: AppBar(
          toolbarHeight: layout == RoomPageLayout.landscape ? 44 : null,
          titleSpacing: 0,
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(AppIcons.back),
          ),
          title: RoomHeader(
            controller: controller,
            onDetails: _details ? _toggleDetails : _openDetails,
            compactPortrait: _compactPortraitChrome && page.maxHeight >= page.maxWidth,
            showAudience: layout != RoomPageLayout.landscape,
            showClock: layout == RoomPageLayout.wide,
            showSwitchRoom: layout == RoomPageLayout.wide,
            orientation: _orientation,
            extraAction: layout == RoomPageLayout.wide
                ? ListenableSelector<bool>(
                    listenable: controller,
                    selector: () => !controller.isArchive && roomHasReplayCatalog(controller.room.platform),
                    builder: (context, show, _) =>
                        show ? RoomReplayEntryButton(controller: controller) : const SizedBox.shrink(),
                  )
                : null,
          ),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (controller.site.id == SiteIds.iptv) {
                return _channel(controller, settings, layout, constraints, keyboard: keyboard);
              }
              return switch (layout) {
                RoomPageLayout.wide => _wide(controller, settings, constraints, portrait: portrait),
                RoomPageLayout.landscape => _phoneLandscape(controller, settings, portrait: portrait),
                RoomPageLayout.portraitPanel => _portraitPanel(controller, settings, keyboard: keyboard),
                RoomPageLayout.phone => _phone(controller, settings, constraints, keyboard: keyboard),
              };
            },
          ),
        ),
      );
    },
  );

  /// An IPTV channel (docs/A-界面设计/A07-直播间界面/A07.7-直播间的状态 c16, Z1): the guide where a room
  /// has its chat. Phone layout: the picture at 16:9 and the guide under it
  /// (3.x left that space empty); wide: the guide in the right column, which
  /// the same edge handle as the chat column's folds away (U.2d).
  Widget _channel(
    LiveRoomController controller,
    _LayoutSettings settings,
    RoomPageLayout layout,
    BoxConstraints constraints, {
    double keyboard = 0,
  }) {
    final guide = IptvGuideView(
      key: const ValueKey('live-play-guide-view'),
      controller: controller,
      reveal: _guideReveal,
    );
    if (layout == RoomPageLayout.wide || layout == RoomPageLayout.landscape) {
      final column = chatColumnWidth(constraints.maxWidth);
      return _withSidePanel(
        controller,
        Row(
          key: const ValueKey('live-play-channel-split'),
          children: [
            Expanded(
              child: _player(
                controller,
                settings,
                arrangement: ControlsArrangement.inline,
                // B09 c5 (audit B-19): with the controls, off the picture's
                // right edge otherwise.
                edge: _ColumnHandle(
                  key: const ValueKey('live-play-guide-fold'),
                  folded: _guideFolded,
                  tooltip: i18n(_guideFolded ? 'live_play_guide_unfold' : 'live_play_guide_fold'),
                  onPressed: () => _mutate(() => _guideFolded = !_guideFolded),
                ),
              ),
            ),
            if (!_guideFolded) ...[
              const VerticalDivider(width: 1),
              SizedBox(width: column, child: _withDetails(controller, guide)),
            ],
          ],
        ),
      );
    }
    final height = (constraints.maxWidth * 9 / 16).clamp(0.0, constraints.maxHeight * 0.6);
    final channel = Column(
      key: const ValueKey('live-play-channel-stack'),
      children: [
        SizedBox(
          height: height,
          child: _player(controller, settings, arrangement: ControlsArrangement.inline),
        ),
        Expanded(child: _withDetails(controller, guide)),
      ],
    );
    // The panels rise over everything under the picture (U.2f).
    return Stack(
      fit: StackFit.expand,
      children: [
        channel,
        _panelUnderPicture(controller, top: height, keyboard: keyboard),
      ],
    );
  }

  /// A phone, a tablet held upright, a narrow window (U.2d change 2): the
  /// 16:9 picture over the strip and the chat; panels cover everything under
  /// the picture (U.2f), rising over it with the keyboard (A07.18).
  Widget _phone(
    LiveRoomController controller,
    _LayoutSettings settings,
    BoxConstraints constraints, {
    double keyboard = 0,
  }) {
    final height = (constraints.maxWidth * 9 / 16).clamp(0.0, constraints.maxHeight * 0.6);
    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          key: const ValueKey('live-play-portrait-stack'),
          children: [
            SizedBox(
              key: const ValueKey('live-play-video-box'),
              height: height,
              child: _player(controller, settings, arrangement: ControlsArrangement.inline, pickersInBar: true),
            ),
            Expanded(child: _coveredByPanel(_chatColumn(controller), keyboard: keyboard)),
          ],
        ),
        _panelUnderPicture(controller, top: height, keyboard: keyboard, key: const ValueKey('live-play-below-panel')),
      ],
    );
  }

  /// A portrait stream on a phone or a narrow window (U.2b): the picture
  /// under the three-stop panel.
  ///
  /// A07.17 c3: the picture sits at the top of the area (centred, the
  /// area's extra height left a black strip over it and hid as much more
  /// under the panel), and the local composer is a star on the chat list,
  /// so the middle stop keeps five lines of chat in view.
  Widget _portraitPanel(LiveRoomController controller, _LayoutSettings settings, {double keyboard = 0}) =>
      PortraitPanelLayout(
        key: const ValueKey('live-play-portrait-panel'),
        mode: settings.mode,
        mobile: _platform.mobile,
        onPortraitFullscreen: _platform.mobile ? () => unawaited(_enterPortraitFullscreen()) : null,
        onFullscreen: () => unawaited(_enterFullscreen(landscape: _platform.mobile)),
        player: (covered) => _player(
          controller,
          settings,
          arrangement: ControlsArrangement.inline,
          covered: covered,
          pickersInBar: true,
          alignment: Alignment.topCenter,
        ),
        stop: _memory.panelStop,
        onStop: (stop) => _memory.panelStop = stop,
        content: _chatColumn(controller, composerCollapsed: true),
        panels: _panelLayer(controller, portrait: true),
        keyboard: keyboard,
      );

  /// A07.17 c2 (choice A): a phone held sideways, not in fullscreen. The
  /// picture takes the full height under the app bar; on its right only the
  /// chat list, [phoneLandscapeChatWidth] wide (the tablet's split put the
  /// strip, the tabs, the login hint and the composer there and left one
  /// line of chat). The strip folds into the picture's title, which opens
  /// the details over the list; the quality and line move to the bottom
  /// bar. Panels come in from the right as in the wide room.
  Widget _phoneLandscape(LiveRoomController controller, _LayoutSettings settings, {required bool portrait}) {
    final tokens = LiveColorTokens.of(context);
    final player = _player(
      controller,
      settings,
      arrangement: ControlsArrangement.inline,
      presentation: portrait ? PicturePresentation.ambient : PicturePresentation.plain,
      onTitle: _toggleDetails,
      pickersInBar: true,
      replayActionsInBar: true,
    );
    // RM-013: clamp side panel strictly to the right chat column width so left
    // video controls are never sliced in half.
    return _withSidePanel(
      controller,
      panelWidth: phoneLandscapeChatWidth,
      Row(
        key: const ValueKey('live-play-phone-landscape'),
        children: [
          Expanded(
            child: ColoredBox(color: OnVideoColors.ground, child: player),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: tokens.borderSubtle)),
            ),
            child: SizedBox(
              key: const ValueKey('live-play-landscape-chat'),
              width: phoneLandscapeChatWidth,
              child: _withDetails(
                controller,
                ListenableSelector<bool>(
                  listenable: controller,
                  selector: () => controller.isArchive,
                  builder: (context, archive, _) => archive
                      ? RoomReplayLibrary(controller: controller)
                      : ChatList(controller: controller, memory: _memory, active: !_details),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 840 and wider (PureLive v6.0 Sheet 07, RM-004..RM-008): flush 16:9 dark
  /// stage with zero white footer strip, quality & line in the dark video bar,
  /// single collapse button (floating chevron only when collapsed), and
  /// zero-sliver side drawers matching `chatWidth`.
  Widget _wide(
    LiveRoomController controller,
    _LayoutSettings settings,
    BoxConstraints constraints, {
    required bool portrait,
  }) {
    final collapsed = settings.collapsed;
    final chatWidth = chatColumnWidth(constraints.maxWidth);
    final still = MediaQuery.disableAnimationsOf(context);
    final player = ListenableSelector<bool>(
      listenable: controller,
      selector: () => controller.isArchive,
      builder: (_, archive, _) => _player(
        controller,
        settings,
        arrangement: ControlsArrangement.inline,
        presentation: portrait ? PicturePresentation.ambient : PicturePresentation.plain,
        wide: WideBarActions(chatCollapsed: collapsed, onToggleChat: () => _toggleChat(collapsed)),
        // RM-006: remove duplicate floating `>` tab when chat is open (bottom
        // bar `live-play-chat-column` owns collapse); reveal minimal expand
        // chevron only while collapsed.
        edge: collapsed
            ? _ColumnHandle(
                key: const ValueKey('live-play-chat-handle'),
                folded: true,
                tooltip: i18n('live_play_show_chat'),
                onPressed: () => _toggleChat(true),
              )
            : null,
        pickersInBar: true,
        replayActionsInBar: collapsed,
      ),
    );
    final video = ColoredBox(
      color: OnVideoColors.ground,
      child: portrait ? player : SizedBox.expand(key: const ValueKey('live-play-video-frame'), child: player),
    );
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final row = Row(
      key: const ValueKey('live-play-desktop-split'),
      children: [
        Expanded(child: video),
        AnimatedContainer(
          key: const ValueKey('live-play-chat-box'),
          duration: still ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: collapsed ? 0 : chatWidth,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: chatWidth,
              maxWidth: chatWidth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: tokens.borderSubtle)),
                ),
                child: _chatColumn(
                  controller,
                  showReplayEntry: false,
                  // Folded to nothing (width 0): the list keeps its place and
                  // its lines, and stops rebuilding until it is unfolded.
                  onScreen: !collapsed,
                ),
              ),
            ),
          ),
        ),
      ],
    );
    // RM-004: match side drawer width pixel-for-pixel to active right chat
    // column width so zero peeking sliver appears along the drawer's left edge.
    final drawerWidth = collapsed ? roomSidePanelWidth : chatWidth;
    return _withSidePanel(
      controller,
      panelWidth: drawerWidth,
      collapsed && _details
          ? Stack(
              fit: StackFit.expand,
              children: [
                row,
                Positioned(
                  key: const ValueKey('live-play-side-details'),
                  top: 0,
                  right: 0,
                  bottom: 0,
                  width: math.min(constraints.maxWidth / 2, drawerWidth),
                  child: Material(
                    color: scheme.surface,
                    elevation: 2,
                    child: RoomDetailsPanel(controller: controller, onClose: _closeDetails, onSwitchRoom: _pickRoom),
                  ),
                ),
              ],
            )
          : row,
    );
  }
}

/// Minimal translucent edge handle revealed only when the right column is
/// collapsed (or on IPTV channels, RM-006).
class _ColumnHandle extends StatelessWidget {
  const new({required this.folded, required this.tooltip, required this.onPressed, super.key});

  final bool folded;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 40,
          height: 64,
          child: Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 22,
              height: 52,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: OnVideoColors.scrim,
                  border: Border(
                    top: BorderSide(color: OnVideoColors.borderSubtle),
                    left: BorderSide(color: OnVideoColors.borderSubtle),
                    bottom: BorderSide(color: OnVideoColors.borderSubtle),
                  ),
                  borderRadius: BorderRadius.horizontal(left: Radius.circular(8)),
                ),
                child: Icon(
                  folded ? AppIcons.chatColumnUnfold : AppIcons.chatColumnFold,
                  size: 18,
                  color: OnVideoColors.foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
