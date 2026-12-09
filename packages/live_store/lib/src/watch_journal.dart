import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show QueryRow, TableUpdate;
import 'package:live_core/live_core.dart';
import 'package:live_store/src/database.dart';
import 'package:live_store/src/rooms.dart';
import 'package:live_store/src/settings/settings.dart';
import 'package:live_store/src/settings/settings_store.dart';
import 'package:meta/meta.dart';

/// Local observations, never a claim about the broadcaster's actual uptime.
enum WatchJournalKind {
  /// The selected stream actually entered playback.
  started,

  /// This device stopped watching the selected stream.
  stopped,
}

/// Why a device stopped watching; never stores an exception or media address.
enum WatchStopReason {
  /// The owner was closed or replaced.
  closed,

  /// An approved app-exit attempt ended this local observation span.
  /// Native refusal may resume observing the same still-playing session.
  exitRequested,

  /// A scheduled interruption retired the current stream.
  interrupted,

  /// The platform reported the stream offline.
  offline,

  /// An on-demand stream completed.
  completed,

  /// Playback exhausted recovery.
  failed,
}

/// Calendar periods use local date boundaries, including daylight saving.
enum WatchJournalPeriod {
  /// The current calendar day.
  today,

  /// Monday through the following Monday.
  week,

  /// The current calendar month.
  month,

  /// The current calendar quarter.
  quarter,

  /// Every retained observation.
  all;

  /// Inclusive start and exclusive end; null is unbounded.
  (DateTime?, DateTime?) range(DateTime now) => switch (this) {
    today => (DateTime(now.year, now.month, now.day), DateTime(now.year, now.month, now.day + 1)),
    week => (
      DateTime(now.year, now.month, now.day - now.weekday + 1),
      DateTime(now.year, now.month, now.day - now.weekday + 8),
    ),
    month => (DateTime(now.year, now.month), DateTime(now.year, now.month + 1)),
    quarter => (DateTime(now.year, ((now.month - 1) ~/ 3) * 3 + 1), DateTime(now.year, ((now.month - 1) ~/ 3) * 3 + 4)),
    all => (null, null),
  };
}

/// One bounded local observation. Only the explicit export is shareable.
@immutable
final class WatchJournalEntry {
  /// Creates a record from safe identity metadata, not a serialized room.
  const new({
    required this.id,
    required this.at,
    required this.kind,
    required this.roomKey,
    required this.platform,
    required this.label,
    required this.session,
    this.reason,
  });

  /// Database sequence.
  final int id;

  /// Observed local time.
  final DateTime at;

  /// Start or stop.
  final WatchJournalKind kind;

  /// Opaque local lookup key, excluded from exports.
  final String roomKey;

  /// Supported platform id.
  final String platform;

  /// Local-only display name, excluded from exports.
  final String label;

  /// Process-generated observation-span token, excluded from exports.
  /// A span is not a native player or media-session identity.
  final String session;

  /// A fixed reason code for stop observations.
  final WatchStopReason? reason;
}

