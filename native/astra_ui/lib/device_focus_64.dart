import 'package:material_ui/material_ui.dart';

class DeviceFocus64 extends StatefulWidget {
  const DeviceFocus64({
    super.key,
    required this.child,
    this.accent,
    this.radius = 12,
    this.television = false,
  });

  final Widget child;
  final Color? accent;
  final double radius;
  final bool television;

  @override
  State<DeviceFocus64> createState() => _DeviceFocus64State();
}

class _DeviceFocus64State extends State<DeviceFocus64> {
  static const Duration _duration = Duration(milliseconds: 140);
  bool _focused = false;

  void _onFocusChange(bool focused) {
    if (mounted && _focused != focused) setState(() => _focused = focused);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    final double r = widget.radius > 0 ? widget.radius : 0;
    final Color onSurface = theme.colorScheme.onSurface;
    final tone = widget.accent ?? theme.colorScheme.primary;
    final Color accent = !isDark && tone.computeLuminance() > 0.62
        ? Color.lerp(tone, onSurface, 0.35)!
        : tone;
    final Color backing = isDark
        ? accent.withValues(alpha: 0.5)
        : Color.lerp(onSurface, accent, 0.3)!.withValues(alpha: 0.88);
    final double fillAlpha = widget.television ? (isDark ? 0.14 : 0.10) : (isDark ? 0.11 : 0.07);

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _onFocusChange,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: _focused ? 1.0 : 0.0),
        duration: reduced ? Duration.zero : _duration,
        curve: Curves.easeOutCubic,
        builder: (BuildContext context, double value, Widget? child) {
          final double t = reduced ? (_focused ? 1.0 : 0.0) : value;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: t > 0 ? accent.withValues(alpha: fillAlpha * t) : null,
              borderRadius: BorderRadius.circular(r),
            ),
            child: CustomPaint(
              foregroundPainter: _DeviceFocusPainter(t, accent, backing, r, widget.television, isDark),
              child: child,
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _DeviceFocusPainter extends CustomPainter {
  const _DeviceFocusPainter(this.progress, this.accent, this.backing, this.radius, this.television, this.isDark);

  final double progress;
  final Color accent;
  final Color backing;
  final double radius;
  final bool television;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || size.isEmpty) return;
    final double rawInset = television ? (isDark ? 1.0 : 2.0) : 0.75;
    final double half = size.shortestSide / 2;
    final double inset = rawInset < half ? rawInset : half;
    final RRect ring = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(inset),
      Radius.circular(radius > inset ? radius - inset : 0),
    );
    Paint stroke(double w, Color c) => Paint()..style = PaintingStyle.stroke..strokeWidth = w..color = c;
    if (television) {
      canvas.drawRRect(ring, stroke(4, backing.withValues(alpha: backing.a * progress)));
      canvas.drawRRect(ring, stroke(2, Colors.white.withValues(alpha: 0.96 * progress)));
      return;
    }
    canvas.drawRRect(ring, stroke(1.5, accent.withValues(alpha: 0.92 * progress)));
  }

  @override
  bool shouldRepaint(_DeviceFocusPainter o) =>
      progress != o.progress || accent != o.accent || backing != o.backing || radius != o.radius || television != o.television || isDark != o.isDark;
}
