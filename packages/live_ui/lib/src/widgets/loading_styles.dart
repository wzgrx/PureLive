import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// PureLive v6.0 native `CustomPainter` loading styles (8 curated loaders,
/// zero third-party spinner runtime overhead, 100% reduced-motion compliant).
///
/// Legacy 3.x persisted style IDs remain 100% backward-compatible: [normalize]
/// and [build] map every historical style key cleanly onto the closest of the
/// 8 curated native loaders so saved user settings never break.
abstract final class LoadingStyles {
  /// The default style key ("默认圆环" / Minimal Sweep Ring).
  static const String defaultKey = 'default';

  /// The 8 curated native loading style keys.
  static const List<String> keys = [
    defaultKey,
    'threeBounce',
    'wave',
    'orbit',
    'ripple',
    'fadingGrid',
    'waveSpinner',
    'beat',
  ];

  static const Set<String> _curated = {
    defaultKey,
    'threeBounce',
    'wave',
    'orbit',
    'ripple',
    'fadingGrid',
    'waveSpinner',
    'beat',
  };

  /// Maps every legacy 3.x style ID onto one of the 8 curated native styles so
  /// persisted user settings migrate seamlessly without falling back randomly.
  static const Map<String, String> _legacyAliases = {
    // Sweep / ring / circular spinners -> default
    'ring': defaultKey,
    'dualRing': defaultKey,
    'rotatingCircle': defaultKey,
    'spinningCircle': defaultKey,
    'discreteCircular': defaultKey,
    'circleStrokeSpin': defaultKey,
    'ballClipRotate': defaultKey,
    'semiCircleSpin': defaultKey,
    'ballSpinFadeLoader': defaultKey,
    'lineSpinFadeLoader': defaultKey,
    'circle': defaultKey,
    'fadingCircle': defaultKey,
    // Three-dot / horizontal / bounce dots -> threeBounce
    'threeInOut': 'threeBounce',
    'waveDots': 'threeBounce',
    'staggeredDotsWave': 'threeBounce',
    'progressiveDots': 'threeBounce',
    'horizontalRotatingDots': 'threeBounce',
    'newtonCradle': 'threeBounce',
    'stretchedDots': 'threeBounce',
    'bouncingBall': 'threeBounce',
    'fallingDot': 'threeBounce',
    'ballPulse': 'threeBounce',
    'ballPulseSync': 'threeBounce',
    'ballPulseRise': 'threeBounce',
    'ballBeat': 'threeBounce',
    'flickr': 'threeBounce',
    // Equalizer / bars / lines -> wave
    'pianoWave': 'wave',
    'spinningLines': 'wave',
    'lineScale': 'wave',
    'lineScaleParty': 'wave',
    'lineScalePulseOut': 'wave',
    'lineScalePulseOutRapid': 'wave',
    'audioEqualizer': 'wave',
    // Orbiting / rotating satellites -> orbit
    'chasingDots': 'orbit',
    'twistingDots': 'orbit',
    'threeRotatingDots': 'orbit',
    'fourRotatingDots': 'orbit',
    'ballRotate': 'orbit',
    'ballRotateChase': 'orbit',
    'ballZigZag': 'orbit',
    'ballZigZagDeflect': 'orbit',
    'ballTrianglePath': 'orbit',
    'ballTrianglePathColored': 'orbit',
    'ballTrianglePathColoredFilled': 'orbit',
    'dotsTriangle': 'orbit',
    'halfTriangleDot': 'orbit',
    'pacman': 'orbit',
    // Ripples / breathing rings -> ripple
    'pulse': 'ripple',
    'doubleBounce': 'ripple',
    'inkDrop': 'ripple',
    'ballScale': 'ripple',
    'ballScaleMultiple': 'ripple',
    'ballScaleRipple': 'ripple',
    'ballScaleRippleMultiple': 'ripple',
    // Grid / cubes / squares -> fadingGrid
    'rotatingPlain': 'fadingGrid',
    'wanderingCubes': 'fadingGrid',
    'fadingFour': 'fadingGrid',
    'fadingCube': 'fadingGrid',
    'cubeGrid': 'fadingGrid',
    'foldingCube': 'fadingGrid',
    'squareCircle': 'fadingGrid',
    'dancingSquare': 'fadingGrid',
    'pulsingGrid': 'fadingGrid',
    'hexagonDots': 'fadingGrid',
    'ballGridPulse': 'fadingGrid',
    'ballGridBeat': 'fadingGrid',
    'squareSpin': 'fadingGrid',
    'cubeTransition': 'fadingGrid',
    'triangleSkewSpin': 'fadingGrid',
    'hourGlass': 'fadingGrid',
    'pouringHourGlass': 'fadingGrid',
    'pouringHourGlassRefined': 'fadingGrid',
    // Signal arcs / multi-arc spinners -> waveSpinner
    'threeArchedCircle': 'waveSpinner',
    'twoRotatingArc': 'waveSpinner',
    'ballClipRotatePulse': 'waveSpinner',
    'ballClipRotateMultiple': 'waveSpinner',
    // Heartbeat / pulse line -> beat
    'pumpingHeart': 'beat',
  };

