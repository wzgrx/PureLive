import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Mobile pages pushed and popped with a spring slide (`320 ms` push / `280 ms`
/// pop), respecting `MediaQuery.disableAnimationsOf(context)`.
///
/// Only positions and painted shades change (zero `OpacityLayer`s during the
/// slide so 120 Hz video stays smooth).
class SpringPageTransitionsBuilder extends PageTransitionsBuilder {
  /// Creates the mobile spring page transitions builder.
  const new();

  /// How long a mobile push takes (`320 ms`).
  static const Duration duration = AppDurations.pageMobile;

  /// How long a mobile pop takes (`280 ms`).
  static const Duration reverseDuration = AppDurations.pageMobileReverse;

  /// How long a desktop fade-through takes (`180 ms`).
  static const Duration desktopDuration = AppDurations.pageDesktop;

  @override
  Duration get transitionDuration => duration;

  @override
  Duration get reverseTransitionDuration => reverseDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T>? route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SpringPageTransition(animation: animation, secondaryAnimation: secondaryAnimation, child: child);
}

/// Desktop/TV fade-through route transition (`180 ms`), honoring
/// `MediaQuery.disableAnimationsOf(context)` with an instant swap.
class DesktopFadePageTransitionsBuilder extends PageTransitionsBuilder {
  /// Creates the desktop fade-through page transitions builder.
  const new();

  /// How long a desktop fade-through takes (`180 ms`).
  static const Duration duration = AppDurations.pageDesktop;

  @override
  Duration get transitionDuration => duration;

  @override
  Duration get reverseTransitionDuration => duration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T>? route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final enter = CurvedAnimation(parent: animation, curve: AppCurves.standard, reverseCurve: AppCurves.exit);
    final backdrop = Theme.of(context).scaffoldBackgroundColor.a < 1 ? LiveColorTokens.of(context).canvas : null;
    final content = backdrop == null
        ? child
        : CustomPaint(
            painter: _TransitionBackdropPainter(enter, color: backdrop),
            child: child,
          );
    return FadeTransition(opacity: enter, child: content);
  }
}

/// The spring slide transition of [SpringPageTransitionsBuilder].
///
/// Honors `MediaQuery.disableAnimationsOf(context)` by returning [child]
/// directly without sliding or shading when animations are disabled.
class SpringPageTransition extends StatelessWidget {
  /// Creates the transition.
  const new({required this.animation, required this.secondaryAnimation, required this.child, super.key});

  /// This page coming in (0 -> 1) or going out (1 -> 0).
  final Animation<double> animation;

  /// The next page coming over this one (0 -> 1) or leaving it (1 -> 0).
  final Animation<double> secondaryAnimation;

  /// The page.
  final Widget child;

  static final Curve _in = SpringCurve(AppMotion.pageTransitionSpring, SpringPageTransitionsBuilder.duration);
  static final Curve _out = SpringCurve(
    AppMotion.pageTransitionSpring,
    SpringPageTransitionsBuilder.reverseDuration,
  ).flipped;

  /// How far the page under moves: a quarter of the width.
  static const double underShift = 0.25;

  /// How dark the page under gets.
  static const double underShade = 0.16;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final enter = CurvedAnimation(parent: animation, curve: _in, reverseCurve: _out);
    final under = CurvedAnimation(parent: secondaryAnimation, curve: _in, reverseCurve: _out);
    final backdrop = Theme.of(context).scaffoldBackgroundColor.a < 1 ? LiveColorTokens.of(context).canvas : null;
    return SlideTransition(
      position: under.drive(Tween(begin: Offset.zero, end: Offset(rtl ? underShift : -underShift, 0))),
      transformHitTests: false,
      child: SlideTransition(
        position: enter.drive(Tween(begin: Offset(rtl ? -1 : 1, 0), end: Offset.zero)),
        child: CustomPaint(
          painter: _EdgeShadowPainter(enter, rtl: rtl, backdrop: backdrop),
          foregroundPainter: _ShadePainter(under),
          child: child,
        ),
      ),
    );
  }
}

class _TransitionBackdropPainter extends CustomPainter {
  new(this.animation, {required this.color}) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_TransitionBackdropPainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.color != color;
}

class _EdgeShadowPainter extends CustomPainter {
  new(this.animation, {required this.rtl, this.backdrop}) : super(repaint: animation);

  final Animation<double> animation;
  final bool rtl;
  final Color? backdrop;

  static const double width = 16;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    if (backdrop case final color?) {
      canvas.drawRect(Offset.zero & size, Paint()..color = color);
    }
    final alpha = 0.18 * (1 - t);
    final rect = rtl ? Rect.fromLTWH(size.width, 0, width, size.height) : Rect.fromLTWH(-width, 0, width, size.height);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: rtl ? Alignment.centerLeft : Alignment.centerRight,
        end: rtl ? Alignment.centerRight : Alignment.centerLeft,
        colors: [
          Colors.black.withValues(alpha: alpha),
          Colors.black.withValues(alpha: 0),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_EdgeShadowPainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.rtl != rtl || oldDelegate.backdrop != backdrop;
}

class _ShadePainter extends CustomPainter {
  new(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: SpringPageTransition.underShade * t),
    );
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_ShadePainter oldDelegate) => oldDelegate.animation != animation;
}
