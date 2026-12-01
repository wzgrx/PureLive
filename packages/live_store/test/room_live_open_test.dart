import 'dart:convert';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

LiveRoom room({LiveStatus status = LiveStatus.live, DateTime? started}) =>
    LiveRoom(platform: SiteIds.bilibili, roomId: '1', nick: 'Test', liveStatus: status, startedAt: started);
void main() {
  final now = DateTime.utc(2026, 12, 1, 12);
  test('only explicit fresh tickets can open; repeated live/unknown/reconnect observations deduplicate', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    expect(await rules.claimPending(now), isNull);
    final tickets = await rules.ticketsFor(room());
    await rules.observeVerified(room(), now, tickets);
    final first = (await rules.claimPending(now))!;
    await rules.finish(first);
    await rules.observeVerified(room(), now.add(const Duration(seconds: 10)), tickets);
    await rules.observeVerified(room(status: LiveStatus.unknown), now.add(const Duration(seconds: 20)), tickets);
    await rules.observeVerified(room(status: LiveStatus.offline), now.add(const Duration(seconds: 30)), tickets);
    await rules.observeVerified(room(), now.add(const Duration(seconds: 45)), tickets);
    expect(await rules.claimPending(now.add(const Duration(seconds: 45))), isNull);
    await rules.observeVerified(room(status: LiveStatus.offline), now.add(const Duration(minutes: 1)), tickets);
    await rules.observeVerified(room(), now.add(const Duration(minutes: 4)), tickets);
    expect(await rules.claimPending(now.add(const Duration(minutes: 4))), isNotNull);
  });
  test(
    'a verified unseen public broadcast opens once without an offline sample, never flaps known simulcasts',
    () async {
      final store = await memoryStore();
      addTearDown(store.close);
      final rules = store.roomLiveOpen;
      await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
      final tickets = await rules.ticketsFor(room());
      LiveRoom current(String? id) => room().copyWith(broadcastId: id);
      await rules.observeVerified(current('A'), now, tickets);
      await rules.finish((await rules.claimPending(now))!);
      await rules.observeVerified(current('B'), now.add(const Duration(seconds: 10)), tickets);
      final restarted = await rules.claimPending(now.add(const Duration(seconds: 10)));
      expect(restarted, isNotNull, reason: 'a new actual broadcast must not depend on seeing an offline poll');
      await rules.finish(restarted!);
      for (final (index, id) in ['A', 'B', null, 'A', 'B'].indexed) {
        final at = now.add(Duration(seconds: 20 + index));
        await rules.observeVerified(
          current(id).copyWith(startedAt: id == null ? null : now.subtract(Duration(hours: id == 'A' ? 2 : 1))),
          at,
          tickets,
        );
        expect(
          await rules.claimPending(at),
          isNull,
          reason: 'known simultaneous ids and missing metadata cannot retrigger',
        );
      }
      final at = now.add(const Duration(minutes: 1));
      await rules.observeVerified(current('C'), at, tickets);
      expect(await rules.claimPending(at), isNotNull);
    },
  );

  test('first learning a broadcast id does not re-open an already delivered unknown-id session', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    final tickets = await rules.ticketsFor(room());
    await rules.observeVerified(room(), now, tickets);
    await rules.finish((await rules.claimPending(now))!);
    final at = now.add(const Duration(seconds: 10));
    await rules.observeVerified(room().copyWith(broadcastId: 'first-known'), at, tickets);
    expect(await rules.claimPending(at), isNull);
  });

  test('editing, pausing, deleting or rearming invalidates delayed observations and stale claims', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    final old = await rules.ticketsFor(room());
    await rules.setEnabled('one', false);
    await rules.observeVerified(room(), now, old);
    expect(await rules.claimPending(now), isNull);
    await rules.setEnabled('one', true);
    await rules.observeVerified(room(), now, old);
    expect(await rules.claimPending(now), isNull);
    final current = await rules.ticketsFor(room());
    await rules.observeVerified(room(), now, current);
    final claim = (await rules.claimPending(now))!;
    await rules.remove('one');
    await rules.finish(claim, failed: true);
    expect(await rules.all(), isEmpty);
  });
  test('a tag and explicit rule share one room event and membership is rechecked after the request', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final tag = (await store.tags.add('Matches'))!;
    await store.follows.add(room());
    await store.tags.setTagsOf(room(), [tag.id]);
    final rules = store.roomLiveOpen;
    await rules.put(RoomLiveOpenRule.tag(id: 'tag', tag: tag.id));
    final obsolete = await rules.ticketsFor(room());
    await store.tags.setTagsOf(room(), []);
    await rules.observeVerified(room(), now, obsolete);
    expect(await rules.claimPending(now), isNull);
    await store.tags.setTagsOf(room(), [tag.id]);
    await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    final tickets = await rules.ticketsFor(room());
    expect(tickets, hasLength(2));
    await rules.observeVerified(room(), now, tickets);
    expect(await rules.claimPending(now), isNotNull);
    expect(await rules.claimPending(now), isNull);
  });
  test('real new start time triggers once while future or small timestamp jitter does not', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    final tickets = await rules.ticketsFor(room());
    await rules.observeVerified(room(started: now.subtract(const Duration(hours: 1))), now, tickets);
    await rules.finish((await rules.claimPending(now))!);
    await rules.observeVerified(
      room(started: now.subtract(const Duration(hours: 1, seconds: -3))),
      now.add(const Duration(seconds: 3)),
      tickets,
    );
    await rules.observeVerified(
      room(started: now.add(const Duration(days: 1))),
      now.add(const Duration(seconds: 5)),
      tickets,
    );
    expect(await rules.claimPending(now.add(const Duration(seconds: 5))), isNull);
    await rules.observeVerified(room(started: now), now.add(const Duration(seconds: 10)), tickets);
    expect(await rules.claimPending(now.add(const Duration(seconds: 10))), isNotNull);
  });
  test('late offline replies cannot overwrite a newer live observation and pending events expire', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    final tickets = await rules.ticketsFor(room());
    await rules.observeVerified(room(), now, tickets);
    await rules.observeVerified(room(status: LiveStatus.offline), now.subtract(const Duration(seconds: 1)), tickets);
    final claim = (await rules.claimPending(now))!;
    await rules.finish(claim, deferred: true);
    expect(await rules.claimPending(now.add(const Duration(minutes: 3))), isNull);
  });
  test('failed navigation pauses matching unchanged rules; restore exports no credentials or observations', () async {
    final store = await memoryStore();
    final target = await memoryStore();
    addTearDown(store.close);
    addTearDown(target.close);
    final rules = store.roomLiveOpen;
    await rules.put(
      RoomLiveOpenRule.room(
        id: 'one',
        target: room().copyWith(httpHeaders: const {'Cookie': 'synthetic-secret'}),
      ),
    );
    await rules.observeVerified(room(), now, await rules.ticketsFor(room()));
    final claim = (await rules.claimPending(now))!;
    await rules.finish(claim, failed: true);
    final failed = (await rules.all()).single;
    expect(failed.enabled, isFalse);
    expect(failed.failed, isTrue);
    await rules.setEnabled('one', true);
    final backup = await rules.exportBackup();
    expect(jsonEncode(backup), isNot(contains('synthetic-secret')));
    expect(jsonEncode(backup), isNot(contains('pending')));
    final parsed = RoomLiveOpenStore.inBackup({RoomLiveOpenStore.backupSection: backup})!;
    await target.roomLiveOpen.restore(parsed);
    expect((await target.roomLiveOpen.all()).single.enabled, isFalse);
    expect(await target.roomLiveOpen.claimPending(now), isNull);
  });
  test('two independently opened SQLite connections produce one receipt and one claim', () async {
    final dir = await Directory.systemTemp.createTemp('purelive-live-open-race-');
    final one = await LiveStore.open(dir, cipher: const FakeCipher(), shared: true);
    final two = await LiveStore.open(dir, cipher: const FakeCipher(), shared: true);
    addTearDown(() async {
      await one.close();
      await two.close();
      await dir.delete(recursive: true);
    });
    await one.roomLiveOpen.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    final tickets = await one.roomLiveOpen.ticketsFor(room());
    await Future.wait([
      one.roomLiveOpen.observeVerified(room(), now, tickets),
      two.roomLiveOpen.observeVerified(room(), now, tickets),
    ]);
    final claims = await Future.wait([one.roomLiveOpen.claimPending(now), two.roomLiveOpen.claimPending(now)]);
    expect(claims.whereType<RoomLiveOpenClaim>(), hasLength(1));
  });
  test('scheduled occurrences also claim once across independent SQLite connections', () async {
    final dir = await Directory.systemTemp.createTemp('purelive-schedule-race-');
    final one = await LiveStore.open(dir, cipher: const FakeCipher(), shared: true);
    final two = await LiveStore.open(dir, cipher: const FakeCipher(), shared: true);
    addTearDown(() async {
      await one.close();
      await two.close();
      await dir.delete(recursive: true);
    });
    await one.roomSchedules.put(RoomOpenSchedule.once(id: 'once', room: room(), at: now));
    final claims = await Future.wait([one.roomSchedules.claimDue(now), two.roomSchedules.claimDue(now)]);
    expect(claims.whereType<RoomOpenSchedule>(), hasLength(1));
  });
  test('an undelivered old live event requires fresh network evidence and then opens only once', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    final tickets = await rules.ticketsFor(room());
    await rules.observeVerified(room(), now, tickets);
    final later = now.add(const Duration(minutes: 3));
    expect(await rules.claimPending(later), isNull);
    await rules.observeVerified(room(), later, tickets);
    final claim = await rules.claimPending(later);
    expect(claim, isNotNull, reason: 'a fresh check can deliver an event that was never watched in the background');
    await rules.finish(claim!);
    await rules.observeVerified(room(), later.add(const Duration(minutes: 1)), tickets);
    expect(await rules.claimPending(later.add(const Duration(minutes: 1))), isNull);
  });
  test('a claim is revoked by a rule edit and old acknowledgements cannot clear the new generation', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final rules = store.roomLiveOpen;
    await rules.put(RoomLiveOpenRule.room(id: 'one', target: room()));
    await rules.observeVerified(room(), now, await rules.ticketsFor(room()));
    final first = (await rules.claimPending(now))!;
    expect(await rules.isCurrentClaim(first, now), isTrue);
    await rules.setEnabled('one', false);
    expect(await rules.isCurrentClaim(first, now), isFalse);
    await rules.setEnabled('one', true);
    await rules.observeVerified(room(), now, await rules.ticketsFor(room()));
    final second = (await rules.claimPending(now))!;
    await rules.finish(first, failed: true);
    expect(await rules.isCurrentClaim(second, now), isTrue);
    expect((await rules.all()).single.enabled, isTrue);
  });
  test('a time appointment claim is revoked by pausing, editing or expiring before navigation', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final schedules = store.roomSchedules;
    await schedules.put(RoomOpenSchedule.once(id: 'one', room: room(), at: now));
    final task = (await schedules.claimDue(now))!;
    expect(await schedules.isCurrentClaim(task, now, now), isTrue);
    expect(await schedules.isCurrentClaim(task, now, now.add(const Duration(minutes: 3))), isFalse);
    await schedules.setEnabled('one', false);
    expect(await schedules.isCurrentClaim(task, now, now), isFalse);
    await schedules.put(RoomOpenSchedule.daily(id: 'one', room: room(), minute: 1));
    expect(await schedules.isCurrentClaim(task, now, now), isFalse);
  });
}
