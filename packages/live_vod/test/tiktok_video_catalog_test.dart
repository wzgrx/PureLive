import 'dart:async';
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/tiktok.dart';
import 'package:test/test.dart';

const _selected = PublicWebVideo(site: 'tiktok', id: '1234567890123456789', title: 'Selected', pageSource: 'author');
const List<Map<String, Object>> _categories = [
  {'Type': 120, 'Name': 'All'},
  {'Type': 104, 'Name': 'Comedy'},
];
Map<String, Object?> _row(int index) => {
  'type': 'video',
  'id': (BigInt.parse('1234567890123456789') + BigInt.from(index)).toString(),
  'username': 'author',
  'title': 'Video $index',
  'cover': 'https://p16.tiktokcdn.com/cover.jpg',
  'author': 'Public author',
  'authorId': '9000000000000000001',
  'duration': 45,
  'createTime': 1700000000,
};
Map<String, Object?> _catalog(String selected, {int count = 21}) => {
  'kind': 'catalog',
  'categories': _categories,
  'selected': selected,
  'finiteSnapshot': true,
  'items': [for (var i = 0; i < count; i++) _row(i)],
};
String _detail({
  String id = '1234567890123456789',
  String username = 'author',
  int status = 0,
  bool restricted = false,
}) =>
    '<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">${jsonEncode({
      '__DEFAULT_SCOPE__': {
        'webapp.video-detail': {
          'statusCode': status,
          'itemInfo': {
            'itemStruct': {
              'id': id,
              'desc': 'Current exact caption',
              'author': {'uniqueId': username},
              if (restricted) 'privateItem': true,
              'video': {'duration': 45, 'playAddr': 'https://v16-webapp-prime.us.tiktok.com/video/content?token=synthetic-private-value'},
            },
          },
        },
      },
    })}</script>';

final class _Http implements LiveHttp {
  new({this.body, this.account = false});
  final String? body;
  final bool account;
  final requests = <LiveRequest>[];
  final media = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest r) async {
    requests.add(r);
    return LiveResponse(
      status: 200,
      url: r.url,
      bytes: utf8.encode(body ?? _detail()),
      headers: {
        'set-cookie': [
          '${account ? 'sessionid' : 'ttwid'}=visitor${requests.length}; Domain=.tiktok.com; Path=/; Secure; HttpOnly',
        ],
      },
    );
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest r) async {
    media.add(r);
    return LiveStreamedResponse(
      status: 206,
      url: r.url,
      body: Stream.value([0, 0, 0, 24, 102, 116, 121, 112, 109, 112, 52, 50, ...List.filled(1012, 0)]),
    );
  }

  @override
  void close() {}
}

