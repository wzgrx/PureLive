import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// WCAG 2.1 contrast ratio helper (1.0 .. 21.0).
double contrastRatio64(Color foreground, Color background) {
  final fg = foreground.a < 1.0
      ? Color.alphaBlend(foreground, background)
      : foreground;
  final l1 = fg.computeLuminance();
  final l2 = background.computeLuminance();
  final light = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (light + 0.05) / (dark + 0.05);
}

/// Adjusts [foreground] luminance toward light or dark until WCAG contrast
/// against [background] reaches at least [minRatio] (default 4.5:1).
Color ensureContrast64(
  Color foreground,
  Color background, {
  double minRatio = 4.5,
}) {
  if (contrastRatio64(foreground, background) >= minRatio) return foreground;
  final bgLight = background.computeLuminance() > 0.36;
  final hsl = HSLColor.fromColor(foreground);
  var lo = bgLight ? 0.02 : hsl.lightness;
  var hi = bgLight ? hsl.lightness : 0.98;
  Color best = bgLight ? const Color(0xFF0A0D14) : const Color(0xFFF5F7FB);

  for (int i = 0; i < 18; i++) {
    final mid = (lo + hi) * 0.5;
    final candidate = hsl.withLightness(mid.clamp(0.02, 0.98)).toColor();
    if (contrastRatio64(candidate, background) >= minRatio) {
      best = candidate;
      if (bgLight) {
        lo = mid;
      } else {
        hi = mid;
      }
    } else {
      if (bgLight) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
  }
  return best;
}

/// Three-tier material rendering ladder (geometry & hit-boxes never change).
enum MaterialityTier64 {
  liquidGlass('liquidGlass', '液体玻璃', '导航胶囊与浮条使用透亮质感与边缘高光'),
  frostedStatic('frostedStatic', '静态磨砂', '零实时模糊开销，分层底色与细描边维持轻盈层次'),
  solidContrast('solidContrast', '纯色高对比', '高可读不透明表面，适合弱光、OLED 与低配设备');

  const MaterialityTier64(this.key, this.label, this.description);
  final String key;
  final String label;
  final String description;

  static MaterialityTier64 parse(Object? raw, {bool legacyGlass = true}) =>
      switch (raw) {
        'liquidGlass' => MaterialityTier64.liquidGlass,
        'frostedStatic' => MaterialityTier64.frostedStatic,
        'solidContrast' => MaterialityTier64.solidContrast,
        _ => legacyGlass
            ? MaterialityTier64.liquidGlass
            : MaterialityTier64.solidContrast,
      };
}

/// Three-tier adaptive workspace density (NF-Density).
enum DensityMode64 {
  gallery('gallery', '画廊', '大封面沉浸浏览'),
  balanced('balanced', '均衡', '双列封面与信息平衡'),
  hunter('hunter', '紧凑', '高密列表快速扫读');

  const DensityMode64(this.key, this.label, this.description);
  final String key;
  final String label;
  final String description;

  static DensityMode64 parse(Object? raw) => switch (raw) {
    'gallery' => DensityMode64.gallery,
    'hunter' => DensityMode64.hunter,
    _ => DensityMode64.balanced,
  };
}

/// Semantic 6.4 visual tokens exposed on ThemeData via ThemeExtension.
///
/// Follows optical neutral 90/8/2 color discipline (90% clean neutral canvas &
/// surface, 8% tonal hierarchy & hairline depth, 2% crisp brand accent) with
/// zero washed-out Material 3 lavender tints.
@immutable
class PureLiveTokens64 extends ThemeExtension<PureLiveTokens64> {
  const PureLiveTokens64({
    required this.isDark,
    required this.isOled,
    required this.materiality,
    required this.highContrast,
    required this.television,
    required this.canvas,
    required this.surface,
    required this.surfaceSecondary,
    required this.surfaceElevated,
    required this.ink,
    required this.inkMuted,
    required this.inkSubtle,
    required this.hairline,
    required this.cardHairline,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.onAccentSoft,
    required this.glassFill,
    required this.navCapsuleFill,
    required this.glassBorder,
    required this.glassSpecular,
    required this.topSpecularRim,
    required this.softShadows,
    required this.liveDot,
    required this.warning,
    required this.danger,
    required this.success,
    required this.dropHighlight,
  });

  final bool isDark;
  final bool isOled;
  final MaterialityTier64 materiality;
  final bool highContrast;
  final bool television;

  final Color canvas;
  final Color surface;
  final Color surfaceSecondary;
  final Color surfaceElevated;
  final Color ink;
  final Color inkMuted;
  final Color inkSubtle;
  final Color hairline;
  final Color cardHairline;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color onAccentSoft;
  final Color glassFill;
  final Color navCapsuleFill;
  final Color glassBorder;
  final Color glassSpecular;

  /// Linear/Apple-style 1px top inner specular highlight gradient for Dark & OLED
  /// cards and floating panels (transparent in highContrast / solidContrast).
  final LinearGradient topSpecularRim;

  /// Calibrated dual-layer ambient + key optical shadows for elevated surfaces.
  final List<BoxShadow> softShadows;

  final Color liveDot;
  final Color warning;
  final Color danger;
  final Color success;
  final Color dropHighlight;

  double get borderWidth => highContrast ? 1.5 : (isOled ? 0.9 : 0.75);

  Color readableAuthorColor(Color raw) =>
      ensureContrast64(raw, canvas, minRatio: highContrast ? 7.0 : 4.8);

  /// Safe lookup with automatic fallback from ambient ThemeData so isolated
  /// widget tests and Studio hosts never crash if constructed without AstraTheme.
  static PureLiveTokens64 of(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<PureLiveTokens64>();
    if (ext != null) return ext;
    return resolve(
      brightness: theme.brightness,
      accent: theme.colorScheme.primary,
      oled: theme.scaffoldBackgroundColor == Colors.black,
    );
  }

  static const _transparentRim = LinearGradient(
    colors: [Colors.transparent, Colors.transparent],
  );

  static PureLiveTokens64 resolve({
    required Brightness brightness,
    Color? accent,
    bool oled = false,
    MaterialityTier64 materiality = MaterialityTier64.liquidGlass,
    bool highContrast = false,
    bool television = false,
  }) {
    final dark = brightness == Brightness.dark;
    final Color canvas;
    final Color surface;
    final Color secondary;
    final Color elevated;
    final Color ink;
    final Color inkMuted;
    final Color inkSubtle;
    final Color hairline;
    final Color cardHairline;

    if (!dark) {
      canvas = const Color(0xFFF5F6F8);
      surface = const Color(0xFFFFFFFF);
      secondary = const Color(0xFFEDF0F4);
      elevated = const Color(0xFFE5E9F0);
      ink = highContrast ? const Color(0xFF000000) : const Color(0xFF0D1117);
      inkMuted =
          highContrast ? const Color(0xFF1A202B) : const Color(0xFF5A6577);
      inkSubtle =
          highContrast ? const Color(0xFF283140) : const Color(0xFF636E80);
      hairline =
          highContrast ? const Color(0xFF687387) : const Color(0xFFDDE2EA);
      cardHairline =
          highContrast ? const Color(0xFF687387) : const Color(0xFFE2E6EE);
    } else if (oled) {
      canvas = const Color(0xFF000000);
      surface = const Color(0xFF10131A);
      secondary = const Color(0xFF171B24);
      elevated = const Color(0xFF1E2430);
      ink = const Color(0xFFF4F6FA);
      inkMuted =
          highContrast ? const Color(0xFFE2E8F4) : const Color(0xFFAEB8C9);
      inkSubtle =
          highContrast ? const Color(0xFFC6D0E2) : const Color(0xFF8E99AD);
      hairline =
          highContrast ? const Color(0xFF75829C) : const Color(0xFF282E3D);
      cardHairline =
          highContrast ? const Color(0xFF75829C) : const Color(0xFF232938);
    } else {
      canvas = const Color(0xFF0C0E13);
      surface = const Color(0xFF151922);
      secondary = const Color(0xFF1C212D);
      elevated = const Color(0xFF232938);
      ink = const Color(0xFFF2F4F8);
      inkMuted =
          highContrast ? const Color(0xFFE0E6F2) : const Color(0xFFABB5C6);
      inkSubtle =
          highContrast ? const Color(0xFFC4CEE0) : const Color(0xFF8B96AA);
      hairline =
          highContrast ? const Color(0xFF75829C) : const Color(0xFF2B3242);
      cardHairline =
          highContrast ? const Color(0xFF75829C) : const Color(0xFF262D3B);
    }

    final rawAccent =
        accent ?? (dark ? const Color(0xFF82B3FF) : const Color(0xFF1E56C5));
    final minRatio = highContrast ? 7.0 : 4.6;
    final checkedBg = ensureContrast64(
      rawAccent,
      dark ? secondary : canvas,
      minRatio: minRatio,
    );
    final onAccent = contrastRatio64(Colors.white, checkedBg) >=
            contrastRatio64(const Color(0xFF081426), checkedBg)
        ? Colors.white
        : const Color(0xFF081426);
    final resolvedAccent = contrastRatio64(onAccent, checkedBg) >= 4.5
        ? checkedBg
        : ensureContrast64(checkedBg, onAccent, minRatio: 4.6);

    // 90/8/2 discipline: restrained tonal accent wash free of M3 lavender haze.
    final accentSoft = dark
        ? Color.alphaBlend(resolvedAccent.withValues(alpha: 0.18), surface)
        : Color.alphaBlend(resolvedAccent.withValues(alpha: 0.085), surface);
    final onAccentSoft =
        ensureContrast64(resolvedAccent, accentSoft, minRatio: 4.6);

    final Color glassFill;
    final Color navCapsuleFill;
    final Color glassBorder;
    final Color glassSpecular;
    switch (materiality) {
      case MaterialityTier64.liquidGlass:
        glassFill = dark
            ? surface.withValues(alpha: oled ? 0.88 : 0.86)
            : surface.withValues(alpha: 0.90);
        navCapsuleFill = dark
            ? Color.alphaBlend(surface.withValues(alpha: 0.94), canvas)
            : Color.alphaBlend(surface.withValues(alpha: 0.96), canvas);
        glassBorder = dark ? const Color(0xFF31394A) : const Color(0xFFD8DEE8);
        glassSpecular = dark
            ? Colors.white.withValues(alpha: 0.18)
            : Colors.white.withValues(alpha: 0.92);
      case MaterialityTier64.frostedStatic:
        glassFill = dark ? elevated : surface;
        navCapsuleFill = dark ? elevated : surface;
        glassBorder = hairline;
        glassSpecular = dark
            ? Colors.white.withValues(alpha: 0.11)
            : Colors.white.withValues(alpha: 0.72);
      case MaterialityTier64.solidContrast:
        glassFill = surface;
        navCapsuleFill = surface;
        glassBorder = highContrast ? ink.withValues(alpha: 0.72) : hairline;
        glassSpecular = Colors.transparent;
    }

    final LinearGradient topSpecularRim;
    if (highContrast || materiality == MaterialityTier64.solidContrast) {
      topSpecularRim = _transparentRim;
    } else if (dark) {
      final rimAlpha = oled ? 0.18 : 0.13;
      topSpecularRim = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        stops: const [0.04, 0.22, 0.78, 0.96],
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: rimAlpha),
          Colors.white.withValues(alpha: rimAlpha),
          Colors.white.withValues(alpha: 0.0),
        ],
      );
    } else {
      topSpecularRim = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        stops: const [0.06, 0.25, 0.75, 0.94],
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.85),
          Colors.white.withValues(alpha: 0.85),
          Colors.white.withValues(alpha: 0.0),
        ],
      );
    }

    final List<BoxShadow> softShadows;
    if (highContrast ||
        materiality == MaterialityTier64.solidContrast ||
        (dark && oled)) {
      softShadows = const [];
    } else if (dark) {
      softShadows = const [
        BoxShadow(
          color: Color(0x47000000),
          blurRadius: 18,
          spreadRadius: -2,
          offset: Offset(0, 7),
        ),
        BoxShadow(
          color: Color(0x29000000),
          blurRadius: 4,
          offset: Offset(0, 2),
        ),
      ];
    } else {
      softShadows = const [
        BoxShadow(
          color: Color(0x0D0D1117),
          blurRadius: 16,
          spreadRadius: -2,
          offset: Offset(0, 6),
        ),
        BoxShadow(
          color: Color(0x0A0D1117),
          blurRadius: 4,
          offset: Offset(0, 1),
        ),
      ];
    }

    return PureLiveTokens64(
      isDark: dark,
      isOled: oled,
      materiality: materiality,
      highContrast: highContrast,
      television: television,
      canvas: canvas,
      surface: surface,
      surfaceSecondary: secondary,
      surfaceElevated: elevated,
      ink: ink,
      inkMuted: inkMuted,
      inkSubtle: inkSubtle,
      hairline: hairline,
      cardHairline: cardHairline,
      accent: resolvedAccent,
      accentSoft: accentSoft,
      onAccent: onAccent,
      onAccentSoft: onAccentSoft,
      glassFill: glassFill,
      navCapsuleFill: navCapsuleFill,
      glassBorder: glassBorder,
      glassSpecular: glassSpecular,
      topSpecularRim: topSpecularRim,
      softShadows: softShadows,
      liveDot: const Color(0xFFFF4D57),
      warning: dark ? const Color(0xFFFFCA68) : const Color(0xFF9B5600),
      danger: dark ? const Color(0xFFFF8A90) : const Color(0xFFC22B35),
      success: dark ? const Color(0xFF5CE0A4) : const Color(0xFF0F7A4D),
      dropHighlight: resolvedAccent.withValues(alpha: dark ? 0.28 : 0.16),
    );
  }

  @override
  PureLiveTokens64 copyWith({
    bool? isDark,
    bool? isOled,
    MaterialityTier64? materiality,
    bool? highContrast,
    bool? television,
    Color? canvas,
    Color? surface,
    Color? surfaceSecondary,
    Color? surfaceElevated,
    Color? ink,
    Color? inkMuted,
    Color? inkSubtle,
    Color? hairline,
    Color? cardHairline,
    Color? accent,
    Color? accentSoft,
    Color? onAccent,
    Color? onAccentSoft,
    Color? glassFill,
    Color? navCapsuleFill,
    Color? glassBorder,
    Color? glassSpecular,
    LinearGradient? topSpecularRim,
    List<BoxShadow>? softShadows,
    Color? liveDot,
    Color? warning,
    Color? danger,
    Color? success,
    Color? dropHighlight,
  }) => PureLiveTokens64(
    isDark: isDark ?? this.isDark,
    isOled: isOled ?? this.isOled,
    materiality: materiality ?? this.materiality,
    highContrast: highContrast ?? this.highContrast,
    television: television ?? this.television,
    canvas: canvas ?? this.canvas,
    surface: surface ?? this.surface,
    surfaceSecondary: surfaceSecondary ?? this.surfaceSecondary,
    surfaceElevated: surfaceElevated ?? this.surfaceElevated,
    ink: ink ?? this.ink,
    inkMuted: inkMuted ?? this.inkMuted,
    inkSubtle: inkSubtle ?? this.inkSubtle,
    hairline: hairline ?? this.hairline,
    cardHairline: cardHairline ?? this.cardHairline,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    onAccent: onAccent ?? this.onAccent,
    onAccentSoft: onAccentSoft ?? this.onAccentSoft,
    glassFill: glassFill ?? this.glassFill,
    navCapsuleFill: navCapsuleFill ?? this.navCapsuleFill,
    glassBorder: glassBorder ?? this.glassBorder,
    glassSpecular: glassSpecular ?? this.glassSpecular,
    topSpecularRim: topSpecularRim ?? this.topSpecularRim,
    softShadows: softShadows ?? this.softShadows,
    liveDot: liveDot ?? this.liveDot,
    warning: warning ?? this.warning,
    danger: danger ?? this.danger,
    success: success ?? this.success,
    dropHighlight: dropHighlight ?? this.dropHighlight,
  );

  @override
  PureLiveTokens64 lerp(ThemeExtension<PureLiveTokens64>? other, double t) {
    if (other is! PureLiveTokens64) return this;
    // Cross-polarity switches snap immediately (zero mid-frame gray wash).
    if (isDark != other.isDark) return t < 0.5 ? this : other;
    return PureLiveTokens64(
      isDark: t < 0.5 ? isDark : other.isDark,
      isOled: t < 0.5 ? isOled : other.isOled,
      materiality: t < 0.5 ? materiality : other.materiality,
      highContrast: t < 0.5 ? highContrast : other.highContrast,
      television: t < 0.5 ? television : other.television,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSecondary: Color.lerp(surfaceSecondary, other.surfaceSecondary, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      inkSubtle: Color.lerp(inkSubtle, other.inkSubtle, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      cardHairline: Color.lerp(cardHairline, other.cardHairline, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      onAccentSoft: Color.lerp(onAccentSoft, other.onAccentSoft, t)!,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      navCapsuleFill: Color.lerp(navCapsuleFill, other.navCapsuleFill, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      glassSpecular: Color.lerp(glassSpecular, other.glassSpecular, t)!,
      topSpecularRim:
          LinearGradient.lerp(topSpecularRim, other.topSpecularRim, t) ??
              (t < 0.5 ? topSpecularRim : other.topSpecularRim),
      softShadows:
          BoxShadow.lerpList(softShadows, other.softShadows, t) ?? const [],
      liveDot: Color.lerp(liveDot, other.liveDot, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      success: Color.lerp(success, other.success, t)!,
      dropHighlight: Color.lerp(dropHighlight, other.dropHighlight, t)!,
    );
  }
}
