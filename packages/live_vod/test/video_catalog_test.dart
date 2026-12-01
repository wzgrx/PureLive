import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

class _Http implements LiveHttp {
  new(this.body);
  final String body;
  final requests = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest r) async {
    requests.add(r);
    return LiveResponse(status: 200, bytes: utf8.encode(body), url: r.url);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest r) => throw UnimplementedError();
  @override
  void close() {}
}

String huya(Map<String, Object?> data) => '<script>window.HNF_GLOBAL_INIT = ${jsonEncode(data)};</script>';
void main() {
  test('Bilibili current KV order excludes PGC and duplicate ids, with a finite ranking', () async {
    final categories = BilibiliVideoCatalog.parseCategories(
      jsonEncode({
        'code': 0,
        'data': {
          'data': {
            'channel_list.popular_page_sort': jsonEncode(['game', 'anime', 'tv', 'duplicate']),
            'channel_list.game': jsonEncode({'tid': 1008, 'name': '游戏'}),
            'channel_list.anime': jsonEncode({'tid': 1005, 'name': '动画'}),
            'channel_list.tv': jsonEncode({'tid': 15, 'name': '电视剧', 'seasonType': 5}),
            'channel_list.duplicate': jsonEncode({'tid': 1008, 'name': '重复'}),
          },
        },
      }),
    );
    expect(categories.map((c) => c.id), ['popular', '1008', '1005']);
    final http = _Http('{}');
    final page = await BilibiliVideoCatalog(http).page(categories[1], page: 2);
    expect(page.items, isEmpty);
    expect(page.hasMore, isFalse);
    expect(http.requests, isEmpty, reason: 'a finite ranking has no fabricated server page 2');
  });
  test('Huya direct rows use category total/20 with the official 500-page cap', () {
    String response(int total) => huya({
      'videoData': {
        'total': total,
        'respHeader': {'code': 0},
        'videoDataList': {
          'value': [
            {
              'vid': 123,
              'videoTitle': 'A &amp; B',
              'duration': '52:27',
              'userInfo': {'uid': 456, 'userNick': 'Author'},
              'covers': {'cover320': '//example.test/cover.jpg'},
            },
          ],
        },
      },
    });
    final first = HuyaVideoCatalog.parsePage(response(21), page: 1);
    expect(first.items.single.id, '123');
    expect(first.items.single.title, 'A & B');
    expect(first.items.single.duration, const Duration(minutes: 52, seconds: 27));
    expect((first.items.single.video as HuyaArchiveVideo).authorId, '456');
    expect(first.hasMore, isTrue);
    expect(HuyaVideoCatalog.parsePage(response(21), page: 2).hasMore, isFalse);
    expect(HuyaVideoCatalog.parsePage(response(1742006), page: 499).hasMore, isTrue);
    expect(HuyaVideoCatalog.parsePage(response(1742006), page: 500).hasMore, isFalse);
  });
  test('Huya catalog retains set namespace and rejects executable replacements', () {
    final source = huya({
      'channelList': [
        {
          'setId': 4,
          'channelItemList': {
            'value': [
              {'id': 'cs:go', 'name': 'CS2'},
            ],
          },
        },
        {
          'setId': 7,
          'channelItemList': {
            'value': [
              {'id': 'cs:go', 'name': 'CS2 other'},
            ],
          },
        },
      ],
    });
    expect(HuyaVideoCatalog.parseCategories(source).map((c) => c.key), ['huya:4:cs:go', 'huya:7:cs:go']);
    final known = source.replaceFirst('"channelList":', '"_proto":function(){this.id="";},"channelList":');
    expect(HuyaVideoCatalog.parseCategories(known), hasLength(2));
    for (final injected in [
      source.replaceFirst('"channelList":', '"channelList":(()=>{throw 1})(),"extra":'),
      '<script>window.HNF_GLOBAL_INIT = getData();</script>',
      source.replaceFirst('"channelList":', '"channelList":fetch("https://example.test/"),"extra":'),
    ]) {
      expect(() => HuyaVideoCatalog.parseCategories(injected), throwsA(isA<ApiChanged>()));
    }
  });
  test('Douyu linked root categories are exact official tag targets', () {
    final categories = DouyuVideoCatalog.parseCategories('''
      <a href="/video/videotag/list?tagId=21">知识</a>
      <a href="/video/videotag/list?tagId=21">duplicate</a>
      <a href="https://example.test/video/videotag/list?tagId=4">foreign</a>
      <a href="/video/videotag/list?tagId=4&amp;filterTagId=99">nested</a>
      <a href="/video/videotag/list?tagId=4">游戏</a>
    ''');
    expect(categories.map((c) => c.id), ['21', '4']);
  });
  test('Douyu chooses hashVid, never numeric vid or an author name as id', () async {
    final body = jsonEncode({
      'error': 0,
      'data': jsonEncode({
        'pageCount': 2,
        'videoList': [
          {
            'vid': 1234,
            'hashVid': 'AbCdEf0123456789',
            'title': 'Ordinary',
            'author': 'Someone',
            'video_duration': '01:30',
          },
          {'vid': 9876, 'title': 'No hash'},
        ],
      }),
    });
    final http = _Http(body);
    const category = VideoCatalogCategory(site: 'douyu', id: '21', name: '知识');
    final result = await DouyuVideoCatalog(http).page(category, page: 2);
    final v = result.items.single.video as DouyuVodVideo;
    expect(v.id, 'AbCdEf0123456789');
    expect(v.authorId, isEmpty);
    expect(v.authorName, 'Someone');
    expect(v.replay, isFalse);
    expect(v.duration, const Duration(seconds: 90));
    expect(result.hasMore, isFalse);
    final request = http.requests.single;
    expect(request.url.queryParameters, containsPair('isHideReplay', '1'));
    expect(request.url.queryParameters, containsPair('page', '2'));
    expect(request.headers.keys.map((k) => k.toLowerCase()), isNot(contains('cookie')));
  });
  test('Huya MP4-only definitions are byte streams; HLS is preferred for the same quality', () {
    String body(List<Object?> values) => jsonEncode({
      'status': 200,
      'data': {
        'moment': {
          'videoInfo': {'definitions': values},
        },
      },
    });
    final mp4 = {
      'definition': 'yuanhua',
      'defName': '原画',
      'height': 1080,
      'url': 'https://example.test/video.mp4?definition=yuanhua',
    };
    final only = HuyaArchiveApi.parseQualities(body([mp4]));
    expect(only.single.format, StreamFormat.other);
    expect(only.single.playable, isTrue);
    final mixed = HuyaArchiveApi.parseQualities(
      body([
        {...mp4, 'm3u8': 'https://example.test/video.m3u8?definition=yuanhua'},
      ]),
    );
    expect(mixed, hasLength(1));
    expect(mixed.single.format, StreamFormat.hls);
  });
  test('missing server paging metadata is an error instead of an endless next page', () {
    expect(
      () => DouyuVideoCatalog.parsePage('{"error":0,"data":{"videoList":[]}}', page: 1),
      throwsA(isA<ApiChanged>()),
    );
    expect(
      () => HuyaVideoCatalog.parsePage(
        huya({
          'videoData': {
            'videoDataList': {'value': <Object?>[]},
          },
        }),
        page: 1,
      ),
      throwsA(isA<ApiChanged>()),
    );
  });
}
