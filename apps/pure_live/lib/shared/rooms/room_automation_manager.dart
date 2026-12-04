import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_automation_targets.dart';
import 'package:pure_live/shared/rooms/room_live_policy_dialog.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_schedule_dialog.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/rooms/saved_queue_add.dart';

/// Adds explicit identity-only presets; existing room targets are preserved.
Future<String> addLiveOpenRooms(LiveStore store, List<LiveRoom> rooms) async {
  final current = await store.roomLiveOpen.all();
  final seen = {
    for (final r in current)
      if (r.room != null) r.room!.identityKey,
  };
  final now = DateTime.now().microsecondsSinceEpoch;
  final rows = <RoomLiveOpenRule>[];
  for (final (index, room) in rooms.indexed) {
    if (RoomToolsStore.reference(room) == null || !seen.add(room.identityKey)) continue;
    rows.add(RoomLiveOpenRule.room(id: 'room-$now-$index', target: room));
  }
  final saved = await store.roomLiveOpen.putMany(rows);
  return i18n(saved ? 'room_live_open_added' : 'room_schedule_edit_failed', args: {'count': '${rows.length}'});
}

/// The target label uses real identities, never saved media URLs.
String liveOpenRuleLabel(RoomLiveOpenRule rule, Map<String, String> tags) => rule.room != null
    ? '${rule.room!.displayNick(platformName(rule.room!.platform))} · ${platformName(rule.room!.platform)}'
    : '${i18n('room_automation_tag')}: ${tags[rule.tagId] ?? i18n('room_automation_missing_tag')}';

/// One entry point for all daily/countdown and open-on-live presets.
Future<void> showRoomAutomationManager(
  BuildContext context, {
  List<LiveRoom> sourceRooms = const [],
  bool live = false,
}) => showAppDialog<void>(
  context: context,
  builder: (_) => RoomAutomationManager(sourceRooms: sourceRooms, live: live),
);

/// Uses existing dialog, picker and search/link preview components.
class RoomAutomationManager extends ConsumerStatefulWidget {
  /// Caller source supports popular, category and search lists without scraping.
  const new({this.sourceRooms = const [], this.live = false, super.key});

  /// Explicit browsing source, independent from follows.
  final List<LiveRoom> sourceRooms;

  /// Starts on open-on-live presets when invoked from a room card.
  final bool live;
  @override
  ConsumerState<RoomAutomationManager> createState() => _RoomAutomationManagerState();
}

class _RoomAutomationManagerState extends ConsumerState<RoomAutomationManager> {
  late bool _live = widget.live;
  final _subscriptions = <StreamSubscription<Object?>>[];
  List<RoomOpenSchedule> _schedules = const [];
  List<RoomLiveOpenRule> _rules = const [];
  List<StoreTag> _tags = const [];
  bool _ready = false;
  String _query = '';
  bool _busy = false;
  bool _batch = false;
  final Map<String, Object> _selected = {};

  void _tab(bool live) {
    if (_live == live) return;
    setState(() {
      _live = live;
      _selected.clear();
    });
  }

  void _pick(String id, Object item) => setState(() {
    if (_selected.remove(id) == null) _selected[id] = item;
  });

