import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

class Provider extends WebTransport {
  final sizes = <int>[];
  Future<void> Function(int)? beforeReply;
  var singles = 0;
  @override
  Future<String> postJson(
    Uri uri,
    Json body, {
    required Map<String, String> headers,
  }) async {
    final ids = body['uids'] as List;
    sizes.add(ids.length);
    await beforeReply?.call(sizes.length);
    return jsonEncode({
      'code': 0,
      'data': {
        for (final n in ids)
          n: {
            'uid': n,
            'room_id': n == '3' ? '100' : n,
            'live_status': 0,
            'lock_till': '0000-00-00 00:00:00',
            'hidden_till': '0000-00-00 00:00:00',
          },
      },
    });
  }

  @override
  Future<String> read(
    Uri uri, {
    Map<String, String> headers = const {},
    Map<String, String>? form,
    int maxBytes = 0,
    RequestDeadline? deadline,
  }) async {
    singles++;
    if (!uri.path.endsWith('get_info'))
      throw StateError('Unexpected media lookup');
    final id = uri.queryParameters['room_id'];
    if (id == '3') throw const Failure(Problem.transport, 'offline');
    return jsonEncode({
      'code': 0,
      'data': {'room_id': id, 'uid': id, 'live_status': 1},
    });
  }
}

FollowWork startScan(RoomStore db, Provider provider, {void Function()? changed}) {
  db.writeFollowing([
    for (int i = 101; i <= 140; i++)
      Room(RoomId('bilibili', '$i'), userId: '$i', name: 'Host', title: 'Live',
          status: Broadcast.live),
  ], remove: false);
  db.setPreference('maxConcurrentRefresh', 2);
  db.setPreference(FollowWork.automaticKey, true);
  final work = FollowWork(
    db, FollowRefresh(Catalog([Bilibili(provider)]), db),
    change: changed ?? () {}, observed: (_) => (_, _) {}, message: (_) {},
  );
  addTearDown(work.dispose);
  return work..foreground(true);
}

