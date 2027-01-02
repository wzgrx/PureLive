import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_area.dart';
import 'package:pure_live/tv/room/tv_danmaku_drawer.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_focus_region.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';
import 'package:pure_live/tv/widgets/tv_video_frame_capture.dart';

/// The parts of [TvRoomSettingsPanel] (A17.4 c7–c10).
enum TvRoomSettingsTab {
  /// The danmaku settings: the phone's component, every item (c8).
  danmaku('danmaku_settings'),

  /// The block list: the phone's component (c9).
  shield('shield_title'),

  /// Recording: the phone's record panel (c10).
  record('record'),

  /// Room navigation and playback utilities in a scrollable remote list.
  tools('live_play_room_tools');

  new(this.labelKey);

  /// The tab's translation key.
  final String labelKey;
}

/// The TV room's play settings on the right (A17.4 c3, c7–c10, c15): Right,
/// the menu key or the info key opens it; tabs for the danmaku settings, the
/// block list and recording, each the phone's own component, so nothing is
/// missing and changes apply at once. The remote walks it by focus (the
/// TV's directional navigation); Back closes it.
class TvRoomSettingsPanel extends StatefulWidget {
  /// Creates the panel for [controller]'s room.
  const new({
    required this.controller,
    required this.onClose,
    this.initialTab = TvRoomSettingsTab.danmaku,
    this.initialFocus,
    this.followed = false,
    this.followEnabled = false,
    this.onFollow,
    this.onRoomQueue,
    this.onSleepTimer,
    this.onLiveRewind,
    this.onRoomArea,
    this.onRefresh,
    this.softwareDecodeActive = false,
    this.onToggleSoftwareDecode,
    this.onGain,
    this.onChatList,
    this.chatFocus,
    this.onSuperChat,
    this.captureAction,
    this.captureFocus,
    this.onCaptureFrame,
    this.onCaptureFocus,
    this.onLiveTranslation,
    this.onLeaveArchive,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// Closes the panel.
  final VoidCallback onClose;

  /// Starting tab when opening the drawer.
  final TvRoomSettingsTab initialTab;

  /// Optional focus target inside the panel body to restore immediately on open.
  final FocusNode? initialFocus;

  /// Whether the active room is followed.
  final bool followed;

  /// Whether the follow row may currently be activated.
  final bool followEnabled;

  /// Follows or unfollows the active room.
  final VoidCallback? onFollow;

  /// Opens the saved queue using the TV's normal remote focus dialog.
  final VoidCallback? onRoomQueue;

  /// Opens the TV countdown for the current room.
  final VoidCallback? onSleepTimer;

  /// Opens the verified live cache controls, when enabled.
  final VoidCallback? onLiveRewind;

  /// Opens the room's canonical category using the common navigation owner.
  final VoidCallback? onRoomArea;

  /// Reloads the live stream.
  final VoidCallback? onRefresh;

  /// Whether session-only software decoding is currently active (#332).
  final bool softwareDecodeActive;

  /// Toggles session-only software decoding for the current room visit (#332).
  final VoidCallback? onToggleSoftwareDecode;

  /// Opens the TV audio gain slider dialog.
  final VoidCallback? onGain;

  /// Opens the TV-native complete danmaku feed drawer.
  final VoidCallback? onChatList;

  /// Focus target for restoring focus after closing the chat feed drawer.
  final FocusNode? chatFocus;

  /// Opens the TV-native dark SuperChat drawer.
  final VoidCallback? onSuperChat;

  /// Page-owned single-flight frame capture action.
  final TvVideoFrameCaptureAction? captureAction;

  /// Focus target for frame capture button.
  final FocusNode? captureFocus;

  /// Captures a video frame from the active session.
  final VoidCallback? onCaptureFrame;

  /// Focus change callback for frame capture button.
  final ValueChanged<bool>? onCaptureFocus;

  /// Opens the single-focus Android TV real-time translation D-Pad dialog.
  final VoidCallback? onLiveTranslation;

  /// Returns to live playback while viewing an archive from a live room.
  final VoidCallback? onLeaveArchive;

  /// Standardized Forced-Dark TV room drawer width (380dp on 960×540 canvas).
  static const double width = 380;

  @override
  State<TvRoomSettingsPanel> createState() => _TvRoomSettingsPanelState();
}

class _TvRoomSettingsPanelState extends State<TvRoomSettingsPanel> {
  late TvRoomSettingsTab _tab = widget.initialTab;
  final _tabs = GlobalKey<TvTabBarState>();
  final FocusNode _bodyFocus = FocusNode(debugLabel: 'tv room settings body');

  @override
  void initState() {
    super.initState();
    // The room's key node holds the focus: move it onto the tabs unless the
    // caller explicitly restored focus to an entry inside the panel body.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.initialFocus case final target? when target.context != null && target.canRequestFocus) {
        target.requestFocus();
        return;
      }
      _tabs.currentState?.focusSelected();
    });
  }

  @override
  void didUpdateWidget(TvRoomSettingsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_tab != TvRoomSettingsTab.tools || widget.followEnabled == oldWidget.followEnabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _bodyFocus.hasFocus || (_tabs.currentState?.hasFocus ?? false)) return;
      if (ModalRoute.isCurrentOf(context) ?? true) tvFocusFirst(_bodyFocus);
    });
  }

  @override
  void dispose() {
    _bodyFocus.dispose();
    super.dispose();
  }

  KeyEventResult _onBodyKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus;
    final primaryCtx = primary?.context;
    if (primary == null || primaryCtx == null || !primaryCtx.mounted) {
      return KeyEventResult.ignored;
    }
    final scrollable = Scrollable.maybeOf(primaryCtx, axis: Axis.vertical);
    if (scrollable != null &&
        scrollable.position.hasPixels &&
        scrollable.position.pixels > scrollable.position.minScrollExtent + 0.5) {
      return KeyEventResult.ignored;
    }
    final first = ReadingOrderTraversalPolicy.sort(
      _bodyFocus.traversalDescendants.where(
        (n) => n is! FocusScopeNode && n.context != null && n.context!.mounted && n.canRequestFocus,
      ),
    ).firstOrNull;
    if (first != primary) return KeyEventResult.ignored;
    return (_tabs.currentState?.focusRemembered() ?? false) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  Widget _content(TvRoomSettingsTab tab) {
    final controller = widget.controller;
    return switch (tab) {
      TvRoomSettingsTab.danmaku => TvDanmakuDrawerBody(controller: controller, isVod: controller.isArchive),
      TvRoomSettingsTab.shield => const TvDanmakuBlockBody(),
      TvRoomSettingsTab.record => TvRecordDrawerBody(room: () => controller.room),
      TvRoomSettingsTab.tools => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (controller.isArchive && controller.canReturnToLive && widget.onLeaveArchive != null)
              TvOptionRow(
                key: const ValueKey('tv-room-tools-return-live'),
                label: i18n('archive_return_live'),
                onTap: widget.onLeaveArchive,
              ),
            if (widget.onFollow != null)
              ExcludeFocus(
                excluding: !widget.followEnabled,
                child: Opacity(
                  opacity: widget.followEnabled ? 1 : 0.38,
                  child: TvOptionRow(
                    key: const ValueKey('tv-room-tools-follow'),
                    icon: widget.followed ? AppIcons.followedHeart : AppIcons.followHeart,
                    label: i18n(widget.followed ? 'followed' : 'follow'),
                    current: widget.followed,
                    onTap: widget.followEnabled ? widget.onFollow : null,
                  ),
                ),
              ),
            if (widget.onChatList != null)
              TvOptionRow(
                key: const ValueKey('tv-room-chat-list'),
                focusNode: widget.chatFocus,
                label: i18n('danmaku_style_open_list'),
                onTap: widget.onChatList,
              ),
            if (widget.onSuperChat != null)
              TvOptionRow(
                key: const ValueKey('tv-room-super-chat'),
                label: i18n('super_chat'),
                onTap: widget.onSuperChat,
              ),
            if (widget.onRefresh != null)
              TvOptionRow(
                key: const ValueKey('tv-room-tools-refresh'),
                label: i18n('refresh'),
                onTap: widget.onRefresh,
              ),
            if (widget.onGain != null)
              TvOptionRow(key: const ValueKey('tv-room-tools-gain'), label: i18n('room_gain'), onTap: widget.onGain),
            if (widget.captureAction != null && widget.onCaptureFrame != null)
              Padding(
                padding: EdgeInsets.symmetric(vertical: TvScale.of(context).px(6)),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TvVideoFrameCaptureButton(
                    buttonKey: const ValueKey('tv-room-capture-frame'),
                    action: widget.captureAction!,
                    session: controller.session,
                    ready: controller.stage == RoomStage.playing && !controller.switching && !controller.switchingLine,
                    focusNode: widget.captureFocus,
                    onFocusChange: widget.onCaptureFocus,
                    onCapture: widget.onCaptureFrame!,
                  ),
                ),
              )
            else if (widget.onCaptureFrame != null)
              TvOptionRow(
                key: const ValueKey('tv-room-capture-frame'),
                focusNode: widget.captureFocus,
                label: i18n('video_frame_capture'),
                onTap: widget.onCaptureFrame,
              ),
            if (widget.onRoomQueue != null)
              TvOptionRow(
                key: const ValueKey('tv-room-saved-queue'),
                label: i18n('room_switch_saved'),
                onTap: widget.onRoomQueue,
              ),
            if (widget.onSleepTimer != null)
              TvOptionRow(
                key: const ValueKey('tv-room-sleep-timer'),
                label: i18n('sleep_timer'),
                onTap: widget.onSleepTimer,
              ),
            if (widget.onLiveRewind != null) TvOptionRow(label: i18n('live_rewind_title'), onTap: widget.onLiveRewind),
            if (widget.onRoomArea != null)
              TvOptionRow(
                key: const ValueKey('tv-room-area'),
                label: i18n('live_play_area_open'),
                description: roomAreaNavigationLabel(widget.controller.room),
                onTap: widget.onRoomArea,
              ),
            if (widget.onLiveTranslation != null)
              TvOptionRow(
                key: const ValueKey('tv-room-live-translation'),
                label: '实时字幕与翻译',
                onTap: widget.onLiveTranslation,
              ),
            if (widget.onToggleSoftwareDecode != null)
              TvOptionRow(
                key: const ValueKey('tv-room-software-decode'),
                label: i18nChinese ? '本场临时软解' : 'Temporary software decode',
                description: widget.softwareDecodeActive
                    ? (i18nChinese ? '已开启（仅本场生效，应对绿屏/撕裂）' : 'Active for this room visit only')
                    : (i18nChinese ? '仅本次进入生效，不影响全局硬解设置' : 'Current visit only; keeps global hardware decode'),
                onTap: widget.onToggleSoftwareDecode,
              ),
          ],
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final isArchive = widget.controller.isArchive;
    final hasTools =
        widget.onFollow != null ||
        (isArchive && widget.controller.canReturnToLive && widget.onLeaveArchive != null) ||
        widget.onRoomQueue != null ||
        widget.onSleepTimer != null ||
        widget.onLiveRewind != null ||
        widget.onRoomArea != null ||
        widget.onRefresh != null ||
        widget.onToggleSoftwareDecode != null ||
        widget.onGain != null ||
        widget.onChatList != null ||
        widget.onSuperChat != null ||
        widget.onLiveTranslation != null ||
        widget.onCaptureFrame != null;
    final tabs = [
      for (final tab in TvRoomSettingsTab.values)
        if ((tab != TvRoomSettingsTab.record || !isArchive) && (tab != TvRoomSettingsTab.tools || hasTools)) tab,
    ];
    final currentTab = tabs.contains(_tab) ? _tab : tabs.first;
    final drawerWidth = math.min(scale.px(TvRoomSettingsPanel.width), MediaQuery.sizeOf(context).width * 0.44);
    return TvOverlayFocusScope(
      debugLabel: 'tv room settings scope',
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) => RoomBackChannel.instance.handleKeyBack(event, widget.onClose),
        child: FocusTraversalGroup(
          child: Container(
            key: const ValueKey('tv-room-settings'),
            width: drawerWidth,
            color: palette.drawerSurface,
            padding: EdgeInsets.fromLTRB(
              scale.px(20),
              scale.px(TvOverscan.vertical),
              scale.px(20),
              scale.px(TvOverscan.vertical),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  i18n('tv_play_settings'),
                  style: scale.font(TvTextSize.title, weight: FontWeight.w600, color: palette.text),
                ),
                SizedBox(height: scale.px(12)),
                TvTabBar(
                  key: _tabs,
                  small: true,
                  tabs: [for (final tab in tabs) TvTab(id: tab.name, label: i18n(tab.labelKey))],
                  selected: tabs.indexOf(currentTab),
                  onSelect: (index) => setState(() => _tab = tabs[index]),
                  onDown: () => tvFocusFirst(_bodyFocus),
                ),
                SizedBox(height: scale.px(8)),
                Expanded(
                  child: Focus(
                    focusNode: _bodyFocus,
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: _onBodyKey,
                    child: Material(
                      type: MaterialType.transparency,
                      child: KeyedSubtree(
                        key: ValueKey('tv-room-settings-${currentTab.name}'),
                        child: _content(currentTab),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(top: scale.px(8)),
                  child: Text(
                    i18n('tv_play_settings_hint'),
                    style: scale.font(TvTextSize.small, color: palette.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
