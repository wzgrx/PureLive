import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/danmaku/chat_panel.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/layout/room_view_memory.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';

/// Remote reading of the current room's existing complete chat feed.
class TvChatPanel extends StatefulWidget {
  /// Never creates another room, socket, feed or playback session.
  const new({required this.controller, required this.onClose, super.key});

  /// Current room owns the same filtered chat and moderation state.
  final LiveRoomController controller;

  /// Returns to the original list-entry focus.
  final VoidCallback onClose;

  @override
  State<TvChatPanel> createState() => _TvChatPanelState();
}

class _TvChatPanelState extends State<TvChatPanel> {
  final _body = FocusNode(debugLabel: 'tv complete chat');
  final GlobalKey _panel = GlobalKey();
  late final RoomViewMemory _memory = RoomViewMemory()..chatTab = widget.controller.isArchive ? 1 : 0;

  ScrollPosition? _chatPosition() {
    ScrollPosition? result;
    void findScrollable(Element element) {
      if (result != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        result = (element.state as ScrollableState).position;
        return;
      }
      element.visitChildren(findScrollable);
    }

    void findList(Element element) {
      if (result != null) return;
      // ChatList owns its controller. Locate only its explicit public role,
      // never a nested settings list or the tab view's horizontal position.
      if (element.widget.key == const ValueKey('live-play-chat')) {
        element.visitChildren(findScrollable);
      } else {
        element.visitChildren(findList);
      }
    }

    final root = _panel.currentContext;
    if (root is Element) findList(root);
    return result;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    if (FocusManager.instance.primaryFocus != _body) return KeyEventResult.ignored;
    final older = key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp;
    final newer = key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.pageDown;
    if (!older && !newer) return KeyEventResult.ignored;
    final position = _chatPosition();
    if (position != null && position.hasContentDimensions) {
      final page = key == LogicalKeyboardKey.pageUp || key == LogicalKeyboardKey.pageDown;
      final step = page ? position.viewportDimension * .8 : 120.0;
      position.jumpTo(
        (position.pixels + (older ? step : -step)).clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _body,
    autofocus: true,
    onKeyEvent: _key,
    child: RoomSidePanel(
      key: const ValueKey('tv-complete-chat-panel'),
      title: i18n('danmaku_list'),
      onClose: widget.onClose,
      child: ChatPanel(key: _panel, controller: widget.controller, memory: _memory, composerCollapsed: true),
    ),
  );
}
