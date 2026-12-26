import 'dart:math' as math;

import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Minimum vertical clearance below `MediaQuery.padding.top` so floating island
/// capsules never occlude the top navigation bar, page title, or room controls.
const double kLiveTopBarSafeClearance = 58;

/// Global anti-occlusion viewport fence enforcing safe system insets, optional
/// `58 dp` top-bar clearance, keyboard avoidance, and readable `1.25x+` layout.
class LiveViewportSafe extends StatelessWidget {
  /// Wraps [child] inside PureLive's anti-occlusion safe viewport contract.
  const new({
    required this.child,
    this.clearTopBar = false,
    this.avoidKeyboard = true,
    this.horizontalPadding = 0,
    this.bottomPadding = 0,
    super.key,
  });

  /// Content protected by safe viewport insets.
  final Widget child;

  /// Adds [kLiveTopBarSafeClearance] below the status bar inset.
  final bool clearTopBar;

  /// Pads the bottom by `MediaQuery.viewInsetsOf(context).bottom` when true.
  final bool avoidKeyboard;

  /// Optional horizontal gutter inset.
  final double horizontalPadding;

  /// Extra bottom breathing room added on top of system safe area.
  final double bottomPadding;

  /// Top Y coordinate strictly below the status bar and `58 dp` top-bar no-fly zone.
  static double topOverlayOffset(BuildContext context) => MediaQuery.paddingOf(context).top + kLiveTopBarSafeClearance;

  /// Verifies that [element] stays inside [viewport] within optional [tolerance].
  static bool isWithinSafeBounds({required Rect viewport, required Rect element, double tolerance = 1}) {
    if (element.isEmpty || element.width.isNaN || element.height.isNaN) return false;
    return element.left >= viewport.left - tolerance &&
        element.top >= viewport.top - tolerance &&
        element.right <= viewport.right + tolerance &&
        element.bottom <= viewport.bottom + tolerance;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final top = media.padding.top + (clearTopBar ? kLiveTopBarSafeClearance : 0);
    final bottom =
        (avoidKeyboard ? media.viewInsets.bottom : 0.0) +
        (media.viewInsets.bottom > 0 ? 0.0 : media.padding.bottom) +
        bottomPadding;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        media.padding.left + horizontalPadding,
        top,
        media.padding.right + horizontalPadding,
        bottom,
      ),
      child: child,
    );
  }
}

/// Responsive dock row preventing secondary operator strips from crushing or
/// truncating primary actions under narrow widths or `1.25x+` font scaling.
class LiveBalancedDockRow extends StatelessWidget {
  /// Creates a balanced dock row pairing [primaryAction] with [secondarySlots].
  const new({
    required this.primaryAction,
    required this.secondarySlots,
    this.leftHand = false,
    this.gap = 8,
    this.maxSecondaryFraction = 0.54,
    this.stackOnLargeText = true,
    super.key,
  });

  /// Primary call-to-action kept unclipped inside the fold line.
  final Widget primaryAction;

  /// Secondary compact controls constrained to [maxSecondaryFraction].
  final Widget secondarySlots;

  /// Mirrors the row for left-handed thumb reach.
  final bool leftHand;

  /// Horizontal/vertical spacing between primary and secondary sections.
  final double gap;

  /// Maximum width ratio allocated to [secondarySlots] in single-row mode.
  final double maxSecondaryFraction;

  /// Stacks cleanly into two aligned rows when `textScaler >= 1.32x` on narrow screens.
  final bool stackOnLargeText;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalW = constraints.maxWidth.isFinite ? constraints.maxWidth : MediaQuery.sizeOf(context).width - 24;
        if (stackOnLargeText && textScale >= 1.32 && totalW < 340) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              secondarySlots,
              SizedBox(height: gap),
              primaryAction,
            ],
          );
        }
        final maxSlotsW = math.max<double>(96, (totalW - gap) * maxSecondaryFraction.clamp(0.25, 0.72));
        final boundedSlots = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxSlotsW),
          child: secondarySlots,
        );
        return Row(
          children: leftHand
              ? [Expanded(child: primaryAction), SizedBox(width: gap), boundedSlots]
              : [boundedSlots, SizedBox(width: gap), Expanded(child: primaryAction)],
        );
      },
    );
  }
}

/// Semantic-segment dot-separated metadata line (`主播 · B站 · 1.2万`) enforcing
/// segment-level [Wrap], tabular numerals, and single-card color budget `<= 1`.
class LiveEditorialMetaLine extends StatelessWidget {
  /// Creates a dot-separated metadata line with at most one optional accent alert.
  const new({required this.segments, this.alertLabel, this.alertColor, this.fontSize = 12, this.textColor, super.key});

  /// Ordered human-readable metadata segments rendered with `·` separators.
  final List<String> segments;

  /// Optional single actionable highlight badge (enforcing color budget `<= 1`).
  final String? alertLabel;

  /// Optional override color for [alertLabel]; defaults to [LiveColorTokens.live].
  final Color? alertColor;

  /// Base font size before `MediaQuery.textScaler`.
  final double fontSize;

  /// Optional override for secondary metadata text color.
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final clean = [
      for (final segment in segments)
        if (segment.trim().isNotEmpty) segment.trim(),
    ];
    final accent = alertColor ?? tokens.live;
    final textStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w500,
      color: textColor ?? tokens.inkSecondary,
      height: 1.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final dotStyle = textStyle.copyWith(color: tokens.inkMuted);
    final badgeText = alertLabel?.trim();
    return Wrap(
      spacing: 5.5,
      runSpacing: 2.5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < clean.length; i++) ...[
          if (i > 0) Text('·', style: dotStyle),
          Text(clean[i], style: textStyle),
        ],
        if (badgeText != null && badgeText.isNotEmpty)
          DecoratedBox(
            key: const ValueKey('live_editorial_meta_alert'),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isDark ? 0.2 : 0.12),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                badgeText,
                style: TextStyle(
                  fontSize: math.max(10.5, fontSize - 1),
                  fontWeight: FontWeight.w700,
                  color: accent,
                  height: 1.15,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
