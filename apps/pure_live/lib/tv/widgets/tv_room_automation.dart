import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/room_automation_manager.dart';
import 'package:pure_live/shared/rooms/room_picker.dart';
import 'package:pure_live/shared/rooms/room_schedule_dialog.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_saved_queue_add.dart';

/// Native remote time entry over the same atomic schedule writer.
Future<bool> editTvRoomAppointments(
  BuildContext context,
  RoomScheduleStore store,
  List<LiveRoom> rooms, {
  RoomOpenSchedule? existing,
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
    await store.setEnabled(task.id, !task.enabled);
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
    if (yes) await store.remove(task.id);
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
        if (action == 'toggle') await store.roomLiveOpen.setEnabled(choice.id, !choice.enabled);
        if (action == 'remove') {
          if (!context.mounted) return;
          final yes = await showTvConfirm(
            context,
            title: i18n('delete'),
            message: liveOpenRuleLabel(choice, {for (final tag in tags) tag.id: tag.name}),
            confirmLabel: i18n('delete'),
            danger: true,
          );
          if (yes) await store.roomLiveOpen.remove(choice.id);
        }
      }
    }
  } on Object {
    if (context.mounted) AppNavigator.toast(i18n('room_schedule_edit_failed'));
  }
}
