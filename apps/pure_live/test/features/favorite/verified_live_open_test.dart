import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';

import '../../support.dart';

LiveRoom room(String platform, String id) => LiveRoom(platform: platform, roomId: id, liveStatus: LiveStatus.live);

class _Site extends LiveSite {
  new(this.id);
  @override
  final String id;
  @override
  String get name => id;
  final requested = <String>[];
  final firstEntered = Completer<void>();
  final releaseFirst = Completer<void>();
  final secondEntered = Completer<void>();
  bool gateFirst = false;
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    requested.add(roomId);
    if (roomId == '1' && gateFirst) {
      gateFirst = false;
      firstEntered.complete();
      await releaseFirst.future;
    }
    if (roomId == '2' && !secondEntered.isCompleted) secondEntered.complete();
    return room(id, roomId);
  }
}

class _Batch extends _Site implements LiveSiteFollowBatchRefresher {
  new() : super(SiteIds.bilibili);
  @override
  Future<Map<String, LiveRoom>> refreshFollowBatch(List<LiveRoom> rooms) async => {
    for (final r in rooms) r.identityKey: r,
  };
}

void main() {
  test('issue293 manual verified refresh triggers armed presets with automatic favorites refresh off', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final site = _Site(SiteIds.bilibili);
    await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'manual', target: room(site.id, '1')));
    await store.follows.add(room(site.id, '1'));
    final controller = FavoriteController(
      store: store,
      refresher: FollowRefresher(sites: SiteRegistry({site.id: () => site})),
    )..start();
    addTearDown(() async {
      controller.dispose();
      await controller.verifiedObservationsSettled();
      await store.close();
    });
    await controller.firstCheck;
    await pumpEventQueue();
    await controller.refreshAll(visible: false);
    await controller.verifiedObservationsSettled();
    expect(store.settings.get(Settings.autoRefreshFavorite), isFalse);
    expect(site.requested, contains('1'));
    expect((await store.roomLiveOpen.claimPending(DateTime.now()))?.room.roomId, '1');
  });

  setUpAll(loadStrings);
  test('verified batch rooms arrive while an independent slow platform is still resolving', () async {
    final fast = _Batch();
    final slow = _Site(SiteIds.huya)..gateFirst = true;
    final refresher = FollowRefresher(sites: SiteRegistry({fast.id: () => fast, slow.id: () => slow}));
    final observed = <String>[];
    final checking = refresher.refresh(
      [room(fast.id, '1'), room(fast.id, '2'), room(slow.id, '1')],
      concurrency: 2,
      onVerified: (r, _) => observed.add(r.identityKey),
    );
    await slow.firstEntered.future;
    await pumpEventQueue();
    expect(observed.toSet(), {'bilibili:1', 'bilibili:2'});
    slow.releaseFirst.complete();
    expect((await checking).failed, 0);
    expect(observed, hasLength(3));
  });
  test(
    'arming a non-followed target during a full pass schedules a real verification instead of coalescing it away',
    () async {
      final store = await LiveStore.memory(cipher: FakeCipher());
      final site = _Site(SiteIds.bilibili)..gateFirst = true;
      await store.settings.set(Settings.autoRefreshFavorite, true);
      await store.follows.add(room(site.id, '1'));
      final controller = FavoriteController(
        store: store,
        refresher: FollowRefresher(sites: SiteRegistry({site.id: () => site})),
      )..start();
      addTearDown(() async {
        controller.dispose();
        await controller.verifiedObservationsSettled();
        await store.close();
      });
      await site.firstEntered.future;
      await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'not-followed', target: room(site.id, '2')));
      await pumpEventQueue();
      site.releaseFirst.complete();
      await site.secondEntered.future.timeout(const Duration(seconds: 5));
      await controller.refreshAll(visible: false);
      await controller.verifiedObservationsSettled();
      expect((await store.follows.all()).map((r) => r.roomId), ['1']);
      expect((await store.roomLiveOpen.claimPending(DateTime.now()))?.room.roomId, '2');
    },
  );
  test('a preset disabled while its room request is pending cannot create a receipt', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final site = _Site(SiteIds.bilibili)..gateFirst = true;
    await store.settings.set(Settings.autoRefreshFavorite, true);
    await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'delayed', target: room(site.id, '1')));
    final controller = FavoriteController(
      store: store,
      refresher: FollowRefresher(sites: SiteRegistry({site.id: () => site})),
    )..start();
    addTearDown(() async {
      controller.dispose();
      await controller.verifiedObservationsSettled();
      await store.close();
    });
    await site.firstEntered.future;
    await store.roomLiveOpen.setEnabled('delayed', false);
    site.releaseFirst.complete();
    await controller.firstCheck;
    await controller.verifiedObservationsSettled();
    expect(await store.roomLiveOpen.claimPending(DateTime.now()), isNull);
    expect(await store.follows.all(), isEmpty);
  });
}
