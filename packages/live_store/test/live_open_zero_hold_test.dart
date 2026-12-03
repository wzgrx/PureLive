import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('zero hold removes cooldown but never permits two window dispatches in flight', () async {
    final at = DateTime.utc(2026, 12, 3, 12);
    final dir = await Directory.systemTemp.createTemp('purelive-zero-hold-two-owners-');
    final one = await LiveStore.open(dir, cipher: const FakeCipher(), shared: true, now: () => at);
    final two = await LiveStore.open(dir, cipher: const FakeCipher(), shared: true, now: () => at);
    addTearDown(() async {
      await one.close();
      await two.close();
      await dir.delete(recursive: true);
    });
    final rooms = [
      for (var id = 1; id <= 2; id++) LiveRoom(platform: SiteIds.bilibili, roomId: '$id', liveStatus: LiveStatus.live),
    ];
    await one.roomLiveOpen.putMany([
      for (final room in rooms) RoomLiveOpenRule.room(id: 'preset-${room.roomId}', target: room),
    ]);
    for (final room in rooms) {
      await one.roomLiveOpen.observeVerified(room, at, await one.roomLiveOpen.ticketsFor(room));
    }
    final first = (await one.roomLiveOpen.claimPending(at))!;
    expect(first.room.roomId, '1');
    expect(await two.roomLiveOpen.isCurrentClaim(first, at), isTrue);
    expect(
      await two.roomLiveOpen.claimPending(at),
      isNull,
      reason: 'another window must wait for the first applied/deferred/failed navigation receipt',
    );
    await one.roomLiveOpen.finish(first, finishedAt: at);
    final second = await two.roomLiveOpen.claimPending(at);
    expect(second?.room.roomId, '2', reason: 'zero hold adds no post-finish cooldown');
    expect(await one.roomLiveOpen.isCurrentClaim(first, at), isFalse);
    expect(await one.roomLiveOpen.isCurrentClaim(second!, at), isTrue);
  });
}
