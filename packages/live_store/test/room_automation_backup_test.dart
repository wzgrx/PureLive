import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  final now = DateTime.utc(2026, 12, 1, 8);
  final one = LiveRoom(
    platform: SiteIds.bilibili,
    roomId: '1',
    nick: 'One',
    httpHeaders: const {'cookie': 'synthetic-session'},
  );
  final two = LiveRoom(platform: SiteIds.douyu, roomId: '2', nick: 'Two');
  test('full backup restores independent tasks paused and queue order without credentials or claims', () async {
    final source = await memoryStore();
    final target = await memoryStore();
    addTearDown(source.close);
    addTearDown(target.close);
    await source.savedRoomQueue.addMany([one, two]);
    await source.roomSchedules.put(RoomOpenSchedule.daily(id: 'daily', room: one, minute: 480));
    await source.roomSchedules.claimDue(now);
    final backup = await BackupService(source).exportAll(includeSettings: false);
    expect(jsonEncode(backup), isNot(contains('synthetic-session')));
    expect((backup[RoomScheduleStore.backupSection]! as Map)['items'].toString(), isNot(contains('claimed')));
    await BackupService(target).restoreAll(backup);
    expect((await target.savedRoomQueue.all()).map((r) => r.identityKey), ['bilibili:1', 'douyu:2']);
    final task = (await target.roomSchedules.all()).single;
    expect(task.enabled, isFalse);
    expect(task.lastOccurrence, isNull);
    expect(await target.roomSchedules.claimDue(now), isNull);
    await target.roomSchedules.setEnabled(task.id, true);
    expect((await target.roomSchedules.claimDue(now))?.id, 'daily');
  });
  test('bad automation section rejects the entire restore before changing follows or local queue', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.follows.add(one);
    await store.savedRoomQueue.add(one);
    final backup = await BackupService(store).exportAll();
    backup[RoomScheduleStore.backupSection] = {
      'version': 1,
      'items': [
        {'id': 'broken'},
      ],
    };
    await expectLater(
      BackupService(store).restoreAll(backup, clear: () => store.follows.replaceAll(<LiveRoom>[])),
      throwsA(isA<FormatException>()),
    );
    expect((await store.follows.all()).single.identityKey, one.identityKey);
    expect((await store.savedRoomQueue.all()).single.identityKey, one.identityKey);
  });
  test('older backups preserve queue and task and failure pauses only the claimed unchanged task', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.savedRoomQueue.add(one);
    await store.roomSchedules.put(RoomOpenSchedule.once(id: 'once', room: one, at: now));
    await BackupService(store).restoreAll({
      'backupVersion': 3,
      'favorite': {'favoriteRooms': <Object?>[]},
    });
    expect(await store.savedRoomQueue.all(), hasLength(1));
    expect(await store.roomSchedules.all(), hasLength(1));
    final claim = (await store.roomSchedules.claimDue(now))!;
    await store.roomSchedules.failClaim(claim, now);
    final failed = (await store.roomSchedules.all()).single;
    expect(failed.enabled, isFalse);
    expect(failed.dispatchFailed, isTrue);
    expect(await store.roomSchedules.claimDue(now), isNull);
    await store.roomSchedules.remove('once');
    await store.roomSchedules.failClaim(claim, now);
    expect(await store.roomSchedules.all(), isEmpty);
  });
  test('batch queue appends deduplicated valid identities once and preserves local order on merge', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final result = await store.savedRoomQueue.addMany([one, one, two, LiveRoom(platform: 'unknown', roomId: '3')]);
    expect(result, (added: 2, duplicates: 1, invalid: 1, full: 0));
    await store.savedRoomQueue.mergeAll([two, LiveRoom(platform: SiteIds.huya, roomId: '3')]);
    expect((await store.savedRoomQueue.all()).map((r) => r.roomId), ['1', '2', '3']);
  });
}
