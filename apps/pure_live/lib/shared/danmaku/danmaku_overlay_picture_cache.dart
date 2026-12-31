part of 'danmaku_overlay.dart';

extension _DanmakuRecording on DanmakuOverlayState {
  /// [segments] in [ink], laid out once and recorded (c6): from the cache
  /// when the same content was recorded in the same look.
  _Rendered _render(List<ChatSegment> segments, _Ink ink, double emoteSize, {double opacity = 1}) {
    final key = (_keyOf(segments), ink, emoteSize, opacity, _bakeRatioKey);
    final rendered = _pictures.take(key, () => _record(segments, ink, emoteSize, opacity));
    _enqueueBake(rendered);
    return rendered;
  }

  String _keyOf(List<ChatSegment> segments) {
    if (segments case [ChatTextSegment(:final text)]) return text;
    return segments
        .map(
          (segment) => switch (segment) {
            ChatTextSegment(:final text) => text,
            ChatEmoteSegment(:final asset, :final url, :final alt) =>
              '\u0000${_images.imageOf(segment) == null ? alt : '$asset|$url'}\u0000',
          },
        )
        .join();
  }

  /// Splits [segments] on the first newline into top & bottom rows for stacked
  /// bilingual flying danmaku, or returns null for normal single-line danmaku.
  static (List<ChatSegment>, List<ChatSegment>)? _splitStackedBilingual(List<ChatSegment> segments) {
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      if (seg is ChatTextSegment) {
        final nl = seg.text.indexOf('\n');
        if (nl >= 0) {
          final before = seg.text.substring(0, nl);
          final after = seg.text.substring(nl + 1).replaceAll('\n', ' ');
          final top = <ChatSegment>[...segments.sublist(0, i), if (before.isNotEmpty) ChatTextSegment(before)];
          final bottom = <ChatSegment>[if (after.isNotEmpty) ChatTextSegment(after), ...segments.sublist(i + 1)];
          if (top.isNotEmpty && bottom.isNotEmpty) return (top, bottom);
          return null;
        }
      }
    }
    return null;
  }

  _Rendered _record(List<ChatSegment> segments, _Ink ink, double emoteSize, double opacity) {
    final stacked = _splitStackedBilingual(segments);
    if (stacked != null) {
      return _recordStacked(stacked.$1, stacked.$2, ink, emoteSize);
    }
    return _recordSingleLine(segments, ink, emoteSize, opacity);
  }

  _Rendered _recordStacked(
    List<ChatSegment> topSegments,
    List<ChatSegment> bottomSegments,
    _Ink ink,
    double emoteSize,
  ) {
    _records++;
    final topStyle = ink.style();
    _lastStyle = topStyle;
    final topOutline = ink.strokeWidth > 0 && ink.strokeColor != null
        ? ink.style(
            outline: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = ink.strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = Color(ink.strokeColor!),
          )
        : null;
    final secondarySize = (ink.fontSize * 0.80).clamp(11.0, 26.0);
    final secondaryColor = Color(ink.color).withValues(alpha: (Color(ink.color).a * 0.88).clamp(0.0, 1.0)).toARGB32();
    final secondaryInk = _Ink(
      fontSize: secondarySize,
      fontWeight: math.min(ink.fontWeight, 500),
      fontFamily: ink.fontFamily,
      italic: ink.italic,
      letterSpacing: ink.letterSpacing,
      color: secondaryColor,
      strokeColor: ink.strokeColor,
      strokeWidth: ink.strokeWidth > 0 ? math.max(1, ink.strokeWidth * 0.85) : 0,
      shadowColor: ink.shadowColor,
      shadowBlur: ink.shadowBlur,
      shadowOffset: ink.shadowOffset,
      emoteAlpha: ink.emoteAlpha * 0.9,
    );
    final bottomStyle = secondaryInk.style();
    final bottomOutline = secondaryInk.strokeWidth > 0 && secondaryInk.strokeColor != null
        ? secondaryInk.style(
            outline: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = secondaryInk.strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = Color(secondaryInk.strokeColor!),
          )
        : null;

    TextPainter layout(String text, TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    final retained = <_EmoteFrames>{};
    final slots = <_AnimatedSlot>[];

    ({
      double width,
      double height,
      List<(TextPainter, TextPainter?)?> pieces,
      List<ui.Image?> images,
      List<int> slotIndices,
      double emoteSz,
    })
    measureRow(List<ChatSegment> rowSegs, TextStyle fillSt, TextStyle? strokeSt, double rowEmoteSz, double alpha) {
      final pieces = <(TextPainter, TextPainter?)?>[];
      final images = <ui.Image?>[];
      final slotIndices = <int>[];
      var w = 0.0;
      var th = 0.0;
      var hasEmote = false;
      for (final seg in rowSegs) {
        final frames = seg is ChatEmoteSegment ? _images.framesOf(seg) : null;
        if (frames != null) retained.add(frames);
        final image = frames == null ? null : (frames.animated ? null : frames.first);
        if (frames != null && frames.animated) {
          hasEmote = true;
          slotIndices.add(slots.length);
          slots.add(_AnimatedSlot(w, rowEmoteSz, frames, alpha));
          pieces.add(null);
          images.add(null);
          w += _animatedWidth(frames, rowEmoteSz);
          continue;
        }
        if (image != null) {
          hasEmote = true;
          pieces.add(null);
          images.add(image);
          w += rowEmoteSz * image.width / math.max(1, image.height);
          continue;
        }
        final text = switch (seg) {
          ChatTextSegment(:final text) => text,
          ChatEmoteSegment(:final alt) => alt,
        };
        final fill = layout(text, fillSt);
        pieces.add((fill, strokeSt == null ? null : layout(text, strokeSt)));
        images.add(null);
        w += fill.width;
        th = math.max(th, fill.height);
      }
      return (
        width: w,
        height: math.max(th, hasEmote ? rowEmoteSz : 0.0),
        pieces: pieces,
        images: images,
        slotIndices: slotIndices,
        emoteSz: rowEmoteSz,
      );
    }

    final topRow = measureRow(topSegments, topStyle, topOutline, emoteSize, ink.emoteAlpha);
    final bottomRow = measureRow(
      bottomSegments,
      bottomStyle,
      bottomOutline,
      (emoteSize * 0.80).clamp(13.0, 36.0),
      secondaryInk.emoteAlpha,
    );
    const rowGap = 2.0;
    final totalW = math.max(topRow.width, bottomRow.width);
    final totalH = topRow.height + rowGap + bottomRow.height;
    for (final idx in topRow.slotIndices) {
      slots[idx] = slots[idx].withYOffset((topRow.height - topRow.emoteSz) / 2);
    }
    for (final idx in bottomRow.slotIndices) {
      slots[idx] = slots[idx].withYOffset(topRow.height + rowGap + (bottomRow.height - bottomRow.emoteSz) / 2);
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    void paintRow(
      ({
        double width,
        double height,
        List<(TextPainter, TextPainter?)?> pieces,
        List<ui.Image?> images,
        List<int> slotIndices,
        double emoteSz,
      })
      row,
      double yOrigin,
      double alpha,
    ) {
      final imagePaint = Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, alpha);
      var x = 0.0;
      var slotCursor = 0;
      for (var i = 0; i < row.pieces.length; i++) {
        if (row.pieces[i] case (final fill, final stroke)) {
          final offset = Offset(x, yOrigin + (row.height - fill.height) / 2);
          stroke?.paint(canvas, offset);
          fill.paint(canvas, offset);
          x += fill.width;
          fill.dispose();
          stroke?.dispose();
        } else if (row.images[i] case final image?) {
          final w = row.emoteSz * image.width / math.max(1, image.height);
          canvas.drawImageRect(
            image,
            Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
            Rect.fromLTWH(x, yOrigin + (row.height - row.emoteSz) / 2, w, row.emoteSz),
            imagePaint,
          );
          x += w;
        } else {
          final slot = slots[row.slotIndices[slotCursor++]];
          x += _animatedWidth(slot.frames, row.emoteSz);
        }
      }
    }

    paintRow(topRow, 0, ink.emoteAlpha);
    paintRow(bottomRow, topRow.height + rowGap, secondaryInk.emoteAlpha);
    return _Rendered(recorder.endRecording(), totalW, totalH, animatedSlots: slots, retained: retained.toList());
  }

  _Rendered _recordSingleLine(List<ChatSegment> segments, _Ink ink, double emoteSize, double opacity) {
    _records++;
    final style = ink.style();
    _lastStyle = style;
    final outline = ink.strokeWidth > 0 && ink.strokeColor != null
        ? ink.style(
            outline: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = ink.strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = Color(ink.strokeColor!),
          )
        : null;
    final pieces = <(TextPainter, TextPainter?)?>[];
    final images = <ui.Image?>[];
    final slots = <_AnimatedSlot>[];
    final retained = <_EmoteFrames>{};
    var width = 0.0;
    var textHeight = 0.0;
    var hasEmote = false;
    TextPainter layout(String text, TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    for (final segment in segments) {
      final frames = segment is ChatEmoteSegment ? _images.framesOf(segment) : null;
      if (frames != null) retained.add(frames);
      // An animated emoticon is not drawn into the picture (its frames are
      // played in the painter, each on its own period); a still one is.
      final image = frames == null ? null : (frames.animated ? null : frames.first);
      if (frames != null && frames.animated) {
        hasEmote = true;
        slots.add(_AnimatedSlot(width, emoteSize, frames, ink.emoteAlpha));
        pieces.add(null);
        images.add(null);
        width += _animatedWidth(frames, emoteSize);
        continue;
      }
      if (image != null) {
        hasEmote = true;
        pieces.add(null);
        images.add(image);
        width += emoteSize * image.width / math.max(1, image.height);
        continue;
      }
      // A picture that failed (or a word) shows its code, as the chat list does.
      final text = switch (segment) {
        ChatTextSegment(:final text) => text,
        ChatEmoteSegment(:final alt) => alt,
      };
      final fill = layout(text, style);
      pieces.add((fill, outline == null ? null : layout(text, outline)));
      images.add(null);
      width += fill.width;
      textHeight = math.max(textHeight, fill.height);
    }
    final height = math.max(textHeight, hasEmote ? emoteSize : 0.0);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final imagePaint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromRGBO(0, 0, 0, ink.emoteAlpha);
    var x = 0.0;
    var slotIndex = 0;
    for (var i = 0; i < pieces.length; i++) {
      if (pieces[i] case (final fill, final stroke)) {
        final offset = Offset(x, (height - fill.height) / 2);
        stroke?.paint(canvas, offset);
        fill.paint(canvas, offset);
        x += fill.width;
        fill.dispose();
        stroke?.dispose();
      } else if (images[i] case final image?) {
        // A still emoticon (or its first frame), drawn into the picture.
        final w = emoteSize * image.width / math.max(1, image.height);
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          Rect.fromLTWH(x, (height - emoteSize) / 2, w, emoteSize),
          imagePaint,
        );
        x += w;
      } else {
        // An animated one: its place is reserved, its frames play in the
        // painter; the width it took here is the first frame's.
        final slot = slots[slotIndex++];
        final w = _animatedWidth(slot.frames, emoteSize);
        x += w;
      }
    }
    return _Rendered(recorder.endRecording(), width, height, animatedSlots: slots, retained: retained.toList());
  }

  /// The width an animated [frames] takes at [emoteSize] high (its first
  /// frame; every frame of one picture is the same size).
  double _animatedWidth(_EmoteFrames frames, double emoteSize) =>
      emoteSize * frames.first.width / math.max(1, frames.first.height);

  /// A gift in the gift look (A08.12), from the cache when the same words
  /// and picture were recorded in the same look. Its picture is drawn when
  /// it has loaded (the load starts here); until then the gift icon is,
  /// and the recording is not made again when it comes (D03.1 c6).
  _Rendered _renderGift(_Waiting waiting) {
    final look = widget.look;
    final message = waiting.message;
    final text = message.message.trim();
    final url = message.gift?.iconUrl?.toString() ?? '';
    _EmoteFrames? frames;
    ui.Image? image;
    if (url.isNotEmpty) {
      final icon = ChatEmoteSegment(url: url);
      if (_images.ready([icon])) {
        frames = _images.framesOf(icon);
        image = frames?.first;
      }
    }
    final ink = _Ink.gift(look);
    final tier = waiting.gift ?? LiveGiftTier.valuable;
    final key = (#gift, text, image == null ? '' : url, tier, ink, look.emoteSize, _bakeRatioKey);
    final rendered = _pictures.take(key, () => _recordGift(text, image, ink, look.emoteSize, tier, frames));
    _enqueueBake(rendered);
    return rendered;
  }

  _Rendered _recordGift(
    String text,
    ui.Image? image,
    _Ink ink,
    double iconSize,
    LiveGiftTier tier,
    _EmoteFrames? frames,
  ) {
    _records++;
    final style = ink.style();
    _lastStyle = style;
    final strokeColor = ink.strokeWidth > 0 && ink.strokeColor != null ? Color(ink.strokeColor!) : null;
    Paint outlinePaint(double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round
      ..color = strokeColor!;
    TextPainter layout(InlineSpan span) =>
        TextPainter(text: span, textDirection: TextDirection.ltr, maxLines: 1)..layout();
    final fill = layout(TextSpan(text: text, style: style));
    final outline = strokeColor == null
        ? null
        : layout(
            TextSpan(
              text: text,
              style: ink.style(outline: outlinePaint(ink.strokeWidth)),
            ),
          );
    // The gift icon (as the chat list's gift line) while the picture is not
    // there.
    const glyph = AppIcons.chatGift;
    final code = String.fromCharCode(glyph.codePoint);
    TextStyle glyphStyle({Paint? outline}) => TextStyle(
      fontFamily: glyph.fontFamily,
      package: glyph.fontPackage,
      fontSize: iconSize,
      height: 1,
      color: outline == null ? Color(ink.color) : null,
      foreground: outline,
    );
    final glyphFill = image == null ? layout(TextSpan(text: code, style: glyphStyle())) : null;
    final glyphOutline = image == null && strokeColor != null
        ? layout(
            TextSpan(
              text: code,
              style: glyphStyle(outline: outlinePaint(ink.strokeWidth)),
            ),
          )
        : null;
    final iconWidth = image == null
        ? glyphFill!.width
        : math.min(iconSize * 2, iconSize * image.width / math.max(1, image.height));
    final fontSize = ink.fontSize;
    final padX = fontSize * 0.5;
    final padY = fontSize * 0.1;
    final gap = fontSize * 0.3;
    final frame = giftFrameWidth(tier);
    final content = math.max(fill.height, iconSize);
    final width = padX * 2 + iconWidth + gap + fill.width;
    final height = content + padY * 2;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(frame / 2, frame / 2, width - frame, height - frame),
      Radius.circular(height / 2),
    );
    // The frame in the gift's gold, on the danmaku's outline so it reads on
    // a bright picture too.
    if (strokeColor != null) canvas.drawRRect(box, outlinePaint(frame + ink.strokeWidth * 2));
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = frame
        ..color = Color(ink.color),
    );
    if (image != null) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(padX, (height - iconSize) / 2, iconWidth, iconSize),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, ink.emoteAlpha),
      );
    } else {
      final at = Offset(padX, (height - glyphFill!.height) / 2);
      glyphOutline?.paint(canvas, at);
      glyphFill.paint(canvas, at);
    }
    final at = Offset(padX + iconWidth + gap, (height - fill.height) / 2);
    outline?.paint(canvas, at);
    fill.paint(canvas, at);
    for (final painter in [fill, ?outline, ?glyphFill, ?glyphOutline]) {
      painter.dispose();
    }
    return _Rendered(recorder.endRecording(), width, height, retained: [?frames]);
  }
}

