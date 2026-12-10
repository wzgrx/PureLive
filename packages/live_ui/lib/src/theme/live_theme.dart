import 'package:live_ui/src/theme/live_colors.dart';
import 'package:live_ui/src/theme/metrics.dart';
import 'package:live_ui/src/theme/page_transitions.dart';
import 'package:live_ui/src/widgets/app_chip.dart';
import 'package:live_ui/src/widgets/focus_ring.dart';
import 'package:material_ui/material_ui.dart';

/// PureLive v6.0 page transitions: `320 ms` spring slide on Android mobile,
/// crisp `180 ms` fade-through on desktop platforms (Windows, Linux, macOS),
/// all honoring `MediaQuery.disableAnimationsOf(context)`.
const PageTransitionsTheme appPageTransitionsTheme = PageTransitionsTheme(
  builders: <TargetPlatform, PageTransitionsBuilder>{
    TargetPlatform.android: SpringPageTransitionsBuilder(),
    TargetPlatform.windows: DesktopFadePageTransitionsBuilder(),
    TargetPlatform.linux: DesktopFadePageTransitionsBuilder(),
    TargetPlatform.macOS: DesktopFadePageTransitionsBuilder(),
  },
);

/// `AppBar.centerTitle` of the pages whose title 3.x centred.
const bool centredPageTitle = true;

/// A button's outline: the keyboard focus frame (`2 px` in [primary]) while
/// keyboard focus is active, else [outline] ([disabledOutline] when disabled),
/// or none. Equal frames compare equal, so a rebuilt theme does not animate.
@immutable
final class FocusFrame implements WidgetStateProperty<BorderSide?> {
  /// Creates the frame in [primary].
  const new(this.primary, {this.outline, this.disabledOutline});

  /// The frame's colour.
  final Color primary;

  /// The outline when not focused (an outlined button); null: none.
  final Color? outline;

  /// The outline when disabled.
  final Color? disabledOutline;

  @override
  BorderSide? resolve(Set<WidgetState> states) {
    if (states.contains(WidgetState.focused) && focusFramesShown) return BorderSide(color: primary, width: 2);
    if (states.contains(WidgetState.disabled) && disabledOutline != null) return BorderSide(color: disabledOutline!);
    return outline == null ? null : BorderSide(color: outline!);
  }

  @override
  bool operator ==(Object other) =>
      other is FocusFrame &&
      other.primary == primary &&
      other.outline == outline &&
      other.disabledOutline == disabledOutline;

  @override
  int get hashCode => Object.hash(primary, outline, disabledOutline);
}

@immutable
final class _SelectedColor implements WidgetStateProperty<Color?> {
  const new({required this.selected, required this.unselected});

  final Color selected;
  final Color unselected;

  @override
  Color resolve(Set<WidgetState> states) => states.contains(WidgetState.selected) ? selected : unselected;

  @override
  bool operator ==(Object other) =>
      other is _SelectedColor && other.selected == selected && other.unselected == unselected;

  @override
  int get hashCode => Object.hash(selected, unselected);
}

@immutable
final class _TabOverlay implements WidgetStateProperty<Color?> {
  const new(this.ink);

  final Color ink;

  @override
  Color? resolve(Set<WidgetState> states) {
    if (states.contains(WidgetState.pressed)) return ink.withValues(alpha: 0.12);
    if (states.contains(WidgetState.hovered)) return ink.withValues(alpha: 0.08);
    return Colors.transparent;
  }

  @override
  bool operator ==(Object other) => other is _TabOverlay && other.ink == ink;

  @override
  int get hashCode => ink.hashCode;
}

/// Resolves the app-wide font without overriding a platform's own default.
///
/// A downloaded font is registered under its stored id and wins. Windows keeps
/// Microsoft YaHei as its CJK default; every other platform gets null so
/// Flutter follows the device's system font and fallback chain.
String? resolveAppFontFamily({
  required String selectedName,
  required Iterable<String> customFonts,
  required bool isWindows,
}) {
  if (customFonts.contains(selectedName)) return selectedName;
  if (isWindows) return 'Microsoft YaHei';
  return null;
}

