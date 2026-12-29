import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets('Contextual menus, picker state, and safe in-feed actions', (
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

    await open('ui.home.refresh-delete');
    expect(label('确认'), findsNothing);
    expect(label('删除'), findsOneWidget);
    await tap(label('取消'));
    expect(actions.last, 'back');
    await open('ui.home.refresh-date', profile: 'ios');
    await t.tap(find.byTooltip('下个月'));
    await t.pumpAndSettle();
    await t.tap(label('15'));
    await t.pumpAndSettle();
    expect(label('已选 2027 年 1 月 15 日'), findsOneWidget);
    await open('ui.home.refresh-time');
    await t.tap(find.byTooltip('增加分钟'));
    await t.pumpAndSettle();
    expect(label('31'), findsOneWidget);
    await open('ui.home.cards');
    for (final labelText in ['XS', 'S', 'L', 'XL', 'XXL']) {
      await tap(label(labelText));
      expect(t.takeException(), isNull);
    }
    await open('ui.home.fallback');
    final order = t.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    order.onReorderItem!(0, 3);
    await t.pumpAndSettle();
    expect(
      t.widgetList<Switch>(find.byType(Switch)).map((s) => s.value).toList(),
      [true, false, false, true],
    );
    await open('ui.search.scope');
    await tap(find.byKey(const ValueKey(('ui.search.scope', '斗鱼'))));
    await tap(find.byKey(const ValueKey(('ui.search.scope', '虎牙'))));
    expect(label('已选 2 项'), findsOneWidget);
    await tap(find.byKey(const ValueKey(('ui.search.scope', '全部平台'))));
    expect(label('已选 1 项'), findsOneWidget);
    await open('detail.areaSafe');
    expect(find.byTooltip('回到顶部'), findsOneWidget);
    await open('ui.home.jump');
    final gridWidth = t.getSize(find.byType(GridView)).width;
    await t.tap(find.byTooltip('跳到底部'));
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(GridView)).width, gridWidth);
    await open('ui.home.actions');
    expect(label('关于'), findsNothing);
    expect(label('录制中心'), findsNothing);
    await open('detail.cardFallback');
    await t.tap(label('重新加载'));
    await t.pumpAndSettle();
    expect(label('重新加载'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