/// The colours and font of a recorded message; equal inks share pictures.
@immutable
final class _Ink {
  const new({
    required this.fontSize,
    required this.fontWeight,
    required this.color,
    this.fontFamily,
    this.italic = false,
    this.letterSpacing,
    this.strokeColor,
    this.strokeWidth = 0,
    this.shadowColor,
    this.shadowBlur = 0,
    this.shadowOffset = 0,
    this.emoteAlpha = 1,
  });

  /// A platform message in [look]: the opacity goes into the colours, the
  /// outline's as its square root so a faint danmaku stays readable (3.x
  /// `resolveBarrageStrokeOpacity`).
  factory of(DanmakuLook look, Color color) {
    final opacity = look.opacity.clamp(0.0, 1.0);
    return _Ink(
      fontSize: look.fontSize,
      fontWeight: look.fontWeight,
      fontFamily: look.fontFamily,
      color: color.withValues(alpha: color.a * opacity).toARGB32(),
      strokeColor: look.stroke && look.strokeWidth > 0
          ? LivePalettes.danmakuStroke.withValues(alpha: math.sqrt(opacity)).toARGB32()
          : null,
      strokeWidth: look.stroke ? look.strokeWidth : 0,
      emoteAlpha: opacity,
    );
  }

  /// A platform's gift (A08.12): [LivePalettes.danmakuGift] at least
  /// semibold, with [look]'s outline, size, font and opacity.
  factory gift(DanmakuLook look) {
    final ink = _Ink.of(look, LivePalettes.danmakuGift);
    return _Ink(
      fontSize: ink.fontSize,
      fontWeight: math.max(600, ink.fontWeight),
      fontFamily: ink.fontFamily,
      color: ink.color,
      strokeColor: ink.strokeColor,
      strokeWidth: ink.strokeWidth,
      emoteAlpha: ink.emoteAlpha,
    );
  }

