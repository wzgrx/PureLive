part of 'danmaku_overlay.dart';

/// The most estimated bytes all live baked messages may take together
/// (RGBA8888, 4 bytes per pixel: an estimate, not a GPU memory guarantee).
/// One process-wide budget: every overlay on screen draws from it.
const int _maxBakeBytes = 24 << 20;

/// The bitmap memory of every overlay in the process: several panes of a
/// multiview share this cap instead of each holding their own.
final _BitmapBudget _sharedBakeBudget = _BitmapBudget(_maxBakeBytes);

/// Estimated bitmap memory of the baked danmaku: bytes are reserved before a
/// bake starts (so concurrent bakes cannot overshoot [maxBytes]) and given
/// back exactly once by the [_BakeReservation] that owns them.
final class _BitmapBudget {
  new(this.maxBytes);

  /// The most estimated bytes accounted for at once (allocated and reserved).
  int maxBytes;

  int _allocated = 0;
  int _reserved = 0;
  int _images = 0;
  final Set<_Pictures> _caches = <_Pictures>{};

  void registerCache(_Pictures cache) => _caches.add(cache);

  void unregisterCache(_Pictures cache) => _caches.remove(cache);

  /// Try the requesting overlay first, then borrow space from idle peers.
  bool reclaimIdleFor(int bytes, {_Pictures? preferred}) {
    preferred?.reclaimIdleBitmaps(this, bytes);
    if (fits(bytes)) return true;
    _caches.removeWhere((cache) => cache._recentMap.isEmpty && cache._olderMap.isEmpty);
    for (final cache in _caches) {
      if (identical(cache, preferred)) continue;
      cache.reclaimIdleBitmaps(this, bytes);
      if (fits(bytes)) return true;
    }
    return false;
  }

  /// Bytes of bitmaps that are alive, including ones evicted from the cache
  /// while still drawn on screen.
  int get allocatedBytes => _allocated;

  /// Bytes claimed by bakes in flight.
  int get reservedBytes => _reserved;

  /// Everything accounted for: allocated plus reserved.
  int get totalBytes => _allocated + _reserved;

  /// How many bitmaps are alive.
  int get images => _images;

  /// Whether [bytes] fit in what is still free.
  bool fits(int bytes) => bytes > 0 && totalBytes + bytes <= maxBytes;

  /// Claims [bytes] for a bake about to start; null when it does not fit.
  _BakeReservation? reserve(int bytes) {
    if (!fits(bytes)) return null;
    _reserved += bytes;
    return _BakeReservation(this, bytes);
  }
}

/// One bake's claim on [_BitmapBudget]. It starts reserved, becomes allocated
/// on [commit] when the image lands, and is given back once by [release]:
/// whether the bake failed, the message left meanwhile, or the image was
/// disposed later. A second release does nothing.
final class _BakeReservation {
  new(this._budget, this.bytes);

  final _BitmapBudget _budget;
  final int bytes;

  // 0: reserved, 1: allocated, 2: released.
  int _state = 0;

  /// Turns the reservation into an allocated image; false when it was
  /// already released.
  bool commit() {
    if (_state != 0) return false;
    _state = 1;
    _budget._reserved -= bytes;
    _budget._allocated += bytes;
    _budget._images += 1;
    return true;
  }

  /// Gives the bytes back once: the reserved ones when the bake never landed,
  /// the allocated ones when its image is disposed.
  void release() {
    if (_state == 2) return;
    if (_state == 0) {
      _budget._reserved -= bytes;
    } else {
      _budget._allocated -= bytes;
      _budget._images -= 1;
    }
    _state = 2;
  }
}
