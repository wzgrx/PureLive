import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/favorite/favorite_refresh_scope.dart';

/// A lazy controller boundary; constructing the scheduler does not start a
/// follows controller or its legacy startup/full-refresh policy.
typedef ScheduledFollowRefresh = Future<FollowRefreshOutcome> Function(
  Iterable<LiveRoom> rooms, {
  bool Function()? cancelled,
  Future<void>? whenCancelled,
  bool Function(String identity)? admit,
  Future<bool> Function()? canStart,
});

/// Local, visible-only plan dispatch over one deadline timer and the existing
/// bounded metadata queue. Waiting is not completion; results are persisted
/// without replaying network work when a completion write fails.
final class FavoriteRefreshScheduleManager {
  /// Creates an idle owner. The production `refresh` adapter should retain
  /// automatic cooldowns; explicit manual actions remain independent.
  new({required this._store, required this._refresh, DateTime Function()? now, String? owner})
    : _now = now ?? DateTime.now,
      _owner = owner ?? FollowRefreshStore.newId();

  final LiveStore _store;
  final ScheduledFollowRefresh _refresh;
  final DateTime Function() _now;
  final String _owner;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  final Map<String, FollowRefreshClaim> _pending = {};
  final Map<String, Set<String>> _members = {};
  final Map<String, ({FollowRefreshClaim claim, FollowRefreshCompletion result})> _results = {};
  FollowRefreshSnapshot? _snapshot;
  Map<String, FollowRefreshJob> _jobsById = const {};
  Set<String> _followKeys = const {};
  Set<String> _tagKeys = const {};
  Timer? _timer;
  Completer<void>? _batchCancel;
  DateTime? _nextRenew;
  DateTime? _retryAt;
  DateTime? _lastTick;
  bool _started = false;
  bool _visible = false;
  bool _disposed = false;
  bool _ticking = false;
  bool _again = false;
  bool _dispatching = false;
  bool _reconcile = true;
  int _visibilityEpoch = 0;
  String? _lastError;

  DateTime get _utcNow => _now().toUtc();

  /// Begins observing only this namespace and meaningful follow/tag identities.
  void start() {
    if (_disposed || _started) return;
    _started = true;
    _subscriptions
      ..add(_store.followRefresh.watch().listen((_) => _requestTick(), onError: _error))
      ..add(
        _store.follows.watchAll().listen((rows) {
          final keys = rows.map((room) => room.identityKey).toSet();
          if (setEquals(keys, _followKeys)) return;
          _followKeys = keys;
          if (_pending.isNotEmpty) _requestTick();
        }, onError: _error),
      )
      ..add(
        _store.tags.watchAll().listen((rows) {
          final keys = rows.map((tag) => tag.id).toSet();
          if (setEquals(keys, _tagKeys)) return;
          _tagKeys = keys;
          if (_pending.isNotEmpty) _requestTick();
        }, onError: _error),
      );
    _requestTick();
  }

  /// Visible desktop windows may be inactive; hidden/paused/detached apps do not
  /// wake or dispatch plans. Re-entry reconciles missed deadlines once.
  void setLifecycleState(AppLifecycleState? state) =>
      setVisible(state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive);

  /// Connects an existing host visibility signal, also allowing a wall-clock
  /// recheck without manufacturing a background transition.
  void setVisible(bool value) {
    if (_disposed) return;
    if (_visible != value) {
      _visible = value;
      _visibilityEpoch++;
      _reconcile = value;
      if (!value) {
        _timer?.cancel();
        _timer = null;
        _cancelBatch();
        return;
      }
    }
    if (value) _requestTick();
  }

  void _error(Object error, [StackTrace? stack]) {
    final type = '${error.runtimeType}';
    if (_lastError == type) return;
    _lastError = type;
    log('Follow refresh plan operation failed: $type', name: 'FollowRefreshPlans');
  }

