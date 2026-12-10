import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Unified platform fan-medal and level badge colour calculations.
abstract final class PlatformBadgeColors {
  /// Shared nine-band fan-medal palette from deep teal through blue, violet,
  /// magenta, red, and amber to gold (41+).
  ///
  /// When [dark] is true, dims lightness slightly (-0.08) for dark chat
  /// surfaces while preserving hue progression and >= 4.5:1 legibility.
  static Color level(int level, {bool dark = false}) {
    final base = Color(switch (level) {
      <= 5 => 0xFF0E7C6B,
      <= 10 => 0xFF126FA8,
      <= 15 => 0xFF2A4FB8,
      <= 20 => 0xFF5B36B8,
      <= 25 => 0xFF8E2FA8,
      <= 30 => 0xFFB02A5E,
      <= 35 => 0xFFB83232,
      <= 40 => 0xFF9A5A00,
      _ => 0xFFE8B93E,
    });
    if (!dark) return base;
    final hsl = HSLColor.fromColor(base);
    return hsl.withLightness((hsl.lightness - 0.08).clamp(0.0, 1.0)).toColor();
  }

  /// Douyu fan-medal colour by [level]; darkened to 40 % lightness on light themes.
  static Color douyuFan(int level, {required bool dark}) {
    final color = Color(switch (level) {
      <= 5 => 0xFF7DD0FD,
      <= 10 => 0xFF4CD5E1,
      <= 15 => 0xFFFB9D23,
      <= 20 => 0xFFFA791F,
      <= 25 => 0xFFFA4C1C,
      <= 30 => 0xFFAC38D3,
      _ => 0xFF7C00E3,
    });
    return dark ? color : HSLColor.fromColor(color).withLightness(0.4).toColor();
  }

  /// Douyu user-level colour by [level]; darkened to 40 % lightness on light themes.
  static Color douyuUserLevel(int level, {required bool dark}) {
    final color = Color(switch (level) {
      <= 19 => 0xFFDED9C6,
      <= 29 => 0xFF94D256,
      <= 39 => 0xFF97B3D5,
      <= 69 => 0xFF3980F9,
      <= 79 => 0xFFB42CF4,
      <= 89 => 0xFFFA7B83,
      <= 99 => 0xFFF94D55,
      _ => 0xFFF5F241,
    });
    return dark ? color : HSLColor.fromColor(color).withLightness(0.4).toColor();
  }

  /// Huya fallback fan-medal colour by [level]; darkened to 38 % lightness on light themes.
  static Color huyaFan(int level, {required bool dark}) {
    final color = Color(switch (level) {
      <= 5 => 0xFF45B977,
      <= 10 => 0xFF369EDB,
      <= 15 => 0xFF8C6BDF,
      <= 20 => 0xFFD661A0,
      <= 25 => 0xFFE67648,
      <= 30 => 0xFFCDA13E,
      <= 35 => 0xFFC259DF,
      <= 40 => 0xFFDF5360,
      _ => 0xFFA58137,
    });
    return dark ? color : HSLColor.fromColor(color).withLightness(0.38).toColor();
  }

  /// WCAG-verified foreground ink on [background].
  static Color inkOn(Color background) => InkOnColor.contrastOn(background);
}

/// The shared fan-medal palette: a nine-band scale that walks from deep teal
/// through blue, violet, magenta and red to amber and gold as the level rises.
Color fanBadgeLevelColor(int level, {bool dark = false}) => PlatformBadgeColors.level(level, dark: dark);

/// Compatibility wrapper for [fanBadgeLevelColor] after retiring
/// `xiaohongshu_colors.dart`.
Color xiaohongshuFanBadgeColor(int level, {bool dark = false}) => PlatformBadgeColors.level(level, dark: dark);

/// Shared visual roles for fallback fan medals and contrast-selected text.
abstract final class FanBadgeColors {
  /// Deep left stop when a platform supplies neither native RGB nor a level.
  static const Color defaultGradientStart = Color(0xFF0A164B);

  /// Light right stop of the default blue medal.
  static const Color defaultGradientEnd = Color(0xFF4A6BCE);

  /// Dark text or glyph edge selected against a medal's actual background.
  static const Color darkInk = Color(0xFF000000);

  /// Light text or glyph edge selected against a medal's actual background.
  static const Color lightInk = InkOnColor.light;
}
