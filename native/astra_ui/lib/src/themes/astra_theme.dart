import 'package:material_ui/material_ui.dart';

import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import '../tokens/visual.dart';

/// Both the app and the Studio runtime start here. Host preferences replace
/// typography and transitions afterwards, without redefining surface colours.
abstract final class AstraTheme {
  static ThemeData build({
    required Brightness brightness,
    Color? accent,
    bool oled = false,
    bool television = false,
    bool highContrast = false,
    MaterialityTier64 materiality = MaterialityTier64.liquidGlass,
    String? fontFamily,
    TargetPlatform? platform,
  }) {
    final dark = brightness == Brightness.dark;
    final tokens = PureLiveTokens64.resolve(
      brightness: brightness,
      accent: accent,
      oled: oled,
      materiality: materiality,
      highContrast: highContrast,
      television: television,
    );
    final seed = ColorScheme.fromSeed(
      seedColor: accent ?? AstraPalette.brand,
      brightness: brightness,
      contrastLevel: highContrast ? .8 : 0,
    );
    final ink = tokens.ink;
    // Strip Material 3 lavender-blue surface/container wash to enforce 90/8/2
    // optical neutral discipline across Light, Dark, and OLED tiers.
    final colors = seed.copyWith(
      surface: tokens.canvas,
      surfaceDim: dark ? tokens.canvas : const Color(0xFFE6E9EF),
      surfaceBright: dark ? tokens.surfaceElevated : Colors.white,
      surfaceContainerLowest: dark ? tokens.canvas : Colors.white,
      surfaceContainerLow: tokens.surface,
      surfaceContainer: tokens.surfaceSecondary,
      surfaceContainerHigh: tokens.surfaceElevated,
      surfaceContainerHighest:
          dark ? const Color(0xFF2A303E) : const Color(0xFFE5E8EE),
      surfaceTint: Colors.transparent,
      onSurface: ink,
      onSurfaceVariant: highContrast ? ink : tokens.inkMuted,
      outline: highContrast ? tokens.inkMuted : tokens.hairline,
      outlineVariant: tokens.hairline,
      primary: tokens.accent,
      onPrimary: tokens.onAccent,
      primaryContainer: tokens.accentSoft,
      onPrimaryContainer: tokens.onAccentSoft,
      secondary: dark ? const Color(0xFFA6B2C6) : const Color(0xFF475468),
      onSecondary: dark ? const Color(0xFF0C0E13) : Colors.white,
      secondaryContainer: tokens.accentSoft,
      onSecondaryContainer: tokens.onAccentSoft,
      tertiaryContainer: tokens.surfaceSecondary,
      onTertiaryContainer: ink,
      error: tokens.danger,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      fontFamily: fontFamily,
      platform: platform,
      extensions: [tokens],
    );
    final text = base.textTheme;
    final title = text.titleLarge?.copyWith(
      fontSize: television ? 25 : 20,
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: -0.2,
    );
    final type = text.copyWith(
      titleLarge: title,
      titleMedium: text.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: television ? 19 : 16,
      ),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodySmall: text.bodySmall?.copyWith(height: 1.4),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    );
    final panel = SurfaceScale64.squircle(
      SurfaceScale64.card,
      side: BorderSide(color: tokens.cardHairline, width: tokens.borderWidth),
    );
    return base.copyWith(
      textTheme: type,
      scaffoldBackgroundColor: tokens.canvas,
      dividerColor: colors.outlineVariant,
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: tokens.canvas,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleTextStyle: title,
        centerTitle: false,
      ),
      cardTheme: base.cardTheme.copyWith(
        elevation: 0,
        shape: panel,
        color: tokens.surface,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: base.dialogTheme.copyWith(
        shape: panel,
        backgroundColor: tokens.surface,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        shape: panel,
        color: tokens.surface,
        elevation: 3,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: tokens.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: tokens.surface,
        selectedColor: tokens.accentSoft,
        secondarySelectedColor: tokens.accentSoft,
        surfaceTintColor: Colors.transparent,
        side: WidgetStateBorderSide.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return BorderSide(
            color: selected
                ? tokens.accent.withValues(alpha: dark ? 0.45 : 0.35)
                : tokens.cardHairline,
            width: tokens.borderWidth,
          );
        }),
        labelStyle: type.labelMedium?.copyWith(
          color: tokens.inkMuted,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: type.labelMedium?.copyWith(
          color: tokens.onAccentSoft,
          fontWeight: FontWeight.w600,
        ),
        shape: SurfaceScale64.squircle(10),
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        backgroundColor: tokens.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: tokens.accentSoft,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? tokens.accent : tokens.inkMuted,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? tokens.accent : tokens.inkMuted,
          );
        }),
      ),
      listTileTheme: base.listTileTheme.copyWith(
        titleTextStyle: type.titleMedium?.copyWith(color: ink),
        subtitleTextStyle:
            type.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return tokens.inkSubtle.withValues(alpha: dark ? 0.42 : 0.48);
          }
          if (states.contains(WidgetState.selected)) {
            return tokens.onAccent;
          }
          if (highContrast) return ink;
          return dark ? const Color(0xFFB4BFCE) : const Color(0xFF5A6577);
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return tokens.surfaceElevated.withValues(alpha: 0.55);
          }
          if (states.contains(WidgetState.selected)) {
            return tokens.accent;
          }
          return dark ? const Color(0xFF232A38) : const Color(0xFFE3E8F0);
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          if (states.contains(WidgetState.disabled)) {
            return tokens.hairline.withValues(alpha: 0.6);
          }
          if (highContrast) return ink;
          return dark ? const Color(0xFF606D84) : const Color(0xFF8C9AB0);
        }),
        trackOutlineWidth: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? 0.0 : 1.5;
        }),
      ),
      focusColor: television ? ink.withValues(alpha: .20) : base.focusColor,
    );
  }
}
