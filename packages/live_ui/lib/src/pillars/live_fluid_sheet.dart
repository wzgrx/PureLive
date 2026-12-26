import 'dart:math' as math;

import 'package:live_ui/src/pillars/live_fluid_sheet_header.dart';
import 'package:live_ui/src/pillars/live_fluid_sheet_physics.dart';
import 'package:live_ui/src/pillars/live_island_host.dart';
import 'package:live_ui/src/pillars/live_motion_bar.dart';
import 'package:live_ui/src/pillars/live_spring_physics.dart';
import 'package:live_ui/src/pillars/live_sub_tray.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/live_theme.dart';
import 'package:live_ui/src/widgets/escape_back.dart';
import 'package:material_ui/material_ui.dart';

export 'package:live_ui/src/pillars/live_fluid_sheet_physics.dart';

/// Opens PureLive's A+B fluid-detent sheet (`34% / 58% / 90%`) with `<= 60%`
/// clear-scrim live-video pass-through, pinned outer footer, and in-shell
/// [LiveTrayController] multi-page navigation.
Future<T?> showLiveFluidSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder body,
  String? subtitle,
  Widget? footer,
  List<Widget> headerActions = const [],
  double initialFraction = kLiveSheetDetentHalf,
  bool clearHalfScrim = true,
  bool scrollableBody = true,
  bool forcedDark = false,
  Color? backgroundColor,
}) => showLiveFluidTray<T>(
  context,
  initialPage: LiveTrayPage(
    title: title,
    subtitle: subtitle,
    heightFactor: initialFraction,
    scrollableBody: scrollableBody,
    builder: body,
    footer: footer,
    headerActions: headerActions,
  ),
  clearHalfScrim: clearHalfScrim,
  forcedDark: forcedDark,
  backgroundColor: backgroundColor,
);

/// Opens a multi-page [LiveTrayPage] directly inside PureLive's fluid sheet engine.
Future<T?> showLiveFluidTray<T>(
  BuildContext context, {
  required LiveTrayPage initialPage,
  bool clearHalfScrim = true,
  bool forcedDark = false,
  Color? backgroundColor,
}) {
  final clamped = initialPage.heightFactor.clamp(kLiveSheetMinPark, kLiveSheetMaxPark);
  final motion = LivePillarConfig.motionProfileOf(context);
  return Navigator.of(context).push<T>(
    _LiveFluidSheetRoute<T>(
      initialFraction: clamped,
      motionProfile: motion,
      clearHalfScrim: clearHalfScrim,
      forcedDark: forcedDark,
      backgroundColor: backgroundColor,
      rootPage: initialPage,
    ),
  );
}

class _LiveFluidSheetRoute<T> extends PopupRoute<T> {
  new({
    required this.initialFraction,
    required this.motionProfile,
    required this.clearHalfScrim,
    required this.forcedDark,
    required this.rootPage,
    this.backgroundColor,
  });

  final double initialFraction;
  final LiveMotionProfile motionProfile;
  final bool clearHalfScrim;
  final bool forcedDark;
  final LiveTrayPage rootPage;
  final Color? backgroundColor;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => false;
  @override
  String? get barrierLabel => '关闭面板';
  @override
  Duration get transitionDuration => motionProfile.sheetEnterDuration;
  @override
  Duration get reverseTransitionDuration => motionProfile.sheetExitDuration;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final host = _LiveFluidSheetHost(
      routeAnimation: animation,
      initialFraction: initialFraction,
      clearHalfScrim: clearHalfScrim,
      rootPage: rootPage,
      backgroundColor: backgroundColor,
    );
    return forcedDark
        ? Theme(
            data: LiveTheme(primaryColor: Theme.of(context).colorScheme.primary).dark,
            child: host,
          )
        : host;
  }
}

class _LiveFluidSheetHost extends StatefulWidget {
  const new({
    required this.routeAnimation,
    required this.initialFraction,
    required this.clearHalfScrim,
    required this.rootPage,
    this.backgroundColor,
  });

  final Animation<double> routeAnimation;
  final double initialFraction;
  final bool clearHalfScrim;
  final LiveTrayPage rootPage;
  final Color? backgroundColor;

  @override
  State<_LiveFluidSheetHost> createState() => _LiveFluidSheetHostState();
}

