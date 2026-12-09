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
/// route, a background app, an active ancestor scroll/fling, or a label
/// outside its ancestor scroll viewports. An [Offstage] container should also
/// supply [TickerMode] for prompt stop and recovery; arbitrary offstage
/// changes do not notify a scroll viewport. No gesture or focus handler is
/// installed, so a containing card keeps its normal interactions.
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
    if (!enabled || text.isEmpty) return _still();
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
    return _OverflowMarqueeHost(
      text: text,
      style: effectiveStyle,
      rawStyle: style,
      textAlign: textAlign,
      direction: direction,
      scaler: scaler,
      locale: locale,
      textHeightBehavior: defaults.textHeightBehavior,
    );
  }
}

final class _OverflowMarqueeHost extends StatefulWidget {
  const new({
    required this.text,
    required this.style,
    required this.rawStyle,
    required this.textAlign,
    required this.direction,
    required this.scaler,
    required this.locale,
    required this.textHeightBehavior,
  });

  final String text;
  final TextStyle style;
  final TextStyle? rawStyle;
  final TextAlign textAlign;
  final TextDirection direction;
  final TextScaler scaler;
  final Locale? locale;
  final TextHeightBehavior? textHeightBehavior;

  @override
  State<_OverflowMarqueeHost> createState() => _OverflowMarqueeHostState();
}

