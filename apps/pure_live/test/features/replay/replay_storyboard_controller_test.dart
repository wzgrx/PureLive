import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/shared/rooms/archive/bilibili_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive/huya_archive_controller.dart';

import '../live_play/live_play_support.dart';
import 'replay_scrub_support.dart';
import 'replay_test_support.dart';

void main() {
  test('optional storyboard metadata does not seek, change rendition or write progress', () async {
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final source = _Source();
    final writes = <String>[];
    final owner = BilibiliArchiveController(
      source: source,
      session: session,
      progress: HuyaArchiveProgress(read: () async => '{}', write: (value) async => writes.add(value)),
    );
    try {
      await owner.open('BV1234567890:100');
      final position = owner.position;
      final quality = owner.qualityId;
      final previousWrites = writes.length;
      final token = CancelToken();
      final board = await owner.loadStoryboard(cancel: token);
      expect(board, isNotNull);
      expect(source.storyboardRequests, [('BV1234567890', 100)]);
      expect(source.tokens.single, same(token));
      expect(owner.position, position);
      expect(owner.qualityId, quality);
      expect(owner.busy, isFalse);
      expect(writes.length, previousWrites);
      expect(owner.session, same(session));
    } finally {
      owner.dispose();
      await owner.retirement;
    }
  });

  test('old replay sources stay compatible and unavailable previews do not fail media', () async {
    final session = fakeSession(FakeEngine());
    final owner = BilibiliArchiveController(
      source: FakeBiliReplay(),
      session: session,
      progress: HuyaArchiveProgress(read: () async => '{}', write: (_) async {}),
    );
    try {
      await owner.open('BV1234567890:100');
      expect(await owner.loadStoryboard(), isNull);
      expect(owner.error, isNull);
      expect(owner.busy, isFalse);
    } finally {
      owner.dispose();
      await owner.retirement;
    }
  });

  test('a late optional response cannot be attached to a newly selected Bili part', () async {
    final session = fakeSession(FakeEngine());
    final source = _Source()..pendingStoryboard = Completer<VodStoryboard?>();
    final owner = BilibiliArchiveController(
      source: source,
      session: session,
      progress: HuyaArchiveProgress(read: () async => '{}', write: (_) async {}),
    );
    try {
      await owner.open('BV1234567890:100');
      final old = owner.loadStoryboard();
      await owner.open('BV1234567890:200');
      source.pendingStoryboard!.complete(storyboardFixture('part100'));
      expect(await old, isNull);
      source.pendingStoryboard = null;
      expect(await owner.loadStoryboard(), isNotNull);
      expect(source.storyboardRequests, [('BV1234567890', 100), ('BV1234567890', 200)]);
      expect(owner.video!.part.cid, 200);
    } finally {
      owner.dispose();
      await owner.retirement;
    }
  });
}

final class _Source extends FakeBiliReplay implements BilibiliStoryboardSource {
  Completer<VodStoryboard?>? pendingStoryboard;
  final storyboardRequests = <(String, int)>[];
  final tokens = <CancelToken?>[];
  @override
  Future<VodStoryboard?> storyboard(String bvid, int cid, {CancelToken? cancel}) async {
    storyboardRequests.add((bvid, cid));
    tokens.add(cancel);
    return pendingStoryboard == null ? storyboardFixture('$cid') : await pendingStoryboard!.future;
  }
}
