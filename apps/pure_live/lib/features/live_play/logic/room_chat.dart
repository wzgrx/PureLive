import 'package:pure_live/features/live_play/danmaku/super_chat_stats.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';

export 'package:pure_live/features/live_play/danmaku/chat_feed.dart' show ChatLine, ChatLineKind;

/// Read-only chat data for room shells that provide their own presentation.
extension RoomChatOps on LiveRoomController {
  /// Computes the summary only when a history view requests it.
  SuperChatStats get superChatStats => computeSuperChatStats(superChatHistory, superChats);
}