/// Local watch observations are opt-in, bounded, and never included in sync.
final class WatchJournalStore {
  /// Creates the store over the application's database and local preferences.
  new(this._db, this._settings, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final StoreDatabase _db;
  final SettingsStore _settings;
  final DateTime Function() _now;
  Future<void> _pending = Future.value();

  /// Upper bound independent of the ordinary recent-room history.
  static const limit = 10000;

  /// A rolling year; period views do not imply older data is retained forever.
  static const retention = Duration(days: 366);

  static const Set<String> _tables = {StoreTables.watchJournal};

  // Video-only catalog sources are local journal identities, never LiveSite ids.
  static bool _journalPlatform(String id) =>
      SiteIds.isSupported(id) || const {'kwai', 'instagram'}.contains(id.trim().toLowerCase());

  /// Opaque local lookup key, including when a source's room id is a URL.
  static String keyOf(LiveRoom room) => sha256.convert(utf8.encode(room.identityKey)).toString();

  static String _safeLabel(String label) {
    final clean = label.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
    // Imported IPTV names can contain bare IPs or embedded signed paths.
    // Prefer the platform fallback over retaining URL delimiters in a label.
    if (RegExp(r'[/\\?#]').hasMatch(clean)) return '';
    final uri = Uri.tryParse(clean);
    if ((uri?.hasAuthority ?? false) ||
        RegExp(r'(?:^|\s)(?:[a-z0-9-]+\.)+[a-z]{2,}(?::[0-9]+)?[/?#]', caseSensitive: false).hasMatch(clean)) {
      return '';
    }
    if (RegExp(
      r'(?:[a-z][a-z0-9+.-]*://|www\.|(?:cookie|authorization|password|passwd|token|secret|sessionid|sid_guard)\s*[:=])',
      caseSensitive: false,
    ).hasMatch(clean)) {
      return '';
    }
    return clean.runes.take(120).map(String.fromCharCode).join();
  }

  /// Pending writes, including an owner's asynchronous close observation.
  Future<void> get drained => _pending;

  /// Whether new local observations are enabled on this device.
  bool get enabled => _settings.get(Settings.watchJournalEnabled);

  /// Queues an observation. Disabled categories and unplayable identities
  /// never create rows; the preference is checked again when writing.
  Future<void> record({
    required LiveRoom room,
    required DateTime at,
    required WatchJournalKind kind,
    required String session,
    WatchStopReason? reason,
  }) {
    bool allowed() =>
        enabled &&
        _settings.get(kind == WatchJournalKind.started ? Settings.watchJournalStarts : Settings.watchJournalStops);
    if (!allowed() || !isStorableRoom(room) || !_journalPlatform(room.platform)) return Future.value();
    if (session.isEmpty || session.length > 128 || at.millisecondsSinceEpoch <= 0) return Future.value();
    final key = keyOf(room);
    final platform = room.platform.trim().toLowerCase();
    final label = _safeLabel(room.nick.isNotEmpty ? room.nick : room.title);
    return _queue(() async {
      if (!allowed()) return;
      await _db.write(_tables, () async {
        await _db.run(
          'INSERT INTO watch_journal(at,kind,room_key,platform,label,session,reason) VALUES(?,?,?,?,?,?,?)',
          [at.millisecondsSinceEpoch, kind.name, key, platform, label, session, reason?.name ?? ''],
        );
        await _deleteExpiredAndOverflow();
      });
    });
  }

  /// Atomically ends only observations supplied by this app process.
  /// The returned Future is the original write, unlike the recovered drain tail.
  Future<void> finishObservedExit(
    Iterable<({LiveRoom room, DateTime at, String session, bool Function()? stillOwned})> observations,
  ) {
    final rows = observations
        .where(
          (row) =>
              isStorableRoom(row.room) &&
              _journalPlatform(row.room.platform) &&
              row.session.isNotEmpty &&
              row.session.length <= 128 &&
              row.at.millisecondsSinceEpoch > 0,
        )
        .toList();
    if (rows.isEmpty) return Future.value();
    return _queue(() async {
      if (!enabled || !_settings.get(Settings.watchJournalStops)) return;
      await _db.write(_tables, () async {
        for (final row in rows) {
          if (!enabled || !_settings.get(Settings.watchJournalStops) || row.stillOwned?.call() == false) continue;
          final key = keyOf(row.room);
          await _db.run(
            'INSERT INTO watch_journal(at,kind,room_key,platform,label,session,reason) '
            'SELECT ?,?,?,?,?,?,? WHERE NOT EXISTS (SELECT 1 FROM watch_journal '
            "WHERE kind='stopped' AND room_key=? AND session=?)",
            [
              row.at.millisecondsSinceEpoch,
              WatchJournalKind.stopped.name,
              key,
              row.room.platform.trim().toLowerCase(),
              _safeLabel(row.room.nick.isNotEmpty ? row.room.nick : row.room.title),
              row.session,
              WatchStopReason.exitRequested.name,
              key,
              row.session,
            ],
          );
        }
        await _deleteExpiredAndOverflow();
      });
    });
  }

  // Transaction-only helper; changes() is read on that same connection.
  Future<int> _deleteExpiredAndOverflow() async {
    await _db.run('DELETE FROM watch_journal WHERE at < ?', [_now().subtract(retention).millisecondsSinceEpoch]);
    final expired = (await _db.rows('SELECT changes() AS count')).single.read<int>('count');
    await _db.run(
      'DELETE FROM watch_journal WHERE id NOT IN (SELECT id FROM watch_journal ORDER BY at DESC,id DESC LIMIT ?)',
      [limit],
    );
    final overflow = (await _db.rows('SELECT changes() AS count')).single.read<int>('count');
    return expired + overflow;
  }

  /// Cleans retained local data at application startup or explicit journal
  /// access. Reads/watch loaders remain pure; a no-op prune sends no update.
  Future<void> prune() => _queue(() async {
    final deleted = await _db.transaction(_deleteExpiredAndOverflow);
    if (deleted > 0) _db.notifyUpdates({const TableUpdate(StoreTables.watchJournal)});
  });

  Future<void> _queue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    // Keep the queue usable after failure; the returned future still reports
    // the error to the caller, which logs only its stable error type.
    _pending = next.catchError((Object _) {});
    return next;
  }

