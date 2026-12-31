import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/saved_queue_add.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// Opens the native TV multi-select picker over [saved] rooms and removes the
/// chosen entries in one atomic transaction, stopping rotation if under two remain.
Future<void> showTvSavedQueueRemoveMany(
  BuildContext context, {
  required LiveStore store,
  required List<LiveRoom> saved,
  VoidCallback? onStopRotationIfUnderTwo,
}) async {
  if (saved.isEmpty) return;
  final selected = await pickTvStoredRooms(
    context,
    title: i18n('room_queue_remove_many_title'),
    confirmLabel: i18n('room_queue_remove_many'),
    sourceRooms: List.unmodifiable(saved),
    initialSource: PickerSource.source,
    allowedSources: const {PickerSource.source},
    maxSelected: saved.length,
  );
  if (selected == null || selected.isEmpty) return;
  try {
    final removed = await store.savedRoomQueue.removeMany(selected);
    if (removed <= 0) return;
    final remaining = await store.savedRoomQueue.all();
    final playable = remaining.where((room) => !SiteIds.isRetired(room.platform)).length;
    if (playable < 2) onStopRotationIfUnderTwo?.call();
    AppNavigator.toast(i18n('room_queue_removed_count', args: {'count': '$removed'}));
  } on Object {
    AppNavigator.toast(i18n('room_switch_saved_edit_failed'));
  }
}

/// Asks for secondary confirmation on TV (default focus on Cancel, danger color)
/// before emptying the saved room queue.
Future<void> confirmTvSavedQueueClear(
  BuildContext context, {
  required LiveStore store,
  required int count,
  VoidCallback? onStopRotation,
}) async {
  if (count <= 0) return;
  final confirmed = await showTvConfirm(
    context,
    title: i18n('room_queue_clear_title'),
    message: i18n('room_queue_clear_confirm', args: {'count': '$count'}),
    confirmLabel: i18n('room_queue_clear'),
    danger: true,
  );
  if (!confirmed) return;
  try {
    final cleared = await store.savedRoomQueue.clear();
    onStopRotation?.call();
    if (cleared > 0) AppNavigator.toast(i18n('room_queue_cleared'));
  } on Object {
    AppNavigator.toast(i18n('room_switch_saved_edit_failed'));
  }
}

/// Native frame and editor over the same additive queue owner.
Future<void> showTvSavedQueueAdd(
  BuildContext context, {
  List<LiveRoom> sourceRooms = const [],
  String titleKey = 'room_queue_add_title',
  String hintKey = 'room_queue_add_hint',
  int maxRooms = SavedRoomQueueStore.maxRooms,
  Future<List<LiveRoom>> Function()? existingRooms,
  Future<String> Function(List<LiveRoom>)? append,
}) => showTvDialog<void>(
  context,
  builder: (dialog) {
    final scale = TvScale.of(dialog);
    final base = Theme.of(dialog);
    return Theme(
      data: base.copyWith(
        textTheme: base.textTheme.copyWith(
          bodyLarge: scale.font(18),
          bodyMedium: scale.font(18),
          bodySmall: scale.font(14),
        ),
      ),
      child: SavedQueueAddDialog(
        titleKey: titleKey,
        hintKey: hintKey,
        maxRooms: maxRooms,
        existingRooms: existingRooms,
        append: append,
        sourceRooms: List.unmodifiable(sourceRooms),
        picker: pickTvStoredRooms,
        editor: (draft, invalidate, enabled, submit) => TvDraftInputField(
          controller: draft,
          hint: i18n('room_related_link'),
          onEditingStarted: invalidate,
          enabled: enabled,
          autofocus: true,
          onSubmitted: submit,
        ),
        frame: (context, content, saving, pick) => TvDialog(
          title: i18n(titleKey),
          width: 720,
          actions: [
            TvButton(label: i18n('close'), onTap: saving ? null : () => Navigator.pop(context)),
            TvButton(
              key: const ValueKey('queue-add-pick'),
              label: i18n('room_queue_pick_many'),
              kind: TvButtonKind.primary,
              onTap: pick,
            ),
          ],
          child: content,
        ),
      ),
    );
  },
);