  /// A message composed here, in its own style (U.2k).
  factory local(LiveMessageStyle style, Color color) => _Ink(
    fontSize: style.fontSize,
    fontWeight: style.fontWeight,
    fontFamily: style.fontFamily,
    italic: style.italic,
    letterSpacing: style.letterSpacing,
    color: color.withValues(alpha: style.opacity).toARGB32(),
    strokeColor: style.showStroke && style.strokeWidth > 0 ? style.strokeColor : null,
    strokeWidth: style.showStroke ? style.strokeWidth : 0,
    shadowColor: style.showShadow ? Color(style.shadowColor).withValues(alpha: style.opacity).toARGB32() : null,
    shadowBlur: style.shadowBlur,
    shadowOffset: style.shadowOffset,
    emoteAlpha: style.opacity,
  );

  final double fontSize;
  final int fontWeight;
  final String? fontFamily;
  final bool italic;
  final double? letterSpacing;
  final int color;
  final int? strokeColor;
  final double strokeWidth;
  final int? shadowColor;
  final double shadowBlur;
  final double shadowOffset;
  final double emoteAlpha;

  /// The fill's text style (3.x: a text box 1.15 × the font size), or the
  /// [outline]'s.
  TextStyle style({Paint? outline}) => TextStyle(
    fontSize: fontSize,
    fontWeight: FontWeight.values[((fontWeight ~/ 100) - 1).clamp(0, 8)],
    fontFamily: fontFamily,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    letterSpacing: letterSpacing,
    height: 1.15,
    color: outline == null ? Color(color) : null,
    foreground: outline,
    shadows: shadowColor == null || outline != null
        ? null
        : [Shadow(color: Color(shadowColor!), blurRadius: shadowBlur, offset: Offset(shadowOffset, shadowOffset))],
  );

