import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('resolveAppFontFamily', () {
    test('a downloaded font wins, then YaHei on Windows, else the system font', () {
      expect(resolveAppFontFamily(selectedName: 'my', customFonts: ['my'], isWindows: true), 'my');
      expect(resolveAppFontFamily(selectedName: 'gone', customFonts: ['my'], isWindows: true), 'Microsoft YaHei');
      expect(resolveAppFontFamily(selectedName: 'gone', customFonts: const [], isWindows: false), isNull);
    });
  });

  group('LiveTheme & 6-step LiveFontSizes', () {
    test('default 6-step scale is 12 / 13 / 14 / 16 / 18 / 22 with w400/w600 only', () {
      const defaults = LiveFontSizes();
      expect(
        (defaults.caption, defaults.bodySm, defaults.body, defaults.titleSm, defaults.title, defaults.headline),
        (12, 13, 14, 16, 18, 22),
      );
      final text = const LiveTheme().light.textTheme;
      expect(text.bodySmall!.fontSize, 12);
      expect(text.bodyMedium!.fontSize, 13);
      expect(text.bodyLarge!.fontSize, 14);
      expect(text.labelLarge!.fontSize, 14);
      expect(text.titleMedium!.fontSize, 16);
      expect(text.titleLarge!.fontSize, 18);
      expect(text.headlineSmall!.fontSize, 22);
      expect(LiveFontSizes.of(text), defaults);
      for (final style in [
        text.displayLarge,
        text.displayMedium,
        text.displaySmall,
        text.headlineLarge,
        text.headlineMedium,
        text.headlineSmall,
        text.titleLarge,
        text.titleMedium,
        text.titleSmall,
        text.bodyLarge,
        text.bodyMedium,
        text.bodySmall,
        text.labelLarge,
        text.labelMedium,
        text.labelSmall,
      ]) {
        expect(style!.fontWeight ?? FontWeight.w400, anyOf(FontWeight.w400, FontWeight.w600));
      }
    });

    test('custom LiveFontSizes flow cleanly into every TextTheme role', () {
      const sizes = LiveFontSizes(
        bodySmall: 11,
        bodyMedium: 14,
        bodyLarge: 16,
        titleMedium: 17,
        titleLarge: 22,
        headlineSmall: 26,
      );
      final text = const LiveTheme(primaryColor: Colors.blue, fontSizes: sizes).light.textTheme;
      expect(text.bodySmall!.fontSize, 11);
      expect(text.labelSmall!.fontSize, 11);
      expect(text.bodyMedium!.fontSize, 14);
      expect(text.bodyLarge!.fontSize, 16);
      expect(text.labelLarge!.fontSize, 16);
      expect(text.titleSmall!.fontSize, 16);
      expect(text.titleMedium!.fontSize, 17);
      expect(text.titleLarge!.fontSize, 22);
      expect(text.headlineSmall!.fontSize, 26);
      expect(text.headlineLarge!.fontSize, closeTo(35.2, 1e-9));
      expect(text.displayLarge!.fontSize, closeTo(52.25, 1e-9));
      expect(LiveFontSizes.of(text), sizes);
    });

    test('the font family reaches every text style', () {
      final theme = const LiveTheme(primaryColor: Colors.red, fontFamily: 'Microsoft YaHei').dark;
      expect(theme.textTheme.bodyMedium!.fontFamily, 'Microsoft YaHei');
      expect(theme.textTheme.titleLarge!.fontFamily, 'Microsoft YaHei');
    });

    test('3-mode surface hierarchy: Light Paper, Dark Theater, and OLED Pure Black', () {
      final light = const LiveTheme().light;
      final dark = const LiveTheme().dark;
      final oled = const LiveTheme(pureBlack: true).dark;

      // Light Paper
      expect(light.liveColors.canvas, const Color(0xFFF4F6FA));
      expect(light.liveColors.surface, const Color(0xFFFFFFFF));
      expect(light.liveColors.surface2, const Color(0xFFEEF1F7));
      expect(light.liveColors.elevated, const Color(0xFFFFFFFF));
      expect(light.liveColors.ink, const Color(0xFF11141C));
      expect(light.liveColors.inkSecondary, const Color(0xFF3F4859));
      expect(light.liveColors.inkMuted, const Color(0xFF758096));
      expect(light.liveColors.borderSubtle, const Color(0x1411141C));
      expect(light.liveColors.borderStrong, const Color(0x2411141C));
      expect(light.scaffoldBackgroundColor, const Color(0xFFF4F6FA));
      expect(light.colorScheme.primary, LiveTheme.brandBlueLight);
      expect(_contrast(light.colorScheme.primary, light.colorScheme.surface), greaterThan(4.8));
      expect(light.colorScheme.surfaceContainerLow, const Color(0xFFFFFFFF));
      expect(light.liveColors.isPureBlack, isFalse);

      // Dark Theater
      expect(dark.liveColors.canvas, const Color(0xFF0F1116));
      expect(dark.liveColors.surface, const Color(0xFF161922));
      expect(dark.liveColors.surface2, const Color(0xFF1E222E));
      expect(dark.liveColors.elevated, const Color(0xFF242938));
      expect(dark.liveColors.ink, const Color(0xFFF2F4F8));
      expect(dark.liveColors.inkSecondary, const Color(0xFFA6B0C3));
      expect(dark.liveColors.inkMuted, const Color(0xFF6F7A90));
      expect(dark.liveColors.borderSubtle, const Color(0x17FFFFFF));
      expect(dark.liveColors.borderStrong, const Color(0x29FFFFFF));
      expect(dark.scaffoldBackgroundColor, const Color(0xFF0F1116));
      expect(dark.colorScheme.surfaceContainerLow, const Color(0xFF161922));
      expect(dark.colorScheme.primary, LiveTheme.brandBlueDark);
      expect(dark.liveColors.isPureBlack, isFalse);

      // OLED Pure Black — DS-004/DS-015 bug fix: works even without primaryColor or colorScheme!
      expect(oled.liveColors.canvas, const Color(0xFF000000));
      expect(oled.liveColors.surface, const Color(0xFF0E0E10));
      expect(oled.liveColors.surface2, const Color(0xFF161618));
      expect(oled.liveColors.elevated, const Color(0xFF1E1E21));
      expect(oled.liveColors.borderSubtle, const Color(0xFF2C2C30));
      expect(oled.liveColors.borderStrong, const Color(0xFF3E3E44));
      expect(oled.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(oled.colorScheme.surface, const Color(0xFF000000));
      expect(oled.colorScheme.surfaceContainerLow, const Color(0xFF0E0E10));
      expect(oled.colorScheme.surfaceContainerLowest, const Color(0xFF0E0E10));
      expect(oled.colorScheme.outlineVariant, const Color(0xFF2C2C30));
      expect(oled.liveColors.isPureBlack, isTrue);
    });

    testWidgets('forcedDarkOverlay produces Dark Theater theme from Light Paper and OLED parents', (tester) async {
      late ThemeData fromLight;
      late ThemeData fromOled;
      const customSizes = LiveFontSizes(bodyLarge: 15, titleLarge: 20);
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme(fontSizes: customSizes, fontFamily: 'TestFont').light,
          home: Builder(
            builder: (context) {
              fromLight = LiveTheme.forcedDarkOverlay(context);
              return Theme(
                data: const LiveTheme(pureBlack: true, fontSizes: customSizes, fontFamily: 'TestFont').dark,
                child: Builder(
                  builder: (innerContext) {
                    fromOled = LiveTheme.forcedDarkOverlay(innerContext);
                    return const SizedBox.shrink();
                  },
                ),
              );
            },
          ),
        ),
      );
      for (final overlay in [fromLight, fromOled]) {
        expect(overlay.brightness, Brightness.dark);
        expect(overlay.liveColors.canvas, const Color(0xFF0F1116));
        expect(overlay.liveColors.surface, const Color(0xFF161922));
        expect(overlay.liveColors.surface2, const Color(0xFF1E222E));
        expect(overlay.liveColors.elevated, const Color(0xFF242938));
        expect(overlay.liveColors.isPureBlack, isFalse);
        expect(overlay.textTheme.bodyLarge!.fontFamily, 'TestFont');
        expect(LiveFontSizes.of(overlay.textTheme), customSizes);
      }
    });

    test('rebuilt themes compare equal so AnimatedTheme does not spuriously animate', () {
      expect(const LiveTheme().light, const LiveTheme().light);
      expect(const LiveTheme().dark, const LiveTheme().dark);
      expect(const LiveTheme(pureBlack: true).dark, const LiveTheme(pureBlack: true).dark);
    });

    test('unified 12 px button geometry and complete M3 component themes', () {
      final theme = const LiveTheme(primaryColor: Colors.teal).light;
      expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
      expect(theme.appBarTheme.scrolledUnderElevation, 0);
      expect(theme.appBarTheme.centerTitle, isNull);
      expect(theme.pageTransitionsTheme, appPageTransitionsTheme);
      expect(theme.splashFactory, NoSplash.splashFactory);
      expect(theme.cardTheme.margin, EdgeInsets.zero);
      expect(theme.tabBarTheme.labelColor, theme.colorScheme.primary);

      const expectedShape = RoundedRectangleBorder(borderRadius: AppRadii.button);
      for (final style in [
        theme.filledButtonTheme.style!,
        theme.outlinedButtonTheme.style!,
        theme.elevatedButtonTheme.style!,
        theme.textButtonTheme.style!,
      ]) {
        expect(style.shape!.resolve({}), expectedShape);
        expect(style.minimumSize!.resolve({})!.height, 40);
        expect(style.textStyle!.resolve({})!.fontSize, 14);
        expect(style.textStyle!.resolve({})!.fontWeight, FontWeight.w600);
      }

      expect(theme.dividerTheme.thickness, 1);
      expect(theme.switchTheme.thumbColor, isNotNull);
      expect(theme.sliderTheme.trackHeight, 4);
      expect(theme.tooltipTheme.decoration, isNotNull);
      expect(theme.popupMenuTheme.color, theme.liveColors.elevated);
      expect(theme.navigationRailTheme.backgroundColor, theme.liveColors.surface);
    });

    test('dynamic and seeded dark palettes use high-contrast WCAG error quartet', () {
      final light = ColorScheme.fromSeed(seedColor: Colors.green);
      final dark = ColorScheme.fromSeed(seedColor: Colors.green, brightness: Brightness.dark);
      expect(LiveTheme(colorScheme: light).light.colorScheme.primary, light.primary);

      for (final scheme in [
        LiveTheme(colorScheme: dark).dark.colorScheme,
        const LiveTheme(primaryColor: Colors.green).dark.colorScheme,
        const LiveTheme(pureBlack: true).dark.colorScheme,
      ]) {
        expect(scheme.error, LiveTheme.darkDynamicError);
        expect(scheme.onError, LiveTheme.darkDynamicOnError);
        expect(_contrast(scheme.error, scheme.onError), greaterThan(6.5));
        expect(_contrast(scheme.errorContainer, scheme.onErrorContainer), greaterThan(7.0));
      }
    });

    test('toFlutterColorScheme harmonizes and keeps every system role', () {
      final source = material.ColorScheme.fromSeed(seedColor: const Color(0xFF3366FF));
      final converted = toFlutterColorScheme(source);
      expect(converted.primary, source.primary);
      expect(converted.surfaceContainerHigh, source.surfaceContainerHigh);
      expect(converted.brightness, Brightness.light);
    });
  });

  group('AppTextStyles', () {
    testWidgets('come from the theme in scope and resolve muted ink without hintColor double-fade', (tester) async {
      final outer = const LiveTheme(primaryColor: Colors.blue).light;
      final inner = const LiveTheme(primaryColor: Colors.blue, fontSizes: LiveFontSizes(bodyMedium: 19)).light;
      late AppTextStyles outerStyles;
      late AppTextStyles innerStyles;
      await tester.pumpWidget(
        MaterialApp(
          theme: outer,
          home: Builder(
            builder: (context) {
              outerStyles = context.textStyles;
              return Theme(
                data: inner,
                child: Builder(
                  builder: (context) {
                    innerStyles = context.textStyles;
                    return const SizedBox();
                  },
                ),
              );
            },
          ),
        ),
      );
      expect(outerStyles.t13.fontSize, 13);
      expect(innerStyles.t13.fontSize, 19);
      expect(outerStyles.t11.fontSize, outerStyles.t12.fontSize);
      expect(outerStyles.t15SemiBold.fontWeight, FontWeight.w600);
      expect(outerStyles.t13Primary.color, outer.colorScheme.primary);
      expect(outerStyles.t12Muted.color, outer.colorScheme.onSurfaceVariant);
      expect(outerStyles.t11Muted.color, outer.liveColors.inkMuted);
      expect(outerStyles.caption.fontSize, 12);
      expect(outerStyles.body.fontSize, 14);
      expect(outerStyles.titleSm.fontSize, 16);
      expect(outerStyles.title.fontSize, 18);
      expect(outerStyles.headline.fontSize, 22);
    });
  });

  group('ListTile & Light Paper WCAG AA regressions', () {
    testWidgets('both 1-line and 2-line ListTiles meet the 48dp minimum tap target', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: const Scaffold(
            body: Column(
              children: [
                ListTile(key: ValueKey('one-line'), leading: Icon(Icons.star), title: Text('单行标题')),
                ListTile(
                  key: ValueKey('two-line'),
                  leading: Icon(Icons.star),
                  title: Text('双行标题'),
                  subtitle: Text('简短说明'),
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byKey(const ValueKey('one-line'))).height, greaterThanOrEqualTo(56));
      expect(tester.getSize(find.byKey(const ValueKey('two-line'))).height, greaterThanOrEqualTo(48));
    });

    test('Light Paper brand and secondary ink meet WCAG AA on canvas, surface, and surface2', () {
      final light = const LiveTheme().light;
      final tokens = light.liveColors;
      expect(_contrast(light.colorScheme.primary, tokens.canvas), greaterThanOrEqualTo(4.5));
      expect(_contrast(light.colorScheme.primary, tokens.surface), greaterThanOrEqualTo(4.5));
      expect(_contrast(light.colorScheme.primary, tokens.surface2), greaterThanOrEqualTo(4.5));
      final secondaryAt80 = Color.alphaBlend(tokens.inkSecondary.withValues(alpha: 0.8), tokens.surface2);
      expect(_contrast(secondaryAt80, tokens.surface2), greaterThanOrEqualTo(4.5));
    });
  });
}
