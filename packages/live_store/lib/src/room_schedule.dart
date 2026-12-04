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
    this.revision = 0,
    this.lastOccurrence,
    this.pendingOccurrence,
    this.claimToken,
    this.pendingSince,
    this.dispatchFailed = false,
  }) : onceAt = at,
       dailyMinute = null;

  /// A local time in minutes after midnight, once per local date.
  const new daily({
    required this.id,
    required this.room,
    required int minute,
    this.enabled = true,
    this.revision = 0,
    this.lastOccurrence,
    this.pendingOccurrence,
    this.claimToken,
    this.pendingSince,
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

  /// Local configuration generation, assigned by the store and never imported.
  final int revision;

  /// The last consumed date/deadline, to avoid reopening after restarts.
  final String? lastOccurrence;

  /// A reserved occurrence which has not yet been accepted by navigation.
  final String? pendingOccurrence;

  /// Unique local claim identity, never a portable backup field.
  final int? claimToken;

  /// When this pending reservation began; completed occurrences are separate.
  final DateTime? pendingSince;

  /// A failed dispatch pauses this task until the user reviews it.
  final bool dispatchFailed;

  /// Copies execution state without changing its time or room identity.
  RoomOpenSchedule copyWith({
    bool? enabled,
    bool? dispatchFailed,
    bool clearClaim = false,
    int? revision,
    String? lastOccurrence,
    String? pendingOccurrence,
    int? claimToken,
    DateTime? pendingSince,
    bool clearPending = false,
  }) {
    final claim = clearClaim ? null : lastOccurrence ?? this.lastOccurrence;
    final at = onceAt;
    return at != null
        ? RoomOpenSchedule.once(
            id: id,
            room: room,
            at: at,
            enabled: enabled ?? this.enabled,
            revision: revision ?? this.revision,
            dispatchFailed: dispatchFailed ?? this.dispatchFailed,
            lastOccurrence: claim,
            pendingOccurrence: clearPending || clearClaim ? null : pendingOccurrence ?? this.pendingOccurrence,
            claimToken: clearPending || clearClaim ? null : claimToken ?? this.claimToken,
            pendingSince: clearPending || clearClaim ? null : pendingSince ?? this.pendingSince,
          )
        : RoomOpenSchedule.daily(
            id: id,
            room: room,
            minute: dailyMinute!,
            enabled: enabled ?? this.enabled,
            revision: revision ?? this.revision,
            dispatchFailed: dispatchFailed ?? this.dispatchFailed,
            lastOccurrence: claim,
            pendingOccurrence: clearPending || clearClaim ? null : pendingOccurrence ?? this.pendingOccurrence,
            claimToken: clearPending || clearClaim ? null : claimToken ?? this.claimToken,
            pendingSince: clearPending || clearClaim ? null : pendingSince ?? this.pendingSince,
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
        lastOccurrence != _occurrence(due) &&
        pendingOccurrence != _occurrence(due);
  }

  String _occurrence(DateTime due) =>
      onceAt != null ? 'once:${due.millisecondsSinceEpoch}' : 'day:${due.year}-${due.month}-${due.day}';

  RoomOpenSchedule _pending(String occurrence, int token, DateTime now) =>
      copyWith(pendingOccurrence: occurrence, claimToken: token, pendingSince: now);
}

/// Durable appointments with a transactional consume step so multiple app
/// windows cannot simultaneously act on the same due occurrence.
final class RoomScheduleStore {
  /// Creates the store over the application's database.
  new(this._db);

  final StoreDatabase _db;
  static const _key = 'rooms.open-schedules.v1';
  static const _revisionKey = 'rooms.open-schedules.revision.v1';
  static const _claimSerialKey = 'rooms.open-schedules.claim-serial.v1';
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
    final current = await all();
    final rows = {for (final s in current) s.id: s};
    if ({...rows.keys, ...incoming.map((s) => s.id)}.length > maxSchedules) return false;
    final revision = await _nextRevision(current);
    for (final s in incoming) {
      rows[s.id] = s.copyWith(revision: revision, clearPending: true);
    }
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
          final revision = data['revision'] is int && (data['revision']! as int) >= 0 ? data['revision']! as int : 0;
          final room = LiveRoom(platform: site, roomId: rid, nick: nick);
          final once = data['at'];
          final minute = data['minute'];
          final lastOccurrence = last != null && last.length <= 32 ? last : null;
          final pending = data['pending'];
          final token = data['pendingToken'];
          final since = data['pendingSince'];
          final validPending =
              pending is String &&
              pending.length <= 32 &&
              token is int &&
              token > 0 &&
              since is int &&
              since > 0 &&
              since < 4102444800000;

          final schedule = switch ((once, minute)) {
            (final int at, null) when at > 0 && at < 4102444800000 => RoomOpenSchedule.once(
              id: id,
              room: room,
              at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
              enabled: enabled,
              revision: revision,
              dispatchFailed: data['failed'] == true,
              lastOccurrence: lastOccurrence,
              pendingOccurrence: validPending ? pending : null,
              claimToken: validPending ? token : null,
              pendingSince: validPending ? DateTime.fromMillisecondsSinceEpoch(since, isUtc: true) : null,
            ),
            (null, final int minutes) => RoomOpenSchedule.daily(
              id: id,
              room: room,
              minute: minutes,
              enabled: enabled,
              revision: revision,
              dispatchFailed: data['failed'] == true,
              lastOccurrence: lastOccurrence,
              pendingOccurrence: validPending ? pending : null,
              claimToken: validPending ? token : null,
              pendingSince: validPending ? DateTime.fromMillisecondsSinceEpoch(since, isUtc: true) : null,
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
              'revision': s.revision,
              'failed': s.dispatchFailed,
              'at': s.onceAt?.millisecondsSinceEpoch,
              'minute': s.dailyMinute,
              'claimed': s.lastOccurrence,
              'pending': s.pendingOccurrence,
              'pendingToken': s.claimToken,
              'pendingSince': s.pendingSince?.millisecondsSinceEpoch,
            },
        ]),
      ]);

  Future<int> _nextRevision(List<RoomOpenSchedule> current) async {
    final rows = await _db.rows('SELECT value FROM meta WHERE key=?', [_revisionKey]);
    var serial = rows.isEmpty ? 0 : int.tryParse(rows.single.read<String>('value')) ?? 0;
    for (final row in current) {
      if (row.revision > serial) serial = row.revision;
    }
    final next = serial + 1;
    await _db.run('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [_revisionKey, '$next']);
    return next;
  }

  static bool _matches(List<RoomOpenSchedule> rows, List<RoomOpenSchedule> expected) {
    if (expected.isEmpty || expected.length > maxSchedules) return false;
    final revisions = {for (final row in expected) row.id: row.revision};
    return revisions.length == expected.length &&
        rows.where((row) => revisions[row.id] == row.revision).length == expected.length;
  }

  /// Updates only existing, unchanged selections in one writer transaction.
  /// Missing or concurrently edited items reject the entire batch.
  Future<bool> setEnabledMany(List<RoomOpenSchedule> expected, bool enabled) => _write(() async {
    final rows = await all();
    if (!_matches(rows, expected)) return false;
    final ids = expected.map((row) => row.id).toSet();
    final revision = await _nextRevision(rows);
    await _writeRows([
      for (final row in rows)
        if (ids.contains(row.id))
          row.copyWith(enabled: enabled, dispatchFailed: enabled ? false : null, revision: revision, clearPending: true)
        else
          row,
    ]);
    return true;
  });

  /// Cancels the exact selected generations without recreating removed rows.
  Future<bool> removeMany(List<RoomOpenSchedule> expected) => _write(() async {
    final rows = await all();
    if (!_matches(rows, expected)) return false;
    final ids = expected.map((row) => row.id).toSet();
    await _nextRevision(rows);
    await _writeRows(rows.where((row) => !ids.contains(row.id)).toList());
    return true;
  });

  /// Gives every selected appointment one shared time, preserving identity and
  /// its enabled state. Changing the deadline clears only its old occurrence.
  Future<bool> rescheduleMany(List<RoomOpenSchedule> expected, {int? dailyMinute, DateTime? onceAt}) =>
      _write(() async {
        final rows = await all();
        if (!_matches(rows, expected) || (dailyMinute == null) == (onceAt == null)) return false;
        final ids = expected.map((row) => row.id).toSet();
        final changed = [
          for (final row in rows)
            if (!ids.contains(row.id))
              row
            else if (dailyMinute != null)
              RoomOpenSchedule.daily(id: row.id, room: row.room, minute: dailyMinute, enabled: row.enabled)
            else
              RoomOpenSchedule.once(id: row.id, room: row.room, at: onceAt!, enabled: row.enabled),
        ];
        if (changed.any((row) => !_valid(row))) return false;
        final revision = await _nextRevision(rows);
        await _writeRows([
          for (final row in changed)
            if (ids.contains(row.id)) row.copyWith(revision: revision) else row,
        ]);
        return true;
      });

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
    final revision = await _nextRevision(await all());
    await _writeRows([for (final row in rows) row.copyWith(revision: revision, clearPending: true)]);
  });

  /// Keeps local IDs and execution state; newly imported items remain paused.
  Future<void> mergeAll(Iterable<RoomOpenSchedule> incoming) => _write(() async {
    final rows = await all();
    final ids = {for (final s in rows) s.id};
    final added = [
      for (final s in incoming)
        if (ids.add(s.id)) s.copyWith(enabled: false, clearClaim: true, dispatchFailed: false),
    ];
    if (rows.length + added.length > maxSchedules || added.any((row) => !_valid(row))) {
      throw const FormatException('Invalid appointment list');
    }
    final revision = await _nextRevision(rows);
    await _writeRows([...rows, for (final row in added) row.copyWith(revision: revision, clearPending: true)]);
  });

  /// Changes an existing task without accidentally clearing a consumed occurrence.
  Future<bool> setEnabled(String id, bool enabled) => _write(() async {
    final rows = (await all()).toList();
    final index = rows.indexWhere((s) => s.id == id);
    if (index < 0) return false;
    rows[index] = rows[index].copyWith(
      enabled: enabled,
      dispatchFailed: enabled ? false : null,
      revision: await _nextRevision(rows),
      clearPending: true,
    );
    await _writeRows(rows);
    return true;
  });

  /// Stops repeated dispatch failures while keeping the task for review/retry.
  Future<void> failClaim(RoomOpenSchedule task, DateTime claimedAt) => _write(() async {
    final rows = (await all()).toList();
    final index = rows.indexWhere((saved) => _samePending(saved, task, claimedAt));
    if (index < 0) return;
    rows[index] = rows[index].copyWith(
      enabled: false,
      clearPending: true,
      dispatchFailed: true,
      revision: await _nextRevision(rows),
    );
    await _writeRows(rows);
  });

  /// Creates or edits an appointment without storing media credentials.
  Future<bool> put(RoomOpenSchedule schedule) => putMany([schedule]);

  /// Removes an appointment without altering the room or saved queue.
  Future<bool> remove(String id) => _write(() async {
    final schedules = (await all()).toList();
    final before = schedules.length;
    schedules.removeWhere((item) => item.id == id);
    if (schedules.length == before) return false;
    await _nextRevision(schedules);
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
    final serialRows = await _db.rows('SELECT value FROM meta WHERE key=?', [_claimSerialKey]);
    var serial = serialRows.isEmpty ? 0 : int.tryParse(serialRows.single.read<String>('value')) ?? 0;
    for (final saved in schedules) {
      if ((saved.claimToken ?? 0) > serial) serial = saved.claimToken!;
    }
    final token = serial + 1;
    await _db.run('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [_claimSerialKey, '$token']);
    final pending = winner._pending(winner._occurrence(earliest), token, now);
    schedules[index] = pending;
    await _writeRows(schedules);
    return pending;
  });

  /// A task can be removed/edited while native media is stopping. Revalidate
  /// the original claim and its deadline before opening a new route.
  Future<bool> isCurrentClaim(RoomOpenSchedule task, DateTime claimedAt, DateTime now) async {
    final due = task.dueAt(claimedAt);
    if (now.isBefore(due) || now.difference(due) > const Duration(minutes: 2)) return false;
    return (await all()).any((saved) => saved.enabled && !saved.dispatchFailed && _samePending(saved, task, claimedAt));
  }

  static bool _samePending(RoomOpenSchedule saved, RoomOpenSchedule task, DateTime claimedAt) =>
      task.claimToken != null &&
      saved.id == task.id &&
      saved.revision == task.revision &&
      saved.room.hasSameIdentity(task.room) &&
      saved.onceAt == task.onceAt &&
      saved.dailyMinute == task.dailyMinute &&
      saved.claimToken == task.claimToken &&
      saved.pendingOccurrence == task._occurrence(task.dueAt(claimedAt));

  /// Records actual accepted navigation, not queueing or a route-close future.
  /// A cancelled, edited or newer claim cannot be consumed by an old callback.
  Future<void> completeClaim(RoomOpenSchedule task, DateTime claimedAt) => _write(() async {
    final rows = (await all()).toList();
    final index = rows.indexWhere(
      (saved) => saved.enabled && !saved.dispatchFailed && _samePending(saved, task, claimedAt),
    );
    if (index < 0) return;
    rows[index] = rows[index].copyWith(lastOccurrence: rows[index].pendingOccurrence, clearPending: true);
    await _writeRows(rows);
  });

  /// Releases only this pending reservation; successful consumption is retained.
  Future<void> releaseClaim(RoomOpenSchedule task, DateTime claimedAt) => _write(() async {
    final rows = (await all()).toList();
    final index = rows.indexWhere((saved) => _samePending(saved, task, claimedAt));
    if (index < 0) return;
    rows[index] = rows[index].copyWith(clearPending: true);
    await _writeRows(rows);
  });
}
