import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

const zones = [
  LiveArea(id: 'a:lol', name: '英雄联盟', mark: 'LOL', platform: '哔哩哔哩'),
  LiveArea(id: 'b:lol', name: '英雄联盟', mark: 'LOL', platform: '斗鱼'),
  LiveArea(id: 'b:cs', name: 'CS2', mark: 'CS2', platform: '斗鱼'),
];
const rooms = [
  FollowRoom(
    id: 'a:1',
    host: '很长的主播名字测试',
    title: '海边',
    platform: '哔哩哔哩',
    lane: FollowLane.live,
  ),
  FollowRoom(
    id: 'a:2',
    host: '桥边',
    title: '雪山',
    platform: '哔哩哔哩',
    lane: FollowLane.live,
  ),
  FollowRoom(
    id: 'a:1',
    host: '替换记录',
    title: '海边',
    platform: '哔哩哔哩',
    lane: FollowLane.live,
  ),
];
Future<void> show(
  WidgetTester t,
  BrowseView view, {
  String stage = 'main',
  Size size = const Size(360, 800),
  bool dark = false,
  VoidCallback? retry,
  ValueChanged<LiveArea>? opened,
  ValueChanged<RoomOrder>? sort,
  Future<bool> Function(Set<String>, {required bool removing})? update,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final empty = stage == 'empty';
  final zone = view == BrowseView.savedAreas,
      detail = view == BrowseView.areaRooms;
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        colorSchemeSeed: const Color(0xff235fd0),
      ),
      home: AstraHomeShell(
        index: view == BrowseView.popular ? 1 : 2,
        onSelect: (_) {},
        selecting: zone || detail,
        body: (context, changed) => BrowsePanel(
          view: view,
          phase: switch (stage) {
            'loading' => FollowPhase.loading,
            'error' => FollowPhase.error,
            _ => FollowPhase.ready,
          },
          platforms: const ['哔哩哔哩', '斗鱼', '虎牙'],
          platform: '哔哩哔哩',
          choosePlatform: (_) {},
          onBack: () {},
          onFind: () {},
          onRefresh: retry ?? () {},
          onSaved: () {},
          onMenu: () {},
          onBookmark: () {},
          onOrder: sort ?? (_) {},
          onCategory: (_) {},
          categories: const ['网游', '手游', '单机游戏', '娱乐', '生活'],
          category: '网游',
          area: zones[0],
          areas: empty ? const [] : zones,
          rooms: empty ? const [] : rooms,
          onSelection: (active) => changed(active || detail || zone),
          onOpenRoom: (_) {},
          onOpenArea: opened ?? (_) {},
          updateSelection:
              update ?? (keys, {required bool removing}) async => true,
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 150));
}

