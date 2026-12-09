import 'dart:math' as math;

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Snapshot of editable targets; unrelated preset targets cannot be duplicated.
typedef AutomationTargetChoices = ({List<RoomLiveOpenRule> targets, Map<String, String> tags, int maxSelected});

/// Builds a bounded local candidate list from the same sources as the room
/// picker, with selected identities and dynamic tags kept available for removal.
Future<AutomationTargetChoices> automationTargetChoices(
  LiveStore store,
  List<RoomLiveOpenRule> selected, {
  List<LiveRoom> sourceRooms = const [],
}) async {
  final all = await store.roomLiveOpen.all();
  final selectedIds = selected.map((rule) => rule.id).toSet();
  final blocked = {
    for (final rule in all)
      if (!selectedIds.contains(rule.id)) rule.targetKey,
  };
  final targets = {for (final rule in selected) rule.targetKey: rule};
  final tags = await store.tags.all();
  final now = DateTime.now().microsecondsSinceEpoch;
  var index = 0;
  for (final room in [...await store.follows.all(), ...await store.history.all(), ...sourceRooms]) {
    final rule = RoomLiveOpenRule.room(id: 'target-$now-${index++}', target: room);
    if (!blocked.contains(rule.targetKey) && SiteIds.isSupported(room.platform)) {
      targets.putIfAbsent(rule.targetKey, () => rule);
    }
  }
  for (final tag in tags) {
    final rule = RoomLiveOpenRule.tag(id: 'target-$now-${index++}', tag: tag.id);
    if (!blocked.contains(rule.targetKey)) targets.putIfAbsent(rule.targetKey, () => rule);
  }
  final outside = all.where((rule) => !selectedIds.contains(rule.id)).length;
  final duplicates = selected.length - selected.map((rule) => rule.targetKey).toSet().length;
  return (
    targets: List<RoomLiveOpenRule>.unmodifiable(targets.values),
    tags: {for (final tag in tags) tag.id: tag.name},
    maxSelected: math.max(0, RoomLiveOpenStore.maxRules - outside - duplicates),
  );
}

/// An adapter keeps TV input, focus rows and buttons native while sharing
/// selection, filtering and confirmation semantics with phone and desktop.
typedef AutomationTargetRowBuilder = Widget Function(
  BuildContext context,
  RoomLiveOpenRule target,
  String label,
  bool selected,
  VoidCallback toggle,
  int index,
);

/// Native actions over this exact target selection.
typedef AutomationTargetActionsBuilder = Widget Function(
  BuildContext context,
  VoidCallback all,
  VoidCallback invert,
  VoidCallback cancel,
  VoidCallback confirm,
);

/// Edits a target set without writing or navigating; the caller commits the
/// original rule-generation snapshot only after the user confirms.
class RoomAutomationTargets extends StatefulWidget {
  /// The current selected target set is shown checked on first opening.
  const new({
    required this.choices,
    required this.selected,
    required this.onConfirm,
    required this.onCancel,
    this.editFilter,
    this.filterBuilder,
    this.rowBuilder,
    this.actionsBuilder,
    super.key,
  });

  /// Bounded local candidates and current tag labels.
  final AutomationTargetChoices choices;

  /// Original selections, whose kept pause state is retained by the store.
  final List<RoomLiveOpenRule> selected;

  /// Confirmation permits an empty set, explicitly removing selected targets.
  final ValueChanged<List<RoomLiveOpenRule>> onConfirm;

  /// Cancel leaves all persisted rules unchanged.
  final VoidCallback onCancel;

  /// TV uses its native text-entry dialog.
  final Future<String?> Function(String query)? editFilter;

  /// Native focus treatment for the filter action.
  final Widget Function(String query, VoidCallback edit)? filterBuilder;

  /// TV uses focusable option rows.
  final AutomationTargetRowBuilder? rowBuilder;

  /// TV uses focusable native buttons.
  final AutomationTargetActionsBuilder? actionsBuilder;

  @override
  State<RoomAutomationTargets> createState() => _RoomAutomationTargetsState();
}

class _RoomAutomationTargetsState extends State<RoomAutomationTargets> {
  late final Set<String> _selected = widget.selected.map((rule) => rule.targetKey).toSet();
  String _query = '';
  bool _limited = false;
  String _label(RoomLiveOpenRule rule) => rule.room != null
      ? '${rule.room!.displayNick(platformName(rule.room!.platform))} · ${platformName(rule.room!.platform)}'
      : '${i18n('room_automation_tag')}: ${widget.choices.tags[rule.tagId] ?? i18n('room_automation_missing_tag')}';