  Future<void> _batchAction(String action) => _guard(() async {
    if (_selected.isEmpty) return;
    final schedules = _selected.values.whereType<RoomOpenSchedule>().toList();
    final rules = _selected.values.whereType<RoomLiveOpenRule>().toList();
    bool saved;
    if (action == 'edit') {
      if (_live) {
        final targets = await editRoomAutomationTargets(context, _store, rules, sourceRooms: widget.sourceRooms);
        if (targets == null || !mounted) return;
        saved = await _store.roomLiveOpen.replaceTargets(rules, targets);
      } else {
        saved = await editRoomAppointments(
          context,
          _store.roomSchedules,
          schedules.map((row) => row.room).toList(),
          selected: schedules,
        );
        // The editor reports a stale commit separately; cancelling keeps selection.
        if (!saved) return;
      }
    } else if (action == 'remove') {
      final yes = await showAppConfirmDialog(
        context: context,
        title: i18n('room_automation_batch_cancel'),
        danger: true,
        confirmLabel: i18n('delete'),
        message: i18n('room_automation_batch_cancel_confirm', args: {'count': '${_selected.length}'}),
      );
      if (!yes || !mounted) return;
      saved = _live ? await _store.roomLiveOpen.removeMany(rules) : await _store.roomSchedules.removeMany(schedules);
    } else {
      final enabled = action == 'enable';
      saved = _live
          ? await _store.roomLiveOpen.setEnabledMany(rules, enabled)
          : await _store.roomSchedules.setEnabledMany(schedules, enabled);
    }
    if (!mounted) return;
    AppNavigator.toast(i18n(saved ? 'room_automation_batch_applied' : 'room_automation_batch_changed'));
    setState(_selected.clear);
  });
  LiveStore get _store => ref.read(storeProvider);
  @override
  void initState() {
    super.initState();
    _subscriptions
      ..add(
        _store.roomSchedules.watch().listen((rows) {
          if (mounted) {
            setState(() {
              _schedules = rows;
              _ready = true;
            });
          }
        }, onError: _error),
      )
      ..add(
        _store.roomLiveOpen.watch().listen((rows) {
          if (mounted) setState(() => _rules = rows);
        }, onError: _error),
      )
      ..add(
        _store.tags.watchAll().listen((rows) {
          if (mounted) setState(() => _tags = rows);
        }, onError: _error),
      );
  }