class _LiveFluidSheetHostState extends State<_LiveFluidSheetHost>
    with SingleTickerProviderStateMixin
    implements LiveTrayController {
  late double _fraction = widget.initialFraction;
  late final LiveSpringController _spring;
  late final List<LiveTrayPage> _pages = [widget.rootPage];
  final List<double> _savedFractions = [];
  bool _dragging = false;
  bool _overscrollPulling = false;
  double? _lastCrossedDetent;
  int _trayDirection = 1;

  @override
  int get pageDepth => _pages.length;
  @override
  bool get canPopPage => _pages.length > 1;
  @override
  LiveTrayPage get currentPage => _pages.last;

  @override
  void initState() {
    super.initState();
    _spring = LiveSpringController(vsync: this, initialValue: widget.initialFraction)
      ..addListener(() {
        if (mounted) setState(() => _fraction = _spring.value.clamp(0.06, kLiveSheetMaxPark + 0.015));
      });
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  void _springTo(double target, {double initialVelocity = 0, LiveSpringKind kind = LiveSpringKind.morph}) {
    final clamped = target.clamp(kLiveSheetMinPark, kLiveSheetMaxPark);
    final profile = LivePillarConfig.motionProfileOf(context);
    _spring.animateTo(clamped, kind: kind, profile: profile, initialVelocity: initialVelocity, additiveVelocity: true);
    if (profile.isInstant && mounted) setState(() => _fraction = clamped);
  }

  @override
  void pushPage(LiveTrayPage page) {
    if (!mounted) return;
    LiveHaptics.tick(context);
    _savedFractions.add(_fraction);
    setState(() {
      _trayDirection = 1;
      _pages.add(page);
    });
    _springTo(page.heightFactor);
  }

  @override
  bool popPage() {
    if (!mounted || _pages.length <= 1) return false;
    LiveHaptics.tick(context);
    final restored = _savedFractions.isNotEmpty ? _savedFractions.removeLast() : widget.initialFraction;
    setState(() {
      _trayDirection = -1;
      _pages.removeLast();
    });
    _springTo(restored);
    return true;
  }

  @override
  void replaceTopPage(LiveTrayPage page) {
    if (!mounted || _pages.isEmpty) return;
    setState(() {
      _trayDirection = 1;
      _pages[_pages.length - 1] = page;
    });
    _springTo(page.heightFactor);
  }

  void _toggleHalfOrFull() {
    LiveHaptics.tick(context);
    _springTo(_fraction > 0.72 ? kLiveSheetDetentHalf : kLiveSheetDetentFull, kind: LiveSpringKind.spatial);
  }

  void _applyDeltaDy(double dy, double usableH) {
    if (usableH <= 80) return;
    final next = (_fraction - dy / usableH).clamp(0.08, kLiveSheetMaxPark);
    _spring.jumpTo(next);
    for (final detent in kLiveSheetGoldenDetents) {
      if ((_fraction >= detent) != (next >= detent) && _lastCrossedDetent != detent) {
        _lastCrossedDetent = detent;
        LiveHaptics.tick(context);
      }
    }
    setState(() => _fraction = next);
  }

  void _settleDrag(double velocityPxPerSec, double usableH, LiveSheetPhysicsMode mode) {
    final result = resolveLiveSheetReleaseTarget(fraction: _fraction, velocityPxPerSec: velocityPxPerSec, mode: mode);
    setState(() {
      _dragging = _overscrollPulling = false;
      _lastCrossedDetent = null;
    });
    if (result.shouldDismiss) {
      Navigator.of(context).maybePop().ignore();
      return;
    }
    if (result.snappedToDetent) LiveHaptics.snap(context);
    final fracVel = usableH > 80 ? (-velocityPxPerSec / usableH).clamp(-4.5, 4.5) : 0.0;
    _springTo(result.targetFraction, initialVelocity: fracVel, kind: LiveSpringKind.spatial);
  }

  bool _handleInnerScroll(ScrollNotification n, double usableH, LiveSheetPhysicsMode mode) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is OverscrollNotification && n.overscroll < 0 && n.metrics.pixels <= 0.5) {
      _overscrollPulling = true;
      _dragging = true;
      _applyDeltaDy(-n.overscroll, usableH);
    } else if (n is ScrollUpdateNotification && _overscrollPulling && (n.scrollDelta ?? 0) > 0) {
      _applyDeltaDy(-(n.scrollDelta ?? 0), usableH);
    } else if (n is ScrollEndNotification && _overscrollPulling) {
      _settleDrag(n.dragDetails?.primaryVelocity ?? 0, usableH, mode);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final sheetMode = LivePillarConfig.sheetModeOf(context);
    final clearHalfScrim = widget.clearHalfScrim && LivePillarConfig.clearHalfScrimOf(context);
    final kbInset = media.viewInsets.bottom;
    final botSafe = kbInset > 0 ? 0.0 : media.padding.bottom;
    final usableH = math.max<double>(220, media.size.height - media.padding.top - kbInset);
    final minCardH = math.min<double>(210, usableH * 0.44);
    final desiredH = usableH * _fraction;
    final cardH = desiredH.clamp(minCardH, usableH * kLiveSheetMaxPark);
    final baseAlpha = computeLiveSheetScrimAlpha(fraction: _fraction, clearHalfScrim: clearHalfScrim);
    final cardColor = widget.backgroundColor ?? tokens.surface;
    final active = currentPage;
    final enterCurve = LiveSymmetricSpringCurve();
    const radius = BorderRadius.vertical(top: Radius.circular(20));

    final sheetCard = Transform.translate(
      offset: Offset(0, desiredH < minCardH ? (minCardH - desiredH) : 0),
      child: Padding(
        padding: EdgeInsets.only(bottom: kbInset),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: Material(
            key: const ValueKey('live_fluid_sheet_card'),
            color: cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(
                color: _fraction <= kLiveSheetClearScrimThreshold ? tokens.borderStrong : tokens.borderSubtle,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: double.infinity,
              height: cardH + botSafe,
              child: Padding(
                padding: EdgeInsets.only(bottom: botSafe),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LiveFluidSheetHeader(
                      page: active,
                      fraction: _fraction,
                      dragging: _dragging,
                      canPopPage: canPopPage,
                      onDragStart: (_) => setState(() => _dragging = true),
                      onDragUpdate: (d) => _applyDeltaDy(d.delta.dy, usableH),
                      onDragEnd: (d) => _settleDrag(d.primaryVelocity ?? 0, usableH, sheetMode),
                      onToggleDetent: _toggleHalfOrFull,
                      onPopPage: popPage,
                      onClose: () => Navigator.of(context).pop(),
                    ),
                    Divider(height: 1, thickness: 0.8, color: tokens.borderSubtle),
                    Expanded(
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (n) => _handleInnerScroll(n, usableH, sheetMode),
                        child: LiveStageSwitcher(
                          stageKey: 'sheet_${_pages.length}_${active.title}',
                          slideOffsetX: _trayDirection * 10,
                          child: active.scrollableBody
                              ? SingleChildScrollView(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                                  child: Builder(builder: active.builder),
                                )
                              : Builder(builder: active.builder),
                        ),
                      ),
                    ),
                    if (active.footer case final footer?) ...[
                      Divider(height: 1, thickness: 0.8, color: tokens.borderSubtle),
                      Container(
                        key: const ValueKey('live_fluid_sheet_footer'),
                        color: cardColor,
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                        child: footer,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return PopScope(
      canPop: !canPopPage,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && canPopPage) popPage();
      },
      child: EscapeBack(
        onEscape: canPopPage ? popPage : () => Navigator.of(context).maybePop().ignore(),
        child: LiveTrayScope(
          controller: this,
          depth: _pages.length,
          child: AnimatedBuilder(
            animation: widget.routeAnimation,
            child: sheetCard,
            builder: (ctx, child) {
              final t = enterCurve.transform(widget.routeAnimation.value.clamp(0.0, 1.0));
              final alpha = (baseAlpha * t).round().clamp(0, 84);
              return Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    key: const ValueKey('live_fluid_sheet_backdrop'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).pop(),
                    child: ColoredBox(
                      key: const ValueKey('live_fluid_sheet_scrim'),
                      color: Color.fromARGB(alpha, 8, 11, 16),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionalTranslation(translation: Offset(0, 1 - t), child: child),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
