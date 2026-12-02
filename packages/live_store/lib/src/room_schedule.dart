import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_store/src/database.dart';

/// A user-entered room appointment. The daily form follows local wall time;
/// a countdown becomes a single absolute deadline.
final class RoomOpenSchedule {
  /// One reminder or foreground open at [onceAt].
  const new once({
    required this.id,
    required this.room,
    required DateTime at,
    this.enabled = true,
    this.lastOccurrence,
    this.dispatchFailed = false,
  }) : onceAt = at,
       dailyMinute = null;

  /// A local time in minutes after midnight, once per local date.
  const new daily({
    required this.id,
    required this.room,
    required int minute,
    this.enabled = true,
    this.lastOccurrence,
    this.dispatchFailed = false,
  }) : dailyMinute = minute,
       onceAt = null;

  /// A stable identifier within this database.
  final String id;

  /// The room identity; the live URL must be resolved when opening.
  final LiveRoom room;

  /// The absolute deadline of a countdown, or null for a daily schedule.
  final DateTime? onceAt;

  /// Local minutes after midnight, or null for a countdown.
  final int? dailyMinute;

  /// False for schedules explicitly paused.
  final bool enabled;

  /// The last consumed date/deadline, to avoid reopening after restarts.
  final String? lastOccurrence;

  /// A failed dispatch pauses this task until the user reviews it.
  final bool dispatchFailed;

  /// Copies execution state without changing its time or room identity.
  RoomOpenSchedule copyWith({bool? enabled, bool? dispatchFailed, bool clearClaim = false}) {
    final claim = clearClaim ? null : lastOccurrence;
    final at = onceAt;
    return at != null
        ? RoomOpenSchedule.once(
            id: id,
            room: room,
            at: at,
            enabled: enabled ?? this.enabled,
            dispatchFailed: dispatchFailed ?? this.dispatchFailed,
            lastOccurrence: claim,
          )
        : RoomOpenSchedule.daily(
            id: id,
            room: room,
            minute: dailyMinute!,
            enabled: enabled ?? this.enabled,
            dispatchFailed: dispatchFailed ?? this.dispatchFailed,
            lastOccurrence: claim,
          );
  }

  /// This local day's deadline, or the one-time deadline.
  DateTime dueAt(DateTime now) {
    if (onceAt case final at?) return at;
    final minute = dailyMinute!;
    return now.isUtc
        ? DateTime.utc(now.year, now.month, now.day, minute ~/ 60, minute % 60)
        : DateTime(now.year, now.month, now.day, minute ~/ 60, minute % 60);
  }

  /// Whether this occurrence can be acted on now.
  bool isDueAt(DateTime now) {
    if (!enabled) return false;
    final due = dueAt(now);
    return !now.isBefore(due) &&
        now.difference(due) <= const Duration(minutes: 2) &&
        lastOccurrence != _occurrence(due);
  }

  String _occurrence(DateTime due) =>
      onceAt != null ? 'once:${due.millisecondsSinceEpoch}' : 'day:${due.year}-${due.month}-${due.day}';

  RoomOpenSchedule _claimed(String? occurrence) {
    if (onceAt case final at?) {
      return RoomOpenSchedule.once(
        id: id,
        room: room,
        at: at,
        enabled: enabled,
        lastOccurrence: occurrence,
        dispatchFailed: dispatchFailed,
      );
    }
    return RoomOpenSchedule.daily(
      id: id,
      room: room,
      minute: dailyMinute!,
      enabled: enabled,
      lastOccurrence: occurrence,
      dispatchFailed: dispatchFailed,
    );
  }
}

/// Durable appointments with a transactional consume step so multiple app
/// windows cannot simultaneously act on the same due occurrence.
final class RoomScheduleStore {
  /// Creates the store over the application's database.
  new(this._db);

  final StoreDatabase _db;
  static const _key = 'rooms.open-schedules.v1';
  static const Set<String> _tables = {StoreTables.meta};

