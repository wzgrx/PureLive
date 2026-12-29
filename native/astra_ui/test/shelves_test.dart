import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/shelves_index.dart';

void main() {
  final catalog = jsonDecode(shelvesScenes) as Map;
  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  Future<void> pump(
    WidgetTester t,
    String target, {
    Size size = const Size(393, 852),
    void Function(String, Map<String, Object>)? accept,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShelvesPanel(
            target: target,
            onBack: () {},
            onOpen: (_) {},
            onAccept: accept,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    '320 width keeps jump actions above dock while scrolling to both ends',
    (t) async {
      await pump(t, 'ui.home.jump', size: const Size(320, 680));
      final back = find.byKey(const ValueKey('jump-up')),
          dock = find.byKey(const ValueKey('home-dock'));
      expect(t.getRect(back).bottom, lessThan(t.getRect(dock).top));
      await t.tap(find.text('跳到底部'));
      await t.pumpAndSettle();
      expect(find.text('半夏咖啡').hitTestable(), findsOneWidget);
      await t.tap(back);
      await t.pumpAndSettle();
      expect(find.text('山野阿澈').hitTestable(), findsOneWidget);
    },
  );
  testWidgets('filtered invert leaves rooms outside search selected', (
    t,
  ) async {
    Map? accepted;
    await pump(t, 'ui.home.export', accept: (_, m) => accepted = m);
    await t.enterText(find.byType(TextFormField).last, '小北');
    await t.pump();
    await t.tap(find.text('反选'));
    await t.pump();
    expect(find.text('已选 2 间'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('accept-scene')));
    await t.pump();
    expect(accepted?['picked'], [0, 1]);
  });
  testWidgets('compact navigation scrolls to settings', (t) async {
    await pump(t, 'detail.split', size: const Size(568, 406));
    await t.ensureVisible(find.text('设置'));
    await t.pumpAndSettle();
    expect(find.text('设置').hitTestable(), findsOneWidget);
  });
  testWidgets('duration and scrolling default off, change only on save', (
    t,
  ) async {
    Map? committed;
    await pump(t, 'ui.home.list-order', accept: (_, m) => committed = m);
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(find.text('不滚动'), findsOneWidget);
    await t.ensureVisible(find.text('显示已播时长'));
    await t.tap(find.text('显示已播时长'));
    await t.pumpAndSettle();
    expect(committed, isNull);
    await t.tap(find.byKey(const ValueKey('accept-scene')));
    await t.pump();
    expect(committed?['flags']['显示已播时长'], isTrue);
  });
  testWidgets(
    'desktop rail starts above first row and spans available height',
    (t) async {
      await pump(t, 'ui.home.rail', size: const Size(1366, 820));
      expect(t.getTopLeft(find.text('PureLive')).dy, lessThan(55));
    },
  );
  for (final r in rows.where((x) => x['view'] == 'shelves63')) {
    test(r['key'], () {
      final key = r['key'].split('--').first + '@' + r['stage'],
          model = catalog[key];
      final double w = r['width'] * 1.0, h = r['height'] * 1.0;
      final rail = model['layout'] == 'fold'
          ? 0.0
          : w >= 800
          ? (w * .15).clamp(120.0, 202.0)
          : h < 490
          ? 76.0
          : 0.0;
      final inner = w - rail - 2 * (w * .02).clamp(12, 22);
      final cols = ShelvesPanel.columns(inner, w < 690);
      expect(
        (inner - (cols - 1) * 12) / cols,
        greaterThanOrEqualTo(140),
        reason: key,
      );
      if (model['layout'] == 'confirm') {
        expect(model['options'].length, 2);
        expect(model['note'], isNotEmpty);
        expect(model['options'].first, isNot(model['options'].last));
      }
      if (model['layout'] == 'platforms')
        expect(model['options'].toSet().length, model['options'].length);
    });
  }
}
