import 'dart:io';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  final rows = jsonDecode(File('test/boards.json').readAsStringSync()) as List;
  Widget render(
    String target, {
    String stage = 'main',
    String profile = 'android',
    bool dark = false,
    void Function(String, Object?)? changed,
    ValueChanged<String>? open,
  }) => MaterialApp(
    theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
    home: Scaffold(
      body: WorkspacePanel(
        target: target,
        profile: profile,
        stage: stage,
        onOpen: open ?? (_) {},
        onBack: () {},
        onChanged: changed,
      ),
    ),
  );
  testWidgets(
    'refuse empty sends and keep local messages out of external actions',
    (t) async {
      final events = <String>[];
      await t.pumpWidget(render('kit.chat', open: events.add));
      expect(find.byType(LocalMessageBar), findsOneWidget);
      await t.enterText(find.byType(TextField), '  很好看  ');
      await t.pump();
      await t.tap(find.byTooltip('发送本地弹幕'));
      await t.pumpAndSettle();
      expect(find.text('我　很好看'), findsOneWidget);
      await t.tap(find.byTooltip('发送本地弹幕'));
      await t.pump();
      expect(find.byType(ListTile), findsNWidgets(5));
      expect(events, isEmpty);
      await t.enterText(find.byType(TextField), '未发送的内容');
      await t.pumpWidget(render('kit.chat', profile: 'ios'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    },
  );
  testWidgets('gift preference supports rooms with independent danmaku recording', (t) async {
    final values = <String, Object?>{};
    await t.pumpWidget(
      render('route.RecordSettings', changed: (id, v) => values[id] = v),
    );
    await t.tap(find.byKey(const ValueKey('u-gift')));
    await t.pump();
    expect(values, {'gift': true});
    await t.tap(find.byKey(const ValueKey('u-danmu')));
    await t.pump();
    expect(values, {'danmu': true, 'gift': true});
  });
  testWidgets('a retry moves only the selected job out of errors', (t) async {
    await t.pumpWidget(render('route.Recorder'));
    await t.tap(find.text('异常 4'));
    await t.pumpAndSettle();
    await t.tap(find.text('重试').first);
    await t.pumpAndSettle();
    expect(find.text('异常 3'), findsOneWidget);
    expect(find.text('录制中 3'), findsOneWidget);
  });
  for (final x in rows.where((x) => x['view'] == 'workspace63')) {
    testWidgets(x['key'], (t) async {
      final size = Size(x['width'] * 1.0, x['height'] * 1.0);
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final id = (x['key'] as String).split('--').first;
      await t.pumpWidget(
        render(id, profile: x['platform'], stage: x['stage'], dark: x['dark']),
      );
      await t.pump();
      if (id == 'kit.control') {
        final quality = t.getRect(find.widgetWithText(TextButton, '原画1080P60'));
        expect(
          quality.left,
          greaterThanOrEqualTo(t.getRect(find.byTooltip('弹幕设置')).right),
        );
        expect(
          quality.right,
          lessThanOrEqualTo(t.getRect(find.byTooltip('全屏')).left),
        );
      } else if (id == 'kit.chat' || id == 'route.QrScan') {
        final rect = t.getRect(
          id == 'kit.chat' ? find.byTooltip('发送本地弹幕') : find.text('手动输入地址'),
        );
        expect(rect.bottom, lessThanOrEqualTo(size.height));
        expect(rect.left, greaterThan(0));
      } else if (id == 'route.RecordPage' || id == 'route.Recorder') {
        final empty =
            x['stage'] == 'empty' ||
            id == 'route.RecordPage' && x['stage'] == 'main';
        if (empty)
          expect(
            t.getRect(find.text('去看直播')).bottom,
            lessThan(size.height - 10),
          );
        expect(find.text('任务'), findsOneWidget);
        expect(find.byTooltip('任务菜单'), empty ? findsNothing : findsWidgets);
        expect(
          find.text('查看原因'),
          x['stage'] == 'files' || empty ? findsNothing : findsWidgets,
        );
      } else {
        final back = t.getRect(find.byTooltip('返回'));
        expect(back.top, greaterThanOrEqualTo(0));
        expect(back.width, greaterThanOrEqualTo(44));
        final scrolls = t.widgetList<Scrollable>(find.byType(Scrollable));
        expect(
          scrolls.any((s) => s.axisDirection == AxisDirection.down),
          isTrue,
        );
      }
    });
  }
}