void main() {
  final cases =
      jsonDecode(File('test/boards.json').readAsStringSync()) as List<dynamic>;
  for (final b in cases.where(
    (b) => BrowseView.values.any((v) => v.name == b['view']),
  )) {
    testWidgets(b['key'] as String, (t) async {
      final view = BrowseView.values.byName(b['view'] as String),
          stage = b['stage'] as String;
      final zones = view == BrowseView.areas || view == BrowseView.savedAreas;
      await show(
        t,
        view,
        stage: stage,
        dark: b['dark'] == true,
        size: Size(
          (b['width'] as num).toDouble(),
          (b['height'] as num).toDouble(),
        ),
      );
      expect(t.takeException(), isNull);
      if (stage == 'empty' || stage == 'error') {
        expect(
          find.text(stage == 'error' ? '重新加载' : '刷新').hitTestable(),
          findsOneWidget,
        );
        expect(find.text('批量关注'), findsNothing);
      } else {
        final grid = t.widget<GridView>(find.byType(GridView));
        final spec =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(spec.crossAxisCount, (b['cols'] as int) + (zones ? 1 : 0));
        if (stage == 'loading') {
          expect(find.byType(AreaTile), findsNothing);
          expect(find.byType(FollowRoomCard), findsNothing);
        } else if (zones) {
          expect(find.byType(AreaTile), findsNWidgets(3));
        } else {
          expect(find.byType(FollowRoomCard), findsNWidgets(2));
          expect(find.text('批量关注').hitTestable(), findsOneWidget);
        }
      }
    });
  }
  testWidgets('Area logos keep their inset in normal and large text grids', (t) async {
    const logo = ValueKey('test-area-logo');
    for (final scale in [1.0, 2.0]) {
      var opened = false;
      await t.pumpWidget(MaterialApp(
        theme: scale == 1 ? ThemeData.light() : ThemeData.dark(),
        home: Scaffold(body: MediaQuery(
          data: MediaQueryData(size: const Size(400, 800), textScaler: TextScaler.linear(scale)),
          child: SizedBox(width: 400, child: Builder(builder: (context) {
            final layout = AreaGridLayout.resolve(context, 400, showPlatform: true);
            expect(layout.columns, scale == 1 ? 3 : 2);
            return GridView(
              padding: layout.padding,
              gridDelegate: layout.delegate,
              children: [
                AreaTile(
                  area: zones.first,
                  imageRatio: layout.imageRatio,
                  artwork: (_) => const ColoredBox(key: logo, color: Colors.red),
                  index: 0,
                  showPlatform: true,
                  selecting: true,
                  selected: true,
                  onTap: () => opened = true,
                ),
              ],
            );
          })),
        )),
      ));
      expect(t.takeException(), isNull);
      final tile = t.getRect(find.byType(AreaTile));
      final image = t.getRect(find.byKey(logo));
      expect(image.width, closeTo(56, .01));
      expect(image.height, closeTo(56, .01));
      expect(image.center.dx, closeTo(tile.center.dx, .01));
      expect(image.top - tile.top, closeTo(8, .01));
      expect(t.getTopLeft(find.text(zones.first.name)).dy - image.bottom, greaterThanOrEqualTo(8));
      expect(t.getBottomLeft(find.text(zones.first.platform)).dy, lessThanOrEqualTo(tile.bottom));
      await t.tap(find.byKey(logo));
      expect(opened, isTrue);
    }
  });
  testWidgets('Platform strip settles on whole items and reveals the selected page', (t) async {
    const names = ['哔哩哔哩', '斗鱼', '虎牙', '抖音', '快手', 'Twitch', 'YouTube'];
    var current = names.first;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, update) => SizedBox(
        width: 256, // K90 available tab width (208) plus the 48-pixel picker.
        child: AstraPlatformStrip(
          items: [for (final name in names) (id: name, title: name)],
          current: current,
          select: (name) => update(() => current = name),
          badge: (index) => const Icon(Icons.live_tv, size: 20),
          picker: (choose) => IconButton(
            tooltip: '切换平台',
            onPressed: () => choose(names.last),
            icon: const Icon(Icons.expand_more),
          ),
        ),
      ),
    ))));
    await t.pumpAndSettle();
    final strip = find.descendant(of: find.byType(AstraPlatformStrip), matching: find.byType(SingleChildScrollView));
    void expectWholeItems() {
      final bounds = t.getRect(strip);
      for (final name in names) {
        final item = t.getRect(find.byKey(ValueKey(name)));
        if (item.right <= bounds.left + .01 || item.left >= bounds.right - .01) continue;
        expect(item.left, greaterThanOrEqualTo(bounds.left - .01), reason: name);
        expect(item.right, lessThanOrEqualTo(bounds.right + .01), reason: name);
      }
      expect(t.takeException(), isNull);
    }

    expectWholeItems();
    expect(find.text(names.first).hitTestable(), findsOneWidget);
    await t.drag(strip, const Offset(-160, 0));
    await t.pumpAndSettle();
    expectWholeItems();
    expect(find.text(names.first).hitTestable(), findsNothing);
    expect(current, names.first);
    await t.tap(find.byTooltip('切换平台'));
    await t.pumpAndSettle();
    expectWholeItems();
    expect(current, names.last);
    expect(find.text(names.last).hitTestable(), findsOneWidget);
    await t.drag(strip, const Offset(165, 0));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('切换平台'));
    await t.pumpAndSettle();
    expectWholeItems();
    expect(find.text(names.last).hitTestable(), findsOneWidget);
  });

  testWidgets('Different providers preserve the selected area ID', (t) async {
    String? opened;
    await show(t, BrowseView.savedAreas, opened: (a) => opened = a.id);
    await t.tap(find.byKey(const ValueKey('b:lol')));
    expect(opened, 'b:lol');
  });
  testWidgets('Declined removal keeps the exact selection', (t) async {
    Set<String>? ids;
    await show(
      t,
      BrowseView.savedAreas,
      update: (keys, {required bool removing}) async {
        expect(removing, isTrue);
        ids = keys;
        return false;
      },
    );
    await t.tap(find.text('管理'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('b:lol')));
    await t.pumpAndSettle();
    await t.tap(find.text('移除'));
    await t.pumpAndSettle();
    expect(ids, {'b:lol'});
    expect(find.text('已选 1 项'), findsOneWidget);
  });
  testWidgets('Retry uses the current request callback', (t) async {
    var calls = 0;
    await show(
      t,
      BrowseView.areas,
      stage: 'error',
      size: const Size(780, 360),
      retry: () => calls++,
    );
    await t.tap(find.text('重新加载'));
    expect(calls, 1);
  });
  testWidgets('Order changes do not enter a room', (t) async {
    RoomOrder? sort;
    await show(t, BrowseView.areaRooms, sort: (v) => sort = v);
    await t.tap(find.text('热度'));
    expect(sort, RoomOrder.audience);
  });
}