  void _toggle(String key) => setState(() {
    _limited = false;
    if (_selected.remove(key)) return;
    if (_selected.length >= widget.choices.maxSelected) {
      _limited = true;
      return;
    }
    _selected.add(key);
  });

  @override
  Widget build(BuildContext context) {
    final words = _query.trim().toLowerCase();
    final visible = widget.choices.targets
        .where((rule) => '${_label(rule)} ${rule.room?.roomId ?? rule.tagId}'.toLowerCase().contains(words))
        .toList();
    void all() => setState(() {
      _limited = false;
      for (final rule in visible) {
        if (_selected.contains(rule.targetKey)) continue;
        if (_selected.length >= widget.choices.maxSelected) {
          _limited = true;
          break;
        }
        _selected.add(rule.targetKey);
      }
    });
    void invert() => setState(() {
      _limited = false;
      final previous = _selected.toSet();
      for (final rule in visible) {
        _selected.remove(rule.targetKey);
      }
      for (final rule in visible) {
        if (previous.contains(rule.targetKey)) continue;
        if (_selected.length >= widget.choices.maxSelected) {
          _limited = true;
          break;
        }
        _selected.add(rule.targetKey);
      }
    });
    void confirm() => widget.onConfirm([
      for (final target in widget.choices.targets)
        if (_selected.contains(target.targetKey)) target,
    ]);
    Future<void> filter() async {
      final value = await widget.editFilter!(_query);
      if (mounted && value != null) setState(() => _query = value);
    }

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(i18n('room_automation_batch_targets_hint')),
        const SizedBox(height: 8),
        if (widget.editFilter != null)
          widget.filterBuilder?.call(_query, filter) ??
              TextButton.icon(
                key: const ValueKey('automation-target-filter'),
                icon: const Icon(AppIcons.search),
                label: Text(_query.isEmpty ? i18n('room_picker_filter_hint') : _query),
                onPressed: filter,
              )
        else
          TextField(
            key: const ValueKey('automation-target-filter'),
            decoration: InputDecoration(
              prefixIcon: const Icon(AppIcons.search),
              hintText: i18n('room_picker_filter_hint'),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        const SizedBox(height: 8),
        Text(
          i18n(
            _limited ? 'room_picker_limit' : 'room_picker_selected_short',
            args: {'count': '${_limited ? widget.choices.maxSelected : _selected.length}'},
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: const ValueKey('automation-target-list'),
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final target = visible[index];
              final key = target.targetKey;
              final picked = _selected.contains(key);
              void toggle() => _toggle(key);
              return widget.rowBuilder?.call(context, target, _label(target), picked, toggle, index) ??
                  CheckboxListTile(
                    key: ValueKey('automation-target-$key'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(_label(target)),
                    subtitle: Text(target.room?.roomId ?? target.tagId!),
                    value: picked,
                    onChanged: (_) => toggle(),
                  );
            },
          ),
        ),
        if (widget.actionsBuilder != null)
          widget.actionsBuilder!(context, all, invert, widget.onCancel, confirm)
        else
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                key: const ValueKey('automation-target-all'),
                onPressed: all,
                child: Text(i18n('room_picker_select_all')),
              ),
              TextButton(
                key: const ValueKey('automation-target-invert'),
                onPressed: invert,
                child: Text(i18n('room_picker_invert')),
              ),
              TextButton(onPressed: widget.onCancel, child: Text(i18n('cancel'))),
              TextButton(
                key: const ValueKey('automation-target-confirm'),
                onPressed: confirm,
                child: Text(i18n('confirm')),
              ),
            ],
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final least = MediaQuery.textScalerOf(context).scale(220) + 160;
        final height = math.max(constraints.maxHeight, least);
        return SingleChildScrollView(
          child: SizedBox(height: height, child: content),
        );
      },
    );
  }
}

/// Ordinary theme/dialog frame over the same target selection owner used by TV.
Future<List<RoomLiveOpenRule>?> editRoomAutomationTargets(
  BuildContext context,
  LiveStore store,
  List<RoomLiveOpenRule> selected, {
  List<LiveRoom> sourceRooms = const [],
}) async {
  final choices = await automationTargetChoices(store, selected, sourceRooms: sourceRooms);
  if (!context.mounted) return null;
  return await showAppDialog<List<RoomLiveOpenRule>>(
    context: context,
    builder: (dialog) => AppDialog(
      title: i18n('room_automation_batch_targets'),
      wide: true,
      scrollable: false,
      content: SizedBox(
        height: MediaQuery.sizeOf(dialog).height * 0.65,
        child: RoomAutomationTargets(
          choices: choices,
          selected: selected,
          onCancel: () => Navigator.pop(dialog),
          onConfirm: (targets) => Navigator.pop(dialog, targets),
        ),
      ),
    ),
  );
}
