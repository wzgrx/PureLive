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
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_saved_queue_add.dart';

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

/// Global preset management with native focus, indexed lists and text input.
Future<void> showTvRoomAutomation(
  BuildContext context,
  LiveStore store, {
  List<LiveRoom> sourceRooms = const [],
  bool live = false,
}) async {
  var showingLive = live;
  try {
    while (context.mounted) {
      final schedules = await store.roomSchedules.all();
      final rules = await store.roomLiveOpen.all();
      final tags = await store.tags.all();
      if (!context.mounted) return;
      final refresh = store.settings.get(Settings.autoRefreshFavorite);
      final choice = await showTvChoice<Object>(
        context,
        title: i18n(showingLive ? 'room_live_open_title' : 'room_schedule_title'),
        subtitle: i18n(
          showingLive
              ? (refresh ? 'room_live_open_hint' : 'room_live_open_paused_hint')
              : 'room_schedule_foreground_hint',
        ),
        options: [
          TvChoice(value: 'tab', label: i18n(showingLive ? 'room_schedule_title' : 'room_live_open_title')),
          TvChoice(value: 'add', label: i18n('room_automation_add')),
          if (showingLive) TvChoice(value: 'refresh', label: '${refresh ? '✓ ' : ''}${i18n('room_live_open_refresh')}'),
          if (tags.isNotEmpty) TvChoice(value: 'tag', label: i18n('room_automation_tag')),
          TvChoice(value: 'batch', label: i18n('room_automation_batch')),
          if (showingLive)
            for (final rule in rules)
              TvChoice(
                value: rule,
                label: liveOpenRuleLabel(rule, {for (final tag in tags) tag.id: tag.name}),
                description: i18n(
                  rule.failed
                      ? 'room_automation_failed'
                      : rule.enabled && refresh
                      ? 'room_automation_enabled'
                      : 'room_automation_paused',
                ),
              ),
          if (!showingLive)
            for (final task in schedules)
              TvChoice(
                value: task,
                label: task.room.displayNick(platformName(task.room.platform)),
                description: '${roomAppointmentLabel(task)} · ${i18n(roomScheduleStateKey(task, DateTime.now()))}',
              ),
        ],
      );
      if (!context.mounted || choice == null) return;
      if (choice == 'batch') {
        await showTvRoomAutomationBatch(context, store, live: showingLive, sourceRooms: sourceRooms);
        continue;
      }
      if (choice == 'tab') {
        showingLive = !showingLive;
        continue;
      }
      if (choice == 'refresh') {
        await store.settings.set(Settings.autoRefreshFavorite, !refresh);
        continue;
      }
      if (choice == 'add') {
        await showTvSavedQueueAdd(
          context,
          sourceRooms: sourceRooms,
          titleKey: showingLive ? 'room_live_open_title' : 'room_schedule_title',
          hintKey: 'room_automation_add_hint',
          maxRooms: RoomLiveOpenStore.maxRules,
          existingRooms: () async =>
              showingLive ? [for (final r in await store.roomLiveOpen.all()) ?r.room] : <LiveRoom>[],
          append: (rooms) async => showingLive
              ? await addLiveOpenRooms(store, rooms)
              : i18n(
                  await editTvRoomAppointments(context, store.roomSchedules, rooms) ? 'room_schedule_saved' : 'cancel',
                ),
        );
        continue;
      }
      if (choice == 'tag') {
        final tag = await showTvChoice<StoreTag>(
          context,
          title: i18n('room_automation_tag'),
          options: [for (final tag in tags) TvChoice(value: tag, label: tag.name)],
        );
        if (tag != null && context.mounted) {
          if (showingLive) {
            if (!rules.any((r) => r.tagId == tag.id)) {
              await store.roomLiveOpen.put(
                RoomLiveOpenRule.tag(id: 'tag-${DateTime.now().microsecondsSinceEpoch}', tag: tag.id),
              );
            }
          } else {
            final assignments = await store.tags.assignments();
            final members = [
              for (final room in await store.follows.all())
                if (assignments[room.identityKey]?.contains(tag.id) ?? false) room,
            ];
            if (!context.mounted) return;
            if (members.isEmpty) {
              AppNavigator.toast(i18n('room_automation_empty_tag'));
              continue;
            }
            final picked = await pickTvStoredRooms(
              context,
              sourceRooms: members,
              initialSource: PickerSource.source,
              maxSelected: RoomScheduleStore.maxSchedules,
            );
            if (!context.mounted) return;
            if (picked != null && picked.isNotEmpty) await editTvRoomAppointments(context, store.roomSchedules, picked);
          }
        }
        continue;
      }
      if (choice is RoomOpenSchedule) {
        await showTvRoomAppointmentActions(context, store.roomSchedules, choice);
        continue;
      }
      if (choice is RoomLiveOpenRule) {
        final action = await showTvChoice<String>(
          context,
          title: liveOpenRuleLabel(choice, {for (final tag in tags) tag.id: tag.name}),
          options: [
            TvChoice(value: 'toggle', label: i18n(choice.enabled ? 'room_automation_pause' : 'room_automation_enable')),
            TvChoice(value: 'remove', label: i18n('delete')),
          ],
        );
        if (!context.mounted) return;
        if (action == 'toggle') {
          final saved = await store.roomLiveOpen.setEnabledMany([choice], !choice.enabled);
          if (!saved && context.mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
        }
        if (action == 'remove') {
          if (!context.mounted) return;
          final yes = await showTvConfirm(
            context,
            title: i18n('delete'),
            message: liveOpenRuleLabel(choice, {for (final tag in tags) tag.id: tag.name}),
            confirmLabel: i18n('delete'),
            danger: true,
          );
          if (yes) {
            final saved = await store.roomLiveOpen.removeMany([choice]);
            if (!saved && context.mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
          }
        }
      }
    }
  } on Object {
    if (context.mounted) AppNavigator.toast(i18n('room_schedule_edit_failed'));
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
            builder: (dialog) => TvDialog(
              title: i18n('room_automation_batch_targets'),
              width: 720,
              child: SizedBox(
                height: MediaQuery.sizeOf(dialog).height * 0.65,
                child: RoomAutomationTargets(
                  choices: choices,
                  selected: rules,
                  editFilter: (query) => showTvInput(dialog, title: i18n('room_picker_filter_hint'), text: query),
                  filterBuilder: (query, edit) => TvButton(
                    key: const ValueKey('tv-automation-target-filter'),
                    label: query.isEmpty ? i18n('room_picker_filter_short') : query,
                    onTap: edit,
                  ),
                  rowBuilder: (context, target, label, selected, toggle, index) => Semantics(
                    checked: selected,
                    child: TvOptionRow(
                      key: ValueKey('tv-automation-target-${target.targetKey}'),
                      label: label,
                      current: selected,
                      autofocus: index == 0,
                      leading: Icon(selected ? AppIcons.choiceOn : AppIcons.choiceOff),
                      onTap: toggle,
                    ),
                  ),
                  actionsBuilder: (context, all, invert, cancel, confirm) => Wrap(
                    spacing: 8,
                    children: [
                      TvButton(label: i18n('room_picker_select_all'), onTap: all),
                      TvButton(label: i18n('room_picker_invert'), onTap: invert),
                      TvButton(label: i18n('cancel'), onTap: cancel),
                      TvButton(
                        key: const ValueKey('tv-automation-target-confirm'),
                        label: i18n('confirm'),
                        onTap: confirm,
                      ),
                    ],
                  ),
                  onCancel: () => Navigator.pop(dialog),
                  onConfirm: (targets) => Navigator.pop(dialog, targets),
                ),
              ),
            ),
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
    final words = _query.trim().toLowerCase();
    final visible = _items.where((item) => _search(item).toLowerCase().contains(words)).toList();
    return PopScope(
      canPop: !_busy,
      child: TvDialog(
        key: const ValueKey('tv-automation-batch'),
        title: i18n(widget.live ? 'room_live_open_title' : 'room_schedule_title'),
        width: 720,
        actions: [TvButton(label: i18n('close'), onTap: _busy ? null : () => Navigator.pop(context))],
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.65,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: SizedBox(
                height: math.max(constraints.maxHeight, MediaQuery.textScalerOf(context).scale(200) + 180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(i18n('room_automation_batch_scope')),
                    if (_selected.isEmpty) Text(i18n('room_automation_batch_empty')),
                    Text(i18n('room_picker_selected_short', args: {'count': '${_selected.length}'})),
                    Wrap(
                      spacing: 8,
                      children: [
                        TvButton(
                          key: const ValueKey('tv-automation-filter'),
                          label: _query.isEmpty ? i18n('room_picker_filter_short') : _query,
                          onTap: _busy ? null : () => unawaited(_filter()),
                        ),
                        TvButton(
                          key: const ValueKey('tv-automation-select-all'),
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
                    Expanded(
                      child: ListView.builder(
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
                              current: selected,
                              autofocus: index == 0,
                              leading: Icon(selected ? AppIcons.choiceOn : AppIcons.choiceOff),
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
            ),
          ),
        ),
      ),
    );
  }
}
