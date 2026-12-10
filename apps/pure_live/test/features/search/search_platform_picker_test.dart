import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/search/search_scope.dart';
import 'package:pure_live/features/search/search_view.dart';
import 'package:pure_live/features/search/search_widgets.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';
import 'package:pure_live/tv/pages/tv_search_page.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';
import 'package:pure_live/tv/widgets/tv_room_grid.dart';
import 'package:pure_live/tv/widgets/tv_room_row.dart';

import '../../qa_capture.dart';
import '../../support.dart';

class _Site extends LiveSite {
  new(this.id, {this.gate});
  @override
  final String id;
  @override
  String get name => id.toUpperCase();
  final Completer<List<LiveRoom>>? gate;
  final calls = <(String, int)>[];
  final anchorCalls = <(String, int)>[];
  late final List<LiveRoom> rooms = [
    for (final spec in [('c', 'Charlie', '900'), ('a', 'Alpha', '500'), ('b', 'Bravo', '100')])
      LiveRoom(
        platform: id,
        roomId: spec.$1,
        nick: spec.$2,
        title: 'Generated ${spec.$1}',
        liveStatus: LiveStatus.live,
        popularity: spec.$3,
        audienceMetricType: AudienceMetricType.popularity,
      ),
  ];
  final List<LiveAnchorItem> anchors = [
    for (final spec in [('c', 'Charlie'), ('a', 'Alpha'), ('b', 'Bravo')])
      LiveAnchorItem(roomId: spec.$1, avatar: '', userName: spec.$2, liveStatus: true),
  ];
  @override
  Future<List<LiveRoom>> searchRooms(String keyword, {int page = 1, int pageSize = 30}) async {
    calls.add((keyword, page));
    if (keyword == 'old' && gate != null) return await gate!.future;
    return page == 1 ? rooms : [];
  }

  @override
  Future<List<LiveAnchorItem>> searchAnchors(String keyword, {int page = 1, int pageSize = 30}) async {
    anchorCalls.add((keyword, page));
    return page == 1 ? anchors : [];
  }
}

Future<void> _turn(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(seconds: 1));
  expect(finder.hitTestable(), findsOneWidget);
  await tester.runAsync(() async {
    await tester.tap(finder);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
  });
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.runAsync(() async {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
  });
  await tester.pump(const Duration(seconds: 1));
}

Future<AppServices> _mount(
  WidgetTester tester,
  List<_Site> sites, {
  bool tv = false,
  String? initial,
  List<String>? enabled,
  Set<String> excluded = const {},
  Size size = const Size(393, 852),
  double textScale = 1,
  double keyboard = 0,
  List<LiveRoom>? opened,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(loadStrings);
  await prepareQaFonts(tester);
  final services = (await tester.runAsync(testServices))!;
  await tester.runAsync(() async {
    await services.store.settings.set(Settings.hotAreasList, enabled ?? sites.map((site) => site.id).toList());
    await SearchScopeStore(services.store.meta).save(excluded);
    if (tv) await services.store.settings.set(Settings.uiMode, 'tv');
  });
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 15));
    await tester.runAsync(services.close);
  });
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({for (final site in sites) site.id: () => site})),
        ],
        child: MaterialApp(
          theme: tv ? const LiveTheme().dark : const LiveTheme().light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              viewInsets: EdgeInsets.only(bottom: keyboard),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: LiveUiScope(
            config: const LiveUiConfig(),
            child: tv
                ? Scaffold(
                    body: TvSearchPane(initial: initial, openRoom: (room) async => opened?.add(room)),
                  )
                : SearchView(initialKeyword: initial, openRoom: opened?.add),
          ),
        ),
      ),
    );
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await _turn(tester);
  return services;
}

Finder _picker(bool tv) => find.byKey(ValueKey(tv ? 'tv-search-platform-picker-open' : 'search-platform-picker-open'));
Finder _choice(bool tv, String id) => find.byKey(ValueKey(tv ? 'tv-platform-panel-$id' : 'search-platform-$id'));

