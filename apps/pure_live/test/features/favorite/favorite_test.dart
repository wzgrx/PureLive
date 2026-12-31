import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/favorite_page.dart';
import 'package:pure_live/features/favorite/favorite_rules.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';
import 'package:pure_live/shared/rooms/room_live_alert.dart';

import '../../qa_capture.dart';
import '../../scroll_support.dart';
import '../../support.dart';

/// A platform that answers from [details] (a missing room fails) and
/// counts its requests.
final class FakeSite extends LiveSite {
  new(this.id, this.details, {this.delay});

  @override
  final String id;

  @override
  String get name => id;

  final Map<String, LiveRoom> details;
  final Duration? delay;
  final List<String> requested = [];
  int _active = 0;
  int maxActive = 0;

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    requested.add(roomId);
    _active++;
    if (_active > maxActive) maxActive = _active;
    try {
      if (delay case final delay?) await Future<void>.delayed(delay);
      return details[roomId] ?? (throw StateError('no room $roomId'));
    } finally {
      _active--;
    }
  }
}

final class PartialBatchSite extends FakeSite implements LiveSiteFollowBatchRefresher {
  new(super.id, super.details);

  @override
  Future<Map<String, LiveRoom>> refreshFollowBatch(List<LiveRoom> rooms) async => {
    'bilibili:1': room(id, '1', status: LiveStatus.live),
    'bilibili:2': room(id, '99', status: LiveStatus.offline),
  };
}

final class UidBatchSite extends FakeSite implements LiveSiteFollowBatchRefresher {
  new()
    : super('bilibili', {
        for (final id in ['1', '2'])
          id: LiveRoom(platform: 'bilibili', roomId: id, userId: '10$id', liveStatus: LiveStatus.live),
      });
  final batchUids = <List<String?>>[];
  @override
  Future<Map<String, LiveRoom>> refreshFollowBatch(List<LiveRoom> rooms) async {
    batchUids.add(rooms.map((room) => room.userId).toList());
    if (rooms.any((room) => room.userId == null || room.userId!.isEmpty)) return {};
    return {for (final room in rooms) room.identityKey: details[room.roomId]!};
  }
}

final class _FullBatchSite extends FakeSite implements LiveSiteFollowBatchRefresher, LiveSiteFollowBatchPolicy {
  new(int count) : super('soop', {for (var i = 0; i < count; i++) '$i': room('soop', '$i', status: LiveStatus.live)});
  final List<int> batchSizes = [];
  @override
  int? get maxFollowBatchSize => null;
  @override
  Future<Map<String, LiveRoom>> refreshFollowBatch(List<LiveRoom> rooms) async {
    batchSizes.add(rooms.length);
    return {for (final room in rooms) room.identityKey: details[room.roomId]!};
  }
}

LiveRoom room(
  String platform,
  String id, {
  String nick = '',
  String title = '',
  LiveStatus? status,
  String popularity = '',
  LiveRestriction? restriction,
}) => LiveRoom(
  platform: platform,
  roomId: id,
  nick: nick,
  title: title,
  liveStatus: status,
  popularity: popularity,
  restriction: restriction,
);

Future<LiveStore> memoryStore() => LiveStore.memory(cipher: FakeCipher());

const _order = FollowOrder(preferRealOnline: false, realOnlinePlatforms: {}, tags: []);

