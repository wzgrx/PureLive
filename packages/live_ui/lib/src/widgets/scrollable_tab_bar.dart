import 'package:flutter/gestures.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:material_ui/material_ui.dart';

/// The width of the fade at the edge of a scrolling tab strip (`DS-062`).
const double tabStripEndFade = AppSpacing.xl;

/// Visual variant for [ScrollableTabBar] (`DS-062`, `DS-063`).
enum AppTabBarVariant {
  /// Primary navigation tabs (theme defaults, label-width indicator).
  primary,

  /// Secondary section/category tabs (14 px, tab-width indicator, subtle 1 px
  /// bottom hairline, start-aligned).
  secondary,
}

/// A [TabBar] that desktop users can also scroll with the mouse wheel and by
/// dragging with the mouse. Scrollable strips fade smoothly at their clipped
/// start/end edges while more tabs lie beyond (`endFade` defaults to
/// [tabStripEndFade] whenever [isScrollable] is true; pass `endFade: 0` to
/// disable).
class ScrollableTabBar extends StatefulWidget {
  /// Creates the tab bar.
  const new({
    required this.tabs,
    this.variant = AppTabBarVariant.primary,
    this.controller,
    this.isScrollable = false,
    this.padding,
    this.indicatorColor,
    this.dividerColor,
    this.indicatorWeight = 2.0,
    this.indicatorSize,
    this.indicator,
    this.indicatorPadding = EdgeInsets.zero,
    this.labelColor,
    this.unselectedLabelColor,
    this.labelStyle,
    this.unselectedLabelStyle,
    this.labelPadding,
    this.dividerHeight,
    this.tabAlignment,
    this.physics,
    this.onTap,
    this.onHover,
    this.onFocusChange,
    this.overlayColor,
    this.mouseCursor,
    this.dragStartBehavior = DragStartBehavior.start,
    this.enableFeedback = true,
    this.splashBorderRadius,
    this.splashFactory,
    this.enableMouseWheel = true,
    this.mouseWheelScrollFactor = 1.0,
    this.mouseWheelDuration = AppDurations.instant,
    this.mouseWheelCurve = AppCurves.decelerate,
    this.endFade,
    super.key,
  });

  /// Primary or secondary tab bar styling.
  final AppTabBarVariant variant;

  /// Passed to [TabBar.tabs].
  final List<Widget> tabs;

  /// Passed to [TabBar.controller].
  final TabController? controller;

  /// Passed to [TabBar.isScrollable].
  final bool isScrollable;

  /// Passed to [TabBar.padding].
  final EdgeInsetsGeometry? padding;

  /// Passed to [TabBar.indicatorColor].
  final Color? indicatorColor;

  /// Passed to [TabBar.dividerColor].
  final Color? dividerColor;

  /// Passed to [TabBar.indicatorWeight].
  final double indicatorWeight;

  /// Passed to [TabBar.indicatorSize].
  final TabBarIndicatorSize? indicatorSize;

  /// Passed to [TabBar.indicator].
  final Decoration? indicator;

  /// Passed to [TabBar.indicatorPadding].
  final EdgeInsetsGeometry indicatorPadding;

  /// Passed to [TabBar.labelColor].
  final Color? labelColor;

  /// Passed to [TabBar.unselectedLabelColor].
  final Color? unselectedLabelColor;

  /// Passed to [TabBar.labelStyle].
  final TextStyle? labelStyle;

  /// Passed to [TabBar.unselectedLabelStyle].
  final TextStyle? unselectedLabelStyle;

  /// Passed to [TabBar.labelPadding].
  final EdgeInsetsGeometry? labelPadding;

  /// Passed to [TabBar.dividerHeight].
  final double? dividerHeight;

  /// Passed to [TabBar.tabAlignment].
  final TabAlignment? tabAlignment;

  /// Passed to [TabBar.physics].
  final ScrollPhysics? physics;

  /// Passed to [TabBar.onTap].
  final void Function(int)? onTap;

  /// Passed to [TabBar.onHover].
  final TabValueChanged<bool>? onHover;

  /// Passed to [TabBar.onFocusChange].
  final TabValueChanged<bool>? onFocusChange;

  /// Passed to [TabBar.overlayColor].
  final WidgetStateProperty<Color?>? overlayColor;

  /// Passed to [TabBar.mouseCursor].
  final MouseCursor? mouseCursor;

  /// Passed to [TabBar.dragStartBehavior].
  final DragStartBehavior dragStartBehavior;

  /// Passed to [TabBar.enableFeedback].
  final bool enableFeedback;

  /// Passed to [TabBar.splashBorderRadius].
  final BorderRadius? splashBorderRadius;

  /// Passed to [TabBar.splashFactory].
  final InteractiveInkFeatureFactory? splashFactory;

  /// Scrolls the strip with the mouse wheel.
  final bool enableMouseWheel;

  /// Pixels scrolled per pixel of wheel delta.
  final double mouseWheelScrollFactor;

  /// Duration of a wheel scroll.
  final Duration mouseWheelDuration;

  /// Curve of a wheel scroll.
  final Curve mouseWheelCurve;

  /// The width of the edge fade while more tabs lie beyond; defaults to
  /// [tabStripEndFade] when [isScrollable] is true (`0` disables fade).
  final double? endFade;

  @override
  State<ScrollableTabBar> createState() => ScrollableTabBarState();
}

/// The state of a [ScrollableTabBar].
class ScrollableTabBarState extends State<ScrollableTabBar> {
  bool _moreBefore = false;
  bool _moreAfter = false;

