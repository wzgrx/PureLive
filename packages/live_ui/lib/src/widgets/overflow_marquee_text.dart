import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// One single-line label that may pan only when its actual text overflows.
///
/// Disabled labels and labels that fit are ordinary ellipsized [Text] widgets:
/// they allocate no animation controller or ticker. A loose constraint keeps
/// the label's intrinsic width; a tight constraint fills its supplied width.
/// Give this widget a finite maximum width to enable overflow detection.
///
/// Motion is local to this label, with one semantic copy of [text]. It stops
/// for reduced motion, accessibility bold text, disabled tickers, a covered
/// route, a background app or a label outside its ancestor scroll viewports.
/// An [Offstage] container should also supply [TickerMode] for prompt stop and
/// recovery; arbitrary offstage changes do not notify a scroll viewport.
/// No gesture or focus handler is installed, so a containing card keeps its
/// normal interactions.
class OverflowMarqueeText extends StatelessWidget {
  /// Creates an opt-in overflow label; scrolling is off by default.
  const new(this.text, {super.key, this.style, this.enabled = false, this.textAlign = TextAlign.start});

  /// The full label, also announced once to accessibility services.
  final String text;

  /// Normal text styling, merged with the surrounding default text style.
  final TextStyle? style;

  /// Whether overflowing text may move when motion and visibility allow it.
  final bool enabled;

  /// Alignment while still, and the first endpoint of an overflowing label.
  final TextAlign textAlign;

  Widget _still() =>
      Text(text, style: style, textAlign: textAlign, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis);

  @override
  Widget build(BuildContext context) {
    if (!enabled) return _still();
    final media = MediaQuery.maybeOf(context);
    if ((media?.disableAnimations ?? false) ||
        (media?.boldText ?? false) ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent == false) {
      return _still();
    }
    final defaults = DefaultTextStyle.of(context);
    final effectiveStyle = defaults.style.merge(style);
    final scaler = media?.textScaler ?? TextScaler.noScaling;
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (!width.isFinite || width <= 0 || text.isEmpty) return _still();
        final painter = TextPainter(
          text: TextSpan(text: text, style: effectiveStyle),
          textAlign: textAlign,
          textDirection: direction,
          textScaler: scaler,
          locale: locale,
          maxLines: 1,
          textWidthBasis: TextWidthBasis.longestLine,
          textHeightBehavior: defaults.textHeightBehavior,
        );
        late final double textWidth;
        late final double height;
        try {
          painter.layout();
          textWidth = painter.width;
          height = painter.height;
        } finally {
          painter.dispose();
        }
        if (!textWidth.isFinite || !height.isFinite || textWidth <= width + 0.5 || height <= 0) return _still();
        return _PanningLabel(
          text: text,
          style: effectiveStyle,
          textAlign: textAlign,
          direction: direction,
          scaler: scaler,
          locale: locale,
          textHeightBehavior: defaults.textHeightBehavior,
          width: width,
          textWidth: textWidth,
          height: height,
        );
      },
    );
  }
}

class _PanningLabel extends StatefulWidget {
  const new({
    required this.text,
    required this.style,
    required this.textAlign,
    required this.direction,
    required this.scaler,
    required this.locale,
    required this.textHeightBehavior,
    required this.width,
    required this.textWidth,
    required this.height,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final TextDirection direction;
  final TextScaler scaler;
  final Locale? locale;
  final TextHeightBehavior? textHeightBehavior;
  final double width;
  final double textWidth;
  final double height;

  double get distance => textWidth - width;
  double get firstEndpoint => switch (textAlign) {
    TextAlign.left => 0,
    TextAlign.right => 1,
    TextAlign.center => 0.5,
    TextAlign.start || TextAlign.justify => direction == TextDirection.rtl ? 1 : 0,
    TextAlign.end => direction == TextDirection.rtl ? 0 : 1,
  };

  @override
  State<_PanningLabel> createState() => _PanningLabelState();
}

class _PanningLabelState extends State<_PanningLabel> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _hold = Duration(seconds: 1);
  static const _pixelsPerSecond = 18.0;
  AnimationController? _controller;
  Timer? _holdTimer;
  final Set<ScrollPosition> _positions = {};
  bool _foreground = true;
  bool _visible = false;
  bool _inTree = true;
  bool _checking = false;
  bool _running = false;
  bool _towardEnd = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listenToScrollers();
    _scheduleVisibility();
  }