void main() {
  group('rules', () {
    test('issue231: untagged filter keeps matching unassigned rooms instead of returning an empty grid', () {
      final rooms = [
        room('douyu', '1', status: LiveStatus.live),
        room('douyu', '2', status: LiveStatus.live),
        room('huya', '3', status: LiveStatus.live),
      ];
      final shown = roomsOf(
        rooms,
        group: FollowGroup.live,
        platform: 'douyu',
        tagId: untaggedTag,
        assignments: {
          'douyu:1': ['t1'],
        },
        order: const FollowOrder(
          preferRealOnline: false,
          realOnlinePlatforms: {},
          tags: [StoreTag(id: 't1', name: 'A')],
        ),
      );
      expect(shown.map((r) => r.roomId), ['2']);
    });

    test('issue231: tag counts respect the status/platform and ignore duplicate or deleted assignments', () {
      final a = room('douyu', '1', status: LiveStatus.live);
      final summary = tagSummaryOf(
        [a, a, room('douyu', '2', status: LiveStatus.live), room('huya', '3', status: LiveStatus.live)],
        group: FollowGroup.live,
        platform: 'douyu',
        tags: const [
          StoreTag(id: 't1', name: 'A'),
          StoreTag(id: 't2', name: 'B'),
        ],
        assignments: {
          'douyu:1': ['t1', 't1', 'deleted'],
          'douyu:2': ['deleted'],
          'huya:3': ['t2'],
        },
      );
      expect(summary.counts, {allTags: 2, untaggedTag: 1, 't1': 1});
      expect(summary.tags.map((t) => t.id), ['t1']);
    });

    test('tabs: live (restricted too), playable replays, everything else offline (UPGRADES 1-1, 3-1)', () {
      expect(groupOf(room('bilibili', '1', status: LiveStatus.live)), FollowGroup.live);
      expect(
        groupOf(room('tiktok', '2', status: LiveStatus.live, restriction: LiveRestriction.paid)),
        FollowGroup.live,
      );
      expect(groupOf(room('weibo', '3', status: LiveStatus.replay)), FollowGroup.replay);
      expect(
        groupOf(room('huya', '4', status: LiveStatus.replay, restriction: LiveRestriction.unplayable)),
        FollowGroup.offline,
      );
      expect(groupOf(room('bilibili', '5', status: LiveStatus.carousel)), FollowGroup.offline);
      expect(groupOf(room('douyu', '6', status: LiveStatus.unknown)), FollowGroup.offline);
      // A retired platform's stored "live" is stale: it can no longer be checked.
      expect(groupOf(room('huajiao', '7', status: LiveStatus.live)), FollowGroup.offline);
    });

    test('platforms: the platform list order, then the others, retired last; only platforms with follows', () {
      final rooms = [room('huajiao', 'a'), room('huya', 'b'), room('douyu', 'c'), room('bilibili', 'd')];
      expect(platformTabs(rooms, ['douyu', 'huya']), ['all', 'douyu', 'huya', 'bilibili', 'huajiao']);
    });

    test('live follows by audience (tag rank first with a tag), offline in the user order, tag filter', () {
      final rooms = [
        room('douyu', 'small', status: LiveStatus.live, popularity: '10'),
        room('douyu', 'off2', status: LiveStatus.offline),
        room('douyu', 'big', status: LiveStatus.live, popularity: '9000'),
        room('douyu', 'off1', status: LiveStatus.offline),
      ];
      List<String> ids(FollowGroup group, {String tag = allTags, Map<String, List<String>> tags = const {}}) => [
        for (final r in roomsOf(rooms, group: group, platform: 'all', tagId: tag, assignments: tags, order: _order))
          r.roomId,
      ];
      expect(ids(FollowGroup.live), ['big', 'small']);
      expect(ids(FollowGroup.offline), ['off2', 'off1']);
      final assignments = {
        'douyu:small': ['t1'],
        'douyu:off1': ['t2'],
      };
      expect(ids(FollowGroup.live, tag: 't1', tags: assignments), ['small']);
      expect(
        tagsOf(
          rooms,
          group: FollowGroup.offline,
          platform: 'all',
          tags: const [
            StoreTag(id: 't1', name: 'A'),
            StoreTag(id: 't2', name: 'B'),
          ],
          assignments: assignments,
        ).map((tag) => tag.id),
        ['t2'],
      );
      expect(groupCounts(rooms, 'douyu'), {FollowGroup.live: 2, FollowGroup.replay: 0, FollowGroup.offline: 2});
    });
  });

  group('refresh', () {
    test('issue221: old follows acquire UIDs once and the reopened SQLite store uses the next batch', () async {
      final directory = await Directory.systemTemp.createTemp('purelive-uid-refresh-');
      var store = await LiveStore.open(directory, cipher: FakeCipher());
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      for (final id in ['1', '2']) {
        await store.follows.add(LiveRoom(platform: 'bilibili', roomId: id));
      }
      final site = UidBatchSite();
      final refresher = FollowRefresher(sites: SiteRegistry({'bilibili': () => site}));
      final first = await refresher.refresh(await store.follows.all(), concurrency: 2);
      expect(first.failed, 0);
      expect(site.requested, unorderedEquals(['1', '2']));
      await store.follows.update(first.rooms);
      await store.close();
      store = await LiveStore.open(directory, cipher: FakeCipher());
      expect((await store.follows.all()).map((room) => room.userId), ['101', '102']);
      final second = await refresher.refresh(await store.follows.all(), concurrency: 2);
      expect(second.failed, 0);
      expect(site.batchUids.last, ['101', '102']);
      expect(site.requested, unorderedEquals(['1', '2']), reason: 'no second per-room detail requests');
    });

    for (final count in [1, 20, 21, 200]) {
      test('issue260: one full snapshot serves $count rooms in a refresh generation', () async {
        final site = _FullBatchSite(count);
        final refresher = FollowRefresher(sites: SiteRegistry({'soop': () => site}));
        final result = await refresher.refresh([for (var i = 0; i < count; i++) room('soop', '$i')], concurrency: 4);
        expect(result.rooms, hasLength(count));
        expect(result.failed, 0);
        expect(site.batchSizes, count == 1 ? isEmpty : [count]);
        expect(site.requested, count == 1 ? ['0'] : isEmpty);
      });
    }

    test('batch confirmation skips only the matching room, leaving detail fallback and progress intact', () async {
      final site = PartialBatchSite('bilibili', {'2': room('bilibili', '2', status: LiveStatus.live)});
      final refresher = FollowRefresher(sites: SiteRegistry({'bilibili': () => site}));
      final progress = <(int, int)>[];

      final result = await refresher.refresh(
        [
          for (final id in ['1', '2', '3']) room('bilibili', id, status: LiveStatus.live),
        ],
        concurrency: 2,
        onProgress: (done, total) => progress.add((done, total)),
      );
      expect(site.requested, unorderedEquals(['2', '3']));
      expect(result.failed, 1);
      expect(
        {for (final item in result.rooms) item.roomId: item.effectiveLiveStatus},
        {'1': LiveStatus.live, '2': LiveStatus.live, '3': LiveStatus.unknown},
      );
      expect(progress, [(1, 3), (2, 3), (3, 3)]);
    });

    test('merges into the stored follow: empty names keep the stored ones, failures become pending', () async {
      final store = await memoryStore();
      addTearDown(store.close);
      await store.follows.add(room('douyu', '1', nick: 'Stored', title: 'Old', status: LiveStatus.live));
      await store.follows.add(room('douyu', '2', nick: 'Two', status: LiveStatus.live, popularity: '50'));
      await store.follows.add(room('huajiao', '3', nick: 'Retired', status: LiveStatus.live));
      final douyu = FakeSite('douyu', {
        // A placeholder-free answer without a name (JD Live, UPGRADES 28-2).
        '1': room('douyu', '1', title: 'New', status: LiveStatus.offline),
      });
      final refresher = FollowRefresher(sites: SiteRegistry({'douyu': () => douyu}));

      final result = await refresher.refresh(await store.follows.all(), concurrency: 4);
      await store.follows.update(result.rooms);

      expect(douyu.requested, ['1', '2']); // one request per room; the retired platform is not asked
      expect(result.failed, 1);
      final one = (await store.follows.find('douyu', '1'))!;
      expect((one.nick, one.title, one.effectiveLiveStatus), ('Stored', 'New', LiveStatus.offline));
      final two = (await store.follows.find('douyu', '2'))!;
      expect((two.nick, two.effectiveLiveStatus, two.popularity), ('Two', LiveStatus.unknown, '50'));
      expect((await store.follows.find('huajiao', '3'))!.effectiveLiveStatus, LiveStatus.live);
    });

    test('I03.2 c6: a platform without an adapter is skipped like a retired one, not failed', () async {
      final douyu = FakeSite('douyu', {'1': room('douyu', '1', status: LiveStatus.live)});
      final refresher = FollowRefresher(sites: SiteRegistry({'douyu': () => douyu}));
      final stored = room('huya', '2', status: LiveStatus.live);
      final progress = <int>[];
      final result = await refresher.refresh(
        [room('douyu', '1'), stored],
        concurrency: 2,
        onProgress: (_, total) => progress.add(total),
      );
      expect(result.failed, 0);
      expect(result.rooms.map((r) => r.roomId), ['1'], reason: 'the other room is kept as stored');
      expect(progress, [1]);
    });

    test('at most the concurrency setting at a time; a failed room waits out the cooldown', () async {
      var now = DateTime(2026, 10);
      final site = FakeSite('huya', {
        for (var i = 0; i < 6; i++) '$i': room('huya', '$i', status: LiveStatus.live),
      }, delay: const Duration(milliseconds: 5));
      final refresher = FollowRefresher(sites: SiteRegistry({'huya': () => site}), now: () => now);
      final rooms = [for (var i = 0; i < 7; i++) room('huya', '$i')];

      final progress = <int>[];
      await refresher.refresh(rooms, concurrency: 2, onProgress: (done, _) => progress.add(done));
      expect(site.maxActive, 2);
      expect(progress, [1, 2, 3, 4, 5, 6, 7]);

      site.requested.clear();
      now = now.add(const Duration(minutes: 1));
      await refresher.refresh(rooms, concurrency: 2);
      expect(site.requested, isNot(contains('6'))); // failed a minute ago
      await refresher.refresh(rooms, concurrency: 2, bypassCooldown: true);
      expect(site.requested.where((id) => id == '6'), hasLength(1));
    });

    test('an answer under another id is bound to the follow (3.x bindFavoriteRefreshResultToRequest)', () {
      final bound = bindToFollow(room('douyin', 'webrid'), room('douyin', '7123456789012345678', nick: 'N'));
      expect((bound.roomId, bound.nick), ('webrid', 'N'));
    });
  });

  group('controller', () {
    test('checks every follow at start after the identity move, marks them verifying meanwhile', () async {
      final store = await memoryStore();
      addTearDown(store.close);
      await store.follows.add(room('douyu', '1', nick: 'A', status: LiveStatus.offline));
      final ready = Completer<void>();
      final site = FakeSite('douyu', {'1': room('douyu', '1', status: LiveStatus.live, popularity: '9')});
      final controller = FavoriteController(
        store: store,
        refresher: FollowRefresher(sites: SiteRegistry({'douyu': () => site})),
        followsReady: ready.future,
      )..start();
      addTearDown(controller.dispose);

      await pumpEventQueue();
      expect(controller.verifying, isTrue);
      expect(site.requested, isEmpty);
      ready.complete();
      await pumpEventQueue();
      expect(site.requested, ['1']);
      expect(controller.verifying, isFalse);
      expect(controller.roomsFor(FollowGroup.live, allPlatforms).single.nick, 'A');
      expect(controller.lastFullRefreshAt, isNotNull);
    });

    test('selecting follows again refreshes the shown platform; a resume refreshes all, at most every 15 s', () async {
      final store = await memoryStore();
      addTearDown(store.close);
      await store.follows.add(room('douyu', '1'));
      await store.follows.add(room('huya', '2'));
      final douyu = FakeSite('douyu', {'1': room('douyu', '1', status: LiveStatus.live)});
      final huya = FakeSite('huya', {'2': room('huya', '2', status: LiveStatus.live)});
      var now = DateTime(2026, 10);
      final controller = FavoriteController(
        store: store,
        refresher: FollowRefresher(sites: SiteRegistry({'douyu': () => douyu, 'huya': () => huya})),
        now: () => now,
      )..start();
      addTearDown(controller.dispose);
      await pumpEventQueue();
      expect((douyu.requested.length, huya.requested.length), (1, 1));

      controller.selectPlatform('huya');
      HomeSignals.favoritesReselected.value++;
      await pumpEventQueue();
      expect((douyu.requested.length, huya.requested.length), (1, 2));

      HomeSignals.resumedAfterBackground.value = (HomeMenu.popular, 1);
      await pumpEventQueue();
      expect(douyu.requested, hasLength(1)); // the start pass was just now
      now = now.add(const Duration(seconds: 20));
      HomeSignals.resumedAfterBackground.value = (HomeMenu.popular, 2);
      await pumpEventQueue();
      expect((douyu.requested.length, huya.requested.length), (2, 3));

      await store.settings.set(Settings.refreshFavoriteOnResume, false);
      now = now.add(const Duration(minutes: 1));
      HomeSignals.resumedAfterBackground.value = (HomeMenu.popular, 3);
      await pumpEventQueue();
      expect(douyu.requested, hasLength(2));
    });
  });

  group('live alerts (O01.1, V01.1)', () {
    var resumes = 100;
    Future<void> resume() async {
      HomeSignals.resumedAfterBackground.value = (HomeMenu.popular, ++resumes);
      await pumpEventQueue();
    }

    test('the start check and a pull only record; a resume posts a room that began, once; off posts nothing', () async {
      final store = await memoryStore();
      addTearDown(store.close);
      await store.settings.set(Settings.liveAlertEnabled, true);
      await store.follows.add(room('douyu', '1', nick: 'A', status: LiveStatus.offline));
      await store.follows.add(room('douyu', '2', nick: 'B', status: LiveStatus.offline));
      await store.follows.add(room('douyu', '3', nick: 'C', status: LiveStatus.offline));
      final details = {
        '1': room('douyu', '1', status: LiveStatus.offline),
        '2': room('douyu', '2', status: LiveStatus.live),
        '3': room('douyu', '3', status: LiveStatus.offline),
      };
      final site = FakeSite('douyu', details);
      var now = DateTime(2026, 10, 8, 20);
      final posted = <LiveRoom>[];
      final controller = FavoriteController(
        store: store,
        refresher: FollowRefresher(sites: SiteRegistry({'douyu': () => site})),
        now: () => now,
        postLiveAlert: (room) async => posted.add(room),
      )..start();
      addTearDown(controller.dispose);
      await pumpEventQueue();
      expect(posted, isEmpty, reason: 'what is live at the start check is not news');

      details['3'] = room('douyu', '3', status: LiveStatus.live);
      await controller.refreshVisible();
      expect(posted, isEmpty, reason: 'a pull: the user sees it');
      details['3'] = room('douyu', '3', status: LiveStatus.offline);

      details['1'] = room('douyu', '1', nick: 'A', title: 'T', status: LiveStatus.live);
      now = now.add(const Duration(minutes: 20));
      await resume();
      expect([for (final room in posted) (room.roomId, room.nick, room.title)], [('1', 'A', 'T')]);
      now = now.add(const Duration(minutes: 20));
      await resume();
      expect(posted, hasLength(1), reason: 'the same broadcast');

      // The room switcher's refresh button is the user's too.
      details['3'] = room('douyu', '3', status: LiveStatus.live);
      await controller.refreshAll(visible: false, alert: false);
      expect(posted, hasLength(1));

      await store.settings.set(Settings.liveAlertEnabled, false);
      details['2'] = room('douyu', '2', status: LiveStatus.offline);
      now = now.add(const Duration(minutes: 20));
      await resume();
      details['2'] = room('douyu', '2', status: LiveStatus.live);
      now = now.add(const Duration(minutes: 20));
      await resume();
      expect(posted, hasLength(1), reason: 'switched off');
    });

    test("the recorder's check posts first; the follows' pass of the same broadcast does not repeat it", () async {
      final store = await memoryStore();
      addTearDown(store.close);
      await store.settings.set(Settings.liveAlertEnabled, true);
      await store.follows.add(room('douyu', '1', nick: 'A', status: LiveStatus.offline));
      final details = {'1': room('douyu', '1', status: LiveStatus.offline)};
      var now = DateTime(2026, 10, 8, 20);
      final posted = <String>[];
      final controller = FavoriteController(
        store: store,
        refresher: FollowRefresher(sites: SiteRegistry({'douyu': () => FakeSite('douyu', details)})),
        now: () => now,
        postLiveAlert: (room) async => posted.add(room.roomId),
      )..start();
      addTearDown(controller.dispose);
      await pumpEventQueue();

      final followed = RecordTask.fromRoom(room('douyu', '1', nick: 'A'), now: now);
      final other = RecordTask.fromRoom(room('douyu', '8', nick: 'X'), now: now);
      controller.recorderChanged([followed, other]);
      for (final task in [followed, other]) {
        task
          ..lastLiveCheckAt = now
          ..liveStatus = LiveStatus.offline;
      }
      controller.recorderChanged([followed, other]);
      for (final task in [followed, other]) {
        task
          ..lastLiveCheckAt = now.add(const Duration(minutes: 1))
          ..liveStatus = LiveStatus.live;
      }
      controller.recorderChanged([followed, other]);
      await pumpEventQueue();
      expect(posted, ['1'], reason: 'not followed: no alert');

      details['1'] = room('douyu', '1', status: LiveStatus.live);
      now = now.add(const Duration(minutes: 20));
      await resume();
      expect(posted, ['1']);
    });

    test('without "关注自动刷新" a timer checks only the covered follows (tags chosen)', () async {
      final store = await memoryStore();
      addTearDown(store.close);
      await store.follows.add(room('douyu', '1', nick: 'A', status: LiveStatus.offline));
      await store.follows.add(room('douyu', '2', nick: 'B', status: LiveStatus.offline));
      final tag = (await store.tags.add('提醒'))!;
      await store.tags.setTagsOf(room('douyu', '1'), [tag.id]);
      await store.settings.set(Settings.liveAlertTagIds, [tag.id]);
      final details = {
        '1': room('douyu', '1', status: LiveStatus.offline),
        '2': room('douyu', '2', status: LiveStatus.offline),
      };
      final site = FakeSite('douyu', details);
      final posted = <String>[];
      final controller = FavoriteController(
        store: store,
        refresher: FollowRefresher(sites: SiteRegistry({'douyu': () => site})),
        postLiveAlert: (room) async => posted.add(room.roomId),
        liveAlertCheckInterval: const Duration(seconds: 1),
      )..start();
      addTearDown(controller.dispose);
      await pumpEventQueue();
      expect(site.requested, ['1', '2']);

      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(site.requested, ['1', '2'], reason: 'off: no timer');

      await store.settings.set(Settings.liveAlertEnabled, true);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(site.requested, ['1', '2', '1'], reason: 'only the tagged follow');
      details['1'] = room('douyu', '1', status: LiveStatus.live);
      details['2'] = room('douyu', '2', status: LiveStatus.live);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(site.requested, ['1', '2', '1', '1']);
      expect(posted, ['1']);
      expect([for (final room in controller.liveAlertTargets) room.roomId], ['1']);

      // "关注自动刷新" takes over with its own interval (30 minutes).
      await store.settings.set(Settings.autoRefreshFavorite, true);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(site.requested, hasLength(4));
    });
  });

  group('page', () {
    Future<(AppServices, FavoriteController, FakeSite)> pumpPage(
      WidgetTester tester, {
      List<LiveRoom> follows = const [],
      Map<String, LiveRoom> details = const {},
      bool inHome = false,
      double width = 400,
      List<Object?>? opened,
    }) async {
      tester.view
        ..physicalSize = Size(width, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final douyu = FakeSite('douyu', details);
      final sites = SiteRegistry({'douyu': () => douyu, 'huya': () => FakeSite('huya', const {})});
      final services = (await tester.runAsync(() async {
        final services = await testServices();
        for (final follow in follows) {
          await services.store.follows.add(follow);
        }
        return services;
      }))!;
      final strings = (await tester.runAsync(loadStrings))!;
      final controller = FavoriteController(
        store: services.store,
        refresher: FollowRefresher(sites: sites),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            sitesProvider.overrideWithValue(sites),
            favoriteControllerProvider.overrideWith((ref) {
              ref.onDispose(controller.dispose);
              return controller..start();
            }),
          ],
          child: opened == null
              ? MaterialApp(
                  theme: const LiveTheme(primaryColor: Colors.blue).light,
                  home: LiveUiScope(
                    config: LiveUiConfig(strings: strings.ui),
                    child: FavoritePage(route: RouteArgs(RoutePath.kFavorite, inHome: inHome)),
                  ),
                )
              // The rooms it opens are noted instead of shown (U.2b2).
              : MaterialApp.router(
                  theme: const LiveTheme(primaryColor: Colors.blue).light,
                  routerConfig: AppNavigator.router = GoRouter(
                    initialLocation: RoutePath.kInitial,
                    routes: [
                      GoRoute(
                        path: RoutePath.kInitial,
                        builder: (context, state) => LiveUiScope(
                          config: LiveUiConfig(strings: strings.ui),
                          child: FavoritePage(route: RouteArgs(RoutePath.kFavorite, inHome: inHome)),
                        ),
                      ),
                      GoRoute(
                        path: RoutePath.kLivePlay,
                        builder: (context, state) {
                          opened.add(state.extra);
                          return const SizedBox.shrink();
                        },
                      ),
                    ],
                  ),
                ),
        ),
      );
      if (opened != null) addTearDown(() => AppNavigator.router = null);
      await tester.pumpAndSettle();
      return (services, controller, douyu);
    }

    testWidgets('issue333 platform logos and quick choice preserve the group and keep a selected zero tab', (
      tester,
    ) async {
      await prepareQaFonts(tester);
      final live = room('douyu', 'live', nick: '甲主播', status: LiveStatus.live);
      final offline = room('huya', 'offline', nick: '乙主播', status: LiveStatus.offline);
      final (services, controller, site) = await pumpPage(tester, follows: [live, offline], details: {'live': live});
      try {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('favorite-all-platforms')), findsOneWidget);
        final logos = tester.widgetList<PlatformLogo>(
          find.descendant(
            of: find.byKey(const ValueKey('favorite-platform-tabs')),
            matching: find.byType(PlatformLogo),
          ),
        );
        expect(logos.map((logo) => logo.platformId), containsAll(['douyu', 'huya']));
        final requests = List<String>.of(site.requested);
        await tester.tap(find.byKey(const ValueKey('favorite-all-platforms')).hitTestable());
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('favorite-platform-all')), findsOneWidget);
        expect(find.byKey(const ValueKey('favorite-platform-settings')), findsNothing);
        await captureQaFrame(tester, 'issue333-favorite-platform-picker');
        await tester.tap(find.byKey(const ValueKey('favorite-platform-huya')).hitTestable());
        await tester.pumpAndSettle();
        expect(controller.platform, 'huya');
        expect(controller.group, FollowGroup.live);
        expect(controller.tagId, allTags);
        await tester.runAsync(() => services.store.roomListPreferences.setHideEmptyFavoritePlatforms(true));
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pumpAndSettle();
        expect(
          controller.platforms,
          containsAll([allPlatforms, 'huya']),
          reason: 'current choice is never silently replaced',
        );
        expect(controller.platform, 'huya');
        expect(site.requested, requests, reason: 'zero hiding does not broaden refresh to the other platform');
        expect((await tester.runAsync(services.store.follows.all))!.map((room) => room.identityKey).toSet(), {
          live.identityKey,
          offline.identityKey,
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      }
    });

    testWidgets('issue333 zero-count hiding is reversible and leaves the all tab and configuration intact', (
      tester,
    ) async {
      final live = room('douyu', 'live', status: LiveStatus.live);
      final offline = room('huya', 'offline', status: LiveStatus.offline);
      final (services, controller, site) = await pumpPage(tester, follows: [live, offline], details: {'live': live});
      try {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pumpAndSettle();
        final originalConfiguration = List<String>.of(services.store.settings.get(Settings.hotAreasList));
        final requests = List<String>.of(site.requested);
        await tester.runAsync(() => services.store.roomListPreferences.setHideEmptyFavoritePlatforms(true));
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pumpAndSettle();
        expect(controller.platforms, [allPlatforms, 'douyu']);
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('favorite-sort')).hitTestable());
          await Future<void>.delayed(const Duration(seconds: 1));
          await tester.pump();
        });
        await tester.pumpAndSettle();
        expect(find.text(i18n('favorite_show_empty_platforms')), findsOneWidget);
        await tester.runAsync(() async {
          await tester.ensureVisible(find.byKey(const ValueKey('room-list-option-@empty-platforms')));
          await tester.tap(find.byKey(const ValueKey('room-list-option-@empty-platforms')).hitTestable());
          await Future<void>.delayed(const Duration(seconds: 1));
          await tester.pump();
        });
        await tester.pumpAndSettle();
        expect(controller.platforms, containsAll([allPlatforms, 'douyu', 'huya']));
        expect((await tester.runAsync(services.store.roomListPreferences.read))!.hideEmptyFavoritePlatforms, isFalse);
        expect(services.store.settings.get(Settings.hotAreasList), originalConfiguration);
        expect(site.requested, requests);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      }
    });

    testWidgets('issue329 sort is reachable in the body and changes no network membership', (tester) async {
      final a = room('douyu', 'a', nick: 'Amy', status: LiveStatus.live);
      final z = room('douyu', 'z', nick: 'Zed', status: LiveStatus.live);
      final (services, controller, site) = await pumpPage(tester, follows: [z, a], details: {'z': z, 'a': a});
      try {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pumpAndSettle();
        final requests = List<String>.of(site.requested);
        expect(find.byKey(const ValueKey('favorite-sort')), findsOneWidget);
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('favorite-sort')).hitTestable());
          await tester.pump(const Duration(seconds: 1));
          await Future<void>.delayed(const Duration(seconds: 1));
          await tester.pump();
        });
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final option = find.byKey(const ValueKey('room-list-option-nameAscending'));
          await tester.ensureVisible(option);
          await tester.tap(option.hitTestable());
          await Future<void>.delayed(const Duration(seconds: 1));
          await tester.pump();
        });
        await tester.pumpAndSettle();
        expect(controller.roomsFor(FollowGroup.live, allPlatforms).map((room) => room.roomId), ['a', 'z']);
        expect(site.requested, requests, reason: 'presentation sorting is not a refresh request');
        expect(controller.selectedViewAvailable, isTrue);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      }
    });

    testWidgets('issue231: selection survives a filter and refresh, bulk tags preserve unrelated assignments', (
      tester,
    ) async {
      final rooms = [
        room('douyu', '1', nick: '甲', status: LiveStatus.live),
        room('douyu', '2', nick: '乙', status: LiveStatus.live),
      ];
      final (services, controller, _) = await pumpPage(tester, follows: rooms, details: {'1': rooms[0], '2': rooms[1]});
      final tags = (await tester.runAsync(() async {
        final a = (await services.store.tags.add('A'))!;
        final b = (await services.store.tags.add('B'))!;
        await services.store.tags.setTagsOf(rooms[0], [a.id]);
        return [a, b];
      }))!;
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(find.text('未添加标签 1'), findsOneWidget);
      expect(find.text('A 1'), findsOneWidget);
      final untagged = find.byKey(const ValueKey('favorite-tag-@untagged'));
      await tester.ensureVisible(untagged);
      await tester.pumpAndSettle();
      await tester.tap(untagged);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('douyu:1')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('favorite-select-rooms')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorite-selection-douyu:2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('favorite-selection-douyu:2')));
      await tester.pump();
      expect(find.text('已选择 1 个房间'), findsOneWidget);
      await tester.runAsync(
        () => services.store.follows.update([room('douyu', '2', nick: '更新乙', status: LiveStatus.live)]),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(find.text('已选择 1 个房间'), findsOneWidget);
      final tagAll = find.byKey(const ValueKey('favorite-tag-all'));
      await tester.ensureVisible(tagAll);
      await tester.pumpAndSettle();
      await tester.tap(tagAll);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-select-all')));
      await tester.pump();
      expect(find.text('已选择 2 个房间'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('favorite-bulk-add-tags')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('room-tags-save')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => services.store.tags.tagsOf(rooms[0])), [tags[0].id, tags[1].id]);
      expect(await tester.runAsync(() => services.store.tags.tagsOf(rooms[1])), [tags[1].id]);
      await tester.scrollUntilVisible(
        find.text('B 2'),
        50,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('favorite-tag-strip')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('B 2'), findsOneWidget);
      expect(controller.tagId, allTags);
      await tester.tap(find.byKey(const ValueKey('favorite-select-rooms')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorite-selection-douyu:2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('favorite-selection-douyu:2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('favorite-bulk-remove-tags')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('room-tags-save')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => services.store.tags.tagsOf(rooms[0])), [tags[0].id, tags[1].id]);
      expect(await tester.runAsync(() => services.store.tags.tagsOf(rooms[1])), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });

    testWidgets('issue231: Escape cancels selection and never opens a selected room', (tester) async {
      final one = room('douyu', '1', status: LiveStatus.live);
      final opened = <Object?>[];
      final (services, _, _) = await pumpPage(tester, follows: [one], details: {'1': one}, opened: opened);
      await tester.tap(find.byKey(const ValueKey('favorite-select-rooms')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('douyu:1')));
      await tester.pump();
      expect(opened, isEmpty);
      expect(find.text('已选择 1 个房间'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorite-selected-count')), findsNothing);
      expect(opened, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });

    testWidgets('desktop automatic pages fill the window and follow its size', (tester) async {
      final follows = [for (var i = 0; i < 50; i++) room('douyu', '$i', nick: '主播$i', status: LiveStatus.live)];
      final details = {for (var i = 0; i < 50; i++) '$i': follows[i]};
      final (services, _, _) = await pumpPage(tester, follows: follows, details: details, width: 900);
      final pagerSize = find.byKey(const ValueKey('pager-size'));
      expect(find.descendant(of: pagerSize, matching: find.text('自动')), findsOneWidget);
      final short = tester.widgetList(find.byType(LiveRoomCard)).length;
      expect(short, lessThan(20));

      tester.view.physicalSize = const Size(1500, 1400);
      await tester.pumpAndSettle();
      expect(tester.widgetList(find.byType(LiveRoomCard)).length, greaterThan(short));

      // A picked size stays fixed when the window changes.
      await tester.tap(pagerSize);
      await tester.pumpAndSettle();
      await tester.tap(find.text('20').last);
      await tester.pumpAndSettle();
      // The pager holds the picked size; the built cards are only the
      // visible ones plus the sliver's cache.
      expect(find.descendant(of: pagerSize, matching: find.text('20')), findsOneWidget);
      tester.view.physicalSize = const Size(900, 900);
      await tester.pumpAndSettle();
      expect(find.descendant(of: pagerSize, matching: find.text('20')), findsOneWidget);
      await tester.runAsync(services.close);
    });

    testWidgets('no follows: the empty page leads to search, with a search icon', (tester) async {
      final (services, _, _) = await pumpPage(tester);
      expect(find.text(i18n('empty_favorite_title')), findsOneWidget);
      expect(find.text(i18n('search_live')), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const ValueKey('status-button')), matching: find.byIcon(AppIcons.search)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byKey(const ValueKey('status-button')), matching: find.byIcon(Icons.refresh_rounded)),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('favorite-refresh-tools')), findsOneWidget);
      await tester.runAsync(services.close);
    });

    testWidgets('tabs, counts, platforms, marks and the offline shortcut', (tester) async {
      final (services, controller, douyu) = await pumpPage(
        tester,
        follows: [
          room('douyu', '1', nick: '主播一', status: LiveStatus.offline),
          room('douyu', '2', nick: '主播二', status: LiveStatus.live),
          room('huya', '3', nick: '主播三', status: LiveStatus.offline),
          room('huajiao', '4', nick: '旧平台', status: LiveStatus.live),
        ],
        details: {
          '1': room('douyu', '1', status: LiveStatus.live, popularity: '12345', restriction: LiveRestriction.paid),
          '2': room('douyu', '2', status: LiveStatus.carousel),
        },
      );
      expect(douyu.requested, unorderedEquals(['1', '2']));
      // P02: 3.x's bounce and classic header, also here (3.x had the
      // Material circle on this page).
      expect(find.byType(RefreshIndicator), findsNothing);
      expect(find.byType(AppRefreshView), findsWidgets);
      // P03: the platform pages turn like Android's ViewPager.
      expect(tester.widget<TabBarView>(find.byType(TabBarView)).physics, isA<PureLivePageScrollPhysics>());
      // Live: the paid room, marked; its audience shortened as 3.x did.
      expect(find.text('主播一'), findsOneWidget);
      expect(find.text(i18n('room_mark_paid')), findsOneWidget);
      expect(find.text('1.2万'), findsOneWidget);
      expect(find.text('主播二'), findsNothing);
      // Platform rail: all, then the platforms with follows, the retired one last.
      expect(controller.platforms, ['all', 'douyu', 'huya', 'huajiao']);

      await tester.tap(find.textContaining(i18n('offline_room_title')));
      await tester.pumpAndSettle();
      expect(find.text('主播二'), findsOneWidget);
      expect(find.text(i18n('room_mark_carousel')), findsOneWidget);
      // Huya failed: kept, pending. Kick is retired: marked, not pending.
      expect(find.text('主播三'), findsOneWidget);
      expect(find.text(i18n('favorite_status_unknown')), findsOneWidget);
      expect(find.text(i18n('room_mark_retired')), findsOneWidget);

      // A platform without live follows offers its offline ones.
      await tester.tap(find.textContaining(i18n('online_room_title')));
      await tester.pumpAndSettle();
      final huya = find.text(i18n('site_huya'));
      await tester.ensureVisible(huya);
      await tester.pumpAndSettle();
      await tester.tap(huya);
      await tester.pumpAndSettle();
      expect(find.text(i18n('favorite_show_offline')), findsOneWidget);
      await tester.tap(find.text(i18n('favorite_show_offline')));
      await tester.pumpAndSettle();
      expect(controller.group, FollowGroup.offline);
      expect(find.text('主播三'), findsOneWidget);
      await tester.runAsync(services.close);
    });

    testWidgets('the status tabs show their whole label and count on a phone', (tester) async {
      final (services, _, _) = await pumpPage(
        tester,
        inHome: true,
        width: 360,
        follows: [for (var i = 1; i <= 12; i++) room('douyu', '$i', nick: '主播$i', status: LiveStatus.live)],
        details: {for (var i = 1; i <= 12; i++) '$i': room('douyu', '$i', status: LiveStatus.live)},
      );
      final bar = find.byKey(const ValueKey('favorite-status-tabs'));
      for (final label in [i18n('online_room_title'), i18n('recording_room_title'), i18n('offline_room_title')]) {
        final text = find.descendant(of: bar, matching: find.text(label));
        expect(text, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.didExceedMaxLines, isFalse, reason: '$label is cut');
        expect(paragraph.size.width, greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5));
      }
      final count = find.descendant(of: bar, matching: find.text('12'));
      expect(count, findsOneWidget);
      final tab = find.ancestor(of: count, matching: find.byType(Tab));
      final tabRect = tester.getRect(tab);
      final countRect = tester.getRect(count);
      expect(countRect.right, lessThanOrEqualTo(tabRect.right + 0.5));
      expect(countRect.left, greaterThanOrEqualTo(tabRect.left - 0.5));
      // The label and the count fit without shrinking much (the test font's
      // digits are as wide as a CJK character, twice a real font's). The
      // bar's right side has two buttons since U.3a c4 (search, more), so on
      // a 360 phone the tabs have 48 less than with 3.x's one search menu.
      final content = find.descendant(of: tab, matching: find.byType(Row)).first;
      final box = find.descendant(of: tab, matching: find.byType(FittedBox));
      expect(tester.getSize(box).width / tester.getSize(content).width, greaterThan(0.7));
      await tester.runAsync(services.close);
    });

    testWidgets('A09.13: the card menu turns a follow\'s own "开播提醒" on and off; the bell shows it', (tester) async {
      liveAlertsAvailable = true;
      addTearDown(() => liveAlertsAvailable = false);
      final (services, _, _) = await pumpPage(
        tester,
        follows: [
          room('douyu', '1', nick: '甲', status: LiveStatus.live),
          room('douyu', '2', nick: '乙', status: LiveStatus.live),
        ],
        details: {
          '1': room('douyu', '1', status: LiveStatus.live),
          '2': room('douyu', '2', status: LiveStatus.live),
        },
      );
      final settings = services.store.settings;
      await tester.runAsync(() => settings.set(Settings.liveAlertEnabled, true));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('room-live-alert-bell')), findsNothing);

      Future<void> menu(String key) async {
        await tester.longPress(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      }

      // Covering every follow: asked first, as from now on only 甲 is.
      await menu('douyu:1');
      expect(
        find.descendant(of: find.byKey(const ValueKey('room-menu-live-alert')), matching: find.text('开播提醒')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('room-menu-live-alert')));
      await tester.pumpAndSettle();
      expect(find.text('只提醒选中的主播？'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('room-live-alert-narrow-confirm')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(settings.get(Settings.liveAlertRoomKeys), ['douyu:1']);
      final bell = find.byKey(const ValueKey('room-live-alert-bell'));
      expect(bell, findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('douyu:1')), matching: bell), findsOneWidget);

      // A second one: no question.
      await menu('douyu:2');
      await tester.tap(find.byKey(const ValueKey('room-menu-live-alert')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('只提醒选中的主播？'), findsNothing);
      expect(settings.get(Settings.liveAlertRoomKeys), ['douyu:1', 'douyu:2']);
      expect(find.byKey(const ValueKey('room-live-alert-bell')), findsNWidgets(2));

      // Off again.
      await menu('douyu:1');
      expect(
        find.descendant(of: find.byKey(const ValueKey('room-menu-live-alert')), matching: find.text('关闭开播提醒')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('room-menu-live-alert')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(settings.get(Settings.liveAlertRoomKeys), ['douyu:2']);
      expect(find.byKey(const ValueKey('room-live-alert-bell')), findsOneWidget);

      // "开播提醒" off: no bell; turning one on turns it on again.
      await tester.runAsync(() => settings.set(Settings.liveAlertEnabled, false));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('room-live-alert-bell')), findsNothing);
      await menu('douyu:1');
      await tester.tap(find.byKey(const ValueKey('room-menu-live-alert')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(settings.get(Settings.liveAlertEnabled), isTrue);
      expect(settings.get(Settings.liveAlertRoomKeys), ['douyu:2', 'douyu:1']);
      await tester.pump(const Duration(seconds: 5)); // let the toasts go
      await tester.pumpAndSettle();
    });

    testWidgets('tags filter the grid; the card menu sets tags and unfollows with undo', (tester) async {
      final (services, controller, _) = await pumpPage(
        tester,
        follows: [
          room('douyu', '1', nick: '甲', status: LiveStatus.live),
          room('douyu', '2', nick: '乙', status: LiveStatus.live),
        ],
        details: {
          '1': room('douyu', '1', status: LiveStatus.live, popularity: '20'),
          '2': room('douyu', '2', status: LiveStatus.live, popularity: '10'),
        },
      );
      expect(find.byKey(const ValueKey('favorite-tag-strip')), findsOneWidget);
      expect(find.text('未添加标签 2'), findsOneWidget);

      // Long press → tags → create "常看" → save.
      await tester.longPress(find.byKey(const ValueKey('douyu:1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('room-menu-tags')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      // No tags yet: the form is open; "确认" makes the typed tag, then saves (U.4a c13).
      await tester.enterText(find.byKey(const ValueKey('room-tags-name')), '常看');
      await tester.tap(find.byKey(const ValueKey('room-tags-save')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('favorite-tag-strip')), findsOneWidget);
      final tagChip = find.text('常看 1');
      await tester.ensureVisible(tagChip);
      await tester.pumpAndSettle();
      await tester.tap(tagChip);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('douyu:1')), findsOneWidget);
      expect(find.byKey(const ValueKey('douyu:2')), findsNothing);
      final allTagChip = find.byKey(const ValueKey('favorite-tag-all'));
      await tester.ensureVisible(allTagChip);
      await tester.pumpAndSettle();
      await tester.tap(allTagChip);
      await tester.pumpAndSettle();
      expect(controller.tagId, allTags);

      // Unfollow 乙 and undo it.
      await tester.longPress(find.byKey(const ValueKey('douyu:2')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('room-menu-follow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('unfollow-confirm')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('douyu:2')), findsNothing);
      expect(await tester.runAsync(services.store.follows.count), 1);
      await tester.tap(find.text(i18n('room_undo')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      final restored = (await tester.runAsync(services.store.follows.all))!;
      expect(restored.map((r) => r.roomId), ['1', '2']); // back in its place
      await tester.pump(const Duration(seconds: 5)); // let the snack bar go
      await tester.pumpAndSettle();
      await tester.runAsync(services.close);
    });
    testWidgets('U.4c c3, c4: phones show the platform tabs as a second row; from 840 they join the status tabs', (
      tester,
    ) async {
      final follows = [
        room('douyu', '1', nick: '甲', status: LiveStatus.live),
        room('huya', '2', nick: '乙', status: LiveStatus.live),
        room('huya', '3', nick: '丙', status: LiveStatus.offline),
      ];
      final details = {'1': room('douyu', '1', status: LiveStatus.live)};
      var (services, _, _) = await pumpPage(tester, follows: follows, details: details);
      final status = find.byKey(const ValueKey('favorite-status-tabs'));
      final platforms = find.byKey(const ValueKey('favorite-platform-tabs'));
      expect(tester.getTopLeft(platforms).dy, greaterThan(tester.getBottomLeft(status).dy - 1));
      // Numbers after the labels: the platform numbers follow the status shown.
      expect(find.descendant(of: platforms, matching: find.text('全部')), findsOneWidget);
      expect(tester.widget<TabBar>(status).tabAlignment, TabAlignment.fill);
      await tester.runAsync(services.close);

      (services, _, _) = await pumpPage(tester, follows: follows, details: details, width: 1000);
      expect(tester.getCenter(platforms).dy, closeTo(tester.getCenter(status).dy, 1));
      expect(tester.getTopLeft(platforms).dx, greaterThan(tester.getTopRight(status).dx - 1));
      expect(tester.widget<TabBar>(status).isScrollable, isTrue);
      await tester.runAsync(services.close);
    });

    testWidgets('U.4c c5, c10: "all" cards name their platform; offline follows are rows with the logo', (
      tester,
    ) async {
      final (services, _, _) = await pumpPage(
        tester,
        follows: [
          room('douyu', '1', nick: '甲', status: LiveStatus.live),
          room('huya', '2', nick: '乙', status: LiveStatus.live),
          room('douyu', '3', nick: '丙', status: LiveStatus.offline),
        ],
        details: {
          '1': room('douyu', '1', status: LiveStatus.live),
          '3': room('douyu', '3', status: LiveStatus.offline, title: '上次的标题'),
        },
      );
      // "All" mixes platforms: the badge; the grid has popular's padding (c6).
      expect(find.byKey(const ValueKey('room-card-platform-badge')), findsWidgets);
      expect(find.byType(LiveRoomCard), findsWidgets);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('favorite-platform-tabs')),
          matching: find.text(i18n('site_douyu')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('room-card-platform-badge')), findsNothing);

      await tester.tap(find.textContaining(i18n('offline_room_title')));
      await tester.pumpAndSettle();
      expect(find.byType(RoomRow), findsOneWidget);
      expect(find.byType(LiveRoomCard), findsNothing);
      expect(find.text('丙'), findsWidgets); // the name and the avatar's letter
      expect(find.text('上次的标题'), findsOneWidget);
      expect(tester.getSize(find.byType(RoomRow)).height, greaterThanOrEqualTo(RoomRow.height));
      await tester.runAsync(services.close);
    });

    testWidgets("U.2b2 c1: a card opens its room with the group's rooms in their order; an offline row too", (
      tester,
    ) async {
      final opened = <Object?>[];
      final (services, _, _) = await pumpPage(
        tester,
        opened: opened,
        follows: [
          room('douyu', '1', nick: '甲', status: LiveStatus.live),
          room('douyu', '2', nick: '乙', status: LiveStatus.live),
          room('douyu', '3', nick: '丙', status: LiveStatus.offline),
          room('douyu', '4', nick: '丁', status: LiveStatus.offline),
        ],
        details: {
          '1': room('douyu', '1', nick: '甲', status: LiveStatus.live, popularity: '10'),
          '2': room('douyu', '2', nick: '乙', status: LiveStatus.live, popularity: '20'),
          '3': room('douyu', '3', nick: '丙', status: LiveStatus.offline),
          '4': room('douyu', '4', nick: '丁', status: LiveStatus.offline),
        },
      );
      final shown = tester.widgetList<RoomGridCard>(find.byType(RoomGridCard)).map((card) => card.room.roomId);
      expect(shown, hasLength(2));
      await tester.tap(find.byWidgetPredicate((widget) => widget is RoomGridCard && widget.room.roomId == '1'));
      await tester.pumpAndSettle();
      final live = opened.last! as LiveRoomArgs;
      expect(live.room.roomId, '1');
      expect(live.playlist.map((item) => item.roomId), shown);
      AppNavigator.back();
      await tester.pumpAndSettle();
      await tester.pump(AppNavigator.openGuard);

      await tester.tap(find.textContaining(i18n('offline_room_title')));
      await tester.pumpAndSettle();
      final rows = tester.widgetList<RoomRow>(find.byType(RoomRow)).map((row) => row.data.title).toList();
      expect(rows, hasLength(2));
      await tester.tap(find.byType(RoomRow).last);
      await tester.pumpAndSettle();
      final offline = opened.last! as LiveRoomArgs;
      expect(offline.playlist.map((item) => item.roomId).toSet(), {'3', '4'});
      AppNavigator.back();
      await tester.pumpAndSettle();
      await tester.pump(AppNavigator.openGuard);
      await tester.runAsync(services.close);
    });

    testWidgets('A11.6: back from a room the follows are where they were', (tester) async {
      final opened = <Object?>[];
      final (services, _, _) = await pumpPage(
        tester,
        opened: opened,
        follows: [for (var i = 0; i < 30; i++) room('douyu', '$i', nick: '主播$i', status: LiveStatus.live)],
        details: {for (var i = 0; i < 30; i++) '$i': room('douyu', '$i', nick: '主播$i', status: LiveStatus.live)},
      );
      final grid = find.ancestor(of: find.byType(RoomGridCard).first, matching: find.byType(GridView));
      final before = await scrollDown(tester, grid, 700);
      await tester.tap(find.byType(RoomGridCard).hitTestable().first);
      await tester.pumpAndSettle();
      expect(opened, hasLength(1));
      AppNavigator.back();
      await tester.pumpAndSettle();
      await tester.pump(AppNavigator.openGuard);
      expect(scrollPositionOf(tester, grid).pixels, before);
      await tester.runAsync(services.close);
    });

    testWidgets('U.4c c8: none of the follows is live says so; "view offline" and a text button "refresh"', (
      tester,
    ) async {
      final (services, controller, _) = await pumpPage(
        tester,
        follows: [room('douyu', '1', nick: '甲', status: LiveStatus.offline)],
        details: {'1': room('douyu', '1', status: LiveStatus.offline)},
      );
      expect(find.text(withoutOrphan('关注的 1 个直播间现在都没有开播')), findsOneWidget);
      expect(find.text(i18n('favorite_show_offline')), findsOneWidget);
      expect(tester.widget(find.byKey(const ValueKey('status-secondary-button'))), isA<TextButton>());
      expect(find.text('刷新'), findsOneWidget);
      // Recording: the hint for phones.
      await tester.tap(find.textContaining(i18n('recording_room_title')));
      await tester.pumpAndSettle();
      expect(find.text(withoutOrphan('可以左右滑动切换平台，或下拉刷新')), findsOneWidget);
      expect(controller.group, FollowGroup.replay);
      await tester.runAsync(services.close);
    });

    testWidgets('Wave 1 QA: compact select button keeps brand-blue ink and yields strip width at 2x scale', (
      tester,
    ) async {
      final (services, _, _) = await pumpPage(
        tester,
        width: 390,
        follows: [room('douyu', '1', nick: '甲', status: LiveStatus.live)],
        details: {'1': room('douyu', '1', status: LiveStatus.live)},
      );
      final selectFinder = find.byKey(const ValueKey('favorite-select-rooms'));
      final scheme = Theme.of(tester.element(selectFinder)).colorScheme;
      final compactButton = tester.widget<TextButton>(selectFinder);
      expect(compactButton.style?.foregroundColor?.resolve({}), scheme.primary);
      expect(tester.widget<Text>(find.descendant(of: selectFinder, matching: find.byType(Text))).style, isNull);
      expect(tester.getSize(selectFinder).shortestSide, greaterThanOrEqualTo(kMinInteractiveDimension));

      // At 2.0x text scale on 390px phone, fall back to compact brand-blue IconButton
      // so the platform/tag strip keeps generous horizontal width.
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();

      final iconButton = tester.widget<IconButton>(selectFinder);
      expect(iconButton.color, scheme.primary);
      expect(iconButton.tooltip, i18n('favorite_select_rooms'));
      expect(tester.getSize(selectFinder).shortestSide, greaterThanOrEqualTo(kMinInteractiveDimension));
      final scrollView = find.descendant(
        of: find.byKey(const ValueKey('favorite-tag-strip')),
        matching: find.byType(SingleChildScrollView),
      );
      expect(tester.getSize(scrollView).width, greaterThanOrEqualTo(180));
      expect(tester.takeException(), isNull);
      await tester.runAsync(services.close);
    });

    testWidgets('Issue #375: secondary overflow batch unfollow requires confirmation and clears selected follows', (
      tester,
    ) async {
      final (services, _, _) = await pumpPage(
        tester,
        follows: [
          room('douyu', '1', nick: '甲', status: LiveStatus.live),
          room('douyu', '2', nick: '乙', status: LiveStatus.live),
          room('douyu', '3', nick: '丙', status: LiveStatus.live),
        ],
        details: {
          '1': room('douyu', '1', nick: '甲', status: LiveStatus.live),
          '2': room('douyu', '2', nick: '乙', status: LiveStatus.live),
          '3': room('douyu', '3', nick: '丙', status: LiveStatus.live),
        },
      );
      await tester.tap(find.byKey(const ValueKey('favorite-select-rooms')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-selection-douyu:1')));
      await tester.tap(find.byKey(const ValueKey('favorite-selection-douyu:3')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('favorite-bulk-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-bulk-unfollow')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favorite-bulk-unfollow-dialog')), findsOneWidget);

      await tester.tap(find.text(i18n('cancel')).last);
      await tester.pumpAndSettle();
      expect((await tester.runAsync(services.store.follows.all))!.map((r) => r.roomId), ['1', '2', '3']);

      await tester.tap(find.byKey(const ValueKey('favorite-bulk-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-bulk-unfollow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('favorite-bulk-unfollow-confirm')));
      await tester.pumpAndSettle();

      expect((await tester.runAsync(services.store.follows.all))!.map((r) => r.roomId), ['2']);
      expect(find.byKey(const ValueKey('favorite-bulk-more')), findsNothing);
      await tester.runAsync(services.close);
    });
  });
}