  @override
  bool operator ==(Object other) =>
      other is _Ink &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.fontFamily == fontFamily &&
      other.italic == italic &&
      other.letterSpacing == letterSpacing &&
      other.color == color &&
      other.strokeColor == strokeColor &&
      other.strokeWidth == strokeWidth &&
      other.shadowColor == shadowColor &&
      other.shadowBlur == shadowBlur &&
      other.shadowOffset == shadowOffset &&
      other.emoteAlpha == emoteAlpha;

  @override
  int get hashCode => Object.hash(
    fontSize,
    fontWeight,
    fontFamily,
    italic,
    letterSpacing,
    color,
    strokeColor,
    strokeWidth,
    shadowColor,
    shadowBlur,
    shadowOffset,
    emoteAlpha,
  );
}

/// One animated emoticon's place inside a recorded message: where it is drawn
/// ([xOffset] from the left, centred on the line) and the frames it plays.
/// The frames are owned by [_EmoteImages] (shared per address, LRU); a
/// message only references them.
final class _AnimatedSlot {
  new(this.xOffset, this.emoteSize, this.frames, double emoteAlpha, {this.yOffset})
    : width = emoteSize * frames.first.width / math.max(1, frames.first.height),
      color = Color.fromRGBO(0, 0, 0, emoteAlpha),
      // Every frame of one picture is the same size, so the source rect is
      // the picture's, worked out once and not per painted frame.
      source = Rect.fromLTWH(0, 0, frames.first.width.toDouble(), frames.first.height.toDouble());

