import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'interaction_64.dart';
import 'motion_64.dart';
import 'motion_policy64.dart';
import 'number_parts64.dart';

/// High-craft rolling numeric display built cleanly on [NumberParts64] and
/// [MotionPolicy64]:
/// - Single [AnimationController] + single [CustomPainter] with one clip rect
///   (ZERO per-column [ShaderMask] or multi-`saveLayer` overhead).
/// - Enforces [FontFeature.tabularFigures] so fixed `pre`/`post` suffixes
///   (`%`, `万`, `Mbps`, etc.) never jitter horizontally.
/// - RTL-keyed integer wheels (`int:0`, `int:1`, ...) and LTR fraction wheels.
/// - 300ms trailing-edge throttle guaranteeing the final value always lands.
/// - Instant snap on unit change (`9,999 -> 1.0万`), `ink`, `reducedMotion`,
///   `!TickerMode`, or inactive app lifecycle (with zero replay on resume).
/// - Single [Semantics] node exposing the full formatted text.
class NumberFlow64 extends StatefulWidget {
  const NumberFlow64({
    super.key,
    required this.text,
    this.numericValue,
    this.style,
    this.trend,
    this.throttle = const Duration(milliseconds: 300),
    this.duration = const Duration(milliseconds: 280),
    this.crispDuration = const Duration(milliseconds: 185),
    this.semanticLabel,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final double? numericValue;
  final TextStyle? style;
  final int? trend;
  final Duration throttle;
  final Duration duration;
  final Duration crispDuration;
  final String? semanticLabel;
  final TextAlign textAlign;

  @override
  State<NumberFlow64> createState() => NumberFlow64State();
}

class NumberFlow64State extends State<NumberFlow64>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  late NumberParts64 _latestRequested;
  late NumberParts64 _displayed;
  late NumberTransition64 _transition;
  late MotionResumeGate64<NumberParts64> _resumeGate;
  NumberThrottle64<NumberParts64>? _throttle;
  bool _appActive = true;
  bool _initializedPolicy = false;

  _GlyphMetrics64? _metrics;

  /// Current rendered parts (useful for diagnostics and deterministic tests).
  NumberParts64 get displayedParts => _displayed;

  /// Active transition metadata (useful for diagnostics and deterministic tests).
  NumberTransition64 get currentTransition => _transition;

  /// True while the digit wheel animation is actively ticking.
  bool get isAnimating => _controller.isAnimating;

  /// Resolved x-offset of the `post` suffix at the current animation frame.
  double get currentPostOffsetX => _metrics == null
      ? 0.0
      : _NumberFlowPainter64.computeLayout(
          metrics: _metrics!,
          transition: _transition,
          progress: _effectiveProgress(),
        ).postX;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appActive = lifecycle == null || lifecycle == AppLifecycleState.resumed;

    _latestRequested = NumberParts64.parse(
      widget.text,
      numericValue: widget.numericValue,
    );
    _displayed = _latestRequested;
    _transition = NumberParts64.diff(_displayed, _displayed);
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _resumeGate = MotionResumeGate64<NumberParts64>(
      value: _displayed,
      policy: const MotionPolicy64(profile: MotionProfile64.spring),
    );
    _rebuildThrottle();
  }

  void _rebuildThrottle() {
    _throttle?.dispose();
    _throttle = widget.throttle > Duration.zero
        ? NumberThrottle64<NumberParts64>(
            minInterval: widget.throttle,
            onEmit: _applyTarget,
          )
        : null;
  }