final class _OverflowMarqueeHostState extends State<_OverflowMarqueeHost>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _hold = Duration(seconds: 1);
  static const double _pixelsPerSecond = 18;

  AnimationController? _controller;
  Timer? _holdTimer;
  final Set<ScrollPosition> _positions = {};

  bool _foreground = true;
  bool _visible = false;
  bool _scrolling = false;
  bool _inTree = true;
  bool _checking = false;
  bool _running = false;
  bool _towardEnd = true;
  int _generation = 0;

  // Cached single-line measurement so rebuilds at the same width/style do not
  // rerun TextPainter, and cards entering during active scroll defer measuring
  // until scrolling settles.
  Object? _measureKey;
  double _width = 0;
  double _textWidth = 0;
  double _height = 0;
  bool _overflows = false;

  double get _distance => _textWidth - _width;

  double get _firstEndpoint => switch (widget.textAlign) {
    TextAlign.left => 0,
    TextAlign.right => 1,
    TextAlign.center => 0.5,
    TextAlign.start || TextAlign.justify => widget.direction == TextDirection.rtl ? 1 : 0,
    TextAlign.end => widget.direction == TextDirection.rtl ? 0 : 1,
  };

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
    if (!_scrolling) _scheduleVisibility();
  }

  @override
  void didUpdateWidget(_OverflowMarqueeHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text ||
        widget.style != oldWidget.style ||
        widget.direction != oldWidget.direction ||
        widget.textAlign != oldWidget.textAlign ||
        widget.locale != oldWidget.locale ||
        widget.textHeightBehavior != oldWidget.textHeightBehavior ||
        widget.scaler != oldWidget.scaler) {
      _measureKey = null;
      _pause();
      _controller?.value = _firstEndpoint;
    }
    _listenToScrollers();
    if (!_scrolling) _scheduleVisibility();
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
      position.removeListener(_onPositionChanged);
      position.isScrollingNotifier.removeListener(_onScrollingChanged);
    }
    for (final position in next.difference(_positions)) {
      position.addListener(_onPositionChanged);
      position.isScrollingNotifier.addListener(_onScrollingChanged);
    }
    _positions
      ..clear()
      ..addAll(next);
    final scrolling = _isAncestorScrolling();
    if (scrolling != _scrolling) {
      _scrolling = scrolling;
      if (_scrolling) _pause();
    }
  }

  bool _isAncestorScrolling() {
    for (final position in _positions) {
      if (position.isScrollingNotifier.value) return true;
    }
    return Scrollable.recommendDeferredLoadingForContext(context);
  }

  void _onScrollingChanged() {
    if (!mounted || !_inTree) return;
    final scrolling = _isAncestorScrolling();
    if (scrolling == _scrolling) return;
    _scrolling = scrolling;
    if (_scrolling) {
      // Immediately pause running marquee tickers so dense grids do not run
      // dozens of simultaneous text animations on top of scroll frames.
      _pause();
      return;
    }
    // Scrolling settled: measure deferred labels once and resume visible ones.
    if (_measureKey == null) {
      setState(() {});
    }
    _scheduleVisibility();
  }

  void _onPositionChanged() {
    // Active drags/flings are handled once on start/end by isScrollingNotifier;
    // ignore per-frame scroll offsets while actively scrolling.
    if (_scrolling) return;
    // Programmatic jumpTo() moves the viewport without toggling isScrollingNotifier.
    _scheduleVisibility();
  }

  void _scheduleVisibility() {
    if (_checking || !_inTree || !mounted || _scrolling) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (!mounted || !_inTree) return;
      if (_isAncestorScrolling()) {
        _scrolling = true;
        _pause();
        return;
      }
      if (!_overflows) {
        if (_visible) _visible = false;
        _pause();
        return;
      }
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
    if (!_foreground || !_visible || !_inTree || _scrolling || !_overflows) {
      _pause();
      return;
    }
    if (_running) return;
    (_controller ??= AnimationController(vsync: this, value: _firstEndpoint)).value = _firstEndpoint;
    _towardEnd = _firstEndpoint < 1;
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
    if (!_running || !mounted || !_inTree || !_foreground || _scrolling || !_overflows || !_onScreen()) {
      if (mounted && _inTree && _visible && !_scrolling) setState(() => _visible = false);
      _pause();
      return;
    }
    final controller = _controller!;
    final target = _towardEnd ? 1.0 : 0.0;
    final distance = (target - controller.value).abs() * _distance;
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
    if (foreground && !_scrolling) _scheduleVisibility();
  }

  @override
  void didChangeMetrics() {
    if (!_scrolling) _scheduleVisibility();
  }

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
    if (!_scrolling) _scheduleVisibility();
  }

  @override
  void dispose() {
    _pause();
    for (final position in _positions) {
      position.removeListener(_onPositionChanged);
      position.isScrollingNotifier.removeListener(_onScrollingChanged);
    }
    _positions.clear();
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  void _measure(double width) {
    final key = (
      widget.text,
      widget.style,
      widget.textAlign,
      widget.direction,
      widget.scaler,
      widget.locale,
      widget.textHeightBehavior,
      (width * 2).round(),
    );
    if (_measureKey == key) return;
    final previousWidth = _width;
    final previousTextWidth = _textWidth;
    final previousHeight = _height;
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      textAlign: widget.textAlign,
      textDirection: widget.direction,
      textScaler: widget.scaler,
      locale: widget.locale,
      maxLines: 1,
      textWidthBasis: TextWidthBasis.longestLine,
      textHeightBehavior: widget.textHeightBehavior,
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
    final overflows = textWidth.isFinite && height.isFinite && textWidth > width + 0.5 && height > 0;
    _measureKey = key;
    _width = width;
    _textWidth = textWidth;
    _height = height;
    final wasOverflowing = _overflows;
    _overflows = overflows;
    if (!overflows) {
      _pause();
      _visible = false;
    } else if (!wasOverflowing ||
        (width - previousWidth).abs() > 0.5 ||
        (textWidth - previousTextWidth).abs() > 0.5 ||
        (height - previousHeight).abs() > 0.5) {
      _pause();
      _controller?.value = _firstEndpoint;
      if (!_scrolling) _scheduleVisibility();
    }
  }

  Widget _still() => Text(
    widget.text,
    style: widget.rawStyle,
    textAlign: widget.textAlign,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
  );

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
    // Cards newly entering the viewport during active scroll skip TextPainter
    // overflow measurement until scrolling settles.
    if (_scrolling && _measureKey == null) return _still();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (!width.isFinite || width <= 0) return _still();
        if (_scrolling) {
          if (_measureKey == null || (width - _width).abs() > 0.5) {
            _measureKey = null;
            return _still();
          }
        } else {
          _measure(width);
        }
        if (!_overflows) return _still();
        final controller = _controller;
        final moving = _foreground && _visible && controller != null;
        return Semantics(
          label: widget.text,
          excludeSemantics: true,
          child: SizedBox(
            width: _width,
            height: _height,
            child: ClipRect(
              child: !moving
                  ? _text(moving: false)
                  : RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: controller,
                        builder: (context, child) => OverflowBox(
                          alignment: Alignment.topLeft,
                          minWidth: _textWidth,
                          maxWidth: _textWidth,
                          minHeight: _height,
                          maxHeight: _height,
                          child: Transform.translate(offset: Offset(-_distance * controller.value, 0), child: child),
                        ),
                        child: _text(moving: true),
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }
}
