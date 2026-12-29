import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets('Remote search, playback, cancel and D-pad popup focus', (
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
      await t.tap(
        find.ancestor(of: target.first, matching: find.byType(InkWell)).first,
      );
      await t.pumpAndSettle();
    }

    Future<void> key(LogicalKeyboardKey button) async {
      await t.sendKeyEvent(button);
      await t.pumpAndSettle();
    }

    await open('ui.tv.music-player', profile: 'fire');
    expect(label('01:40'), findsOneWidget);
    expect(label('05:00'), findsOneWidget);
    await key(LogicalKeyboardKey.select);
    expect(label('继续播放'), findsOneWidget);
    expect(label('已暂停'), findsOneWidget);
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.enter);
    expect(label('00:00'), findsOneWidget);
    expect(label('云朵的形状'), findsOneWidget);
    expect(label('正在播放'), findsOneWidget);
    await open('tv.route.LivePlay', profile: 'tv');
    await key(LogicalKeyboardKey.select);
    expect(label('画质'), findsOneWidget);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    expect(label('蓝光 1080P'), findsOneWidget);
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.select);
    expect(label('线路'), findsOneWidget);
    await open('tv.route.Search', profile: 'tv');
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.enter);
    expect(label('主播'), findsOneWidget);
    expect(find.byType(GridView), findsOneWidget);
    await t.enterText(find.byType(TextField), '雪山');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(label('阿岚在路上'), findsOneWidget);
    expect(label('林间的风'), findsNothing);
    await open('tv.route.Search', profile: 'fire--recent');
    await tap(label('清空历史'));
    await key(LogicalKeyboardKey.select);
    expect(label('音乐现场'), findsOneWidget);
    await tap(label('清空历史'));
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.select);
    expect(label('暂无历史记录'), findsOneWidget);
    await open('tv.shell.RecordSettings', profile: 'tvwide');
    await key(LogicalKeyboardKey.select);
    expect(label('蓝光 1080P'), findsOneWidget);
    await open('detail.tvUpdate', profile: 'fire');
    await key(LogicalKeyboardKey.enter);
    expect(actions.last, 'back');
    await open('detail.tvReturn', profile: 'tv');
    await key(LogicalKeyboardKey.select);
    expect(actions.last, 'tv.shell.RecordSettings');
    await open('detail.tvLong', profile: 'tv');
    await key(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(label('深夜窑炉，第一份披萨'), findsNWidgets(2));
    await open('ui.tv.timer-number', profile: 'tv');
    await t.enterText(find.byType(TextFormField), '525601');
    await tap(label('确认'));
    expect(find.textContaining('须介于'), findsOneWidget);
    await open('ui.tv.room-order', profile: 'tv');
    await key(LogicalKeyboardKey.select);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.select);
    expect(
      t.getTopLeft(find.byKey(const ValueKey('option:小北的厨房'))).dy,
      lessThan(t.getTopLeft(find.byKey(const ValueKey('option:山野阿澈'))).dy),
    );
    await open('ui.tv.exit', profile: 'tv');
    await key(LogicalKeyboardKey.select);
    expect(actions.last, 'back');
    await t.pumpWidget(const SizedBox.shrink());
  });
}
