import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/network.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/features/area_rooms/area_rooms_page.dart';
import 'package:pure_live/features/popular/popular_page.dart';
import 'package:pure_live/features/video_catalog/video_catalog_page.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';
import 'package:pure_live/tv/pages/tv_area_rooms_page.dart';
import 'package:pure_live/tv/pages/tv_popular_pane.dart';
import 'package:pure_live/tv/video/video_widgets.dart';
import 'package:pure_live/tv/widgets/tv_room_card.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';

import '../qa_capture.dart';
import '../support.dart';

class _Directory extends LiveSite implements LiveSiteDirectoryPager {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Generated directory';
  int calls = 0;
  final List<LiveRoom> rooms = [
    for (final spec in [('c', 'Charlie'), ('a', 'Alpha'), ('b', 'Bravo')])
      LiveRoom(
        platform: SiteIds.bilibili,
        roomId: spec.$1,
        nick: spec.$2,
        title: 'Generated ${spec.$1}',
        liveStatus: LiveStatus.live,
      ),
  ];
  @override
  Future<LiveDirectoryPage> getDirectoryPage({int page = 1, LiveArea? category, CancelToken? cancel}) async {
    calls++;
    return LiveDirectoryPage(rooms: rooms, page: page, hasMore: false);
  }

  @override
  Future<List<LiveRoom>> getRecommendRooms({int page = 1, int pageSize = 30}) async {
    calls++;
    return rooms;
  }
}

class _Videos implements VideoCatalogSource {
  @override
  String get site => SiteIds.bilibili;
  int calls = 0;
  final List<CatalogVideo> items = [
    for (final spec in [('c', 'Beta'), ('a', 'Alpha'), ('b', ' ALPHA '), ('u', '')])
      CatalogVideo.bilibili(
        VodArchive(
          bvid: 'BV1xx411c00${spec.$1}',
          title: 'Generated ${spec.$1}',
          owner: VodOwner(mid: 1, name: spec.$2),
        ),
      ),
  ];
  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async => [
    VideoCatalogCategory(site: site, id: 'one', name: 'Generated category'),
  ];
  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    calls++;
    return VideoCatalogPage(items, hasMore: false);
  }
}

const area = LiveArea(platform: SiteIds.bilibili, areaId: 'generated', areaName: 'Generated area');