/// The 6-step PureLive v6.0 typography scale (`12 / 13 / 14 / 16 / 18 / 22`);
/// every [TextTheme] style is derived from these sizes with strictly
/// `FontWeight.w400` and `FontWeight.w600`.
@immutable
final class LiveFontSizes {
  /// Creates the 6-step sizes; defaults are `12 / 13 / 14 / 16 / 18 / 22`.
  const new({
    this.bodySmall = 12,
    this.bodyMedium = 13,
    this.bodyLarge = 14,
    this.titleMedium = 16,
    this.titleLarge = 18,
    this.headlineSmall = 22,
  });

  /// Reads the sizes [textTheme] was built with by [LiveTheme].
  factory of(TextTheme textTheme) {
    const defaults = LiveFontSizes();
    return LiveFontSizes(
      bodySmall: textTheme.bodySmall?.fontSize ?? defaults.bodySmall,
      bodyMedium: textTheme.bodyMedium?.fontSize ?? defaults.bodyMedium,
      bodyLarge: textTheme.bodyLarge?.fontSize ?? defaults.bodyLarge,
      titleMedium: textTheme.titleMedium?.fontSize ?? defaults.titleMedium,
      titleLarge: textTheme.titleLarge?.fontSize ?? defaults.titleLarge,
      headlineSmall: textTheme.headlineSmall?.fontSize ?? defaults.headlineSmall,
    );
  }

  /// Step 1 — Caption / micro badge / secondary subtitle (`12 px`).
  final double bodySmall;

  /// Step 2 — Compact metadata / group header (`13 px`).
  final double bodyMedium;

  /// Step 3 — Base body / minimum floor for menus, dialogs, settings & buttons (`14 px`).
  final double bodyLarge;

  /// Step 4 — Card titles / dialog subtitles / tab & drawer section headers (`16 px`).
  final double titleMedium;

  /// Step 5 — Canonical AppBar / PanelHeader / Settings page title (`18 px`).
  final double titleLarge;

  /// Step 6 — Hero / TV page display heading (`22 px`).
  final double headlineSmall;

  /// Semantic alias for [bodySmall] (`12 px`).
  double get caption => bodySmall;

  /// Semantic alias for [bodyMedium] (`13 px`).
  double get bodySm => bodyMedium;

  /// Semantic alias for [bodyLarge] (`14 px`).
  double get body => bodyLarge;

  /// Semantic alias for [titleMedium] (`16 px`).
  double get titleSm => titleMedium;

  /// Semantic alias for [titleLarge] (`18 px`).
  double get title => titleLarge;

  /// Semantic alias for [headlineSmall] (`22 px`).
  double get headline => headlineSmall;

  @override
  bool operator ==(Object other) =>
      other is LiveFontSizes &&
      other.bodySmall == bodySmall &&
      other.bodyMedium == bodyMedium &&
      other.bodyLarge == bodyLarge &&
      other.titleMedium == titleMedium &&
      other.titleLarge == titleLarge &&
      other.headlineSmall == headlineSmall;

  @override
  int get hashCode => Object.hash(bodySmall, bodyMedium, bodyLarge, titleMedium, titleLarge, headlineSmall);
}

/// The PureLive v6.0 3-mode design system theme builder (**Light Paper**,
/// **Dark Theater**, and **OLED Pure Black**), plus [forcedDarkOverlay] /
/// [theaterDark] for fullscreen video overlays.
///
/// Either a seed colour ([primaryColor]) or a whole [colorScheme] (system
/// dynamic palette) is given, never both.
@immutable
final class LiveTheme {
  /// Creates the theme.
  ///
  /// [pureBlack] activates OLED Pure Black (`#000000` canvas, `#0E0E10` L1,
  /// `#161618` L2, `#1E1E21` L3, `#2C2C30` hairline) in dark mode even when
  /// both [primaryColor] and [colorScheme] are omitted.
  const new({
    this.primaryColor,
    this.colorScheme,
    this.fontSizes = const LiveFontSizes(),
    this.fontFamily,
    this.schemeVariant,
    this.pureBlack = false,
  }) : assert(colorScheme == null || primaryColor == null, 'give a seed colour or a colour scheme, not both');

  /// The canonical PureLive brand seed blue (`#2E6FE0`).
  static const Color brandBlue = Color(0xFF2E6FE0);

  /// The WCAG AA Light Paper foreground/primary blue (`#235FD0`, 5.36:1 on
  /// `#F4F6FA` canvas and 5.80:1 on `#FFFFFF` cards).
  static const Color brandBlueLight = Color(0xFF235FD0);