  /// A bounded practical capacity for independent room appointments.
  static const int maxSchedules = 1024;
  static const int _limit = maxSchedules;

  /// Additive backup section, independent from settings and follows.
  static const backupSection = 'roomSchedules';
  static final _id = RegExp(r'^[a-z0-9-]{1,64}$');
  static final _roomKey = RegExp(r'^[A-Za-z0-9_.@:-]{1,128}$');

  static bool _valid(RoomOpenSchedule schedule) {
    final room = schedule.room;
    final minute = schedule.dailyMinute;
    final at = schedule.onceAt;
    return _id.hasMatch(schedule.id) &&
        _roomKey.hasMatch(room.platform) &&
        _roomKey.hasMatch(room.roomId) &&
        room.platform != 'unknown' &&
        !SiteIds.isRetired(room.platform) &&
        !const {'0', 'null', 'undefined', 'nan', 'none'}.contains(room.roomId.toLowerCase()) &&
        (minute != null ? minute >= 0 && minute < 1440 : at != null && at.millisecondsSinceEpoch > 0 && at.year < 2100);
  }

  Future<T> _write<T>(Future<T> Function() action) => _db.write(_tables, () async {
    await _db.run('INSERT OR IGNORE INTO meta(key,value) VALUES(?,?)', ['rooms.open-schedules.writer.v1', '1']);
    return await action();
  });

  /// Commits multiple explicit appointments without overwriting concurrent edits.
  Future<bool> putMany(List<RoomOpenSchedule> incoming) => _write(() async {
    if (incoming.any((s) => !_valid(s)) || incoming.map((s) => s.id).toSet().length != incoming.length) return false;
    final rows = {for (final s in await all()) s.id: s};
    for (final s in incoming) {
      rows[s.id] = s;
    }
    if (rows.length > maxSchedules) return false;
    await _writeRows(rows.values.toList());
    return true;
  });

  /// Reads the saved appointments, preserving their user order.
  Future<List<RoomOpenSchedule>> all() async {
    final rows = await _db.rows('SELECT value FROM meta WHERE key = ?', [_key]);
    if (rows.isEmpty) return const [];
    final raw = rows.single.read<String>('value');
    if (raw.length > 1048576) return const [];
    try {
      final parsed = jsonDecode(raw);
      if (parsed is! List<Object?> || parsed.length > _limit) return const [];
      final results = <RoomOpenSchedule>[];
      final seen = <String>{};
      for (final item in parsed) {
        if (item case {
          'id': final String id,
          'platform': final String site,
          'roomId': final String rid,
          'nick': final String nick,
          'enabled': final bool enabled,
          'claimed': final String? last,
        }) {
          final data = item as Map<String, Object?>;
          final room = LiveRoom(platform: site, roomId: rid, nick: nick);
          final once = data['at'];
          final minute = data['minute'];
          final lastOccurrence = last != null && last.length <= 32 ? last : null;
          final schedule = switch ((once, minute)) {
            (final int at, null) when at > 0 && at < 4102444800000 => RoomOpenSchedule.once(
              id: id,
              room: room,
              at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
              enabled: enabled,
              dispatchFailed: data['failed'] == true,
              lastOccurrence: lastOccurrence,
            ),
            (null, final int minutes) => RoomOpenSchedule.daily(
              id: id,
              room: room,
              minute: minutes,
              enabled: enabled,
              dispatchFailed: data['failed'] == true,
              lastOccurrence: lastOccurrence,
            ),
            _ => null,
          };
          if (schedule != null && _valid(schedule) && seen.add(id)) results.add(schedule);
        }
      }
      return List.unmodifiable(results);
    } on FormatException {
      return const [];
    }
  }

  /// Tracks changes to appointments, including edits in another window.
  Stream<List<RoomOpenSchedule>> watch() => _db.watch(_tables, all);

