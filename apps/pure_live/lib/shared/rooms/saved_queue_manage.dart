import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';

/// Opens the multi-select picker over [saved] rooms and removes the chosen
/// entries in one atomic transaction without touching follows, history or
/// schedules. Stops active rotation when fewer than two playable rooms remain.
Future<void> showSavedQueueRemoveMany(
  BuildContext context, {
  required LiveStore store,
  required List<LiveRoom> saved,
  VoidCallback? onStopRotationIfUnderTwo,
}) async {
  if (saved.isEmpty) return;
  final selected = await pickStoredRooms(
    context,
    title: i18n('room_queue_remove_many_title'),
    confirmLabel: i18n('room_queue_remove_many'),
    sourceRooms: List.unmodifiable(saved),
    initialSource: PickerSource.source,
    allowedSources: const {PickerSource.source},
    maxSelected: saved.length,
    keyPrefix: 'saved-queue-remove',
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

/// Asks for explicit secondary confirmation before emptying the saved room
/// queue, stopping any active queue rotation while keeping room appointments.
Future<void> confirmSavedQueueClear(
  BuildContext context, {
  required LiveStore store,
  required int count,
  VoidCallback? onStopRotation,
}) async {
  if (count <= 0) return;
  final confirmed =
      await showAppDialog<bool>(
        context: context,
        forcedDark: Theme.of(context).brightness == Brightness.dark,
        builder: (dialogContext) {
          final scheme = Theme.of(dialogContext).colorScheme;
          return AppDialog(
            title: i18n('room_queue_clear_title'),
            content: Text(i18n('room_queue_clear_confirm', args: {'count': '$count'})),
            actions: [
              DialogCancelButton(label: i18n('cancel')),
              FilledButton(
                key: const ValueKey('saved-queue-clear-confirm'),
                style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(i18n('room_queue_clear')),
              ),
            ],
          );
        },
      ) ??
      false;
  if (!confirmed) return;
  try {
    final cleared = await store.savedRoomQueue.clear();
    onStopRotation?.call();
    if (cleared > 0) AppNavigator.toast(i18n('room_queue_cleared'));
  } on Object {
    AppNavigator.toast(i18n('room_switch_saved_edit_failed'));
  }
}
