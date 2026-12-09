import 'dart:async';
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

const _id = '5191956058485481810';
const _other = '5191956058485481811';
const _video = PublicWebVideo(site: 'kwai', id: _id, title: 'Selected');
const _source = 'https://aws-br-cdn.kwai.net/upic/selected.mp4?sig=SYNTHETIC_ONLY';
Map<String, Object?> _row(String id, {String source = _source}) => {
  'photo_id_str': id,
  'photo_id': 5191956058485482000.0,
  'caption': 'Public $id',
  'user_name': 'Author',
  'user_id_str': '9000000000000000001',
  'timestamp': 1764800000000,
  'cover_thumbnail_urls': [
    {'url': 'https://aws-br-pic.kwai.net/cover.jpg'},
  ],
  'main_mv_urls': [
    {'url': source},
  ],
};
Map<String, Object?> _list({Object? cursor, Object? rows}) => {
  'result': 1,
  'feeds': rows ?? [_row(_id)],
  'pcursor': ?cursor,
};

final class _Http implements LiveHttp {
  final metadata = <LiveRequest>[];
  final media = <LiveRequest>[];
  Map<String, Object?> listing = _list();
  Map<String, Object?> selected = _list(rows: [_row(_other), _row(_id)]);
  Future<LiveResponse> Function(LiveRequest)? sendScript;
  int mediaStatus = 206;
  bool mp4 = true;
  bool cancelledBody = false;
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    metadata.add(request);
    if (sendScript case final script?) return await script(request);
    final data = request.url.path.endsWith('/slides') ? selected : listing;
    return LiveResponse(
      status: 200,
      url: request.url,
      bytes: utf8.encode(jsonEncode(data)),
      headers: const {
        'set-cookie': ['sessionid=SYNTHETIC_ACCOUNT_COOKIE; Path=/; Secure'],
      },
    );
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async {
    media.add(request);
    final controller = StreamController<List<int>>();
    controller.onListen = () {
      controller.add(
        mp4 ? [0, 0, 0, 24, 102, 116, 121, 112, ...List.filled(1016, 0)] : utf8.encode('<html>verification</html>'),
      );
      if (!mp4) unawaited(controller.close());
    };
    controller.onCancel = () {
      cancelledBody = true;
      unawaited(controller.close());
    };
    return LiveStreamedResponse(
      status: mediaStatus,
      url: request.url,
      body: controller.stream,
      headers: {
        'content-type': [if (mp4) 'application/octet-stream' else 'text/html'],
      },
    );
  }

  @override
  void close() {}
}

