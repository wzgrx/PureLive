import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_store/src/database.dart';

/// The durable, ordered rooms a user explicitly saved for later viewing.
///
/// Store only room identities and a short display name. Playback URLs,
/// request headers and platform-specific session data must be resolved
/// anew when a room is selected.
final class SavedRoomQueueStore {
  /// Creates the queue over the shared application database.
  new(this._db);

  final StoreDatabase _db;
  static const _key = 'rooms.saved-queue.v1';
  static const Set<String> _tables = {StoreTables.meta};
  static final _identifier = RegExp(r'^[A-Za-z0-9_.@:-]{1,128}$');

  /// An intentional storage and menu bound.
  static const maxRooms = 100;

  static bool _eligible(LiveRoom room) =>
      _identifier.hasMatch(room.platform) &&
      _identifier.hasMatch(room.roomId) &&
      room.platform != 'unknown' &&
      !SiteIds.isRetired(room.platform) &&
      !const {'0', 'null', 'undefined', 'nan', 'none'}.contains(room.roomId.toLowerCase());

  static String _label(String input) {
    final safe = input.trim();
    return safe.runes.take(100).map(String.fromCharCode).join();
  }

  /// Returns the current rooms in the user's saved order.
  Future<List<LiveRoom>> all() async {
    final rows = await _db.rows('SELECT value FROM meta WHERE key = ?', [_key]);
    if (rows.isEmpty) return const [];
    final raw = rows.single.read<String>('value');
    if (raw.length > 65536) return const [];
    try {
      final values = jsonDecode(raw);
      if (values is! List<Object?> || values.length > maxRooms) return const [];
      final seen = <String>{};
      return List.unmodifiable([
        for (final entry in values)
          if (entry case {'platform': final String site, 'roomId': final String id, 'nick': final String nick})
            if (LiveRoom(platform: site, roomId: id, nick: _label(nick)) case final room
                when _eligible(room) && seen.add(room.identityKey))
              room,
      ]);
    } on FormatException {
      return const [];
    }
  }

  /// Tracks edits, including changes from another application window.
  Stream<List<LiveRoom>> watch() => _db.watch(_tables, all);

  Future<void> _save(List<LiveRoom> rooms) => _db.run('INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)', [
    _key,
    jsonEncode([
      for (final room in rooms) {'platform': room.platform, 'roomId': room.roomId, 'nick': _label(room.nick)},
    ]),
  ]);

  /// Independent additive full-backup section; restoring never starts rotation.
  static const backupSection = 'savedRoomQueue';

  /// Strict parser run before any restore mutation.
  static List<LiveRoom>? inBackup(Map<String, Object?> backup) {
    if (!backup.containsKey(backupSection)) return null;
    final section = backup[backupSection];
    if (section is! Map || section['version'] != 1 || section['items'] is! List) {
      throw const FormatException('Invalid room queue section');
    }
    final items = section['items']! as List;
    if (items.length > maxRooms) throw const FormatException('Room queue exceeds capacity');
    final result = <LiveRoom>[];
    final seen = <String>{};
    for (final item in items) {
      if (item is! Map || item['platform'] is! String || item['roomId'] is! String || item['nick'] is! String) {
        throw const FormatException('Invalid queued room');
      }
      final room = LiveRoom(
        platform: item['platform']! as String,
        roomId: item['roomId']! as String,
        nick: item['nick']! as String,
      );
      if (!_eligible(room) ||
          !SiteIds.isSupported(room.platform) ||
          room.nick.runes.length > 100 ||
          !seen.add(room.identityKey)) {
        throw const FormatException('Invalid queued identity');
      }
      result.add(room);
    }
    return List.unmodifiable(result);
  }

  /// Public identity fields only; no resolved media or request state.
  Future<Map<String, Object?>> exportBackup() async => {
    'version': 1,
    'items': [
      for (final room in await all()) {'platform': room.platform, 'roomId': room.roomId, 'nick': _label(room.nick)},
    ],
  };

  /// Appends a batch once in one transaction, reporting every skipped reason.
  Future<({int added, int duplicates, int invalid, int full})> addMany(Iterable<LiveRoom> incoming) =>
      _db.write(_tables, () async {
        final current = (await all()).toList();
        final seen = {for (final room in current) room.identityKey};
        var added = 0;
        var duplicates = 0;
        var invalid = 0;
        var full = 0;
        for (final room in incoming) {
          if (!_eligible(room) || !SiteIds.isSupported(room.platform)) {
            invalid++;
            continue;
          }
          if (!seen.add(room.identityKey)) {
            duplicates++;
            continue;
          }
          if (current.length >= maxRooms) {
            full++;
            continue;
          }
          current.add(room);
          added++;
        }
        if (added > 0) await _save(current);
        return (added: added, duplicates: duplicates, invalid: invalid, full: full);
      });

  /// Replaces an explicitly selected queue after strict, atomic validation.
  Future<void> replaceAll(Iterable<LiveRoom> incoming) => _db.write(_tables, () async {
    final rows = incoming.toList();
    final parsed = inBackup({
      backupSection: {
        'version': 1,
        'items': [
          for (final room in rows) {'platform': room.platform, 'roomId': room.roomId, 'nick': _label(room.nick)},
        ],
      },
    })!;
    await _save(parsed);
  });

  /// Keeps local order and names and appends the imported identities.
  Future<void> mergeAll(Iterable<LiveRoom> incoming) => _db.write(_tables, () async {
    final current = await all();
    final seen = {for (final room in current) room.identityKey};
    final merged = [
      ...current,
      for (final room in incoming)
        if (seen.add(room.identityKey)) room,
    ];
    await replaceAll(merged);
  });

  /// Adds an eligible room once, at the end of the queue.
  Future<bool> add(LiveRoom room) => _db.write(_tables, () async {
    if (!_eligible(room)) return false;
    final current = await all();
    if (current.length >= maxRooms || current.any(room.hasSameIdentity)) return false;
    await _save([...current, room]);
    return true;
  });

  /// Removes just [room]. Unrelated follows and history are unaffected.
  Future<bool> remove(LiveRoom room) => _db.write(_tables, () async {
    final current = await all();
    final kept = current.where((r) => !r.hasSameIdentity(room)).toList();
    if (kept.length == current.length) return false;
    await _save(kept);
    return true;
  });

  /// Removes rooms matching [targets] by identity and returns the number removed.
  /// The remaining rooms keep their saved order.
  Future<int> removeMany(Iterable<LiveRoom> targets) => _db.write(_tables, () async {
    final keys = {for (final room in targets) room.identityKey};
    if (keys.isEmpty) return 0;
    final current = await all();
    final kept = [
      for (final room in current)
        if (!keys.contains(room.identityKey)) room,
    ];
    final removedCount = current.length - kept.length;
    if (removedCount > 0) await _save(kept);
    return removedCount;
  });

  /// Empties the saved queue and returns the number of rooms removed.
  Future<int> clear() => _db.write(_tables, () async {
    final current = await all();
    if (current.isEmpty) return 0;
    await _save(const []);
    return current.length;
  });

  /// Moves [room] to [position] within the current durable list.
  Future<bool> move(LiveRoom room, int position) => _db.write(_tables, () async {
    final current = (await all()).toList();
    final before = current.indexWhere(room.hasSameIdentity);
    if (before < 0 || position < 0 || position >= current.length || before == position) return false;
    current.insert(position, current.removeAt(before));
    await _save(current);
    return true;
  });
}
