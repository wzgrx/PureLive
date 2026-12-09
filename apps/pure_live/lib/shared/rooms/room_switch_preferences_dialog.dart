import 'dart:async';

import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_list_tags_dialog.dart';
import 'package:pure_live/shared/rooms/room_list_tools.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// A two-level local draft; neither opening nor saving enables auto-switching.
Future<void> showRoomSwitchPreferences(BuildContext context, {required LiveStore store, bool nativeTv = false}) async {
  final snapshot = await store.roomListPreferences.read();
  final tags = await store.tags.all();
  if (!context.mounted) return;
  final editor = _Preferences(store, snapshot, tags, nativeTv);
  if (nativeTv) {
    await showTvDialog<void>(context, builder: (_) => editor);
  } else {
    await showAppDialog<void>(context: context, builder: (_) => editor);
  }
}

Widget _action(bool tv, String label, VoidCallback? callback) =>
    tv ? TvButton(label: label, onTap: callback) : DialogActionButton(label: label, onPressed: callback);

class _Preferences extends StatefulWidget {
  const new(this.store, this.initial, this.tags, this.tv);
  final LiveStore store;
  final RoomListPreferencesSnapshot initial;
  final List<StoreTag> tags;
  final bool tv;
  @override
  State<_Preferences> createState() => _PreferencesState();
}

class _PreferencesState extends State<_Preferences> {
  late RoomSwitchPreference _primary = widget.initial.primary;
  late RoomSwitchPreference _secondary = widget.initial.secondary;
  bool _busy = false;
  String? _error;

  void _change(bool secondary, RoomSwitchPreference value) => setState(() {
    if (secondary) {
      _secondary = value;
    } else {
      _primary = value;
    }
    _error = null;
  });
  Future<void> _keywords(bool secondary) async {
    final old = secondary ? _secondary : _primary;
    final result = await editRoomListText(
      context,
      title: i18n('room_switch_preference_keywords'),
      nativeTv: widget.tv,
      text: old.keywords.join('\n'),
      multiline: true,
      maxLength: 2100,
      hint: i18n('room_switch_preference_words_hint'),
      errorKey: 'room_switch_preference_invalid',
      onSave: (text) async {
        final words = text.split('\n').map((word) => word.trim()).where((word) => word.isNotEmpty).toSet().toList();
        if (words.length > 20 || words.any((word) => word.length > 100)) {
          throw const FormatException('Invalid keywords');
        }
        return words.join('\n');
      },
    );
    if (!mounted || result == null) return;
    _change(
      secondary,
      RoomSwitchPreference(
        keywords: result.isEmpty ? const [] : result.split('\n'),
        tagIds: old.tagIds,
        specialFirst: old.specialFirst,
      ),
    );
  }

  Future<void> _tags(bool secondary) async {
    final old = secondary ? _secondary : _primary;
    final chosen = await pickRoomListTags(context, tags: widget.tags, selected: old.tagIds, nativeTv: widget.tv);
    if (!mounted || chosen == null) return;
    _change(secondary, RoomSwitchPreference(keywords: old.keywords, tagIds: chosen, specialFirst: old.specialFirst));
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.store.roomListPreferences.saveSwitchPreferences(
        expectedRevision: widget.initial.revision,
        primary: _primary,
        secondary: _secondary,
      );
      if (mounted) Navigator.pop(context);
    } on Object {
      if (mounted) setState(() => _error = i18n('room_list_changed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _level(bool secondary) {
    final value = secondary ? _secondary : _primary;
    final roleAvailable = widget.tags.any((tag) => tag.id == widget.initial.specialTagId);
    final heading = i18n(secondary ? 'room_switch_preference_secondary' : 'room_switch_preference_primary');
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(heading, style: Theme.of(context).textTheme.titleSmall),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _action(
                widget.tv,
                '${i18n('room_switch_preference_keywords')} (${value.keywords.length})',
                _busy ? null : () => unawaited(_keywords(secondary)),
              ),
              _action(
                widget.tv,
                '${i18n('room_switch_preference_tags')} (${value.tagIds.length})',
                _busy ? null : () => unawaited(_tags(secondary)),
              ),
              _action(widget.tv, i18n('reset'), _busy ? null : () => _change(secondary, const RoomSwitchPreference())),
            ],
          ),
          if (widget.tv)
            TvOptionRow(
              label: i18n('room_switch_preference_special'),
              current: value.specialFirst,
              onTap: _busy || !roleAvailable && !value.specialFirst
                  ? null
                  : () => _change(
                      secondary,
                      RoomSwitchPreference(
                        keywords: value.keywords,
                        tagIds: value.tagIds,
                        specialFirst: !value.specialFirst,
                      ),
                    ),
            )
          else
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(i18n('room_switch_preference_special')),
              value: value.specialFirst,
              onChanged: _busy || !roleAvailable && !value.specialFirst
                  ? null
                  : (enabled) => _change(
                      secondary,
                      RoomSwitchPreference(keywords: value.keywords, tagIds: value.tagIds, specialFirst: enabled),
                    ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              key: const ValueKey('room-preference-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        _level(false),
        _level(true),
        if (!widget.tags.any((tag) => tag.id == widget.initial.specialTagId))
          Text(
            i18n(widget.initial.specialTagId == null ? 'room_list_special_bind' : 'room_list_special_unavailable'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        Text(i18n('room_switch_preference_hint'), style: Theme.of(context).textTheme.bodySmall),
      ],
    );
    final actions = [
      _action(widget.tv, i18n('cancel'), _busy ? null : () => Navigator.pop(context)),
      _action(widget.tv, i18n('save'), _busy ? null : () => unawaited(_save())),
    ];
    return PopScope(
      canPop: !_busy,
      child: widget.tv
          ? TvDialog(
              title: i18n('room_switch_preference_title'),
              actions: actions,
              child: SingleChildScrollView(child: body),
            )
          : AppDialog(
              title: i18n('room_switch_preference_title'),
              allowShortViewportScroll: true,
              content: body,
              actions: actions,
            ),
    );
  }
}