  /// Reads newest first without decoding arbitrary room JSON or credentials.
  Future<List<WatchJournalEntry>> list({
    String? roomKey,
    DateTime? since,
    DateTime? before,
    WatchJournalKind? kind,
    int count = 200,
  }) async {
    final cutoff = _now().subtract(retention);
    final effectiveSince = since == null || since.isBefore(cutoff) ? cutoff : since;
    final (where, args) = _where(roomKey, effectiveSince, before, kind);
    final rows = await _db.rows('SELECT * FROM watch_journal$where ORDER BY at DESC,id DESC LIMIT ?', [
      ...args,
      count.clamp(1, limit),
    ]);
    return [for (final row in rows) _read(row)];
  }

  /// The newest start and stop for a room, each found through an index.
  Future<List<WatchJournalEntry>> latest(String roomKey) async {
    final cutoff = _now().subtract(retention).millisecondsSinceEpoch;
    final rows = await _db.rows(
      'SELECT * FROM watch_journal WHERE id IN '
      '((SELECT id FROM watch_journal WHERE room_key=? AND kind=? AND at>=? ORDER BY at DESC,id DESC LIMIT 1), '
      '(SELECT id FROM watch_journal WHERE room_key=? AND kind=? AND at>=? ORDER BY at DESC,id DESC LIMIT 1)) '
      'ORDER BY at DESC,id DESC',
      [roomKey, WatchJournalKind.started.name, cutoff, roomKey, WatchJournalKind.stopped.name, cutoff],
    );
    return [for (final row in rows) _read(row)];
  }

  /// The two latest room observations, again after every change.
  Stream<List<WatchJournalEntry>> watchLatest(String roomKey) => _db.watch(_tables, () => latest(roomKey));

