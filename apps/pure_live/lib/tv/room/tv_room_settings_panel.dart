import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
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
    this.onRoomQueue,
    this.onSleepTimer,
    this.onLiveRewind,
    this.onRoomArea,
    this.onRefresh,
    this.onGain,
    this.onChatList,
    this.chatFocus,
    this.onSuperChat,
    this.captureAction,
    this.captureFocus,
    this.onCaptureFrame,
    this.onCaptureFocus,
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
  void dispose() {
    _bodyFocus.dispose();
    super.dispose();
  }

  Widget _content() {
    final controller = widget.controller;
    return switch (_tab) {
      TvRoomSettingsTab.danmaku => TvDanmakuDrawerBody(controller: controller),
      TvRoomSettingsTab.shield => const TvDanmakuBlockBody(),
      TvRoomSettingsTab.record => TvRecordDrawerBody(room: () => controller.room),
      TvRoomSettingsTab.tools => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
          ],
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final hasTools =
        widget.onRoomQueue != null ||
        widget.onSleepTimer != null ||
        widget.onLiveRewind != null ||
        widget.onRoomArea != null ||
        widget.onRefresh != null ||
        widget.onGain != null ||
        widget.onChatList != null ||
        widget.onSuperChat != null ||
        widget.onCaptureFrame != null;
    final tabs = [
      for (final tab in TvRoomSettingsTab.values)
        if (tab != TvRoomSettingsTab.tools || hasTools) tab,
    ];
    final drawerWidth = math.min(scale.px(TvRoomSettingsPanel.width), MediaQuery.sizeOf(context).width * 0.44);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.escape ||
            event.logicalKey == LogicalKeyboardKey.goBack ||
            event.logicalKey == LogicalKeyboardKey.browserBack) {
          widget.onClose();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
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
                selected: tabs.indexOf(_tab),
                onSelect: (index) => setState(() => _tab = tabs[index]),
                onDown: () => tvFocusFirst(_bodyFocus),
              ),
              SizedBox(height: scale.px(8)),
              Expanded(
                child: Focus(
                  focusNode: _bodyFocus,
                  canRequestFocus: false,
                  skipTraversal: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: KeyedSubtree(key: ValueKey('tv-room-settings-${_tab.name}'), child: _content()),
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
    );
  }
}
