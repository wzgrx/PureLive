part of 'session.dart';

/// Named timer slots owned by [PlaybackSession].
enum _TimerSlot {
  /// Buffering stall watchdog.
  buffering,

  /// Live playback position-movement watchdog.
  move,

  /// Periodic network probe while offline.
  probe,

  /// Unexpected live pause grace and failure watchdog.
  pause,

  /// Presented-frame stall watchdog.
  frame,

  /// Sustained-playback recovery budget reset timer.
  budget,

  /// Delayed live retry round timer.
  retry,

  /// Non-cutting lease credential prefetch timer.
  prefetch,

  /// Post-stop idle engine release timer.
  idle,
}

/// Atomic timer bank for [PlaybackSession].
///
/// Every cancelled or fired slot is removed immediately so no stale [Timer]
/// reference can linger across phase transitions, retries, or disposal.
final class _SessionTimers {
  static const List<_TimerSlot> _watchdogSlots = [
    _TimerSlot.buffering,
    _TimerSlot.move,
    _TimerSlot.pause,
    _TimerSlot.frame,
    _TimerSlot.budget,
  ];

  final Map<_TimerSlot, Timer> _slots = {};
  bool _closed = false;

  /// Number of currently armed timers.
  int get activeCount => _slots.length;

  /// Unmodifiable names of currently armed slots, for lifecycle verification.
  Set<String> get activeNames => Set.unmodifiable(_slots.keys.map((slot) => slot.name));

  /// Whether [slot] currently holds an active timer.
  bool isActive(_TimerSlot slot) => _slots.containsKey(slot);

  /// Cancels any existing timer in [slot] and arms a new one-shot timer.
  ///
  /// The slot is cleared immediately before [callback] runs so [callback] may
  /// safely inspect [isActive] or re-arm the same [slot]. Calls after [close]
  /// are ignored.
  void arm(_TimerSlot slot, Duration delay, void Function() callback) {
    cancel(slot);
    if (_closed) return;
    late final Timer timer;
    timer = Timer(delay, () {
      if (!identical(_slots[slot], timer)) return;
      _slots.remove(slot);
      callback();
    });
    _slots[slot] = timer;
  }

  /// Arms [slot] only when it is not already active; returns whether armed.
  bool armIfIdle(_TimerSlot slot, Duration delay, void Function() callback) {
    if (_closed || isActive(slot)) return false;
    arm(slot, delay, callback);
    return true;
  }

  /// Cancels and removes [slot], if active.
  void cancel(_TimerSlot slot) {
    _slots.remove(slot)?.cancel();
  }

  /// Cancels and removes all playback watchdogs (`buffering`, `move`, `pause`,
  /// `frame`, `budget`).
  void cancelWatchdogs() => _watchdogSlots.forEach(cancel);

  /// Cancels and removes every armed timer across all slots.
  void cancelAll() {
    for (final timer in _slots.values) {
      timer.cancel();
    }
    _slots.clear();
  }

  /// Permanently closes the timer bank and cancels every armed timer.
  void close() {
    _closed = true;
    cancelAll();
  }
}
