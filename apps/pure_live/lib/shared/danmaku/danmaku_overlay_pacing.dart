part of 'danmaku_overlay.dart';

/// The cadence frames are actually delivered at, measured from the last few
/// intervals between ticks: their median is the real vsync period, unmoved by
/// a dropped frame or by the partial wait before the ticker's first callback
/// (which is not a frame interval at all and is never sampled).
final class _FramePacing {
  static const _capacity = 7;
  final List<int> _intervals = List.filled(_capacity, 0);
  final List<int> _sorted = List.filled(_capacity, 0);
  int _next = 0;
  int _count = 0;
  int? _median;

  int get sampleCount => _count;

  /// The interval the display is actually delivering frames at, or null until
  /// a frame interval has been seen.
  int? get vsyncMicros => _median;

  /// Remembers one interval between delivered frames.
  void sample(Duration delta) {
    if (delta <= Duration.zero || delta > const Duration(milliseconds: 100)) return;
    _intervals[_next] = delta.inMicroseconds;
    _next = (_next + 1) % _capacity;
    if (_count < _capacity) _count++;

    // Insertion sort into reusable storage, leaving the ring in arrival order.
    for (var i = 0; i < _count; i++) {
      final value = _intervals[i];
      var j = i;
      while (j > 0 && _sorted[j - 1] > value) {
        _sorted[j] = _sorted[j - 1];
        j--;
      }
      _sorted[j] = value;
    }
    _median = _sorted[_count ~/ 2];
  }

  /// Use the delivered cadence for both the divisor and the half-frame slack
  /// once a single delayed tick can no longer dominate the sample.
  bool isDue({
    required Duration elapsed,
    required Duration? paintedAt,
    required Duration delta,
    required double fallbackPeriod,
    required double fallbackInterval,
    required int? cap,
  }) {
    final deliveredAtCap =
        cap != null &&
        cap > 0 &&
        delta > Duration.zero &&
        delta.inMicroseconds >= Duration.microsecondsPerSecond ~/ cap;
    if (deliveredAtCap || paintedAt == null) return true;
    var period = fallbackPeriod;
    var interval = fallbackInterval;
    final measured = vsyncMicros;
    if (sampleCount >= 3 && measured != null) {
      period = measured.toDouble();
      interval = danmakuFrameDivisor(refreshRate: Duration.microsecondsPerSecond / period, cap: cap) * period;
    }
    return elapsed.inMicroseconds - paintedAt.inMicroseconds >= interval - period / 2;
  }

  /// Forgets the samples: a new ticker run or a changed cap starts over.
  void reset() {
    _next = 0;
    _count = 0;
    _median = null;
  }
}