Future<Object?> _noGuest({
  required String site,
  required Uri page,
  required String capture,
  required String script,
  CancelToken? cancel,
}) async => throw StateError('Unexpected guest request');
void main() {
  test('actual Type integers define categories; duplicate or guessed string ids fail', () {
    expect(TikTokVideoCatalog.parseCategories({'categories': _categories}).map((row) => row.id), ['120', '104']);
    for (final rows in [
      [
        {'Type': '120', 'Name': 'All'},
      ],
      [
        {'Type': 120, 'Name': 'All'},
        {'Type': 120, 'Name': 'Duplicate'},
      ],
    ]) {
      expect(() => TikTokVideoCatalog.parseCategories({'categories': rows}), throwsA(isA<ApiChanged>()));
    }
  });
  test('large ids remain exact strings and a numeric rounded id is never admitted', () {
    final item = TikTokVideoCatalog.parseItems({
      'items': [
        _row(0),
        {..._row(1), 'id': jsonDecode('1234567890123456790')},
        _row(0),
      ],
    }).single;
    expect(item.id, '1234567890123456789');
    final video = item.video as PublicWebVideo;
    expect(video.authorId, '9000000000000000001');
    expect(video.pageSource, 'author');
    expect(video.pageToken, isEmpty);
  });
  test('selected category and continuation stay bound to one actual finite snapshot', () async {
    var calls = 0;
    final source = TikTokVideoCatalog(
      http: _Http(),
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        expect(page.toString(), 'https://www.tiktok.com/explore');
        expect(capture, isNot(contains('document.cookie')));
        if (script.contains('"mode":"categories"')) return {'kind': 'categories', 'categories': _categories};
        return _catalog(script.contains('"categoryType":104') ? '104' : '120');
      },
    );
    final categories = await source.categories();
    final first = await source.page(categories.first);
    expect(first.items, hasLength(20));
    expect(first.hasMore, isTrue);
    final second = await source.page(categories.first, page: 2, cursor: first.nextCursor);
    expect(second.items, hasLength(1));
    expect(second.hasMore, isFalse);
    await expectLater(
      source.page(categories.last, page: 2, cursor: first.nextCursor),
      throwsA(isA<StreamUnavailable>()),
    );
    expect(calls, 2, reason: 'no invented API cursor or reissued signed continuation');
  });
  test('refusal and missing initialization are failures instead of a successful empty page', () async {
    for (final kind in ['refused', 'uninitialized', 'login']) {
      final source = TikTokVideoCatalog(
        http: _Http(),
        guest: ({required site, required page, required capture, required script, cancel}) async => {'kind': kind},
      );
      await expectLater(source.categories(), throwsA(isA<SiteError>()));
    }
  });
  test('late cancelled refresh cannot replace the previous complete snapshot', () async {
    var now = DateTime.utc(2026);
    var cancelRefresh = false;
    final cancel = CancelToken();
    final source = TikTokVideoCatalog(
      http: _Http(),
      now: () => now,
      guest: ({required site, required page, required capture, required script, cancel}) async {
        if (script.contains('"mode":"categories"')) return {'kind': 'categories', 'categories': _categories};
        if (cancelRefresh) cancel!.cancel();
        return _catalog('120');
      },
    );
    final category = (await source.categories()).first;
    final first = await source.page(category);
    now = now.add(const Duration(minutes: 3));
    cancelRefresh = true;
    await expectLater(source.page(category, cancel: cancel), throwsA(isA<TransportFailure>()));
    expect((await source.page(category, page: 2, cursor: first.nextCursor)).items, hasLength(1));
  });
  test('selected details require both exact id and current public author identity', () {
    for (final html in [_detail(id: '1234567890123456790'), _detail(username: 'another')]) {
      expect(() => TikTokVideoCatalog.parseDetail(html, _selected), throwsA(isA<ApiChanged>()));
    }
    expect(() => TikTokVideoCatalog.parseDetail(_detail(restricted: true), _selected), throwsA(isA<NeedsLogin>()));
    expect(() => TikTokVideoCatalog.parseDetail(_detail(status: -1), _selected), throwsA(isA<StreamUnavailable>()));
  });
  test('fresh response cookies reach only owned media and never the next selection', () async {
    final http = _Http();
    final source = TikTokVideoCatalog(http: http, guest: _noGuest);
    final first = (await source.detail(_selected)).single;
    final second = (await source.detail(_selected)).single;
    expect(first.id, '${_selected.id}:1');
    expect(first.qualities.single.headers['cookie'], 'ttwid=visitor1');
    expect(second.qualities.single.headers['cookie'], 'ttwid=visitor2');
    expect(http.requests.every((r) => !r.headers.containsKey('cookie')), isTrue);
    expect(http.media.map((r) => r.headers['cookie']), ['ttwid=visitor1', 'ttwid=visitor2']);
    expect(http.media.every((r) => r.headers['range'] == 'bytes=0-1023' && !r.followRedirects), isTrue);
  });
  test('mismatched HTTP detail stops the real selected resolver before media', () async {
    final http = _Http(body: _detail(id: '1234567890123456790'));
    await expectLater(TikTokVideoCatalog(http: http, guest: _noGuest).detail(_selected), throwsA(isA<ApiChanged>()));
    expect(http.media, isEmpty);
  });
  test('an account cookie in a response ends admission before any media work', () async {
    final http = _Http(account: true);
    await expectLater(TikTokVideoCatalog(http: http, guest: _noGuest).detail(_selected), throwsA(isA<RiskControl>()));
    expect(http.media, isEmpty);
  });
  test('media domains exclude impostors, credential URLs, plain HTTP and arbitrary ports', () {
    expect(TikTokVideoCatalog.mediaAllowed(Uri.parse('https://v16-webapp-prime.us.tiktok.com/video/content')), isTrue);
    for (final value in [
      'https://eviltiktok.com/video',
      'http://v16.tiktok.com/video',
      'https://user@v16.tiktok.com/video',
      'https://v16.tiktok.com:8443/video',
      'https://v16.tiktok.com/video#fragment',
    ]) {
      expect(TikTokVideoCatalog.mediaAllowed(Uri.parse(value)), isFalse, reason: value);
    }
  });
}
