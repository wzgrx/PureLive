import 'dart:collection';
import 'dart:convert';
import 'dart:math';

// Drift 2.35.4 documents this public API as stable; its experimental marker
// concerns the wire protocol. Both native-isolate endpoints use our same lock.
// Revalidate on upgrade; unwrap typed causes instead of diagnostic strings.
// ignore: experimental_member_use
import 'package:drift/remote.dart' show DriftRemoteException;
import 'package:live_store/src/database.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

/// A local refresh configuration error, without private room or URL data.
final class FollowRefreshStoreException implements Exception {
  /// Creates a fixed translation-key failure.
  const new(this.key);

  /// Public translation key only.
  final String key;
  @override
  String toString() => 'FollowRefreshStoreException($key)';
}

bool _id(String value) => RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(value);
bool _label(String value, int limit) =>
    value.trim().isNotEmpty && value.runes.length <= limit && !value.contains(RegExp(r'[\x00-\x1f\x7f]'));
List<String>? _strings(Object? value, {int limit = 10000}) {
  if (value is! List ||
      value.length > limit ||
      value.any((item) => item is! String || item.isEmpty || item.length > 8192)) {
    return null;
  }
  return value.cast<String>().toSet().toList(growable: false);
}

DateTime? _date(Object? value) => value is String ? DateTime.tryParse(value)?.toUtc() : null;

/// A deliberately explicit target; unknown or incomplete kinds never mean all.
final class FollowRefreshScope {
  /// Every actual followed room, explicitly selected by the user.
  const new all()
    : kind = 'all',
      keys = const [],
      tagIds = const [],
      query = '',
      viewId = '',
      viewRevision = 0,
      platform = '',
      group = 'all';

  /// A fixed identity snapshot such as one visible page or checked selection.
  new keys(Iterable<String> values)
    : kind = 'keys',
      keys = List.unmodifiable(values.toSet()),
      tagIds = const [],
      query = '',
      viewId = '',
      viewRevision = 0,
      platform = '',
      group = 'all';

  /// A literal query intersected with the union of optional known tags.
  new filter({Iterable<String> tags = const [], this.query = '', this.platform = '', this.group = 'all'})
    : kind = 'filter',
      keys = const [],
      tagIds = List.unmodifiable(tags.toSet()),
      viewId = '',
      viewRevision = 0;

  /// One saved classification at the exact revision the user confirmed.
  const new view(this.viewId, this.viewRevision, {this.platform = '', this.group = 'all'})
    : kind = 'view',
      keys = const [],
      tagIds = const [],
      query = '';

  /// all, keys, filter, or view.
  final String kind;

  /// Fixed local follow identities; never exported by this store.
  final List<String> keys;

  /// Tag union for a filter.
  final List<String> tagIds;

  /// A literal substring, never an executable regular expression.
  final String query;

  /// Saved classification identity.
  final String viewId;

  /// Saved classification revision bound to this task.
  final int viewRevision;

  /// Empty explicitly means every platform.
  final String platform;

  /// all, live, replay, or offline.
  final String group;

  /// Structural admission only; current follows/tags/views are checked at dispatch.
  bool get valid =>
      platform.length <= 64 &&
      !platform.contains(RegExp(r'[\s/\\?#]')) &&
      {'all', 'live', 'replay', 'offline'}.contains(group) &&
      switch (kind) {
        'all' => true,
        'keys' => keys.isNotEmpty && keys.length <= 10000 && keys.every((key) => key.isNotEmpty && key.length <= 8192),
        'filter' =>
          (tagIds.isNotEmpty || query.trim().isNotEmpty) &&
              tagIds.length <= 10000 &&
              tagIds.every((tag) => tag.isNotEmpty && tag.length <= 120) &&
              query.runes.length <= 120,
        'view' => _id(viewId) && viewRevision > 0,
        _ => false,
      };

  /// Local durable representation, with no implicit target fallback.
  Map<String, Object?> toJson() => {
    'kind': kind,
    'keys': keys,
    'tags': tagIds,
    'query': query,
    'view': viewId,
    'viewRevision': viewRevision,
    'platform': platform,
    'group': group,
  };