  double get _effectiveEndFade => widget.endFade ?? (widget.isScrollable ? tabStripEndFade : 0);

  /// Whether the strip's start edge fades now while earlier tabs lie off-screen.
  bool get fadesStart => _effectiveEndFade > 0 && _moreBefore;

  /// Whether the strip's end edge fades now while further tabs lie off-screen.
  bool get fadesEnd => _effectiveEndFade > 0 && _moreAfter;

  bool _onMetrics(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.horizontal || !metrics.hasContentDimensions) return false;
    final moreBefore = metrics.extentBefore > 0.5;
    final moreAfter = metrics.extentAfter > 0.5;
    if (moreBefore != _moreBefore || moreAfter != _moreAfter) {
      setState(() {
        _moreBefore = moreBefore;
        _moreAfter = moreAfter;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    var strip = _tabBar(context);
    final fade = _effectiveEndFade;
    if (fade > 0) {
      // Keep the ShaderMask mounted even when opaque so the strip never loses
      // its scroll state when resizing across overflow thresholds.
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final moreBefore = _moreBefore;
      final moreAfter = _moreAfter;
      strip = NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) => _onMetrics(notification.metrics, notification.depth),
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) => _onMetrics(notification.metrics, notification.depth),
          child: ShaderMask(
            key: const ValueKey('tab-strip-fade'),
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) {
              final width = bounds.width <= 0 ? 1.0 : bounds.width;
              final startStop = moreBefore ? (fade / width).clamp(0.0, 0.5) : 0.0;
              final endStop = moreAfter ? ((width - fade) / width).clamp(0.5, 1.0) : 1.0;
              return LinearGradient(
                begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
                end: rtl ? Alignment.centerLeft : Alignment.centerRight,
                colors: [
                  if (moreBefore) OnVideoColors.clear else OnVideoColors.foreground,
                  OnVideoColors.foreground,
                  OnVideoColors.foreground,
                  if (moreAfter) OnVideoColors.clear else OnVideoColors.foreground,
                ],
                stops: [0.0, startStop, endStop, 1.0],
              ).createShader(bounds);
            },
            child: strip,
          ),
        ),
      );
    }
    return Listener(onPointerSignal: widget.enableMouseWheel ? _handlePointerSignal : null, child: strip);
  }

  Widget _tabBar(BuildContext context) {
    final secondary = widget.variant == AppTabBarVariant.secondary;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final secondaryBody = theme.textTheme.bodyLarge ?? const TextStyle();
    return ScrollConfiguration(
      behavior: const _CrossPlatformTabBarScrollBehavior(),
      child: TabBar(
        controller: widget.controller,
        tabs: widget.tabs,
        isScrollable: widget.isScrollable,
        padding: widget.padding,
        indicatorColor: widget.indicatorColor ?? (secondary ? scheme.primary : null),
        dividerColor: widget.dividerColor ?? (secondary ? tokens.borderSubtle : null),
        indicatorWeight: widget.indicatorWeight,
        indicatorSize: widget.indicatorSize ?? (secondary ? TabBarIndicatorSize.tab : null),
        indicator: widget.indicator,
        indicatorPadding: widget.indicatorPadding,
        labelColor: widget.labelColor ?? (secondary ? tokens.ink : null),
        unselectedLabelColor: widget.unselectedLabelColor ?? (secondary ? tokens.inkSecondary : null),
        labelStyle: widget.labelStyle ?? (secondary ? secondaryBody.copyWith(fontWeight: FontWeight.w600) : null),
        unselectedLabelStyle:
            widget.unselectedLabelStyle ?? (secondary ? secondaryBody.copyWith(fontWeight: FontWeight.w400) : null),
        labelPadding:
            widget.labelPadding ??
            (secondary
                ? const EdgeInsets.symmetric(horizontal: 14)
                : const EdgeInsets.symmetric(horizontal: AppSpacing.md)),
        dividerHeight: widget.dividerHeight ?? (secondary ? 1 : null),
        tabAlignment: widget.tabAlignment ?? (secondary && widget.isScrollable ? TabAlignment.start : null),
        physics: widget.physics,
        onTap: widget.onTap,
        onHover: widget.onHover,
        onFocusChange: widget.onFocusChange,
        overlayColor: widget.overlayColor,
        mouseCursor: widget.mouseCursor,
        dragStartBehavior: widget.dragStartBehavior,
        enableFeedback: widget.enableFeedback,
        splashBorderRadius: widget.splashBorderRadius ?? AppRadii.sm,
        splashFactory: widget.splashFactory,
      ),
    );
  }

  ScrollPosition? _tabPosition() {
    ScrollPosition? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final position = (element.state as ScrollableState).position;
        if (position.axis == Axis.horizontal) {
          found = position;
          return;
        }
      }
      element.visitChildren(visit);
    }

    if (mounted) (context as Element).visitChildren(visit);
    return found;
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final position = _tabPosition();
    if (position == null || !position.hasContentDimensions || position.maxScrollExtent <= 0) return;
    var delta = event.scrollDelta.dx;
    if (delta.abs() < 0.01) delta = event.scrollDelta.dy;
    if (delta.abs() < 0.01) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final target = (position.pixels + delta * widget.mouseWheelScrollFactor).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() < 0.01) return;
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        position.jumpTo(target);
      } else {
        position.animateTo(target, duration: widget.mouseWheelDuration, curve: widget.mouseWheelCurve);
      }
    });
  }
}

class _CrossPlatformTabBarScrollBehavior extends MaterialScrollBehavior {
  const new();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.unknown,
  };
}