void main() {
  for (final spec in [
    (const Size(393, 852), 1.0, 0.0),
    (const Size(740, 360), 1.3, 160.0),
    (const Size(1280, 800), 1.3, 0.0),
  ]) {
    testWidgets('334 ordinary chooser snapshot, same and cancel preserve settings ${spec.$1}', (tester) async {
      final sites = [_Site(SiteIds.huya), _Site(SiteIds.bilibili), _Site(SiteIds.yy)];
      final services = await _mount(
        tester,
        sites,
        enabled: [SiteIds.huya, SiteIds.bilibili],
        excluded: {SiteIds.huya},
        size: spec.$1,
        textScale: spec.$2,
        keyboard: spec.$3,
      );
      await _tap(tester, _picker(false));
      expect(_choice(false, SiteIds.all), findsOneWidget);
      expect(_choice(false, SiteIds.huya), findsOneWidget);
      expect(_choice(false, SiteIds.bilibili), findsOneWidget);
      expect(_choice(false, SiteIds.yy), findsNothing);
      expect(find.byKey(const ValueKey('search-platform-settings')), findsNothing);
      await captureQaFrame(tester, 'issue334-search-picker-${spec.$1.width.toInt()}');
      await _tap(tester, _choice(false, SiteIds.all));
      await _tap(tester, _picker(false));
      await _tap(tester, find.byTooltip(i18n('close')).last);
      expect(find.byKey(const ValueKey('search-platform-picker')), findsNothing);
      expect(sites.expand((site) => site.calls), isEmpty);
      expect(services.store.settings.get(Settings.hotAreasList), [SiteIds.huya, SiteIds.bilibili]);
      final saved = await tester.runAsync(() => SearchScopeStore(services.store.meta).load());
      expect(saved, {SiteIds.huya});
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('334 ordinary selection keeps draft and excludes late old generation and all-scope settings', (
    tester,
  ) async {
    final gate = Completer<List<LiveRoom>>();
    final bili = _Site(SiteIds.bilibili, gate: gate);
    final huya = _Site(SiteIds.huya);
    final opened = <LiveRoom>[];
    final services = await _mount(tester, [bili, huya], initial: 'old', excluded: {SiteIds.huya}, opened: opened);
    expect(bili.calls, [('old', 1)]);
    expect(huya.calls, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'new draft');
    await _tap(tester, _picker(false));
    await _tap(tester, _choice(false, SiteIds.huya));
    expect(huya.calls, [('new draft', 1)]);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('search-field'))).controller!.text, 'new draft');
    gate.complete(bili.rooms);
    await _turn(tester);
    expect(
      tester.widgetList<RoomGridCard>(find.byType(RoomGridCard)).every((card) => card.room.platform == SiteIds.huya),
      isTrue,
    );
    final count = huya.calls.length;
    await _tap(tester, _picker(false));
    await _tap(tester, _choice(false, SiteIds.huya));
    expect(huya.calls.length, count);
    await _tap(tester, _picker(false));
    await _tap(tester, _choice(false, SiteIds.all));
    expect(bili.calls.last, ('new draft', 1));
    expect(huya.calls.length, count, reason: 'All keeps the separately saved excluded scope');
    expect(await tester.runAsync(() => SearchScopeStore(services.store.meta).load()), {SiteIds.huya});
    expect(opened, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('334 TV remote boundary opens selector and returns focus on cancel, same and changed scope', (
    tester,
  ) async {
    final bili = _Site(SiteIds.bilibili);
    final huya = _Site(SiteIds.huya);
    final services = await _mount(tester, [bili, huya], tv: true, initial: 'words', size: const Size(960, 540));
    final last = find.byKey(const ValueKey('tv-tab-huya'));
    tester.widget<TvFocusable>(last).focusNode!.requestFocus();
    await tester.pump();
    expect(tester.widget<TvFocusable>(last).focusNode!.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.widget<TvButton>(_picker(true)).focusNode!.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(find.byKey(const ValueKey('tv-search-platform-panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('tv-search-platform-panel-display')), findsNothing);
    await captureQaFrame(tester, 'issue334-tv-search-picker-960');
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.byKey(const ValueKey('tv-search-platform-panel')), findsNothing);
    expect(tester.widget<TvButton>(_picker(true)).focusNode!.hasFocus, isTrue);
    final before = [bili.calls.length, huya.calls.length];
    await _key(tester, LogicalKeyboardKey.enter);
    await _tap(tester, _choice(true, SiteIds.all));
    expect([bili.calls.length, huya.calls.length], before);
    expect(tester.widget<TvButton>(_picker(true)).focusNode!.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.enter);
    await _tap(tester, _choice(true, SiteIds.huya));
    expect(huya.calls.last, ('words', 1));
    expect(huya.calls.length, before[1] + 1);
    expect(tester.widget<TvButton>(_picker(true)).focusNode!.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    expect(tester.widget<TvFocusable>(last).focusNode!.hasFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'cell 0');
    expect(services.store.settings.get(Settings.hotAreasList), [SiteIds.bilibili, SiteIds.huya]);
    expect(tester.takeException(), isNull);
  });

  for (final tv in [false, true]) {
    testWidgets('334 ${tv ? 'TV' : 'ordinary'} blank chooser changes selection without search', (tester) async {
      final site = _Site(SiteIds.bilibili);
      await _mount(tester, [site], tv: tv, size: tv ? const Size(960, 540) : const Size(393, 852));
      await _tap(tester, _picker(tv));
      await _tap(tester, _choice(tv, SiteIds.bilibili));
      expect(site.calls, isEmpty);
      expect(site.anchorCalls, isEmpty);
      expect(tester.takeException(), isNull);
    });
    for (final anchors in [false, true]) {
      testWidgets(
        '329 ${tv ? 'TV' : 'ordinary'} loaded search ${anchors ? 'anchors' : 'rooms'} sorting keeps request and DTO identity',
        (tester) async {
          final site = _Site(SiteIds.bilibili);
          final services = await _mount(
            tester,
            [site],
            tv: tv,
            initial: 'words',
            size: tv ? const Size(960, 540) : const Size(393, 852),
          );
          if (anchors) {
            await _tap(
              tester,
              tv ? find.byKey(const ValueKey('tv-search-mode-anchors')) : find.text(i18n('search_mode_anchors')),
            );
          }
          List<String> ids() => tv
              ? anchors
                    ? tester.widgetList<TvRoomRow>(find.byType(TvRoomRow)).map((row) => row.room.roomId).toList()
                    : tester.widget<TvRoomGrid>(find.byType(TvRoomGrid)).rooms.map((room) => room.roomId).toList()
              : anchors
              ? tester
                    .widgetList<AnchorResultTile>(find.byType(AnchorResultTile))
                    .map((tile) => tile.result.item.roomId)
                    .toList()
              : tester.widgetList<RoomGridCard>(find.byType(RoomGridCard)).map((card) => card.room.roomId).toList();
          final original = ids();
          expect(original.toSet(), {'a', 'b', 'c'});
          final before = [List.of(site.calls), List.of(site.anchorCalls)];
          if (!tv) {
            expect(find.byKey(const ValueKey('search-sort-loaded')), findsNothing);
          }
          await _tap(tester, find.byKey(ValueKey(tv ? 'tv-search-sort-loaded' : 'search-sort-selector')));
          if (tv) {
            await _tap(tester, find.text(i18n('room_list_order_nameDescending')).last);
          } else {
            await _tap(tester, find.byKey(const ValueKey('room-list-option-nameDescending')));
          }
          await _turn(tester);
          expect(ids(), ['c', 'b', 'a']);
          expect([site.calls, site.anchorCalls], before);
          expect(
            (await tester.runAsync(services.store.roomListPreferences.read))!.orderFor(RoomListSurface.search),
            RoomListOrder.nameDescending,
          );
          if (!anchors) {
            final cards = tv
                ? tester.widget<TvRoomGrid>(find.byType(TvRoomGrid)).rooms
                : tester.widgetList<RoomGridCard>(find.byType(RoomGridCard)).map((card) => card.room);
            for (final room in cards) {
              expect(identical(room, site.rooms.singleWhere((source) => source.roomId == room.roomId)), isTrue);
            }
          } else if (!tv) {
            for (final tile in tester.widgetList<AnchorResultTile>(find.byType(AnchorResultTile))) {
              expect(
                identical(tile.result.item, site.anchors.singleWhere((item) => item.roomId == tile.result.item.roomId)),
                isTrue,
              );
            }
          }
          await captureQaFrame(tester, 'issue329-search-${tv ? 'tv' : 'ordinary'}-${anchors ? 'anchors' : 'rooms'}');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