  final double xOffset;
  final double? yOffset;
  final double emoteSize;
  final _EmoteFrames frames;

  _AnimatedSlot withYOffset(double y) => _AnimatedSlot(xOffset, emoteSize, frames, color.a, yOffset: y);

  /// The alpha it draws at, and its width ([emoteSize] high): worked out
  /// once instead of on every painted frame.
  final Color color;
  final double width;

  /// The whole first frame, the rect every frame is drawn from.
  final Rect source;

  /// The size it draws at, scaled to [emoteSize] high.
  (double, double) size() => (width, emoteSize);
}

/// A recorded message, shared by the danmaku showing it. Still pictures and
/// the words are drawn into [picture]; the animated ones play their frames in
/// the painter ([animatedSlots]), each on its own period.
///
/// A message may also be baked into a GPU bitmap ([_image]). The recording
/// stays alongside it until [_free] disposes both: a frame still being
/// rasterized may replay it, and a message that cannot be baked keeps drawing
/// it for good.
final class _Rendered {
  new(this._picture, this.width, this.height, {this.animatedSlots = const [], this.retained = const []}) {
    // The frames stay while this message may still be drawn (its pictures
    // are dropped from the emoticon cache far sooner, 64 pictures to 96
    // messages): a released frame would crash `drawImageRect`.
    for (final frames in retained) {
      frames.retain();
    }
  }