  /// Rejects absent target fields and future kinds.
  static FollowRefreshScope? fromJson(Object? raw) {
    if (raw is! Map || raw['kind'] is! String) return null;
    FollowRefreshScope? scope;
    switch (raw['kind']) {
      case 'all':
        scope = const FollowRefreshScope.all();
      case 'keys':
        final keys = _strings(raw['keys']);
        if (keys == null) return null;
        scope = FollowRefreshScope.keys(keys);
      case 'filter':
        final tags = _strings(raw['tags']);
        if (tags == null || raw['query'] is! String || raw['platform'] is! String || raw['group'] is! String) {
          return null;
        }
        scope = FollowRefreshScope.filter(
          tags: tags,
          query: raw['query'] as String,
          platform: raw['platform'] as String,
          group: raw['group'] as String,
        );
      case 'view':
        if (raw['view'] is! String ||
            raw['viewRevision'] is! int ||
            raw['platform'] is! String ||
            raw['group'] is! String) {
          return null;
        }
        scope = FollowRefreshScope.view(
          raw['view'] as String,
          raw['viewRevision'] as int,
          platform: raw['platform'] as String,
          group: raw['group'] as String,
        );
    }
    return scope?.valid == true ? scope : null;
  }
}

/// A named local classification shared by phone, desktop and TV follows.
final class FollowRefreshView {
  /// Creates one query/tag-union classification.
  new({
    required this.id,
    required this.name,
    this.revision = 0,
    this.enabled = true,
    this.position = 0,
    this.query = '',
    Iterable<String> tagIds = const [],
  }) : tagIds = List.unmodifiable(tagIds.toSet());

  /// Stable identity independent of its display name.
  final String id;

  /// Revision invalidates tasks that referenced an older definition.
  final int revision;

  /// User-visible name.
  final String name;

  /// Disabled classifications remain editable but do not dispatch refreshes.
  final bool enabled;

  /// User ordering among classifications.
  final int position;

  /// Literal room text query.
  final String query;

  /// Any one selected tag may match; a nonempty query is also required to match.
  final List<String> tagIds;

  /// A classification must contain an explicit filter, not an accidental all.
  bool get valid =>
      _id(id) &&
      revision >= 0 &&
      _label(name, 60) &&
      query.runes.length <= 120 &&
      tagIds.length <= 10000 &&
      tagIds.every((tag) => tag.isNotEmpty && tag.length <= 120) &&
      (query.trim().isNotEmpty || tagIds.isNotEmpty);

  /// Produces a new immutable definition.
  FollowRefreshView copyWith({
    int? revision,
    String? name,
    bool? enabled,
    int? position,
    String? query,
    Iterable<String>? tagIds,
  }) => FollowRefreshView(
    id: id,
    name: name ?? this.name,
    revision: revision ?? this.revision,
    enabled: enabled ?? this.enabled,
    position: position ?? this.position,
    query: query ?? this.query,
    tagIds: tagIds ?? this.tagIds,
  );

  /// Local representation; no transport or credentials are included.
  Map<String, Object?> toJson() => {
    'v': 1,
    'id': id,
    'revision': revision,
    'name': name,
    'enabled': enabled,
    'position': position,
    'query': query,
    'tags': tagIds,
  };

  /// Reads only this version's complete typed fields.
  static FollowRefreshView? fromJson(Object? raw) {
    if (raw is! Map ||
        raw['v'] != 1 ||
        raw['id'] is! String ||
        raw['revision'] is! int ||
        raw['name'] is! String ||
        raw['enabled'] is! bool ||
        raw['position'] is! int ||
        raw['query'] is! String) {
      return null;
    }
    if ((raw['revision'] as int) <= 0) return null;
    final tags = _strings(raw['tags']);
    if (tags == null) return null;
    final item = FollowRefreshView(
      id: raw['id'] as String,
      revision: raw['revision'] as int,
      name: raw['name'] as String,
      enabled: raw['enabled'] as bool,
      position: raw['position'] as int,
      query: raw['query'] as String,
      tagIds: tags,
    );
    return item.valid ? item : null;
  }
}

