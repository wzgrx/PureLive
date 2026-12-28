part of 'live_play_page.dart';

extension _LivePlayPagePanels on _LivePlayPageState {
  /// The open panel, or nothing.
  Widget _panelOf(LiveRoomController controller, {required bool portrait}) => switch (_panels.value) {
    RoomPanelKind.archiveRate => RoomSidePanel(
      key: const ValueKey('panel-archive-rate'),
      title: i18n('archive_rate_title'),
      onClose: _panels.close,
      dragToClose: portrait,
      child: FocusScope(
        autofocus: true,
        child: _ArchiveRatePanelBody(
          key: const ValueKey('archive-rate-editor'),
          rate: controller.archive?.rate ?? 1,
          onSelected: (rate) async {
            final archive = controller.archive;
            final ok = await archive?.setRate(rate) ?? false;
            if (!mounted || !identical(archive, controller.archive)) return;
            if (!ok) AppNavigator.toast(i18n('archive_rate_unavailable'));
            _panels.close();
          },
          onClose: _panels.close,
        ),
      ),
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
    RoomPanelKind.guide => RoomSidePanel(
      key: const ValueKey('panel-guide'),
      title: i18n('live_play_guide_title'),
      onClose: _panels.close,
      dragToClose: portrait,
      child: IptvGuideView(controller: controller, reveal: _guideReveal, showHeader: false),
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
    // A07.23 / v6.0 Sheet 16: unified 4-group room menu with inline
    // aspect-ratio & orientation controls, exposing every control omitted from
    // the active fullscreen bars (AudioOnly, Refresh, DanmakuSettings, PiP).
    RoomPanelKind.menu => () {
      final wideTopBar = MediaQuery.sizeOf(context).width >= 1024;
      final iptv = controller.site.id == SiteIds.iptv;
      final canPip = _mini != null && _mini!.supportedNow != false && _platform.platform != TargetPlatform.fuchsia;
      return RoomMenuPanel(
        key: const ValueKey('panel-menu'),
        controller: controller,
        onBars: menuEntriesOnBars(landscape: !portrait, cast: castSupported(_platform.platform) && wideTopBar),
        onClose: _panels.close,
        dragToClose: portrait,
        recordInMenu: portrait && _compactPortraitChrome,
        audioOnlyInMenu: portrait || (!wideTopBar && iptv),
        refreshInMenu: portrait,
        danmakuSettingsInMenu: portrait,
        pipInMenu: !portrait && !wideTopBar && canPip,
        onPip: () => unawaited(_mini?.enter(context)),
        orientation: _platform.mobile ? _orientation : null,
      );
    }(),
    // v6.0 Sheet 13 Forms C & D: unified Forced-Dark quality & line drawer.
    RoomPanelKind.qualityLine => RoomQualityLinePanel(
      key: const ValueKey('panel-quality-line'),
      controller: controller,
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    // v6.0 Sheet 16: fullscreen chat list unified under RoomPanelKind.
    RoomPanelKind.chatList => RoomSidePanel(
      key: const ValueKey('fullscreen-chat-panel'),
      title: i18n('danmaku_list'),
      onClose: _panels.close,
      dragToClose: portrait,
      child: ChatPanel(controller: controller, memory: _memory, composerCollapsed: true),
    ),
    RoomPanelKind.proxy => RoomProxyPanel(
      key: const ValueKey('panel-proxy'),
      site: controller.site.id,
      onReconnect: () => unawaited(controller.retry()),
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.translation => RoomTranslationPanel(
      key: const ValueKey('panel-translation'),
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.transcript => RoomTranscriptPanel(
      key: const ValueKey('panel-transcript'),
      onBack: () => _panels.open(RoomPanelKind.translation),
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.glossary => RoomGlossaryPanel(
      key: const ValueKey('panel-glossary'),
      onBack: () => _panels.open(RoomPanelKind.translation),
      onClose: _panels.close,
      dragToClose: portrait,
    ),
    RoomPanelKind.quickDock => RoomChatQuickDockPanel(
      key: const ValueKey('panel-quick-dock'),
      onClose: _panels.close,
      dragToClose: portrait,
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

  /// [below] with the panel on its right, matching [panelWidth] (or
  /// [roomSidePanelWidth]) so desktop wide drawers replace the right chat
  /// column with zero peeking sliver (RM-004) and landscape phone split
  /// drawers never slice left video controls (RM-013).
  Widget _withSidePanel(LiveRoomController controller, Widget below, {bool fullscreen = false, double? panelWidth}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final target = panelWidth ?? roomSidePanelWidth;
          final width = math.min(constraints.maxWidth / 2, target);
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
                    ? RoomSidePanelStyle(
                        borderRadius: AppRadii.panelSideDirectional,
                        onVideoOverlay: true,
                        child: panel,
                      )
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
                  child: ColoredBox(
                    color: Color.fromARGB(
                      computeLiveSheetScrimAlpha(
                        fraction: constraints.maxHeight > 0 ? panelHeight / constraints.maxHeight : 0.6,
                        clearHalfScrim: true,
                      ),
                      8,
                      11,
                      16,
                    ),
                  ),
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

/// Embedded playback-rate selector hosted inside [RoomSidePanel] for
/// [RoomPanelKind.archiveRate] (RM-056: inherits panel header, dragToClose,
/// and Forced-Dark overlay theme with zero duplicate headers).
class _ArchiveRatePanelBody extends StatefulWidget {
  const new({required this.rate, required this.onSelected, required this.onClose, super.key});

  final double rate;
  final ValueChanged<double> onSelected;
  final VoidCallback onClose;

  @override
  State<_ArchiveRatePanelBody> createState() => _ArchiveRatePanelBodyState();
}

class _ArchiveRatePanelBodyState extends State<_ArchiveRatePanelBody> {
  late final TextEditingController _input = TextEditingController(text: _rateText(widget.rate));
  bool _fine = false;

  static String _rateText(double rate) => rate.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  double? get _value {
    final parsed = double.tryParse(_input.text.trim());
    if (parsed == null || !parsed.isFinite || parsed < 0.25 || parsed > 4) return null;
    return (parsed * 100).round() / 100;
  }

  void _step(int direction) {
    final next = ((_value ?? widget.rate) + direction * 0.05).clamp(0.25, 4.0);
    setState(() => _input.text = _rateText((next * 20).round() / 20));
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final tv = MediaQuery.navigationModeOf(context) == NavigationMode.directional;
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.md),
      children: [
        Text(
          i18n('archive_rate_current', args: {'rate': archiveRateLabel(widget.rate)}),
          style: theme.textTheme.bodyMedium?.copyWith(color: tokens.inkSecondary),
        ),
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth >= 320 ? 4 : 3;
            final tileWidth = (box.maxWidth - (columns - 1) * AppSpacing.xs) / columns;
            return Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final rate in archiveRates)
                  SizedBox(
                    width: tileWidth,
                    child: OutlinedButton(
                      key: ValueKey('archive-rate-$rate'),
                      autofocus: tv && rate == widget.rate,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                        backgroundColor: rate == widget.rate ? tokens.brandSoft : null,
                        foregroundColor: rate == widget.rate ? scheme.primary : scheme.onSurface,
                        side: BorderSide(color: rate == widget.rate ? scheme.primary : tokens.borderSubtle),
                      ),
                      onPressed: () => widget.onSelected(rate),
                      child: Text(archiveRateLabel(rate), style: theme.textTheme.bodyMedium?.emphasis.tabular),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        TextButton(
          key: const ValueKey('archive-rate-fine'),
          onPressed: () => setState(() => _fine = !_fine),
          child: Text('${i18n('archive_rate_fine')}  ${archiveRateLabel(_value ?? widget.rate)}'),
        ),
        if (_fine) ...[
          Row(
            children: [
              IconButton(tooltip: i18n('archive_rate_slower'), onPressed: () => _step(-1), icon: const Text('−')),
              Expanded(
                child: TextField(
                  key: const ValueKey('archive-rate-input'),
                  controller: _input,
                  autofocus: !archiveRates.contains(widget.rate),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    labelText: i18n('archive_rate_value'),
                    errorText: _value == null ? i18n('archive_rate_invalid') : null,
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) {
                    if (_value case final value?) widget.onSelected(value);
                  },
                ),
              ),
              IconButton(
                tooltip: i18n('archive_rate_faster'),
                onPressed: () => _step(1),
                icon: const Icon(AppIcons.add),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('archive-rate-slider'),
            min: 0.25,
            max: 4,
            divisions: 75,
            value: _value ?? widget.rate,
            onChanged: (v) => setState(() => _input.text = _rateText((v * 20).round() / 20)),
          ),
          Text(i18n('archive_rate_hint'), style: theme.textTheme.bodySmall?.copyWith(color: tokens.inkSecondary)),
        ],
        const SizedBox(height: AppSpacing.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            OutlinedButton(
              key: const ValueKey('archive-rate-reset'),
              onPressed: () => widget.onSelected(1),
              child: Text(i18n('archive_rate_reset')),
            ),
            const SizedBox(width: AppSpacing.xs),
            FilledButton(
              key: const ValueKey('archive-rate-apply'),
              onPressed: _fine ? (_value == null ? null : () => widget.onSelected(_value!)) : widget.onClose,
              child: Text(i18n(_fine ? 'apply' : 'done')),
            ),
          ],
        ),
      ],
    );
  }
}
