part of 'danmaku_overlay.dart';

/// The largest bitmap a message may bake to, in device pixels: a longer
/// message keeps its vector recording.
const int _maxBakeDimension = 4096;

/// The most estimated bytes one baked message may take.
const int _maxBakeImageBytes = 4 << 20;

/// The most estimated bytes all live baked messages may take together
/// (RGBA8888, 4 bytes per pixel: an estimate, not a GPU memory guarantee).
const int _maxBakeBytes = 24 << 20;

/// The highest device pixel ratio a bake is made at: a 3x screen bakes at 2x.
const double _maxBakeRatio = 2;

/// The lowest device pixel ratio a bake is made at.
const double _minBakeRatio = 1;

/// Bakes started in one frame at most.
const int _bakePerFrame = 4;

/// Queue entries looked at in one frame at most (a full queue of messages
/// that do not fit yet cannot stall the frame).
const int _bakeAttemptsPerFrame = 8;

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

/// What [_DanmakuBaking._startBake] did with one queued message.
enum _BakeOutcome {
  /// A bake was started (the image lands later).
  started,

  /// The budget has no room right now: the message waits at the back of the
  /// queue and keeps drawing its vector recording.
  noRoom,

  /// The message can never be baked (too large or over the budget): it keeps
  /// its vector recording for good.
  dropped,
}

/// Baking recorded messages into GPU bitmaps, budgeted per frame: a frame
/// draws one textured quad per baked message instead of replaying its text
/// and outline ops (a stroked glyph run is re-tessellated on every replay).
extension _DanmakuBaking on DanmakuOverlayState {
  /// Reads the device pixel ratio the bitmaps are baked at, capped at 2x.
  void _syncBakeRatio() {
    final ratio = (View.maybeOf(context)?.devicePixelRatio ?? 1).clamp(_minBakeRatio, _maxBakeRatio);
    _bakeRatio = (ratio * 100).round() / 100;
  }

  /// The bake ratio as a whole number for cache keys (100 = 1.0x).
  int get _bakeRatioKey => (_bakeRatio * 100).round();

  /// Queues [rendered] for baking when it still draws its vector recording.
  void _enqueueBake(_Rendered rendered) {
    if (rendered.baked || rendered.baking || rendered.freed || !rendered.bakeable || rendered._queuedForBake) return;
    if (_bakeQueue.length >= _pictureCapacity * 2) {
      // Only a message nobody draws may leave the line; a full line of
      // on-screen ones just leaves the new message on its vector recording.
      _Rendered? stale;
      for (final entry in _bakeQueue) {
        if (entry.users <= 0 || entry.freed) {
          stale = entry;
          break;
        }
      }
      if (stale == null) return;
      _bakeQueue.remove(stale);
      stale._queuedForBake = false;
    }
    rendered._queuedForBake = true;
    _bakeQueue.addLast(rendered);
  }

  /// Starts up to [_bakePerFrame] bakes, looking at [_bakeAttemptsPerFrame]
  /// queue entries at most. A message that does not fit right now goes back
  /// to the end of the line, so a large one never blocks the small ones.
  void _bakePending() {
    if (_bakeQueue.isEmpty) return;
    var started = 0;
    var inspected = 0;
    var deferred = 0;
    final waiting = _bakeQueue.length;
    while (_bakeQueue.isNotEmpty && started < _bakePerFrame && inspected < _bakeAttemptsPerFrame) {
      final rendered = _bakeQueue.removeFirst().._queuedForBake = false;
      inspected++;
      if (rendered.baked || rendered.baking || rendered.freed || !rendered.bakeable) continue;
      if (rendered.users <= 0) continue;
      switch (_startBake(rendered)) {
        case _BakeOutcome.started:
          started++;
        case _BakeOutcome.noRoom:
          rendered._queuedForBake = true;
          _bakeQueue.addLast(rendered);
          deferred++;
          // Every message that waited at the start of the frame has had its
          // turn without room: stop here instead of spinning on the line.
          if (deferred >= waiting) return;
        case _BakeOutcome.dropped:
          break;
      }
    }
  }

  /// Reserves the bitmap's bytes and starts rasterizing [rendered] off the UI
  /// thread. The recording stays until the image lands ([_finishBake]); a
  /// message that cannot be baked keeps its vector recording.
  _BakeOutcome _startBake(_Rendered rendered) {
    final recording = rendered.picture;
    if (recording == null) return _BakeOutcome.dropped;
    final ratio = _bakeRatio;
    final w = (rendered.width * ratio).ceil();
    final h = (rendered.height * ratio).ceil();
    if (w <= 0 || h <= 0 || w > _maxBakeDimension || h > _maxBakeDimension) {
      rendered._bakeable = false;
      return _BakeOutcome.dropped;
    }
    final bytes = w * h * 4;
    if (bytes > _maxBakeImageBytes || bytes > _bitmapBudget.maxBytes) {
      rendered._bakeable = false;
      return _BakeOutcome.dropped;
    }
    var reservation = _bitmapBudget.reserve(bytes);
    if (reservation == null) {
      _pictures.makeRoomFor(_bitmapBudget, bytes);
      reservation = _bitmapBudget.reserve(bytes);
    }
    if (reservation == null) return _BakeOutcome.noRoom;
    rendered._baking = true;
    unawaited(_finishBake(rendered, recording, ratio, w, h, reservation));
    return _BakeOutcome.started;
  }

  /// Settles a bake: a failed one gives the reservation back and keeps the
  /// vector recording; a landed one attaches the bitmap. The recording stays
  /// alongside it (a frame still being rasterized may replay it, and [_free]
  /// disposes both once the message is gone). The reservation is released
  /// once on every path.
  Future<void> _finishBake(
    _Rendered rendered,
    ui.Picture recording,
    double ratio,
    int w,
    int h,
    _BakeReservation reservation,
  ) async {
    ui.Image? image;
    try {
      final bake = debugBake;
      if (bake != null) {
        image = await bake(recording, w, h);
      } else if (ratio == 1) {
        image = await recording.toImage(w, h);
      } else {
        // `Picture.toImage` does not scale: the recording is drawn into the
        // w×h bitmap at its logical size, so a 2x bake needs a scaled copy
        // first (otherwise the glyphs fill only the top-left 1/ratio corner
        // and the message shrinks when the bitmap takes over).
        final scaled = _scaledRecording(recording, ratio);
        try {
          image = await scaled.toImage(w, h);
        } finally {
          scaled.dispose();
        }
      }
    } on Object {
      image = null;
    }
    rendered._baking = false;
    if (image == null) {
      rendered._bakeable = false;
      reservation.release();
      _bakeFailures++;
      return;
    }
    if (rendered.freed || rendered.baked || !reservation.commit()) {
      image.dispose();
      reservation.release();
      return;
    }
    rendered
      .._image = image
      .._reservation = reservation;
    _bakes++;
    // No repaint here: the bitmap shows the same pixels the recording did.
    // A scrolling message draws it on the next frame anyway, and a standing
    // one on its next frame (expiry or a new message).
  }

  /// The recording drawn at [ratio] device pixels per logical pixel, ready to
  /// be rasterized into a device-resolution bitmap.
  ui.Picture _scaledRecording(ui.Picture recording, double ratio) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(ratio)
      ..drawPicture(recording);
    return recorder.endRecording();
  }
}
