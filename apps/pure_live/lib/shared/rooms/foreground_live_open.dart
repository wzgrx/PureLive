import 'dart:async';
import 'dart:developer';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/rooms/foreground_room_open.dart';

/// Consumes fresh, transactionally deduplicated observations in this window.
/// It performs no network polling and never wakes a background process.
final class ForegroundLiveOpen {
  /// Uses the same navigation barrier as daily/countdown appointments.
  new({
    required this.store,
    required this.foreground,
    required this.canOpen,
    required this.openRoom,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Owns the durable receipt; observation and rule backups remain independent.
  final LiveStore store;

  /// Current window's OS foreground state.
  final bool Function() foreground;

  /// No modal editor may be interrupted.
  final bool Function() canOpen;

  /// Completes once the shared room opener applies navigation.
  final Future<void> Function(LiveRoom room, Future<bool> Function() stillExpected) openRoom;
  final DateTime Function() _now;
  StreamSubscription<void>? _changes;
  StreamSubscription<List<RoomLiveOpenRule>>? _rules;
  StreamSubscription<Setting<Object>>? _settings;
  bool _armed = false;
  int _policyEpoch = 0;
  bool _running = false;
  bool _again = false;
  bool _disposed = false;
  Timer? _retry;
  bool _waitingForBoundary = false;
  Future<void>? _work;
  void _cancelRetry() {
    _retry?.cancel();
    _retry = null;
    _waitingForBoundary = false;
  }

  void _receiptChanged() {
    if (!_eligible) return;
    if (_retry != null) {
      if (!_waitingForBoundary) return;
      // A release in another window can make the durable boundary obsolete.
      _cancelRetry();
    }
    // Collect a short burst so request completion order does not set priority.
    _retry = Timer(const Duration(seconds: 1), () {
      _retry = null;
      _waitingForBoundary = false;
      conditionsChanged();
    });
  }

  RoomLiveOpenPolicy get _policy => RoomLiveOpenPolicy.fromJson(store.settings.get(Settings.roomLiveOpenPolicy));

  void _waitUntil(DateTime at) {
    _cancelRetry();
    if (_disposed) return;
    _waitingForBoundary = true;
    final delay = at.difference(_now());
    _retry = Timer(delay < const Duration(seconds: 1) ? const Duration(seconds: 1) : delay, () {
      _retry = null;
      _waitingForBoundary = false;
      conditionsChanged();
    });
  }

  /// Starts observing receipts, without deriving live events from stored cards.
  void start() {
    if (_disposed || _changes != null) return;
    _changes = store.roomLiveOpen.changes.listen((_) => _receiptChanged(), onError: _error);
    _rules = store.roomLiveOpen.watch().listen((rules) {
      _armed = rules.any((rule) => rule.enabled);
      _policyEpoch++;
      _cancelRetry();
      if (_armed) _receiptChanged();
    }, onError: _error);
    _settings = store.settings.changes.listen((key) {
      if (key == Settings.roomLiveOpenPolicy) {
        _policyEpoch++;
        _cancelRetry();
        _receiptChanged();
      }
    });
  }

  bool get _eligible => !_disposed && _armed && foreground() && canOpen();

  /// Called after foreground, top-page and popup changes.
  void conditionsChanged() {
    if (_disposed) return;
    if (_running) {
      _again = true;
      return;
    }
    unawaited(_work = _drain());
  }

  Future<void> _drain() async {
    if (!_eligible || _running) return;
    _running = true;
    try {
      do {
        _again = false;
        while (_eligible) {
          final policy = _policy;
          final epoch = _policyEpoch;
          final claim = await store.roomLiveOpen.claimPending(_now(), policy: policy);
          if (claim == null) {
            final next = await store.roomLiveOpen.nextDispatchAt(_now(), policy);
            if (next != null) _waitUntil(next);
            break;
          }
          if (epoch != _policyEpoch) {
            await store.roomLiveOpen.finish(claim, deferred: true);
            continue;
          }
          if (!_eligible) {
            await store.roomLiveOpen.finish(claim, deferred: true);
            break;
          }
          try {
            await openRoom(
              claim.room,
              () async => !_disposed && epoch == _policyEpoch && await store.roomLiveOpen.isCurrentClaim(claim, _now()),
            );
            await store.roomLiveOpen.finish(claim, finishedAt: _now());
          } on RoomOpenDeferred {
            _cancelRetry();
            if (!_disposed) {
              _retry = Timer(const Duration(seconds: 1), () {
                _retry = null;
                conditionsChanged();
              });
            }
            await store.roomLiveOpen.finish(claim, deferred: true);
            return;
          } on Object catch (error, stack) {
            await store.roomLiveOpen.finish(claim, failed: true);
            _error(error, stack);
          }
        }
      } while (_again && _eligible);
    } on Object catch (error, stack) {
      _error(error, stack);
    } finally {
      _running = false;
    }
  }

  void _error(Object error, StackTrace stack) =>
      log('Open-on-live observation failed', name: 'RoomSchedule', error: error.runtimeType);

  /// Stops this window from claiming any more verified events.
  Future<void> dispose() async {
    _disposed = true;
    _policyEpoch++;
    _cancelRetry();
    await Future.wait([
      if (_changes != null) _changes!.cancel(),
      if (_rules != null) _rules!.cancel(),
      if (_settings != null) _settings!.cancel(),
      ?_work,
    ]);
  }
}