Future<void> _turn(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expect(finder.hitTestable(), findsOneWidget);
  await tester.runAsync(() async {
    await tester.tap(finder);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.runAsync(() async {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pump(const Duration(seconds: 1));
}

Future<AppServices> _mount(
  WidgetTester tester,
  Widget page,
  _Directory site, {
  bool tv = false,
  _Videos? videos,
}) async {
  tester.view
    ..physicalSize = tv ? const Size(960, 540) : const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(loadStrings);
  await prepareQaFonts(tester);
  final base = (await tester.runAsync(testServices))!;
  await tester.runAsync(() async {
    await base.store.settings.set(Settings.hotAreasList, [site.id]);
    if (tv) await base.store.settings.set(Settings.uiMode, 'tv');
  });
  final services = AppServices(
    store: base.store,
    cipher: base.cipher,
    http: base.http,
    proxy: base.proxy,
    cookies: base.cookies,
    sites: SiteRegistry({site.id: () => site}),
    danmaku: base.danmaku,
    launch: base.launch,
    dataRoot: base.dataRoot,
    followsReady: base.followsReady,
    mediaOpener: base.mediaOpener,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
    await tester.runAsync(services.close);
  });
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          networkProbeProvider.overrideWithValue(() async => NetworkKind.other),
          if (videos != null) videoCatalogSourcesProvider.overrideWithValue({videos.site: videos}),
        ],
        child: MaterialApp(
          theme: tv ? const LiveTheme().dark : const LiveTheme().light,
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          home: page,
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

void main() {
  for (final category in [false, true]) {
    testWidgets('329 ordinary ${category ? 'category' : 'popular'} sort entry changes loaded rows with no refetch', (
      tester,
    ) async {
      final site = _Directory();
      await _mount(
        tester,
        category ? AreaRoomsView(site: site, area: area) : const PopularPage(route: RouteArgs(RoutePath.kPopular)),
        site,
      );
      final before = site.calls;
      expect(before, 1);
      List<String> ids() =>
          tester.widgetList<RoomGridCard>(find.byType(RoomGridCard)).map((c) => c.room.roomId).toList();
      expect(
        ids(),
        category ? ['c', 'a', 'b'] : ['a', 'b', 'c'],
        reason: 'Popular preserves its existing audience-ranking tie order; area keeps source order',
      );
      await _tap(tester, find.byKey(ValueKey(category ? 'area-sort-loaded' : 'popular-sort-loaded')));
      await _tap(
        tester,
        find.byKey(ValueKey(category ? 'room-list-option-nameAscending' : 'room-list-option-nameDescending')),
      );
      await _turn(tester);
      expect(ids(), category ? ['a', 'b', 'c'] : ['c', 'b', 'a']);
      expect(site.calls, before);
      expect(tester.takeException(), isNull);
      await captureQaFrame(tester, category ? 'loaded-area-sorted' : 'loaded-popular-sorted');
    });
  }

  for (final category in [false, true]) {
    testWidgets('329 TV ${category ? 'category' : 'popular'} sort is reachable and returns through the grid', (
      tester,
    ) async {
      final site = _Directory();
      await _mount(
        tester,
        category
            ? TvAreaRoomsPage(route: RouteArgs(RoutePath.kAreaRooms, arguments: [site, area]))
            : const TvPopularPane(),
        site,
        tv: true,
      );
      final before = site.calls;
      if (category) {
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'area follow',
          reason: 'The existing grid Up path still returns to the area follow action',
        );
        await _key(tester, LogicalKeyboardKey.arrowRight);
      } else {
        final tabs = tester.state<TvTabBarState>(find.byType(TvTabBar).first)..focusSelected();
        await tester.pump();
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'cell 0',
          reason: 'Sort cannot interrupt the established tabs Down -> grid path',
        );
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(tabs.hasFocus, isTrue);
        await _key(tester, LogicalKeyboardKey.arrowRight);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'tab ${TvPopularPane.allPlatforms}');
        await _key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        category ? 'TV area loaded sort' : 'TV popular loaded sort',
      );
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.select);
      await _turn(tester);
      expect(site.calls, before);
      final keys = tester.widgetList<TvRoomCard>(find.byType(TvRoomCard)).map((c) => c.key).toList();
      expect(keys, [
        for (final room in [site.rooms[1], site.rooms[2], site.rooms[0]]) ValueKey('tv-room-${room.identityKey}'),
      ]);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'cell 0');
      await _key(tester, LogicalKeyboardKey.arrowUp);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        category ? 'area follow' : 'tab ${TvPopularPane.allPlatforms}',
        reason: 'Leaving the grid preserves the pre-sort header/tab destination',
      );
      expect(tester.takeException(), isNull);
      await captureQaFrame(tester, category ? 'loaded-tv-area-sorted' : 'loaded-tv-popular-sorted');
    });
  }

  for (final tv in [false, true]) {
    testWidgets('329 ${tv ? 'TV DPAD' : 'ordinary'} video sorts real entries by author without loading more', (
      tester,
    ) async {
      final source = _Videos();
      await _mount(tester, const PublicVideoCatalogPage(), _Directory(), tv: tv, videos: source);
      expect(source.calls, 1);
      if (tv) {
        final platform = tester.state<TvTabBarState>(find.byType(TvTabBar).first);
        final category = tester.state<TvTabBarState>(find.byType(TvTabBar).at(1));
        expect(platform.hasFocus, isTrue);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(category.hasFocus, isTrue);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'cell 0',
          reason: 'Category Down enters videos directly, without a sort stop',
        );
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(category.hasFocus, isTrue);
        await _key(tester, LogicalKeyboardKey.arrowRight);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'video loaded sort');
        await _key(tester, LogicalKeyboardKey.select);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await _key(tester, LogicalKeyboardKey.arrowDown);
        await _key(tester, LogicalKeyboardKey.select);
      } else {
        await _tap(tester, find.byKey(const ValueKey('video-sort-loaded')));
        expect(find.text('作者名称 A–Z'), findsOneWidget);
        await _tap(tester, find.byKey(const ValueKey('room-list-option-nameAscending')));
      }
      await _turn(tester);
      final keys = tv
          ? tester.widgetList<TvVideoCard>(find.byType(TvVideoCard)).map((w) => w.key).toList()
          : tester.widgetList<ArchiveRecordingTile>(find.byType(ArchiveRecordingTile)).map((w) => w.key).toList();
      expect(keys, [
        for (final item in [source.items[1], source.items[2], source.items[0], source.items[3]])
          ValueKey('catalog-video-${item.key}'),
      ]);
      expect(source.calls, 1);
      expect(source.items.map((v) => v.author), ['Beta', 'Alpha', ' ALPHA ', '']);
      if (tv) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'cell 0');
        await _key(tester, LogicalKeyboardKey.arrowUp);
        expect(tester.state<TvTabBarState>(find.byType(TvTabBar).at(1)).hasFocus, isTrue);
      }
      expect(tester.takeException(), isNull);
      await captureQaFrame(tester, tv ? 'loaded-tv-video-authors' : 'loaded-video-authors');
    });
  }
}
