import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/rooms/foreground_live_open.dart';
import 'package:pure_live/shared/rooms/foreground_room_open.dart';

import '../support.dart';

void main() {
  test('a deferred lease release wakes an eligible window before the receipt expires', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: 'waiting', liveStatus: LiveStatus.live);
    await store.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'waiting', target: room));
    await store.roomLiveOpen.observeVerified(room, DateTime.now(), await store.roomLiveOpen.ticketsFor(room));
    // This exact durable claim represents an independent window in native retirement.
    final other = (await store.roomLiveOpen.claimPending(DateTime.now(), policy: const RoomLiveOpenPolicy()))!;
    var opened = 0;
    final waiting = ForegroundLiveOpen(
      store: store,
      foreground: () => true,
      canOpen: () => true,
      openRoom: (_, expected) async {
        if (!await expected()) throw const RoomOpenDeferred();
        opened++;
      },
    )..start();
    addTearDown(() async {
      await waiting.dispose();
      await store.close();
    });
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(opened, 0, reason: 'the other window still owns the active dispatch');
    await store.roomLiveOpen.finish(other, deferred: true);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(opened, 1, reason: 'lease release must shorten the old two-minute active-claim deadline');
  });
}
