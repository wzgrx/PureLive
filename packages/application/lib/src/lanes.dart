import 'dart:collection';
import 'dart:math' as math;

final class Flight<T> {
  const Flight(this.value, this.width, this.lane, this.speed, this.start);
  final T value;
  final int lane;
  final double width, speed;
  final Duration start;
  double x(double viewport, Duration time) =>
      viewport - speed * (time - start).inMicroseconds / 1e6;
}

final class _Pending<T> {
  const _Pending(this.value, this.width, this.speed, this.at, this.priority);
  final T value;
  final double width, speed;
  final Duration at;
  final bool priority;
}

/// All positions use the rendering clock, not arrival timestamps or frame counts.
/// A stalled source may deliver a burst. Reserve the lane on each insertion so
/// other messages in the same frame see its measured width immediately.
final class Lanes<T> {
  Lanes({
    this.gap = 16,
    this.limit = 100,
    this.onRetired,
    this.maxAge = const Duration(seconds: 3),
  }) {
    if (limit < 1 || !gap.isFinite || gap < 0) throw ArgumentError('无效的弹幕参数');
  }
  final double gap;
  final int limit;
  final void Function(T)? onRetired;
  final Duration maxAge;
  final _waiting = Queue<_Pending<T>>();
  final _visible = <Flight<T>>[];
  final _tail = <int, Flight<T>>{};
  Duration _now = Duration.zero;
  double _width = 0;
  int _count = 0;
  int get length => _visible.length + _waiting.length;
  Iterable<T> get retained sync* {
    for (final v in _visible) {
      yield v.value;
    }
    for (final v in _waiting) {
      yield v.value;
    }
  }

  bool get busy => _waiting.isNotEmpty || _visible.isNotEmpty;
  Duration get now => _now;
  Iterable<Flight<T>> get visible => _visible;
  void add(T value, double width, double speed, {bool priority = false}) {
    if (width <= 0 || speed <= 0 || !width.isFinite || !speed.isFinite) {
      onRetired?.call(value);
      return;
    }
    if (_waiting.length >= limit) {
      final old = _waiting.firstWhere(
        (p) => !p.priority,
        orElse: () => _waiting.first,
      );
      if (old.priority && !priority) {
        onRetired?.call(value);
        return;
      }
      _waiting.remove(old);
      onRetired?.call(old.value);
    }
    final p = _Pending(value, width, speed, _now, priority);
    if (priority) {
      _waiting.addFirst(p);
    } else {
      _waiting.add(p);
    }
  }

  void advance(Duration time, double width, int count, {int maximum = 120}) {
    if (time > _now) _now = time;
    if (width != _width) {
      for (final item in _visible) { onRetired?.call(item.value); }
      _visible.clear();
      _tail.clear();
      _width = width;
    }
    if (count < _count) {
      _visible.removeWhere((item) {
        if (item.lane < count) return false;
        onRetired?.call(item.value);
        return true;
      });
      _tail.removeWhere((lane,_) => lane >= count);
    }
    _count = count;
    _waiting.removeWhere((p) {
      if (_now - p.at <= maxAge || p.priority) return false;
      onRetired?.call(p.value);
      return true;
    });
    if (count <= 0 || width <= 0 || !width.isFinite) return;
    _visible.removeWhere((p) {
      if (p.x(width, _now) + p.width > 0) return false;
      if (identical(_tail[p.lane], p)) _tail.remove(p.lane);
      onRetired?.call(p.value);
      return true;
    });
    for (var i = 0; i < count && _waiting.isNotEmpty && _visible.length < maximum; i++) {
      final previous = _tail[i];
      final end = previous == null
          ? 0.0
          : previous.x(width, _now) + previous.width;
      if (previous != null && end + gap > width) continue;
      final p = _waiting.removeFirst();
      // The minimum separation occurs at entry or at the previous exit.
      final speed = previous == null
          ? p.speed
          : math.min(p.speed, previous.speed * (width - gap) / end);
      final placed = Flight<T>(p.value, p.width, i, speed, _now);
      _visible.add(placed);
      _tail[i] = placed;
    }
  }

  void clear() {
    for (final value in retained) { onRetired?.call(value); }
    _visible.clear();
    _waiting.clear();
    _tail.clear();
    _now = Duration.zero;
  }
}
