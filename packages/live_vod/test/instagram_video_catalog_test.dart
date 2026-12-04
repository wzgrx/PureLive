import 'dart:async';
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/instagram.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:test/test.dart';

const _origin = 'https://www.instagram.com';
const _pk = '1234567890123456789';
const _id = 'POLARIS_1234567890123456789';
const _code = 'Generated_1';
const _media = 'https://scontent-test.cdninstagram.com/generated.mp4?synthetic=1';
const _cover = 'https://scontent-test.cdninstagram.com/generated.jpg';

Map<String, Object?> _categories({String keyword = 'generated game', String path = '/popular/generated%20game/'}) => {
  'kind': 'categories',
  'origin': _origin,
  'canonicalUrl': '$_origin/popular/',
  'categories': [
    {'keyword': keyword, 'name': 'Generated category', 'path': path},
  ],
};

Map<String, Object?> _item({Object pk = _pk, Object id = _id, Object shortcode = _code}) => {
  'pk': pk,
  'id': id,
  'shortcode': shortcode,
  'title': 'Generated selected video',
  'cover': _cover,
  'author': 'Generated author',
  'duration': 30,
};

Map<String, Object?> _page({String keyword = 'generated game', String path = '/popular/generated%20game/'}) => {
  'kind': 'catalog',
  'origin': _origin,
  'canonicalUrl': '$_origin$path',
  'keyword': keyword,
  'finiteSnapshot': true,
  'serverHasMore': true,
  'items': [_item()],
};

Map<String, Object?> _detail({String code = _code, String pk = _pk, String id = _id, String media = _media}) => {
  'kind': 'detail',
  'origin': _origin,
  'canonicalUrl': '$_origin/reel/$_code/',
  'shortcode': code,
  'pk': pk,
  'id': id,
  'variants': [media],
};

const _selected = PublicWebVideo(
  site: 'instagram',
  id: _pk,
  title: 'Generated selected video',
  pageToken: _id,
  pageSource: '$_origin/reel/$_code/',
);

Map<String, dynamic> _options(String script) =>
    jsonDecode(RegExp('const options=(.*);').firstMatch(script)!.group(1)!) as Map<String, dynamic>;

final class _Http implements LiveHttp {
  new({this.mp4 = true});
  final bool mp4;
  final media = <LiveRequest>[];

  @override
  Future<LiveResponse> send(LiveRequest request) async => throw StateError('No unverified native page fallback');

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async {
    media.add(request);
    return LiveStreamedResponse(
      status: 206,
      url: request.url,
      body: Stream.value(
        mp4 ? [0, 0, 0, 24, 102, 116, 121, 112, ...List.filled(1016, 0)] : utf8.encode('<html>not video</html>'),
      ),
    );
  }

  @override
  void close() {}
}

