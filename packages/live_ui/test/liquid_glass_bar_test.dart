// Wave 1 (DS-068 / DS-069): FrostedSurface & smudge-free floating nav capsule.
import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<List<int>> pump(
    WidgetTester tester, {
    int selected = 0,
    bool still = false,
    bool blur = true,
    double height = GlassMetrics.barHeight,
    double frost = 0.5,
    TextDirection direction = TextDirection.ltr,
    ThemeData? theme,
  }) async {
    final chosen = <int>[];
    var index = selected;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Directionality(
          textDirection: direction,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
        ),
        theme: theme ?? const LiveTheme().light,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 400,
              height: height,
              child: StatefulBuilder(
                builder: (context, setState) => LiquidGlassBar(
                  height: height,
                  frost: frost,
                  blur: blur,
                  selectedIndex: index,
                  onSelected: (next) => setState(() {
                    chosen.add(next);
                    index = next;
                  }),
                  items: [
                    for (final name in ['关注', '热门', '分区', '录制中心'])
                      LiquidGlassBarItem(icon: Icons.circle_outlined, selectedIcon: Icons.circle, label: name),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return chosen;
  }

  Finder item(String name) => find.text(name);

  testWidgets('a tap chooses; the chosen one tapped again is told too', (tester) async {
    final chosen = await pump(tester);
    await tester.tap(item('分区'));
    await tester.pumpAndSettle();
    await tester.tap(item('分区'));
    await tester.pumpAndSettle();
    expect(chosen, [2, 2]);
  });

  testWidgets('dragged along the bar the choice follows the finger; far past the end it is the last', (tester) async {
    final chosen = await pump(tester);
    await tester.dragFrom(tester.getCenter(item('关注')), tester.getCenter(item('分区')) - tester.getCenter(item('关注')));
    await tester.pumpAndSettle();
    expect(chosen, [2]);
    await tester.dragFrom(tester.getCenter(item('分区')), const Offset(800, 0));
    await tester.pumpAndSettle();
    expect(chosen, [2, 3]);
    // A drag that ends over the chosen one changes nothing.
    await tester.dragFrom(tester.getCenter(item('录制中心')), const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(chosen, [2, 3]);
  });

  testWidgets('each destination is a labelled button at least 48 high, the chosen one selected', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, selected: 1);
    final hot = tester.getSemantics(find.bySemanticsLabel('热门'));
    expect(hot.flagsCollection.isSelected, Tristate.isTrue);
    expect(hot.flagsCollection.isButton, isTrue);
    expect(hot.rect.height, greaterThanOrEqualTo(48));
    expect(tester.getSemantics(find.bySemanticsLabel('关注')).flagsCollection.isSelected, Tristate.isFalse);
    handle.dispose();
  });

  testWidgets('DS-068/DS-069: uses FrostedSurface (sigma 14 + 1 px hairline + shadow) and honors blur: false', (
    tester,
  ) async {
    await pump(tester, frost: 0.8);
    final surface = tester.widget<FrostedSurface>(find.byKey(const ValueKey('liquid-glass-surface')));
    expect(surface.sigma, 14);
    expect(surface.frost, 0.8);
    expect(find.byKey(const ValueKey('glass-blur')), findsOneWidget);
    final pane = tester.widget<DecoratedBox>(find.byKey(const ValueKey('glass-pane')));
    expect((pane.decoration as BoxDecoration).border, isNotNull);
    final shadows = tester
        .widgetList<DecoratedBox>(find.descendant(of: find.byType(LiquidGlassBar), matching: find.byType(DecoratedBox)))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .where((decoration) => decoration.boxShadow?.isNotEmpty ?? false);
    expect(shadows, isNotEmpty);

    await pump(tester, blur: false);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byKey(const ValueKey('glass-pane')), findsOneWidget);
  });

  testWidgets('DS-069: keyboard focus shows FocusRing and Enter activates destination', (tester) async {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
    final chosen = await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final activeRings = tester
        .widgetList<CustomPaint>(find.descendant(of: find.byType(LiquidGlassBar), matching: find.byType(CustomPaint)))
        .where((paint) => paint.foregroundPainter is FocusRingPainter);
    expect(activeRings, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(chosen, [1]);
  });

  testWidgets('DS-069: RTL indicator placement and drag direction mirror cleanly', (tester) async {
    final chosen = await pump(tester, direction: TextDirection.rtl);
    Rect indicator() => tester.getRect(find.byKey(const ValueKey('liquid-glass-indicator')));
    final first = tester.getRect(item('关注'));
    final last = tester.getRect(item('录制中心'));
    expect(first.center.dx, greaterThan(last.center.dx), reason: 'first item starts at the right in RTL');
    expect((indicator().center.dx - first.center.dx).abs(), lessThan(8));

    await tester.dragFrom(tester.getCenter(item('关注')), tester.getCenter(item('分区')) - tester.getCenter(item('关注')));
    await tester.pumpAndSettle();
    expect(chosen, [2]);
    expect((indicator().center.dx - tester.getCenter(item('分区')).dx).abs(), lessThan(8));
  });

  testWidgets('DS-069: selection pill lands dead-center on every tab with animations enabled across DPRs', (
    tester,
  ) async {
    for (final dpr in [1.0, 2.0, 3.0]) {
      tester.view
        ..physicalSize = Size(400 * dpr, 200 * dpr)
        ..devicePixelRatio = dpr;
      addTearDown(tester.view.reset);

      await pump(tester);
      await tester.pumpAndSettle();
      for (final label in ['热门', '分区', '录制中心', '关注']) {
        await tester.tap(item(label));
        await tester.pumpAndSettle();
        final indicator = tester.getRect(find.byKey(const ValueKey('liquid-glass-indicator')));
        final target = tester.getRect(item(label));
        expect(
          (indicator.center.dx - target.center.dx).abs(),
          lessThan(1.0),
          reason: 'dpr=$dpr, tab=$label should center indicator (${indicator.center.dx} vs ${target.center.dx})',
        );
      }
    }
  });

  testWidgets('disableAnimations snaps the selection indicator immediately', (tester) async {
    final chosen = await pump(tester, still: true);
    await tester.tap(item('录制中心'));
    await tester.pump();
    expect(chosen, [3]);
    expect(tester.hasRunningAnimations, isFalse);
    final indicator = tester.getRect(find.byKey(const ValueKey('liquid-glass-indicator')));
    expect((indicator.center.dx - tester.getCenter(item('录制中心')).dx).abs(), lessThan(8));
  });

  test('V02.11 (issue #9): the room under the capsule', () {
    expect(GlassMetrics.barGap(safeBottom: 0, ios: false), GlassMetrics.barMargin);
    expect(GlassMetrics.barGap(safeBottom: 0, ios: true), GlassMetrics.barMargin);
    expect(GlassMetrics.barGap(safeBottom: 34, ios: true), 20);
    expect(GlassMetrics.barGap(safeBottom: 20, ios: true), GlassMetrics.barMargin);
    expect(GlassMetrics.barGap(safeBottom: 24, ios: false), 20);
    expect(GlassMetrics.barGap(safeBottom: 16, ios: false), 16);
    expect(GlassMetrics.barGap(safeBottom: 48, ios: false), 60);
  });

  testWidgets('V02.11: the compact capsule is 56 high and round; a large font fits', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final chosen = await pump(tester, height: GlassMetrics.barHeightCompact);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(LiquidGlassBar)).height, GlassMetrics.barHeightCompact);
    await tester.tap(item('热门'));
    await tester.pumpAndSettle();
    expect(chosen, [1]);
  });

  testWidgets('DS-069: meets WCAG AA text contrast in Light Paper, Dark Theater, and OLED Black', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      for (final theme in [const LiveTheme().light, const LiveTheme().dark, const LiveTheme(pureBlack: true).dark]) {
        await pump(tester, theme: theme);
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
    } finally {
      handle.dispose();
    }
  });
}
