import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/favorite_page.dart';
import 'package:pure_live/features/favorite/favorite_refresh_scope.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/shared/rooms/paging.dart';

import '../../support.dart';
import 'follow_refresh_qa.dart';

LiveRoom _room(String platform, String id) =>
    LiveRoom(platform: platform, roomId: id, title: 'Room $id', nick: 'Anchor $id', liveStatus: LiveStatus.live);

final class _Site extends LiveSite {
  new(this.id);
  @override
  final String id;
  @override
  String get name => id;
  final requested = <String>[];
  final details = <String, LiveRoom>{};
  final gates = <String, Completer<LiveRoom>>{};
  void Function(String)? onRequest;
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) {
    requested.add(roomId);
    onRequest?.call(roomId);
    return gates[roomId]?.future ?? Future.syncValue(details[roomId] ?? _room(id, roomId));
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFollowRefreshQaFonts);
  test('startup and reselect automatic toggles retain independent explicit semantics', () async {
    final services = await testServices();
    final site = _Site(SiteIds.douyu);
    final controller = FavoriteController(
      store: services.store,
      refresher: FollowRefresher(sites: SiteRegistry({SiteIds.douyu: () => site})),
    );
    addTearDown(() async {
      controller.dispose();
      await services.close();
    });
    await services.store.settings.set(Settings.refreshFavoriteOnStart, false);
    await services.store.settings.set(Settings.refreshFavoriteOnReselect, false);
    await services.store.follows.add(_room(SiteIds.douyu, '1'));
    controller.start();
    await controller.firstCheck;
    expect(site.requested, isEmpty);
    HomeSignals.favoritesReselected.value++;
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(site.requested, isEmpty);
    await services.store.settings.set(Settings.refreshFavoriteOnReselect, true);
    HomeSignals.favoritesReselected.value++;
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(site.requested, ['1']);
  });
  test('disabling full startup still verifies explicit live-rule targets without scanning follows', () async {
    final services = await testServices();
    final site = _Site(SiteIds.douyu);
    final controller = FavoriteController(
      store: services.store,
      refresher: FollowRefresher(sites: SiteRegistry({SiteIds.douyu: () => site})),
    );
    addTearDown(() async {
      controller.dispose();
      await controller.verifiedObservationsSettled();
      await services.close();
    });
    await services.store.settings.set(Settings.refreshFavoriteOnStart, false);
    await services.store.follows.add(_room(SiteIds.douyu, '1'));
    await services.store.follows.add(_room(SiteIds.douyu, '2'));
    await services.store.roomLiveOpen.put(
      RoomLiveOpenRule.room(id: 'only_watched', target: _room(SiteIds.douyu, 'watched')),
    );
    controller.start();
    await controller.firstCheck;
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(site.requested, isNotEmpty);
    expect(site.requested.toSet(), {'watched'});
    expect(site.requested, hasLength(1));
  });

  test('scope resolution unions tags and intersects literal query without broadening missing references', () {
    final a = LiveRoom(platform: SiteIds.douyu, roomId: '1', title: 'a.*b', liveStatus: LiveStatus.live);
    final b = LiveRoom(platform: SiteIds.huya, roomId: '2', title: 'ordinary', liveStatus: LiveStatus.live);
    final context = FollowRefreshContext(
      follows: [a, b],
      tags: const [
        StoreTag(id: 'A', name: 'A'),
        StoreTag(id: 'B', name: 'B'),
      ],
      assignments: {
        a.identityKey: ['A', 'B'],
        b.identityKey: ['B'],
      },
      views: const [],
    );
    expect(
      resolveFollowRefreshContext(
        context,
        FollowRefreshScope.filter(tags: ['A', 'B']),
      )?.map((room) => room.identityKey),
      [a.identityKey, b.identityKey],
    );
    expect(
      resolveFollowRefreshContext(
        context,
        FollowRefreshScope.filter(tags: ['A', 'B'], query: '.*'),
      )?.map((room) => room.identityKey),
      [a.identityKey],
    );
    expect(resolveFollowRefreshContext(context, FollowRefreshScope.filter(tags: ['missing'])), isNull);
    expect(resolveFollowRefreshContext(context, const FollowRefreshScope.view('missing', 1)), isNull);
    expect(
      resolveFollowRefreshContext(
        context,
        FollowRefreshScope.keys([a.identityKey, 'huya:history-only']),
      )?.map((room) => room.identityKey),
      [a.identityKey],
    );
  });

  test('meta-only external writes cannot trigger unrelated full follows scans', () async {
    final dir = await Directory.systemTemp.createTemp('purelive-follow-refresh-meta-');
    final first = await LiveStore.open(dir, cipher: FakeCipher());
    final second = await LiveStore.open(dir, cipher: FakeCipher());
    addTearDown(() async {
      await first.close();
      await second.close();
      await dir.delete(recursive: true);
    });
    await review323MetaOnlyExternalChangeDoesNotStartFullRefresh(first, second, DateTime.utc(2026, 12, 4, 12));
  });

  testWidgets('issue323 desktop page refresh requests exactly the two rooms on page two', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final site = _Site(SiteIds.douyu);
    final sites = SiteRegistry({SiteIds.douyu: () => site});
    late FavoriteController controller;
    final services = (await tester.runAsync(() async {
      final services = await testServices();
      await services.store.settings.set(Settings.pageDefaultSize, 2);
      for (var index = 1; index <= 5; index++) {
        await services.store.follows.add(_room(SiteIds.douyu, '$index'));
      }
      controller = FavoriteController(
        store: services.store,
        refresher: FollowRefresher(sites: sites),
      )..start();
      await controller.firstCheck;
      return services;
    }))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(sites),
          favoriteControllerProvider.overrideWith((ref) {
            ref.onDispose(controller.dispose);
            return controller;
          }),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            builder: followRefreshQaFrame,
            theme: LiveTheme(primaryColor: LiveTheme.brandBlue, fontFamily: followRefreshQaFont).light,
            home: const FavoritePage(route: RouteArgs(RoutePath.kFavorite)),
          ),
        ),
      ),
    );
    await _settle(tester);
    final pager = find.byType(PaginationBar).hitTestable();
    expect(pager, findsOneWidget);
    await tester.tap(find.descendant(of: pager, matching: find.byKey(const ValueKey('pager-page-2'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('douyu:3')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:4')), findsOneWidget);
    site.requested.clear();
    expect(find.descendant(of: pager, matching: find.widgetWithText(OutlinedButton, i18n('refresh'))), findsNothing);
    final refresh = find.byKey(const ValueKey('favorite-refresh-tools'));
    await tester.ensureVisible(refresh);
    await tester.pumpAndSettle();
    await tester.tap(refresh);
    await _settle(tester);
    expect(site.requested.toSet(), {'3', '4'});
    expect(site.requested, hasLength(2));
  });

  testWidgets('issue323 explicit phone pagination refresh stays inside the visible page', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final site = _Site(SiteIds.douyu);
    final sites = SiteRegistry({SiteIds.douyu: () => site});
    late FavoriteController controller;
    final services = (await tester.runAsync(() async {
      final services = await testServices();
      await services.store.settings.set(Settings.pageDefaultSize, 2);
      await services.store.settings.set(Settings.favoritePagingMode, 'on');
      await services.store.settings.set(Settings.favoritePageSize, 2);
      for (var index = 1; index <= 5; index++) {
        await services.store.follows.add(_room(SiteIds.douyu, '$index'));
      }
      controller = FavoriteController(
        store: services.store,
        refresher: FollowRefresher(sites: sites),
      )..start();
      await controller.firstCheck;
      return services;
    }))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(sites),
          favoriteControllerProvider.overrideWith((ref) {
            ref.onDispose(controller.dispose);
            return controller;
          }),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            builder: followRefreshQaFrame,
            theme: LiveTheme(primaryColor: LiveTheme.brandBlue, fontFamily: followRefreshQaFont).light,
            home: const FavoritePage(route: RouteArgs(RoutePath.kFavorite)),
          ),
        ),
      ),
    );
    await _settle(tester);
    final pager = find.byType(PaginationBar).hitTestable();
    expect(pager, findsOneWidget);
    await tester.ensureVisible(find.descendant(of: pager, matching: find.byKey(const ValueKey('pager-page-2'))));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: pager, matching: find.byKey(const ValueKey('pager-page-2'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('douyu:3')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:4')), findsOneWidget);
    site.requested.clear();
    expect(find.descendant(of: pager, matching: find.widgetWithText(OutlinedButton, i18n('refresh'))), findsNothing);
    final refresh = find.byKey(const ValueKey('favorite-refresh-tools'));
    await tester.ensureVisible(refresh);
    await tester.pumpAndSettle();
    await tester.tap(refresh);
    await _settle(tester);
    expect(site.requested.toSet(), {'3', '4'});
    expect(site.requested, hasLength(2));
    await captureFollowRefreshQa(tester, 'phone-page-two');
  });

  testWidgets('issue323 automatic page refresh requests only the new page after an explicit turn', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final site = _Site(SiteIds.douyu);
    final sites = SiteRegistry({SiteIds.douyu: () => site});
    late FavoriteController controller;
    final services = (await tester.runAsync(() async {
      final services = await testServices();
      await services.store.settings.set(Settings.pageDefaultSize, 2);
      await services.store.settings.set(Settings.favoritePagingMode, 'on');
      await services.store.settings.set(Settings.refreshFavoriteOnPageChange, true);
      await services.store.settings.set(Settings.favoritePageSize, 2);
      for (var index = 1; index <= 5; index++) {
        await services.store.follows.add(_room(SiteIds.douyu, '$index'));
      }
      controller = FavoriteController(
        store: services.store,
        refresher: FollowRefresher(sites: sites),
      )..start();
      await controller.firstCheck;
      return services;
    }))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(sites),
          favoriteControllerProvider.overrideWith((ref) {
            ref.onDispose(controller.dispose);
            return controller;
          }),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            builder: followRefreshQaFrame,
            theme: LiveTheme(primaryColor: LiveTheme.brandBlue, fontFamily: followRefreshQaFont).light,
            home: const FavoritePage(route: RouteArgs(RoutePath.kFavorite)),
          ),
        ),
      ),
    );
    await _settle(tester);
    final pager = find.byType(PaginationBar).hitTestable();
    expect(pager, findsOneWidget);
    site.requested.clear();
    await tester.ensureVisible(find.descendant(of: pager, matching: find.byKey(const ValueKey('pager-page-2'))));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: pager, matching: find.byKey(const ValueKey('pager-page-2'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('douyu:3')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:4')), findsOneWidget);
    await _settle(tester);
    expect(site.requested.toSet(), {'3', '4'});
    expect(site.requested, hasLength(2));
  });

  testWidgets('issue323 saved keyword view filters pages and deletion never falls back to all', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final site = _Site(SiteIds.douyu);
    final sites = SiteRegistry({SiteIds.douyu: () => site});
    late FavoriteController controller;
    final services = (await tester.runAsync(() async {
      final services = await testServices();
      await services.store.settings.set(Settings.pageDefaultSize, 2);
      final samples = [
        LiveRoom(platform: SiteIds.douyu, roomId: '1', title: '美食分享', nick: '甲', liveStatus: LiveStatus.live),
        LiveRoom(platform: SiteIds.douyu, roomId: '2', title: '舞蹈练习', nick: '乙', liveStatus: LiveStatus.live),
        LiveRoom(platform: SiteIds.douyu, roomId: '3', title: '美食与生活', nick: '丙', liveStatus: LiveStatus.live),
      ];
      for (final room in samples) {
        site.details[room.roomId] = room;
        await services.store.follows.add(room);
      }
      await services.store.followRefresh.saveView(FollowRefreshView(id: 'food_view', name: '美食', query: '美食'));

      controller = FavoriteController(
        store: services.store,
        refresher: FollowRefresher(sites: sites),
      )..start();
      await controller.firstCheck;
      return services;
    }))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(sites),
          favoriteControllerProvider.overrideWith((ref) {
            ref.onDispose(controller.dispose);
            return controller;
          }),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            builder: followRefreshQaFrame,
            theme: LiveTheme(primaryColor: LiveTheme.brandBlue, fontFamily: followRefreshQaFont).light,
            home: const FavoritePage(route: RouteArgs(RoutePath.kFavorite)),
          ),
        ),
      ),
    );
    await _settle(tester);
    site.requested.clear();
    final chip = find.byKey(const ValueKey('favorite-view-food_view'));
    expect(chip, findsOneWidget);
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('douyu:1')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:3')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:2')), findsNothing);
    expect(site.requested, isEmpty, reason: 'A classification preview never triggers network by default');
    await captureFollowRefreshQa(tester, 'desktop-saved-view');
    await tester.runAsync(() => services.store.followRefresh.removeView('food_view'));
    await _settle(tester);
    expect(controller.viewId, 'food_view');
    expect(controller.selectedViewAvailable, isFalse);
    expect(find.byKey(const ValueKey('favorite-view-unavailable')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:2')), findsNothing);
    expect(site.requested, isEmpty);
  });

  testWidgets('issue323 category automatic refresh remains limited to the chosen saved view', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final site = _Site(SiteIds.douyu);
    final sites = SiteRegistry({SiteIds.douyu: () => site});
    late FavoriteController controller;
    final services = (await tester.runAsync(() async {
      final services = await testServices();
      await services.store.settings.set(Settings.pageDefaultSize, 2);
      await services.store.settings.set(Settings.refreshFavoriteOnCategoryChange, true);
      final samples = [
        LiveRoom(platform: SiteIds.douyu, roomId: '1', title: '美食分享', nick: '甲', liveStatus: LiveStatus.live),
        LiveRoom(platform: SiteIds.douyu, roomId: '2', title: '舞蹈练习', nick: '乙', liveStatus: LiveStatus.live),
        LiveRoom(platform: SiteIds.douyu, roomId: '3', title: '美食与生活', nick: '丙', liveStatus: LiveStatus.live),
      ];
      for (final room in samples) {
        site.details[room.roomId] = room;
        await services.store.follows.add(room);
      }
      await services.store.followRefresh.saveView(FollowRefreshView(id: 'food_view', name: '美食', query: '美食'));

      controller = FavoriteController(
        store: services.store,
        refresher: FollowRefresher(sites: sites),
      )..start();
      await controller.firstCheck;
      return services;
    }))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final strings = (await tester.runAsync(loadStrings))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(sites),
          favoriteControllerProvider.overrideWith((ref) {
            ref.onDispose(controller.dispose);
            return controller;
          }),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            builder: followRefreshQaFrame,
            theme: LiveTheme(primaryColor: LiveTheme.brandBlue, fontFamily: followRefreshQaFont).light,
            home: const FavoritePage(route: RouteArgs(RoutePath.kFavorite)),
          ),
        ),
      ),
    );
    await _settle(tester);
    site.requested.clear();
    final chip = find.byKey(const ValueKey('favorite-view-food_view'));
    expect(chip, findsOneWidget);
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('douyu:1')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:3')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:2')), findsNothing);
    await _settle(tester);
    expect(site.requested.toSet(), {'1', '3'});
    site.requested.clear();
    await tester.runAsync(() => services.store.followRefresh.removeView('food_view'));
    await _settle(tester);
    expect(controller.viewId, 'food_view');
    expect(controller.selectedViewAvailable, isFalse);
    expect(find.byKey(const ValueKey('favorite-view-unavailable')), findsOneWidget);
    expect(find.byKey(const ValueKey('douyu:2')), findsNothing);
    expect(site.requested, isEmpty);
  });

  test('issue323 a busy pass never covers a disjoint queued refresh scope', () async {
    final services = await testServices();
    final a = _Site(SiteIds.douyu);
    final b = _Site(SiteIds.huya);
    final sites = SiteRegistry({SiteIds.douyu: () => a, SiteIds.huya: () => b});
    final controller = FavoriteController(
      store: services.store,
      refresher: FollowRefresher(sites: sites),
    );
    addTearDown(() async {
      controller.dispose();
      await services.close();
    });
    await services.store.follows.add(_room(SiteIds.douyu, '1'));
    await services.store.follows.add(_room(SiteIds.huya, '2'));
    controller.start();
    await controller.firstCheck;
    a.requested.clear();
    b.requested.clear();
    final aStarted = Completer<void>();
    final bStarted = Completer<void>();
    a.gates['1'] = Completer<LiveRoom>();
    b.gates['2'] = Completer<LiveRoom>();
    a.onRequest = (_) {
      if (!aStarted.isCompleted) aStarted.complete();
    };
    b.onRequest = (_) {
      if (!bStarted.isCompleted) bStarted.complete();
    };
    final first = controller.refreshVisible(platform: SiteIds.douyu);
    await aStarted.future.timeout(const Duration(seconds: 5));
    var secondFinished = false;
    final second = controller.refreshExact([_room(SiteIds.huya, '2')]).then((_) => secondFinished = true);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(b.requested, isEmpty);
    expect(secondFinished, isFalse);
    a.gates['1']!.complete(_room(SiteIds.douyu, '1'));
    await first;
    await bStarted.future.timeout(const Duration(seconds: 5));
    expect(secondFinished, isFalse, reason: 'completion of scope A cannot finish scope B');
    b.gates['2']!.complete(_room(SiteIds.huya, '2'));
    await second;
    expect(secondFinished, isTrue);
    expect(b.requested, ['2']);
  });
  test('review323 exact bypass cannot join a target skipped by the preceding cooldown pass', () async {
    final clock = DateTime.utc(2026, 12, 4, 12);
    final services = await testServices(now: () => clock);
    final a = _Site(SiteIds.douyu);
    final b = _Site(SiteIds.huya);
    final sites = SiteRegistry({SiteIds.douyu: () => a, SiteIds.huya: () => b});
    final refresher = FollowRefresher(sites: sites, now: () => clock);
    final controller = FavoriteController(store: services.store, refresher: refresher, now: () => clock);
    addTearDown(() async {
      controller.dispose();
      await services.close();
    });
    final roomA = _room(SiteIds.douyu, '1');
    final roomB = _room(SiteIds.huya, '2');
    await services.store.follows.add(roomA);
    await services.store.follows.add(roomB);
    controller.start();
    await controller.firstCheck;

    final failureStarted = Completer<void>();
    b.gates['2'] = Completer<LiveRoom>();
    b.onRequest = (_) {
      if (!failureStarted.isCompleted) failureStarted.complete();
    };
    final seed = refresher.refresh([roomB], concurrency: 1, bypassCooldown: true);
    await failureStarted.future.timeout(const Duration(seconds: 5));
    b.gates['2']!.completeError(StateError('synthetic failed metadata request'));
    expect((await seed).failed, 1);
    b.gates.remove('2');
    b.onRequest = null;
    a.requested.clear();
    b.requested.clear();

    final started = Completer<void>();
    a.gates['1'] = Completer<LiveRoom>();
    a.onRequest = (_) {
      if (!started.isCompleted) started.complete();
    };
    final previous = controller.refreshAll(visible: false, bypassCooldown: false);
    await started.future.timeout(const Duration(seconds: 5));
    expect(b.requested, isEmpty, reason: 'The old pass respects B failure cooldown.');
    final exact = controller.refreshExact([roomB]);
    await Future<void>.delayed(const Duration(seconds: 1));
    a.gates['1']!.complete(roomA);
    await previous;
    final result = await exact;
    expect(b.requested, [
      '2',
    ], reason: 'The new exact request explicitly bypasses cooldown; old prepared keys are not actual coverage.');
    expect(result.attemptedKeys, {roomB.identityKey});
    expect(result.persisted, isTrue);
    expect(result.cancelled, isFalse);
  });
}