void main() {
  test('official keyword and page path define categories; signed or account paths are rejected', () {
    final result = InstagramVideoCatalog.parseCategories(_categories()).single;
    expect(result.id, 'generated game');
    expect(result.parent, '/popular/generated%20game/');
    for (final path in [
      '/accounts/login/',
      '/popular/generated/?unknown=1',
      '/popular/generated/#fragment',
      '/popular/a%2Fb/',
      '/popular/a%5Cb/',
      '/popular/a%252Fb/',
      '/popular/%2e%2e/',
      '/popular/%EF%BB%BFgenerated/',
      '/popular/a%EF%BB%BFb/',
      '//other.example/popular/generated/',
    ]) {
      expect(
        () => InstagramVideoCatalog.parseCategories(_categories(path: path)),
        throwsA(isA<ApiChanged>()),
        reason: path,
      );
    }
  });

  test('large pk and opaque Relay identity stay separate strings and a cover need not be MP4', () {
    final item = InstagramVideoCatalog.parseItems({
      'items': [_item()],
    }).single;
    final video = item.video as PublicWebVideo;
    expect(item.id, _pk);
    expect(video.id, _pk);
    expect(video.pageToken, _id);
    expect(video.pageSource, '$_origin/reel/$_code/');
    expect(video.cover, _cover);
    for (final row in [_item(pk: int.parse('1234567890123456789')), _item(id: 123), _item(shortcode: '../other')]) {
      expect(
        () => InstagramVideoCatalog.parseItems({
          'items': [row],
        }),
        throwsA(isA<ApiChanged>()),
      );
    }
  });

  test('fresh category then exact selected detail reaches only bounded native MP4 media', () async {
    final http = _Http();
    final pages = <Uri>[];
    final source = InstagramVideoCatalog(
      http: http,
      guest: ({required site, required page, required capture, required script, cancel}) async {
        expect(site, 'instagram');
        expect(capture, isEmpty);
        pages.add(page);
        final request = _options(script);
        return switch (request['mode']) {
          'categories' => _categories(),
          'page' => _page(),
          'detail' => _detail(),
          _ => throw StateError('Unexpected operation'),
        };
      },
    );
    final category = (await source.categories()).single;
    final batch = await source.page(category);
    expect(batch.items, hasLength(1));
    expect(
      batch.hasMore,
      isFalse,
      reason: 'the source explicitly exposes one current batch, not a guessed server cursor',
    );
    final parts = await source.detail(batch.items.single.video as PublicWebVideo);
    final quality = parts.single.qualities.single;
    expect(quality.url, _media);
    expect(quality.label, 'MP4');
    expect(pages.map((page) => page.toString()), [
      '$_origin/explore/',
      '$_origin/popular/generated%20game/',
      '$_origin/reel/$_code/',
    ]);
    expect(http.media.single.headers['range'], 'bytes=0-1023');
    expect(http.media.single.headers['referer'], '$_origin/reel/$_code/');
    expect(
      http.media.single.headers.keys.any(
        (key) => key.toLowerCase() == 'cookie' || key.toLowerCase() == 'authorization',
      ),
      isFalse,
    );
    expect((await source.page(category, page: 2)).items, isEmpty);
    expect(pages, hasLength(3), reason: 'there is no invented or replayed pagination request');
    await expectLater(source.page(category, page: 2, cursor: 'unobserved'), throwsFormatException);
  });

  test('wrong current page or category is a failure rather than an empty successful listing', () async {
    for (final reply in [
      {..._page(), 'canonicalUrl': '$_origin/popular/'},
      {..._page(), 'keyword': 'other'},
      {..._page(), 'finiteSnapshot': false},
      {..._page(), 'serverHasMore': null},
    ]) {
      final source = InstagramVideoCatalog(
        http: _Http(),
        guest: ({required site, required page, required capture, required script, cancel}) async =>
            _options(script)['mode'] == 'categories' ? _categories() : reply,
      );
      final category = (await source.categories()).single;
      await expectLater(source.page(category), throwsA(isA<ApiChanged>()));
    }
  });

  test('login/refusal/missing JSON are never disguised as successful empty categories', () async {
    for (final kind in ['login', 'refused', 'unavailable', 'uninitialized']) {
      final source = InstagramVideoCatalog(
        http: _Http(),
        guest: ({required site, required page, required capture, required script, cancel}) async => {'kind': kind},
      );
      await expectLater(source.categories(), throwsA(isA<SiteError>()));
    }
  });

  test('selected shortcode pk and Relay id all match before any media request', () async {
    for (final reply in [_detail(code: 'Other_1'), _detail(pk: '1234567890123456790'), _detail(id: 'POLARIS_other')]) {
      final http = _Http();
      final source = InstagramVideoCatalog(
        http: http,
        guest: ({required site, required page, required capture, required script, cancel}) async => reply,
      );
      await expectLater(source.detail(_selected), throwsA(isA<ApiChanged>()));
      expect(http.media, isEmpty);
    }
  });

  test('untrusted media or HTML cannot reach playback and no account headers are introduced', () async {
    for (final address in ['https://evil.example/generated.mp4', 'http://scontent-test.cdninstagram.com/a.mp4']) {
      final http = _Http();
      final source = InstagramVideoCatalog(
        http: http,
        guest: ({required site, required page, required capture, required script, cancel}) async =>
            _detail(media: address),
      );
      await expectLater(source.detail(_selected), throwsA(isA<StreamUnavailable>()));
      expect(http.media, isEmpty);
    }
    final source = InstagramVideoCatalog(
      http: _Http(mp4: false),
      guest: ({required site, required page, required capture, required script, cancel}) async => _detail(),
    );
    await expectLater(source.detail(_selected), throwsA(isA<StreamUnavailable>()));
  });

  test('manual invalidation rejects a late discovery batch and fresh page performs a new operation', () async {
    final gate = Completer<Object?>();
    var calls = 0;
    final source = InstagramVideoCatalog(
      http: _Http(),
      guest: ({required site, required page, required capture, required script, cancel}) async {
        if (_options(script)['mode'] == 'categories') return _categories();
        calls++;
        return calls == 1 ? gate.future : _page();
      },
    );
    final category = (await source.categories()).single;
    final pending = source.page(category);
    source.invalidate();
    gate.complete(_page());
    await expectLater(pending, throwsA(isA<TransportFailure>()));
    expect((await source.page(category)).items, hasLength(1));
    expect(calls, 2);
  });

  test('directory invalidation does not cancel an already selected video resolution', () async {
    final gate = Completer<Object?>();
    final source = InstagramVideoCatalog(
      http: _Http(),
      guest: ({required site, required page, required capture, required script, cancel}) => gate.future,
    );
    final pending = source.detail(_selected);
    source.invalidate();
    gate.complete(_detail());
    expect((await pending).single.qualities.single.url, _media);
  });

  test('caller cancellation still retires pending selected detail before media', () async {
    final gate = Completer<Object?>();
    final cancel = CancelToken();
    final http = _Http();
    final source = InstagramVideoCatalog(
      http: http,
      guest: ({required site, required page, required capture, required script, cancel}) => gate.future,
    );
    final pending = source.detail(_selected, cancel: cancel);
    cancel.cancel();
    gate.complete(_detail());
    await expectLater(pending, throwsA(isA<TransportFailure>()));
    expect(http.media, isEmpty);
  });

  test('guest failures keep typed capability without private exception details', () async {
    for (final failure in [
      StateError('synthetic-private-visitor-detail'),
      const ApiChanged.withCode(
        'instagram',
        ApiFailureCode.publicBrowserRuntimeUnavailable,
        'synthetic-private-visitor-detail',
      ),
    ]) {
      final source = InstagramVideoCatalog(
        http: _Http(),
        guest: ({required site, required page, required capture, required script, cancel}) async {
          if (failure is Error) throw failure;
          if (failure is Exception) throw failure;
          throw StateError('Invalid synthetic fixture');
        },
      );
      Object? caught;
      try {
        await source.categories();
      } on Object catch (error) {
        caught = error;
      }
      expect(caught, isA<ApiChanged>());
      expect(caught.toString(), isNot(contains('synthetic-private')));
      if (failure is ApiChanged) expect((caught! as ApiChanged).code, ApiFailureCode.publicBrowserRuntimeUnavailable);
    }
  });
}
