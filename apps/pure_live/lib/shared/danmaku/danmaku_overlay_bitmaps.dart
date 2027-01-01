part of 'danmaku_overlay.dart';

/// The largest bitmap a message may bake to, in device pixels: a longer
/// message keeps its vector recording.
const int _maxBakeDimension = 4096;

/// The most estimated bytes one baked message may take.
const int _maxBakeImageBytes = 4 << 20;

/// The highest device pixel ratio a bake is made at.
const double _maxBakeRatio = 4;

/// The lowest device pixel ratio a bake is made at.
const double _minBakeRatio = 1;

/// Logical pixels kept free around a recording in its bitmap, so strokes,
/// shadows and italic overhang that leave the logical box are not clipped by
/// the bitmap's edges. The painter offsets the destination by the same
/// amount, so the content lands exactly where the vector recording drew it.
const double _bakePadding = 2;

/// Bakes started in one frame at most.
const int _bakePerFrame = 4;

/// Queue entries looked at in one frame at most (a full queue of messages
/// that do not fit yet cannot stall the frame).
const int _bakeAttemptsPerFrame = 8;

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

/// One overlay's baking state: its waiting line, bake ratio and counters.
/// The bitmap bytes come from the process-wide [_sharedBakeBudget].
final class _BakeState {
  /// Recorded messages waiting for their bitmap, oldest first.
  final Queue<_Rendered> queue = Queue();

  /// Device pixels per logical pixel new recordings bake at (1x to 4x).
  double ratio = 1;

  /// The display's device pixel ratio, unclamped: the grid the painter snaps
  /// a message's origin to so its glyphs stay on the same subpixel phase
  /// (and a baked bitmap is sampled 1:1) while it scrolls.
  double deviceRatio = 1;

  /// How many bitmaps were baked in all, and how many bakes failed.
  int bakes = 0;
  int bakeFailures = 0;

  /// How many draws went through the baked bitmap and the vector recording.
  int imageDraws = 0;
  int vectorDraws = 0;

  /// A test hook replacing `Picture.toImage`; a bake that throws leaves the
  /// message on its vector recording, as a failing rasterization does.
  Future<ui.Image> Function(ui.Picture picture, int width, int height)? debugBake;

  /// Empties the line, letting the messages be queued again later.
  void resetQueue() {
    for (final rendered in queue) {
      rendered._queuedForBake = false;
    }
    queue.clear();
  }

  void dispose(_Pictures pictures) {
    resetQueue();
    _sharedBakeBudget.unregisterCache(pictures);
  }
}

/// Baking recorded messages into GPU bitmaps, budgeted per frame: a frame
/// draws one textured quad per baked message instead of replaying its text
/// and outline ops (a stroked glyph run is re-tessellated on every replay).
extension _DanmakuBaking on DanmakuOverlayState {
  /// Reads the display's device pixel ratio and the ratio new recordings bake
  /// at, capped at 4x.
  void _syncBakeRatio() {
    final raw = View.maybeOf(context)?.devicePixelRatio ?? 1;
    final device = raw > 0 ? raw : 1.0;
    _bake.deviceRatio = device;
    _bake.ratio = device.clamp(_minBakeRatio, _maxBakeRatio);
  }

  /// The bake ratio as a whole number for cache keys (100 = 1.0x).
  int get _bakeRatioKey => (_bake.ratio * 100).round();

  /// Queues [rendered] for baking when it still draws its vector recording.
  void _enqueueBake(_Rendered rendered) {
    final queue = _bake.queue;
    if (rendered.baked || rendered.baking || rendered.freed || !rendered.bakeable || rendered._queuedForBake) return;
    if (queue.length >= _pictureCapacity * 2) {
      // Only a message nobody draws may leave the line; a full line of
      // on-screen ones just leaves the new message on its vector recording.
      _Rendered? stale;
      for (final entry in queue) {
        if (entry.users <= 0 || entry.freed) {
          stale = entry;
          break;
        }
      }
      if (stale == null) return;
      queue.remove(stale);
      stale._queuedForBake = false;
    }
    _sharedBakeBudget.registerCache(_pictures);
    rendered._queuedForBake = true;
    queue.addLast(rendered);
  }

