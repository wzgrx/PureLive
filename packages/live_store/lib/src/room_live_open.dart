import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_store/src/database.dart';

/// A user-armed room or dynamic follow-tag rule, independent of notifications.
final class RoomLiveOpenRule {
  /// Watches one explicit identity without adding a follow.
  const new room({
    required this.id,
    required LiveRoom target,
    this.enabled = true,
    this.revision = 0,
    this.failed = false,
  }) : room = target,
       tagId = null;

  /// Watches the current followed members of a tag.
  const new tag({required this.id, required String tag, this.enabled = true, this.revision = 0, this.failed = false})
    : tagId = tag,
      room = null;

  /// Stable rule identity.
  final String id;

  /// Room target, mutually exclusive with [tagId].
  final LiveRoom? room;

  /// Dynamic tag target.
  final String? tagId;

  /// Explicitly armed; restored rules are always paused.
  final bool enabled;

  /// Database-assigned edit generation, never imported from backup.
  final int revision;

  /// Failed navigation pauses the rule for review.
  final bool failed;

  /// Copies configuration; the store assigns a new generation on each edit.
  RoomLiveOpenRule copyWith({bool? enabled, int? revision, bool? failed}) => room != null
      ? RoomLiveOpenRule.room(
          id: id,
          target: room!,
          enabled: enabled ?? this.enabled,
          revision: revision ?? this.revision,
          failed: failed ?? this.failed,
        )
      : RoomLiveOpenRule.tag(
          id: id,
          tag: tagId!,
          enabled: enabled ?? this.enabled,
          revision: revision ?? this.revision,
          failed: failed ?? this.failed,
        );

  /// A credential-free portable identity.
  Map<String, Object?> toJson() => {
    'id': id,
    'enabled': enabled,
    'tagId': tagId,
    if (room case final room?)
      'room': {
        'platform': room.platform,
        'roomId': room.roomId,
        'nick': room.nick.runes.take(100).map(String.fromCharCode).join(),
      },
  };
}

/// Captured before the network request. Late responses cannot arm edited rules.
final class RoomLiveOpenTicket {
  /// The configuration generation this request is allowed to report.
  const new(this.id, this.revision);

  /// Rule identity.
  final String id;

  /// Exact rule generation.
  final int revision;
}

/// One atomically claimed, short-lived verified opening event.
final class RoomLiveOpenClaim {
  const new _(this.room, this.generation, this.signature, this.observedAt);

  /// Resolve the media address afresh when opening this identity.
  final LiveRoom room;

  /// The exact observation generation, for conditional rollback.
  final int generation;

  /// Matching rule IDs and edit generations.
  final String signature;

  /// Successful network observation time.
  final DateTime observedAt;
}

/// Durable open-on-live rules and receipts. All read/modify/write operations
/// acquire SQLite's writer reservation before reading, including across windows.
final class RoomLiveOpenStore {
  /// Creates the store over the shared application database.
  new(this._db);
  final StoreDatabase _db;
  static const _rulesKey = 'rooms.live-open.rules.v1';
  static const _stateKey = 'rooms.live-open.observations.v1';
  static const _lockKey = 'rooms.live-open.writer.v1';

  /// Independent backup section; runtime observations are never exported.
  static const backupSection = 'roomLiveOpen';

  /// A practical bounded capacity for user-entered presets.
  static const maxRules = 1024;

  /// Suppress transient platform offline/reconnect glitches.
  static const offlineGrace = Duration(minutes: 2);

  /// A stale foreground request must not open a room hours later.
  static const freshness = Duration(minutes: 2);
  static const Set<String> _tables = {StoreTables.meta};
  static final RegExp _id = RegExp(r'^[A-Za-z0-9_.:-]{1,128}$');
  static bool _valid(RoomLiveOpenRule rule) {
    if (!_id.hasMatch(rule.id)) return false;
    final room = rule.room;
    return room != null
        ? SiteIds.isSupported(room.platform) &&
              _id.hasMatch(room.roomId) &&
              !const {'0', 'null', 'undefined', 'nan', 'none'}.contains(room.roomId.toLowerCase())
        : _id.hasMatch(rule.tagId ?? '');
  }

  Future<Map<String, Object?>> _read(String key) async {
    final rows = await _db.rows('SELECT value FROM meta WHERE key=?', [key]);
    if (rows.isEmpty) return {};
    final raw = rows.single.read<String>('value');
    if (raw.length > 8 * 1024 * 1024) throw const FormatException('Open-on-live state too large');
    final data = jsonDecode(raw);
    if (data is! Map<String, Object?>) throw const FormatException('Invalid open-on-live state');
    return data;
  }