void main() {
  test('bulk rotation removal uses the latest queue and preserves other shelves', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final editor = RoomQueue(db), other = RoomQueue(db);
    Room item(int n) => Room(RoomId('huya', '$n'), name: 'Host $n', title: 'Live', status: Broadcast.live);
    final a = item(1), b = item(2), c = item(3), d = item(4);
    db.writeFollowing([a, b], remove: false);
    editor.add([a, b, c]);
    final chosen = editor.read().take(2).map((room) => room.id).toList();
    other.read();
    other.replace([d, c, b]);
    expect(editor.removeAll(chosen), 1);
    expect(editor.removeAll(chosen), 0);
    expect(other.read().map((room) => room.id), [d.id, c.id]);
    expect(db.follows(a.id) && db.follows(b.id), isTrue);
    expect(editor.removeAll([d.id, d.id, c.id]), 2);
    expect(other.read(), isEmpty);
  });

  test('live navigation preserves saved order, wrap, offline anchors and group precedence', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final queue = RoomQueue(db);
    Room room(int id, {Broadcast state = Broadcast.live, ListingNotice? notice}) =>
        Room(RoomId('douyin', '$id'), name: 'Host', title: 'Live', status: state, listingNotice: notice);
    final first = room(1), last = room(6), offline = room(2, state: Broadcast.offline);
    final unknown = room(4, state: Broadcast.unknown);
    db.writeFollowing([first, offline, room(3, notice: ListingNotice.paid),
      unknown, room(5, state: Broadcast.replay), last], remove: false);
    expect(db.favorites.first.id, first.id);
    expect(queue.adjacentFollow(first.id, forward: true)?.id, offline.id);
    expect(queue.adjacentFollow(first.id, forward: false)?.id, last.id);
    expect(queue.adjacentFollow(last.id, forward: false)?.id, unknown.id);
    expect(queue.adjacentFollow(room(5).id, forward: true)?.id, first.id);
    expect(queue.adjacentFollow(room(7).id, forward: false)?.id, last.id);
    expect(queue.adjacentLive(offline, forward: true)?.id, last.id);
    expect(queue.adjacentLive(offline, forward: false)?.id, first.id);
    expect(queue.adjacentLive(first, forward: false)?.id, last.id);
    expect(queue.adjacentLive(last, forward: true)?.id, first.id);
    expect(queue.adjacentLive(room(7), forward: true)?.id, first.id);
    expect(queue.adjacentLive(room(7), forward: false)?.id, last.id);
    expect(queue.adjacentLive(first, forward: true, group: [last]), isNull);
    expect(queue.adjacentLive(first, forward: true, group: [first, offline, unknown])?.id, unknown.id);
    db.writeFollowing([last], remove: true);
    expect(queue.adjacentLive(first, forward: true), isNull);
  });

  test('auto-switch receives one committed set of changed follows and no rolled-back rows', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    Room channel(int id, Broadcast status) =>
        Room(RoomId('douyu', '$id'), name: 'Host', title: 'Live', status: status);
    db.writeFollowing([for (var i = 1; i <= 3; i++) channel(i, Broadcast.offline)], remove: false);
    final changes = <SwitchUpdate>[];
    final subscription = db.switchUpdates.listen(changes.add);
    addTearDown(subscription.cancel);
    void refresh() {
      for (final row in db.readForRefresh(null)) {
        final id = int.parse(row.room.id.value);
        expect(row.apply(channel(id, id == 2 ? Broadcast.offline : Broadcast.live)), isTrue);
      }
      expect(changes, isEmpty);
    }
    expect(() => db.commitRefresh(() {
      refresh();
      throw StateError('aborted');
    }), throwsStateError);
    expect(db.liveFavorites(), isEmpty);
    db.commitRefresh(refresh);
    expect(changes.single.input, SwitchInput.follows);
    expect(changes.single.rooms, {RoomId('douyu', '1'), RoomId('douyu', '3')});
  });

  test('a second window can stop automatic writes without disabling page refresh', () async {
    final dir = await Directory.systemTemp.createTemp('astra-follows-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/rooms.db';
    final db = RoomStore.open(path);
    addTearDown(db.close);
    final other = RoomStore.open(path);
    addTearDown(other.close);
    final provider = Provider();
    final done = Completer<void>();
    provider.beforeReply = (batch) async {
      if (batch == 1) other.setPreference(FollowWork.automaticKey, false);
    };
    late final FollowWork work;
    work = startScan(db, provider, changed: () {
      if (provider.sizes.isNotEmpty && !work.running && !done.isCompleted) done.complete();
    });
    await done.future.timeout(const Duration(seconds: 3));
    expect(provider.sizes, [20]);
    expect(db.favorites.every((r) => r.status == Broadcast.live), isTrue);
    work.reselect();
    await work.requestPage({RoomId('bilibili', '135'), RoomId('bilibili', '136')});
    expect(provider.sizes, [20, 2]);
    expect(db.favorites.where((r) => r.status == Broadcast.offline).length, 2);
  });

  test('rapid paging uses spare slots but retired reads still count against the limit', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final provider = Provider();
    final started = [Completer<void>(), Completer<void>()];
    final release = [Completer<void>(), Completer<void>()];
    provider.beforeReply = (batch) async {
      if (batch > 2) return;
      started[batch - 1].complete();
      await release[batch - 1].future;
    };
    final work = startScan(db, provider);
    try {
      await started.first.future.timeout(const Duration(seconds: 3));
      unawaited(work.requestPage({RoomId('bilibili', '130'), RoomId('bilibili', '131')}));
      await started.last.future.timeout(const Duration(seconds: 3));
      final selected = {RoomId('bilibili', '138'), RoomId('bilibili', '139')};
      final current = work.requestPage(selected);
      await Future<void>.delayed(Duration.zero);
      expect(provider.sizes, [20, 2]);
      release.first.complete();
      await current.timeout(const Duration(seconds: 3));
      release.last.complete();
      await Future<void>.delayed(Duration.zero);
      expect(provider.sizes, [20, 2, 2]);
      expect(db.favorites.where((r) => r.status == Broadcast.offline).map((r) => r.id).toSet(), selected);
    } finally {
      for (final gate in release) {
        if (!gate.isCompleted) gate.complete();
      }
    }
  });

  test('batch boundaries, rehydrated UID, ownership mismatch and failed metadata preserve the live card', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final n = Provider();
    final refresh = FollowRefresh(Catalog([Bilibili(n)]), db);
    for (int i = 1; i <= 23; i++) {
      db.favorite(
        Room(
          RoomId('bilibili', i.toString()),
          userId: i == 4 ? '' : i.toString(),
          name: 'Live',
          title: 'Title',
          status: Broadcast.live,
        ),
        true,
      );
    }
    final result = await refresh.run();
    expect(n.sizes..sort(), [3, 19]);
    expect(result.updated, 22);
    expect(result.pending, 1);
    expect(n.singles, 2);
    expect(db.favorites.where((r) => r.id.value == '4').single.userId, '4');
    expect(
      db.favorites.where((r) => r.id.value == '3').single.status,
      Broadcast.live,
    );
    n.sizes.clear();
    await refresh.run();
    expect(n.sizes..sort(), [3, 20]);
  });
}