Future<VideoCatalogCategory> _category(KwaiVideoCatalog source, [int at = 0]) async => (await source.categories())[at];
void main() {
  test('overseas namespace and the four published official keys do not borrow Chinese Kuaishou IDs', () async {
    final http = _Http();
    final source = KwaiVideoCatalog(http);
    final sections = await source.categories();
    expect(source.site, 'kwai');
    expect(sections.map((s) => s.id), ['Film&TV', 'Comedy', 'Liferecord', 'Sports']);
    expect(sections.every((s) => s.site == 'kwai' && s.parent == 'discover'), isTrue);
    await source.page(sections.last);
    final request = http.metadata.single;
    final body = jsonDecode(utf8.decode(request.body!)) as Map;
    expect(request.method, 'POST');
    expect(request.url.toString(), 'https://www.kwai.com/rest/o/w/pwa/v2/search/word/outer');
    expect(body['searchWord'], 'Sports');
    expect(body['request_source'], 1102);
    expect(body['pcursor'], 0);
    expect(body['count'], 15);
    expect(body['mobile'], isTrue);
    expect(request.followRedirects, isFalse);
    expect(request.headers.keys.any((k) => {'cookie', 'authorization'}.contains(k.toLowerCase())), isFalse);
  });
  test('photo_id_str remains exact even when the numeric field is already rounded', () async {
    final source = KwaiVideoCatalog(_Http());
    final result = await source.page(await _category(source));
    expect(result.items.single.id, _id);
    final item = result.items.single.video as PublicWebVideo;
    expect(item.id, _id);
    expect(item.authorId, '9000000000000000001');
    expect(item.pageToken, isEmpty);
    expect(item.pageSource, isEmpty);
    expect(item.publishedAt, DateTime.fromMillisecondsSinceEpoch(1764800000000, isUtc: true));
    expect(item.title, isNot(contains('SYNTHETIC_ONLY')));
  });
  test('missing continuation stops even for a full batch and never fabricates an offset', () async {
    final http = _Http()
      ..listing = _list(rows: [for (var i = 0; i < 15; i++) _row((BigInt.parse(_id) + BigInt.from(i)).toString())]);
    final source = KwaiVideoCatalog(http);
    final category = await _category(source);
    final first = await source.page(category);
    expect(first.items, hasLength(15));
    expect(first.hasMore, isFalse);
    expect(first.nextCursor, isNull);
    final second = await source.page(category, page: 2);
    expect(second.items, isEmpty);
    expect(second.hasMore, isFalse);
    expect(http.metadata, hasLength(1));
  });
  test('only an actual cursor is forwarded and repeated or no_more continuation ends', () async {
    final http = _Http()..listing = _list(cursor: '5');
    final source = KwaiVideoCatalog(http);
    final category = await _category(source);
    final first = await source.page(category);
    expect(first.hasMore, isTrue);
    final second = await source.page(category, page: 2, cursor: first.nextCursor);
    expect((jsonDecode(utf8.decode(http.metadata.last.body!)) as Map)['pcursor'], 5);
    expect(second.hasMore, isFalse);
    http.listing = _list(cursor: 'no_more');
    expect((await source.page(category)).hasMore, isFalse);
  });
  test('cursor is category and refresh bound before any new request', () async {
    final http = _Http()..listing = _list(cursor: 4);
    final source = KwaiVideoCatalog(http);
    final categories = await source.categories();
    final first = await source.page(categories.first);
    await expectLater(source.page(categories.last, page: 2, cursor: first.nextCursor), throwsFormatException);
    source.invalidate();
    await expectLater(source.page(categories.first, page: 2, cursor: first.nextCursor), throwsFormatException);
    expect(http.metadata, hasLength(1));
  });
  test('refresh re-requests real metadata without requiring different recommendations', () async {
    final http = _Http();
    final source = KwaiVideoCatalog(http);
    final category = await _category(source);
    final first = await source.page(category);
    source.invalidate();
    final second = await source.page(category);
    expect(http.metadata, hasLength(2));
    expect(second.items.single.id, first.items.single.id);
  });
  test('late discovery response cannot survive invalidate and explicit cancellation is forwarded', () async {
    final http = _Http();
    final gate = Completer<LiveResponse>();
    http.sendScript = (_) => gate.future;
    final source = KwaiVideoCatalog(http);
    final category = await _category(source);
    final cancel = CancelToken();
    final pending = source.page(category, cancel: cancel);
    source.invalidate();
    gate.complete(LiveResponse(status: 200, url: http.metadata.single.url, bytes: utf8.encode(jsonEncode(_list()))));
    await expectLater(
      pending,
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
    );
    expect(http.metadata.single.cancel, same(cancel));
    cancel.cancel();
    await expectLater(source.page(category, cancel: cancel), throwsA(isA<TransportFailure>()));
    expect(http.metadata, hasLength(1));
  });
  test('selected detail requires the exact string ID, not the first recommendation', () async {
    final http = _Http();
    final source = KwaiVideoCatalog(http);
    final parts = await source.detail(_video);
    expect(parts.single.id, '$_id:1');
    final body = jsonDecode(utf8.decode(http.metadata.single.body!)) as Map;
    expect(body, {'photo_id_str': _id, 'count': 3, 'request_source': 1105, 'mobile': true});
    expect(http.metadata.single.url.path, '/rest/o/w/pwa/feed/slides');
    expect(parts.single.qualities.single.url, _source);
    expect(http.media.single.headers['range'], 'bytes=0-1023');
    expect(http.cancelledBody, isTrue);
    expect(
      [
        ...http.metadata,
        ...http.media,
      ].every((r) => r.headers.keys.every((k) => !{'cookie', 'authorization'}.contains(k.toLowerCase()))),
      isTrue,
    );
  });
  test('recommendations without the selected ID or unsafe numeric-only IDs never become a playable part', () async {
    final http = _Http()..selected = _list(rows: [_row(_other)]);
    final source = KwaiVideoCatalog(http);
    await expectLater(source.detail(_video), throwsA(isA<StreamUnavailable>()));
    expect(http.media, isEmpty);
    final row = _row(_id)..remove('photo_id_str');
    http.selected = _list(rows: [row]);
    await expectLater(source.detail(_video), throwsA(isA<StreamUnavailable>()));
    expect(http.media, isEmpty);
  });
  test('HTTP200 HTML media is rejected and its stream is closed without retaining source text', () async {
    final http = _Http()
      ..mp4 = false
      ..mediaStatus = 200;
    await expectLater(KwaiVideoCatalog(http).detail(_video), throwsA(isA<StreamUnavailable>()));
    expect(http.cancelledBody, isTrue);
  });
  test('200 media reads only the first chunk needed then cancels instead of waiting for the complete file', () async {
    final http = _Http()..mediaStatus = 200;
    final parts = await KwaiVideoCatalog(http).detail(_video);
    expect(parts.single.qualities.single.format, StreamFormat.other);
    expect(http.cancelledBody, isTrue);
  });
  test('detail is fresh for each call and discovery invalidation never retires active playback resolution', () async {
    final http = _Http();
    final source = KwaiVideoCatalog(http);
    final gate = Completer<LiveResponse>();
    http.sendScript = (r) => gate.future;
    final pending = source.detail(_video);
    source.invalidate();
    gate.complete(LiveResponse(status: 200, url: http.metadata.single.url, bytes: utf8.encode(jsonEncode(_list()))));
    await pending;
    http
      ..sendScript = null
      ..selected = _list(rows: [_row(_id, source: 'https://aws-br-cdn.kwai.net/upic/fresh.mp4?sig=SYNTHETIC_NEW')]);
    final current = await source.detail(_video);
    expect(http.metadata, hasLength(2));
    expect(http.media, hasLength(2));
    expect(current.single.qualities.single.url, contains('/fresh.mp4'));
  });
  test('server restriction, regional denial and non-media origins stay explicit without login bypass', () async {
    final http = _Http()..selected = {..._list(), 'isBrElectionTakedown': true};
    final source = KwaiVideoCatalog(http);
    await expectLater(source.detail(_video), throwsA(isA<StreamUnavailable>()));
    expect(http.media, isEmpty);
    for (final url in [
      'https://evil.test/x.mp4',
      'http://aws-br-cdn.kwai.net/x.mp4',
      'https://u:p@aws-br-cdn.kwai.net/x.mp4',
      'https://aws-br-cdn.kwai.net:444/x.mp4',
    ]) {
      http.selected = _list(rows: [_row(_id, source: url)]);
      await expectLater(source.detail(_video), throwsA(isA<StreamUnavailable>()));
    }
    expect(http.media, isEmpty);
    http.listing = {'result': 5002};
    await expectLater(source.page(await _category(source)), throwsA(isA<RiskControl>()));
  });
  test('wrong namespaces, malformed schema and retired cursors never report a successful empty directory', () async {
    final http = _Http();
    final source = KwaiVideoCatalog(http);
    await expectLater(
      source.page(const VideoCatalogCategory(site: 'kuaishou', id: 'Sports', name: 'Wrong', parent: 'discover')),
      throwsFormatException,
    );
    expect(http.metadata, isEmpty);
    http.listing = {
      'result': 1,
      'feeds': [null, 4, 'bad'],
    };
    await expectLater(source.page(await _category(source)), throwsA(isA<ApiChanged>()));
    http.listing = {'result': 1, 'feeds': []};
    final empty = await source.page(await _category(source));
    expect(empty.items, isEmpty);
    expect(empty.hasMore, isFalse);
  });
}
