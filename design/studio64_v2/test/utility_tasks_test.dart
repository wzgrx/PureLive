import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets('Task-specific surfaces keep controls, scope and context', (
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

    await open('ui.data.clear-session');
    expect(label('确认'), findsNothing);
    expect(label('确定清空'), findsOneWidget);
    await tap(label('取消'));
    expect(actions.last, 'back');
    await open('ui.remote.pair-code');
    await tap(label('配对'));
    expect(label('请填写六位数字'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '123456');
    await tap(label('配对'));
    expect(label('配对 · 演示完成'), findsOneWidget);
    await open('detail.restoreAsk', profile: 'ipad');
    await tap(label('覆盖'));
    await tap(label('预览恢复'));
    expect(actions.last, 'ui.data.overwrite');
    await open('ui.settings.color');
    await tap(label('浅色'));
    expect(find.textContaining('#'), findsWidgets);
    await open('ui.remote.dpad');
    await tap(find.byKey(const ValueKey('pad-暂停')));
    expect(label('最近操作 · 暂停'), findsOneWidget);
    expect(find.textContaining(' · 已暂停', findRichText: true), findsOneWidget);
    await open('ui.record.filters');
    await tap(label('待开播'));
    expect(find.textContaining('自动开始'), findsOneWidget);
    await open('ui.iptv.channels');
    await tap(label('体育'));
    await t.enterText(find.byType(TextField).first, '体育');
    await t.pumpAndSettle();
    expect(label('体育 3'), findsOneWidget);
    expect(label('纪录片 4'), findsNothing);
    await open('ui.settings.hud', profile: 'land--scroll1');
    expect(label('常驻信息样式'), findsOneWidget);
    expect(label('效果预览'), findsOneWidget);
    await open('ui.record.player');
    await tap(find.byTooltip('下一段'));
    expect(label('旅行记录_03.mp4'), findsNWidgets(2));
    await tap(find.byTooltip('上一段'));
    expect(label('旅行记录_02.mp4'), findsNWidgets(2));
    await open('ui.system.pip', profile: 'narrow');
    final old = t.getTopLeft(find.byTooltip('静音').first);
    await t.drag(find.byTooltip('静音').first, const Offset(0, -80));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.byTooltip('静音').first).dy, lessThan(old.dy));
    expect(t.takeException(), isNull);
  });
}
