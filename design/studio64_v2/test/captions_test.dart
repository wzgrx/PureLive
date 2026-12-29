import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets('Translation layouts, audio ownership and task transitions', (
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

    await open('translation.live');
    expect(label('弹幕列表'), findsOneWidget);
    await open('translation.multi');
    expect(label('字幕来自画面 1'), findsOneWidget);
    await tap(find.byTooltip('全部静音'));
    expect(label('全部静音'), findsOneWidget);
    await tap(find.byTooltip('独听选中画面'));
    expect(label('字幕来自画面 2'), findsOneWidget);
    await open('translation.controls');
    await tap(find.byTooltip('调整位置'));
    expect(label('完成'), findsWidgets);
    await tap(label('完成'));
    expect(find.byTooltip('调整位置'), findsOneWidget);
    await open('translation.models', profile: 'android--tr_3_downloading');
    await tap(label('暂停下载'));
    expect(actions.last, 'stage:tr_3_paused');
    await open('translation.recording', profile: 'android--tr_4_running');
    await tap(label('暂停生成'));
    expect(actions.last, 'stage:tr_4_paused');
    await open('translation.service', profile: 'android--tr_2_permission');
    await tap(label('取消'));
    expect(actions.last, 'back');
    await open('translation.history');
    await tap(find.byTooltip('搜索字幕记录'));
    expect(find.byType(EditableText), findsOneWidget);
    await open('translation.settings');
    expect(find.byTooltip('离线模型'), findsNothing);
    await open('translation.settings', profile: 'ipad--tr_2_ai');
    await tap(find.byTooltip('离线模型'));
    expect(actions.last, 'translation.models');
    expect(t.takeException(), isNull);
  });
}