  /// The Dark Theater & OLED brand blue (`#5B93F5`).
  static const Color brandBlueDark = Color(0xFF5B93F5);

  /// 3.x's legacy default theme colour (`Colors.blue`), migrated to [brandBlue].
  static const Color legacyBlue = Color(0xFF2196F3);

  /// Regular weight (`FontWeight.w400`).
  static const FontWeight regular = FontWeight.w400;

  /// Semi-bold weight (`FontWeight.w600`). PureLive strictly uses [regular]
  /// and [semiBold] across all CJK/Latin UI.
  static const FontWeight semiBold = FontWeight.w600;

  /// Dark-theme error foreground (`#FF6B57`), paired with [darkDynamicOnError].
  static const Color darkDynamicError = LiveSemanticColors.errorDark;

  /// Dark-theme ink on [darkDynamicError] (`#2A0604`, high WCAG contrast).
  static const Color darkDynamicOnError = LiveSemanticColors.onErrorDark;

  /// Dark-theme error container (`#4A1410`).
  static const Color darkDynamicErrorContainer = LiveSemanticColors.errorContainerDark;

  /// Dark-theme ink on [darkDynamicErrorContainer] (`#FFDAD6`).
  static const Color darkDynamicOnErrorContainer = LiveSemanticColors.onErrorContainerDark;

  /// Builds the standalone Dark Theater `ThemeData` (`#0F1116` canvas,
  /// `#161922` surface, `#1E222E` surface2, `#242938` elevated, `#F2F4F8` ink,
  /// `rgba(255,255,255,0.09)` hairline).
  static ThemeData theaterDark({
    Color? primaryColor,
    ColorScheme? colorScheme,
    LiveFontSizes fontSizes = const LiveFontSizes(),
    String? fontFamily,
    DynamicSchemeVariant? schemeVariant,
  }) => LiveTheme(
    primaryColor: primaryColor,
    colorScheme: colorScheme,
    fontSizes: fontSizes,
    fontFamily: fontFamily,
    schemeVariant: schemeVariant,
  )._build(Brightness.dark, forcedDarkTheater: true);

  /// Wraps fullscreen video panels, menus, and dialogs in the exact Dark
  /// Theater `ThemeData` regardless of whether the surrounding app is in Light
  /// Paper or OLED Pure Black mode, preserving [fontFamily], [LiveFontSizes],
  /// [TargetPlatform], and custom user accent colour from [context].
  static ThemeData forcedDarkOverlay(BuildContext context) {
    final ambient = Theme.of(context);
    final sizes = LiveFontSizes.of(ambient.textTheme);
    final family = ambient.textTheme.bodyLarge?.fontFamily ?? ambient.textTheme.bodyMedium?.fontFamily;
    final ambientPrimary = ambient.colorScheme.primary;
    final isDefaultBrand =
        ambientPrimary == brandBlue || ambientPrimary == brandBlueLight || ambientPrimary == brandBlueDark;
    return theaterDark(
      primaryColor: isDefaultBrand ? brandBlue : ambientPrimary,
      fontSizes: sizes,
      fontFamily: family,
      schemeVariant: DynamicSchemeVariant.fidelity,
    ).copyWith(platform: ambient.platform);
  }

  /// The seed colour.
  final Color? primaryColor;

  /// A complete palette (dynamic colour), used for both brightnesses as given.
  final ColorScheme? colorScheme;

  /// The 6-step font sizes.
  final LiveFontSizes fontSizes;

  /// The font family, see [resolveAppFontFamily].
  final String? fontFamily;

  /// How [primaryColor] becomes the palette; null keeps Material's tonalSpot.
  final DynamicSchemeVariant? schemeVariant;

  /// OLED Pure Black surfaces in dark mode ([LivePureBlack]).
  final bool pureBlack;

  /// The Light Paper theme.
  ThemeData get light => _build(Brightness.light);

  /// The Dark Theater (or OLED Pure Black when [pureBlack] is true) theme.
  ThemeData get dark => _build(Brightness.dark);

