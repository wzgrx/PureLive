import 'dart:convert';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

final _at = DateTime.utc(2026, 12, 3, 12);
LiveRoom _room(int id, {String title = ''}) => LiveRoom(
  platform: SiteIds.bilibili,
  roomId: '$id',
  nick: 'Streamer $id',
  title: title,
  liveStatus: LiveStatus.live,
);

Future<void> _seed(LiveStore store, List<LiveRoom> rooms) async {
  await store.roomLiveOpen.putMany([
    for (final room in rooms) RoomLiveOpenRule.room(id: 'preset-${room.roomId}', target: room),
  ]);
  // The last preset's network response deliberately completes first.
  for (final room in rooms.reversed) {
    await store.roomLiveOpen.observeVerified(room, _at, await store.roomLiveOpen.ticketsFor(room));
  }
}

void main() {
  test('preset order is independent from network completion order; reverse is explicit', () async {
    for (final reverse in [false, true]) {
      final store = await memoryStore(now: () => _at);
      addTearDown(store.close);
      await _seed(store, [_room(1), _room(2), _room(3)]);
      final claim = await store.roomLiveOpen.claimPending(
        _at,
        policy: RoomLiveOpenPolicy(
          order: reverse ? RoomLiveOpenOrder.reverse : RoomLiveOpenOrder.forward,
          holdSeconds: 0,
        ),
      );
      expect(claim?.room.roomId, reverse ? '3' : '1');
    }
  });

  test('preferred existing tag outranks a keyword, and a keyword outranks preset order', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    final rooms = [_room(1), _room(2, title: 'Kitchen cooking'), _room(3)];
    for (final room in rooms) {
      await store.follows.add(room);
    }
    final tag = (await store.tags.add('Preferred'))!;
    await store.tags.setTagsOf(rooms[2], [tag.id]);
    await _seed(store, rooms);
    final tagged = (await store.roomLiveOpen.claimPending(
      _at,
      policy: RoomLiveOpenPolicy(priorityTag: tag.id, keyword: 'KITCHEN', holdSeconds: 0),
    ))!;
    expect(tagged.room.roomId, '3');
    await store.roomLiveOpen.finish(tagged, finishedAt: _at);
    final word = await store.roomLiveOpen.claimPending(
      _at,
      policy: const RoomLiveOpenPolicy(keyword: 'kitchen', holdSeconds: 0),
    );
    expect(word?.room.roomId, '2');
  });

  test('independent SQLite owners share the active lease and stable viewing interval', () async {
    final dir = await Directory.systemTemp.createTemp('purelive-live-priority-');
    final one = await LiveStore.open(dir, cipher: const FakeCipher(), shared: true, now: () => _at);
    final two = await LiveStore.open(dir, cipher: const FakeCipher(), shared: true, now: () => _at);
    addTearDown(() async {
      await one.close();
      await two.close();
      await dir.delete(recursive: true);
    });
    await _seed(one, [_room(1), _room(2)]);
    const policy = RoomLiveOpenPolicy();
    final raced = await Future.wait([
      one.roomLiveOpen.claimPending(_at, policy: policy),
      two.roomLiveOpen.claimPending(_at, policy: policy),
    ]);
    expect(raced.whereType<RoomLiveOpenClaim>(), hasLength(1));
    final first = raced.whereType<RoomLiveOpenClaim>().single;
    await one.roomLiveOpen.finish(first, finishedAt: _at);
    expect(await two.roomLiveOpen.claimPending(_at.add(const Duration(seconds: 29)), policy: policy), isNull);
    expect(
      await two.roomLiveOpen.nextDispatchAt(_at.add(const Duration(seconds: 29)), policy),
      _at.add(const Duration(seconds: 30)),
    );
    final next = await two.roomLiveOpen.claimPending(_at.add(const Duration(seconds: 30)), policy: policy);
    expect(next?.room.roomId, '2');
  });

  test('deferred reclaims have unique leases and old callbacks cannot finish the new claim', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await _seed(store, [_room(1)]);
    final old = (await store.roomLiveOpen.claimPending(_at))!;
    await store.roomLiveOpen.finish(old, deferred: true);
    final current = (await store.roomLiveOpen.claimPending(_at))!;
    expect(current.lease, isNot(old.lease));
    await store.roomLiveOpen.finish(old, failed: true);
    expect(await store.roomLiveOpen.isCurrentClaim(current, _at), isTrue);
    expect((await store.roomLiveOpen.all()).single.enabled, isTrue);
  });

  test('a process-abandoned claim recovers only after fresh verification, never from a stored card', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await _seed(store, [_room(1)]);
    final old = (await store.roomLiveOpen.claimPending(_at))!;
    final later = _at.add(const Duration(minutes: 3));
    expect(await store.roomLiveOpen.claimPending(later), isNull);
    await store.roomLiveOpen.observeVerified(_room(1), later, await store.roomLiveOpen.ticketsFor(_room(1)));
    final current = (await store.roomLiveOpen.claimPending(later))!;
    expect(current.generation, old.generation);
    expect(current.lease, isNot(old.lease));
    expect(await store.roomLiveOpen.isCurrentClaim(old, later), isFalse);
    await store.roomLiveOpen.finish(old);
    expect(await store.roomLiveOpen.isCurrentClaim(current, later), isTrue);
  });

  test('a hold ending does not freshen an expired pending broadcast', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await _seed(store, [_room(1), _room(2)]);
    const policy = RoomLiveOpenPolicy(holdSeconds: 300);
    final first = (await store.roomLiveOpen.claimPending(_at, policy: policy))!;
    await store.roomLiveOpen.finish(first, finishedAt: _at);
    final later = _at.add(const Duration(seconds: 301));
    expect(await store.roomLiveOpen.claimPending(later, policy: policy), isNull);
    await store.roomLiveOpen.observeVerified(_room(2), later, await store.roomLiveOpen.ticketsFor(_room(2)));
    expect((await store.roomLiveOpen.claimPending(later, policy: policy))?.room.roomId, '2');
  });

  test('an edited-away active claim does not block a different armed preset', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await _seed(store, [_room(1), _room(2)]);
    const policy = RoomLiveOpenPolicy();
    final old = (await store.roomLiveOpen.claimPending(_at, policy: policy))!;
    await store.roomLiveOpen.setEnabled('preset-1', false);
    expect(await store.roomLiveOpen.isCurrentClaim(old, _at), isFalse);
    final next = await store.roomLiveOpen.claimPending(_at, policy: policy);
    expect(next?.room.roomId, '2');
  });

  test('a new public title updates keyword priority for an undelivered observation', () async {
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await _seed(store, [_room(1), _room(2)]);
    final fresh = _room(2, title: 'Kitchen tonight?');
    final checked = _at.add(const Duration(seconds: 1));
    await store.roomLiveOpen.observeVerified(fresh, checked, await store.roomLiveOpen.ticketsFor(fresh));
    final next = await store.roomLiveOpen.claimPending(
      checked,
      policy: const RoomLiveOpenPolicy(keyword: 'KITCHEN', holdSeconds: 0),
    );
    expect(next?.room.roomId, '2');
  });

  test('policy parsing stays bounded and portable backups exclude dispatch/runtime state', () async {
    expect(RoomLiveOpenPolicy.fromJson({'holdSeconds': -1}).hold.inSeconds, 30);
    expect(RoomLiveOpenPolicy.fromJson({'holdSeconds': 99999, 'priorityTag': '../private'}).priorityTag, '');
    final store = await memoryStore(now: () => _at);
    addTearDown(store.close);
    await _seed(store, [_room(1)]);
    await store.roomLiveOpen.claimPending(_at, policy: const RoomLiveOpenPolicy());
    final portable = jsonEncode(await store.roomLiveOpen.exportBackup());
    for (final key in ['dispatch', 'lastOpened', 'claimedAt', 'pending', 'lease', 'serial']) {
      expect(portable, isNot(contains('"$key"')));
    }
  });
}
