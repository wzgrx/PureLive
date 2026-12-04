import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/rooms/auto_room_fallback.dart';
import 'package:pure_live/shared/rooms/auto_room_switch.dart';

import '../multiview/multiview_support.dart';

class _Site extends RoomsSite {
  final asked = <String>[];
  final held = <String, Completer<LiveRoom>>{};
  int popular = 0;
  int categories = 0;
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    asked.add(roomId);
    if (held[roomId] case final gate?) return await gate.future;
    return pickRoom(roomId, status: offline.contains(roomId) ? LiveStatus.offline : LiveStatus.live);
  }

  @override
  Future<List<LiveRoom>> getRecommendRooms({int page = 1, int pageSize = 30}) async {
    popular++;
    return [pickRoom('popular')];
  }

  @override
  Future<List<LiveRoom>> getCategoryRooms(LiveArea category, {int page = 1, int pageSize = 30}) async {
    categories++;
    return [pickRoom('category')];
  }
}

class _WidePopularSite extends _Site {
  @override
  Future<List<LiveRoom>> getRecommendRooms({int page = 1, int pageSize = 30}) async => [
    for (var i = 0; i < 30; i++) pickRoom('wide$i'),
  ];
}

void ended(AutoRoomSwitch value) => value.update(
  room: pickRoom('a', status: LiveStatus.offline),
  playback: const PlaybackState(),
  resolving: false,
  unavailable: false,
);
Future<void> tick(WidgetTester tester, [int seconds = 1]) async {
  await tester.pump(Duration(seconds: seconds));
  await tester.pump();
}