/// A durable, explicitly enabled refresh occurrence or interval.
final class FollowRefreshJob {
  /// Creates a local task; disabled is the safe construction default.
  new({
    required this.id,
    required this.name,
    required this.scope,
    required DateTime nextAt,
    this.mode = 'once',
    this.enabled = false,
    this.revision = 0,
    this.intervalMinutes = 30,
    this.countdownSeconds = 60,
    this.state = 'paused',
    this.owner = '',
    this.claimToken = '',
    DateTime? leaseUntil,
    this.lastResult = '',
    DateTime? lastAt,
    this.lastAttempted = 0,
    this.lastFailed = 0,
    this.lastCountsKnown = true,
  }) : nextAt = nextAt.toUtc(),
       leaseUntil = leaseUntil?.toUtc(),
       lastAt = lastAt?.toUtc();

  /// Stable task identity.
  final String id;

  /// Configuration generation, incremented on every explicit edit/control.
  final int revision;

  /// User-visible label.
  final String name;

  /// Exact selector confirmed by the user.
  final FollowRefreshScope scope;

  /// interval, once, or countdown.
  final String mode;

  /// User opt-in independent of other tasks.
  final bool enabled;

  /// Absolute UTC due time; countdowns never restart merely because the app did.
  final DateTime nextAt;

  /// Minutes between explicitly enabled interval occurrences (5..360).
  final int intervalMinutes;

  /// Original countdown length, used only for explicit restart.
  final int countdownSeconds;

  /// scheduled, waiting, running, paused, completed, failed, skipped, or missed.
  final String state;

  /// Opaque current process owner, never account identity.
  final String owner;

  /// One occurrence token, invalidated on edit/pause/remove.
  final String claimToken;

  /// Expired owners cannot renew or finish this occurrence.
  final DateTime? leaseUntil;

  /// Fixed result name, never a raw platform error.
  final String lastResult;

  /// UTC result time.
  final DateTime? lastAt;

  /// Exact identities attempted by the last occurrence.
  final int lastAttempted;

  /// Last occurrence's failed identity count.
  final int lastFailed;

  /// False means an interrupted occurrence has no trustworthy attempt counts.
  final bool lastCountsKnown;

  /// Typed/structural admission; current selector validity is checked at dispatch.
  bool get valid =>
      _id(id) &&
      revision >= 0 &&
      _label(name, 60) &&
      scope.valid &&
      {'interval', 'once', 'countdown'}.contains(mode) &&
      intervalMinutes >= 5 &&
      intervalMinutes <= 360 &&
      countdownSeconds >= 1 &&
      countdownSeconds <= 604800 &&
      {'scheduled', 'waiting', 'running', 'paused', 'completed', 'failed', 'skipped', 'missed'}.contains(state) &&
      (!{'waiting', 'running'}.contains(state) || (claimToken.isNotEmpty && owner.isNotEmpty && leaseUntil != null)) &&
      lastAttempted >= 0 &&
      lastFailed >= 0;

  /// Produces a generation/state update without mutating an in-flight snapshot.
  FollowRefreshJob copyWith({
    int? revision,
    String? name,
    FollowRefreshScope? scope,
    String? mode,
    bool? enabled,
    DateTime? nextAt,
    int? intervalMinutes,
    int? countdownSeconds,
    String? state,
    String? owner,
    String? claimToken,
    DateTime? leaseUntil,
    bool clearClaim = false,
    String? lastResult,
    DateTime? lastAt,
    int? lastAttempted,
    int? lastFailed,
    bool? lastCountsKnown,
  }) => FollowRefreshJob(
    id: id,
    revision: revision ?? this.revision,
    name: name ?? this.name,
    scope: scope ?? this.scope,
    mode: mode ?? this.mode,
    enabled: enabled ?? this.enabled,
    nextAt: nextAt ?? this.nextAt,
    intervalMinutes: intervalMinutes ?? this.intervalMinutes,
    countdownSeconds: countdownSeconds ?? this.countdownSeconds,
    state: state ?? this.state,
    owner: clearClaim ? '' : owner ?? this.owner,
    claimToken: clearClaim ? '' : claimToken ?? this.claimToken,
    leaseUntil: clearClaim ? null : leaseUntil ?? this.leaseUntil,
    lastResult: lastResult ?? this.lastResult,
    lastAt: lastAt ?? this.lastAt,
    lastAttempted: lastAttempted ?? this.lastAttempted,
    lastFailed: lastFailed ?? this.lastFailed,
    lastCountsKnown: lastCountsKnown ?? this.lastCountsKnown,
  );

