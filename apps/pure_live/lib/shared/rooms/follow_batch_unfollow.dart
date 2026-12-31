import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// Asks for destructive confirmation showing the exact room count, then
/// atomically unfollows [rooms] and clears their tag assignments & per-room
/// live alerts. Returns `null` when canceled or empty.
Future<int?> confirmAndUnfollowBatch(
  BuildContext context, {
  required LiveStore store,
  required Iterable<LiveRoom> rooms,
  bool nativeTv = false,
}) async {
  final unique = <String, LiveRoom>{for (final room in rooms) room.identityKey: room};
  if (unique.isEmpty) return null;
  final message = i18n('favorite_bulk_unfollow_confirm', args: {'count': '${unique.length}'});
  final title = i18n('favorite_bulk_unfollow');
  final confirmed = nativeTv
      ? await showTvConfirm(context, title: title, message: message, confirmLabel: title, danger: true)
      : await showAppConfirmDialog(
          context: context,
          key: const ValueKey('favorite-bulk-unfollow-dialog'),
          title: title,
          message: message,
          confirmLabel: title,
          confirmKey: const ValueKey('favorite-bulk-unfollow-confirm'),
          danger: true,
        );
  if (!confirmed) return null;
  return await store.unfollowRooms(unique.values);
}
