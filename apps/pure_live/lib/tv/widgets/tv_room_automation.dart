import 'dart:async';
import 'dart:math' as math;

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_automation_manager.dart';
import 'package:pure_live/shared/rooms/room_automation_targets.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_schedule_dialog.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_saved_queue_add.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';

/// Native remote time entry over the same atomic schedule writer.
Future<bool> editTvRoomAppointments(
  BuildContext context,
  RoomScheduleStore store,
  List<LiveRoom> rooms, {
  RoomOpenSchedule? existing,
  List<RoomOpenSchedule>? selected,
}) async {
  if (rooms.isEmpty) return false;
  final kind = await showTvChoice<RoomScheduleInput>(
    context,
    title: i18n('room_schedule_title'),
    options: [
      for (final kind in RoomScheduleInput.values)
        TvChoice(
          value: kind,
          label: i18n(kind == RoomScheduleInput.daily ? 'room_schedule_daily' : 'room_schedule_countdown'),
        ),
    ],
  );
  if (!context.mounted || kind == null) return false;
  final minute = existing?.dailyMinute ?? 480;
  final daily = kind == RoomScheduleInput.daily;
  final value = await showTvInput(
    context,
    title: i18n(daily ? 'room_schedule_daily_input' : 'room_schedule_countdown_input'),
    numeric: true,
    maxLength: 5,
    text: daily ? '${(minute ~/ 60).toString().padLeft(2, '0')}${(minute % 60).toString().padLeft(2, '0')}' : '60',
  );
  if (!context.mounted || value == null) return false;
  final now = DateTime.now();
  final tasks = <RoomOpenSchedule>[];
  for (final (index, room) in rooms.indexed) {
    final task = parseRoomAppointment(
      room,
      kind,
      value,
      now,
      id: existing?.id ?? '${now.microsecondsSinceEpoch}-$index',
    );
    if (task == null) {
      AppNavigator.toast(i18n('room_schedule_invalid'));
      return false;
    }
    tasks.add(task.copyWith(enabled: existing?.enabled ?? true));
  }
  final expected = selected ?? (existing == null ? null : [existing]);
  if (expected != null) {
    final first = tasks.first;
    final saved = await store.rescheduleMany(expected, dailyMinute: first.dailyMinute, onceAt: first.onceAt);
    if (!saved && context.mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
    return saved;
  }
  return await store.putMany(tasks);
}

/// Native pause/edit/remove actions used from the room and global manager.
Future<void> showTvRoomAppointmentActions(BuildContext context, RoomScheduleStore store, RoomOpenSchedule task) async {
  final action = await showTvChoice<String>(
    context,
    title: roomAppointmentLabel(task),
    options: [
      TvChoice(value: 'edit', label: i18n('room_automation_edit')),
      TvChoice(value: 'toggle', label: i18n(task.enabled ? 'room_automation_pause' : 'room_automation_enable')),
      TvChoice(value: 'remove', label: i18n('room_schedule_remove')),
    ],
  );
  if (!context.mounted) return;
  if (action == 'edit') {
    await editTvRoomAppointments(context, store, [task.room], existing: task);
    return;
  }
  if (action == 'toggle') {
    final saved = await store.setEnabledMany([task], !task.enabled);
    if (!saved && context.mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
    return;
  }
  if (action == 'remove') {
    final yes = await showTvConfirm(
      context,
      title: i18n('room_schedule_remove'),
      message: roomAppointmentLabel(task),
      confirmLabel: i18n('delete'),
      danger: true,
    );
    if (yes) {
      final saved = await store.removeMany([task]);
      if (!saved && context.mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
    }
  }
}

/// Global preset management inside a single stateful tabbed `LG=760` dialog
/// (`TV-122`, replacing the modal `while` reopen loop).
Future<void> showTvRoomAutomation(
  BuildContext context,
  LiveStore store, {
  List<LiveRoom> sourceRooms = const [],
  bool live = false,
}) => showTvDialog<void>(
  context,
  builder: (_) => _TvRoomAutomationDialog(store: store, sourceRooms: sourceRooms, initialLive: live),
);

class _TvRoomAutomationDialog extends StatefulWidget {
  const new({required this.store, required this.sourceRooms, required this.initialLive});

  final LiveStore store;
  final List<LiveRoom> sourceRooms;
  final bool initialLive;

  @override
  State<_TvRoomAutomationDialog> createState() => _TvRoomAutomationDialogState();
}

class _TvRoomAutomationDialogState extends State<_TvRoomAutomationDialog> {
  late bool _live = widget.initialLive;
  List<RoomOpenSchedule> _schedules = const [];
  List<RoomLiveOpenRule> _rules = const [];
  List<StoreTag> _tags = const [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    try {
      final schedules = await widget.store.roomSchedules.all();
      final rules = await widget.store.roomLiveOpen.all();
      final tags = await widget.store.tags.all();
      if (!mounted) return;
      setState(() {
        _schedules = schedules;
        _rules = rules;
        _tags = tags;
        _loading = false;
      });
    } on Object {
      if (mounted) {
        setState(() => _loading = false);
        AppNavigator.toast(i18n('room_schedule_edit_failed'));
      }
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
      await _reload();
    } on Object {
      if (mounted) AppNavigator.toast(i18n('room_schedule_edit_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() => _run(() async {
    await showTvSavedQueueAdd(
      context,
      sourceRooms: widget.sourceRooms,
      titleKey: _live ? 'room_live_open_title' : 'room_schedule_title',
      hintKey: 'room_automation_add_hint',
      maxRooms: RoomLiveOpenStore.maxRules,
      existingRooms: () async =>
          _live ? [for (final r in await widget.store.roomLiveOpen.all()) ?r.room] : <LiveRoom>[],
      append: (rooms) async => _live
          ? await addLiveOpenRooms(widget.store, rooms)
          : i18n(
              await editTvRoomAppointments(context, widget.store.roomSchedules, rooms)
                  ? 'room_schedule_saved'
                  : 'cancel',
            ),
    );
  });

  Future<void> _addByTag() => _run(() async {
    final tag = await showTvChoice<StoreTag>(
      context,
      title: i18n('room_automation_tag'),
      options: [for (final tag in _tags) TvChoice(value: tag, label: tag.name)],
    );
    if (tag == null || !mounted) return;
    if (_live) {
      if (!_rules.any((r) => r.tagId == tag.id)) {
        await widget.store.roomLiveOpen.put(
          RoomLiveOpenRule.tag(id: 'tag-${DateTime.now().microsecondsSinceEpoch}', tag: tag.id),
        );
      }
    } else {
      final assignments = await widget.store.tags.assignments();
      final members = [
        for (final room in await widget.store.follows.all())
          if (assignments[room.identityKey]?.contains(tag.id) ?? false) room,
      ];
      if (!mounted) return;
      if (members.isEmpty) {
        AppNavigator.toast(i18n('room_automation_empty_tag'));
        return;
      }
      final picked = await pickTvStoredRooms(
        context,
        sourceRooms: members,
        initialSource: PickerSource.source,
        maxSelected: RoomScheduleStore.maxSchedules,
      );
      if (!mounted) return;
      if (picked != null && picked.isNotEmpty) {
        await editTvRoomAppointments(context, widget.store.roomSchedules, picked);
      }
    }
  });

  Future<void> _batch() =>
      _run(() => showTvRoomAutomationBatch(context, widget.store, live: _live, sourceRooms: widget.sourceRooms));

  Future<void> _ruleAction(RoomLiveOpenRule rule) => _run(() async {
    final tagMap = {for (final tag in _tags) tag.id: tag.name};
    final label = liveOpenRuleLabel(rule, tagMap);
    final action = await showTvChoice<String>(
      context,
      title: label,
      options: [
        TvChoice(value: 'toggle', label: i18n(rule.enabled ? 'room_automation_pause' : 'room_automation_enable')),
        TvChoice(value: 'remove', label: i18n('delete')),
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'toggle') {
      final saved = await widget.store.roomLiveOpen.setEnabledMany([rule], !rule.enabled);
      if (!saved && mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
    } else if (action == 'remove') {
      final yes = await showTvConfirm(
        context,
        title: i18n('delete'),
        message: label,
        confirmLabel: i18n('delete'),
        danger: true,
      );
      if (yes) {
        final saved = await widget.store.roomLiveOpen.removeMany([rule]);
        if (!saved && mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
      }
    }
  });

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    final refresh = widget.store.settings.get(Settings.autoRefreshFavorite);
    final tagMap = {for (final tag in _tags) tag.id: tag.name};
    final count = _live ? _rules.length : _schedules.length;
    return TvDialog(
      key: const ValueKey('tv-room-automation-dialog'),
      title: i18n(_live ? 'room_live_open_title' : 'room_schedule_title'),
      subtitle: i18n(
        _live ? (refresh ? 'room_live_open_hint' : 'room_live_open_paused_hint') : 'room_schedule_foreground_hint',
      ),
      size: TvDialogSize.lg,
      actions: [
        TvButton(
          key: const ValueKey('tv-automation-close'),
          label: i18n('close'),
          onTap: _busy ? null : () => Navigator.pop(context),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final least = textScale * 220 + 180;
          final available = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : MediaQuery.sizeOf(context).height * 0.56;
          final height = math.max(available, least);
          return SingleChildScrollView(
            child: SizedBox(
              height: height,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: scale.px(8)),
                  TvTabBar(
                    small: true,
                    tabs: [
                      TvTab(
                        id: 'schedule',
                        label: i18n('room_schedule_title'),
                        icon: TvIcons.scheduledOpen,
                        badge: _schedules.length,
                      ),
                      TvTab(
                        id: 'live',
                        label: i18n('room_live_open_title'),
                        icon: TvIcons.liveInterruption,
                        badge: _rules.length,
                      ),
                    ],
                    selected: _live ? 1 : 0,
                    onSelect: (index) => setState(() => _live = index == 1),
                  ),
                  SizedBox(height: scale.px(8)),
                  Wrap(
                    spacing: scale.px(8),
                    runSpacing: scale.px(8),
                    children: [
                      TvButton(
                        key: const ValueKey('tv-automation-add'),
                        small: true,
                        icon: AppIcons.follow,
                        label: i18n('room_automation_add'),
                        autofocus: true,
                        onTap: _busy ? null : () => unawaited(_add()),
                      ),
                      if (_tags.isNotEmpty)
                        TvButton(
                          key: const ValueKey('tv-automation-tag'),
                          small: true,
                          icon: TvIcons.tags,
                          label: i18n('room_automation_tag'),
                          onTap: _busy ? null : () => unawaited(_addByTag()),
                        ),
                      TvButton(
                        key: const ValueKey('tv-automation-batch-open'),
                        small: true,
                        icon: TvIcons.manage,
                        label: i18n('room_automation_batch'),
                        onTap: _busy ? null : () => unawaited(_batch()),
                      ),
                    ],
                  ),
                  if (_live) ...[
                    SizedBox(height: scale.px(8)),
                    TvSettingsGroup(
                      children: [
                        TvSwitchRow(
                          key: const ValueKey('tv-automation-auto-refresh'),
                          id: 'automation-auto-refresh',
                          title: i18n('room_live_open_refresh'),
                          value: refresh,
                          onChanged: _busy
                              ? null
                              : (value) => unawaited(
                                  _run(() => widget.store.settings.set(Settings.autoRefreshFavorite, value)),
                                ),
                        ),
                      ],
                    ),
                  ],
                  SizedBox(height: scale.px(8)),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : count == 0
                        ? Center(
                            child: Text(
                              i18n('no_data'),
                              style: scale.font(TvTextSize.body, color: palette.textSecondary),
                            ),
                          )
                        : ListView.builder(
                            padding: EdgeInsets.only(right: scale.px(6)),
                            itemCount: count,
                            itemBuilder: (context, index) {
                              if (_live) {
                                final rule = _rules[index];
                                return TvOptionRow(
                                  key: ValueKey('tv-automation-rule-${rule.id}'),
                                  icon: TvIcons.liveInterruption,
                                  label: liveOpenRuleLabel(rule, tagMap),
                                  description: i18n(
                                    rule.failed
                                        ? 'room_automation_failed'
                                        : rule.enabled && refresh
                                        ? 'room_automation_enabled'
                                        : 'room_automation_paused',
                                  ),
                                  onTap: _busy ? null : () => unawaited(_ruleAction(rule)),
                                );
                              }
                              final task = _schedules[index];
                              return TvOptionRow(
                                key: ValueKey('tv-automation-schedule-${task.id}'),
                                icon: TvIcons.scheduledOpen,
                                label: task.room.displayNick(platformName(task.room.platform)),
                                description:
                                    '${roomAppointmentLabel(task)} · ${i18n(roomScheduleStateKey(task, DateTime.now()))}',
                                onTap: _busy
                                    ? null
                                    : () => unawaited(
                                        _run(
                                          () => showTvRoomAppointmentActions(context, widget.store.roomSchedules, task),
                                        ),
                                      ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Native remote multi-selection over saved rule IDs, not room identities.
Future<void> showTvRoomAutomationBatch(
  BuildContext context,
  LiveStore store, {
  bool live = false,
  List<LiveRoom> sourceRooms = const [],
}) async {
  final items = live ? await store.roomLiveOpen.all() : await store.roomSchedules.all();
  final tags = {for (final tag in await store.tags.all()) tag.id: tag.name};
  if (!context.mounted) return;
  await showTvDialog<void>(
    context,
    builder: (_) => _TvAutomationBatch(store: store, live: live, items: items, tags: tags, sourceRooms: sourceRooms),
  );
}

class _TvAutomationBatch extends StatefulWidget {
  const new({
    required this.store,
    required this.live,
    required this.items,
    required this.tags,
    required this.sourceRooms,
  });
  final LiveStore store;
  final bool live;
  final List<Object> items;
  final Map<String, String> tags;
  final List<LiveRoom> sourceRooms;
  @override
  State<_TvAutomationBatch> createState() => _TvAutomationBatchState();
}

class _TvAutomationBatchState extends State<_TvAutomationBatch> {
  late List<Object> _items = widget.items;
  final Map<String, Object> _selected = {};
  String _query = '';
  bool _busy = false;
  String _id(Object item) => item is RoomOpenSchedule ? item.id : (item as RoomLiveOpenRule).id;
  String _label(Object item) => item is RoomOpenSchedule
      ? item.room.displayNick(platformName(item.room.platform))
      : liveOpenRuleLabel(item as RoomLiveOpenRule, widget.tags);
  String _description(Object item) => item is RoomOpenSchedule
      ? '${roomAppointmentLabel(item)} · ${i18n(roomScheduleStateKey(item, DateTime.now()))}'
      : i18n((item as RoomLiveOpenRule).enabled ? 'room_automation_enabled' : 'room_automation_paused');
  String _search(Object item) => item is RoomOpenSchedule
      ? '${_label(item)} ${item.room.roomId} ${platformName(item.room.platform)}'
      : '${_label(item)} ${(item as RoomLiveOpenRule).room?.roomId ?? item.tagId}';

  Future<void> _filter() async {
    final value = await showTvInput(context, title: i18n('room_picker_filter_hint'), text: _query);
    if (mounted && value != null) setState(() => _query = value);
  }

  Future<void> _action(String action) async {
    if (_busy || _selected.isEmpty) return;
    setState(() => _busy = true);
    try {
      final schedules = _selected.values.whereType<RoomOpenSchedule>().toList();
      final rules = _selected.values.whereType<RoomLiveOpenRule>().toList();
      bool saved;
      if (action == 'edit') {
        if (widget.live) {
          final choices = await automationTargetChoices(widget.store, rules, sourceRooms: widget.sourceRooms);
          if (!mounted) return;
          final targets = await showTvDialog<List<RoomLiveOpenRule>>(
            context,
            builder: (dialog) {
              final scale = TvScale.of(dialog);
              return TvDialog(
                title: i18n('room_automation_batch_targets'),
                size: TvDialogSize.lg,
                child: SizedBox(
                  height: MediaQuery.sizeOf(dialog).height * 0.56,
                  child: RoomAutomationTargets(
                    choices: choices,
                    selected: rules,
                    editFilter: (query) => showTvInput(dialog, title: i18n('room_picker_filter_hint'), text: query),
                    filterBuilder: (query, edit) => TvButton(
                      key: const ValueKey('tv-automation-target-filter'),
                      small: true,
                      label: query.isEmpty ? i18n('room_picker_filter_short') : query,
                      onTap: edit,
                    ),
                    rowBuilder: (context, target, label, selected, toggle, index) => Semantics(
                      checked: selected,
                      child: TvOptionRow(
                        key: ValueKey('tv-automation-target-${target.targetKey}'),
                        label: label,
                        autofocus: index == 0,
                        leading: TvTick(ticked: selected),
                        onTap: toggle,
                      ),
                    ),
                    actionsBuilder: (context, all, invert, cancel, confirm) => Wrap(
                      spacing: scale.px(8),
                      runSpacing: scale.px(8),
                      children: [
                        TvButton(small: true, label: i18n('room_picker_select_all'), onTap: all),
                        TvButton(small: true, label: i18n('room_picker_invert'), onTap: invert),
                        TvButton(small: true, label: i18n('cancel'), onTap: cancel),
                        TvButton(
                          key: const ValueKey('tv-automation-target-confirm'),
                          small: true,
                          kind: TvButtonKind.primary,
                          label: i18n('confirm'),
                          onTap: confirm,
                        ),
                      ],
                    ),
                    onCancel: () => Navigator.pop(dialog),
                    onConfirm: (targets) => Navigator.pop(dialog, targets),
                  ),
                ),
              );
            },
          );
          if (targets == null || !mounted) return;
          saved = await widget.store.roomLiveOpen.replaceTargets(rules, targets);
        } else {
          saved = await editTvRoomAppointments(
            context,
            widget.store.roomSchedules,
            schedules.map((row) => row.room).toList(),
            selected: schedules,
          );
          if (!saved) return;
        }
      } else if (action == 'remove') {
        final yes = await showTvConfirm(
          context,
          title: i18n('room_automation_batch_cancel'),
          message: i18n('room_automation_batch_cancel_confirm', args: {'count': '${_selected.length}'}),
          confirmLabel: i18n('delete'),
          danger: true,
        );
        if (!yes || !mounted) return;
        saved = widget.live
            ? await widget.store.roomLiveOpen.removeMany(rules)
            : await widget.store.roomSchedules.removeMany(schedules);
      } else {
        final enabled = action == 'enable';
        saved = widget.live
            ? await widget.store.roomLiveOpen.setEnabledMany(rules, enabled)
            : await widget.store.roomSchedules.setEnabledMany(schedules, enabled);
      }
      final current = widget.live ? await widget.store.roomLiveOpen.all() : await widget.store.roomSchedules.all();
      if (!mounted) return;
      AppNavigator.toast(i18n(saved ? 'room_automation_batch_applied' : 'room_automation_batch_changed'));
      setState(() {
        _items = current;
        _selected.clear();
      });
    } on Object {
      if (mounted) AppNavigator.toast(i18n('room_schedule_edit_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    final words = _query.trim().toLowerCase();
    final visible = _items.where((item) => _search(item).toLowerCase().contains(words)).toList();
    return PopScope(
      canPop: !_busy,
      child: TvDialog(
        key: const ValueKey('tv-automation-batch'),
        title: i18n(widget.live ? 'room_live_open_title' : 'room_schedule_title'),
        subtitle: i18n('room_automation_batch_scope'),
        size: TvDialogSize.lg,
        actions: [TvButton(label: i18n('close'), onTap: _busy ? null : () => Navigator.pop(context))],
        child: LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1);
            final least = textScale * 220 + 180;
            final available = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : MediaQuery.sizeOf(context).height * 0.58;
            final height = math.max(available, least);
            return SingleChildScrollView(
              child: SizedBox(
                height: height,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: scale.px(8)),
                    Text(
                      _selected.isEmpty
                          ? '${i18n('room_picker_selected_short', args: {'count': '0'})} · ${i18n('room_automation_batch_empty')}'
                          : i18n('room_picker_selected_short', args: {'count': '${_selected.length}'}),
                      style: scale.font(TvTextSize.small, color: palette.textSecondary),
                    ),
                    SizedBox(height: scale.px(8)),
                    Wrap(
                      spacing: scale.px(8),
                      runSpacing: scale.px(8),
                      children: [
                        TvButton(
                          key: const ValueKey('tv-automation-filter'),
                          small: true,
                          label: _query.isEmpty ? i18n('room_picker_filter_short') : _query,
                          onTap: _busy ? null : () => unawaited(_filter()),
                        ),
                        TvButton(
                          key: const ValueKey('tv-automation-select-all'),
                          small: true,
                          label: i18n('room_picker_select_all'),
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                  for (final item in visible) {
                                    _selected.putIfAbsent(_id(item), () => item);
                                  }
                                }),
                        ),
                        TvButton(
                          key: const ValueKey('tv-automation-invert'),
                          small: true,
                          label: i18n('room_picker_invert'),
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                  for (final item in visible) {
                                    if (_selected.remove(_id(item)) == null) _selected[_id(item)] = item;
                                  }
                                }),
                        ),
                        for (final action in ['edit', 'pause', 'enable', 'remove'])
                          TvButton(
                            key: ValueKey('tv-automation-batch-$action'),
                            small: true,
                            kind: action == 'remove' ? TvButtonKind.danger : TvButtonKind.normal,
                            label: i18n(switch (action) {
                              'edit' => 'room_automation_batch_edit',
                              'pause' => 'room_automation_pause',
                              'enable' => 'room_automation_enable',
                              _ => 'room_automation_batch_cancel',
                            }),
                            onTap: _busy || _selected.isEmpty ? null : () => unawaited(_action(action)),
                          ),
                      ],
                    ),
                    SizedBox(height: scale.px(8)),
                    Expanded(
                      child: ListView.builder(
                        padding: EdgeInsets.only(right: scale.px(6)),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final item = visible[index];
                          final id = _id(item);
                          final selected = _selected.containsKey(id);
                          return Semantics(
                            checked: selected,
                            child: TvOptionRow(
                              key: ValueKey('tv-automation-pick-$id'),
                              label: _label(item),
                              description: _description(item),
                              autofocus: index == 0,
                              leading: TvTick(ticked: selected),
                              onTap: _busy
                                  ? null
                                  : () => setState(() {
                                      if (_selected.remove(id) == null) _selected[id] = item;
                                    }),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
