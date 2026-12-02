import 'dart:async';

/// Releases a temporary media hold. False clears it without opening old media.
typedef PlaybackInterruptionRestore = Future<void> Function(bool resume);

/// An owner must fence pending work before awaiting its media-stop barrier.
typedef PlaybackInterruptionSuspend = Future<PlaybackInterruptionRestore?> Function();

final class _InterruptionOwner {
  const new(this.resource, this.owner, this.suspend);
  final Object resource;
  final Object owner;
  final PlaybackInterruptionSuspend suspend;
}

/// A window-local registry. It never navigates or changes recording tasks.
final class PlaybackInterruptionRegistry {
  /// Creates an isolated registry, also useful for deterministic acceptance.
  new();

  /// The app isolate's playback ownership registry.
  static final instance = PlaybackInterruptionRegistry();
  final Map<Object, _InterruptionOwner> _owners = {};
  Future<void>? _tail;

  /// Replacing a resource registration invalidates the preceding owner's lease.
  /// The returned cleanup cannot unregister its replacement.
  void Function() register({
    required Object resource,
    required Object owner,
    required PlaybackInterruptionSuspend suspend,
  }) {
    final entry = _InterruptionOwner(resource, owner, suspend);
    _owners[resource] = entry;
    return () {
      if (identical(_owners[resource], entry)) _owners.remove(resource);
    };
  }

  bool _current(_InterruptionOwner entry) => identical(_owners[entry.resource], entry);
  Future<T> _serial<T>(Future<T> Function() action) {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    Future<T> run() async {
      try {
        return await action();
      } finally {
        if (identical(_tail, done.future)) _tail = null;
        done.complete();
      }
    }

    return previous == null ? run() : previous.then((_) => run());
  }

  /// Extends the same chain when an interrupting room replaces its predecessor.
  /// A failed extension rolls back only the owners it newly suspended.
  Future<PlaybackInterruptionLease> acquire({
    PlaybackInterruptionLease? extending,
    bool Function()? mayRollbackResume,
  }) => _serial(() async {
    final lease = extending ?? PlaybackInterruptionLease._(this);
    if (!identical(lease._registry, this) || lease._released) throw StateError('Invalid interruption chain');
    final added = <_InterruptionOwner>[];
    try {
      for (final entry in _owners.values.toList()) {
        if (!_current(entry) || lease._restorers.containsKey(entry)) continue;
        final restore = await entry.suspend();
        if (restore != null) {
          lease._restorers[entry] = restore;
          added.add(entry);
        }
      }
      return lease;
    } on Object {
      for (final entry in added.reversed) {
        final restore = lease._restorers.remove(entry);
        if (restore != null && _current(entry)) {
          try {
            await restore(mayRollbackResume?.call() ?? true);
          } on Object {
            /* Preserve the original acquire failure. */
          }
        }
      }
      rethrow;
    }
  });
}

/// One chain retains its original owners across consecutive scheduled children.
final class PlaybackInterruptionLease {
  new _(this._registry);
  final PlaybackInterruptionRegistry _registry;
  final Map<_InterruptionOwner, PlaybackInterruptionRestore> _restorers = {};
  bool _released = false;

  /// Whether this chain already relinquished its holds.
  bool get released => _released;

  /// Commits a separately acquired child's holds into this navigation chain.
  void absorb(PlaybackInterruptionLease other) {
    if (_released || other._released || !identical(_registry, other._registry) || identical(this, other)) {
      throw StateError('Invalid interruption transfer');
    }
    for (final entry in other._restorers.entries) {
      _restorers.putIfAbsent(entry.key, () => entry.value);
    }
    other._restorers.clear();
    other._released = true;
  }

  /// The app decides whether its original route is again current/foreground.
  /// Cleanup remains idempotent, and no replaced/disposed owner is resumed.
  Future<void> release({bool resume = true}) => _registry._serial(() async {
    if (_released) return;
    _released = true;
    final pending = _restorers.entries.toList().reversed.toList();
    _restorers.clear();
    Object? failure;
    StackTrace? trace;
    for (final entry in pending) {
      if (!_registry._current(entry.key)) continue;
      try {
        await entry.value(resume);
      } on Object catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  });
}
