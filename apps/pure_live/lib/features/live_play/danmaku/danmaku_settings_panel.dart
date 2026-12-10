import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/chat_list_settings.dart';
import 'package:pure_live/shared/danmaku/danmaku_settings_content.dart';

/// Opens the unified 3-Tab Danmaku & Filter Sheet: the room's panel
/// (`RoomPanelKind.danmaku`), or the same panel in a sheet where there is no
/// room page around [context].
void showRoomDanmakuSettings(BuildContext context, LiveRoomController controller) {
  final panels = RoomPanelScope.maybeOf(context);
  if (panels != null) {
    panels.open(RoomPanelKind.danmaku);
    return;
  }
  unawaited(
    showRoomPanelSheet(
      context,
      builder: (_, close) => RoomDanmakuSettingsPanel(controller: controller, onClose: close),
    ),
  );
}

/// The unified 3-Tab Danmaku & Filter Drawer for a live room (RM-068, RM-073):
/// under the picture in portrait, on the right in landscape/wide, inheriting
/// Forced-Dark styling over fullscreen video via [RoomSidePanel].
class RoomDanmakuSettingsPanel extends StatelessWidget {
  /// Creates the panel.
  const new({
    required this.controller,
    required this.onClose,
    this.dragToClose = false,
    this.showChatListSettings = true,
    this.showPipSettings = true,
    this.initialTab = 0,
    super.key,
  });

  /// The room.
  final LiveRoomController controller;

  /// Closes the panel.
  final VoidCallback onClose;

  /// A downward drag on the header closes it (portrait).
  final bool dragToClose;

  /// Context gate for Tab 3's `弹幕列表` section (false in MultiView).
  final bool showChatListSettings;

  /// Context gate for Tab 3's `小窗弹幕` section (false in MultiView/non-PiP).
  final bool showPipSettings;

  /// Initial selected tab index (`0` = Basic, `1` = Filter & Starred, `2` = Advanced).
  final int initialTab;

  @override
  Widget build(BuildContext context) => RoomSidePanel(
    key: const ValueKey('live-play-danmaku-panel'),
    title: i18n('danmaku_settings'),
    onClose: onClose,
    dragToClose: dragToClose,
    child: DanmakuSettingsContent(
      tabbed: true,
      showChatListSettings: showChatListSettings,
      showPipSettings: showPipSettings,
      addKeyword: controller.blockKeyword,
      blockedCount: controller.blocked,
      platform: controller.room.platform,
      initialTab: initialTab,
    ),
  );
}

/// The danmaku settings of the room. Retained for TV room settings tabs
/// (`inTab: true`) while phone/desktop rooms use the unified 3-Tab
/// [RoomDanmakuSettingsPanel].
class RoomDanmakuSettings extends StatelessWidget {
  /// Creates the settings.
  const new({required this.controller, this.inTab = false, super.key});

  /// The room.
  final LiveRoomController controller;

  /// In TV's flat tab: preserves flat layout with "改动立即生效" beside the
  /// first group title.
  final bool inTab;

  @override
  Widget build(BuildContext context) {
    if (!inTab) {
      return DanmakuSettingsContent(
        tabbed: true,
        addKeyword: controller.blockKeyword,
        blockedCount: controller.blocked,
        platform: controller.room.platform,
      );
    }
    return DanmakuSettingsContent(
      tabbed: false,
      hint: i18n('danmaku_settings_live_hint'),
      extra: danmakuListAndPipGroups(),
    );
  }
}
