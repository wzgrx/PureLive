part of 'danmaku_overlay.dart';

class _DanmakuPainter extends CustomPainter {
  new(this.state) : super(repaint: state._frame);

  final DanmakuOverlayState state;

  /// Reused across frames: a `Paint` standing up per animated emoticon
  /// per painted frame is garbage at 60 fps.
  final Paint _emotePaint = Paint()..filterQuality = FilterQuality.low;

  /// Reused across frames for baked messages: one textured quad each. The
  /// filter is set per draw: nearest when the bitmap maps 1:1 onto device
  /// pixels, linear when it has to scale (a ratio changed on screen).
  final Paint _imagePaint = Paint()..filterQuality = FilterQuality.low;

  /// The standing gifts of this frame, drawn after the ones flying: one
  /// reused list, so ordering them costs no second walk of `_items`.
  final List<_Flying> _standing = [];

  @override
  void paint(Canvas canvas, Size size) {
    state._paints++;
    final pinned = state._pinned;
    _standing.clear();
    // One walk: the flying ones now, the standing gifts (A08.12) kept for
    // over them.
    for (final item in state._items) {
      if (identical(item, pinned)) continue;
      if (item.local || item.fixed == null) {
        _draw(canvas, size, item);
      } else {
        _standing.add(item);
      }
    }
    for (final item in _standing) {
      _draw(canvas, size, item);
    }
    // D03.4: the pinned one over the ones passing under it.
    if (pinned != null) _draw(canvas, size, pinned);
  }

  void _draw(Canvas canvas, Size size, _Flying item) {
    final clock = state._clockOf(item);
    final left = item.left(clock, size.width);
    final picture = item.picture;
    if (left >= size.width || left + picture.width <= 0) return;
    // Snap the recording's origin to the device pixel grid: glyphs are then
    // rasterized at the same subpixel phase on every frame (and a baked
    // bitmap lands 1:1 on the pixel grid), so scrolling text keeps a stable
    // shape instead of shimmering as its fractional position changes.
    final dpr = state._bake.deviceRatio;
    final tx = (left * dpr).round() / dpr;
    final ty = (item.y * dpr).round() / dpr;
    canvas.save();
    // A baked message is one textured quad: its text and outline were
    // rasterized once, not replayed on every frame. A message waiting for its
    // bitmap, or one that cannot be baked, replays its vector recording.
    // The bitmap holds the recording at its frozen ratio inside whole device
    // pixel padding; at the same ratio it is drawn 1:1 (nearest) on the pixel
    // grid, so the switch from vector to bitmap keeps the same size, position
    // and stroke overhang.
    final image = picture.image;
    final recording = picture.picture;
    if (image != null) {
      state._bake.imageDraws++;
      final ratio = picture.bakeRatio;
      final pad = _bakePadDev(ratio, picture.bakePad) / ratio;
      _imagePaint.filterQuality = (dpr - ratio).abs() < 1e-3 ? FilterQuality.none : FilterQuality.low;
      canvas
        ..save()
        ..translate(tx - pad, ty - pad)
        ..drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          Rect.fromLTWH(0, 0, image.width / ratio, image.height / ratio),
          _imagePaint,
        )
        ..restore()
        // The animated emoticons sit relative to the recording's origin.
        ..translate(tx, ty);
    } else if (recording != null) {
      state._bake.vectorDraws++;
      canvas
        ..translate(tx, ty)
        ..drawPicture(recording);
    }
    // The animated emoticons, each playing on its own period (a still
    // message has none; the painter repaints every display frame).
    final slots = picture.animatedSlots;
    if (slots.isNotEmpty) {
      final elapsedMs = clock.inMilliseconds;
      for (final slot in slots) {
        final frames = slot.frames;
        // Freed while this message stayed cached (its pictures go first): skip
        // rather than hand a disposed image to `drawImageRect`.
        if (!frames.alive) continue;
        final frame = frames.frameAtElapsed(elapsedMs);
        final (w, h) = slot.size();
        _emotePaint.color = slot.color;
        canvas.drawImageRect(
          frame,
          slot.source,
          Rect.fromLTWH(slot.xOffset, slot.yOffset ?? (picture.height - h) / 2, w, h),
          _emotePaint,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DanmakuPainter oldDelegate) => !identical(oldDelegate.state, state);
}
