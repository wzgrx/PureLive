import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

final allRooms = List<FollowRoom>.generate(
  20,
  (i) => FollowRoom(
    id: 'room-$i',
    title: '雪山与海的旅行日记 · 直播间 $i',
    host: i == 0 ? '追着日落去看山的阿澈和他的徒步伙伴' : '观众$i',
    platform: i.isOdd ? '斗鱼' : '哔哩哔哩',
    lane: i < 12
        ? FollowLane.live
        : i < 15
        ? FollowLane.recorded
        : FollowLane.offline,
    audience: '12.6万',
    elapsed: Duration(hours: 8, seconds: i),
  ),
);

Future<void> display(
  WidgetTester tester,
  String stage,
  Size size, {
  bool dark = false,
  double scale = 1,
  VoidCallback? refresh,
  VoidCallback? search,
  VoidCallback? migrate,
  UpdateRoomTags? tags,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final bulk = stage == 'batch';
  final page = stage == 'splash'
      ? const AstraLaunchView()
      : AstraHomeShell(
          index: 0,
          onSelect: (_) {},
          selecting: bulk,
          body: (ctx, changed) => FollowingView(
            rooms: stage == 'empty' ? const [] : allRooms,
            phase: switch (stage) {
              'error' => FollowPhase.error,
              'loading' => FollowPhase.loading,
              _ => FollowPhase.ready,
            },
            initialLane: stage == 'offline'
                ? FollowLane.offline
                : FollowLane.live,
            initialSelection: bulk ? const {'room-0', 'room-3'} : const {},
            onSearch: search ?? () {},
            onMigrate: migrate,
            onOpen: (_) {},
            onRefresh: refresh ?? () {},
            onMenu: size.width < 600 ? () {} : null,
            onBulkChanged: changed,
            onTags: tags ?? (ids, {required bool remove}) async => true,
            showElapsed: stage == 'time',
            scrollHost: stage == 'marquee',
          ),
        );
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        colorSchemeSeed: const Color(0xff235fd0),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: page,
    ),
  );
  await tester.pump(const Duration(milliseconds: 150));
}

