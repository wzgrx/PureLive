import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/remote/native_remote_input.dart';
import 'package:pure_live/shared/rooms/room_notes.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// The native-input adapter for notes; other single-line TV inputs retain
/// their established contract. Tests can replace this boundary independently.
abstract final class TvRoomNoteInput {
  /// Opens the app-owned editor, null when cancelled.
  static Future<String?> Function(BuildContext context, {required String text, required String title}) prompt =
      defaultPrompt;

  /// Android uses its existing app-owned editor with explicit multiline mode.
  /// The hard UTF-16 bound admits every valid 2048-code-point stored note;
  /// the shared save validator enforces the user-facing limit afterward.
  static Future<String?> defaultPrompt(BuildContext context, {required String text, required String title}) async {
    if (Platform.isAndroid) {
      try {
        return await nativePrompt(text: text, title: title);
      } on MissingPluginException {
        /* Fall back only when this embedder lacks the app editor. */
      } on PlatformException {
        /* Keep the same bounded TV input as a fallback. */
      }
    }
    if (!context.mounted) return null;
    return await showTvInput(
      context,
      title: title,
      hint: i18n('room_note_hint'),
      text: text,
      maxLength: RoomToolsStore.maxNoteLength,
      maxLines: 6,
    );
  }

  /// Uses the same app-owned channel with an explicit multiline contract.
  static Future<String?> nativePrompt({required String text, required String title}) => NativeRemoteInput.prompt({
    'title': title,
    'text': text,
    'hint': i18n('room_note_hint'),
    'multiline': true,
    'maxLength': RoomToolsStore.maxNoteLength * 2,
  });
}

/// The card and TV room actions edit the same local note and save contract.
Future<void> showTvRoomNoteEditor(BuildContext context, {required LiveStore store, required LiveRoom room}) async {
  final RoomNote? note;
  try {
    note = await store.roomTools.noteOf(room);
  } on Object {
    AppNavigator.toast(i18n('room_note_read_failed'));
    return;
  }
  if (!context.mounted) return;
  await showTvDialog<void>(
    context,
    builder: (_) => _TvRoomNoteEditor(store: store, room: room, initial: note?.text ?? ''),
  );
}

class _TvRoomNoteEditor extends StatefulWidget {
  const new({required this.store, required this.room, required this.initial});
  final LiveStore store;
  final LiveRoom room;
  final String initial;
  @override
  State<_TvRoomNoteEditor> createState() => _TvRoomNoteEditorState();
}

class _TvRoomNoteEditorState extends State<_TvRoomNoteEditor> {
  late String _draft = widget.initial;
  String? _error;
  bool _busy = false;
  bool _editing = false;
  final ScrollController _scroll = ScrollController();
  final FocusNode _editFocus = FocusNode(debugLabel: 'tv note edit');

  @override
  void dispose() {
    _scroll.dispose();
    _editFocus.dispose();
    super.dispose();
  }

  KeyEventResult _scrollKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_scroll.hasClients) return KeyEventResult.ignored;
    final step = TvScale.of(context).px(80);
    final delta = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => step,
      LogicalKeyboardKey.arrowUp => -step,
      _ => null,
    };
    if (delta == null) return KeyEventResult.ignored;
    _scroll.jumpTo((_scroll.offset + delta).clamp(0.0, _scroll.position.maxScrollExtent));
    return KeyEventResult.handled;
  }

  Future<void> _edit() async {
    if (_busy || _editing) return;
    setState(() => _editing = true);
    try {
      final text = await TvRoomNoteInput.prompt(context, text: _draft, title: i18n('room_note_title'));
      if (text != null && mounted) {
        setState(() {
          _draft = text;
          _error = null;
        });
      }
    } on Object {
      if (mounted) setState(() => _error = i18n('room_note_input_failed'));
    } finally {
      if (mounted) {
        setState(() => _editing = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) _editFocus.requestFocus();
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy || _editing) return;
    setState(() => _busy = true);
    final failed = await saveRoomNote(widget.store, widget.room, _draft);
    if (!mounted) return;
    if (failed == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _error = failed;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TvTheme.of(context);
    final scale = TvScale.of(context);
    final enabled = !_busy && !_editing;
    return PopScope(
      canPop: enabled,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _scrollKey,
        child: TvDialog(
          key: const ValueKey('tv-room-note-editor'),
          title: i18n('room_note_title'),
          subtitle:
              '${platformName(widget.room.platform)} · ${widget.room.nick.trim().isEmpty ? widget.room.roomId : widget.room.nick}',
          subtitleMaxLines: 1,
          size: TvDialogSize.md,
          leading: TvButton(
            key: const ValueKey('tv-room-note-clear'),
            label: i18n('room_note_clear'),
            onTap: enabled && _draft.isNotEmpty
                ? () => setState(() {
                    _draft = '';
                    _error = null;
                  })
                : null,
          ),
          actions: [
            TvButton(
              key: const ValueKey('tv-room-note-edit'),
              label: i18n('room_note_edit'),
              icon: AppIcons.edit,
              focusNode: _editFocus,
              autofocus: true,
              onTap: enabled ? () => unawaited(_edit()) : null,
            ),
            TvButton(
              key: const ValueKey('tv-room-note-cancel'),
              label: i18n('cancel'),
              onTap: enabled ? () => Navigator.pop(context) : null,
            ),
            TvButton(
              key: const ValueKey('tv-room-note-save'),
              label: i18n('save'),
              kind: TvButtonKind.primary,
              leading: _busy
                  ? SizedBox.square(
                      dimension: scale.px(20),
                      child: CircularProgressIndicator(strokeWidth: scale.px(2)),
                    )
                  : null,
              onTap: enabled ? () => unawaited(_save()) : null,
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(top: scale.px(12), bottom: scale.px(8)),
                child: Text(
                  i18n('room_note_remote_hint'),
                  style: scale.font(TvTextSize.small, color: palette.textSecondary),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.symmetric(horizontal: scale.px(8), vertical: scale.px(6)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: scale.px(12)),
                      Container(
                        padding: EdgeInsets.all(scale.px(16)),
                        decoration: BoxDecoration(
                          color: palette.low,
                          borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
                        ),
                        child: Text(
                          _draft.isEmpty ? i18n('room_note_empty') : _draft,
                          key: const ValueKey('tv-room-note-text'),
                          style: scale.font(
                            TvTextSize.body,
                            color: _draft.isEmpty ? palette.textSecondary : palette.text,
                            height: 1.5,
                          ),
                        ),
                      ),
                      SizedBox(height: scale.px(8)),
                      Text(
                        '${_draft.runes.length} / ${RoomToolsStore.maxNoteLength}',
                        style: scale.font(TvTextSize.small, color: palette.textSecondary),
                      ),
                      if (_error case final error?)
                        Text(error, style: scale.font(TvTextSize.small, color: palette.danger)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