  Future<void> _save(String key, Map<String, Object?> value) =>
      _db.run('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [key, jsonEncode(value)]);
  Future<T> _write<T>(Future<T> Function() action) => _db.write(_tables, () async {
    // A deferred SQLite transaction must become a writer BEFORE the read.
    await _db.run('INSERT OR IGNORE INTO meta(key,value) VALUES(?,?)', [_lockKey, '1']);
    return await action();
  });
  static RoomLiveOpenRule _parse(Object? value, {bool portable = false}) {
    if (value is! Map<String, Object?> || value['id'] is! String || value['enabled'] is! bool) {
      throw const FormatException('Invalid open-on-live rule');
    }
    final id = value['id']! as String;
    final enabled = !portable && value['enabled'] == true;
    final revision = portable ? 0 : value['revision'] as int? ?? 0;
    final failed = !portable && value['failed'] == true;
    final RoomLiveOpenRule rule;
    if (value['room'] case {
      'platform': final String platform,
      'roomId': final String roomId,
      'nick': final String nick,
    }) {
      if (value['tagId'] != null || nick.runes.length > 100) throw const FormatException('Invalid room target');
      rule = RoomLiveOpenRule.room(
        id: id,
        target: LiveRoom(platform: platform, roomId: roomId, nick: nick),
        enabled: enabled,
        revision: revision,
        failed: failed,
      );
    } else if (value['tagId'] case final String tag) {
      if (value['room'] != null) throw const FormatException('Conflicting rule targets');
      rule = RoomLiveOpenRule.tag(id: id, tag: tag, enabled: enabled, revision: revision, failed: failed);
    } else {
      throw const FormatException('Missing rule target');
    }
    if (!_valid(rule) || revision < 0) throw const FormatException('Invalid rule identity');
    return rule;
  }

  Future<List<RoomLiveOpenRule>> _all(Map<String, Object?> config) async {
    final raw = config['items'];
    if (raw == null && config.isEmpty) return [];
    if (raw is! List<Object?> || raw.length > maxRules) throw const FormatException('Invalid rule list');
    final rows = raw.map(_parse).toList();
    if (rows.map((r) => r.id).toSet().length != rows.length) throw const FormatException('Duplicate rule IDs');
    return rows;
  }

  /// User configuration in its saved order.
  Future<List<RoomLiveOpenRule>> all() async => List.unmodifiable(await _all(await _read(_rulesKey)));

  /// Configuration only. Observation writes do not emit equivalent rules again.
  Stream<List<RoomLiveOpenRule>> watch() => _db
      .watch(_tables, () => _read(_rulesKey))
      .map(jsonEncode)
      .distinct()
      .asyncMap((raw) => _all(jsonDecode(raw) as Map<String, Object?>));
  Future<void> _saveRules(Map<String, Object?> config, List<RoomLiveOpenRule> rows) async {
    final revision = (config['revision'] as int? ?? 0) + 1;
    await _save(_rulesKey, {
      'revision': revision,
      'items': [
        for (final r in rows) {...r.toJson(), 'revision': r.revision, 'failed': r.failed},
      ],
    });
  }

  /// Creates/edits one rule, invalidating every older in-flight observation.
  Future<bool> put(RoomLiveOpenRule rule) => putMany([rule]);

  /// Commits a selected batch atomically; a capacity failure writes nothing.
  Future<bool> putMany(List<RoomLiveOpenRule> incoming) => _write(() async {
    if (incoming.any((r) => !_valid(r)) || incoming.map((r) => r.id).toSet().length != incoming.length) return false;
    final config = await _read(_rulesKey);
    final rows = {for (final r in await _all(config)) r.id: r};
    final revision = (config['revision'] as int? ?? 0) + 1;
    for (final rule in incoming) {
      rows[rule.id] = rule.copyWith(revision: revision, failed: false);
    }
    if (rows.length > maxRules) return false;
    await _saveRules(config, rows.values.toList());
    return true;
  });

  /// Pauses/arms a saved rule without changing its target.
  Future<bool> setEnabled(String id, bool enabled) => _write(() async {
    final config = await _read(_rulesKey);
    final rows = await _all(config);
    final at = rows.indexWhere((r) => r.id == id);
    if (at < 0) return false;
    rows[at] = rows[at].copyWith(enabled: enabled, revision: (config['revision'] as int? ?? 0) + 1, failed: false);
    await _saveRules(config, rows);
    return true;
  });

  /// Removes configuration; old observation tickets cannot recreate it.
  Future<void> remove(String id) => _write(() async {
    final config = await _read(_rulesKey);
    final rows = await _all(config);
    rows.removeWhere((r) => r.id == id);
    await _saveRules(config, rows);
  });
  Future<List<RoomLiveOpenRule>> _matching(LiveRoom room, List<RoomLiveOpenRule> rules) async {
    final tags = {
      for (final row in await _db.rows(
        'SELECT rt.tag_id FROM room_tags rt JOIN tags t ON t.id=rt.tag_id JOIN follows f ON f.identity=rt.room WHERE rt.room=?',
        [room.identityKey],
      ))
        row.read<String>('tag_id'),
    };
    return rules.where((r) => r.enabled && (r.room?.hasSameIdentity(room) ?? tags.contains(r.tagId))).toList();
  }

  static String _signature(List<RoomLiveOpenRule> rules) {
    final tokens = rules.map((r) => '${r.id}@${r.revision}').toList()..sort();
    return tokens.join('|');
  }

  /// Captures only rule generations currently authorized to observe this room.
  Future<List<RoomLiveOpenTicket>> ticketsFor(LiveRoom room) async => [
    for (final r in await _matching(room, await all())) RoomLiveOpenTicket(r.id, r.revision),
  ];

  /// Records ONLY fresh identity-bound network results, never store/import reads.
  /// Unknown and transient offline answers do not create a new broadcast.
  Future<void> observeVerified(LiveRoom room, DateTime checkedAt, List<RoomLiveOpenTicket> tickets) => _write(() async {
    if (room.effectiveLiveStatus == LiveStatus.unknown) return;
    final rules = (await _matching(
      room,
      await all(),
    )).where((r) => tickets.any((t) => t.id == r.id && t.revision == r.revision)).toList();
    if (rules.isEmpty) return;
    final signature = _signature(rules);
    final states = await _read(_stateKey);
    final old = (states[room.identityKey] as Map<String, Object?>?) ?? {};
    final stamp = checkedAt.millisecondsSinceEpoch;
    if ((old['checked'] as int? ?? 0) > stamp) return;
    final next = Map<String, Object?>.of(old)..['checked'] = stamp;
    final live = room.effectiveLiveStatus == LiveStatus.live;
    if (!live) {
      next['offline'] ??= stamp;
      next['pending'] = null;
      next['claim'] = null;
    } else {
      final start = room.startedAt;
      final trustedStart = start != null && !start.isAfter(checkedAt.add(const Duration(minutes: 1)))
          ? start.millisecondsSinceEpoch
          : null;
      final previousStart = old['start'] as int?;
      final broadcast = room.broadcastId;
      final previousIds = switch (old['broadcasts']) {
        final List<Object?> values => values.whereType<String>().take(16).toList(),
        _ => <String>[],
      };
      final knownBroadcast = broadcast != null && previousIds.contains(broadcast);
      final unseenBroadcast = broadcast != null && previousIds.isNotEmpty && !knownBroadcast;
      if (broadcast != null && !knownBroadcast) {
        next['broadcasts'] = [...previousIds, broadcast].reversed.take(16).toList().reversed.toList();
      }
      final offline = old['offline'] as int?;
      final newBroadcast =
          old['signature'] != signature ||
          old['emitted'] != true ||
          unseenBroadcast ||
          !knownBroadcast && trustedStart != null && previousStart != null && trustedStart - previousStart >= 60000 ||
          offline != null && stamp - offline >= offlineGrace.inMilliseconds;
      next['offline'] = null;
      if (trustedStart != null && (newBroadcast || previousStart == null || trustedStart > previousStart)) {
        next['start'] = trustedStart;
      }
      if (newBroadcast) {
        next
          ..['generation'] = (old['generation'] as int? ?? 0) + 1
          ..['signature'] = signature
          ..['emitted'] = true
          ..['pending'] = stamp
          ..['claim'] = null
          ..['room'] = {
            'platform': room.platform,
            'roomId': room.roomId,
            'nick': room.nick.runes.take(100).map(String.fromCharCode).join(),
          };
      } else if (old['pending'] != null && old['claim'] == null) {
        // Refresh only an UNDELIVERED event and only from this new network
        // observation. Returning to the foreground alone never freshens it.
        next['pending'] = stamp;
      }
    }
    states[room.identityKey] = next;
    if (states.length > 10000) {
      final keys = states.keys.toList()
        ..sort(
          (a, b) => ((states[a]! as Map<String, Object?>)['checked']! as int).compareTo(
            (states[b]! as Map<String, Object?>)['checked']! as int,
          ),
        );
      keys.take(states.length - 10000).forEach(states.remove);
    }
    await _save(_stateKey, states);
  });

  /// Claims one verified event once across independent database connections.
  Future<RoomLiveOpenClaim?> claimPending(DateTime now) => _write(() async {
    final states = await _read(_stateKey);
    final rules = await all();
    for (final entry in states.entries) {
      final state = entry.value! as Map<String, Object?>;
      final pending = state['pending'] as int?;
      if (pending == null ||
          state['claim'] != null ||
          now.millisecondsSinceEpoch - pending > freshness.inMilliseconds ||
          pending > now.millisecondsSinceEpoch + 60000) {
        continue;
      }
      final room = LiveRoom.fromJson(state['room']! as Map<String, Object?>);
      final matching = await _matching(room, rules);
      if (matching.isEmpty || _signature(matching) != state['signature']) continue;
      final generation = state['generation']! as int;
      state['claim'] = generation;
      await _save(_stateKey, states);
      return RoomLiveOpenClaim._(
        room,
        generation,
        state['signature']! as String,
        DateTime.fromMillisecondsSinceEpoch(pending, isUtc: true),
      );
    }
    return null;
  });

  /// Revalidates the exact receipt immediately before applying navigation,
  /// after asynchronous native media retirement and any concurrent rule edit.
  Future<bool> isCurrentClaim(RoomLiveOpenClaim claim, DateTime now) async {
    final state = (await _read(_stateKey))[claim.room.identityKey] as Map<String, Object?>?;
    if (state == null ||
        state['generation'] != claim.generation ||
        state['claim'] != claim.generation ||
        state['signature'] != claim.signature ||
        state['offline'] != null) {
      return false;
    }
    final pending = state['pending'] as int?;
    if (pending == null ||
        now.millisecondsSinceEpoch - pending > freshness.inMilliseconds ||
        pending > now.millisecondsSinceEpoch + 60000) {
      return false;
    }
    final rules = await _matching(claim.room, await all());
    return rules.isNotEmpty && _signature(rules) == claim.signature;
  }

  /// Conditional acknowledgement/rollback; never changes a newer event.
  Future<void> finish(RoomLiveOpenClaim claim, {bool deferred = false, bool failed = false}) => _write(() async {
    final states = await _read(_stateKey);
    final state = states[claim.room.identityKey] as Map<String, Object?>?;
    if (state == null ||
        state['generation'] != claim.generation ||
        state['claim'] != claim.generation ||
        state['signature'] != claim.signature) {
      return;
    }
    state['claim'] = null;
    if (!deferred) state['pending'] = null;
    await _save(_stateKey, states);
    if (failed) {
      final config = await _read(_rulesKey);
      final rows = await _all(config);
      final matching = await _matching(claim.room, rows);
      final keys = matching.map((r) => '${r.id}@${r.revision}').toSet();
      final revision = (config['revision'] as int? ?? 0) + 1;
      await _saveRules(config, [
        for (final row in rows)
          if (keys.contains('${row.id}@${row.revision}') &&
              claim.signature.split('|').contains('${row.id}@${row.revision}'))
            row.copyWith(enabled: false, failed: true, revision: revision)
          else
            row,
      ]);
    }
  });

  /// Changes pending events; configuration watchers remain separate.
  Stream<void> get changes => _db.watch(_tables, () => _read(_stateKey)).map(jsonEncode).distinct().map((_) {});

  /// Strict portable parser; restore always pauses every imported rule.
  static List<RoomLiveOpenRule>? inBackup(Map<String, Object?> backup) {
    if (!backup.containsKey(backupSection)) return null;
    final raw = backup[backupSection];
    if (raw is! Map || raw['version'] != 1 || raw['items'] is! List<Object?>) {
      throw const FormatException('Invalid open-on-live backup');
    }
    final values = raw['items']! as List<Object?>;
    if (values.length > maxRules) throw const FormatException('Too many open-on-live rules');
    final rows = values.map((value) => _parse(value, portable: true)).toList();
    if (rows.map((r) => r.id).toSet().length != rows.length) {
      throw const FormatException('Duplicate open-on-live rules');
    }
    return rows;
  }

  /// Exports targets/settings only, excluding observations and claims.
  Future<Map<String, Object?>> exportBackup() async => {
    'version': 1,
    'items': [for (final rule in await all()) rule.toJson()],
  };

  /// Imports paused rules in one transaction and invalidates old observations.
  Future<void> restore(Iterable<RoomLiveOpenRule> incoming, {bool merge = false}) => _write(() async {
    final config = await _read(_rulesKey);
    final rows = merge ? await _all(config) : <RoomLiveOpenRule>[];
    final ids = rows.map((r) => r.id).toSet();
    var revision = (config['revision'] as int? ?? 0) + 1;
    for (final rule in incoming) {
      if (!ids.add(rule.id)) {
        if (merge) continue;
        throw const FormatException('Duplicate imported rule');
      }
      if (!_valid(rule)) throw const FormatException('Invalid imported rule');
      rows.add(rule.copyWith(enabled: false, failed: false, revision: revision++));
    }
    if (rows.length > maxRules) throw const FormatException('Too many open-on-live rules');
    await _saveRules({'revision': revision}, rows);
    if (!merge) await _save(_stateKey, {});
  });
}