  Future<void> _writeRows(List<RoomOpenSchedule> schedules) =>
      _db.run('INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)', [
        _key,
        jsonEncode([
          for (final s in schedules)
            {
              'id': s.id,
              'platform': s.room.platform,
              'roomId': s.room.roomId,
              'nick': s.room.nick.runes.take(100).map(String.fromCharCode).join(),
              'enabled': s.enabled,
              'failed': s.dispatchFailed,
              'at': s.onceAt?.millisecondsSinceEpoch,
              'minute': s.dailyMinute,
              'claimed': s.lastOccurrence,
            },
        ]),
      ]);

  /// Strict additive parser. Imported schedules are always paused and unclaimed.
  static List<RoomOpenSchedule>? inBackup(Map<String, Object?> backup) {
    if (!backup.containsKey(backupSection)) return null;
    final section = backup[backupSection];
    if (section is! Map || section['version'] != 1 || section['items'] is! List) {
      throw const FormatException('Invalid schedules section');
    }
    final items = section['items']! as List;
    if (items.length > maxSchedules) throw const FormatException('Too many schedules');
    final result = <RoomOpenSchedule>[];
    final seen = <String>{};
    for (final item in items) {
      if (item is! Map ||
          item['id'] is! String ||
          item['platform'] is! String ||
          item['roomId'] is! String ||
          item['nick'] is! String ||
          item['enabled'] is! bool) {
        throw const FormatException('Invalid schedule');
      }
      final id = item['id']! as String;
      final room = LiveRoom(
        platform: item['platform']! as String,
        roomId: item['roomId']! as String,
        nick: item['nick']! as String,
      );
      final at = item['at'];
      final minute = item['minute'];
      final task = switch ((at, minute)) {
        (final int stamp, null) when stamp > 0 && stamp < 4102444800000 => RoomOpenSchedule.once(
          id: id,
          room: room,
          at: DateTime.fromMillisecondsSinceEpoch(stamp, isUtc: true),
          enabled: false,
        ),
        (null, final int value) => RoomOpenSchedule.daily(id: id, room: room, minute: value, enabled: false),
        _ => null,
      };
      if (task == null ||
          !_valid(task) ||
          !SiteIds.isSupported(room.platform) ||
          room.nick.runes.length > 100 ||
          !seen.add(id)) {
        throw const FormatException('Invalid schedule identity or time');
      }
      result.add(task);
    }
    return List.unmodifiable(result);
  }

  /// Exports user-entered identities and deadlines, never runtime claims.
  Future<Map<String, Object?>> exportBackup() async => {
    'version': 1,
    'items': [
      for (final task in await all())
        {
          'id': task.id,
          'platform': task.room.platform,
          'roomId': task.room.roomId,
          'nick': task.room.nick.runes.take(100).map(String.fromCharCode).join(),
          'enabled': task.enabled,
          'at': task.onceAt?.millisecondsSinceEpoch,
          'minute': task.dailyMinute,
        },
    ],
  };

  /// Explicit restore; imported callers parse and pause before reaching here.
  Future<void> replaceAll(Iterable<RoomOpenSchedule> incoming) => _write(() async {
    final rows = incoming.toList();
    final seen = <String>{};
    if (rows.length > maxSchedules || rows.any((s) => !_valid(s) || !seen.add(s.id))) {
      throw const FormatException('Invalid appointment list');
    }
    await _writeRows(rows);
  });

  /// Keeps local IDs and execution state; newly imported items remain paused.
  Future<void> mergeAll(Iterable<RoomOpenSchedule> incoming) => _write(() async {
    final rows = await all();
    final ids = {for (final s in rows) s.id};
    await replaceAll([
      ...rows,
      for (final s in incoming)
        if (ids.add(s.id)) s.copyWith(enabled: false, clearClaim: true, dispatchFailed: false),
    ]);
  });

  /// Changes an existing task without accidentally clearing a consumed occurrence.
  Future<bool> setEnabled(String id, bool enabled) => _write(() async {
    final rows = (await all()).toList();
    final index = rows.indexWhere((s) => s.id == id);
    if (index < 0) return false;
    rows[index] = rows[index].copyWith(enabled: enabled, dispatchFailed: enabled ? false : null);
    await _writeRows(rows);
    return true;
  });

