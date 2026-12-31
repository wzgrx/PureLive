import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/danmaku/super_chat_unread.dart';
import 'package:pure_live/features/live_play/danmaku/super_chats.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/chat_translation_support.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// The room's existing super-chat list alongside fullscreen video.
class RoomSuperChatPanel extends ConsumerWidget {
  /// Creates the panel without another session or message store.
  const new({
    required this.controller,
    required this.onClose,
    this.dragToClose = false,
    this.scrollController,
    this.historyControlBuilder,
    super.key,
  });

  /// The current room and its session history.
  final LiveRoomController controller;

  /// Closes only this panel.
  final VoidCallback onClose;

  /// Portrait panels can be dragged down.
  final bool dragToClose;

  /// Optional external scrolling, used by the TV remote.
  final ScrollController? scrollController;

  /// Optional input-specific control for the list's own history switch.
  final Widget Function({required bool shown, required VoidCallback toggle})? historyControlBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
    return RoomSidePanel(
      title: i18n('super_chat'),
      onClose: onClose,
      dragToClose: dragToClose,
      child: ListenableBuilder(
        listenable: Listenable.merge([controller, host]),
        builder: (context, _) => SuperChatReadScope(
          controller: controller,
          child: SuperChatList(
            key: ObjectKey(controller),
            messages: controller.superChats,
            history: controller.superChatHistory,
            scrollController: scrollController,
            historyControlBuilder: historyControlBuilder,
            now: controller.now,
            platformName: platformName(controller.site.id, fallback: controller.site.name),
            platformHasSuperChats: controller.site.hasSuperChats,
            translationOnTop: host.preferences.chatTargetOnTop,
            displayMode: host.preferences.chatDisplayMode,
            translationOf: buildSuperChatTranslationResolver(host: host, roomKey: controller.room.identityKey),
          ),
        ),
      ),
    );
  }
}