Future<LiveStore> storeFor(WidgetTester tester) async => (await tester.runAsync(() async {
  final store = await memoryStore();
  await store.settings.set(Settings.autoSwitchLiveFollows, true);
  await store.follows.add(pickRoom('a'));
  return store;
}))!;
void main() {
  test('invalid or partial fallback settings fail closed without inventing a target', () {
    for (final raw in <Map<String, Object?>>[
      {},
      {'mode': 'unknown'},
      {'mode': 'popular'},
      {
        'mode': 'category',
        'platform': 'bilibili',
        'area': {'platform': 'bilibili', 'areaId': <Object?>[]},
      },
    ]) {
      expect(AutoRoomFallback.fromJson(raw).mode, AutoRoomFallbackMode.stop);
    }
  });
  for (final probe in [false, true]) {
    testWidgets('offline/unknown follow probing is explicit: $probe', (tester) async {
      final store = await storeFor(tester);
      final site = _Site();
      final switched = <LiveRoom>[];
      await tester.runAsync(() async {
        await store.follows.add(pickRoom('b', status: LiveStatus.offline));
        await store.settings.set(Settings.autoSwitchProbeAllFollows, probe);
      });
      final automatic = AutoRoomSwitch(store: store, siteOf: (_) => site, onSwitch: switched.add, maySwitch: () => true)
        ..setRoom(pickRoom('a'));
      ended(automatic);
      await tick(tester);
      expect(site.asked, probe ? ['b'] : isEmpty);
      expect(switched.map((r) => r.roomId), probe ? ['b'] : isEmpty);
      automatic.dispose();
      await tester.runAsync(store.close);
    });
  }
  for (final mode in ['queue', 'popular', 'category']) {
    testWidgets('primary follows precede an explicit $mode fallback without adding follows', (tester) async {
      final store = await storeFor(tester);
      final site = _Site();
      final switched = <LiveRoom>[];
      await tester.runAsync(() async {
        await store.follows.add(pickRoom('b'));
        site.offline.add('b');
        await store.savedRoomQueue.add(pickRoom('queue'));
        await store.settings.set(Settings.autoSwitchFallback, {
          'mode': mode,
          'platform': SiteIds.bilibili,
          'area': const LiveArea(platform: SiteIds.bilibili, areaId: 'game').toJson(),
        });
      });
      final automatic = AutoRoomSwitch(store: store, siteOf: (_) => site, onSwitch: switched.add, maySwitch: () => true)
        ..setRoom(pickRoom('a'));
      ended(automatic);
      await tick(tester);
      expect(site.asked, ['b', mode]);
      expect(switched.single.roomId, mode);
      expect((await tester.runAsync(store.follows.all))!.map((r) => r.roomId), ['a', 'b']);
      automatic.dispose();
      await tester.runAsync(store.close);
    });
  }
  testWidgets('a queue round checks at most 20 candidates and stops rather than polling offline rooms', (tester) async {
    final store = await storeFor(tester);
    final site = _Site();
    final switched = <LiveRoom>[];
    await tester.runAsync(() async {
      await store.settings.set(Settings.autoSwitchFallback, {'mode': 'queue'});
      final rooms = [for (var i = 0; i < 21; i++) pickRoom('q$i')];
      site.offline.addAll(rooms.map((r) => r.roomId));
      await store.savedRoomQueue.addMany(rooms);
    });
    final automatic = AutoRoomSwitch(store: store, siteOf: (_) => site, onSwitch: switched.add, maySwitch: () => true)
      ..setRoom(pickRoom('a'));
    ended(automatic);
    await tick(tester);
    expect(site.asked, hasLength(20));
    expect(automatic.exhausted, isTrue);
    await tick(tester, 600);
    expect(site.asked, hasLength(20));
    expect(switched, isEmpty);
    automatic.dispose();
    await tester.runAsync(store.close);
  });
  testWidgets('removing a queue candidate fences its delayed detail result', (tester) async {
    final store = await storeFor(tester);
    final site = _Site();
    final gate = Completer<LiveRoom>();
    site.held['queue'] = gate;
    final switched = <LiveRoom>[];
    await tester.runAsync(() async {
      await store.settings.set(Settings.autoSwitchFallback, {'mode': 'queue'});
      await store.savedRoomQueue.add(pickRoom('queue'));
    });
    final automatic = AutoRoomSwitch(store: store, siteOf: (_) => site, onSwitch: switched.add, maySwitch: () => true)
      ..setRoom(pickRoom('a'));
    ended(automatic);
    await tick(tester);
    await tester.runAsync(() => store.savedRoomQueue.remove(pickRoom('queue')));
    gate.complete(pickRoom('queue'));
    await tick(tester);
    expect(switched, isEmpty);
    automatic.dispose();
    await tester.runAsync(store.close);
  });
  testWidgets('newly online follow evidence allows a stopped round to check the new candidate once', (tester) async {
    final store = await storeFor(tester);
    final site = _Site();
    final switched = <LiveRoom>[];
    await tester.runAsync(() => store.follows.add(pickRoom('b', status: LiveStatus.offline)));
    final automatic = AutoRoomSwitch(store: store, siteOf: (_) => site, onSwitch: switched.add, maySwitch: () => true)
      ..setRoom(pickRoom('a'));
    ended(automatic);
    await tick(tester);
    expect(automatic.exhausted, isTrue);
    await tester.runAsync(() => store.follows.update([pickRoom('b')]));
    await tick(tester);
    expect(site.asked, ['b']);
    expect(switched.single.roomId, 'b');
    automatic.dispose();
    await tester.runAsync(store.close);
  });
  testWidgets('a timed out primary candidate permits one bounded fallback and ignores its late response', (
    tester,
  ) async {
    final store = await storeFor(tester);
    final site = _Site();
    final gate = Completer<LiveRoom>();
    site.held['b'] = gate;
    final switched = <LiveRoom>[];
    await tester.runAsync(() async {
      await store.follows.add(pickRoom('b'));
      await store.settings.set(Settings.autoSwitchFallback, {'mode': 'popular', 'platform': SiteIds.bilibili});
    });
    final automatic = AutoRoomSwitch(
      store: store,
      siteOf: (_) => site,
      onSwitch: switched.add,
      maySwitch: () => true,
      lookupTimeout: const Duration(seconds: 2),
    )..setRoom(pickRoom('a'));
    addTearDown(() async {
      automatic.dispose();
      if (!gate.isCompleted) gate.complete(pickRoom('b'));
      await tester.runAsync(store.close);
    });
    ended(automatic);
    await tick(tester);
    await tick(tester, 3);
    expect(site.popular, 1);
    expect(site.asked, ['b', 'popular']);
    expect(automatic.exhausted, isFalse);
    expect(switched.map((room) => room.roomId), ['popular']);
    gate.complete(pickRoom('b'));
    await tick(tester, 60);
    expect(site.popular, 1);
    expect(site.asked, ['b', 'popular']);
    expect(switched.map((room) => room.roomId), ['popular']);
  });
  testWidgets('explicitly readding a failed queue reference permits one fresh check', (tester) async {
    final store = await storeFor(tester);
    final site = _Site()..offline.add('queue');
    final switched = <LiveRoom>[];
    await tester.runAsync(() async {
      await store.settings.set(Settings.autoSwitchFallback, {'mode': 'queue'});
      await store.savedRoomQueue.add(pickRoom('queue'));
    });
    final automatic = AutoRoomSwitch(store: store, siteOf: (_) => site, onSwitch: switched.add, maySwitch: () => true)
      ..setRoom(pickRoom('a'));
    ended(automatic);
    await tick(tester);
    expect(automatic.exhausted, isTrue);
    await tester.runAsync(() => store.savedRoomQueue.remove(pickRoom('queue')));
    await tick(tester);
    site.offline.clear();
    await tester.runAsync(() => store.savedRoomQueue.add(pickRoom('queue')));
    await tick(tester);
    expect(site.asked, ['queue', 'queue']);
    expect(switched.single.roomId, 'queue');
    automatic.dispose();
    await tester.runAsync(store.close);
  });
  testWidgets('recommendations stay bounded even when an adapter ignores page size, with randomized source order', (
    tester,
  ) async {
    final store = await storeFor(tester);
    final site = _WidePopularSite()..offline.addAll([for (var i = 0; i < 30; i++) 'wide$i']);
    final switched = <LiveRoom>[];
    await tester.runAsync(
      () => store.settings.set(Settings.autoSwitchFallback, {'mode': 'popular', 'platform': SiteIds.bilibili}),
    );
    final automatic = AutoRoomSwitch(
      store: store,
      siteOf: (_) => site,
      onSwitch: switched.add,
      maySwitch: () => true,
      random: math.Random(7),
    )..setRoom(pickRoom('a'));
    ended(automatic);
    await tick(tester);
    final ordered = [for (var i = 0; i < 20; i++) 'wide$i'];
    expect(site.asked.toSet(), ordered.toSet());
    expect(site.asked, isNot(ordered));
    expect(automatic.exhausted, isTrue);
    automatic.dispose();
    await tester.runAsync(store.close);
  });
}