  /// Stops repeated dispatch failures while keeping the task for review/retry.
  Future<void> failClaim(RoomOpenSchedule task, DateTime claimedAt) => _write(() async {
    final rows = (await all()).toList();
    final occurrence = task._occurrence(task.dueAt(claimedAt));
    final index = rows.indexWhere(
      (s) =>
          s.id == task.id &&
          s.room.hasSameIdentity(task.room) &&
          s.onceAt == task.onceAt &&
          s.dailyMinute == task.dailyMinute &&
          s.lastOccurrence == occurrence,
    );
    if (index < 0) return;
    rows[index] = rows[index].copyWith(enabled: false, clearClaim: true, dispatchFailed: true);
    await _writeRows(rows);
  });

  /// Creates or edits an appointment without storing media credentials.
  Future<bool> put(RoomOpenSchedule schedule) => _write(() async {
    if (!_valid(schedule)) return false;
    final schedules = (await all()).toList();
    final index = schedules.indexWhere((item) => item.id == schedule.id);
    if (index < 0) {
      if (schedules.length >= _limit) return false;
      schedules.add(schedule);
    } else {
      schedules[index] = schedule;
    }
    await _writeRows(schedules);
    return true;
  });

  /// Removes an appointment without altering the room or saved queue.
  Future<bool> remove(String id) => _write(() async {
    final schedules = (await all()).toList();
    final before = schedules.length;
    schedules.removeWhere((item) => item.id == id);
    if (schedules.length == before) return false;
    await _writeRows(schedules);
    return true;
  });

  /// Claims one due occurrence. A late app launch must not start a room
  /// hours after the intended time. The caller decides whether foreground
  /// playback is allowed before requesting a claim.
  Future<RoomOpenSchedule?> claimDue(DateTime now) => _write(() async {
    final schedules = (await all()).toList();
    var index = -1;
    DateTime? earliest;
    for (final (n, schedule) in schedules.indexed) {
      if (!schedule.isDueAt(now)) continue;
      final due = schedule.dueAt(now);
      if (earliest == null || due.isBefore(earliest)) {
        index = n;
        earliest = due;
      }
    }
    if (index < 0 || earliest == null) return null;
    final winner = schedules[index];
    schedules[index] = winner._claimed(winner._occurrence(earliest));
    await _writeRows(schedules);
    return winner;
  });

  /// A task can be removed/edited while native media is stopping. Revalidate
  /// the original claim and its deadline before opening a new route.
  Future<bool> isCurrentClaim(RoomOpenSchedule task, DateTime claimedAt, DateTime now) async {
    final due = task.dueAt(claimedAt);
    if (now.isBefore(due) || now.difference(due) > const Duration(minutes: 2)) return false;
    final occurrence = task._occurrence(due);
    return (await all()).any(
      (saved) =>
          saved.id == task.id &&
          saved.room.hasSameIdentity(task.room) &&
          saved.onceAt == task.onceAt &&
          saved.dailyMinute == task.dailyMinute &&
          saved.enabled &&
          !saved.dispatchFailed &&
          saved.lastOccurrence == occurrence,
    );
  }

  /// Releases a claim that could not start while the app was foregrounded.
  /// A concurrently removed or edited appointment is not recreated.
  Future<void> releaseClaim(RoomOpenSchedule task, DateTime claimedAt) => _write(() async {
    final schedules = (await all()).toList();
    final occurrence = task._occurrence(task.dueAt(claimedAt));
    final index = schedules.indexWhere(
      (saved) =>
          saved.id == task.id &&
          saved.room.hasSameIdentity(task.room) &&
          saved.onceAt == task.onceAt &&
          saved.dailyMinute == task.dailyMinute &&
          saved.enabled == task.enabled &&
          saved.lastOccurrence == occurrence,
    );
    if (index < 0) return;
    schedules[index] = schedules[index]._claimed(task.lastOccurrence);
    await _writeRows(schedules);
  });
}
