import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/tools_index.dart';

void main() {
  final catalog = jsonDecode(toolsScenes) as Map;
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
          body: ToolsPanel(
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

  testWidgets('a short window keeps the error and save guarded', (t) async {
    Map? patch;
    await pump(
      t,
      'detail.transient',
      size: const Size(568, 406),
      accept: (_, v) => patch = v,
    );
    final save = find.byKey(const ValueKey('accept-scene'));
    await t.tap(save);
    await t.pump();
    expect(patch, isNull);
    await t.enterText(find.byType(TextFormField), '10');
    await t.pump();
    await t.tap(save);
    await t.pump();
    expect(patch?['fields']['自定义数值'], '10');
  });
  testWidgets('overwrite has a separate confirmation', (t) async {
    String? next;
    await pump(t, 'detail.restoreAsk', open: (k) => next = k);
    await t.tap(find.text('替换所选'));
    await t.pump();
    expect(next, isNull);
    await t.tap(find.byKey(const ValueKey('accept-scene')));
    await t.pump();
    expect(next, 'ui.data.overwrite');
  });
  testWidgets('finishing recording has neither repeat stop nor playback', (
    t,
  ) async {
    await pump(t, 'detail.recFinish');
    expect(find.text('正在保存'), findsWidgets);
    expect(find.text('正在写入最后一段'), findsOneWidget);
    expect(find.text('停止录制'), findsNothing);
    expect(find.text('播放录像'), findsNothing);
  });
  testWidgets('only a six digit code can connect', (t) async {
    String? intent;
    await pump(t, 'ui.remote.pair-code', accept: (k, _) => intent = k);
    final accept = find.byKey(const ValueKey('accept-scene'));
    await t.enterText(find.byType(TextFormField), '12345X');
    await t.pump();
    await t.tap(accept);
    await t.pump();
    expect(intent, isNull);
    await t.enterText(find.byType(TextFormField), '123456');
    await t.pump();
    await t.tap(accept);
    await t.pump();
    expect(intent, '连接');
  });

  for (final r in rows.where((x) => x['view'] == 'tools63')) {
    test(r['key'], () {
      final key = r['key'].split('--').first + '@' + r['stage'],
          model = catalog[key];
      final w = r['width'] as int,
          h = r['height'] as int,
          opts = (model['options'] as List).cast<String>();
      final dock = w < 600 && h > w;
      final capacity = (dock ? h * .9 : h * .92) - 61 - 66;
      expect(capacity, greaterThan(2 * 44));
      if (['confirm', 'permit'].contains(model['layout'])) {
        expect(opts.toSet().length, 2);
        expect(model['note'], isNotEmpty);
      }
      if (model['layout'] == 'choice') expect(opts.length, opts.toSet().length);
      if (model['layout'] == 'guide') {
        expect(w >= 750 ? w - 350 : w, greaterThanOrEqualTo(320));
      }
      if (model['layout'] == 'number') {
        final set = model['note'].split(' ');
        final lo = int.parse(set[2]), hi = int.parse(set[3]);
        expect(
          opts.map(int.parse).every((x) => x >= lo && (hi == 0 || x <= hi)),
          isTrue,
        );
      }
    });
  }
}
