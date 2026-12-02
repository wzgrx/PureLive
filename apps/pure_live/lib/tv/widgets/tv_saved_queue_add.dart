import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/saved_queue_add.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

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