  MotionPolicy64 _resolvePolicy(BuildContext context) {
    final cfg = InteractionConfig64.of(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    return MotionPolicy64(
      profile: cfg.motionProfile,
      reducedMotion: cfg.reducedMotion,
      tickerEnabled: tickerEnabled,
      appActive: _appActive,
    );
  }

  void _syncPolicy(MotionPolicy64 nextPolicy) {
    final plan = _resumeGate.setPolicy(nextPolicy);
    if (plan.shouldCancelActive) {
      _throttle?.cancel();
      _controller.stop();
      _controller.value = 1.0;
      if (_displayed != _latestRequested) {
        _displayed = _latestRequested;
        _transition = NumberParts64.diff(_displayed, _displayed);
      }
      if (mounted) setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final policy = _resolvePolicy(context);
    if (!_initializedPolicy) {
      _initializedPolicy = true;
      _resumeGate = MotionResumeGate64<NumberParts64>(
        value: _displayed,
        policy: policy,
      );
    } else {
      _syncPolicy(policy);
    }
    _refreshMetrics(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final nextActive = state == AppLifecycleState.resumed;
    if (_appActive == nextActive) return;
    _appActive = nextActive;
    if (mounted) {
      _syncPolicy(_resolvePolicy(context));
    }
  }

  @override
  void didUpdateWidget(covariant NumberFlow64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    final throttleChanged = oldWidget.throttle != widget.throttle;
    final hadPending = _throttle?.hasPending ?? false;
    if (throttleChanged) {
      _rebuildThrottle();
    }
    if (oldWidget.style != widget.style) {
      _refreshMetrics(context);
    }

    final nextParts = NumberParts64.parse(
      widget.text,
      numericValue: widget.numericValue,
    );
    final valueChanged = nextParts != _latestRequested;
    if (valueChanged) {
      _latestRequested = nextParts;
    }

    final needsFlush =
        throttleChanged && (hadPending || _displayed != _latestRequested);
    if (!valueChanged && !needsFlush) return;

    final policy = _resolvePolicy(context);
    if (policy.snaps || _throttle == null) {
      _throttle?.cancel();
      _applyTarget(_latestRequested);
    } else {
      _throttle!.add(_latestRequested);
    }
  }

  void _applyTarget(NumberParts64 nextParts) {
    if (!mounted) return;
    final policy = _resolvePolicy(context);
    final transition = NumberParts64.diff(
      _displayed,
      nextParts,
      trendOverride: widget.trend,
    );
    final plan = _resumeGate.setTarget(
      nextParts,
      policy,
      springDuration: widget.duration,
      crispDuration: widget.crispDuration,
    );

    _displayed = nextParts;
    if (transition.shouldInstantReplace || !plan.shouldAnimate) {
      _controller.stop();
      _controller.value = 1.0;
      _transition = transition;
      setState(() {});
      return;
    }

    _transition = transition;
    _controller.duration = plan.duration;
    _controller.forward(from: 0.0);
    setState(() {});
  }

  TextStyle _resolveStyle(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(widget.style);
    final existing = base.fontFeatures ?? const <ui.FontFeature>[];
    final hasTabular = existing.any((f) => f.feature == 'tnum');
    return base.copyWith(
      fontFeatures: hasTabular
          ? existing
          : [...existing, const ui.FontFeature.tabularFigures()],
    );
  }

  void _refreshMetrics(BuildContext context) {
    final style = _resolveStyle(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    if (_metrics != null && _metrics!.matches(style, scaler, direction)) {
      return;
    }
    _metrics?.dispose();
    _metrics = _GlyphMetrics64.build(
      style: style,
      scaler: scaler,
      direction: direction,
    );
  }

  double _effectiveProgress() {
    if (_transition.shouldInstantReplace || _controller.value >= 1.0) {
      return 1.0;
    }
    return Curves64.emphasizedDecel.transform(_controller.value.clamp(0.0, 1.0));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _throttle?.dispose();
    _controller.dispose();
    _metrics?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _refreshMetrics(context);
    final metrics = _metrics!;
    final label = widget.semanticLabel ?? _displayed.raw;

    return Semantics(
      label: label,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final progress = _effectiveProgress();
            final layout = _NumberFlowPainter64.computeLayout(
              metrics: metrics,
              transition: _transition,
              progress: progress,
            );
            return CustomPaint(
              size: Size(layout.totalWidth, metrics.lineHeight),
              painter: _NumberFlowPainter64(
                metrics: metrics,
                transition: _transition,
                progress: progress,
                layout: layout,
              ),
            );
          },
        ),
      ),
    );
  }
}

final class _GlyphMetrics64 {
  _GlyphMetrics64._({
    required this.style,
    required this.scaler,
    required this.direction,
    required this.digitPainters,
    required this.digitWidth,
    required this.lineHeight,
  });

