part of 'danmaku_overlay.dart';

class _DanmakuPainter extends CustomPainter {
  new(this.state) : super(repaint: state._frame);

  final DanmakuOverlayState state;

  /// Reused across frames: a `Paint` standing up per animated emoticon
  /// per painted frame is garbage at 60 fps.
  final Paint _emotePaint = Paint()..filterQuality = FilterQuality.low;

  /// Reused across frames for baked messages: one textured quad each.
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
    canvas
      ..save()
      ..translate(left, item.y);
    // A baked message is one textured quad: its text and outline were
    // rasterized once, not replayed on every frame. A message waiting for its
    // bitmap, or one that cannot be baked, replays its vector recording.
    // The source is the bitmap's device pixels; the destination keeps the
    // recording's logical size, so the look does not change with the DPR.
    final image = picture.image;
    final recording = picture.picture;
    if (image != null) {
      state._imageDraws++;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(0, 0, picture.width, picture.height),
        _imagePaint,
      );
    } else if (recording != null) {
      state._vectorDraws++;
      canvas.drawPicture(recording);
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
