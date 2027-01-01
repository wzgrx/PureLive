part of 'danmaku_overlay.dart';

/// The cadence frames are actually delivered at, measured from the last few
/// intervals between ticks: their median is the real vsync period, unmoved by
/// a dropped frame or by the partial wait before the ticker's first callback
/// (which is not a frame interval at all and is never sampled).
final class _FramePacing {
  /// The last few intervals between delivered frames (microseconds), newest
  /// last.
  final List<int> _intervals = <int>[];

  /// The interval the display is actually delivering frames at, or null until
  /// a frame interval has been seen.
  int? get vsyncMicros {
    if (_intervals.isEmpty) return null;
    final sorted = [..._intervals]..sort();
    return sorted[sorted.length ~/ 2];
  }

  /// Remembers one interval between delivered frames.
  void sample(Duration delta) {
    _intervals.add(delta.inMicroseconds);
    if (_intervals.length > 7) _intervals.removeAt(0);
  }

  /// Forgets the samples: a new ticker run or a changed cap starts over.
  void reset() => _intervals.clear();
}
