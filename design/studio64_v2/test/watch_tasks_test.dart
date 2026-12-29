import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets('Watch controls preserve units, source and chat state', (
    t,
  ) async {
    final book = (await t.runAsync(() => Atlas64.load()))!;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final image = MemoryImage(File('samples/brand.png').readAsBytesSync());
    Map page = {}, device = {};
    final actions = <String>[];

    Future<void> open(
      String screen, {
      String profile = 'android',
      String? edit,
      String? selection,
    }) async {
      final id = screen.contains('.') ? screen : 'route.' + screen;
      final spec = book.keys[id + '--' + profile]!;
      t.view.physicalSize = Size(spec.width, spec.height);
      await t.pumpWidget(
        MaterialApp(
          home: SurfaceFrame64(
            key: UniqueKey(),
            spec: spec,
            initial: page,

            chrome: device,
            previewTool: edit,
            entrySection: selection,
            reduce: true,
            onSave: (v) => page = v,
            onChrome: (v) => device = v,
            image: (_) => image,
            onAction: actions.add,
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 520));
      expect(t.takeException(), isNull, reason: '$screen/$profile');
    }

    Finder label(String s) => find.text(s, findRichText: true);

    Future<void> tap(Finder target) async {
      await t.ensureVisible(target.first);
      await t.tap(target.first);
      await t.pumpAndSettle();
    }

    await open('ui.room.rotation');
    await tap(label('查看轮播列表'));
    expect(actions.last, 'ui.room.rotation-list');
    await open('ui.room.rotation-list');
    await tap(label('开始轮播'));
    expect(label('暂停轮播'), findsOneWidget);
    await open('ui.room.gain');
    expect(find.bySemanticsLabel('0 dB'), findsOneWidget);
    await open('ui.room.volume');
    expect(find.bySemanticsLabel('70%'), findsOneWidget);
    await open('ui.room.stream', profile: 'narrow');
    await tap(label('线路'));
    expect(label('显示线路详情'), findsOneWidget);
    expect(label('低延迟'), findsNothing);
    await tap(label('显示线路详情'));
    expect(label('低延迟'), findsOneWidget);
    await open('ui.chat.keyword');
    await tap(label('屏蔽关键词'));
    expect(label('已在本地预览中屏蔽'), findsOneWidget);
    await open('detail.unreadOff', profile: 'windows');
    expect(label('醒目留言'), findsNothing);
    await open('ui.chat.mini-chat');
    expect(label('山野来信   今天的云好漂亮'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