void main() {
  testWidgets('Upgrade offers migration only on an empty home and keeps search available', (t) async {
    int opens = 0, searches = 0;
    await display(t, 'empty', const Size(393, 760), migrate: () => opens++, search: () => searches++);
    expect(opens, 0);
    await t.tap(find.text('旧版数据迁移'));
    await t.tap(find.text('搜索主播'));
    expect([opens, searches], [1, 1]);
    await display(t, 'empty', const Size(393, 760));
    expect(find.text('旧版数据迁移'), findsNothing);
    await display(t, 'live', const Size(393, 760), migrate: () => opens++);
    expect(find.text('旧版数据迁移'), findsNothing);
  });

  testWidgets('TV moves only the selected visible field on the focused card', (t) async {
    final room = allRooms.first;
    Future<void> check(String target, String? expected, {
      bool focused = true, bool duration = true, bool reduceMotion = false,
    }) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(
        child: MediaQuery(data: MediaQueryData(disableAnimations: reduceMotion),
          child: SizedBox(width: 126, height: 180,
            child: AstraRoomFocus(focused, child: FollowRoomCard(
              room: room, onTap: () {},
              style: AstraCardStyle(duration: duration, scroll: target),
            )))),
      ))));
      final moving = find.descendant(of: find.byType(OverflowBox), matching: find.byType(Text));
      expect(t.widgetList<Text>(moving).map((text) => text.data),
          [if (expected != null) expected]);
    }
    await check('none', room.title);
    await check('anchorName', room.host);
    await check('duration', '已播 8:00:00');
    await check('duration', null, focused: false);
    await check('duration', null, duration: false);
    await check('anchorName', null, reduceMotion: true);
  });

  testWidgets('Wide TV menu keeps the backdrop behind both ends of a row', (t) async {
    await t.binding.setSurfaceSize(const Size(3840, 2160));
    addTearDown(() => t.binding.setSurfaceSize(null));
    const panel = Key('tv-row-panel');
    Future<Rect> surface(bool focused, {bool reduced = false}) async {
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: AstraTvEffects(zoom: true, child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 3200, height: 58,
              child: AstraFocusScale.surface(focused,
                child: const ColoredBox(key: panel, color: Colors.black))),
          )),
        ),
      ));
      await t.pumpAndSettle();
      return t.getRect(find.byKey(panel));
    }

    expect(await surface(false), const Rect.fromLTRB(4, 1, 3196, 57));
    expect(await surface(true), const Rect.fromLTWH(0, 0, 3200, 58));
    expect(await surface(false, reduced: true), const Rect.fromLTWH(0, 0, 3200, 58));
  });

  final cases =
      jsonDecode(File('test/boards.json').readAsStringSync()) as List<dynamic>;
  for (final b in cases.where((b) => b['view'] == null)) {
    testWidgets(b['key'] as String, (t) async {
      final mode = b['stage'] as String;
      await display(
        t,
        mode,
        Size((b['width'] as num).toDouble(), (b['height'] as num).toDouble()),
        dark: b['dark'] == true,
      );
      expect(t.takeException(), isNull);
      if (mode == 'splash') {
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
      } else if (mode == 'empty') {
        expect(find.text('已开播 0'), findsOneWidget);
        expect(find.text('搜索主播').hitTestable(), findsOneWidget);
      } else if (mode == 'error') {
        expect(find.text('已开播 —'), findsOneWidget);
        expect(find.text('重新加载').hitTestable(), findsOneWidget);
      } else if (mode == 'loading') {
        expect(find.byType(GridView), findsOneWidget);
        expect(find.byType(FollowRoomCard), findsNothing);
      } else if (mode == 'offline') {
        expect(find.text('未开播'), findsWidgets);
        expect(find.text('12.6万'), findsNothing);
      } else if (mode == 'batch') {
        expect(find.text('已选 2 个'), findsOneWidget);
        expect(find.text('添加标签').hitTestable(), findsOneWidget);
      } else {
        expect(find.byType(FollowRoomCard), findsWidgets);
        expect(
          find.textContaining('已播 '),
          mode == 'time' ? findsWidgets : findsNothing,
        );
      }
    });
  }
  testWidgets('Select, cancel, accept and restore navigation', (t) async {
    Set<String>? result;
    await display(
      t,
      'main',
      const Size(320, 680),
      tags: (ids, {required bool remove}) async {
        result = ids;
        return true;
      },
    );
    await t.tap(find.byTooltip('整理'));
    await t.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    await t.tap(find.byKey(const ValueKey('room-0')));
    await t.pump();
    await t.tap(find.text('添加标签'));
    await t.pumpAndSettle();
    expect(result, {'room-0'});
    expect(find.byType(NavigationBar), findsOneWidget);
    await t.tap(find.byTooltip('整理'));
    await t.pumpAndSettle();
    await t.tap(find.text('全选当前'));
    await t.pumpAndSettle();
    expect(find.text('已选 12 个'), findsOneWidget);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
  });
  testWidgets('Switch live / recorded / offline without stale status', (
    t,
  ) async {
    await display(t, 'main', const Size(393, 852));
    await t.tap(find.text('未开播 5'));
    await t.pumpAndSettle();
    expect(find.text('12.6万'), findsNothing);
    expect(find.text('未开播'), findsWidgets);
    await t.tap(find.text('录播 3'));
    await t.pumpAndSettle();
    expect(find.textContaining('回放'), findsWidgets);
  });
  testWidgets('Compact landscape failure stays actionable', (t) async {
    int count = 0;
    await display(t, 'error', const Size(780, 360), refresh: () => count++);
    await t.tap(find.text('重新加载'));
    await t.pump();
    expect(count, 1);
  });
  testWidgets('Long name and time have separate baselines under scaling', (
    t,
  ) async {
    await display(t, 'time', const Size(360, 800), scale: 1.4);
    expect(
      t.getRect(find.textContaining('追着')).bottom,
      lessThanOrEqualTo(t.getRect(find.text('已播 8:00:00')).top + 1),
    );
  });
}
