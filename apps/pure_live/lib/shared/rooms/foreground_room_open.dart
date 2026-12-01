import 'dart:async';
import 'dart:developer';

import 'package:live_core/live_core.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';

/// A harmless route/lifecycle race: the occurrence remains eligible.
final class RoomOpenDeferred implements Exception {
  /// The foreground changed before media retirement or navigation completed.
  const new();
}

/// An applied route and its actual native resource retirement are separate.
typedef InterruptingRoomNavigation = ({Future<void> applied, Future<void> retired});

/// Serializes explicit foreground appointments and verified open-on-live rules.
/// Old media stays held across replacement children and resumes only on Back
/// to the original page. A route future alone is never a native-stop barrier.
final class ForegroundRoomOpener {
  /// Creates an opener owned by one app window.
  new({
    required this.registry,
    required this.currentPage,
    required this.foreground,
    required this.canOpen,
    required this.navigate,
  });

  /// The same registry used by this window's actual playback owners.
  final PlaybackInterruptionRegistry registry;

  /// The actual route object, including same-name page pushes.
  final Object? Function() currentPage;

  /// OS foreground state, independent of background audio preference.
  final bool Function() foreground;

  /// No modal editor or navigation state may be interrupted.
  final bool Function() canOpen;

  /// Opens or replaces only this opener's previous child.
  final InterruptingRoomNavigation Function(LiveRoom room, {required bool replace, required bool appointment}) navigate;
  Future<void> _tail = Future.value();
  PlaybackInterruptionLease? _lease;
  final _cancelled = <({Object page, PlaybackInterruptionLease lease})>[];
  Object? _origin;
  Object? _child;
  int _generation = 0;
  bool _applying = false;
  bool _retired = false;
  bool _disposed = false;
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// Completes after the destination is applied, not after the user leaves it.
  Future<void> open(LiveRoom room, {bool appointment = true, Future<bool> Function()? stillExpected}) => _serial(
    () async {
      if (_disposed || !foreground() || !canOpen()) throw const RoomOpenDeferred();
      await _finishIfReady();
      final before = currentPage();
      if (before == null) throw const RoomOpenDeferred();
      if (_lease != null && !identical(before, _child)) throw const RoomOpenDeferred();
      bool unchanged() => !_disposed && foreground() && canOpen() && identical(currentPage(), before);
      _applying = true;
      PlaybackInterruptionLease? acquired;
      try {
        acquired = await registry.acquire(mayRollbackResume: unchanged);
        final expected = unchanged() && (stillExpected == null || await stillExpected());
        if (!expected || !unchanged()) {
          await _rollbackCandidate(acquired, before);
          acquired = null;
          throw const RoomOpenDeferred();
        }
        final replacement = _lease != null;
        final generation = ++_generation;
        final navigation = navigate(room, replace: replacement, appointment: appointment);
        await navigation.applied;
        final destination = currentPage();
        if (destination == null || identical(destination, before)) throw StateError('Room navigation was not applied');
        if (_lease case final lease?) {
          lease.absorb(acquired);
        } else {
          _lease = acquired;
          _origin = before;
        }
        acquired = null;
        _child = destination;
        _retired = false;
        unawaited(
          navigation.retired.then<void>(
            (_) {
              if (_disposed || generation != _generation) return;
              _retired = true;
              conditionsChanged();
            },
            onError: (Object error, StackTrace stack) {
              log('Interrupting room retirement failed', name: 'RoomSchedule', error: error.runtimeType);
              if (_disposed || generation != _generation) return;
              unawaited(_serial(() => _release(resume: false)));
            },
          ),
        );
      } on Object {
        if (acquired != null) await _rollbackCandidate(acquired, before);
        if (_lease != null && !identical(currentPage(), before)) await _release(resume: false);
        rethrow;
      } finally {
        _applying = false;
      }
      await _finishIfReady();
    },
  );

  /// Called after top-page, modal and foreground changes. Never navigates Back.
  void conditionsChanged() {
    if (_disposed || _applying) return;
    unawaited(
      _serial(_finishIfReady).catchError((Object error, StackTrace stack) {
        log('Playback restoration failed', name: 'RoomSchedule', error: error.runtimeType);
      }),
    );
  }

  Future<void> _rollbackCandidate(PlaybackInterruptionLease lease, Object page) async {
    if (!_disposed && identical(currentPage(), page) && (!foreground() || !canOpen())) {
      _cancelled.add((page: page, lease: lease));
      return;
    }
    await lease.release(resume: !_disposed && foreground() && canOpen() && identical(currentPage(), page));
  }

  Future<void> _restoreCancelled() async {
    for (final item in _cancelled.toList()) {
      final same = identical(currentPage(), item.page);
      if (!_disposed && same && (!foreground() || !canOpen())) continue;
      _cancelled.remove(item);
      await item.lease.release(resume: !_disposed && same && foreground() && canOpen());
    }
  }

  Future<void> _finishIfReady() async {
    await _restoreCancelled();
    if (_lease == null) return;
    final page = currentPage();
    if (identical(page, _child)) return;
    if (!identical(page, _origin)) {
      await _release(resume: false);
      return;
    }
    if (_retired && foreground() && canOpen()) await _release(resume: true);
  }

  Future<void> _release({required bool resume}) async {
    final lease = _lease;
    _lease = null;
    _origin = null;
    _child = null;
    _retired = false;
    _generation++;
    await lease?.release(resume: resume);
  }

  /// Unregister the app callbacks before discarding its router.
  Future<void> dispose() {
    _disposed = true;
    _generation++;
    return _serial(() async {
      await _restoreCancelled();
      await _release(resume: false);
    });
  }
}
