import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

String _home() {
  final model = jsonEncode({
    'categories': [
      {'id': '21', 'name': 'CS2', 'isRecomTag': 2, 'href': '/video/videotag/list?tagId=21'},
      {'id': '422', 'name': 'Game second namespace', 'isRecomTag': 1, 'href': '/video/videotag/list?tagId=422'},
    ],
  });
  final payload =
      '0:${jsonEncode({
        'props': {'model': model},
      })}\n';
  return '<a href="/video/videotag/list?tagId=21">CS2</a><script>self.__next_f.push(${jsonEncode([1, payload])});</script>';
}

final class _Http implements LiveHttp {
  final requests = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    requests.add(request);
    Object? value;
    if (request.url.path == '/') return LiveResponse(status: 200, url: request.url, bytes: utf8.encode(_home()));
    if (request.url.path == '/api/csrf/getCookie') {
      return LiveResponse(
        status: 200,
        url: request.url,
        bytes: utf8.encode('{"error":0,"data":[]}'),
        headers: const {
          'set-cookie': ['acf_ctn=synthetic-visitor-csrf; Domain=.douyu.com; Path=/; Secure'],
        },
      );
    }
    if (request.url.path == '/wgapi/vodnc/front/home/tagVideoList') {
      value = {
        'error': 0,
        'data': {
          'videoList': [
            {
              'hashId': 'ABCDEFGHIJKLMNOP',
              'pointId': '00000000000000000000000001',
              'title': 'Current selected game category',
              'videoDuration': '01:23',
              'author': 'Synthetic creator',
            },
          ],
        },
      };
    } else {
      value = {
        'error': 0,
        'data': jsonEncode({
          'title': 'Legacy finance namespace',
          'pageCount': 1,
          'videoList': [
            {'hashVid': 'qrstuvwxyzABCDEF', 'title': 'Wrong legacy category', 'video_duration': '01:00'},
          ],
        }),
      };
    }
    return LiveResponse(status: 200, url: request.url, bytes: utf8.encode(jsonEncode(value)));
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

void main() {
  test('current Douyu RSC category keeps its explicit recommendation namespace', () {
    final categories = DouyuVideoCatalog.parseCategories(_home());
    expect(categories.map((category) => (category.id, category.parent)), [('21', '2'), ('422', '1')]);
  });
  test('current navigation never sends its id to legacy videogtag taxonomy', () async {
    final http = _Http();
    const category = VideoCatalogCategory(site: 'douyu', id: '21', parent: '2', name: 'CS2');
    final result = await DouyuVideoCatalog(http).page(category);
    expect(
      http.requests.any(
        (request) => request.url.path == '/wgapi/vodnc/front/home/tagVideoList' && request.method == 'POST',
      ),
      isTrue,
    );
    expect(http.requests.any((request) => request.url.path == '/video/videotag/getVideoListByTag'), isFalse);
    expect(result.items.single.title, 'Current selected game category');
    expect(result.items.single.id, 'ABCDEFGHIJKLMNOP');
  });
  test('offset cursor remains category and refresh-generation bound', () async {
    final http = _Http();
    final source = DouyuVideoCatalog(http);
    const category = VideoCatalogCategory(site: 'douyu', id: '21', parent: '2', name: 'CS2');
    final first = await source.page(category);
    final csrf = http.requests.first;
    final post = http.requests.last;
    expect(csrf.url.path, '/api/csrf/getCookie');
    expect(csrf.headers.containsKey('cookie'), isFalse);
    expect(post.headers['cookie'], 'acf_ctn=synthetic-visitor-csrf');
    final fields = jsonDecode(utf8.decode(post.body!)) as Map;
    expect(fields['navId'], 21);
    expect(fields['isRecomTag'], 2);
    expect(fields['ccn'], 'synthetic-visitor-csrf');
    expect(fields['offset'], 0);
    await source.page(category, page: 2, cursor: first.nextCursor);
    expect((jsonDecode(utf8.decode(http.requests.last.body!)) as Map)['offset'], 1);
    const other = VideoCatalogCategory(site: 'douyu', id: '21', parent: '1', name: 'Other');
    await expectLater(source.page(other, page: 2, cursor: first.nextCursor), throwsA(isA<StreamUnavailable>()));
    source.invalidate();
    await expectLater(source.page(category, page: 2, cursor: first.nextCursor), throwsA(isA<StreamUnavailable>()));
  });
}
