import 'dart:async';
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

final _now = DateTime.utc(2026, 12);
Map<String, Object?> _entry(String id, {bool live = true, String bno = '123'}) => {
  'user_id': id,
  'user_nick': 'Name &amp; $id',
  'is_live': live,
  'broad_info': [
    if (live)
      {
        'broad_no': bno,
        'broad_title': 'Original',
        'broad_title_translate': '中文',
        'broad_start': '2026-12-01 08:30',
        'total_view_cnt': 100,
        'broad_img': 'https://images.example.test/frame.jpg',
      },
  ],
};
LiveRoom _room(String id, {String platform = 'soop', LiveStatus status = LiveStatus.live}) =>
    LiveRoom(platform: platform, roomId: id, liveStatus: status, title: 'Stored');

final class _Http implements LiveHttp {
  new(this.body, {this.wait, this.status = 200});
  final Object body;
  final Completer<void>? wait;
  final int status;
  final List<LiveRequest> requests = [];
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    requests.add(request);
    await wait?.future;
    return LiveResponse(status: status, url: request.url, bytes: utf8.encode(jsonEncode(body)));
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnsupportedError('not streamed');
  @override
  void close() {}
}

void main() {
  test('snapshot is read-only, canonical and shared only while requests overlap', () async {
    final wait = Completer<void>();
    final http = _Http({
      'data': [
        [_entry('ALPHA')],
        [_entry('beta', live: false)],
      ],
    }, wait: wait);
    final vault = MemoryCookieVault()..set('soop', 'fixture=account');
    addTearDown(vault.dispose);
    final site = SoopSite(http, cookies: vault, language: () => 'zh-CN', now: () => _now);
    final rooms = [_room('Alpha'), _room('beta'), _room('missing')];
    final first = site.refreshFollowBatch(rooms);
    final second = site.refreshFollowBatch(rooms);
    await Future<void>.value();
    expect(http.requests, hasLength(1));
    wait.complete();
    final answers = await Future.wait([first, second]);
    for (final answer in answers) {
      expect(answer.keys, unorderedEquals(['soop:alpha', 'soop:beta']));
      expect(answer['soop:alpha']!.roomId, 'Alpha');
      expect(answer['soop:alpha']!.title, '中文');
      expect(answer['soop:alpha']!.startedAt, DateTime.utc(2026, 11, 30, 23, 30));
      expect(answer['soop:alpha']!.effectiveOnlineViewers, '100');
      expect(answer['soop:beta']!.effectiveLiveStatus, LiveStatus.offline);
      expect(answer['soop:beta']!.title, 'Stored');
    }
    expect(http.requests.single.method, 'GET');
    expect(http.requests.single.url.toString(), 'https://myapi.sooplive.com/api/favorite');
    expect(http.requests.single.headers['origin'], 'https://www.sooplive.com');
    expect(http.requests.single.headers['accept-language'], 'zh-CN,zh;q=0.9');
    await site.refreshFollowBatch(rooms);
    expect(http.requests, hasLength(2), reason: 'the next generation must read current states');
  });

  test('no account, fewer than two valid identities and other platforms make zero requests', () async {
    final http = _Http({'data': <Object?>[]});
    expect(await SoopSite(http).refreshFollowBatch([_room('a'), _room('b')]), isEmpty);
    final vault = MemoryCookieVault()..set('soop', 'fixture=account');
    addTearDown(vault.dispose);
    final site = SoopSite(http, cookies: vault);
    expect(await site.refreshFollowBatch([_room('a')]), isEmpty);
    expect(await site.refreshFollowBatch([_room('a'), _room('b', platform: 'huya'), _room('bad/path')]), isEmpty);
    expect(http.requests, isEmpty);
  });

  test('unknown, ambiguous and incomplete rows stay unresolved; known bans are not cleared by offline', () async {
    final data = {
      'data': [
        _entry('a'),
        _entry('a', live: false),
        {'user_id': 'b', 'is_live': true, 'broad_info': <Object?>[]},
        {'user_id': 'c', 'is_live': 'false'},
        _entry('banned', live: false),
        _entry('d'),
      ],
    };
    final parsed = SoopApi.favoriteBackfill(jsonEncode(data), now: _now);
    expect(parsed.keys, unorderedEquals(['soop:banned', 'soop:d']));
    final vault = MemoryCookieVault()..set('soop', 'fixture=account');
    addTearDown(vault.dispose);
    final site = SoopSite(_Http(data), cookies: vault, now: () => _now);
    final result = await site.refreshFollowBatch([_room('banned', status: LiveStatus.banned), _room('d')]);
    expect(result.keys, ['soop:d']);
  });

  test('failure is not offline and cannot issue an account write', () async {
    for (final body in [
      {'code': -10000},
      {'data': 'bad shape'},
    ]) {
      final http = _Http(body);
      final vault = MemoryCookieVault()..set('soop', 'fixture=account');
      addTearDown(vault.dispose);
      final site = SoopSite(http, cookies: vault);
      await expectLater(site.refreshFollowBatch([_room('a'), _room('b')]), throwsA(isA<SiteError>()));
      expect(http.requests.map((r) => r.method), ['GET']);
    }
  });

  test('HTTP failure preserves fallback semantics without writes', () async {
    final http = _Http({'data': <Object?>[]}, status: 500);
    final vault = MemoryCookieVault()..set('soop', 'fixture=account');
    addTearDown(vault.dispose);
    final site = SoopSite(http, cookies: vault);
    await expectLater(site.refreshFollowBatch([_room('a'), _room('b')]), throwsA(isA<NetworkFailure>()));
    expect(http.requests.map((r) => r.method), ['GET']);
  });

  test('account or language changes discard a late snapshot', () async {
    for (final changeAccount in [true, false]) {
      final wait = Completer<void>();
      final http = _Http({
        'data': [_entry('a'), _entry('b')],
      }, wait: wait);
      final vault = MemoryCookieVault()..set('soop', 'fixture=account');
      addTearDown(vault.dispose);
      var language = 'zh-CN';
      final site = SoopSite(http, cookies: vault, language: () => language);
      final result = site.refreshFollowBatch([_room('a'), _room('b')]);
      final rejected = expectLater(
        result,
        throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
      );
      if (changeAccount) {
        vault.set('soop', 'fixture=other');
      } else {
        language = 'en';
      }
      wait.complete();
      await rejected;
    }
  });

  test('snapshot has an independent deadline and cancels the transport even when it ignores cancellation', () async {
    final wait = Completer<void>();
    final http = _Http({'data': <Object?>[]}, wait: wait);
    final vault = MemoryCookieVault()..set('soop', 'fixture=account');
    addTearDown(vault.dispose);
    final site = SoopSite(http, cookies: vault, followSnapshotTimeout: const Duration(seconds: 1));
    await expectLater(
      site.refreshFollowBatch([_room('a'), _room('b')]),
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.timeout)),
    );
    expect(http.requests.single.cancel?.isCancelled, isTrue);
    expect(http.requests.single.timeout, const Duration(seconds: 1));
    wait.complete();
    await Future<void>.value();
  });

  test('minute KST, invalid calendar values and future starts remain truthful', () {
    expect(SoopApi.koreanTime('2026-12-01 08:30'), DateTime.utc(2026, 11, 30, 23, 30));
    expect(SoopApi.koreanTime('2026-12-01 08:30:60'), isNull);
    expect(SoopApi.koreanTime('2026-02-30 08:30'), isNull);
    final entry = _entry('a');
    ((entry['broad_info']! as List).single as Map)['broad_start'] = '2027-01-01 00:00';
    final result = SoopApi.favoriteBackfill(
      jsonEncode({
        'data': [entry],
      }),
      now: _now,
    );
    expect(result.values.single.startedAt, isNull);
  });
}
