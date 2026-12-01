import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/shared/rooms/related_rooms_controller.dart';

import '../support.dart';

LiveRoom _room(String id, {String platform = 'bilibili'}) => LiveRoom(platform: platform, roomId: id, nick: 'Name $id');

void main() {
  test('preview never writes or navigates; confirmed associations are symmetric and removable', () async {
    final services = await testServices();
    addTearDown(services.close);
    final anchor = _room('1');
    final target = _room('2', platform: 'huya');
    final owner = RelatedRoomsController(
      room: anchor,
      tools: services.store.roomTools,
      resolve: (_, _) async => target,
    );
    addTearDown(owner.dispose);
    final proposal = (await owner.prepareText('explicit link'))!;
    expect(proposal.room.identityKey, target.identityKey);
    expect(proposal.memberCount, 2);
    expect(await services.store.roomTools.relatedTo(anchor), isEmpty);
    expect(await owner.commit(proposal), isTrue);
    expect((await services.store.roomTools.relatedTo(target)).single.identityKey, anchor.identityKey);
    expect(await owner.commit(proposal), isFalse, reason: 'a confirmation cannot be replayed');
    expect(await owner.remove(target), isTrue);
    expect(await services.store.roomTools.relatedTo(anchor), isEmpty);
  });

  test('editing, replacing a preview and disposal fence late results and confirmations', () async {
    final services = await testServices();
    addTearDown(services.close);
    final delayed = Completer<LiveRoom?>();
    CancelToken? oldToken;
    final owner = RelatedRoomsController(
      room: _room('1'),
      tools: services.store.roomTools,
      resolve: (_, token) {
        oldToken = token;
        return delayed.future;
      },
    );
    final first = owner.prepareText('old');
    owner.cancelPending();
    expect(await first, isNull);
    expect(oldToken?.isCancelled, isTrue);
    expect(owner.busy, isFalse);
    final next = (await owner.prepareRoom(_room('3')))!;
    delayed.complete(_room('2'));
    await Future<void>.value();
    expect(await owner.commit(next), isTrue);
    final stale = (await owner.prepareRoom(_room('4')))!;
    owner.cancelPending();
    expect(await owner.commit(stale), isFalse);
    final pending = owner.prepareText('leaving');
    owner.dispose();
    expect(await pending, isNull);
    expect((await services.store.roomTools.relatedTo(_room('1'))).map((r) => r.roomId), ['3']);
  });

  test('a resolver ignoring cancellation times out without keeping the UI busy', () async {
    final services = await testServices();
    addTearDown(services.close);
    final delayed = Completer<LiveRoom?>();
    final owner = RelatedRoomsController(
      room: _room('1'),
      tools: services.store.roomTools,
      resolve: (_, _) => delayed.future,
      resolveTimeout: const Duration(seconds: 1),
    );
    addTearDown(owner.dispose);
    expect(await owner.prepareText('hang'), isNull);
    expect(owner.busy, isFalse);
    expect(owner.error, 'room_related_resolve_failed');
    delayed.complete(_room('2'));
    await Future<void>.value();
    expect(await services.store.roomTools.relatedTo(_room('1')), isEmpty);
  });

  test('a changed group cannot merge hidden new members after its confirmation was prepared', () async {
    final services = await testServices();
    addTearDown(services.close);
    final tools = services.store.roomTools;
    final owner = RelatedRoomsController(room: _room('1'), tools: tools, resolve: (_, _) async => _room('2'));
    addTearDown(owner.dispose);
    final preview = (await owner.prepareText('target'))!;
    await tools.associate(_room('2'), _room('3'));
    expect(await owner.commit(preview), isFalse);
    expect(owner.error, 'room_related_changed');
    expect(await tools.relatedTo(_room('1')), isEmpty);
    expect((await tools.relatedTo(_room('2'))).single.roomId, '3');
  });

  test('self, duplicate and oversized groups are refused without losing existing relations', () async {
    final services = await testServices();
    addTearDown(services.close);
    final tools = services.store.roomTools;
    final owner = RelatedRoomsController(room: _room('1'), tools: tools, resolve: (_, _) async => null);
    addTearDown(owner.dispose);
    expect(await owner.prepareRoom(_room('1')), isNull);
    expect(owner.error, 'room_related_self');
    final pair = (await owner.prepareRoom(_room('2')))!;
    await owner.commit(pair);
    expect(await owner.prepareRoom(_room('2')), isNull);
    expect(owner.error, 'room_related_exists');
    for (var i = 3; i <= 32; i++) {
      await tools.associate(_room('1'), _room('$i'));
    }
    expect(await owner.prepareRoom(_room('33')), isNull);
    expect(owner.error, 'room_related_limit');
    expect(await tools.relatedTo(_room('1')), hasLength(31));
  });
}
