import 'package:material_ui/material_ui.dart';

/// The shared fan-medal palette: a nine-band scale that walks from deep teal
/// through blue, violet, magenta and red to amber and gold as the level rises.
/// Every five levels reads as a new rank without jumping backwards. The first
/// eight bands are dark enough for white words; 41+ is gold with black words
/// (the renderer picks the ink by contrast). [dark] dims the band eight points
/// of HSL lightness for a dark surface; the hue and level meaning stay.
///
/// Xiaohongshu was the first site to use it; the generic badge uses it whenever
/// a site supplies a level but no native RGB and no explicit colour.
Color fanBadgeLevelColor(int level, {bool dark = false}) {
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

/// Shared visual roles for fallback fan medals and contrast-selected text.
abstract final class FanBadgeColors {
  /// Deep left stop when a platform supplies neither native RGB nor a level.
  static const Color defaultGradientStart = Color(0xFF0A164B);

  /// Light right stop of the default blue medal.
  static const Color defaultGradientEnd = Color(0xFF4A6BCE);

  /// Dark text or glyph edge selected against a medal's actual background.
  static const Color darkInk = Color(0xFF000000);

  /// Light text or glyph edge selected against a medal's actual background.
  static const Color lightInk = Color(0xFFFFFFFF);
}