  void _error(Object error, StackTrace stack) {
    if (mounted) AppNavigator.toast(i18n('room_schedule_edit_failed'));
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on Object catch (error, stack) {
      _error(error, stack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _policy() => _guard(() async {
    final policy = await editRoomLiveOpenPolicy(
      context,
      policy: RoomLiveOpenPolicy.fromJson(_store.settings.get(Settings.roomLiveOpenPolicy)),
      tags: _tags,
    );
    if (policy != null) await _store.settings.set(Settings.roomLiveOpenPolicy, policy.toJson());
  });

  Future<void> _add() => _guard(() async {
    await showAppDialog<void>(
      context: context,
      builder: (_) => SavedQueueAddDialog(
        sourceRooms: widget.sourceRooms,
        titleKey: _live ? 'room_live_open_title' : 'room_schedule_title',
        hintKey: 'room_automation_add_hint',
        maxRooms: RoomLiveOpenStore.maxRules,
        existingRooms: () async => _live ? [for (final r in await _store.roomLiveOpen.all()) ?r.room] : <LiveRoom>[],
        append: (rooms) async => _live
            ? await addLiveOpenRooms(_store, rooms)
            : i18n(await editRoomAppointments(context, _store.roomSchedules, rooms) ? 'room_schedule_saved' : 'cancel'),
      ),
    );
  });
  Future<void> _tag() => _guard(() async {
    final tag = await showDialog<StoreTag>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(i18n('room_automation_tag')),
        children: [
          for (final tag in _tags)
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog, tag), child: Text(tag.name)),
        ],
      ),
    );
    if (tag == null || !mounted) return;
    if (!_live) {
      final assignments = await _store.tags.assignments();
      final members = [
        for (final room in await _store.follows.all())
          if (assignments[room.identityKey]?.contains(tag.id) ?? false) room,
      ];
      if (!mounted) return;
      if (members.isEmpty) {
        AppNavigator.toast(i18n('room_automation_empty_tag'));
        return;
      }
      final picked = await pickStoredRooms(
        context,
        sourceRooms: members,
        initialSource: PickerSource.source,
        keyPrefix: 'schedule-tag',
        maxSelected: RoomScheduleStore.maxSchedules,
      );
      if (!mounted || picked == null || picked.isEmpty) return;
      final saved = await editRoomAppointments(context, _store.roomSchedules, picked);
      if (mounted) AppNavigator.toast(i18n(saved ? 'room_schedule_saved' : 'cancel'));
      return;
    }
    final current = await _store.roomLiveOpen.all();
    if (current.any((r) => r.tagId == tag.id)) return;
    await _store.roomLiveOpen.put(
      RoomLiveOpenRule.tag(id: 'tag-${DateTime.now().microsecondsSinceEpoch}', tag: tag.id),
    );
  });
  Future<void> _rule(RoomLiveOpenRule rule) => _guard(() async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(liveOpenRuleLabel(rule, {for (final t in _tags) t.id: t.name})),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'toggle'),
            child: Text(i18n(rule.enabled ? 'room_automation_pause' : 'room_automation_enable')),
          ),
          SimpleDialogOption(onPressed: () => Navigator.pop(dialog, 'remove'), child: Text(i18n('delete'))),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'toggle') {
      final saved = await _store.roomLiveOpen.setEnabledMany([rule], !rule.enabled);
      if (!saved && mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
    }
    if (action == 'remove' && mounted) {
      final yes = await showAppConfirmDialog(
        context: context,
        title: i18n('delete'),
        confirmLabel: i18n('delete'),
        message: liveOpenRuleLabel(rule, {for (final t in _tags) t.id: t.name}),
      );
      if (yes) {
        final saved = await _store.roomLiveOpen.removeMany([rule]);
        if (!saved && mounted) AppNavigator.toast(i18n('room_automation_batch_changed'));
      }
    }
  });
  @override
  Widget build(BuildContext context) {
    final enabled = watchSetting(ref, Settings.autoRefreshFavorite);
    final words = _query.trim().toLowerCase();
    final tagNames = {for (final t in _tags) t.id: t.name};
    final schedules = _schedules
        .where((s) => '${s.room.nick} ${s.room.roomId} ${platformName(s.room.platform)}'.toLowerCase().contains(words))
        .toList();
    final rules = _rules
        .where((r) => '${liveOpenRuleLabel(r, tagNames)} ${r.room?.roomId ?? ''}'.toLowerCase().contains(words))
        .toList();
    final count = _live ? rules.length : schedules.length;
    final visible = <String, Object>{
      if (_live)
        for (final row in rules) row.id: row,
      if (!_live)
        for (final row in schedules) row.id: row,
    };
    void selectAll() => setState(() {
      for (final entry in visible.entries) {
        _selected.putIfAbsent(entry.key, () => entry.value);
      }
    });
    void invert() => setState(() {
      for (final entry in visible.entries) {
        if (_selected.remove(entry.key) == null) _selected[entry.key] = entry.value;
      }
    });
    return PopScope(
      canPop: !_busy,
      child: AppDialog(
        title: i18n('room_automation_title'),
        wide: true,
        scrollable: false,
        content: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.68,
          child: CustomScrollView(
            key: const ValueKey('automation-scroll'),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          key: const ValueKey('automation-schedules'),
                          label: Text(i18n('room_schedule_title')),
                          selected: !_live,
                          onSelected: _busy ? null : (_) => _tab(false),
                        ),
                        ChoiceChip(
                          key: const ValueKey('automation-live'),
                          label: Text(i18n('room_live_open_title')),
                          selected: _live,
                          onSelected: _busy ? null : (_) => _tab(true),
                        ),
                      ],
                    ),
                    if (_live)
                      SwitchListTile(
                        key: const ValueKey('automation-refresh'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(i18n('room_live_open_refresh')),
                        subtitle: Text(i18n(enabled ? 'room_live_open_hint' : 'room_live_open_paused_hint')),
                        value: enabled,
                        onChanged: _busy
                            ? null
                            : (value) => unawaited(_store.settings.set(Settings.autoRefreshFavorite, value)),
                      ),
                    if (_live)
                      ListTile(
                        key: const ValueKey('automation-live-policy'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(AppIcons.switchRoom),
                        title: Text(i18n('room_live_policy_title')),
                        subtitle: Text(i18n('room_live_policy_summary')),
                        trailing: const Icon(AppIcons.navigate),
                        onTap: _busy ? null : _policy,
                      ),
                    if (!_live)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(i18n('room_schedule_foreground_hint')),
                      ),
                    TextField(
                      key: const ValueKey('automation-filter'),
                      onChanged: (value) => setState(() => _query = value),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(AppIcons.search),
                        hintText: i18n('room_picker_filter_hint'),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_batch) ...[
                      Text(i18n('room_automation_batch_scope')),
                      if (_selected.isEmpty) Text(i18n('room_automation_batch_empty')),
                      Text(i18n('room_picker_selected_short', args: {'count': '${_selected.length}'})),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            key: const ValueKey('automation-select-all'),
                            onPressed: _busy ? null : selectAll,
                            child: Text(i18n('room_picker_select_all')),
                          ),
                          TextButton(
                            key: const ValueKey('automation-invert'),
                            onPressed: _busy ? null : invert,
                            child: Text(i18n('room_picker_invert')),
                          ),
                          for (final action in ['edit', 'pause', 'enable', 'remove'])
                            TextButton(
                              key: ValueKey('automation-batch-$action'),
                              onPressed: _busy || _selected.isEmpty ? null : () => unawaited(_batchAction(action)),
                              child: Text(
                                i18n(switch (action) {
                                  'edit' => 'room_automation_batch_edit',
                                  'pause' => 'room_automation_pause',
                                  'enable' => 'room_automation_enable',
                                  _ => 'room_automation_batch_cancel',
                                }),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (!_ready)
                const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
              else if (count == 0)
                SliverFillRemaining(hasScrollBody: false, child: Center(child: Text(i18n('room_automation_empty'))))
              else
                SliverList(
                  key: const ValueKey('automation-list'),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    if (_live) {
                      final rule = rules[index];
                      if (_batch) {
                        return CheckboxListTile(
                          key: ValueKey('automation-rule-${rule.id}'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(liveOpenRuleLabel(rule, tagNames)),
                          subtitle: Text(i18n(rule.enabled ? 'room_automation_enabled' : 'room_automation_paused')),
                          value: _selected.containsKey(rule.id),
                          onChanged: _busy ? null : (_) => _pick(rule.id, rule),
                        );
                      }
                      return ListTile(
                        key: ValueKey('automation-rule-${rule.id}'),
                        title: Text(liveOpenRuleLabel(rule, tagNames)),
                        subtitle: Text(
                          i18n(
                            rule.failed
                                ? 'room_automation_failed'
                                : rule.enabled && enabled
                                ? 'room_automation_enabled'
                                : 'room_automation_paused',
                          ),
                        ),
                        trailing: Icon(rule.enabled ? AppIcons.choiceOn : AppIcons.choiceOff),
                        onTap: _busy ? null : () => unawaited(_rule(rule)),
                      );
                    }
                    final task = schedules[index];
                    if (_batch) {
                      return CheckboxListTile(
                        key: ValueKey('automation-task-${task.id}'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(task.room.displayNick(platformName(task.room.platform))),
                        subtitle: Text(
                          '${roomAppointmentLabel(task)} · ${i18n(roomScheduleStateKey(task, DateTime.now()))}',
                        ),
                        value: _selected.containsKey(task.id),
                        onChanged: _busy ? null : (_) => _pick(task.id, task),
                      );
                    }
                    return ListTile(
                      key: ValueKey('automation-task-${task.id}'),
                      title: Text(task.room.displayNick(platformName(task.room.platform))),
                      subtitle: Text(
                        '${roomAppointmentLabel(task)} · ${i18n(roomScheduleStateKey(task, DateTime.now()))}',
                      ),
                      onTap: _busy
                          ? null
                          : () => unawaited(
                              _guard(() => showRoomAppointmentActions(context, _store.roomSchedules, task)),
                            ),
                    );
                  }, childCount: count),
                ),
            ],
          ),
        ),
        actions: [
          DialogCancelButton(label: i18n('close'), enabled: !_busy),
          DialogActionButton(
            key: const ValueKey('automation-batch'),
            label: i18n(_batch ? 'cancel' : 'room_automation_batch'),
            onPressed: _busy
                ? null
                : () => setState(() {
                    _batch = !_batch;
                    _selected.clear();
                  }),
          ),
          if (_tags.isNotEmpty)
            DialogActionButton(label: i18n('room_automation_tag'), onPressed: _busy ? null : () => unawaited(_tag())),
          DialogActionButton(
            key: const ValueKey('automation-add'),
            label: i18n('room_automation_add'),
            onPressed: _busy ? null : () => unawaited(_add()),
          ),
        ],
      ),
    );
  }
}
