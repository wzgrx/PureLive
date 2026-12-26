import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/switch_room/room_switch_panel.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/tv/pages/tv_favorites_pane.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/tv_navigation.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';

final class _ControlledSite extends LiveSite {
  @override
  String get id => SiteIds.douyu;

  @override
  String get name => id;

  final List<String> requested = [];
  final Map<String, LiveRoom> rooms = {};
  final Map<String, Completer<void>> gates = {};
  final Map<String, Completer<void>> entered = {};

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    requested.add(roomId);
    final e = entered[roomId];
    if (e != null && !e.isCompleted) e.complete();
    final gate = gates[roomId];
    if (gate != null) await gate.future;
    return rooms[roomId] ??
        LiveRoom(platform: id, roomId: roomId, nick: '主播$roomId', title: '直播间$roomId', liveStatus: LiveStatus.live);
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoom detail}) async => const [
    LivePlayQuality(id: 'hd', quality: '高清'),
  ];

  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async => const [
    'https://example.invalid/live.flv',
  ];
}

LiveRoom _room(String id, {LiveStatus status = LiveStatus.live}) =>
    LiveRoom(platform: SiteIds.douyu, roomId: id, nick: '主播$id', title: '直播间$id', liveStatus: status);

void main() {
  setUpAll(loadStrings);

  test(
    '#323: disabling auto-refresh never triggers implicit full scan and keeps paged refresh immediately usable',
    () async {
      final services = await testServices();
      addTearDown(services.close);

      final site = _ControlledSite();
      final rooms = [for (var i = 1; i <= 10; i++) _room('$i')];
      for (final room in rooms) {
        site.rooms[room.roomId] = room;
        await services.store.follows.add(room);
      }

      await services.store.settings.set(Settings.autoRefreshFavorite, false);
      await services.store.settings.set(Settings.favoritePagingMode, 'on');
      await services.store.settings.set(Settings.refreshFavoriteOnStart, true);
      await services.store.settings.set(Settings.refreshFavoriteOnResume, true);
      await services.store.settings.set(Settings.refreshFavoriteOnReselect, true);
      await services.store.settings.set(Settings.maxConcurrentRefresh, 1);

      final controller = FavoriteController(
        store: services.store,
        refresher: FollowRefresher(sites: SiteRegistry({SiteIds.douyu: () => site})),
      )..start();
      addTearDown(controller.dispose);

      await controller.firstCheck;
      expect(
        site.requested,
        isEmpty,
        reason: 'With autoRefreshFavorite=false and paging enabled, startup must not run an implicit full scan',
      );

      // Resume and reselect must also NOT trigger implicit full scans.
      HomeSignals.resumedAfterBackground.value = (HomeMenu.favorites, 1);
      HomeSignals.favoritesReselected.value++;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(site.requested, isEmpty);

      // Toggling autoRefreshFavorite off with a live-open rule must NEVER trigger refreshAll.
      await services.store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'rule-1', target: rooms.first));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      site.requested.clear();
      await services.store.settings.set(Settings.autoRefreshFavorite, true);
      await services.store.settings.set(Settings.autoRefreshFavorite, false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(site.requested.toSet().length, lessThanOrEqualTo(1));

      // Manual paged refresh (page 2: rooms 3 & 4) runs cleanly and exclusively for those 2 rooms.
      site.requested.clear();
      final outcome = await controller.refreshExact([rooms[2], rooms[3]]);
      expect(outcome.cancelled, isFalse);
      expect(site.requested.toSet(), {'3', '4'});

      // Even if an automatic full refresh is in flight when the user triggers paged refresh
      // or disables auto-refresh, paged refresh preempts it immediately instead of blocking.
      await services.store.settings.set(Settings.autoRefreshFavorite, true);
      site.requested.clear();
      final gate1 = Completer<void>();
      final entered1 = Completer<void>();
      site.gates['1'] = gate1;
      site.entered['1'] = entered1;

      // Trigger a cancellable auto-full pass via resume (allowed while autoRefreshFavorite=true).
      HomeSignals.resumedAfterBackground.value = (HomeMenu.favorites, 2);
      await entered1.future;

      // Now disable auto-refresh and invoke manual paged refresh for room 9 & 10.
      await services.store.settings.set(Settings.autoRefreshFavorite, false);
      gate1.complete();
      site.gates.clear();

      final paged = await controller.refreshExact([rooms[8], rooms[9]]);
      expect(paged.cancelled, isFalse);
      expect(paged.attemptedKeys, containsAll([rooms[8].identityKey, rooms[9].identityKey]));
    },
  );

  testWidgets(
    '#285: TV favorites progress bar reports determinate checked/total progress and brief completion state',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final site = _ControlledSite();
      final sites = SiteRegistry({SiteIds.douyu: () => site});
      late FavoriteController controller;
      final services = (await tester.runAsync(() async {
        final services = await testServices();
        await services.store.settings.set(Settings.refreshFavoriteOnStart, false);
        await services.store.settings.set(Settings.maxConcurrentRefresh, 1);
        for (var i = 1; i <= 4; i++) {
          final room = _room('$i');
          site.rooms[room.roomId] = room;
          await services.store.follows.add(room);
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

      final scheme = ColorScheme.fromSeed(seedColor: LiveTheme.brandBlue, brightness: Brightness.dark);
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
          child: MaterialApp(
            theme: ThemeData(colorScheme: scheme),
            home: TvTheme(
              palette: TvPalette.of(scheme),
              child: const Scaffold(body: TvFavoritesPane()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Pause at the 3rd room in controller.rooms order so checked == 2/4 (0.5 determinate progress).
      final thirdRoomId = controller.rooms[2].roomId;
      final gate3 = Completer<void>();
      final entered3 = Completer<void>();
      site.gates[thirdRoomId] = gate3;
      site.entered[thirdRoomId] = entered3;
      addTearDown(() {
        if (!gate3.isCompleted) gate3.complete();
      });

      // Run refreshAll without awaiting completion yet; pump microtasks until room 3 enters its gate.
      final refreshFuture = controller.refreshAll(alert: false);
      for (var i = 0; i < 20 && !entered3.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(entered3.isCompleted, isTrue);
      await tester.pump();

      final busyBarMid = find.byKey(const ValueKey('tv-tabs-busy'));
      expect(busyBarMid, findsOneWidget);
      final midIndicator = tester.widget<LinearProgressIndicator>(busyBarMid);
      expect(
        midIndicator.value,
        isNotNull,
        reason: 'TV favorites progress bar must be determinate, not infinite buffering',
      );
      expect(midIndicator.value, closeTo(0.5, 0.01));
      expect(find.byKey(const ValueKey('tv-favorites-refresh-progress')), findsOneWidget);
      expect(find.text('2/4'), findsOneWidget);

      // Let remaining rooms finish; verify brief 100% completion state before hiding.
      var finished = false;
      unawaited(refreshFuture.whenComplete(() => finished = true));
      gate3.complete();
      for (var i = 0; i < 30 && !finished; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        if (!finished) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        }
      }
      expect(finished, isTrue);
      await tester.pump();

      final completedBar = find.byKey(const ValueKey('tv-tabs-busy'));
      expect(completedBar, findsOneWidget, reason: 'Completed progress state should stay visible briefly');
      expect(tester.widget<LinearProgressIndicator>(completedBar).value, 1.0);
      expect(find.text('4/4'), findsOneWidget);

      // After completionHold expires, the progress indicator clears cleanly.
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const ValueKey('tv-tabs-busy')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    '#285: auto-refresh discovering newly-live followed rooms syncs immediately into TV live room playlist and RoomSwitchPanel',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final site = _ControlledSite();
      final roomA = _room('100');
      final roomBOffline = _room('200', status: LiveStatus.offline);
      final roomBLive = _room('200');
      site.rooms['100'] = roomA;
      site.rooms['200'] = roomBOffline;
      final sites = SiteRegistry({SiteIds.douyu: () => site});

      late FavoriteController favoriteController;
      final services = (await tester.runAsync(() async {
        final services = await testServices();
        await services.store.settings.set(Settings.refreshFavoriteOnStart, false);
        await services.store.follows.add(roomA);
        await services.store.follows.add(roomBOffline);
        favoriteController = FavoriteController(
          store: services.store,
          refresher: FollowRefresher(sites: sites),
        )..start();
        await favoriteController.firstCheck;
        return services;
      }))!;
      addTearDown(() async {
        RoomSwitchPanel.follows = null;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 6));
        favoriteController.dispose();
        await tester.runAsync(services.close);
      });

      final scheme = ColorScheme.fromSeed(seedColor: LiveTheme.brandBlue, brightness: Brightness.dark);

      // Part A: TV live room opened from live follows (syncFollows: true).
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            sitesProvider.overrideWithValue(sites),
            playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(FakeEngine())),
            favoriteControllerProvider.overrideWithValue(favoriteController),
          ],
          child: MaterialApp(
            theme: ThemeData(colorScheme: scheme),
            home: TvTheme(
              palette: TvPalette.of(scheme),
              child: TvLivePlayPage(
                route: RouteArgs(
                  RoutePath.kLivePlay,
                  arguments: TvRoomArgs(room: roomA, playlist: [roomA], syncFollows: true),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final tvState = tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage));
      expect(tvState.playlist.map((r) => r.roomId), ['100']);

      Future<void> runAsyncWork(Future<void> Function() work) async {
        var done = false;
        unawaited(work().whenComplete(() => done = true));
        for (var i = 0; i < 40 && !done; i++) {
          await tester.pump(const Duration(milliseconds: 10));
          if (!done) await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        }
        expect(done, isTrue);
      }

      // Simulate background/auto-refresh discovering roomB just went live.
      site.rooms['200'] = roomBLive;
      await runAsyncWork(() => favoriteController.refreshAll(visible: false, alert: false));
      for (var i = 0; i < 25 && tvState.playlist.length < 2; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }

      expect(
        tvState.playlist.map((r) => r.roomId).toList(),
        containsAll(['100', '200']),
        reason: 'Newly-live followed room must sync into active TV live room switcher without exiting',
      );
      expect(tvState.playlist[tvState.index].roomId, '100', reason: 'Current playing room must remain unchanged');

      // Part B: Mobile/Desktop RoomSwitchPanel reflects newly-live followed room immediately too.
      final roomController = LiveRoomController(
        room: roomA,
        site: site,
        session: fakeSession(FakeEngine()),
        danmaku: FakeDanmaku(),
        danmakuSupported: false,
        store: services.store,
      );
      addTearDown(roomController.dispose);
      RoomSwitchPanel.follows = FollowsRefresher(
        refresh: () async {
          await favoriteController.refreshAll(visible: false, alert: false);
          return favoriteController.lastFailed;
        },
        lastRefreshedAt: () => favoriteController.lastFullRefreshAt,
        changes: favoriteController,
      );

      final roomC = _room('300', status: LiveStatus.offline);
      await runAsyncWork(() => services.store.follows.add(roomC));
      site.rooms['300'] = roomC;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('room-switch-scope'),
          overrides: [appServicesProvider.overrideWithValue(services), sitesProvider.overrideWithValue(sites)],
          child: MaterialApp(
            theme: const LiveTheme().dark,
            home: Scaffold(
              body: RoomSwitchPanel(controller: roomController, onPick: (_, _) {}, onClose: () {}),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
      expect(find.text('主播300'), findsNothing);

      // Background refresh sees roomC go live -> RoomSwitchPanel updates immediately.
      site.rooms['300'] = _room('300');
      await runAsyncWork(() => favoriteController.refreshAll(visible: false, alert: false));
      for (var i = 0; i < 25 && find.text('主播300').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(find.text('主播300'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
