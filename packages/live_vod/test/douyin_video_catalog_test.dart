import 'dart:async';
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

const id = '7551111111111111111';
Map<String, Object?> item({String videoId = id, String url = 'https://example.test/media.mp4?sign=A%2fb+Z'}) => {
  'id': videoId,
  'title': 'Title',
  'author': 'Creator',
  'durationMs': 90000,
  'qualities': [
    {
      'id': '1080-avc',
      'height': 1080,
      'codec': 'h264',
      'urls': [url, 'https://backup.example.test/media.mp4?sig=Q%2BZ'],
    },
    {
      'id': '1080-hevc',
      'height': 1080,
      'codec': 'hevc',
      'urls': ['https://example.test/hevc.mp4'],
    },
  ],
};
Map<String, Object?> catalog({String selected = 'all', String videoId = id}) => {
  'payload': {
    'kind': 'catalog',
    'categories': [
      {'id': 'all', 'name': '全部'},
      {'id': 'game', 'name': '游戏'},
    ],
    'selected': selected,
    'items': [item(videoId: videoId)],
    'readyDetail': item(videoId: videoId),
  },
};
Map<String, Object?> mobileRow(String value) => {
  'aweme_id': value,
  'desc': 'Public clip',
  'video': {
    'duration': 12979,
    'width': 1080,
    'height': 1920,
    'bit_rate': [
      {
        'gear_name': 'normal',
        'is_h265': 0,
        'bit_rate': 1000000,
        'play_addr': {
          'width': 1080,
          'height': 1920,
          'url_list': ['https://example.test/playwm/media.mp4?token=A%2fb+Z'],
        },
      },
    ],
  },
};
void main() {
  test('failed refresh leaves the last validated snapshot and one-use detail intact', () async {
    var calls = 0;
    final source = DouyinVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        final data = catalog();
        if (calls > 1) {
          final payload = data['payload']! as Map;
          payload['readyDetail'] = {...item(), 'qualities': <Object?>[]};
        }
        return data;
      },
    );
    final categories = await source.categories();
    final first = await source.page(categories.first);
    await expectLater(source.categories(), throwsA(isA<StreamUnavailable>()));
    expect((await source.page(categories.first)).items.single.id, id);
    final part = (await source.detail(first.items.single.video as PublicWebVideo)).single;
    expect(part.qualities, isNotEmpty);
    expect(calls, 2);
  });
  test('a failed category change does not redirect the next refresh owner', () async {
    var calls = 0;
    String? refresh;
    final source = DouyinVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        if (calls == 3) refresh = script;
        return catalog();
      },
    );
    final categories = await source.categories();
    await source.page(categories.first);
    await expectLater(source.page(categories.last), throwsA(isA<ApiChanged>()));
    await source.categories();
    expect(refresh, contains('"categoryId":"all"'));
  });
  test('cancelled cache reads do not consume an already prepared input', () async {
    var calls = 0;
    final source = DouyinVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        return catalog();
      },
    );
    final categories = await source.categories();
    final first = await source.page(categories.first);
    final token = CancelToken()..cancel();
    await expectLater(source.page(categories.first, cancel: token), throwsA(isA<TransportFailure>()));
    final video = first.items.single.video as PublicWebVideo;
    await expectLater(source.detail(video, cancel: token), throwsA(isA<TransportFailure>()));
    expect((await source.detail(video)).single.qualities, isNotEmpty);
    expect(calls, 1);
  });
  test('invalid preferred variants do not suppress a permitted primary address', () {
    const selected = PublicWebVideo(site: 'douyin', id: id, title: 'Title');
    final row = mobileRow(id);
    final video = row['video']! as Map;
    final variant = (video['bit_rate'] as List).single as Map;
    (variant['play_addr'] as Map)['url_list'] = ['file:///invalid'];
    video['play_addr_h264'] = {
      'url_list': ['file:///invalid'],
    };
    video['play_addr'] = {
      'url_list': ['https://example.test/permitted.mp4'],
    };
    final part = DouyinVideoCatalog.parseMobileDetail(
      jsonEncode({
        'status_code': 0,
        'aweme_list': [row],
      }),
      selected,
    );
    expect(part.qualities.single.url, 'https://example.test/permitted.mp4');
  });

  test('public detail selects only the exact requested id among unrelated recommendations', () {
    const selected = PublicWebVideo(site: 'douyin', id: id, title: 'Selection');
    final part = DouyinVideoCatalog.parseMobileDetail(
      jsonEncode({
        'status_code': 0,
        'aweme_list': [mobileRow('7550000000000000000'), mobileRow(id)],
      }),
      selected,
    );
    expect(part.id, '$id:1');
    expect(part.duration, const Duration(milliseconds: 12979));
    expect(part.qualities.single.url, 'https://example.test/playwm/media.mp4?token=A%2fb+Z');
    expect(part.qualities.single.codec, 'h264');
    expect(
      () => DouyinVideoCatalog.parseMobileDetail(
        jsonEncode({
          'status_code': 0,
          'aweme_list': [mobileRow('7550000000000000000')],
        }),
        selected,
      ),
      throwsA(isA<NotFound>()),
    );
  });

  test('actual page categories cache their own snapshot; finite discovery never invents a next page', () async {
    final calls = <Uri>[];
    final source = DouyinVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls.add(page);
        return catalog(
          selected: calls.length == 1 ? 'all' : 'game',
          videoId: calls.length == 1 ? id : '7552222222222222222',
        );
      },
    );
    final categories = await source.categories();
    final first = await source.page(categories.first);
    expect(first.items.single.id, id);
    expect(first.hasMore, isFalse);
    expect(calls, hasLength(1));
    final game = await source.page(categories.last);
    expect(game.items.single.id, '7552222222222222222');
    expect(await source.page(categories.last, page: 2).then((p) => p.items), isEmpty);
    expect(calls, hasLength(2));
  });
  test('a ready media input is consumed once; renew resolves the exact current detail again', () async {
    var calls = 0;
    final source = DouyinVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        if (page.path == '/jingxuan') return catalog();
        expect(page.path, '/video/$id');
        return {
          'payload': {'kind': 'detail', 'item': item(url: 'https://example.test/media.mp4?fresh=1')},
        };
      },
    );
    final categories = await source.categories();
    final video = (await source.page(categories.first)).items.single.video as PublicWebVideo;
    final first = (await source.detail(video)).single;
    expect(calls, 1);
    expect(first.duration, const Duration(seconds: 90));
    expect(first.qualities.first.url, 'https://example.test/media.mp4?sign=A%2fb+Z');
    expect(first.qualities.first.backups.single, 'https://backup.example.test/media.mp4?sig=Q%2BZ');
    expect(first.qualities.first.codec, 'h264');
    expect(first.qualities.last.codec, 'hevc');
    final renewed = (await source.detail(video)).single;
    expect(calls, 2);
    expect(renewed.qualities.first.url, contains('fresh=1'));
  });
  test('an unavailable page and a mismatched category never become successful empty results', () async {
    final unavailable = DouyinVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async => {
        'payload': {'kind': 'uninitialized'},
      },
    );
    await expectLater(unavailable.categories(), throwsA(isA<ApiChanged>()));
    var calls = 0;
    final wrong = DouyinVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        return catalog();
      },
    );
    final categories = await wrong.categories();
    await expectLater(wrong.page(categories.last), throwsA(isA<ApiChanged>()));
    expect(calls, 2);
  });
  test('late cancelled visitor results cannot populate the source cache', () async {
    final pending = Completer<Object?>();
    final source = DouyinVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) => pending.future,
    );
    final cancel = CancelToken();
    final request = source.categories(cancel: cancel);
    cancel.cancel();
    pending.complete(catalog());
    await expectLater(
      request,
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
    );
  });
  test('selected identity and media URI bounds reject wrong videos, credentials and local files', () {
    const selected = PublicWebVideo(site: 'douyin', id: id, title: 'Title');
    expect(
      () => DouyinVideoCatalog.parsePart(item(videoId: '7550000000000000000'), selected),
      throwsA(isA<ApiChanged>()),
    );
    for (final url in ['file:///private', 'javascript:run()', 'https://somebody@example.test/media.mp4']) {
      final data = item(url: url);
      (data['qualities']! as List).removeLast();
      final quality = (data['qualities']! as List).single as Map;
      quality['urls'] = [url];
      expect(() => DouyinVideoCatalog.parsePart(data, selected), throwsA(isA<StreamUnavailable>()));
    }
  });
}