  /// Union of existing closed observation spans, including paused time.
  /// Missing starts/stops remain unknown; this never starts collection or
  /// estimates an open interval, playback time, or records outside retention.
  Future<Map<String, Duration>> closedObservationDurations(Iterable<LiveRoom> rooms) async {
    final identities = {for (final room in rooms) keyOf(room): room.identityKey};
    if (identities.isEmpty) return const {};
    final rows = await _db.rows(
      'SELECT room_key,session,kind,at FROM watch_journal WHERE at>=? '
      'ORDER BY at DESC,id DESC LIMIT ?',
      [_now().subtract(retention).millisecondsSinceEpoch, limit],
    );
    final starts = <(String, String), int>{};
    final intervals = <String, List<(int, int)>>{};
    for (final row in rows.reversed) {
      final key = row.read<String>('room_key');
      if (!identities.containsKey(key)) continue;
      final span = (key, row.read<String>('session'));
      final at = row.read<int>('at');
      if (row.read<String>('kind') == WatchJournalKind.started.name) {
        starts.putIfAbsent(span, () => at);
      } else if (row.read<String>('kind') == WatchJournalKind.stopped.name) {
        final start = starts.remove(span);
        if (start != null && at >= start) intervals.putIfAbsent(key, () => []).add((start, at));
      }
    }
    final totals = <String, Duration>{};
    for (final entry in intervals.entries) {
      final sorted = entry.value..sort((a, b) => a.$1.compareTo(b.$1));
      var start = sorted.first.$1;
      var end = sorted.first.$2;
      var milliseconds = 0;
      for (final interval in sorted.skip(1)) {
        if (interval.$1 <= end) {
          if (interval.$2 > end) end = interval.$2;
        } else {
          milliseconds += end - start;
          (start, end) = interval;
        }
      }
      totals[identities[entry.key]!] = Duration(milliseconds: milliseconds + end - start);
    }
    return totals;
  }

  /// One list-level subscription, never one query per card.
  Stream<Map<String, Duration>> watchClosedObservationDurations(List<LiveRoom> rooms) =>
      _db.watch(_tables, () => closedObservationDurations(rooms));

  /// The selected view again after every journal change.
  Stream<List<WatchJournalEntry>> watch({
    String? roomKey,
    DateTime? since,
    DateTime? before,
    WatchJournalKind? kind,
    int count = 200,
  }) => _db.watch(_tables, () => list(roomKey: roomKey, since: since, before: before, kind: kind, count: count));

  static (String, List<Object?>) _where(String? key, DateTime? since, DateTime? before, WatchJournalKind? kind) {
    final tests = <String>[];
    final args = <Object?>[];
    void add(String sql, Object value) {
      tests.add(sql);
      args.add(value);
    }

    if (key != null) add('room_key = ?', key);
    if (since != null) add('at >= ?', since.millisecondsSinceEpoch);
    if (before != null) add('at < ?', before.millisecondsSinceEpoch);
    if (kind != null) add('kind = ?', kind.name);
    return (tests.isEmpty ? '' : ' WHERE ${tests.join(' AND ')}', args);
  }

  static WatchJournalEntry _read(QueryRow row) => WatchJournalEntry(
    id: row.read<int>('id'),
    at: DateTime.fromMillisecondsSinceEpoch(row.read<int>('at')),
    kind: WatchJournalKind.values.byName(row.read<String>('kind')),
    roomKey: row.read<String>('room_key'),
    platform: row.read<String>('platform'),
    label: row.read<String>('label'),
    session: row.read<String>('session'),
    reason: WatchStopReason.values.where((r) => r.name == row.read<String>('reason')).firstOrNull,
  );

  /// Removes only this room's observations, or the complete local journal.
  Future<void> clear({String? roomKey}) => _queue(
    () => _db.write(
      _tables,
      () => _db.run('DELETE FROM watch_journal${roomKey == null ? '' : ' WHERE room_key = ?'}', [?roomKey]),
    ),
  );

  /// Safe export data with per-export room aliases. It excludes
  /// room IDs/names, session tokens, URLs, cookies, addresses and account data.
  static List<Map<String, Object?>> sanitizedExport(Iterable<WatchJournalEntry> entries) {
    final aliases = <String, int>{};
    return [
      for (final entry in entries.take(limit))
        {
          'at': entry.at.toIso8601String(),
          'platform': _journalPlatform(entry.platform) ? entry.platform : 'other',
          'room': aliases.putIfAbsent(entry.roomKey, () => aliases.length + 1),
          'kind': entry.kind.name,
          'reason': entry.reason?.name,
        },
    ];
  }
}