  @override
  void didUpdateWidget(_PanningLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text ||
        widget.style != oldWidget.style ||
        widget.direction != oldWidget.direction ||
        widget.textAlign != oldWidget.textAlign ||
        widget.locale != oldWidget.locale ||
        widget.textHeightBehavior != oldWidget.textHeightBehavior ||
        (widget.width - oldWidget.width).abs() > 0.5 ||
        (widget.textWidth - oldWidget.textWidth).abs() > 0.5 ||
        (widget.height - oldWidget.height).abs() > 0.5) {
      _pause();
      _controller?.value = widget.firstEndpoint;
    }
    _listenToScrollers();
    _scheduleVisibility();
  }

  void _listenToScrollers() {
    // Establish inherited dependencies as well as listening to every ancestor
    // position (nested scrolling can move a card without rebuilding it).
    Scrollable.maybeOf(context, axis: Axis.vertical);
    Scrollable.maybeOf(context, axis: Axis.horizontal);
    final next = <ScrollPosition>{};
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        next.add((element.state as ScrollableState).position);
      }
      return true;
    });
    for (final position in _positions.difference(next)) {
      position.removeListener(_scheduleVisibility);
    }
    for (final position in next.difference(_positions)) {
      position.addListener(_scheduleVisibility);
    }
    _positions
      ..clear()
      ..addAll(next);
  }

  void _scheduleVisibility() {
    if (_checking || !_inTree || !mounted) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (!mounted || !_inTree) return;
      final visible = _onScreen();
      if (visible != _visible) setState(() => _visible = visible);
      _syncMotion();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _onScreen() {
    final object = context.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize || object.size.isEmpty) return false;
    final bounds = Offset.zero & object.size;
    var ancestor = object.parent;
    while (ancestor != null) {
      if (ancestor is RenderOffstage && ancestor.offstage) return false;
      if (ancestor is RenderAbstractViewport) {
        final projected = MatrixUtils.transformRect(object.getTransformTo(ancestor), bounds);
        if (!projected.overlaps(ancestor.paintBounds)) return false;
      }
      ancestor = ancestor.parent;
    }
    return true;
  }

  void _syncMotion() {
    if (!_foreground || !_visible || !_inTree) {
      _pause();
      return;
    }
    if (_running) return;
    (_controller ??= AnimationController(vsync: this, value: widget.firstEndpoint)).value = widget.firstEndpoint;
    _towardEnd = widget.firstEndpoint < 1;
    _running = true;
    _wait();
  }

  void _wait() {
    _holdTimer?.cancel();
    _holdTimer = Timer(_hold, () {
      _holdTimer = null;
      _move();
    });
  }

  void _move() {
    if (!_running || !mounted || !_inTree || !_foreground || !_onScreen()) {
      if (mounted && _inTree && _visible) setState(() => _visible = false);
      _pause();
      return;
    }
    final controller = _controller!;
    final target = _towardEnd ? 1.0 : 0.0;
    final distance = (target - controller.value).abs() * widget.distance;
    final micros = (distance / _pixelsPerSecond * Duration.microsecondsPerSecond).ceil();
    final generation = _generation;
    unawaited(
      controller.animateTo(target, duration: Duration(microseconds: micros < 1 ? 1 : micros)).orCancel.then<void>((_) {
        if (!mounted || !_running || generation != _generation) return;
        _towardEnd = !_towardEnd;
        _wait();
      }, onError: (Object _) {}),
    );
  }

  void _pause() {
    _generation++;
    _running = false;
    _holdTimer?.cancel();
    _holdTimer = null;
    _controller?.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _pause();
    setState(() {
      _foreground = foreground;
      _visible = false;
    });
    if (foreground) _scheduleVisibility();
  }

  @override
  void didChangeMetrics() => _scheduleVisibility();

  @override
  void deactivate() {
    _inTree = false;
    _visible = false;
    _pause();
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _inTree = true;
    _scheduleVisibility();
  }

  @override
  void dispose() {
    _pause();
    for (final position in _positions) {
      position.removeListener(_scheduleVisibility);
    }
    _positions.clear();
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  Widget _text({required bool moving}) => Text(
    widget.text,
    style: widget.style,
    textAlign: widget.textAlign,
    textDirection: widget.direction,
    textScaler: widget.scaler,
    locale: widget.locale,
    textHeightBehavior: widget.textHeightBehavior,
    maxLines: 1,
    softWrap: false,
    overflow: moving ? TextOverflow.visible : TextOverflow.ellipsis,
  );

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final moving = _foreground && _visible && controller != null;
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: ClipRect(
          child: !moving
              ? _text(moving: false)
              : AnimatedBuilder(
                  animation: controller,
                  builder: (context, child) => OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: widget.textWidth,
                    maxWidth: widget.textWidth,
                    minHeight: widget.height,
                    maxHeight: widget.height,
                    child: Transform.translate(offset: Offset(-widget.distance * controller.value, 0), child: child),
                  ),
                  child: _text(moving: true),
                ),
        ),
      ),
    );
  }
}
