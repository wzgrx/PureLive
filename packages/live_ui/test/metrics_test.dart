import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_ui/src/widgets/anchored_menu.dart';
import 'package:material_ui/material_ui.dart';

/// Largest persisted font settings (Settings.fontSize*: 15, 17, 18, 20, 26).
const _largest = LiveFontSizes(
  bodySmall: 15,
  bodyMedium: 17,
  bodyLarge: 18,
  titleMedium: 20,
  titleLarge: 26,
  headlineSmall: 30,
);

double _size(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text)).text.style!.fontSize!;

Future<void> _pump(WidgetTester tester, {LiveFontSizes sizes = const LiveFontSizes(), bool tv = false}) async {
  tester.view
    ..physicalSize = const Size(400, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: LiveTheme(primaryColor: LiveTheme.brandBlue, fontSizes: sizes).light,
      home: Builder(
        builder: (context) => Scaffold(
          appBar: settingsPageAppBar(context, title: '页面标题'),
          body: SettingsRowStyle(
            tv: tv,
            child: ListView(
              children: [
                const PageTitle(title: '标题栏标题'),
                const PanelHeader(title: '面板标题'),
                SettingsLinkRow(title: '行标题', subtitle: 'Note', value: '行的值', onTap: () {}),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('AppRadii 5-step scale (6/8/12/16/pill), AppSpacing 4px grid, and component theme corners', () {
    expect(AppRadii.xs, BorderRadius.circular(6));
    expect(AppRadii.sm, BorderRadius.circular(8));
    expect(AppRadii.md, BorderRadius.circular(12));
    expect(AppRadii.lg, BorderRadius.circular(16));
    expect(AppRadii.pill, BorderRadius.circular(9999));
    expect(AppRadii.menu, AppRadii.md);
    expect(AppRadii.button, AppRadii.md);
    expect(AppRadii.textButton, AppRadii.md);
    expect(AppRadii.card, AppRadii.lg);
    expect(AppRadii.dialog, AppRadii.lg);
    expect(AppRadii.chip, AppRadii.sm);
    expect(AppRadii.panelSide, const BorderRadiusDirectional.horizontal(start: Radius.circular(16)));
    expect(AppRadii.panelSideDirectional, AppRadii.panelSide);

    expect(
      (AppSpacing.xxs, AppSpacing.xs, AppSpacing.sm, AppSpacing.md, AppSpacing.lg, AppSpacing.xl, AppSpacing.xxl),
      (4, 8, 12, 16, 20, 24, 32),
    );
    expect((AppIconSizes.sm, AppIconSizes.md, AppIconSizes.lg), (16, 20, 24));

    final theme = const LiveTheme(primaryColor: LiveTheme.brandBlue).light;
    BorderRadiusGeometry radiusOf(ShapeBorder? shape) => (shape! as RoundedRectangleBorder).borderRadius;

    expect(radiusOf(theme.dialogTheme.shape), AppRadii.lg);
    expect(radiusOf(theme.cardTheme.shape), AppRadii.lg);
    expect(radiusOf(theme.listTileTheme.shape), AppRadii.md);
    expect(radiusOf(theme.snackBarTheme.shape), AppRadii.md);
    expect(radiusOf(theme.chipTheme.shape), AppRadii.sm);
    expect(radiusOf(theme.bottomSheetTheme.shape), AppRadii.panelTop);
    expect(radiusOf(theme.filledButtonTheme.style!.shape!.resolve({})), AppRadii.md);
    expect(radiusOf(theme.outlinedButtonTheme.style!.shape!.resolve({})), AppRadii.md);
    expect(radiusOf(theme.elevatedButtonTheme.style!.shape!.resolve({})), AppRadii.md);
    expect(radiusOf(theme.textButtonTheme.style!.shape!.resolve({})), AppRadii.md);
    expect((theme.inputDecorationTheme.border! as OutlineInputBorder).borderRadius, AppRadii.md);
    expect(theme.tabBarTheme.splashBorderRadius, AppRadii.sm);
  });

  test('durations and curves: 100, 150, 200, 300 ms and page transition budgets', () {
    expect(AppDurations.instant, const Duration(milliseconds: 100));
    expect(AppDurations.fast, const Duration(milliseconds: 150));
    expect(AppDurations.normal, const Duration(milliseconds: 200));
    expect(AppDurations.slow, const Duration(milliseconds: 300));
    expect(AppDurations.pageMobile, const Duration(milliseconds: 320));
    expect(AppDurations.pageMobileReverse, const Duration(milliseconds: 280));
    expect(AppDurations.pageDesktop, const Duration(milliseconds: 180));
    expect(AppCurves.standard, Curves.easeOutCubic);
    expect(AppCurves.emphasizedDecelerate, Curves.easeOutQuart);
    expect(anchoredMenuOpenDuration, AppDurations.fast);
    expect(anchoredMenuCloseDuration, lessThan(anchoredMenuOpenDuration));
  });

  test('weights are 400 and 600 only (UI.md §8.2)', () {
    final text = const LiveTheme(primaryColor: LiveTheme.brandBlue).light.textTheme;
    for (final style in [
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

  testWidgets('default 6-step titles and rows follow LiveFontSizes', (tester) async {
    await _pump(tester);
    expect(_size(tester, '页面标题'), 18);
    expect(_size(tester, '面板标题'), 18);
    expect(_size(tester, '行标题'), 14);
    expect(_size(tester, 'Note'), 12);
    expect(_size(tester, '行的值'), 14);
  });

  testWidgets('larger font settings scale titles and rows cleanly', (tester) async {
    await _pump(tester, sizes: _largest);
    expect(_size(tester, '页面标题'), 26);
    expect(_size(tester, '面板标题'), 26);
    expect(_size(tester, '行标题'), 18);
    expect(_size(tester, 'Note'), 15);
    expect(_size(tester, '行的值'), 18);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV rows stay one step larger and follow the settings too', (tester) async {
    await _pump(tester, tv: true);
    expect(_size(tester, '行标题'), greaterThan(14));
    expect(_size(tester, 'Note'), closeTo(14, 1e-9));
    expect(_size(tester, '行的值'), closeTo(16, 1e-9));
    await _pump(tester, sizes: _largest, tv: true);
    expect(_size(tester, 'Note'), greaterThan(15));
    expect(_size(tester, '行的值'), greaterThan(18));
  });
}
