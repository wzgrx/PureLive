part of '../astra_presentation.dart';

// A measured paragraph describes glyph advances. Combining marks, fallback
// glyphs and shadows can extend beyond them. Share this breathing room with
// lane measurement, including when the requested outline is disabled.
double _flightBleed(double pad)=>math.max(0.0,3.0-pad);

/// Pictures contain glyphs and their shadows only. No frame from the stream,
/// user image, ChatEvent or emote handle belongs to this cache.
final class _FlightInk {
  _FlightInk._(this.picture, this.size);

  final ui.Picture picture;
  final Size size;
  int _owners = 1;
  late final int bytes = picture.approximateBytesUsed;

  static _FlightInk record(String text, TextStyle style, double pad) {
    final paragraph = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
    try {
      paragraph.layout();
      final size = Size(paragraph.width + 2 * pad, paragraph.height + 2 * pad);
      final recorder = ui.PictureRecorder();
      final buffer = Canvas(recorder);
      // Record the hard bound once. Replaying this picture must not spill
      // into another flight even when a font paints outside its metrics.
      buffer.clipRect((Offset.zero & size).inflate(_flightBleed(pad)),doAntiAlias:false);
      paragraph.paint(buffer, Offset(pad, pad));
      return _FlightInk._(recorder.endRecording(), size);
    } finally {
      paragraph.dispose();
    }
  }

  _FlightInk retain() {
    assert(_owners > 0);
    _owners++;
    return this;
  }

  void release() {
    assert(_owners > 0);
    if (--_owners == 0) picture.dispose();
  }

  void draw(Canvas canvas, Offset origin) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.drawPicture(picture);
    canvas.restore();
  }
}

/// One cache per canvas. The map and the on-screen flights own separate
/// references, so eviction never invalidates an already scheduled message.
final class _FlightPrints {
  final _recent = <(String, TextStyle), _FlightInk>{};
  int _bytes = 0;
  static const _byteLimit = 512 * 1024;
  int _countLimit=96;
  void resize(int visible) {
    _countLimit=(visible*2).clamp(96,480).toInt();
    while (_recent.length>_countLimit) { _evict(); }
  }

  void _evict() {
    final oldest=_recent.remove(_recent.keys.first)!;
    _bytes-=oldest.bytes;
    oldest.release();
  }

  _FlightInk acquire(String text, TextStyle style, double pad, {required bool reuse}) {
    if (!reuse || text.length > 320) return _FlightInk.record(text, style, pad);
    final key = (text, style);
    final hit = _recent.remove(key);
    if (hit != null) {
      _recent[key] = hit;
      return hit.retain();
    }
    final ink = _FlightInk.record(text, style, pad);
    if (ink.bytes > _byteLimit) return ink;
    while (_recent.isNotEmpty &&
        (_recent.length >= _countLimit || _bytes + ink.bytes > _byteLimit)) {
      _evict();
    }
    _bytes += ink.bytes;
    _recent[key] = ink.retain();
    return ink;
  }

  void clear() {
    for (final ink in _recent.values) {
      ink.release();
    }
    _recent.clear();
    _bytes = 0;
  }
}