  final TextStyle style;
  final TextScaler scaler;
  final TextDirection direction;
  final List<TextPainter> digitPainters;
  final double digitWidth;
  final double lineHeight;
  final Map<String, TextPainter> _staticCache = <String, TextPainter>{};

  factory _GlyphMetrics64.build({
    required TextStyle style,
    required TextScaler scaler,
    required TextDirection direction,
  }) {
    var maxW = 0.0;
    var maxH = 0.0;
    final painters = List<TextPainter>.generate(10, (digit) {
      final tp = TextPainter(
        text: TextSpan(text: '$digit', style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (tp.width > maxW) maxW = tp.width;
      if (tp.height > maxH) maxH = tp.height;
      return tp;
    });
    return _GlyphMetrics64._(
      style: style,
      scaler: scaler,
      direction: direction,
      digitPainters: painters,
      digitWidth: maxW,
      lineHeight: maxH > 0 ? maxH : 16.0,
    );
  }

  bool matches(TextStyle s, TextScaler sc, TextDirection dir) =>
      s == style && sc == scaler && dir == direction;

  TextPainter painterForText(String text) {
    final cached = _staticCache[text];
    if (cached != null) return cached;
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    if (_staticCache.length < 64) {
      _staticCache[text] = tp;
    }
    return tp;
  }

  double widthOf(String text) => text.isEmpty ? 0.0 : painterForText(text).width;

  void dispose() {
    for (final p in digitPainters) {
      p.dispose();
    }
    for (final p in _staticCache.values) {
      p.dispose();
    }
    _staticCache.clear();
  }
}

final class _SlotEntry64 {
  const _SlotEntry64({
    required this.key,
    required this.x,
    required this.width,
    required this.previous,
    required this.next,
    required this.delta,
  });

  final String key;
  final double x;
  final double width;
  final NumberPart64? previous;
  final NumberPart64? next;
  final int delta;
}

final class _NumberFlowLayout64 {
  const _NumberFlowLayout64({
    required this.preText,
    required this.preX,
    required this.slots,
    required this.decimalText,
    required this.decimalX,
    required this.decimalAlpha,
    required this.postText,
    required this.postX,
    required this.totalWidth,
  });

  final String preText;
  final double preX;
  final List<_SlotEntry64> slots;
  final String decimalText;
  final double decimalX;
  final double decimalAlpha;
  final String postText;
  final double postX;
  final double totalWidth;
}

final class _NumberFlowPainter64 extends CustomPainter {
  const _NumberFlowPainter64({
    required this.metrics,
    required this.transition,
    required this.progress,
    required this.layout,
  });

  final _GlyphMetrics64 metrics;
  final NumberTransition64 transition;
  final double progress;
  final _NumberFlowLayout64 layout;

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  static _NumberFlowLayout64 computeLayout({
    required _GlyphMetrics64 metrics,
    required NumberTransition64 transition,
    required double progress,
  }) {
    final t = progress.clamp(0.0, 1.0);
    final prev = transition.previous;
    final next = transition.next;
    final settled = transition.shouldInstantReplace || t >= 1.0;

    if (settled) {
      var cursor = 0.0;
      final preX = cursor;
      cursor += metrics.widthOf(next.pre);

      final slots = <_SlotEntry64>[];
      for (final part in next.integer) {
        final w = part.digit != null
            ? metrics.digitWidth
            : metrics.widthOf(part.text);
        slots.add(
          _SlotEntry64(
            key: part.key,
            x: cursor,
            width: w,
            previous: part,
            next: part,
            delta: 0,
          ),
        );
        cursor += w;
      }

      final decX = cursor;
      cursor += metrics.widthOf(next.decimal);

      for (final part in next.fraction) {
        final w = metrics.digitWidth;
        slots.add(
          _SlotEntry64(
            key: part.key,
            x: cursor,
            width: w,
            previous: part,
            next: part,
            delta: 0,
          ),
        );
        cursor += w;
      }

      final postX = cursor;
      cursor += metrics.widthOf(next.post);
      return _NumberFlowLayout64(
        preText: next.pre,
        preX: preX,
        slots: slots,
        decimalText: next.decimal,
        decimalX: decX,
        decimalAlpha: next.decimal.isEmpty ? 0.0 : 1.0,
        postText: next.post,
        postX: postX,
        totalWidth: cursor,
      );
    }

    var cursor = 0.0;
    final preText = next.pre;
    final preX = cursor;
    cursor += _lerp(metrics.widthOf(prev.pre), metrics.widthOf(next.pre), t);

    final prevInt = <String, NumberPart64>{
      for (final p in prev.integer) p.key: p,
    };
    final nextInt = <String, NumberPart64>{
      for (final p in next.integer) p.key: p,
    };
    final intKeys = <String>{...prevInt.keys, ...nextInt.keys}.toList()
      ..sort((a, b) {
        final pa = nextInt[a] ?? prevInt[a]!;
        final pb = nextInt[b] ?? prevInt[b]!;
        final byPos = pb.pos.compareTo(pa.pos);
        if (byPos != 0) return byPos;
        // Digits precede group separators at the same RTL place value.
        final aIsGroup = pa.kind == NumberPartKind64.group ? 1 : 0;
        final bIsGroup = pb.kind == NumberPartKind64.group ? 1 : 0;
        return aIsGroup.compareTo(bIsGroup);
      });

    final slots = <_SlotEntry64>[];
    for (final key in intKeys) {
      final oldPart = prevInt[key];
      final newPart = nextInt[key];
      final ref = newPart ?? oldPart!;
      final fullWidth = ref.digit != null
          ? metrics.digitWidth
          : metrics.widthOf(ref.text);
      final w = oldPart != null && newPart != null
          ? fullWidth
          : (newPart != null
                ? _lerp(0.0, fullWidth, t)
                : _lerp(fullWidth, 0.0, t));
      slots.add(
        _SlotEntry64(
          key: key,
          x: cursor,
          width: w,
          previous: oldPart,
          next: newPart,
          delta: transition.digitDeltas[key] ?? 0,
        ),
      );
      cursor += w;
    }

    final decX = cursor;
    final hasPrevDec = prev.decimal.isNotEmpty;
    final hasNextDec = next.decimal.isNotEmpty;
    final decText = hasNextDec ? next.decimal : prev.decimal;
    final decFull = metrics.widthOf(decText);
    final decW = hasPrevDec && hasNextDec
        ? decFull
        : (hasNextDec ? _lerp(0.0, decFull, t) : _lerp(decFull, 0.0, t));
    final decAlpha = hasPrevDec && hasNextDec
        ? 1.0
        : (hasNextDec ? t : 1.0 - t);
    cursor += decW;

    final prevFrac = <String, NumberPart64>{
      for (final p in prev.fraction) p.key: p,
    };
    final nextFrac = <String, NumberPart64>{
      for (final p in next.fraction) p.key: p,
    };
    final fracKeys = <String>{...prevFrac.keys, ...nextFrac.keys}.toList()
      ..sort((a, b) {
        final pa = nextFrac[a] ?? prevFrac[a]!;
        final pb = nextFrac[b] ?? prevFrac[b]!;
        return pa.pos.compareTo(pb.pos);
      });

    for (final key in fracKeys) {
      final oldPart = prevFrac[key];
      final newPart = nextFrac[key];
      final fullWidth = metrics.digitWidth;
      final w = oldPart != null && newPart != null
          ? fullWidth
          : (newPart != null
                ? _lerp(0.0, fullWidth, t)
                : _lerp(fullWidth, 0.0, t));
      slots.add(
        _SlotEntry64(
          key: key,
          x: cursor,
          width: w,
          previous: oldPart,
          next: newPart,
          delta: transition.digitDeltas[key] ?? 0,
        ),
      );
      cursor += w;
    }

    final postX = cursor;
    final postText = next.post;
    cursor += _lerp(metrics.widthOf(prev.post), metrics.widthOf(next.post), t);

    return _NumberFlowLayout64(
      preText: preText,
      preX: preX,
      slots: slots,
      decimalText: decText,
      decimalX: decX,
      decimalAlpha: decAlpha,
      postText: postText,
      postX: postX,
      totalWidth: cursor,
    );
  }

  void _paintDigit(Canvas canvas, int digit, double x, double slotW, double y) {
    final tp = metrics.digitPainters[digit];
    final centeredX = x + (slotW - tp.width) * 0.5;
    tp.paint(canvas, Offset(centeredX, y));
  }

  void _paintFadedText(
    Canvas canvas,
    String text,
    double x,
    double slotW,
    double y,
    double alpha,
  ) {
    if (text.isEmpty || alpha <= 0.01) return;
    final baseColor = metrics.style.color ?? const Color(0xFF000000);
    final fadedStyle = metrics.style.copyWith(
      color: baseColor.withValues(alpha: (baseColor.a * alpha).clamp(0.0, 1.0)),
    );
    final tp = TextPainter(
      text: TextSpan(text: text, style: fadedStyle),
      textDirection: metrics.direction,
      textScaler: metrics.scaler,
      maxLines: 1,
    )..layout();
    final centeredX = x + (slotW - tp.width) * 0.5;
    tp.paint(canvas, Offset(centeredX, y));
    tp.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final lineH = metrics.lineHeight;
    final t = progress.clamp(0.0, 1.0);
    final settled = transition.shouldInstantReplace || t >= 1.0;

    // Single clip rect across the entire control (zero saveLayer / ShaderMask).
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, lineH));

    if (layout.preText.isNotEmpty) {
      metrics.painterForText(layout.preText).paint(canvas, Offset(layout.preX, 0));
    }

    for (final slot in layout.slots) {
      if (slot.width <= 0.01) continue;
      final oldPart = slot.previous;
      final newPart = slot.next;

      if (oldPart != null && newPart != null) {
        final fromDigit = oldPart.digit;
        final toDigit = newPart.digit;
        if (settled || fromDigit == null || toDigit == null || slot.delta == 0) {
          if (toDigit != null) {
            _paintDigit(canvas, toDigit, slot.x, slot.width, 0);
          } else {
            metrics
                .painterForText(newPart.text)
                .paint(canvas, Offset(slot.x, 0));
          }
          continue;
        }
        final position = slot.delta * t;
        final stepIndex = position.floor();
        final frac = position - stepIndex;
        final d0 = ((fromDigit + stepIndex) % 10 + 10) % 10;
        final d1 = (d0 + 1) % 10;
        _paintDigit(canvas, d0, slot.x, slot.width, -frac * lineH);
        _paintDigit(canvas, d1, slot.x, slot.width, (1.0 - frac) * lineH);
      } else if (newPart != null) {
        final yOffset =
            (transition.trend >= 0 ? 1.0 : -1.0) * (1.0 - t) * lineH * 0.65;
        _paintFadedText(canvas, newPart.text, slot.x, slot.width, yOffset, t);
      } else if (oldPart != null) {
        final yOffset =
            (transition.trend >= 0 ? -1.0 : 1.0) * t * lineH * 0.65;
        _paintFadedText(
          canvas,
          oldPart.text,
          slot.x,
          slot.width,
          yOffset,
          1.0 - t,
        );
      }
    }

    if (layout.decimalText.isNotEmpty && layout.decimalAlpha > 0.01) {
      if (layout.decimalAlpha >= 0.99) {
        metrics
            .painterForText(layout.decimalText)
            .paint(canvas, Offset(layout.decimalX, 0));
      } else {
        final w = metrics.widthOf(layout.decimalText);
        _paintFadedText(
          canvas,
          layout.decimalText,
          layout.decimalX,
          w,
          0,
          layout.decimalAlpha,
        );
      }
    }

    if (layout.postText.isNotEmpty) {
      metrics
          .painterForText(layout.postText)
          .paint(canvas, Offset(layout.postX, 0));
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NumberFlowPainter64 oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.transition != transition ||
      oldDelegate.metrics != metrics;
}
