part of 'live_play_page.dart';

extension _LivePlayPagePanels on _LivePlayPageState {
  /// The open panel, or nothing.
  Widget _panelOf(LiveRoomController controller, {required bool portrait}) => switch (_panels.value) {
    RoomPanelKind.archiveRate => Builder(
      builder: (panelContext) {
        final style = RoomSidePanelStyle.maybeOf(panelContext);
        final tokens = LiveColorTokens.of(panelContext);
        final overlay = style?.onVideoOverlay ?? false;
        final radius = style?.borderRadius;
        return Material(
          color: overlay ? tokens.surface : Theme.of(panelContext).colorScheme.surface,
          clipBehavior: radius != null ? Clip.antiAlias : Clip.none,
          shape: RoundedRectangleBorder(
            borderRadius: radius ?? BorderRadius.zero,
            side: overlay ? BorderSide(color: tokens.borderSubtle) : BorderSide.none,
          ),
          child: ArchiveRateDialog(
            key: const ValueKey('archive-rate-editor'),
            rate: controller.archive?.rate ?? 1,
            embedded: true,
            onClose: _panels.close,
            onSelected: (rate) async {
              final archive = controller.archive;
              final ok = await archive?.setRate(rate) ?? false;
              if (!mounted || !identical(archive, controller.archive)) return;
              if (!ok) AppNavigator.toast(i18n('archive_rate_unavailable'));
              _panels.close();
            },
          ),
        );
      },
    ),
    RoomPanelKind.archiveCatalog => RoomSidePanel(
      key: const ValueKey('archive-catalog-panel'),
      title: i18n('archive_scenes'),
      onClose: _closeReplayPanel,
      dragToClose: portrait,
      child: FocusScope(
        autofocus: true,
        child: RoomReplayLibrary(controller: controller, onClose: _closeReplayPanel),
      ),
    ),
    RoomPanelKind.record => RoomRecordPanel(
      key: const ValueKey('panel-record'),
      room: () => controller.room,
      qualities: () => controller.qualities,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.danmaku => RoomDanmakuSettingsPanel(
      key: const ValueKey('panel-danmaku'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.superChat => RoomSuperChatPanel(
      key: const ValueKey('panel-super-chats'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.guide => Builder(
      builder: (panelContext) {
        final style = RoomSidePanelStyle.maybeOf(panelContext);
        final tokens = LiveColorTokens.of(panelContext);
        final overlay = style?.onVideoOverlay ?? false;
        final radius = style?.borderRadius;
        return Material(
          key: const ValueKey('panel-guide'),
          color: overlay ? tokens.surface : Theme.of(panelContext).colorScheme.surface,
          elevation: 2,
          clipBehavior: radius != null ? Clip.antiAlias : Clip.none,
          shape: RoundedRectangleBorder(
            borderRadius: radius ?? BorderRadius.zero,
            side: overlay ? BorderSide(color: tokens.borderSubtle) : BorderSide.none,
          ),
          child: SafeArea(
            top: false,
            left: false,
            child: IptvGuideView(controller: controller, onClose: _panels.close, reveal: _guideReveal),
          ),
        );
      },
    ),
    // U.2k: the local interaction and its style page; the style by itself
    // from a composer's star.
    RoomPanelKind.localInteraction => LocalInteractionPanel(
      key: const ValueKey('panel-local'),
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.localStyle => LocalInteractionPanel(
      key: const ValueKey('panel-local-style'),
      onClose: _panels.close,
      dragToClose: portrait,
      startWithStyle: true,
    ),
    // U.2m: switch rooms in place.
    RoomPanelKind.switchRoom => RoomSwitchPanel(
      key: const ValueKey('panel-switch'),
      controller: controller,
      source: _source,
      group: _switchGroup,
      onPick: _pickRoom,
      rotationActive: _rotation.active,
      onStartRotation: _startRoomRotation,
      onStopRotation: _stopRoomRotation,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    // U.2n: the room menu's settings and a long-pressed danmaku.
    RoomPanelKind.sleepTimer => RoomSleepTimerPanel(
      key: const ValueKey('panel-timer'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.volume => RoomVolumePanel(
      key: const ValueKey('panel-volume'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.streamLink => RoomStreamPanel(
      key: const ValueKey('panel-stream-link'),
      controller: controller,
      use: StreamUse.copy,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.playbackInfo => PlaybackInfoPanel(
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.cast => RoomStreamPanel(
      key: const ValueKey('panel-cast'),
      controller: controller,
      use: StreamUse.cast,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.message => RoomMessagePanel(
      // Another message is another panel.
      key: ValueKey(_panels.message),
      controller: controller,
      message: _panels.message!,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    // A07.23: the room menu from the picture's bars, less what they show.
    RoomPanelKind.menu => RoomMenuPanel(
      key: const ValueKey('panel-menu'),
      controller: controller,
      onBars: menuEntriesOnBars(landscape: !portrait, cast: castSupported(_platform.platform)),
      onClose: _panels.close,
      dragToClose: portrait,
      recordInMenu: _compactPortraitChrome,
      orientation: _compactPortraitChrome ? _orientation : null,
    ),
    null => const SizedBox.shrink(key: ValueKey('no-panel')),
  };

  /// The panel sliding in: up from the picture's lower edge in [portrait],
  /// in from the right otherwise; at once when the system asks for less
  /// motion.
  Widget _panelLayer(LiveRoomController controller, {required bool portrait}) {
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 220),
      reverseDuration: still ? Duration.zero : const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => SlideTransition(
        position: Tween(begin: portrait ? const Offset(0, 1) : const Offset(1, 0), end: Offset.zero).animate(animation),
        child: child,
      ),
      child: _panelOf(controller, portrait: portrait),
    );
  }

  /// [below] with the panel on its right, [roomSidePanelWidth] wide and the
  /// full height (landscape, fullscreen, wide windows: over the chat
  /// column, never over the picture's left half).
  Widget _withSidePanel(LiveRoomController controller, Widget below, {bool fullscreen = false}) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth / 2 < roomSidePanelWidth ? constraints.maxWidth / 2 : roomSidePanelWidth;
      final panel = _panelLayer(controller, portrait: false);
      return Stack(
        fit: StackFit.expand,
        children: [
          below,
          if (_panels.value != null)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              right: width,
              child: GestureDetector(
                key: const ValueKey('live-play-panel-dismiss'),
                behavior: HitTestBehavior.opaque,
                onTap: _panels.close,
                child: Semantics(
                  button: true,
                  label: i18n('close'),
                  child: fullscreen ? const ColoredBox(color: AppScrims.modal) : const SizedBox.expand(),
                ),
              ),
            ),
          Positioned(
            key: const ValueKey('live-play-side-panel'),
            top: 0,
            right: 0,
            bottom: 0,
            width: width,
            child: fullscreen
                ? RoomSidePanelStyle(borderRadius: AppRadii.panelSideDirectional, onVideoOverlay: true, child: panel)
                : panel,
          ),
        ],
      );
    },
  );

  /// [child] (the chat under the picture) keeps the height it had without
  /// the keyboard while an open panel covers it (A07.18): squeezed by a
  /// panel's keyboard it only overflowed (the guest hint over the lines),
  /// out of sight. The same tree either way, so the chat keeps its state.
  Widget _coveredByPanel(Widget child, {required double keyboard}) {
    final extra = _panels.value == null ? 0.0 : keyboard;
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, box) => OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: box.maxHeight + extra,
          maxHeight: box.maxHeight + extra,
          child: child,
        ),
      ),
    );
  }

  /// The panel over everything under the picture, whose lower edge is
  /// [top] from the top of the area (portrait). The keyboard ([keyboard]
  /// high, A07.18) pushes the panel up over the picture by as much, so it
  /// keeps its height and a filter's results stay above the keyboard; it
  /// is back under the picture once the keyboard goes.
  Widget _panelUnderPicture(LiveRoomController controller, {required double top, required double keyboard, Key? key}) =>
      Positioned(
        key: key,
        left: 0,
        right: 0,
        bottom: 0,
        top: math.max(0, top - keyboard),
        child: ClipRect(child: _panelLayer(controller, portrait: true)),
      );

  /// [below] with the panel over its lower part (a channel without chat on
  /// a phone, the portrait fullscreen); the area shrinks by the [keyboard]
  /// while it is up and the panel keeps its height (A07.18).
  Widget _withPanelAtBottom(
    LiveRoomController controller,
    Widget below, {
    double keyboard = 0,
    bool fullscreen = false,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final panelHeight = math.min(constraints.maxHeight, (constraints.maxHeight + keyboard) * 0.6);
      final panel = _panelLayer(controller, portrait: true);
      return Stack(
        fit: StackFit.expand,
        children: [
          below,
          if (_panels.value != null)
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              bottom: panelHeight,
              child: GestureDetector(
                key: const ValueKey('live-play-panel-dismiss'),
                behavior: HitTestBehavior.opaque,
                onTap: _panels.close,
                child: Semantics(
                  button: true,
                  label: i18n('close'),
                  child: const ColoredBox(color: AppScrims.modal),
                ),
              ),
            ),
          Positioned(
            key: const ValueKey('live-play-bottom-panel'),
            left: 0,
            right: 0,
            bottom: 0,
            height: panelHeight,
            child: ClipRect(
              child: RoomSidePanelStyle(borderRadius: AppRadii.panelTop, onVideoOverlay: fullscreen, child: panel),
            ),
          ),
        ],
      );
    },
  );

  /// The fullscreen's toasts sit above its bottom bar instead of on it
  /// (docs/A-界面设计/A02-组件/A02.2-弹窗组件 c12, U.2n c10): 16 over the landscape bar, or
  /// over the portrait fullscreen's two rows.
  Widget _toastsAboveBars(Widget page) {
    final size = MediaQuery.sizeOf(context);
    final upright =
        controlsArrangement(
          display: _display,
          page: RoomPageLayout.landscape,
          width: size.width,
          height: size.height,
          mobile: _platform.mobile,
        ) ==
        ControlsArrangement.portraitFullscreen;
    final theme = Theme.of(context);
    final inset = theme.snackBarTheme.insetPadding ?? const EdgeInsets.fromLTRB(16, 8, 16, 16);
    return Theme(
      data: theme.copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(
          insetPadding: inset.copyWith(bottom: fullscreenBottomBarHeight(portrait: upright) + inset.bottom),
        ),
      ),
      child: page,
    );
  }
}