  /// Starts up to [_bakePerFrame] bakes, looking at [_bakeAttemptsPerFrame]
  /// queue entries at most. A message that does not fit right now goes back
  /// to the end of the line, so a large one never blocks the small ones.
  void _bakePending() {
    final queue = _bake.queue;
    if (queue.isEmpty) return;
    var started = 0;
    var inspected = 0;
    var deferred = 0;
    final waiting = queue.length;
    while (queue.isNotEmpty && started < _bakePerFrame && inspected < _bakeAttemptsPerFrame) {
      final rendered = queue.removeFirst().._queuedForBake = false;
      inspected++;
      if (rendered.baked || rendered.baking || rendered.freed || !rendered.bakeable) continue;
      if (rendered.users <= 0) continue;
      switch (_startBake(rendered)) {
        case _BakeOutcome.started:
          started++;
        case _BakeOutcome.noRoom:
          rendered._queuedForBake = true;
          queue.addLast(rendered);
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
  /// thread at the ratio frozen in its recording. The recording stays until
  /// the image lands ([_finishBake]); a message that cannot be baked keeps its
  /// vector recording.
  _BakeOutcome _startBake(_Rendered rendered) {
    final recording = rendered.picture;
    if (recording == null) return _BakeOutcome.dropped;
    final ratio = rendered.bakeRatio;
    final pad = _bakePadDev(ratio, rendered.bakePad);
    final w = 2 * pad + (rendered.width * ratio).ceil();
    final h = 2 * pad + (rendered.height * ratio).ceil();
    if (w <= 0 || h <= 0 || w > _maxBakeDimension || h > _maxBakeDimension) {
      rendered._bakeable = false;
      return _BakeOutcome.dropped;
    }
    final bytes = w * h * 4;
    if (bytes > _maxBakeImageBytes || bytes > _sharedBakeBudget.maxBytes) {
      rendered._bakeable = false;
      return _BakeOutcome.dropped;
    }
    var reservation = _sharedBakeBudget.reserve(bytes);
    if (reservation == null && _sharedBakeBudget.reclaimIdleFor(bytes, preferred: _pictures)) {
      reservation = _sharedBakeBudget.reserve(bytes);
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
      final bake = _bake.debugBake;
      if (bake != null) {
        image = await bake(recording, w, h);
      } else {
        final padded = _bakeRecording(recording, ratio, rendered.bakePad);
        try {
          image = await padded.toImage(w, h);
        } finally {
          padded.dispose();
        }
      }
    } on Object {
      image = null;
    }
    rendered._baking = false;
    if (image == null) {
      rendered._bakeable = false;
      reservation.release();
      _bake.bakeFailures++;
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
    _bake.bakes++;
    // No repaint here: the bitmap shows the same pixels the recording did.
    // A scrolling message draws it on the next frame anyway, and a standing
    // one on its next frame (expiry or a new message).
  }

  /// The recording drawn at [ratio] device pixels per logical pixel inside
  /// whole device-pixel padding: `Picture.toImage` neither scales nor pads, so
  /// the bitmap would otherwise clip strokes that leave the logical box and
  /// hold the glyphs at logical size in the corner of a larger image. The
  /// whole-pixel padding keeps the recording's origin on the bitmap's grid.
  ui.Picture _bakeRecording(ui.Picture recording, double ratio, double padLogical) {
    final pad = _bakePadDev(ratio, padLogical);
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(ratio)
      ..translate(pad / ratio, pad / ratio)
      ..drawPicture(recording);
    return recorder.endRecording();
  }
}

/// The padding around a recording in its bitmap, in whole device pixels: at
/// a fractional ratio a logical padding would put the recording's origin on a
/// half pixel, baking every glyph at a fractional subpixel offset.
int _bakePadDev(double ratio, [double padLogical = _bakePadding]) => (padLogical * ratio).ceil();

extension _BakingPictures on _Pictures {
  /// Release cold bitmaps first without changing the recording cache.
  void reclaimIdleBitmaps(_BitmapBudget budget, int bytes) {
    if (budget.fits(bytes)) return;
    _releaseIdle(_olderMap.values, budget, bytes);
    if (!budget.fits(bytes)) _releaseIdle(_recentMap.values, budget, bytes);
  }

  void _releaseIdle(Iterable<_Rendered> entries, _BitmapBudget budget, int bytes) {
    for (final rendered in entries) {
      if (rendered.users > 0 || !rendered.baked) continue;
      rendered.releaseBitmap();
      if (budget.fits(bytes)) return;
    }
  }
}

/// Test-only view of the bitmap baking: counters, the bitmap a message draws
/// now, and the hooks that make a bake deterministic or fail on purpose.
extension DanmakuOverlayBaking on DanmakuOverlayState {
  /// How many messages draw a baked bitmap now (process-wide).
  @visibleForTesting
  int get bakedCount => _sharedBakeBudget.images;

  /// How many bitmaps were baked in all.
  @visibleForTesting
  int get bakeCount => _bake.bakes;

  /// How many bakes failed (the message kept its vector recording).
  @visibleForTesting
  int get bakeFailureCount => _bake.bakeFailures;

  /// Estimated bytes of live baked bitmaps, evicted ones still drawn included.
  @visibleForTesting
  int get bakedBytes => _sharedBakeBudget.allocatedBytes;

  /// Estimated bytes claimed by bakes in flight.
  @visibleForTesting
  int get reservedBakeBytes => _sharedBakeBudget.reservedBytes;

  /// Messages waiting for their bitmap.
  @visibleForTesting
  int get bakeQueueLength => _bake.queue.length;

  /// How many times a frame drew a bitmap (the baked path).
  @visibleForTesting
  int get imageDrawCount => _bake.imageDraws;

  /// How many times a frame replayed a vector recording (the fallback path).
  @visibleForTesting
  int get vectorFallbackCount => _bake.vectorDraws;

  /// The bitmap [message] draws now, or null while it draws its vector
  /// recording (or is not on screen).
  @visibleForTesting
  ui.Image? imageOf(LiveMessage message) {
    for (final item in _items) {
      if (identical(item.message, message)) return item.picture.image;
    }
    return null;
  }

  /// A test hook replacing `Picture.toImage`; a bake that throws leaves the
  /// message on its vector recording, as a failing rasterization does.
  @visibleForTesting
  Future<ui.Image> Function(ui.Picture picture, int width, int height)? get debugBake => _bake.debugBake;

  @visibleForTesting
  set debugBake(Future<ui.Image> Function(ui.Picture picture, int width, int height)? bake) => _bake.debugBake = bake;

  /// Changes the process-wide bitmap budget (tests); a negative value reads as 0.
  @visibleForTesting
  void debugSetMaxBakeBytes(int bytes) {
    _sharedBakeBudget.maxBytes = bytes < 0 ? 0 : bytes;
  }

  /// Restores the process-wide bitmap budget after a test lowered it.
  @visibleForTesting
  void debugResetBakeBudget() {
    _sharedBakeBudget.maxBytes = _maxBakeBytes;
  }
}
