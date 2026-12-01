import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';

/// One cached sender index per window/container, never a query per message.
final StreamProvider<Map<String, MarkedChatUser>> markedChatUsersProvider =
    StreamProvider.autoDispose<Map<String, MarkedChatUser>>(
      (ref) => ref
          .watch(storeProvider)
          .roomTools
          .watchMarkedUsers()
          .map((users) => {for (final user in users) user.key: user}),
    );

/// Exact platform/sender matching; local or unidentified messages stay ordinary.
MarkedChatUser? markedChatUser(Map<String, MarkedChatUser> index, String platform, LiveMessage? message) {
  if (message == null || message.isLocal || message.type != LiveMessageType.chat) return null;
  final key = RoomToolsStore.markKey(platform, message.userId);
  return key == null ? null : index[key];
}

/// A semantic palette; the star marker accompanies colour in every layout.
Color userMarkColor(MarkedChatUser user, ColorScheme scheme) => switch (user.style) {
  UserMarkStyle.accent => scheme.primary,
  UserMarkStyle.warm => LivePalettes.danmakuGift,
  UserMarkStyle.cool => scheme.secondary,
  UserMarkStyle.rose => scheme.tertiary,
};

/// A bounded lookup closure for a room's video layers, reusing the same index.
Color? Function(LiveMessage)? watchMarkedVideoUsers(WidgetRef ref, String platform, ColorScheme scheme) {
  final index = ref.watch(markedChatUsersProvider).value ?? const <String, MarkedChatUser>{};
  if (index.isEmpty) return null;
  return (message) {
    final user = markedChatUser(index, platform, message);
    return user == null ? null : Color.lerp(userMarkColor(user, scheme), OnVideoColors.foreground, 0.65);
  };
}
