import 'package:material_ui/material_ui.dart';

/// A still frame, a wallpaper and a video must all retain a visible selection.
/// Live blur is only worth sampling when there is static content behind the bar.
enum AstraNavigationMaterial {
  opaque, tinted, frosted;

  static AstraNavigationMaterial resolve({
    required bool enabled,
    required bool wallpaper,
    required bool moving,
    required bool highContrast,
    required bool reducedMotion,
  }) {
    if (!enabled || highContrast) return opaque;
    if (!wallpaper || moving || reducedMotion) return tinted;
    return frosted;
  }

  Color fill(ColorScheme colors, double strength) => switch (this) {
    opaque => colors.surfaceContainer,
    tinted => Color.alphaBlend(
      colors.primary.withValues(alpha: .035), colors.surfaceContainerLow),
    frosted => colors.surfaceContainer.withValues(alpha: .56 + .29 * strength.clamp(0,1)),
  };
}
