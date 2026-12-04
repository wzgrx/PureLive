import 'dart:convert';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('pausing and resuming a schedule permanently revokes an older claimed navigation', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final schedules = store.roomSchedules;
    final now = DateTime.utc(2026, 12, 4, 8);
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '324');
    await schedules.put(RoomOpenSchedule.once(id: 'one', room: room, at: now));
    final stale = (await schedules.claimDue(now))!;
    expect(await schedules.isCurrentClaim(stale, now, now), isTrue);
    await schedules.setEnabled('one', false);
    await schedules.setEnabled('one', true);
    expect(await schedules.isCurrentClaim(stale, now, now), isFalse);
    await schedules.releaseClaim(stale, now);
    final current = (await schedules.claimDue(now))!;
    expect(current.claimToken, isNot(stale.claimToken));
    expect((await schedules.all()).single.enabled, isTrue);
    await schedules.completeClaim(stale, now);
    await schedules.releaseClaim(stale, now);
    await schedules.failClaim(stale, now);
    expect(await schedules.isCurrentClaim(current, now, now), isTrue);
    await schedules.completeClaim(current, now);
    await schedules.setEnabled('one', false);
    await schedules.setEnabled('one', true);
    expect(await schedules.claimDue(now), isNull);
    expect((await schedules.all()).single.pendingOccurrence, isNull);
    expect((await schedules.all()).single.lastOccurrence, isNotNull);
  });

  test(
    'batch time edits preserve individual IDs, rooms and pause states, and stale failure cannot undo them',
    () async {
      final store = await memoryStore();
      addTearDown(store.close);
      final schedules = store.roomSchedules;
      final room = LiveRoom(platform: SiteIds.bilibili, roomId: '324');
      final now = DateTime.utc(2026, 12, 4, 8);
      await schedules.putMany([
        RoomOpenSchedule.daily(id: 'first', room: room, minute: 480),
        RoomOpenSchedule.daily(id: 'second', room: room, minute: 490, enabled: false),
        RoomOpenSchedule.daily(id: 'other', room: room, minute: 500),
      ]);
      final selected = (await schedules.all()).take(2).toList();
      final old = (await schedules.claimDue(now))!;
      expect(await schedules.rescheduleMany(selected, dailyMinute: 540), isTrue);
      final rows = await schedules.all();
      expect(rows.map((row) => row.id), ['first', 'second', 'other']);
      expect(rows.map((row) => row.dailyMinute), [540, 540, 500]);
      expect(rows.map((row) => row.enabled), [true, false, true]);
      expect(rows.every((row) => row.room.hasSameIdentity(room)), isTrue);
      expect(await schedules.isCurrentClaim(old, now, now), isFalse);
      await schedules.failClaim(old, now);
      expect((await schedules.all()).first.dispatchFailed, isFalse);
      expect(await schedules.removeMany(selected), isFalse);
      expect(await schedules.rescheduleMany(rows.take(2).toList(), dailyMinute: 1440), isFalse);
      expect((await schedules.all()).map((row) => row.dailyMinute), [540, 540, 500]);
    },
  );

  test('two windows reject a whole stale batch, and cancellation never upserts deleted schedules', () async {
    final dir = Directory.systemTemp.createTempSync('purelive_schedule_batch_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final first = await LiveStore.open(dir, cipher: const FakeCipher());
    final second = await LiveStore.open(dir, cipher: const FakeCipher());
    addTearDown(first.close);
    addTearDown(second.close);
    final room = LiveRoom(platform: SiteIds.douyu, roomId: '324');
    await first.roomSchedules.putMany([
      RoomOpenSchedule.daily(id: 'a', room: room, minute: 480),
      RoomOpenSchedule.daily(id: 'b', room: room, minute: 481),
    ]);
    final old = await first.roomSchedules.all();
    await second.roomSchedules.setEnabled('b', false);
    expect(await first.roomSchedules.setEnabledMany(old, false), isFalse);
    expect((await first.roomSchedules.all()).first.enabled, isTrue);
    final current = await first.roomSchedules.all();
    expect(await second.roomSchedules.removeMany(current), isTrue);
    expect(await first.roomSchedules.rescheduleMany(current, dailyMinute: 600), isFalse);
    expect(await first.roomSchedules.all(), isEmpty);
    await first.roomSchedules.put(RoomOpenSchedule.daily(id: 'a', room: room, minute: 480));
    expect((await first.roomSchedules.all()).single.revision, greaterThan(old.first.revision));
    expect(await first.roomSchedules.setEnabledMany([old.first], false), isFalse);
  });

  test(
    'legacy schedules gain local generations, while portable restore stays paused and never imports generations',
    () async {
      final store = await memoryStore();
      addTearDown(store.close);
      await store.meta.set(
        'rooms.open-schedules.v1',
        jsonEncode([
          {
            'id': 'legacy',
            'platform': SiteIds.bilibili,
            'roomId': '324',
            'nick': 'Legacy',
            'enabled': true,
            'claimed': null,
            'minute': 480,
            'at': null,
          },
        ]),
      );
      final schedules = store.roomSchedules;
      expect((await schedules.all()).single.revision, 0);
      final now = DateTime.utc(2026, 12, 4, 8);
      final old = (await schedules.claimDue(now))!;
      final backup = await schedules.exportBackup();
      expect((backup['items']! as List).single, isNot(contains('revision')));
      await schedules.replaceAll(RoomScheduleStore.inBackup({RoomScheduleStore.backupSection: backup})!);
      expect((await schedules.all()).single.enabled, isFalse);
      expect((await schedules.all()).single.revision, greaterThan(0));
      await schedules.setEnabled('legacy', true);
      expect(await schedules.isCurrentClaim(old, now, now), isFalse);
      await schedules.releaseClaim(old, now);
      expect((await schedules.claimDue(now))?.id, 'legacy');
    },
  );

  test('live batch generations reject delayed observations and leave a different active lease intact', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    final now = DateTime.utc(2026, 12, 4, 8);
    final a = LiveRoom(platform: SiteIds.bilibili, roomId: '324', liveStatus: LiveStatus.live);
    final b = LiveRoom(platform: SiteIds.douyu, roomId: '325', liveStatus: LiveStatus.live);
    await rules.putMany([RoomLiveOpenRule.room(id: 'a', target: a), RoomLiveOpenRule.room(id: 'b', target: b)]);
    final original = await rules.all();
    final stale = await rules.ticketsFor(a);
    await rules.observeVerified(a, now, stale);
    await rules.observeVerified(b, now, await rules.ticketsFor(b));
    final first = (await rules.claimPending(now))!;
    expect(first.room.hasSameIdentity(a), isTrue);
    expect(await rules.setEnabledMany([original.first], false), isTrue);
    expect(await rules.isCurrentClaim(first, now), isFalse);
    final second = (await rules.claimPending(now))!;
    expect(second.room.hasSameIdentity(b), isTrue);
    await rules.finish(first, failed: true);
    expect(await rules.isCurrentClaim(second, now), isTrue);
    final paused = (await rules.all()).first;
    expect(await rules.setEnabledMany([paused], true), isTrue);
    await rules.observeVerified(a, now, stale);
    expect(await rules.claimPending(now), isNull);
    await rules.finish(second);
    expect(await rules.claimPending(now), isNull);
  });

  test(
    'target-set edit keeps original pause states and unrelated targets, adds enabled rooms and tags without duplicates',
    () async {
      final store = await memoryStore();
      addTearDown(store.close);
      final rules = store.roomLiveOpen;
      LiveRoom room(String id) => LiveRoom(platform: SiteIds.bilibili, roomId: id);
      await rules.putMany([
        RoomLiveOpenRule.room(id: 'keep', target: room('1'), enabled: false),
        RoomLiveOpenRule.room(id: 'remove', target: room('2')),
        RoomLiveOpenRule.room(id: 'other', target: room('3'), enabled: false),
      ]);
      final original = await rules.all();
      expect(
        await rules.replaceTargets(original.take(2).toList(), [
          original.first,
          RoomLiveOpenRule.room(id: 'duplicate', target: room('3')),
          RoomLiveOpenRule.room(id: 'new', target: room('4'), enabled: false),
          const RoomLiveOpenRule.tag(id: 'tag-new', tag: 'matches', enabled: false),
        ]),
        isTrue,
      );
      final rows = await rules.all();
      expect(rows.map((row) => row.id), ['keep', 'other', 'new', 'tag-new']);
      expect(rows.map((row) => row.enabled), [false, false, true, true]);
      expect(rows.first.revision, original.first.revision);
      expect(rows[1].revision, original[2].revision);
      expect(await rules.removeMany(original.take(2).toList()), isFalse);
      expect(await rules.all(), hasLength(4));
      expect(await rules.replaceTargets(rows.where((row) => row.id != 'other').toList(), []), isTrue);
      expect((await rules.all()).single.id, 'other');
    },
  );

  test('stale live selections reject every write and old tickets cannot recreate cancelled rules', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '324', liveStatus: LiveStatus.live);
    await rules.putMany([RoomLiveOpenRule.room(id: 'a', target: room), const RoomLiveOpenRule.tag(id: 'b', tag: 'x')]);
    final selected = await rules.all();
    final tickets = await rules.ticketsFor(room);
    await rules.setEnabled('b', false);
    expect(await rules.setEnabledMany(selected, false), isFalse);
    expect(await rules.removeMany(selected), isFalse);
    expect(await rules.replaceTargets(selected, []), isFalse);
    expect((await rules.all()).first.enabled, isTrue);
    expect(await rules.removeMany(await rules.all()), isTrue);
    await rules.observeVerified(room, DateTime.utc(2026, 12, 4), tickets);
    expect(await rules.all(), isEmpty);
    expect(await rules.claimPending(DateTime.utc(2026, 12, 4)), isNull);
  });

  test('an unexecuted pending schedule is never marked completed by pause and resume', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final now = DateTime.utc(2026, 12, 4, 8);
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '324');
    final schedules = store.roomSchedules;
    await schedules.put(RoomOpenSchedule.once(id: 'pending', room: room, at: now));
    final old = (await schedules.claimDue(now))!;
    await schedules.setEnabled('pending', false);
    await schedules.setEnabled('pending', true);
    expect(await schedules.isCurrentClaim(old, now, now), isFalse);
    expect((await schedules.all()).single.lastOccurrence, isNull, reason: 'no route has been applied');
    expect(await schedules.claimDue(now), isNotNull);
  });

  test('legacy consumed occurrences remain consumed through pause and resume without pending metadata', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final now = DateTime.utc(2026, 12, 4, 8);
    final occurrence = 'once:${now.millisecondsSinceEpoch}';
    await store.meta.set(
      'rooms.open-schedules.v1',
      jsonEncode([
        {
          'id': 'legacy-done',
          'platform': SiteIds.bilibili,
          'roomId': '324',
          'nick': 'Legacy',
          'enabled': true,
          'claimed': occurrence,
          'minute': null,
          'at': now.millisecondsSinceEpoch,
        },
      ]),
    );
    final schedules = store.roomSchedules;
    expect(await schedules.claimDue(now), isNull);
    await schedules.setEnabled('legacy-done', false);
    await schedules.setEnabled('legacy-done', true);
    expect(await schedules.claimDue(now), isNull);
    expect((await schedules.all()).single.lastOccurrence, occurrence);
  });

  test('a persisted pending daily claim is not consumed and does not block tomorrow or allow old completion', () async {
    final dir = Directory.systemTemp.createTempSync('purelive_schedule_pending_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final now = DateTime.utc(2026, 12, 4, 8);
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '324');
    final first = await LiveStore.open(dir, cipher: const FakeCipher());
    await first.roomSchedules.put(RoomOpenSchedule.daily(id: 'daily', room: room, minute: 480));
    final old = (await first.roomSchedules.claimDue(now))!;
    expect((await first.roomSchedules.all()).single.lastOccurrence, isNull);
    final backup = await first.roomSchedules.exportBackup();
    expect(jsonEncode(backup), isNot(contains('pending')));
    expect(jsonEncode(backup), isNot(contains('revision')));
    await first.close();
    final second = await LiveStore.open(dir, cipher: const FakeCipher());
    addTearDown(second.close);
    expect((await second.roomSchedules.all()).single.claimToken, old.claimToken);
    expect(await second.roomSchedules.claimDue(now), isNull);
    final tomorrow = now.add(const Duration(days: 1));
    final current = (await second.roomSchedules.claimDue(tomorrow))!;
    expect(current.claimToken, isNot(old.claimToken));
    await second.roomSchedules.completeClaim(old, now);
    await second.roomSchedules.releaseClaim(old, now);
    expect(await second.roomSchedules.isCurrentClaim(current, tomorrow, tomorrow), isTrue);
    await second.roomSchedules.completeClaim(current, tomorrow);
    expect((await second.roomSchedules.all()).single.lastOccurrence, 'day:2026-12-5');
    expect((await second.roomSchedules.all()).single.pendingOccurrence, isNull);
  });
}