  void _cancelBatch() {
    final signal = _batchCancel;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  void _requestTick() {
    if (!_started || !_visible || _disposed) return;
    if (_ticking) {
      _again = true;
      return;
    }
    unawaited(_tick());
  }

  bool _same(FollowRefreshClaim a, FollowRefreshClaim b) =>
      a.job.id == b.job.id &&
      a.job.revision == b.job.revision &&
      a.job.owner == b.job.owner &&
      a.job.claimToken == b.job.claimToken;

  void _setSnapshot(FollowRefreshSnapshot value) {
    _snapshot = value;
    _jobsById = {for (final job in value.jobs) job.id: job};
  }

  bool _current(FollowRefreshClaim claim, DateTime at) {
    final row = _jobsById[claim.job.id];
    if (row == null ||
        !row.enabled ||
        !{'waiting', 'running'}.contains(row.state) ||
        row.revision != claim.job.revision ||
        row.owner != claim.job.owner ||
        row.claimToken != claim.job.claimToken) {
      return false;
    }
    // A concurrent local renewal can finish after the snapshot read began.
    final saved = row.leaseUntil;
    final held = claim.job.leaseUntil;
    final until = saved == null || held != null && held.isAfter(saved) ? held : saved;
    return until?.isAfter(at) == true;
  }

  void _forget(String id) {
    _pending.remove(id);
    _members.remove(id);
    _results.remove(id);
  }

  void _queueResult(FollowRefreshClaim claim, FollowRefreshCompletion result) {
    final held = _pending[claim.job.id];
    if (held == null || !_same(held, claim) || _results.containsKey(claim.job.id)) return;
    _results[claim.job.id] = (claim: claim, result: result);
  }

  Future<void> _persistResults() async {
    if (_results.isEmpty) return;
    final copied = Map.of(_results);
    await _store.followRefresh.complete({for (final item in copied.values) item.claim: item.result}, _utcNow);
    for (final entry in copied.entries) {
      if (_results[entry.key] != entry.value) continue;
      final held = _pending[entry.key];
      if (held != null && _same(held, entry.value.claim)) _forget(entry.key);
    }
  }

  bool _epochActive(int epoch) => !_disposed && _visible && epoch == _visibilityEpoch;

  void _abandon(Iterable<FollowRefreshClaim> claims, {bool accepted = false}) {
    for (final claim in claims) {
      _queueResult(claim, FollowRefreshCompletion(result: accepted ? 'interrupted' : 'missed', countsKnown: false));
    }
  }

  Future<void> _tick() async {
    _ticking = true;
    final epoch = _visibilityEpoch;
    var entryRequested = false;
    var entryChecked = false;
    try {
      final at = _utcNow;
      if (_retryAt != null && !_retryAt!.isAfter(at)) _retryAt = null;
      final previous = _lastTick;
      entryRequested = _reconcile || previous != null && at.difference(previous) > const Duration(minutes: 2);
      // Consume before the first read, not after an awaited writer transaction.
      if (entryRequested) _reconcile = false;
      _lastTick = at;
      _setSnapshot(await _store.followRefresh.read());
      if (!_epochActive(epoch)) return;
      if (entryRequested) {
        final needsEntryWrite = _snapshot!.jobs.any(
          (job) =>
              job.enabled &&
              (job.state == 'scheduled' && job.nextAt.isBefore(at) ||
                  {'waiting', 'running'}.contains(job.state) && job.leaseUntil?.isAfter(at) != true),
        );
        if (needsEntryWrite) {
          await _store.followRefresh.reconcileVisible(at);
          if (!_epochActive(epoch)) return;
          _setSnapshot(await _store.followRefresh.read());
          if (!_epochActive(epoch)) return;
        }
        entryChecked = true;
      }
      if (_snapshot!.jobs.any(
        (job) => job.enabled && {'waiting', 'running'}.contains(job.state) && job.leaseUntil?.isAfter(at) != true,
      )) {
        await _store.followRefresh.recoverExpired(at);
        if (!_epochActive(epoch)) return;
        _setSnapshot(await _store.followRefresh.read());
        if (!_epochActive(epoch)) return;
      }
      if (_pending.isNotEmpty) {
        _tagKeys = (await _store.tags.all()).map((tag) => tag.id).toSet();
        if (!_epochActive(epoch)) return;
        for (final entry in _pending.entries.toList()) {
          if (!_current(entry.value, _utcNow)) {
            _forget(entry.key);
          } else if (!followRefreshReferencesValid(entry.value.job.scope, _snapshot!.views, _tagKeys)) {
            _queueResult(
              entry.value,
              const FollowRefreshCompletion(result: 'skipped', repeat: false, countsKnown: false),
            );
          }
        }
        if (_nextRenew == null || !_nextRenew!.isAfter(_utcNow)) {
          _acceptRenewed(await _store.followRefresh.renew(_pending.values.toList(), _utcNow));
          if (!_epochActive(epoch)) return;
          _nextRenew = _utcNow.add(const Duration(seconds: 30));
        }
      }
      if (_dispatching && !_pending.values.any((claim) => !_results.containsKey(claim.job.id))) _cancelBatch();
      final hadResults = _results.isNotEmpty;
      await _persistResults();
      if (_pending.isEmpty) _nextRenew = null;
      if (!_epochActive(epoch)) return;
      if (hadResults) {
        _setSnapshot(await _store.followRefresh.read());
        if (!_epochActive(epoch)) return;
      }
      if (!_dispatching) {
        final now = _utcNow;
        final hasDue = _snapshot!.jobs.any(
          (job) => job.enabled && job.state == 'scheduled' && !job.nextAt.isAfter(now),
        );
        if (hasDue) {
          final acquired = await _store.followRefresh.claimDue(now, _owner);
          for (final claim in acquired) {
            _pending[claim.job.id] = claim;
          }
          if (!_epochActive(epoch)) {
            _abandon(acquired);
            return;
          }
          _setSnapshot(await _store.followRefresh.read());
          if (!_epochActive(epoch)) {
            _abandon(_pending.values.toList());
            return;
          }
        }
        if (_pending.isNotEmpty && (_retryAt == null || !_retryAt!.isAfter(_utcNow))) {
          _nextRenew ??= _utcNow.add(const Duration(seconds: 30));
          _dispatching = true;
          final signal = _batchCancel = Completer<void>();
          unawaited(_dispatch(epoch, signal));
        }
      }
      if (_dispatching && _pending.isEmpty) _cancelBatch();
      _lastError = null;
    } on Object catch (error) {
      if (entryRequested && !entryChecked && epoch == _visibilityEpoch) _reconcile = true;
      _error(error);
      _retryAt = _utcNow.add(const Duration(seconds: 1));
    } finally {
      _ticking = false;
      if (_again && _visible && !_disposed) {
        _again = false;
        _requestTick();
      } else {
        _arm();
      }
    }
  }

  void _acceptRenewed(List<FollowRefreshClaim> renewed) {
    final byId = {for (final claim in renewed) claim.job.id: claim};
    for (final entry in _pending.entries.toList()) {
      final fresh = byId[entry.key];
      if (fresh == null || !_same(fresh, entry.value)) {
        _forget(entry.key);
      } else {
        _pending[entry.key] = fresh;
      }
    }
  }

  Map<String, LiveRoom> _resolve(FollowRefreshContext context) {
    _followKeys = context.follows.map((room) => room.identityKey).toSet();
    _tagKeys = context.tags.map((tag) => tag.id).toSet();
    final union = <String, LiveRoom>{};
    final cache = <String, List<LiveRoom>?>{};
    final memberCache = <String, Set<String>>{};
    for (final claim in _pending.values.toList()) {
      if (_results.containsKey(claim.job.id)) continue;
      if (!_current(claim, _utcNow)) {
        _forget(claim.job.id);
        continue;
      }
      final key = jsonEncode(claim.job.scope.toJson());
      final rows = cache.containsKey(key)
          ? cache[key]
          : cache[key] = resolveFollowRefreshContext(context, claim.job.scope);
      if (rows == null || rows.isEmpty) {
        _queueResult(
          claim,
          FollowRefreshCompletion(result: 'skipped', repeat: rows != null, countsKnown: rows != null),
        );
        _members.remove(claim.job.id);
        continue;
      }
      final keys = memberCache.putIfAbsent(key, () => rows.map((room) => room.identityKey).toSet());
      _members[claim.job.id] = keys;
      for (final room in rows) {
        union[room.identityKey] = room;
      }
    }
    return union;
  }

  bool _admit(String key) =>
      _visible &&
      !_disposed &&
      _followKeys.contains(key) &&
      _pending.values.any(
        (claim) =>
            !_results.containsKey(claim.job.id) &&
            _current(claim, _utcNow) &&
            (_members[claim.job.id]?.contains(key) ?? false),
      );

  Future<void> _dispatch(int epoch, Completer<void> signal) async {
    final initial = _pending.values.toList();
    var accepted = false;
    var replan = false;
    try {
      _setSnapshot(await _store.followRefresh.read());
      final rooms = _resolve(await loadFollowRefreshContext(_store));
      if (rooms.isEmpty) return;
      if (_disposed || !_visible || epoch != _visibilityEpoch) {
        for (final claim in initial) {
          _queueResult(claim, const FollowRefreshCompletion(result: 'missed', countsKnown: false));
        }
        return;
      }
      final keys = rooms.keys.toSet();
      final outcome = await _refresh(
        rooms.values,
        cancelled: () =>
            _disposed ||
            !_visible ||
            epoch != _visibilityEpoch ||
            !_pending.values.any((claim) => !_results.containsKey(claim.job.id)),
        whenCancelled: signal.future,
        admit: _admit,
        canStart: () async {
          if (_disposed || !_visible || epoch != _visibilityEpoch) return false;
          _setSnapshot(await _store.followRefresh.read());
          final fresh = _resolve(await loadFollowRefreshContext(_store));
          if (fresh.keys.any((key) => !keys.contains(key))) {
            replan = true;
            return false;
          }
          if (fresh.isEmpty) return false;
          _acceptRenewed(await _store.followRefresh.renew(_pending.values.toList(), _utcNow, running: true));
          _nextRenew = _utcNow.add(const Duration(seconds: 30));
          accepted = _pending.values.any((claim) => !_results.containsKey(claim.job.id));
          return accepted && _visible && !_disposed && epoch == _visibilityEpoch;
        },
      );
      if (outcome.busy || replan) {
        if (!_epochActive(epoch)) {
          _abandon(initial, accepted: accepted);
        } else {
          _retryAt = _utcNow.add(const Duration(seconds: 1));
        }
        return;
      }
      final counts = Map<Set<String>, ({int attempted, int failed})>.identity();
      for (final original in initial) {
        final claim = _pending[original.job.id];
        if (claim == null || !_same(claim, original) || _results.containsKey(claim.job.id)) continue;
        final wanted = _members[claim.job.id] ?? const <String>{};
        final count = counts.putIfAbsent(
          wanted,
          () => (
            attempted: outcome.attemptedKeys.intersection(wanted).length,
            failed: outcome.failedKeys.intersection(wanted).length,
          ),
        );
        if (outcome.cancelled || !_visible || epoch != _visibilityEpoch) {
          _queueResult(claim, FollowRefreshCompletion(result: accepted ? 'interrupted' : 'missed', countsKnown: false));
        } else if (!outcome.persisted) {
          _queueResult(claim, const FollowRefreshCompletion(result: 'failed', countsKnown: false));
        } else {
          _queueResult(
            claim,
            FollowRefreshCompletion(
              result: count.attempted == 0
                  ? 'skipped'
                  : count.failed == 0
                  ? 'completed'
                  : 'failed',
              attempted: count.attempted,
              failed: count.failed,
            ),
          );
        }
      }
    } on Object catch (error) {
      _error(error);
      for (final claim in initial) {
        _queueResult(claim, const FollowRefreshCompletion(result: 'failed', countsKnown: false));
      }
    } finally {
      _dispatching = false;
      if (identical(_batchCancel, signal)) _batchCancel = null;
      _requestTick();
    }
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    if (!_started || !_visible || _disposed || _ticking) return;
    final at = _utcNow;
    DateTime? next;
    void choose(DateTime? value) {
      if (value != null && (next == null || value.isBefore(next!))) next = value;
    }

    if (_pending.isNotEmpty) choose(_nextRenew ?? at.add(const Duration(seconds: 1)));
    if (_results.isNotEmpty || !_dispatching && _pending.isNotEmpty) {
      choose(_retryAt ?? at.add(const Duration(seconds: 1)));
    }
    if (!_dispatching && _pending.isEmpty) {
      for (final job in _snapshot?.jobs ?? const <FollowRefreshJob>[]) {
        if (!job.enabled) continue;
        if (job.state == 'scheduled') choose(job.nextAt);
        if ({'waiting', 'running'}.contains(job.state)) choose(job.leaseUntil);
      }
    }
    if (next == null && _retryAt != null) choose(_retryAt);
    if (next == null) return;
    var wait = next!.difference(at);
    if (wait < const Duration(seconds: 1)) wait = const Duration(seconds: 1);
    if (wait > const Duration(minutes: 1)) wait = const Duration(minutes: 1);
    _timer = Timer(wait, () {
      _timer = null;
      _requestTick();
    });
  }

  /// Cancels this owner's timers/waits without disposing the shared controller.
  /// Unfinished claims retain their durable lease; expired recovery records
  /// an unknown interrupted result rather than replaying network work.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _cancelBatch();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel().catchError(_error));
    }
    _subscriptions.clear();
  }
}