  /// The vector recording; the bitmap ([_image]) draws the message once it
  /// lands, and both are freed together.
  ui.Picture? _picture;
  final double width;
  final double height;

  /// The animated emoticons, left to right; empty when the message holds none.
  final List<_AnimatedSlot> animatedSlots;
  final List<_EmoteFrames> retained;

  /// The baked GPU bitmap; null while the vector [picture] draws the message.
  ui.Image? _image;

  /// The bitmap's claim on the shared budget, given back by [_free].
  _BakeReservation? _reservation;

  /// Whether the recording may still be baked: false for a message over the
  /// size limits or after a failed bake.
  bool _bakeable = true;

  /// A bake is in flight: the [picture] stays until it is confirmed.
  bool _baking = false;

  /// The message is already waiting in the bake queue.
  bool _queuedForBake = false;

  int _users = 0;
  bool _cached = true;
  bool _freed = false;

  /// Whether the message draws its baked bitmap now.
  bool get baked => _image != null;

  /// The baked bitmap, or null while the vector recording draws it.
  ui.Image? get image => _image;

  /// The vector recording (kept for the message's lifetime).
  ui.Picture? get picture => _picture;

  /// Whether a bake may still be started for this message.
  bool get bakeable => _bakeable;

  /// Whether a bake is in flight.
  bool get baking => _baking;

  /// Whether the message was freed (its pictures must not be used again).
  bool get freed => _freed;

