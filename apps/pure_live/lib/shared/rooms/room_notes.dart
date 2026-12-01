import 'dart:async';
import 'dart:developer';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// One save contract for phone, desktop and remote-input wrappers. Failure
/// preserves the draft and the previous stored note; no platform request.
Future<String?> saveRoomNote(LiveStore store, LiveRoom room, String text) async {
  if (text.trim().runes.length > RoomToolsStore.maxNoteLength) return i18n('room_note_too_long');
  try {
    return await store.roomTools.setNote(room, text) ? null : i18n('room_note_save_failed');
  } on Object catch (error, stack) {
    log('Saving room note failed', name: 'RoomNotes', error: error, stackTrace: stack);
    return i18n('room_note_save_failed');
  }
}

/// Edits independent user text using the app's shared, scrollable input
/// dialog. Empty text clears the note without unfollowing the room.
Future<void> editRoomNote(BuildContext context, {required LiveStore store, required LiveRoom room}) async {
  final RoomNote? note;
  try {
    note = await store.roomTools.noteOf(room);
  } on Object catch (error, stack) {
    log('Reading room note failed', name: 'RoomNotes', error: error, stackTrace: stack);
    AppNavigator.toast(i18n('room_note_read_failed'));
    return;
  }
  if (!context.mounted) return;
  await showAppInputDialog(
    context: context,
    key: const ValueKey('room-note-editor'),
    title: i18n('room_note_title'),
    message: '${platformName(room.platform)} · ${room.nick.trim().isEmpty ? room.roomId : room.nick}',
    initial: note?.text ?? '',
    label: i18n('room_note_content'),
    hint: i18n('room_note_hint'),
    confirmLabel: i18n('save'),
    clearLabel: i18n('room_note_clear'),
    maxLength: RoomToolsStore.maxNoteLength,
    maxLines: 6,
    adaptiveLines: true,
    selectAllOnOpen: false,
    messageMaxLines: 1,
    allowEmpty: true,
    keyboardType: TextInputType.multiline,
    fieldKey: const ValueKey('room-note-text'),
    confirmKey: const ValueKey('room-note-save'),
    check: (text) => text.runes.length > RoomToolsStore.maxNoteLength ? i18n('room_note_too_long') : null,
    save: (text) => saveRoomNote(store, room, text),
  );
}

/// The same independent note in every ordinary room-details layout. Its
/// subscription survives audience updates rather than querying on each tick.
class RoomNoteSummary extends StatefulWidget {
  /// Creates the summary over the current room identity.
  const new({required this.store, required this.room, super.key});

  /// Shared local storage.
  final LiveStore store;

  /// Current room, followed or not.
  final LiveRoom room;

  @override
  State<RoomNoteSummary> createState() => _RoomNoteSummaryState();
}

class _RoomNoteSummaryState extends State<RoomNoteSummary> {
  late Stream<RoomNote?> _notes = widget.store.roomTools.watchNote(widget.room);
  @override
  void didUpdateWidget(RoomNoteSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.store, oldWidget.store) || !widget.room.hasSameIdentity(oldWidget.room)) {
      _notes = widget.store.roomTools.watchNote(widget.room);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<RoomNote?>(
    stream: _notes,
    builder: (context, snapshot) {
      final theme = Theme.of(context);
      final text = snapshot.data?.text;
      return Padding(
        key: const ValueKey('room-note-summary'),
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(i18n('room_note_title'), style: theme.textTheme.titleSmall)),
                TextButton.icon(
                  key: const ValueKey('room-note-edit'),
                  onPressed: () => unawaited(editRoomNote(context, store: widget.store, room: widget.room)),
                  icon: const Icon(AppIcons.edit, size: 18),
                  label: Text(
                    i18n(
                      snapshot.hasError
                          ? 'retry'
                          : text == null
                          ? 'add'
                          : 'room_note_edit',
                    ),
                  ),
                ),
              ],
            ),
            if (text != null)
              SelectableText(text, style: theme.textTheme.bodyMedium)
            else
              Text(
                i18n(
                  snapshot.hasError
                      ? 'room_note_read_failed'
                      : snapshot.connectionState == ConnectionState.waiting
                      ? 'room_note_loading'
                      : 'room_note_empty',
                ),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      );
    },
  );
}
