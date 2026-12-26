import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Which danmaku picture [DanmakuIcon] shows.
enum DanmakuIconKind {
  /// Danmaku on the video are shown.
  on('assets/images/video/danmu_open.svg'),

  /// Danmaku on the video are hidden.
  off('assets/images/video/danmu_close.svg'),

  /// The danmaku settings.
  settings('assets/images/video/danmu_setting.svg');

  new(this.asset);

  /// Legacy asset path retained for compatibility metadata.
  final String asset;
}

/// Crisp vector danmaku icon for video control bars, drawn via [CustomPainter]
/// at uniform linear stroke weight (`1.65 px` on a 24 px viewBox) with soft
/// blurred shadows matching `OnVideoColors.shadows`.
class DanmakuIcon extends StatelessWidget {
  /// Creates the picture of [kind].
  const new(this.kind, {this.size, this.color, this.semanticLabel, super.key});

  /// Which picture.
  final DanmakuIconKind kind;

  /// The size; the icon theme's (else 24) by default.
  final double? size;

  /// The colour; the icon theme's by default.
  final Color? color;

  /// What a screen reader says.
  final String? semanticLabel;

  /// The package name retained for compatibility.
  static const String package = 'live_ui';

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 24;
    final ink = color ?? theme.color ?? const Color(0xFFFFFFFF);
    final shadows = theme.shadows;
    return Semantics(
      label: semanticLabel,
      image: semanticLabel != null,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: side,
        child: CustomPaint(
          painter: _DanmakuIconPainter(kind: kind, color: ink, shadows: shadows),
        ),
      ),
    );
  }
}

class _DanmakuIconPainter extends CustomPainter {
  const new({required this.kind, required this.color, this.shadows});

  final DanmakuIconKind kind;
  final Color color;
  final List<Shadow>? shadows;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;

    final scale = side / 24;
    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      ..scale(scale, scale);

    final shadowList = shadows;
    if (shadowList != null && shadowList.isNotEmpty) {
      for (final s in shadowList) {
        canvas
          ..save()
          ..translate(s.offset.dx / scale, s.offset.dy / scale);
        final shadowPaint = Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.75
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true;
        if (s.blurRadius > 0) {
          shadowPaint.maskFilter = MaskFilter.blur(BlurStyle.normal, (s.blurRadius / scale) * 0.45);
        }
        _drawGlyph(canvas, shadowPaint);
        canvas.restore();
      }
    }

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    _drawGlyph(canvas, paint);

    canvas.restore();
  }

  void _drawGlyph(Canvas canvas, Paint paint) {
    // Classic twin TV antennas.
    canvas
      ..drawLine(const Offset(8.2, 2.8), const Offset(10.2, 5.2), paint)
      ..drawLine(const Offset(15.8, 2.8), const Offset(13.8, 5.2), paint);

    // Rounded screen frame with open bottom-right corner for the status badge.
    final frame = Path()
      ..moveTo(11.2, 19.6)
      ..lineTo(5.6, 19.6)
      ..quadraticBezierTo(2.8, 19.6, 2.8, 16.8)
      ..lineTo(2.8, 8.2)
      ..quadraticBezierTo(2.8, 5.4, 5.6, 5.4)
      ..lineTo(18.4, 5.4)
      ..quadraticBezierTo(21.2, 5.4, 21.2, 8.2)
      ..lineTo(21.2, 11.4);
    canvas.drawPath(frame, paint);

    // Three staggered flying danmaku bars inside the screen (crisp at 16-24 px).
    final barPaint = Paint()
      ..color = paint.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true
      ..maskFilter = paint.maskFilter;
    canvas
      ..drawLine(const Offset(6.2, 9.2), const Offset(11.6, 9.2), barPaint)
      ..drawLine(const Offset(14.2, 9.2), const Offset(17.8, 9.2), barPaint)
      ..drawLine(const Offset(6.2, 12.6), const Offset(14.6, 12.6), barPaint)
      ..drawLine(const Offset(6.2, 16), const Offset(10.6, 16), barPaint);

    // Distinct bottom-right status indicator.
    switch (kind) {
      case DanmakuIconKind.on:
        final check = Path()
          ..moveTo(13.8, 18.2)
          ..lineTo(16.2, 20.6)
          ..lineTo(21.2, 15.2);
        canvas.drawPath(check, paint);
      case DanmakuIconKind.off:
        const center = Offset(17.6, 17.6);
        const radius = 3.7;
        canvas
          ..drawCircle(center, radius, paint)
          ..drawLine(const Offset(15.1, 15.1), const Offset(20.1, 20.1), paint);
      case DanmakuIconKind.settings:
        const center = Offset(17.6, 17.6);
        final hex = Path();
        for (var i = 0; i < 6; i++) {
          final angle = (math.pi / 3) * i - math.pi / 6;
          final pt = Offset(center.dx + 3.8 * math.cos(angle), center.dy + 3.8 * math.sin(angle));
          if (i == 0) {
            hex.moveTo(pt.dx, pt.dy);
          } else {
            hex.lineTo(pt.dx, pt.dy);
          }
        }
        hex.close();
        canvas
          ..drawPath(hex, paint)
          ..drawCircle(center, 1.35, paint);
    }
  }

  @override
  bool shouldRepaint(_DanmakuIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color || oldDelegate.shadows != shadows;
}
