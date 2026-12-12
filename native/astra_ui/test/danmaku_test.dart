import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

const views = ['shieldEditor', 'danmuPreferences', 'platformOrder'];
Future<List<Object>> mount(
  WidgetTester t,
  String view, {
  Size size = const Size(393, 852),
  bool dark = false,
  int section = 0,
  int count = 35,
  double scale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final changes = <Object>[];
  final page = switch (view) {
    'danmuPreferences' => DanmakuPreferences(
      section: section,
      onUpdate: changes.add,
      onOpen: changes.add,
      onBack: () {},
    ),
    'platformOrder' => PlatformOrderPanel(
      section: section,
      sites: [
        for (int i = 0; i < count; i++)
          (id: 'id$i', name: '直播平台 $i', icon: null),
      ],
      preferred: 'id0',
      visible: [for (int i = 0; i < count - 1; i++) 'id$i'],
      onUpdate: (order, first) => changes.add([order, first]),
      onBack: () {},
    ),
    _ => ShieldEditor(
      revealLevels: section == 1,
      keywords: const ['签到', '打卡'],
      onUpdate: (k, v) => changes.add({k: v}),
      onBack: () {},
      onManage: changes.add,
    ),
  };
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: SafeArea(child: page)),
    ),
  );
  await t.pumpAndSettle();
  return changes;
}

void main() {
  final matrix =
      jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  for (final x in matrix.where((x) => views.contains(x['view']))) {
    testWidgets(x['key'], (t) async {
      final view = x['view'] as String;
      final position = {'scroll1': 1, 'scroll2': 2}[x['stage']] ?? 0;
      await mount(
        t,
        view,
        section: position,
        dark: x['dark'],
        size: Size(x['width'] * 1.0, x['height'] * 1.0),
      );
      expect(t.takeException(), isNull);
      final target = switch (view) {
        'shieldEditor' => position == 0 ? '关键词' : '最低用户等级',
        'platformOrder' =>
          position == 0
              ? '直播平台 0'
              : position == 1
              ? '直播平台 9'
              : '直播平台 28',
        _ =>
          position == 0
              ? '显示弹幕'
              : position == 1
              ? '列表样式'
              : '高级设置',
      };
      expect(find.text(target).hitTestable(), findsOneWidget);
    });
  }
  testWidgets(
    'Presets keep units and restore custom values without touching PiP',
    (t) async {
      final values = await mount(t, 'danmuPreferences');
      for (final s in ['清爽', '保存我的预设', '密集', '应用我的预设']) {
        await t.tap(find.text(s));
        await t.pumpAndSettle();
      }
      expect((values.last as Map)['speed'], 118);
      expect(find.textContaining('顶部 20% · 118 px/s'), findsOneWidget);
    },
  );
  testWidgets(
    'Shield rejects a malformed pattern and refuses duplicates before writing',
    (t) async {
      final changes = await mount(t, 'shieldEditor');
      for (final input in ['/[/', '签到', '测试词']) {
        await t.enterText(find.byType(TextField), input);
        await t.tap(find.text('添加'));
        await t.pumpAndSettle();
      }
      expect(changes.length, 1);
      expect((changes.single as Map)['keywords'], ['签到', '打卡', '测试词']);
    },
  );
  testWidgets(
    'Keep at least one service, move preference after hiding, large text',
    (t) async {
      final values = await mount(
        t,
        'platformOrder',
        size: const Size(320, 680),
        count: 3,
        scale: 1.65,
      );
      for (final k in ['id0', 'id1']) {
        final el = find.byKey(ValueKey('show-$k'));
        await t.ensureVisible(el);
        await t.pumpAndSettle();
        await t.tap(el);
        await t.pumpAndSettle();
      }
      expect(values, [
        [
          ['id1'],
          'id1',
        ],
      ]);
      expect(find.text('至少保留一个平台'), findsOneWidget);
    },
  );
}