  /// Local-only serialization, excluded from the normal backup sections.
  Map<String, Object?> toJson() => {
    'v': 1,
    'id': id,
    'revision': revision,
    'name': name,
    'scope': scope.toJson(),
    'mode': mode,
    'enabled': enabled,
    'nextAt': nextAt.toIso8601String(),
    'interval': intervalMinutes,
    'countdown': countdownSeconds,
    'state': state,
    'owner': owner,
    'token': claimToken,
    'lease': leaseUntil?.toIso8601String(),
    'lastResult': lastResult,
    'lastAt': lastAt?.toIso8601String(),
    'attempted': lastAttempted,
    'failed': lastFailed,
    'countsKnown': lastCountsKnown,
  };

  /// Rejects unknown/incomplete records while preserving their raw DB row.
  static FollowRefreshJob? fromJson(Object? raw) {
    if (raw is! Map ||
        raw['v'] != 1 ||
        raw['id'] is! String ||
        raw['revision'] is! int ||
        raw['name'] is! String ||
        raw['mode'] is! String ||
        raw['enabled'] is! bool ||
        raw['interval'] is! int ||
        raw['countdown'] is! int ||
        raw['state'] is! String ||
        raw['owner'] is! String ||
        raw['token'] is! String ||
        raw['lastResult'] is! String ||
        raw['attempted'] is! int ||
        raw['failed'] is! int) {
      return null;
    }
    if (raw.containsKey('countsKnown') && raw['countsKnown'] is! bool) return null;
    if ((raw['revision'] as int) <= 0) return null;
    final scope = FollowRefreshScope.fromJson(raw['scope']);
    final next = _date(raw['nextAt']);
    if (scope == null || next == null) return null;
    final item = FollowRefreshJob(
      id: raw['id'] as String,
      revision: raw['revision'] as int,
      name: raw['name'] as String,
      scope: scope,
      mode: raw['mode'] as String,
      enabled: raw['enabled'] as bool,
      nextAt: next,
      intervalMinutes: raw['interval'] as int,
      countdownSeconds: raw['countdown'] as int,
      state: raw['state'] as String,
      owner: raw['owner'] as String,
      claimToken: raw['token'] as String,
      leaseUntil: _date(raw['lease']),
      lastResult: raw['lastResult'] as String,
      lastAt: _date(raw['lastAt']),
      lastAttempted: raw['attempted'] as int,
      lastFailed: raw['failed'] as int,
      lastCountsKnown: (raw['countsKnown'] as bool?) ?? !{'missed', 'interrupted'}.contains(raw['lastResult']),
    );
    return item.valid ? item : null;
  }
}

/// A read snapshot that never silently deletes malformed metadata.
final class FollowRefreshSnapshot {
  /// Creates an immutable state view.
  new(Iterable<FollowRefreshView> views, Iterable<FollowRefreshJob> jobs, this.unreadable, this.signature)
    : views = List.unmodifiable(views),
      jobs = List.unmodifiable(jobs);

  /// Saved classifications.
  final List<FollowRefreshView> views;

  /// Saved refresh plans.
  final List<FollowRefreshJob> jobs;

  /// Retained malformed/future-version row count, surfaced to management UI.
  final int unreadable;

  /// Exact own-namespace state for suppressing unrelated metadata notifications.
  final String signature;
}

/// One version/token/lease identity used for waiting and completion.
final class FollowRefreshClaim {
  /// Creates a ticket from the atomically claimed task.
  const new(this.job);

  /// Immutable claimed occurrence.
  final FollowRefreshJob job;
}

/// One fixed completion, optionally continuing an interval after this attempt.
final class FollowRefreshCompletion {
  /// Creates a non-sensitive result record.
  const new({required this.result, this.attempted = 0, this.failed = 0, this.repeat = true, this.countsKnown = true});

  /// completed, failed, skipped, missed, or interrupted.
  final String result;

