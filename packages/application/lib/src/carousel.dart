import 'package:astra_contracts/astra_contracts.dart';

/// A carousel is one room visit with several playback attempts. An old CDN
/// or an out-of-date schedule must not cause an endless group of lookups.
final class CarouselSequence {
  final _elapsed=Stopwatch();
  int _attempts=0;

  void clear() {
    _elapsed..stop()..reset();
    _attempts=0;
  }

  bool advance() {
    if (!_elapsed.isRunning || _elapsed.elapsed>=const Duration(seconds:12)) {
      clear();
      _elapsed.start();
    }
    return ++_attempts<=3;
  }

  /// A single-clip repeat can legitimately return the same part at zero.
  /// Only reject a stale tail, never a new turn from the start.
  bool waitingForNext(CarouselSlot previous,StreamInfo next) {
    final slot=next.carousel;
    if (slot==null || !slot.sameFile(previous)) return false;
    if (slot.expired) return true;
    final end=slot.length;
    if (end==null || end.inMilliseconds<6000) return false;
    return end-slot.position<const Duration(milliseconds:1600) &&
        slot.position>=previous.position-const Duration(seconds:3);
  }
}
