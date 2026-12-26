import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// PureLive v6.0 frosted translucent surface (`DS-068`, `DS-111`): a single
/// lightweight `BackdropFilter(sigma: 14)` + theme-aware translucent fill +
/// optional 1 px hairline border and soft drop shadow.
///
/// Harmonizes Light Paper, Dark Theater, and OLED Pure Black surfaces across
/// floating navigation capsules (`LiquidGlassBar`), docked custom-background
/// chrome (`CustomBackgroundSurface`), and desktop title bars. Never rendered
/// over live video.
///
/// When [blur] is false (reduced GPU/memory mode), renders an opaque-tinted
/// surface with the same hairline border and elevation shadow without blurring
/// what lies behind it.
class FrostedSurface extends StatelessWidget {
  /// Creates a frosted translucent surface around [child].
  const new({
    required this.child,
    this.radius = GlassMetrics.barRadius,
    this.borderRadius,
    this.blur = true,
    this.sigma = GlassMetrics.blurSigma,
    this.frost = 0.5,
    this.border = true,
    this.elevated = true,
    this.surfaceColor,
    super.key,
  });

  /// The content rendered inside the frosted pane.
  final Widget child;

  /// Corner radius when [borderRadius] is omitted.
  final double radius;

  /// Explicit corner geometry (supports directional radii); overrides [radius].
  final BorderRadiusGeometry? borderRadius;

  /// Whether to blur what lies behind the surface.
  final bool blur;

  /// Gaussian blur sigma applied when [blur] is true (`14` by default).
  final double sigma;

  /// Frost density (`0` light frost to `1` heavy frost).
  final double frost;

  /// Whether to draw a 1 px hairline outline around the surface.
  final bool border;

  /// Whether to cast a soft floating drop shadow beneath the surface.
  final bool elevated;

  /// Optional base surface colour override; defaults to `LiveColorTokens`
  /// elevated (when [elevated]) or L1 surface (when docked).
  final Color? surfaceColor;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = borderRadius ?? BorderRadius.circular(radius);
    final square = shape == BorderRadius.zero;
    final base = surfaceColor ?? (elevated ? tokens.elevated : tokens.surface);
    final alpha = GlassMetrics.surfaceAlpha(blur: blur, dark: dark, pureBlack: tokens.isPureBlack, frost: frost);
    final hairline = tokens.isPureBlack ? tokens.borderStrong : tokens.borderSubtle;

    final pane = DecoratedBox(
      key: const ValueKey('glass-pane'),
      decoration: BoxDecoration(
        color: base.withValues(alpha: alpha),
        borderRadius: square ? null : shape,
        border: border ? Border.all(color: hairline) : null,
      ),
      child: child,
    );

    final filtered = blur
        ? BackdropFilter(
            key: const ValueKey('glass-blur'),
            filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: pane,
          )
        : pane;

    final clipped = square
        ? (blur ? ClipRect(child: filtered) : filtered)
        : ClipRRect(borderRadius: shape, child: filtered);

    if (!elevated) return clipped;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: square ? null : shape,
        boxShadow: [
          BoxShadow(
            color: OnVideoColors.ground.withValues(alpha: dark ? 0.34 : 0.10),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: clipped,
    );
  }
}

/// Backward-compatible alias for [FrostedSurface].
typedef GlassSurface = FrostedSurface;

/// Shared metrics for [FrostedSurface] and floating navigation bars (`DS-068`).
abstract final class GlassMetrics {
  /// Standard Gaussian blur sigma for frosted surfaces (`14`).
  static const double blurSigma = 14;

  /// Transparent backdrop constant for floating chrome.
  static const Color clear = OnVideoColors.clear;

  /// A floating bar's corners: a full capsule at [barHeight].
  static const double barRadius = 34;

  /// The floating bottom bar's height.
  static const double barHeight = 68;

  /// The compact floating bar's height (`Settings.homeBottomBarCompact`).
  static const double barHeightCompact = 56;

  /// The compact plain Material `NavigationBar` height.
  static const double plainBarHeightCompact = 64;

  /// Horizontal side margin and minimum bottom clearance for floating bars.
  static const double barMargin = 12;

  /// Maximum width of a centred floating navigation capsule on wide viewports.
  static const double barMaxWidth = 560;

  /// Computes surface opacity for [FrostedSurface] across Light Paper, Dark
  /// Theater, and OLED Pure Black so floating chrome stays legible without
  /// smudging cards or badges scrolled underneath.
  static double surfaceAlpha({required bool blur, required bool dark, required bool pureBlack, double frost = 0.5}) {
    final amount = frost.clamp(0.0, 1.0);
    if (!blur) return 0.96;
    if (pureBlack) return 0.84 + 0.10 * amount;
    if (dark) return 0.78 + 0.14 * amount;
    return 0.80 + 0.14 * amount;
  }

  /// Bottom clearance under a floating navigation capsule from the screen edge.
  static double barGap({required double safeBottom, required bool ios}) {
    if (safeBottom <= 0) return barMargin;
    if (ios) return math.max(barMargin, safeBottom - 14);
    if (safeBottom > 40) return safeBottom + barMargin;
    return math.max(barMargin, safeBottom / 2 + 8);
  }
}

/// Bottom clearance reserved by a floating navigation bar so scrollables and
/// floating jump buttons stay clear of the capsule.
class GlassBarInset extends InheritedWidget {
  /// Provides [inset] to descendants.
  const new({required this.inset, required super.child, super.key});

  /// The height covered at the bottom of the viewport.
  final double inset;

  /// The inset in scope, or `0` when no floating bar is present.
  static double of(BuildContext context) => maybeOf(context) ?? 0;

  /// The inset in scope, or `null` when no [GlassBarInset] ancestor exists.
  static double? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GlassBarInset>()?.inset;

  @override
  bool updateShouldNotify(GlassBarInset oldWidget) => oldWidget.inset != inset;
}

/// Adds [GlassBarInset] bottom clearance onto [EdgeInsets].
extension GlassBarPadding on EdgeInsets {
  /// Returns these insets with [GlassBarInset.of] added to the bottom edge.
  EdgeInsets withGlassBar(BuildContext context) => copyWith(bottom: bottom + GlassBarInset.of(context));
}
