import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/rooms/follow_batch.dart';

import '../support.dart';

final class _ImportSite extends LiveSite with LiveSiteLinks {
  new(this.id);
  @override
  final String id;
  @override
  String get name => id;
  @override
  String? roomIdFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri?.host != 'fixture.invalid' || uri!.pathSegments.length != 2 || uri.pathSegments.first != id) return null;
    return uri.pathSegments.last;
  }
}

final class _StrictIdSite extends LiveSite with LiveSiteLinks {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Strict fixture';
  @override
  String? roomIdFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri?.host != 'fixture.invalid' || uri!.pathSegments.length != 2 || !uri.pathSegments.last.startsWith('room-')) {
      return null;
    }
    return uri.pathSegments.last;
  }
}

LinkParser _links() => LinkParser(
  SiteRegistry({SiteIds.bilibili: () => _ImportSite(SiteIds.bilibili), SiteIds.huya: () => _ImportSite(SiteIds.huya)}),
  NoNetworkHttp(),
);

void main() {
  test('issue321 bracketed non-JSON share prose extracts every supported candidate', () {
    final rows = parseFollowImport(
      utf8.encode('[直播分享] https://www.huya.com/12345\n{推荐} https://live.bilibili.com/23456'),
    );
    expect(rows.map((r) => r.link), ['https://www.huya.com/12345', 'https://live.bilibili.com/23456']);
  });
  test('issue321 parsed unknown JSON never scans accounts or settings for links', () {
    expect(
      () => parseFollowImport(
        utf8.encode(
          jsonEncode({
            'accounts': {'url': 'https://www.huya.com/12345'},
          }),
        ),
      ),
      throwsA(isA<FollowBatchException>().having((e) => e.key, 'key', 'follow_batch_invalid_file')),
    );
  });
  test('issue321 credential guard retains ordinary IDs containing token as a word', () {
    final doc = exportFollowBatch([
      for (final id in ['mytokenroom', 'token-room', 'token']) LiveRoom(platform: SiteIds.huya, roomId: id),
    ]);
    final favorite = doc['favorite']! as Map<String, Object?>;
    expect(favorite['favoriteRooms'], hasLength(3));
  });
  test('issue321 portable export rejects media URL or credential identities explicitly', () {
    for (final room in [
      LiveRoom(platform: SiteIds.iptv, roomId: 'https://fixture.invalid/channel.m3u8?token=SYNTHETIC_ONLY'),
      LiveRoom(platform: SiteIds.bilibili, roomId: 'cookie=SYNTHETIC_ONLY'),
      LiveRoom(platform: SiteIds.huya, roomId: 'token:SYNTHETIC_ONLY'),
    ]) {
      expect(() => exportFollowBatch([room]), throwsA(isA<FollowBatchException>()));
    }
  });
  test('issue321 three foreign shapes expose only room fields and never guess liveType', () {
    final old = parseFollowImport(
      utf8.encode(
        jsonEncode([
          {
            'id': 999,
            'liveType': 9999,
            'roomId': '42',
            'nicheng': 'N',
            'liveUrl': 'SYNTHETIC_STREAM',
            'cookie': 'SYNTHETIC_SECRET',
          },
          {'id': 888, 'liveType': 1, 'livePage': 'https://fixture.invalid/huya/43'},
        ]),
      ),
    );
    expect(old.first.platform, isEmpty);
    expect(old.first.roomId, '42');
    expect(old.last.roomId, isEmpty, reason: 'the old database id is not a platform room ID');
    final flat = parseFollowImport(
      utf8.encode(
        jsonEncode([
          {'siteId': 'bilibili', 'roomId': '1', 'userName': 'Name'},
        ]),
      ),
    );
    final envelope = parseFollowImport(
      utf8.encode(
        jsonEncode({
          'schema': 'fixture-only',
          'schemaVersion': 1,
          'accounts': {'cookie': 'SYNTHETIC_SECRET'},
          'followUsers': [
            {'siteId': 'huya', 'roomId': '2', 'userName': 'Name'},
          ],
        }),
      ),
    );
    expect(flat.single.platform, 'bilibili');
    expect(envelope.single.platform, 'huya');
    expect(flat.single.nick, 'Name');
  });
  test('issue321 encoded and expanded bytes and entry budgets fail explicitly', () {
    expect(
      () => parseFollowImport(List.filled(129, 32), limits: const FollowBatchLimits(maxBytes: 128)),
      throwsA(isA<FollowBatchException>().having((e) => e.key, 'key', 'follow_batch_too_large')),
    );
    expect(
      () => parseFollowImport(gzip.encode(utf8.encode('x' * 1024)), limits: const FollowBatchLimits(maxBytes: 128)),
      throwsA(isA<FollowBatchException>().having((e) => e.key, 'key', 'follow_batch_too_large')),
    );
    expect(
      () => parseFollowImport(utf8.encode('1\n2\n3'), limits: const FollowBatchLimits(maxItems: 2)),
      throwsA(isA<FollowBatchException>().having((e) => e.key, 'key', 'follow_batch_too_many')),
    );
  });
  test('issue321 native selected export roundtrips without areas or private request fields', () {
    final original = LiveRoom(
      platform: SiteIds.huya,
      roomId: '7',
      nick: 'N',
      link: 'https://fixture.invalid/private?token=SYNTHETIC_ONLY',
      cover: 'https://fixture.invalid/image',
      httpHeaders: const {'Authorization': 'SYNTHETIC_ONLY'},
    );
    final doc = exportFollowBatch([original]);
    final text = jsonEncode(doc);
    expect(text, isNot(contains('SYNTHETIC_ONLY')));
    expect(text, isNot(contains('httpHeaders')));
    expect(text, isNot(contains('favoriteAreas')));
    final rows = parseFollowImport(utf8.encode(text));
    expect(rows.single.roomId, '7');
    expect(rows.single.platform, SiteIds.huya);
    expect(rows.single.link, isEmpty);
  });

  group('issue321 actual SQLite and isolate pipeline', () {
    late LiveStore store;
    setUp(() async {
      store = await LiveStore.memory(cipher: FakeCipher());
    });
    tearDown(() => store.close());
    FollowImportController owner({
      FollowBatchLimits limits = const FollowBatchLimits(),
      Future<RoomLink?> Function(String, CancelToken, Duration)? resolve,
    }) {
      final c = FollowImportController(
        store: store.follows,
        links: _links(),
        platforms: {SiteIds.bilibili, SiteIds.huya},
        limits: limits,
        resolve: resolve,
      );
      addTearDown(c.dispose);
      return c;
    }

    test('canonical cross-platform IDs merge and duplicates never replace existing metadata', () async {
      await store.follows.add(LiveRoom(platform: SiteIds.huya, roomId: '1', nick: 'Kept'));
      final c = owner();
      await c.load(
        utf8.encode(
          'https://fixture.invalid/bilibili/1\nhttps://fixture.invalid/bilibili/1\nhttps://fixture.invalid/huya/1',
        ),
      );
      expect(c.rows.map((r) => r.state), [
        FollowImportState.ready,
        FollowImportState.duplicate,
        FollowImportState.existing,
      ]);
      expect(c.selected, {0});
      final result = await c.commit();
      expect(result?.added, 1);
      final rooms = await store.follows.all();
      expect(rooms.map((r) => r.identityKey), ['huya:1', 'bilibili:1']);
      expect(rooms.first.nick, 'Kept');
    });
    test('unknown numeric platform needs explicit selection; ordinary id is retained exactly', () async {
      final c = owner();
      await c.load(
        utf8.encode(
          jsonEncode([
            {'liveType': 777, 'roomId': '001.abc', 'id': 999},
          ]),
        ),
      );
      expect(c.rows.single.state, FollowImportState.needsPlatform);
      expect(c.selected, isEmpty);
      c.confirmPlatform(0, SiteIds.huya);
      expect(c.rows.single.room?.roomId, '001.abc');
      expect(c.rows.single.room?.platform, SiteIds.huya);
      expect((await c.commit())?.added, 1);
    });
    test('filtered all and invert preserve other selections', () async {
      final c = owner();
      await c.load(utf8.encode('1\n2\n3'), platform: SiteIds.bilibili);
      expect(c.selected, {0, 1, 2});
      c.all(invert: true, indices: [0]);
      expect(c.selected, {1, 2});
      c.all(indices: [0]);
      expect(c.selected, {0, 1, 2});
    });
    test('platform confirmation reannotates duplicates without reviving other unchecked rows', () async {
      final c = owner();
      await c.load(
        utf8.encode(
          jsonEncode([
            {'platform': 'bilibili', 'roomId': '1'},
            {'roomId': '1'},
            {'roomId': '2'},
          ]),
        ),
      );
      expect(c.selected, {0});
      c.confirmPlatform(1, SiteIds.bilibili);
      expect(c.rows[1].state, FollowImportState.duplicate);
      expect(c.selected, {0});
      c.confirmPlatform(2, SiteIds.huya);
      expect(c.selected, {0, 2});
      c
        ..toggle(0)
        ..confirmPlatform(1, SiteIds.huya);
      expect(c.selected, {1, 2});
    });
    test('a failed item does not discard successful siblings', () async {
      final seen = <String>[];
      final c = owner(
        resolve: (text, cancel, timeout) async {
          seen.add(text);
          if (text.endsWith('/1')) throw StateError('synthetic transport failure');
          return const RoomLink(SiteIds.bilibili, '2');
        },
      );
      await c.load(utf8.encode('https://fixture.invalid/bilibili/1\nhttps://fixture.invalid/bilibili/2'));
      expect(c.rows.map((r) => r.state), [
        FollowImportState.failed,
        FollowImportState.ready,
      ], reason: 'fixture calls: $seen; error: ${c.errorKey}');
      expect((await c.commit())?.added, 1);
    });
    test('cancel aborts only active items and late completions cannot commit', () async {
      final gates = <Completer<RoomLink?>>[];
      final tokens = <CancelToken>[];
      final started = Completer<void>();
      final c = owner(
        resolve: (text, token, timeout) {
          final gate = Completer<RoomLink?>();
          gates.add(gate);
          tokens.add(token);
          if (gates.length == 4) started.complete();
          return gate.future;
        },
      );
      final loading = c.load(
        utf8.encode(List.generate(8, (i) => 'https://fixture.invalid/bilibili/${i + 1}').join('\n')),
      );
      await started.future.timeout(const Duration(seconds: 5));
      c.cancel();
      expect(tokens.every((t) => t.isCancelled), isTrue);
      for (final gate in gates) {
        gate.complete(const RoomLink(SiteIds.bilibili, '99'));
      }
      await loading;
      expect(gates, hasLength(4));
      expect(c.rows, isEmpty);
      expect(await store.follows.count(), 0);
    });
    test('each timeout cancels its transport before the worker advances', () async {
      var active = 0;
      var peak = 0;
      var cancellations = 0;
      final c = owner(
        limits: const FollowBatchLimits(timeout: Duration(seconds: 1), parallelism: 2),
        resolve: (text, token, timeout) {
          active++;
          if (active > peak) peak = active;
          final gate = Completer<RoomLink?>();
          unawaited(
            token.whenCancelled.then((_) {
              active--;
              cancellations++;
              if (!gate.isCompleted) gate.complete(null);
            }),
          );
          return gate.future;
        },
      );
      await c.load(utf8.encode(List.generate(6, (i) => 'https://fixture.invalid/bilibili/${i + 1}').join('\n')));
      expect(peak, lessThanOrEqualTo(2));
      expect(active, 0);
      expect(cancellations, 6);
      expect(c.rows.every((r) => r.state == FollowImportState.failed), isTrue);
    });
    test('transaction failure rolls back all follows and preserves the original list', () async {
      await store.follows.add(LiveRoom(platform: SiteIds.bilibili, roomId: '1', nick: 'Kept'));
      final c = owner();
      await c.load(utf8.encode('2\n3'), platform: SiteIds.bilibili);
      await store.database.run('PRAGMA query_only=ON');
      try {
        expect(await c.commit(), isNull);
        expect(c.errorKey, 'follow_batch_write_failed');
        expect((await store.follows.all()).map((r) => r.roomId), ['1']);
      } finally {
        await store.database.run('PRAGMA query_only=OFF');
      }
    });
    test('supported prefix uses real candidate IDs instead of guessed probe shapes', () async {
      final links = LinkParser(SiteRegistry({SiteIds.bilibili: _StrictIdSite.new}), NoNetworkHttp());
      final c = FollowImportController(store: store.follows, links: links, platforms: {SiteIds.bilibili});
      addTearDown(c.dispose);
      await c.load(utf8.encode('room-7'), prefix: 'https://fixture.invalid/bilibili/');
      expect(c.errorKey, isNull);
      expect(c.rows.single.room?.roomId, 'room-7');
    });
    test('supported prefix preserves dots and never resolves an unknown host', () async {
      final c = owner();
      await c.load(utf8.encode('123.abc'), prefix: 'https://fixture.invalid/bilibili/');
      expect(c.rows.single.room?.roomId, '123.abc');
      await c.load(utf8.encode('1'), prefix: 'https://unrecognized.invalid/');
      expect(c.errorKey, 'follow_batch_invalid_prefix');
      expect(c.rows, isEmpty);
    });
  });
  test('issue321 export enforces the same item budget as its own importer', () {
    const limits = FollowBatchLimits();
    final rooms = List.generate(
      limits.maxItems + 1,
      (index) => LiveRoom(platform: SiteIds.huya, roomId: '${index + 1}'),
    );
    expect(
      () => exportFollowBatch(rooms),
      throwsA(isA<FollowBatchException>().having((error) => error.key, 'key', 'follow_batch_too_many')),
      reason: 'A saved document must not exceed the count that the same importer accepts; fail before the picker, never truncate.',
    );
  });
}