Future<void> review323MetaOnlyExternalChangeDoesNotStartFullRefresh(
  LiveStore first,
  LiveStore second,
  DateTime clock,
) async {
  final at = clock.toUtc();
  final room = _room(SiteIds.douyu, 'review-meta-room');
  await first.settings.set(Settings.refreshFavoriteOnStart, true);
  await first.settings.set(Settings.autoRefreshFavorite, false);
  await first.follows.add(room);
  await first.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'review-live-rule', target: room));
  final site = _Site(SiteIds.douyu);
  final controller = FavoriteController(
    store: first,
    refresher: FollowRefresher(sites: SiteRegistry({SiteIds.douyu: () => site}), now: () => at),
    now: () => at,
  );
  try {
    controller.start();
    await controller.firstCheck;
    await controller.verifiedObservationsSettled();
    await Future<void>.delayed(const Duration(seconds: 1));
    site.requested.clear();
    await FollowRefreshStore(second.database)
        .saveView(FollowRefreshView(id: 'review_metadata_view', name: 'Only metadata', query: 'alpha'));
    expect(await first.syncExternal(), isTrue);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(
      site.requested,
      isEmpty,
      reason: 'A peer view/job/lease metadata write must not turn into an unrelated full follow scan through unchanged tag snapshots.',
    );
    final tag = (await second.tags.add('Meaningful tag'))!;
    await second.tags.setTagsOf(room, [tag.id]);
    expect(await first.syncExternal(), isTrue);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(
      site.requested,
      isNotEmpty,
      reason: 'Real tag membership changes must still verify the existing live-open targets.',
    );
  } finally {
    controller.dispose();
    await controller.backgroundSettled();
    await controller.verifiedObservationsSettled();
  }
}