  TextTheme _textTheme(TextTheme base, LiveColorTokens tokens) {
    final localized = fontFamily != null ? base.apply(fontFamily: fontFamily) : base;
    TextStyle role(TextStyle? style, {required double size, required FontWeight weight}) =>
        (style ?? const TextStyle()).copyWith(fontSize: size, fontWeight: weight, color: tokens.ink);
    final sizes = fontSizes;
    return localized.copyWith(
      displayLarge: role(localized.displayLarge, size: sizes.bodySmall * 4.75, weight: semiBold),
      displayMedium: role(localized.displayMedium, size: sizes.bodySmall * 3.75, weight: semiBold),
      displaySmall: role(localized.displaySmall, size: sizes.bodySmall * 3.0, weight: semiBold),
      headlineLarge: role(localized.headlineLarge, size: sizes.titleLarge * 1.6, weight: semiBold),
      headlineMedium: role(localized.headlineMedium, size: sizes.titleLarge * 1.4, weight: semiBold),
      headlineSmall: role(localized.headlineSmall, size: sizes.headlineSmall, weight: semiBold),
      titleLarge: role(localized.titleLarge, size: sizes.titleLarge, weight: semiBold),
      titleMedium: role(localized.titleMedium, size: sizes.titleMedium, weight: semiBold),
      titleSmall: role(localized.titleSmall, size: sizes.bodyLarge, weight: semiBold),
      bodyLarge: role(localized.bodyLarge, size: sizes.bodyLarge, weight: regular),
      bodyMedium: role(localized.bodyMedium, size: sizes.bodyMedium, weight: regular),
      bodySmall: role(localized.bodySmall, size: sizes.bodySmall, weight: regular),
      labelLarge: role(localized.labelLarge, size: sizes.bodyLarge, weight: semiBold),
      labelMedium: role(localized.labelMedium, size: sizes.bodySmall, weight: regular),
      labelSmall: role(localized.labelSmall, size: sizes.bodySmall, weight: regular),
    );
  }

  static ColorScheme _applyLightPaperSurfaces(ColorScheme scheme, {required bool useDefaultBrand}) {
    const tokens = LiveColorTokens.lightPaper;
    return scheme.copyWith(
      primary: useDefaultBrand ? brandBlueLight : scheme.primary,
      onPrimary: useDefaultBrand ? const Color(0xFFFFFFFF) : scheme.onPrimary,
      surface: tokens.canvas,
      surfaceDim: const Color(0xFFE7EBF3),
      surfaceBright: tokens.surface,
      surfaceContainerLowest: tokens.surface,
      surfaceContainerLow: tokens.surface,
      surfaceContainer: tokens.surface2,
      surfaceContainerHigh: tokens.elevated,
      surfaceContainerHighest: const Color(0xFFE6EBF3),
      onSurface: tokens.ink,
      onSurfaceVariant: tokens.inkSecondary,
      outline: tokens.inkMuted,
      outlineVariant: const Color(0xFFDCE1EC),
      error: tokens.error,
      onError: tokens.onError,
      errorContainer: tokens.errorContainer,
      onErrorContainer: tokens.onErrorContainer,
      scrim: tokens.scrim,
    );
  }

  static ColorScheme _applyDarkTheaterSurfaces(ColorScheme scheme, {required bool useDefaultBrand}) {
    const tokens = LiveColorTokens.darkTheater;
    return scheme.copyWith(
      primary: useDefaultBrand ? brandBlueDark : scheme.primary,
      onPrimary: useDefaultBrand ? const Color(0xFF081B3A) : scheme.onPrimary,
      primaryContainer: useDefaultBrand ? const Color(0xFF1B3463) : scheme.primaryContainer,
      onPrimaryContainer: useDefaultBrand ? const Color(0xFFD6E4FF) : scheme.onPrimaryContainer,
      surface: tokens.canvas,
      surfaceDim: const Color(0xFF0B0D12),
      surfaceBright: const Color(0xFF2C3244),
      surfaceContainerLowest: const Color(0xFF12151D),
      surfaceContainerLow: tokens.surface,
      surfaceContainer: tokens.surface2,
      surfaceContainerHigh: tokens.elevated,
      surfaceContainerHighest: tokens.elevated,
      onSurface: tokens.ink,
      onSurfaceVariant: tokens.inkSecondary,
      outline: tokens.inkMuted,
      outlineVariant: const Color(0xFF2B3040),
      error: darkDynamicError,
      onError: darkDynamicOnError,
      errorContainer: darkDynamicErrorContainer,
      onErrorContainer: darkDynamicOnErrorContainer,
      scrim: tokens.scrim,
    );
  }

