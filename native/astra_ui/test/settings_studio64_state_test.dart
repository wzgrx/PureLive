import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

void main() {
  final image = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQAB'
      'DQottAAAAABJRU5ErkJggg==',
    ),
  );
  final actions = <String>[];
  setUp(actions.clear);

  Future<void> open(
    WidgetTester t,
    StudioVisit64 visit,
    String kind,
    List<String> fields,
  ) async {
    await t.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: SurfaceFrame64(
          key: ObjectKey(visit),
          spec: SurfaceSpec64(
            ['ui.settings.$kind--android', 393, 852, false, kind, '默认', '', ''],
            {'title': kind, 'group': 'settings', 'fields': fields},
          ),
          visit: visit,
          reduce: true,
          onAction: actions.add,
          image: (_) => image,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('PiP visits share changes and reset on confirmation', (t) async {
    final root = StudioVisit64();
    Future<void> pip(StudioVisit64 visit) =>
        open(t, visit, 'pip', ['小窗显示弹幕+', '恢复默认']);
    Finder danmakuSwitch() => find.descendant(
      of: find.byKey(const ValueKey(('ui.settings.pip', '小窗显示弹幕'))),
      matching: find.byType(Switch),
    );
    Finder captionsSwitch() => find.descendant(
      of: find.byKey(const ValueKey(('ui.settings.pip', '小窗显示实时字幕'))),
      matching: find.byType(Switch),
    );
    Finder translateSwitch() => find.descendant(
      of: find.byKey(const ValueKey(('ui.settings.pip', '小窗弹幕实时翻译'))),
      matching: find.byType(Switch),
    );

    await pip(root);
    expect(t.widget<Switch>(danmakuSwitch()).value, isTrue);
    expect(t.widget<Switch>(captionsSwitch()).value, isTrue);
    expect(t.widget<Switch>(translateSwitch()).value, isFalse);

    await t.tap(danmakuSwitch());
    await t.tap(translateSwitch());
    await pip(StudioVisit64(parent: root));
    expect(t.widget<Switch>(danmakuSwitch()).value, isFalse);
    expect(t.widget<Switch>(translateSwitch()).value, isTrue);

    await t.tap(find.text('恢复默认'));
    await t.pumpAndSettle();
    expect(find.text('恢复小窗弹幕默认设置？'), findsOneWidget);
    expect(t.widget<Switch>(danmakuSwitch()).value, isFalse);

    await t.tap(find.widgetWithText(FilledButton, '恢复默认'));
    await t.pumpAndSettle();
    expect(find.text('已恢复小窗弹幕默认设置'), findsOneWidget);
    expect(actions, isEmpty);

    await pip(root);
    expect(t.widget<Switch>(danmakuSwitch()).value, isTrue);
    expect(t.widget<Switch>(translateSwitch()).value, isFalse);
  });

  testWidgets('proxy subscription opens the hub', (t) async {
    await open(t, StudioVisit64(), 'proxy', [
      '使用应用代理-',
      '地址=127.0.0.1',
      '端口=7897',
      '测试连接',
    ]);
    final hubRow = find.text('内置代理订阅与分流');
    expect(hubRow, findsOneWidget);
    await t.ensureVisible(hubRow);
    await t.tap(hubRow);
    await t.pumpAndSettle();
    expect(actions, ['proxy.hub']);
  });
}