  /// Returns [key] when it names a curated native style, maps legacy 3.x IDs
  /// onto their curated native equivalent, or returns [defaultKey] for unknown
  /// values.
  static String normalize(String key) {
    final trimmed = key.trim();
    if (_curated.contains(trimmed)) return trimmed;
    if (_legacyAliases[trimmed] case final mapped?) return mapped;
    return defaultKey;
  }

  /// Builds the native `CustomPainter` loader for [key] in [color] at [size]
  /// logical pixels, respecting [MediaQuery.disableAnimationsOf].
  static Widget build(String key, {required Color color, required double size, required ColorScheme colors}) {
    final resolved = normalize(key);
    return switch (resolved) {
      defaultKey => DefaultLoadingIndicator(color: color, size: size),
      'threeBounce' => _NativeLoadingIndicator(
        styleKey: resolved,
        color: color,
        secondaryColor: colors.secondary,
        size: size,
        duration: const Duration(milliseconds: 1200),
        staticProgress: 0.35,
      ),
      'wave' => _NativeLoadingIndicator(
        styleKey: resolved,
        color: color,
        secondaryColor: colors.secondary,
        size: size,
        duration: const Duration(milliseconds: 1100),
        staticProgress: 0.30,
      ),
      'orbit' => _NativeLoadingIndicator(
        styleKey: resolved,
        color: color,
        secondaryColor: colors.secondary,
        size: size,
        duration: const Duration(milliseconds: 1400),
        staticProgress: 0.15,
      ),
      'ripple' => _NativeLoadingIndicator(
        styleKey: resolved,
        color: color,
        secondaryColor: colors.secondary,
        size: size,
        duration: const Duration(milliseconds: 1500),
        staticProgress: 0.42,
      ),
      'fadingGrid' => _NativeLoadingIndicator(
        styleKey: resolved,
        color: color,
        secondaryColor: colors.secondary,
        size: size,
        duration: const Duration(milliseconds: 1200),
        staticProgress: 0.35,
      ),
      'waveSpinner' => _NativeLoadingIndicator(
        styleKey: resolved,
        color: color,
        secondaryColor: colors.secondary,
        size: size,
        duration: const Duration(milliseconds: 1100),
        staticProgress: 0.20,
      ),
      'beat' => _NativeLoadingIndicator(
        styleKey: resolved,
        color: color,
        secondaryColor: colors.secondary,
        size: size,
        duration: const Duration(milliseconds: 1300),
        staticProgress: 0.55,
      ),
      _ => DefaultLoadingIndicator(color: color, size: size),
    };
  }
}

/// The default spinner: a ring with a fading sweep, turning once a second.
///
/// Repaints inside its own [RepaintBoundary] using a single sweep-gradient
/// stroke (no offscreen `ShaderMask`), and pauses cleanly when reduced motion
/// ([MediaQuery.disableAnimationsOf]) is enabled.
class DefaultLoadingIndicator extends StatefulWidget {
  /// Creates the spinner.
  const new({required this.color, required this.size, super.key});

  /// Ring colour.
  final Color color;

  /// Diameter.
  final double size;

  @override
  State<DefaultLoadingIndicator> createState() => _DefaultLoadingIndicatorState();
}

class _DefaultLoadingIndicatorState extends State<DefaultLoadingIndicator> with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(duration: const Duration(seconds: 1), vsync: this);

  @override
  void initState() {
    super.initState();
    _rotation.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _rotation
        ..stop()
        ..value = 0.25;
    } else if (!_rotation.isAnimating) {
      _rotation.repeat();
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: RotationTransition(
        turns: _rotation,
        child: CustomPaint(size: Size.square(widget.size), painter: _LoadingRing(widget.color)),
      ),
    );
  }
}

/// The default spinner's ring: 3.5 wide inside its box, fading from [color]
/// to 10% along a sweep.
class _LoadingRing extends CustomPainter {
  const new(this.color);