  /// Number of requested identities actually attempted.
  final int attempted;

  /// Number of failed identities.
  final int failed;

  /// False pauses an invalid selector rather than repeatedly broadening/retrying it.
  final bool repeat;

  /// Interrupted/abandoned work must not display old or invented zero counts.
  final bool countsKnown;
}

/// Independent local refresh metadata. It does not touch room-open rules/leases.
final class FollowRefreshStore {
  /// Shares the existing transactional database, requiring no schema upgrade.
  new(this._db);
  final StoreDatabase _db;
  static const String _prefix = 'favoriteRefresh.v1.';

  /// Upper bounds for explicit user-managed entries, not target matches.
  static const int maxEntries = 1000;

  /// Bound for one local serialized record.
  static const int maxRecordBytes = 4 * 1024 * 1024;

  /// Configurations leave room for bounded live claim/result metadata.
  static const int maxConfigurationBytes = 8 * 1024 * 1024;

  /// Oversized/corrupt external metadata never materializes an unbounded namespace.
  static const int maxNamespaceBytes = 16 * 1024 * 1024;

  /// Current-owner lease duration; expiry never auto-retries an occurrence.
  static const Duration leaseDuration = Duration(minutes: 2);

  /// A non-secret stable configuration/owner identity.
  static String newId() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<T> _write<T>(Future<T> Function() update) async {
    // BEGIN IMMEDIATE serializes independent native connections. A loser may
    // receive BUSY before admission: retry only that typed transient error,
    // bounded, and re-read the whole mutation in its fresh transaction.
    for (var attempt = 0; ; attempt++) {
      try {
        return await _db.write({StoreTables.meta}, update);
      } on Object catch (error) {
        var cause = error;
        for (var depth = 0; depth < 4 && cause is DriftRemoteException; depth++) {
          final next = cause.remoteCause;
          if (identical(next, cause)) break;
          cause = next;
        }
        if (cause is! SqliteException || cause.resultCode != 5 || attempt >= 3) rethrow;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  String _key(String kind, String id) => '$_prefix$kind.$id';
  String get _viewGenerationKey => '${_prefix}viewGeneration';
  Future<void> _put(String kind, String id, Map<String, Object?> value) async {
    final text = jsonEncode(value);
    if (utf8.encode(text).length > maxRecordBytes) {
      throw const FollowRefreshStoreException('favorite_refresh_too_large');
    }
    await _db.run('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [_key(kind, id), text]);
  }

  Future<FollowRefreshSnapshot> _read() async {
    final size = (await _db.rows(
      'SELECT COUNT(*) AS n, COALESCE(SUM(length(CAST(value AS BLOB))),0) AS bytes '
      'FROM meta WHERE substr(key,1,length(?))=?',
      [_prefix, _prefix],
    )).single;
    final bytes = size.read<int>('bytes');
    if (bytes > maxNamespaceBytes) {
      return FollowRefreshSnapshot(const [], const [], size.read<int>('n'), 'oversize:$bytes');
    }

    final rows = await _db.rows('SELECT key,value FROM meta WHERE substr(key,1,length(?))=? ORDER BY key', [
      _prefix,
      _prefix,
    ]);
    final views = <FollowRefreshView>[];
    final jobs = <FollowRefreshJob>[];
    final signature = <Object>[];
    var unreadable = 0;
    for (final row in rows) {
      final key = row.read<String>('key');
      final value = row.read<String>('value');
      signature.add([key, value]);
      if (value.length > maxRecordBytes || utf8.encode(value).length > maxRecordBytes) {
        unreadable++;
        continue;
      }
      Object? decoded;
      try {
        decoded = jsonDecode(value);
      } on FormatException {
        unreadable++;
        continue;
      }
      if (key == _viewGenerationKey) {
        if (decoded is! int || decoded < 0 || decoded > 0x1fffffffffffff) unreadable++;
        continue;
      }
      if (key.startsWith('${_prefix}view.')) {
        final view = FollowRefreshView.fromJson(decoded);
        if (view != null && key == _key('view', view.id)) {
          views.add(view);
        } else {
          unreadable++;
        }
      } else if (key.startsWith('${_prefix}job.')) {
        final job = FollowRefreshJob.fromJson(decoded);
        if (job != null && key == _key('job', job.id)) {
          jobs.add(job);
        } else {
          unreadable++;
        }
      } else {
        unreadable++;
      }
    }
    views.sort((a, b) => a.position != b.position ? a.position.compareTo(b.position) : a.id.compareTo(b.id));
    jobs.sort((a, b) => a.nextAt != b.nextAt ? a.nextAt.compareTo(b.nextAt) : a.id.compareTo(b.id));
    return FollowRefreshSnapshot(views, jobs, unreadable, jsonEncode(signature));
  }

  /// Reads fresh database state, not a cached JSON read/modify/write snapshot.
  Future<FollowRefreshSnapshot> read() => _read();

  /// Watches only meaningful changes to this store's own namespace.
  Stream<FollowRefreshSnapshot> watch() =>
      _db.watch({StoreTables.meta}, _read).distinct((a, b) => a.signature == b.signature);

  Future<int> _viewRevision(FollowRefreshSnapshot state, {bool advance = true}) async {
    final rows = await _db.rows('SELECT value FROM meta WHERE key=?', [_viewGenerationKey]);
    var generation = 0;
    if (rows.isNotEmpty) {
      final Object? value;
      try {
        value = jsonDecode(rows.single.read<String>('value'));
      } on FormatException {
        throw const FollowRefreshStoreException('favorite_view_unavailable');
      }
      if (value is! int || value < 0 || value > 0x1fffffffffffff) {
        throw const FollowRefreshStoreException('favorite_view_unavailable');
      }
      generation = value;
    }
    // Existing definitions/references seed databases written before the counter existed.
    for (final view in state.views) {
      generation = max(generation, view.revision);
    }
    for (final job in state.jobs) {
      if (job.scope.kind == 'view') generation = max(generation, job.scope.viewRevision);
    }
    if (advance) generation++;
    if (generation > 0x1fffffffffffff) throw const FollowRefreshStoreException('favorite_refresh_too_large');
    await _db.run('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [_viewGenerationKey, jsonEncode(generation)]);
    return generation;
  }

  Future<void> _budget(String kind, String id, Map<String, Object?> value) async {
    final existing = (await _db.rows(
      'SELECT COALESCE(SUM(length(CAST(value AS BLOB))),0) AS bytes FROM meta '
      'WHERE substr(key,1,length(?))=? AND key<>?',
      [_prefix, _prefix, _key(kind, id)],
    )).single.read<int>('bytes');
    if (existing + utf8.encode(jsonEncode(value)).length > maxConfigurationBytes) {
      throw const FollowRefreshStoreException('favorite_refresh_too_large');
    }
  }

  /// Saves a classification and increments its exact reference generation.
  Future<FollowRefreshView> saveView(FollowRefreshView view) => _write(() async {
    if (!view.valid) throw const FollowRefreshStoreException('favorite_view_invalid');
    final state = await _read();
    final old = state.views.where((v) => v.id == view.id).firstOrNull;
    final exists = (await _db.rows('SELECT 1 FROM meta WHERE key=?', [_key('view', view.id)])).isNotEmpty;
    if ((view.revision == 0 && exists) || (view.revision > 0 && (old == null || old.revision != view.revision))) {
      throw const FollowRefreshStoreException('favorite_view_unavailable');
    }
    if (old == null && state.views.length >= maxEntries) {
      throw const FollowRefreshStoreException('favorite_refresh_too_large');
    }
    if (state.views.any((v) => v.id != view.id && v.name.trim().toLowerCase() == view.name.trim().toLowerCase())) {
      throw const FollowRefreshStoreException('favorite_view_duplicate');
    }
    final saved = view.copyWith(revision: await _viewRevision(state), position: old?.position ?? state.views.length);
    await _budget('view', saved.id, saved.toJson());
    await _put('view', saved.id, saved.toJson());
    return saved;
  });

  /// Removing a view leaves referencing jobs visible; dispatch will fail closed.
  Future<void> removeView(String id) => _write(() async {
    await _viewRevision(await _read(), advance: false);
    await _db.run('DELETE FROM meta WHERE key=?', [_key('view', id)]);
  });

  /// Saves a complete explicit task; edits revoke any previous occurrence.
  Future<FollowRefreshJob> saveJob(FollowRefreshJob job, {DateTime? now}) => _write(() async {
    final at = (now ?? DateTime.now()).toUtc();
    if (!job.valid || job.enabled && !job.nextAt.isAfter(at)) {
      throw const FollowRefreshStoreException('favorite_refresh_invalid_job');
    }
    final state = await _read();
    final old = state.jobs.where((v) => v.id == job.id).firstOrNull;
    final exists = (await _db.rows('SELECT 1 FROM meta WHERE key=?', [_key('job', job.id)])).isNotEmpty;
    if ((job.revision == 0 && exists) || (job.revision > 0 && (old == null || old.revision != job.revision))) {
      throw const FollowRefreshStoreException('favorite_refresh_job_changed');
    }
    if (old == null && state.jobs.length >= maxEntries) {
      throw const FollowRefreshStoreException('favorite_refresh_too_large');
    }
    final saved = job.copyWith(
      revision: (old?.revision ?? 0) + 1,
      state: job.enabled ? 'scheduled' : 'paused',
      clearClaim: true,
    );
    await _budget('job', saved.id, saved.toJson());
    await _put('job', saved.id, saved.toJson());
    return saved;
  });

  /// Explicit resume restarts a countdown/interval, never a missed absolute time.
  Future<bool> setEnabled(String id, bool enabled, {DateTime? now}) => _write(() async {
    final at = (now ?? DateTime.now()).toUtc();
    final state = await _read();
    final old = state.jobs.where((v) => v.id == id).firstOrNull;
    if (old == null) return false;
    var next = old.nextAt;
    if (enabled) {
      if (old.mode == 'interval') {
        next = at.add(Duration(minutes: old.intervalMinutes));
      } else if (old.mode == 'countdown') {
        next = at.add(Duration(seconds: old.countdownSeconds));
      } else if (!next.isAfter(at)) {
        return false;
      }
    }
    final saved = old.copyWith(
      revision: old.revision + 1,
      enabled: enabled,
      nextAt: next,
      state: enabled ? 'scheduled' : 'paused',
      clearClaim: true,
    );
    await _put('job', id, saved.toJson());
    return true;
  });

  /// Removal invalidates tickets immediately and never mutates follows.
  Future<void> removeJob(String id) => _write(() => _db.run('DELETE FROM meta WHERE key=?', [_key('job', id)]));

  /// Claims all currently due occurrences in one BEGIN IMMEDIATE transaction.
  Future<List<FollowRefreshClaim>> claimDue(DateTime now, String owner) => _write(() async {
    if (!_id(owner)) throw const FollowRefreshStoreException('favorite_refresh_invalid_job');
    final at = now.toUtc();
    final state = await _read();
    final claimed = <FollowRefreshClaim>[];
    for (final job in state.jobs) {
      if (!job.enabled || job.state != 'scheduled' || job.nextAt.isAfter(at)) continue;
      final item = job.copyWith(state: 'waiting', owner: owner, claimToken: newId(), leaseUntil: at.add(leaseDuration));
      await _put('job', item.id, item.toJson());
      claimed.add(FollowRefreshClaim(item));
    }
    return claimed;
  });
  bool _matches(FollowRefreshJob? current, FollowRefreshClaim claim, DateTime now) =>
      current != null &&
      current.enabled &&
      {'waiting', 'running'}.contains(current.state) &&
      current.revision == claim.job.revision &&
      current.claimToken == claim.job.claimToken &&
      current.owner == claim.job.owner &&
      current.leaseUntil?.isAfter(now) == true;

  /// Fresh token/generation/lease check before any network dispatch.
  Future<bool> isCurrent(FollowRefreshClaim claim, DateTime now) async {
    final state = await _read();
    return _matches(state.jobs.where((v) => v.id == claim.job.id).firstOrNull, claim, now.toUtc());
  }

  /// Renews admitted waiting/running occurrences; expired/cancelled owners stay revoked.
  Future<List<FollowRefreshClaim>> renew(List<FollowRefreshClaim> claims, DateTime now, {bool running = false}) =>
      _write(() async {
        final at = now.toUtc();
        final state = await _read();
        final byId = {for (final job in state.jobs) job.id: job};
        final valid = <FollowRefreshClaim>[];
        for (final claim in claims) {
          final current = byId[claim.job.id];
          if (!_matches(current, claim, at)) continue;
          final next = current!.copyWith(state: running ? 'running' : current.state, leaseUntil: at.add(leaseDuration));
          await _put('job', next.id, next.toJson());
          valid.add(FollowRefreshClaim(next));
        }
        return valid;
      });

  /// Completes only the still-current occurrence; late callbacks cannot clear a new task.
  Future<int> complete(Map<FollowRefreshClaim, FollowRefreshCompletion> results, DateTime now) => _write(() async {
    final at = now.toUtc();
    final state = await _read();
    final byId = {for (final job in state.jobs) job.id: job};
    var count = 0;
    for (final entry in results.entries) {
      final current = byId[entry.key.job.id];
      if (!_matches(current, entry.key, at)) continue;
      final result = entry.value;
      if (!{'completed', 'failed', 'skipped', 'missed', 'interrupted'}.contains(result.result)) {
        throw const FollowRefreshStoreException('favorite_refresh_invalid_job');
      }
      final repeat = current!.mode == 'interval' && result.repeat;
      final next = current.copyWith(
        enabled: repeat,
        state: repeat ? 'scheduled' : (result.result == 'interrupted' ? 'paused' : result.result),
        nextAt: repeat ? at.add(Duration(minutes: current.intervalMinutes)) : current.nextAt,
        clearClaim: true,
        lastResult: result.result,
        lastAt: at,
        lastFailed: result.countsKnown && result.result != 'interrupted' ? max(0, result.failed) : 0,
        lastAttempted: result.countsKnown && result.result != 'interrupted' ? max(0, result.attempted) : 0,
        lastCountsKnown: result.countsKnown && result.result != 'interrupted',
      );
      await _put('job', next.id, next.toJson());
      count++;
    }
    return count;
  });

  /// Recovers only abandoned leases; an ordinary due scheduled task stays eligible.
  Future<void> recoverExpired(DateTime now) => _write(() async {
    final at = now.toUtc();
    final state = await _read();
    for (final job in state.jobs) {
      if (!job.enabled || !{'waiting', 'running'}.contains(job.state) || job.leaseUntil?.isAfter(at) == true) continue;
      await _put(
        'job',
        job.id,
        job
            .copyWith(
              revision: job.revision + 1,
              enabled: false,
              state: 'failed',
              clearClaim: true,
              lastResult: 'interrupted',
              lastAt: at,
              lastAttempted: 0,
              lastFailed: 0,
              lastCountsKnown: false,
            )
            .toJson(),
      );
    }
  });

  /// Re-entry skips missed intervals and visibly pauses missed one-shots; no burst replay.
  Future<void> reconcileVisible(DateTime now) => _write(() async {
    final at = now.toUtc();
    final state = await _read();
    for (final job in state.jobs) {
      if (!job.enabled) continue;
      if ({'waiting', 'running'}.contains(job.state)) {
        if (job.leaseUntil?.isAfter(at) == true) continue;
        await _put(
          'job',
          job.id,
          job
              .copyWith(
                revision: job.revision + 1,
                enabled: false,
                state: 'failed',
                clearClaim: true,
                lastResult: 'interrupted',
                lastAt: at,
                lastAttempted: 0,
                lastFailed: 0,
                lastCountsKnown: false,
              )
              .toJson(),
        );
      } else if (job.state == 'scheduled' && job.nextAt.isBefore(at)) {
        final repeat = job.mode == 'interval';
        await _put(
          'job',
          job.id,
          job
              .copyWith(
                enabled: repeat,
                state: repeat ? 'scheduled' : 'missed',
                nextAt: repeat ? at.add(Duration(minutes: job.intervalMinutes)) : job.nextAt,
                lastResult: 'missed',
                lastAt: at,
                lastAttempted: 0,
                lastFailed: 0,
                lastCountsKnown: true,
                clearClaim: true,
              )
              .toJson(),
        );
      }
    }
  });
}
