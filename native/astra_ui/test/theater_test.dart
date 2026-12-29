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
  testWidgets('room choices hug the bottom on phones and keep the desktop side panel', (t) async {
    final calls = <(String, Object?)>[];
    void accept(String name, Map<String, Object> data) => calls.add((name, data['selection']));
    final sheet = find.byKey(const ValueKey('live-stream-sheet'));
    await pump(t, 'ui.room.quality-menu', accept: accept);
    final phone = t.getRect(sheet);
    expect(phone.bottom, 852);
    expect(phone.top, greaterThan(56 + 393 * 9 / 16 + 40));
    final choice = find.descendant(of: sheet, matching: find.text('超清'));
    await t.tap(choice);
    await t.pumpAndSettle();
    expect(calls, [('超清', 2)]);
    await pump(t, 'ui.room.line-menu', size: const Size(900, 540), accept: accept);
    expect(t.getRect(sheet), const Rect.fromLTWH(480, 0, 420, 540));
    await t.tap(find.descendant(of: sheet, matching: find.text('恢复自动选择')));
    await t.pumpAndSettle();
    expect(calls.last, ('恢复自动选择', 3));
  });

  testWidgets('large stream choices scroll above the system inset and keep Close visible', (t) async {
    final selected = <int>[];
    var closed = false;
    await t.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2),
          padding: const EdgeInsets.only(bottom: 34),
        ),
        child: SafeArea(child: LiveStreamPicker.frame(
          side: false, width: 320, maxHeight: 260,
          child: LiveStreamPicker(
            title: '画质',
            options: [
              for (var i = 0; i < 12; i++)
                (name: '画质 $i', details: i == 1 ? '暂不可用' : '', enabled: i != 1, current: i == 0),
            ],
            onSelect: selected.add, onClose: () => closed = true, resetLabel: '恢复默认画质',
          ),
        )),
      )),
    ));
    await t.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('live-stream-sheet'));
    expect(t.getRect(sheet).bottom, t.view.physicalSize.height / t.view.devicePixelRatio - 34);
    expect(t.getSize(sheet).height, 260);
    final disabled = find.widgetWithText(ListTile, '画质 1');
    expect(t.widget<ListTile>(disabled).onTap, isNull);
    final reset = find.text('恢复默认画质');
    await t.ensureVisible(reset);
    await t.pumpAndSettle();
    expect(t.getRect(reset).bottom, lessThanOrEqualTo(t.getRect(sheet).bottom));
    await t.tap(reset);
    await t.tap(find.byTooltip('关闭'));
    expect(selected, [-1]);
    expect(closed, isTrue);
  });

  testWidgets('local send requires actual content and clears the draft', (
    t,
  ) async {
    final actions = <String>[], opened = <String>[];
    await pump(t, 'ui.chat.conversation', open: opened.add, accept: (a, data) {
      actions.add(a);
      final fields = data['fields'] as Map;
      expect(fields['本机1'], '测试本地消息');
      expect(fields['弹幕'], isEmpty);
    });
    expect(find.byType(LocalMessageBar), findsOneWidget);
    final hit = find.byKey(const ValueKey('local-composer-send'));
    final field = find.byType(TextField);
    expect(t.widget<IconButton>(hit).onPressed, isNull);
    await t.showKeyboard(field);
    t.testTextInput.updateEditingValue(const TextEditingValue(
      text: ' 测试本地消息 ', composing: TextRange(start: 1, end: 7),
      selection: TextSelection.collapsed(offset: 7),
    ));
    await t.pump();
    expect(t.widget<TextField>(field).controller!.value.composing, const TextRange(start:1, end:7));
    expect(t.widget<IconButton>(hit).onPressed, isNull);
    await t.tap(hit);
    expect(actions, isEmpty);
    await t.enterText(field, ' 测试本地消息 ');
    await t.pump();
    await t.tap(hit);
    await t.pump();
    expect(actions, ['发送本地弹幕']);
    expect(
      t.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
    await t.tap(find.byTooltip('本地互动'));
    await t.pump();
    expect(opened, ['ui.chat.local']);
  });
  testWidgets('Studio preserves the preset and sends it once from the keyboard', (t) async {
    final sent = <Object?>[];
    await pump(t, 'detail.localSend', accept: (action, value) {
      if (action == '发送本地弹幕') sent.add((value['fields'] as Map)['本机1']);
    });
    final field = find.byType(TextField);
    expect(t.widget<TextField>(field).controller!.text, '今天的雪山真美');
    await t.showKeyboard(field);
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();
    expect(sent, ['今天的雪山真美']);
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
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
    await t.tap(find.bySemanticsLabel('在此出声 第1格'));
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
