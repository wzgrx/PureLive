// Regression for the actual vertical paint outsets of focused TV grid cards.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';
import 'package:pure_live/tv/widgets/tv_grid.dart';

Future<GlobalKey<TvGridState>> _mount(
  WidgetTester tester, {
  required int columns,
  required double cellHeight,
  EdgeInsets? padding,
  bool clockFooter = false,
}) async {
  tester.view
    ..physicalSize = const Size(960, 540)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key = GlobalKey<TvGridState>();
  final theme = ThemeData.dark();
  final base = padding ?? const EdgeInsets.all(12);
  final width = (960 - base.horizontal - 24 * (columns - 1)) / columns;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: TvTheme(
        palette: TvPalette.of(theme.colorScheme),
        child: Scaffold(
          body: TvGrid(
            key: key,
            itemCount: columns * 3,
            columns: columns,
            aspectRatio: width / cellHeight,
            padding: padding,
            itemBuilder: (context, index, node, onKey) => TvFocusable(
              focusNode: node,
              onKey: onKey,
              onTap: () {},
              builder: (context, focused) => ColoredBox(
                key: ValueKey('focus-content-$index'),
                color: focused ? Colors.blue : Colors.grey,
                child: clockFooter
                    ? Column(
                        children: [
                          const Expanded(child: SizedBox()),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '本地停止 12-04 03:33',
                              key: ValueKey('clock-footer-$index'),
                              style: const TextStyle(fontSize: 28, height: 1.35),
                            ),
                          ),
                        ],
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return key;
}

void _verticalRingFits(WidgetTester tester, int index, double expectedHeight) {
  final content = find.byKey(ValueKey('focus-content-$index'));
  final rect = tester.getRect(content); // Includes the real AnimatedScale transform.
  final viewport = tester.getRect(find.byType(GridView));
  final scale = TvScale.of(tester.element(content));
  final painted = rect.inflate(scale.px(tvFocusRingWidth) * tvFocusZoom);
  expect(rect.height, closeTo(expectedHeight * tvFocusZoom, .5));
  expect(painted.top, greaterThanOrEqualTo(viewport.top - .5));
  expect(painted.bottom, lessThanOrEqualTo(viewport.bottom + .5));
}

void main() {
  testWidgets('an over-height column reveals its final clock and ring, then returns to the first-row top', (
    tester,
  ) async {
    final grid = await _mount(tester, columns: 1, cellHeight: 711.5, clockFooter: true);
    expect(grid.currentState!.focusIndex(2), isTrue);
    await tester.pump();
    // The offscreen node is built and focused after that frame. Start the
    // focus animation in its own frame before advancing its clock.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final viewport = tester.getRect(find.byType(GridView));
    final content = find.byKey(const ValueKey('focus-content-2'));
    final scale = TvScale.of(tester.element(content));
    final ring = scale.px(tvFocusRingWidth) * tvFocusZoom;
    final rect = tester.getRect(content);
    final clock = tester.getRect(find.byKey(const ValueKey('clock-footer-2')));
    final focus = tester.widget<TvFocusable>(find.ancestor(of: content, matching: find.byType(TvFocusable)).first);
    expect(focus.focusNode!.hasFocus, isTrue);
    expect(rect.height, closeTo(711.5 * tvFocusZoom, .5));
    expect(rect.height, greaterThan(viewport.height), reason: 'The full card cannot fit; do not assert the impossible');
    expect(clock.top, greaterThanOrEqualTo(viewport.top - .5));
    expect(clock.bottom, lessThanOrEqualTo(viewport.bottom + .5));
    expect(rect.bottom + ring, lessThanOrEqualTo(viewport.bottom + .5));
    expect(grid.currentState!.focusIndex(0), isTrue);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.getRect(find.byKey(const ValueKey('focus-content-0'))).top - ring,
      greaterThanOrEqualTo(viewport.top - .5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('two ordinary columns retain old padding and remote movement', (tester) async {
    final grid = await _mount(tester, columns: 2, cellHeight: 240);
    expect(tester.widget<GridView>(find.byType(GridView)).padding, const EdgeInsets.all(12));
    grid.currentState!.focusIndex(5);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    _verticalRingFits(tester, 5, 240);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    _verticalRingFits(tester, 4, 240);
    expect(grid.currentState!.lastFocused, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explicit caller padding remains unchanged', (tester) async {
    const explicit = EdgeInsets.fromLTRB(20, 22, 24, 26);
    await _mount(tester, columns: 1, cellHeight: 480, padding: explicit);
    expect(tester.widget<GridView>(find.byType(GridView)).padding, explicit);
  });
}
