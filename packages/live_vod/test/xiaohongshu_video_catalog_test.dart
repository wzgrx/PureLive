import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

const category = VideoCatalogCategory(site: 'xiaohongshu', id: 'homefeed.video_v3', name: '视频');
String note(int index) => index.toRadixString(16).padLeft(24, '0');
Map<String, Object?> row(int index) => {
  'id': note(index),
  'type': 'video',
  'title': 'Video $index',
  'pageToken': 'synthetic-note-$index',
  'pageSource': 'pc_cfeed',
  'cover': 'https://example.test/cover.jpg',
};
Map<String, Object?> catalog({String selected = 'homefeed.video_v3', int count = 25}) => {
  'kind': 'catalog',
  'selected': selected,
  'categories': [
    {'id': category.id, 'name': category.name},
  ],
  'items': [for (var i = 1; i <= count; i++) row(i)],
};
void main() {
  test('the actual official default is preferred over a different video-only category', () {
    final values = XiaohongshuVideoCatalog.parseCategories({
      'defaultCategory': 'homefeed_recommend',
      'categories': [
        {'id': category.id, 'name': category.name},
        {'id': 'homefeed_recommend', 'name': '推荐'},
      ],
    });
    expect(values.map((row) => row.id), ['homefeed_recommend', category.id]);
  });
  test('native bridge object-keyed categories and pages remain usable', () async {
    final source = XiaohongshuVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async => <Object?, Object?>{
        ...catalog(),
      },
    );
    expect((await source.categories()).single.id, category.id);
    expect((await source.page(category)).items, hasLength(20));
  });
  test('official video category is preferred while identities and remaining order are kept', () {
    final values = XiaohongshuVideoCatalog.parseCategories({
      'categories': [
        {'id': 'homefeed_recommend', 'name': '推荐'},
        {'id': category.id, 'name': '视频'},
        {'id': category.id, 'name': 'Duplicate'},
        {'id': '../unsafe', 'name': 'Invalid'},
      ],
    });
    expect(values.map((item) => item.id), [category.id, 'homefeed_recommend']);
  });
  test('one finite official SDK snapshot pages locally and freezes each selection context', () async {
    var calls = 0;
    final source = XiaohongshuVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        expect(site, 'xiaohongshu');
        expect(page.path, '/explore');
        expect(script, contains('feed.switchCategory'));
        expect(script, contains('feed.fetchFeeds'));
        return catalog();
      },
    );
    final first = await source.page(category);
    expect(first.items, hasLength(20));
    expect(first.hasMore, isTrue);
    final selected = first.items.first.video as PublicWebVideo;
    expect(selected.pageToken, 'synthetic-note-1');
    expect(selected.pageSource, 'pc_cfeed');
    final second = await source.page(category, page: 2, cursor: first.nextCursor);
    expect(second.items, hasLength(5));
    expect(second.items.first.id, note(21));
    expect(second.hasMore, isFalse);
    expect(calls, 1);
    expect(selected.duration, Duration.zero);
  });
  test('cancelled continuation does not consume the owned metadata snapshot', () async {
    final source = XiaohongshuVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async => catalog(),
    );
    final first = await source.page(category);
    final cancelled = CancelToken()..cancel();
    await expectLater(
      source.page(category, page: 2, cursor: first.nextCursor, cancel: cancelled),
      throwsA(isA<TransportFailure>()),
    );
    expect((await source.page(category, page: 2, cursor: first.nextCursor)).items, hasLength(5));
  });
  test('an invalid replacement cannot retire a different valid cached category', () async {
    var broken = false;
    final source = XiaohongshuVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async =>
          broken ? catalog(selected: 'wrong') : catalog(),
    );
    final first = await source.page(category);
    broken = true;
    const other = VideoCatalogCategory(site: 'xiaohongshu', id: 'homefeed.other', name: 'Other');
    await expectLater(source.page(other), throwsA(isA<ApiChanged>()));
    expect((await source.page(category, page: 2, cursor: first.nextCursor)).items, hasLength(5));
  });
  test('invalid duplicate context cannot hide the subsequent valid video identity', () {
    final invalid = row(1)..['pageToken'] = '';
    final values = XiaohongshuVideoCatalog.parseItems({
      'items': [
        invalid,
        row(1),
        {'id': note(2), 'type': 'normal'},
      ],
    }, category.id);
    expect(values.map((value) => value.id), [note(1)]);
    expect(
      () => XiaohongshuVideoCatalog.parseItems({
        'items': [row(1)..['pageSource'] = 'pc_feed'],
      }, category.id),
      throwsA(isA<ApiChanged>()),
    );
  });
  test('detail carries only this note token/source and requires exact returned identity', () async {
    var calls = 0;
    final source = XiaohongshuVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        expect(page.path, '/explore/${note(1)}');
        expect(page.queryParameters['xsec_token'], 'synthetic-selected');
        expect(page.queryParameters['xsec_source'], 'pc_cfeed');
        expect(script, contains('noteStore.noteRequest.fetchNote'));
        return {
          'kind': 'detail',
          'id': note(1),
          'userAgent': 'Synthetic agent',
          'qualities': [
            {
              'url': 'https://example.test/video.mp4?signature=synthetic%2Fvalue',
              'backups': ['https://backup.test/video.mp4'],
              'height': 720,
            },
          ],
        };
      },
    );
    final selected = PublicWebVideo(
      site: 'xiaohongshu',
      id: note(1),
      title: 'Selected',
      pageToken: 'synthetic-selected',
      pageSource: 'pc_cfeed',
    );
    final part = (await source.detail(selected)).single;
    expect(part.id, '${note(1)}:1');
    expect(part.duration, Duration.zero);
    expect(part.qualities.single.url, 'https://example.test/video.mp4?signature=synthetic%2Fvalue');
    expect(part.qualities.single.codec, isNull);
    expect(part.qualities.single.headers.keys, isNot(contains('cookie')));
    expect(calls, 1);
    expect(
      () => XiaohongshuVideoCatalog.parseDetail({'kind': 'detail', 'id': note(2), 'qualities': <Object?>[]}, selected),
      throwsA(isA<ApiChanged>()),
    );
  });
  test('missing access context and an explicit guest refusal are not successful empty media', () async {
    var calls = 0;
    final source = XiaohongshuVideoCatalog(
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        return {'kind': 'refused'};
      },
    );
    final expired = PublicWebVideo(site: 'xiaohongshu', id: note(1), title: 'Expired');
    await expectLater(source.detail(expired), throwsA(isA<StreamUnavailable>()));
    expect(calls, 0);
    await expectLater(source.categories(), throwsA(isA<RiskControl>()));
    expect(calls, 1);
    expect(
      () => XiaohongshuVideoCatalog.parseDetail({
        'kind': 'detail',
        'id': note(1),
        'qualities': [
          {'url': 'file:///private/file'},
          {'url': 'https://user:password@example.test/file.mp4'},
          {'url': 'https://example.test/protected.mp4', 'encrypted': true},
        ],
      }, expired),
      throwsA(isA<StreamUnavailable>()),
    );
  });
  test('rendition identity survives reordering and removal without following an array index', () {
    final selected = PublicWebVideo(site: 'xiaohongshu', id: note(1), title: 'Selected');
    final high = {'id': 'h264:high:1920:1080:30:2000000:', 'url': 'https://example.test/high.mp4', 'height': 1080};
    final low = {'id': 'h264:low:1280:720:30:800000:', 'url': 'https://example.test/low.mp4', 'height': 720};
    PublicVideoPart parse(List<Map<String, Object?>> values) => XiaohongshuVideoCatalog.parseDetail({
      'kind': 'detail',
      'id': selected.id,
      'qualities': values,
    }, selected).single;
    final first = parse([high, low]);
    final second = parse([low, high]);
    final removed = parse([low]);
    expect(first.qualities.first.id, second.qualities.last.id);
    expect(first.qualities.last.id, removed.qualities.single.id);
    expect(first.qualities.first.id, isNot(removed.qualities.single.id));
  });
}