  final Color color;

  static const double _width = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width
      ..shader = SweepGradient(
        colors: [color, color.withValues(alpha: 0.1)],
        stops: const [0.0, 0.85],
      ).createShader(box);
    canvas.drawCircle(box.center, (size.shortestSide - _width) / 2, paint);
  }

  @override
  bool shouldRepaint(_LoadingRing oldDelegate) => oldDelegate.color != color;
}

class _NativeLoadingIndicator extends StatefulWidget {
  const new({
    required this.styleKey,
    required this.color,
    required this.secondaryColor,
    required this.size,
    required this.duration,
    required this.staticProgress,
  });

  final String styleKey;
  final Color color;
  final Color secondaryColor;
  final double size;
  final Duration duration;
  final double staticProgress;

  @override
  State<_NativeLoadingIndicator> createState() => _NativeLoadingIndicatorState();
}

class _NativeLoadingIndicatorState extends State<_NativeLoadingIndicator> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(duration: widget.duration, vsync: this);

  @override
  void initState() {
    super.initState();
    _controller.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _controller
        ..stop()
        ..value = widget.staticProgress;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _NativeLoadingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
      if (_controller.isAnimating) _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      key: ValueKey('native-loader-${widget.styleKey}'),
      size: Size.square(widget.size),
      painter: _NativeLoaderPainter(
        styleKey: widget.styleKey,
        color: widget.color,
        secondaryColor: widget.secondaryColor,
        progress: _controller,
      ),
    ),
  );
}

class _NativeLoaderPainter extends CustomPainter {
  new({required this.styleKey, required this.color, required this.secondaryColor, required this.progress})
    : super(repaint: progress);

