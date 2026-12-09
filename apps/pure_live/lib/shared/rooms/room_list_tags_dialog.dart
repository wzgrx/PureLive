import 'dart:async';

import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// Bounded tag selection over stable IDs, with an optional atomic commit.
Future<List<String>?> pickRoomListTags(
  BuildContext context, {
  required List<StoreTag> tags,
  required List<String> selected,
  bool nativeTv = false,
  bool allowEmpty = true,
  String? title,
  Future<void> Function(List<String>)? onSave,
  Future<StoreTag?> Function(BuildContext)? onCreate,
}) => nativeTv
    ? showTvDialog<List<String>>(
        context,
        builder: (_) => _Tags(tags, selected, onSave, onCreate, title, tv: nativeTv, allowEmpty: allowEmpty),
      )
    : showAppDialog<List<String>>(
        context: context,
        builder: (_) => _Tags(tags, selected, onSave, onCreate, title, tv: nativeTv, allowEmpty: allowEmpty),
      );

class _Tags extends StatefulWidget {
  const new(this.tags, this.selected, this.save, this.create, this.title, {required this.tv, required this.allowEmpty});
  final List<StoreTag> tags;
  final List<String> selected;
  final bool tv;
  final bool allowEmpty;
  final String? title;
  final Future<void> Function(List<String>)? save;
  final Future<StoreTag?> Function(BuildContext)? create;
  @override
  State<_Tags> createState() => _TagsState();
}

class _TagsState extends State<_Tags> {
  late final Set<String> _selected = widget.selected.toSet();
  late final _tags = List<StoreTag>.of(widget.tags);
  bool _busy = false;
  String? _error;
  void _toggle(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
    _error = null;
  });
  Future<void> _save() async {
    if (_busy || !widget.allowEmpty && _selected.isEmpty) return;
    setState(() => _busy = true);
    try {
      final ids = _selected.toList();
      await widget.save?.call(ids);
      if (mounted) Navigator.pop(context, ids);
    } on Object {
      if (mounted) setState(() => _error = i18n('room_list_changed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final tag = await widget.create?.call(context);
    if (!mounted || tag == null) return;
    setState(() {
      if (!_tags.any((other) => other.id == tag.id)) _tags.add(tag);
      _selected.add(tag.id);
      _error = null;
    });
  }

  Widget _action(String label, VoidCallback? callback) =>
      widget.tv ? TvButton(label: label, onTap: callback) : DialogActionButton(label: label, onPressed: callback);
  @override
  Widget build(BuildContext context) {
    final body = SizedBox(
      height: MediaQuery.sizeOf(context).height * .42,
      child: Column(
        children: [
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: widget.tv
                  ? TvDialogText(_error!)
                  : Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: _tags.length,
              itemBuilder: (context, index) {
                final tag = _tags[index];
                return widget.tv
                    ? TvOptionRow(
                        label: tag.name,
                        current: _selected.contains(tag.id),
                        onTap: _busy ? null : () => _toggle(tag.id),
                      )
                    : CheckboxListTile(
                        value: _selected.contains(tag.id),
                        title: Text(tag.name),
                        onChanged: _busy ? null : (_) => _toggle(tag.id),
                      );
              },
            ),
          ),
        ],
      ),
    );
    final actions = [
      if (widget.create != null) _action(i18n('room_tags_new'), _busy ? null : () => unawaited(_create())),
      _action(i18n('clear'), _busy ? null : () => setState(_selected.clear)),
      _action(i18n('cancel'), _busy ? null : () => Navigator.pop(context)),
      _action(i18n('save'), _busy || !widget.allowEmpty && _selected.isEmpty ? null : () => unawaited(_save())),
    ];
    return PopScope(
      canPop: !_busy,
      child: widget.tv
          ? TvDialog(title: widget.title ?? i18n('room_switch_preference_tags'), actions: actions, child: body)
          : AppDialog(
              title: widget.title ?? i18n('room_switch_preference_tags'),
              content: body,
              scrollable: false,
              actions: actions,
            ),
    );
  }
}
