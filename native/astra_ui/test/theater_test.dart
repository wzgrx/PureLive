import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/theater_index.dart';

void main() {
  final catalog = jsonDecode(theaterScenes) as Map;
  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  Future<void> pump(
    WidgetTester t,
    String target, {
    Size size = const Size(393, 852),
    void Function(String, Map<String, Object>)? accept,
    ValueChanged<String>? open,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TheaterPanel(
            target: target,
            onBack: () {},
            onOpen: open ?? (_) {},
            onAccept: accept,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'bottom row leaves a dedicated 44px hit region for both actions',
    (t) async {
      final actions = <String>[];
      await pump(
        t,
        'detail.qualityTight',
        size: const Size(320, 680),
        open: actions.add,
      );
      final tune = find.byKey(const ValueKey('dan-1')),
          quality = find.byKey(const ValueKey('quality-hit'));
      expect(t.getRect(tune).right, lessThanOrEqualTo(t.getRect(quality).left));
      for (final hit in [tune, quality]) {
        expect(t.getSize(hit).shortestSide, greaterThanOrEqualTo(44));
        await t.tap(hit);
      }
      expect(actions, ['ui.chat.drawer', 'ui.room.stream']);
    },
  );
  testWidgets('local send requires actual content and clears the draft', (
    t,
  ) async {
    final actions = <String>[];
    await pump(t, 'ui.chat.conversation', accept: (a, _) => actions.add(a));
    final hit = find.byKey(const ValueKey('send-local'));
    await t.tap(hit);
    expect(actions, isEmpty);
    await t.enterText(find.byType(TextFormField), '测试本地消息');
    await t.pump();
    await t.tap(hit);
    await t.pump();
    expect(actions, ['发送本地弹幕']);
    expect(
      t.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
  });
  testWidgets('speed step is a draft until applied', (t) async {
    Object? value;
    await pump(
      t,
      'ui.replay.speed-panel',
      accept: (a, b) => value = (b['fields'] as Map)['速度倍率'],
    );
    await t.tap(find.text('+0.05'));
    await t.pump();
    expect(value, isNull);
    await t.tap(find.byKey(const ValueKey('accept-scene')));
    expect(value, '1.05');
  });
  testWidgets('sound and current tile are independent', (t) async {
    await pump(t, 'detail.multiMute', size: const Size(840, 390));
    await t.tap(find.byIcon(Icons.volume_off).first);
    await t.pump();
    expect(find.text('第 1 格出声'), findsOneWidget);
    await t.tapAt(const Offset(360, 110));
    await t.pump();
    expect(find.text('第 1 格出声'), findsOneWidget);
    expect(find.text('第 2 格 · 小北的厨房'), findsOneWidget);
  });

  for (final r in rows.where((x) => x['view'] == 'theater63')) {
    test(r['key'], () {
      final key = r['key'].split('--').first + '@' + r['stage'],
          model = catalog[key];
      expect(model, isNotNull);
      final kit = jsonDecode(theaterCatalog);
      expect(kit['target'][model['seq'].toString()].join('@'), key);
      expect(model['title'], isNotEmpty);
    });
  }
}