  final String styleKey;
  final Color color;
  final Color secondaryColor;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    switch (styleKey) {
      case 'threeBounce':
        _paintThreeBounce(canvas, size, t);
      case 'wave':
        _paintWave(canvas, size, t);
      case 'orbit':
        _paintOrbit(canvas, size, t);
      case 'ripple':
        _paintRipple(canvas, size, t);
      case 'fadingGrid':
        _paintFadingGrid(canvas, size, t);
      case 'waveSpinner':
        _paintSignalArcs(canvas, size, t);
      case 'beat':
        _paintBeat(canvas, size, t);
    }
  }

  void _paintThreeBounce(Canvas canvas, Size size, double t) {
    final s = size.shortestSide;
    final maxRadius = s * 0.135;
    final cy = size.height / 2;
    final spacing = s * 0.30;
    final cx = size.width / 2;
    for (var i = 0; i < 3; i++) {
      final phase = (t - i * 0.16) * 2 * math.pi;
      final wave = (math.sin(phase) + 1) / 2;
      final r = maxRadius * (0.52 + 0.48 * wave);
      final alpha = 0.35 + 0.65 * wave;
      canvas.drawCircle(
        Offset(cx + (i - 1) * spacing, cy),
        r,
        Paint()..color = color.withValues(alpha: color.a * alpha),
      );
    }
  }

  void _paintWave(Canvas canvas, Size size, double t) {
    final s = size.shortestSide;
    const count = 5;
    final barWidth = math.max<double>(2, s * 0.10);
    final gap = s * 0.085;
    final totalWidth = count * barWidth + (count - 1) * gap;
    final startX = (size.width - totalWidth) / 2;
    final cy = size.height / 2;
    final maxH = s * 0.72;
    final minH = s * 0.22;
    final radius = Radius.circular(barWidth / 2);
    for (var i = 0; i < count; i++) {
      final phase = (t - i * 0.12) * 2 * math.pi;
      final wave = (math.sin(phase) + 1) / 2;
      final h = minH + (maxH - minH) * wave;
      final alpha = 0.45 + 0.55 * wave;
      final x = startX + i * (barWidth + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, cy - h / 2, barWidth, h), radius),
        Paint()..color = color.withValues(alpha: color.a * alpha),
      );
    }
  }

  void _paintOrbit(Canvas canvas, Size size, double t) {
    final s = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final trackRadius = s * 0.36;
    final stroke = math.max(1.25, s * 0.055);
    canvas.drawCircle(
      center,
      trackRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = color.withValues(alpha: color.a * 0.22),
    );
    final angle = t * 2 * math.pi;
    final dotR = math.max<double>(2, s * 0.11);
    final p1 = Offset(center.dx + trackRadius * math.cos(angle), center.dy + trackRadius * math.sin(angle));
    final p2 = Offset(
      center.dx + trackRadius * math.cos(angle + math.pi),
      center.dy + trackRadius * math.sin(angle + math.pi),
    );
    canvas
      ..drawCircle(p1, dotR, Paint()..color = color)
      ..drawCircle(p2, dotR * 0.78, Paint()..color = secondaryColor.withValues(alpha: 0.85));
  }

  void _paintRipple(Canvas canvas, Size size, double t) {
    final s = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = s * 0.44;
    final stroke = math.max(1.5, s * 0.075);
    for (var i = 0; i < 2; i++) {
      final local = (t + i * 0.5) % 1.0;
      final eased = Curves.easeOut.transform(local);
      final r = s * 0.12 + (maxR - s * 0.12) * eased;
      final alpha = (1 - eased).clamp(0.0, 1.0);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = color.withValues(alpha: color.a * alpha),
      );
    }
  }

  void _paintFadingGrid(Canvas canvas, Size size, double t) {
    final s = size.shortestSide;
    final cell = s * 0.29;
    final gap = s * 0.12;
    final total = cell * 2 + gap;
    final ox = (size.width - total) / 2;
    final oy = (size.height - total) / 2;
    final corner = Radius.circular(math.max(2, cell * 0.28));
    const delays = [0.0, 0.25, 0.75, 0.50];
    var idx = 0;
    for (var row = 0; row < 2; row++) {
      for (var col = 0; col < 2; col++) {
        final phase = (t - delays[idx++]) * 2 * math.pi;
        final wave = (math.sin(phase) + 1) / 2;
        final scale = 0.78 + 0.22 * wave;
        final w = cell * scale;
        final cx = ox + col * (cell + gap) + cell / 2;
        final cy = oy + row * (cell + gap) + cell / 2;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, cy), width: w, height: w), corner),
          Paint()..color = color.withValues(alpha: color.a * (0.28 + 0.72 * wave)),
        );
      }
    }
  }

  void _paintSignalArcs(Canvas canvas, Size size, double t) {
    final s = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = math.max(1.8, s * 0.085);
    final baseAngle = t * 2 * math.pi;
    final outerR = s * 0.40;
    final innerR = s * 0.24;
    final outerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..color = color;
    final innerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: color.a * 0.55);
    canvas
      ..drawArc(Rect.fromCircle(center: center, radius: outerR), baseAngle, math.pi * 0.65, false, outerPaint)
      ..drawArc(Rect.fromCircle(center: center, radius: outerR), baseAngle + math.pi, math.pi * 0.65, false, outerPaint)
      ..drawArc(Rect.fromCircle(center: center, radius: innerR), -baseAngle + 0.4, math.pi * 0.55, false, innerPaint)
      ..drawArc(
        Rect.fromCircle(center: center, radius: innerR),
        -baseAngle + math.pi + 0.4,
        math.pi * 0.55,
        false,
        innerPaint,
      )
      ..drawCircle(center, stroke * 0.7, Paint()..color = color);
  }

  void _paintBeat(Canvas canvas, Size size, double t) {
    final s = size.shortestSide;
    final ox = (size.width - s) / 2;
    final oy = (size.height - s) / 2;
    final stroke = math.max(1.8, s * 0.08);
    // Clean ECG polyline normalised to [0, 1] x [0, 1].
    const points = <Offset>[
      Offset(0.08, 0.52),
      Offset(0.28, 0.52),
      Offset(0.36, 0.36),
      Offset(0.45, 0.72),
      Offset(0.55, 0.20),
      Offset(0.65, 0.62),
      Offset(0.73, 0.52),
      Offset(0.92, 0.52),
    ];
    final path = Path()..moveTo(ox + points.first.dx * s, oy + points.first.dy * s);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(ox + points[i].dx * s, oy + points[i].dy * s);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke
        ..color = color.withValues(alpha: color.a * 0.26),
    );
    final metrics = path.computeMetrics();
    for (final metric in metrics) {
      final len = metric.length;
      final segLen = len * 0.42;
      final head = t * (len + segLen);
      final start = (head - segLen).clamp(0, len).toDouble();
      final end = head.clamp(0, len).toDouble();
      if (end > start) {
        final active = metric.extractPath(start, end);
        canvas.drawPath(
          active,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = stroke
            ..color = color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _NativeLoaderPainter oldDelegate) =>
      oldDelegate.styleKey != styleKey ||
      oldDelegate.color != color ||
      oldDelegate.secondaryColor != secondaryColor ||
      oldDelegate.progress != progress;
}