  /// How many danmaku draw this message now.
  int get users => _users;

  /// Frees the bitmap, the budget claim, the recording and the frames, once.
  /// A later `release` or `evict` must not dispose them again.
  void _free() {
    if (_freed) return;
    _freed = true;
    _image?.dispose();
    _image = null;
    _reservation?.release();
    _reservation = null;
    _picture?.dispose();
    _picture = null;
    for (final frames in retained) {
      frames.release();
    }
  }

  void release() {
    if (_users > 0) _users--;
    if (_users <= 0 && !_cached) _free();
  }

  void evict() {
    _cached = false;
    if (_users <= 0) _free();
  }
}

/// The recorded messages, in two generations: [_recent] holds the ones used
/// most recently and [_older] the ones demoted from it. A message back again
/// is taken from either and put at the front of [_recent], so a burst of
/// never-seen messages has to push [_recent] down and [_older] out before the
/// messages drawn again and again lose their recording.
///
/// How many are held follows "同屏最大弹幕条数": two for each message the
/// setting allows on the screen (3.x kept 96 for the default 48), so raising
/// it keeps more of them and lowering it gives the memory back.
final class _Pictures {
  new(int capacity) {
    resize(capacity);
  }

  /// Three quarters of the pictures, the ones drawn most recently.
  int _recent = 0;

  /// The rest: demoted ones, still given a look-in.
  int _older = 0;

  /// The most pictures held at once.
  int get capacity => _recent + _older;

  final LinkedHashMap<Object, _Rendered> _recentMap = LinkedHashMap();
  final LinkedHashMap<Object, _Rendered> _olderMap = LinkedHashMap();

  /// Takes a new capacity, keeping the three-quarters warm split. Shrinking
  /// demotes the oldest of [_recentMap] and drops the coldest of
  /// [_olderMap], never `dispose`ing a picture the screen still draws.
  void resize(int capacity) {
    _recent = capacity * 3 ~/ 4;
    _older = capacity - _recent;
    while (_recentMap.length > _recent) {
      final oldest = _recentMap.keys.first;
      _olderMap[oldest] = _recentMap.remove(oldest)!;
    }
    _trimOlder();
  }

  _Rendered take(Object key, _Rendered Function() record) {
    var rendered = _recentMap.remove(key);
    if (rendered == null) {
      rendered = _olderMap.remove(key) ?? record();
      _recentMap[key] = rendered;
      while (_recentMap.length > _recent) {
        final oldest = _recentMap.keys.first;
        _olderMap[oldest] = _recentMap.remove(oldest)!;
        _trimOlder();
      }
    } else {
      _recentMap[key] = rendered;
    }
    rendered._users++;
    return rendered;
  }

  void _trimOlder() {
    while (_olderMap.length > _older) {
      // The ones still on the screen are being drawn this second: recording
      // one of them again is a picture more, not one less.
      Object? victim;
      for (final key in _olderMap.keys) {
        if (_olderMap[key]!._users == 0) {
          victim = key;
          break;
        }
      }
      victim ??= _olderMap.keys.first;
      _olderMap.remove(victim)!.evict();
    }
  }

  /// Drops baked messages nobody draws, coldest first, until [bytes] fits in
  /// [budget]. Returns whether it fits now. Entries on screen are skipped:
  /// the screen still draws them, so their bytes stay accounted for.
  bool makeRoomFor(_BitmapBudget budget, int bytes) {
    if (budget.fits(bytes)) return true;
    for (final map in [_olderMap, _recentMap]) {
      for (final key in map.keys.toList()) {
        if (budget.fits(bytes)) return true;
        final rendered = map[key];
        if (rendered == null || rendered.users > 0 || !rendered.baked) continue;
        map.remove(key);
        rendered.evict();
      }
    }
    return budget.fits(bytes);
  }

  void dispose() {
    for (final rendered in [..._recentMap.values, ..._olderMap.values]) {
      rendered.evict();
    }
    _recentMap.clear();
    _olderMap.clear();
  }
}