  ThemeData _build(Brightness brightness, {bool forcedDarkTheater = false}) {
    final isDark = brightness == Brightness.dark;
    final applyPureBlack = isDark && pureBlack && !forcedDarkTheater;
    final isDefaultBrand = colorScheme == null && (primaryColor == null || primaryColor == brandBlue);

    ColorScheme scheme;
    if (colorScheme != null) {
      scheme = colorScheme!;
      if (isDark) {
        scheme = scheme.copyWith(
          error: darkDynamicError,
          onError: darkDynamicOnError,
          errorContainer: darkDynamicErrorContainer,
          onErrorContainer: darkDynamicOnErrorContainer,
          scrim: AppScrims.modal,
        );
      }
      if (applyPureBlack) {
        scheme = LivePureBlack.apply(scheme);
      }
    } else {
      final seeded = ColorScheme.fromSeed(
        seedColor: primaryColor ?? brandBlue,
        brightness: brightness,
        dynamicSchemeVariant: schemeVariant ?? DynamicSchemeVariant.tonalSpot,
      );
      if (isDark) {
        scheme = _applyDarkTheaterSurfaces(seeded, useDefaultBrand: isDefaultBrand);
        if (applyPureBlack) {
          scheme = LivePureBlack.apply(scheme);
        }
      } else {
        scheme = _applyLightPaperSurfaces(seeded, useDefaultBrand: isDefaultBrand);
      }
    }

    final baseTokens = applyPureBlack
        ? LiveColorTokens.oledBlack
        : (isDark ? LiveColorTokens.darkTheater : LiveColorTokens.lightPaper);
    final colorTokens = baseTokens.copyWith(
      brand: scheme.primary,
      brandSoft: scheme.primary.withValues(alpha: isDark ? 0.18 : 0.12),
      focus: scheme.primary,
      error: scheme.error,
      onError: scheme.onError,
      errorContainer: scheme.errorContainer,
      onErrorContainer: scheme.onErrorContainer,
    );

    final textTheme = _textTheme(isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme, colorTokens);
    final base = ThemeData(
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[colorTokens],
    );
    final colors = base.colorScheme;
    final buttonTextStyle = textTheme.labelLarge?.copyWith(fontWeight: semiBold);

    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      scaffoldBackgroundColor: colors.surface,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        foregroundColor: colorTokens.ink,
        titleTextStyle: textTheme.titleLarge?.copyWith(color: colorTokens.ink, fontWeight: semiBold),
      ),
      pageTransitionsTheme: appPageTransitionsTheme,
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.label,
        tabAlignment: TabAlignment.center,
        labelStyle: textTheme.titleMedium?.copyWith(fontWeight: semiBold),
        unselectedLabelStyle: textTheme.titleMedium?.copyWith(fontWeight: regular),
        labelColor: colors.primary,
        unselectedLabelColor: colors.onSurfaceVariant.withValues(alpha: 0.8),
        splashBorderRadius: AppRadii.sm,
        overlayColor: _TabOverlay(colors.onSurface),
      ),
      chipTheme: appChipTheme(colors, textTheme),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 40),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          textStyle: buttonTextStyle,
          shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
        ).copyWith(side: FocusFrame(colors.primary)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            OutlinedButton.styleFrom(
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              textStyle: buttonTextStyle,
              shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
            ).copyWith(
              side: FocusFrame(
                colors.primary,
                outline: colorTokens.borderStrong,
                disabledOutline: colors.onSurface.withValues(alpha: 0.12),
              ),
            ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: colorTokens.surface,
          foregroundColor: colors.primary,
          minimumSize: const Size(64, 40),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          textStyle: buttonTextStyle,
          shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
        ).copyWith(side: FocusFrame(colors.primary, outline: colorTokens.borderSubtle)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          textStyle: buttonTextStyle,
          shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
        ).copyWith(side: FocusFrame(colors.primary)),
      ),
      iconButtonTheme: IconButtonThemeData(style: ButtonStyle(side: FocusFrame(colors.primary))),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorTokens.surface,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.card,
          side: BorderSide(color: colorTokens.borderSubtle),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.listRow),
        titleTextStyle: textTheme.bodyLarge?.copyWith(fontWeight: regular, color: colors.onSurface, height: 1.5),
        subtitleTextStyle: textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant, height: 1.45),
        leadingAndTrailingTextStyle: textTheme.labelMedium,
        iconColor: colors.onSurfaceVariant,
        minTileHeight: 56,
        minVerticalPadding: 6,
        selectedColor: colors.onSecondaryContainer,
        selectedTileColor: colors.secondaryContainer,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colorTokens.surface2,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        labelStyle: textTheme.bodyLarge?.copyWith(color: colorTokens.inkSecondary),
        hintStyle: textTheme.bodyLarge?.copyWith(color: colorTokens.inkMuted),
        border: OutlineInputBorder(
          borderRadius: AppRadii.input,
          borderSide: BorderSide(color: colorTokens.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.input,
          borderSide: BorderSide(color: colorTokens.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.input,
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 0,
        showDragHandle: true,
        dragHandleColor: colorTokens.borderStrong,
        backgroundColor: colorTokens.elevated,
        modalBackgroundColor: colorTokens.elevated,
        modalBarrierColor: colorTokens.scrim,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.panelTop),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        backgroundColor: colorTokens.elevated,
        titleTextStyle: textTheme.titleLarge?.copyWith(fontWeight: semiBold, color: colorTokens.ink),
        contentTextStyle: textTheme.bodyLarge?.copyWith(color: colorTokens.inkSecondary),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.dialog,
          side: BorderSide(color: colorTokens.borderSubtle),
        ),
        insetPadding: const EdgeInsets.all(AppSpacing.md),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.inverseSurface,
        contentTextStyle: textTheme.bodyLarge?.copyWith(color: colors.onInverseSurface),
        actionTextColor: colors.inversePrimary,
        closeIconColor: colors.onInverseSurface,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.menu),
        insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      ),
      dividerTheme: DividerThemeData(color: colorTokens.borderSubtle, thickness: 1, space: 1),
      switchTheme: SwitchThemeData(
        thumbColor: _SelectedColor(selected: colors.onPrimary, unselected: colorTokens.inkMuted),
        trackColor: _SelectedColor(selected: colors.primary, unselected: colorTokens.surface2),
        trackOutlineColor: _SelectedColor(selected: Colors.transparent, unselected: colorTokens.borderStrong),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: colors.primary,
        inactiveTrackColor: colorTokens.surface2,
        thumbColor: colors.primary,
        overlayColor: colors.primary.withValues(alpha: 0.14),
        valueIndicatorColor: colors.primary,
        valueIndicatorTextStyle: textTheme.bodySmall?.copyWith(color: colors.onPrimary, fontWeight: semiBold),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.inverseSurface,
          borderRadius: AppRadii.sm,
          border: Border.all(color: colorTokens.borderSubtle),
        ),
        textStyle: textTheme.bodySmall?.copyWith(color: colors.onInverseSurface),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colorTokens.elevated,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.menu,
          side: BorderSide(color: colorTokens.borderSubtle),
        ),
        textStyle: textTheme.bodyLarge?.copyWith(color: colorTokens.ink),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorTokens.surface,
        indicatorColor: colorTokens.brandSoft,
        indicatorShape: const RoundedRectangleBorder(borderRadius: AppRadii.md),
        selectedIconTheme: IconThemeData(color: colors.primary, size: AppIconSizes.lg),
        unselectedIconTheme: IconThemeData(color: colorTokens.inkSecondary, size: AppIconSizes.lg),
        selectedLabelTextStyle: textTheme.bodySmall?.copyWith(color: colors.primary, fontWeight: semiBold),
        unselectedLabelTextStyle: textTheme.bodySmall?.copyWith(color: colorTokens.inkSecondary, fontWeight: regular),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LiveTheme &&
      other.primaryColor == primaryColor &&
      other.colorScheme == colorScheme &&
      other.fontSizes == fontSizes &&
      other.fontFamily == fontFamily &&
      other.schemeVariant == schemeVariant &&
      other.pureBlack == pureBlack;

  @override
  int get hashCode => Object.hash(primaryColor, colorScheme, fontSizes, fontFamily, schemeVariant, pureBlack);
}
