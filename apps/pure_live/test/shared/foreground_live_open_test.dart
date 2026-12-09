import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/rooms/foreground_live_open.dart';
import 'package:pure_live/shared/rooms/foreground_room_open.dart';

import '../support.dart';

void main() {
  test('issue293 simultaneously verified presets do not immediately replace each other', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final rooms = [
      for (var i = 1; i <= 2; i++) LiveRoom(platform: SiteIds.bilibili, roomId: '$i', liveStatus: LiveStatus.live),
    ];
    for (final room in rooms) {
      await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'preset-${room.roomId}', target: room));
      await store.roomLiveOpen.observeVerified(room, DateTime.now(), await store.roomLiveOpen.ticketsFor(room));
    }
    final opened = <String>[];
    final consumer = ForegroundLiveOpen(
      store: store,
      foreground: () => true,
      canOpen: () => true,
      openRoom: (room, expected) async {
        if (await expected()) opened.add(room.roomId);
      },
    )..start();
    addTearDown(() async {
      await consumer.dispose();
      await store.close();
    });
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(opened, ['1']);
  });

  test('issue293 fresh armed receipt opens without enabling unrelated automatic favorites polling', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: 'manual', liveStatus: LiveStatus.live);
    await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'manual', target: room));
    var count = 0;
    final consumer = ForegroundLiveOpen(
      store: store,
      foreground: () => true,
      canOpen: () => true,
      openRoom: (_, expected) async {
        if (await expected()) count++;
      },
    )..start();
    addTearDown(() async {
      await consumer.dispose();
      await store.close();
    });
    await store.roomLiveOpen.observeVerified(room, DateTime.now(), await store.roomLiveOpen.ticketsFor(room));
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(store.settings.get(Settings.autoRefreshFavorite), isFalse);
    expect(count, 1);
  });

  test('modal/background windows do not consume verified events; one eligible owner consumes once', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    await store.settings.set(Settings.autoRefreshFavorite, true);
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '1', liveStatus: LiveStatus.live);
    await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'one', target: room));
    var foreground = false;
    var modal = true;
    var count = 0;
    final opened = Completer<void>();
    final consumer = ForegroundLiveOpen(
      store: store,
      foreground: () => foreground,
      canOpen: () => !modal,
      openRoom: (_, stillExpected) async {
        count++;
        if (!opened.isCompleted) opened.complete();
      },
    )..start();
    addTearDown(() async {
      await consumer.dispose();
      await store.close();
    });
    await store.roomLiveOpen.observeVerified(room, DateTime.now(), await store.roomLiveOpen.ticketsFor(room));
    await pumpEventQueue();
    expect(count, 0);
    foreground = true;
    consumer.conditionsChanged();
    await pumpEventQueue();
    expect(count, 0);
    modal = false;
    consumer.conditionsChanged();
    await opened.future.timeout(const Duration(seconds: 5));
    await store.roomLiveOpen.observeVerified(room, DateTime.now(), await store.roomLiveOpen.ticketsFor(room));
    await pumpEventQueue();
    expect(count, 1);
  });
  test('a harmless opener deferral waits before retrying and never spins on its own receipt writes', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    await store.settings.set(Settings.autoRefreshFavorite, true);
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '1', liveStatus: LiveStatus.live);
    await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'one', target: room));
    var count = 0;
    final opened = Completer<void>();
    final consumer = ForegroundLiveOpen(
      store: store,
      foreground: () => true,
      canOpen: () => true,
      openRoom: (_, stillExpected) async {
        if (++count == 1) throw const RoomOpenDeferred();
        opened.complete();
      },
    )..start();
    addTearDown(() async {
      await consumer.dispose();
      await store.close();
    });
    await store.roomLiveOpen.observeVerified(room, DateTime.now(), await store.roomLiveOpen.ticketsFor(room));
    await opened.future.timeout(const Duration(seconds: 5));
    expect(count, 2);
  });
  test('a rule paused during native retirement revokes the consumer navigation predicate', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    await store.settings.set(Settings.autoRefreshFavorite, true);
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '1', liveStatus: LiveStatus.live);
    await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'one', target: room));
    final entered = Completer<void>();
    final release = Completer<void>();
    var navigated = 0;
    final consumer = ForegroundLiveOpen(
      store: store,
      foreground: () => true,
      canOpen: () => true,
      openRoom: (room, stillExpected) async {
        entered.complete();
        await release.future;
        if (!await stillExpected()) throw const RoomOpenDeferred();
        navigated++;
      },
    )..start();
    await store.roomLiveOpen.observeVerified(room, DateTime.now(), await store.roomLiveOpen.ticketsFor(room));
    await entered.future.timeout(const Duration(seconds: 5));
    await store.roomLiveOpen.setEnabled('one', false);
    release.complete();
    await consumer.dispose();
    expect(navigated, 0);
    expect((await store.roomLiveOpen.all()).single.enabled, isFalse);
    await store.close();
  });
}
