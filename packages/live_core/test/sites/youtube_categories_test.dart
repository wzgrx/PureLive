import 'dart:async';
import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

const channelA = 'UCaaaaaaaaaaaaaaaaaaaaaa';
const channelB = 'UCbbbbbbbbbbbbbbbbbbbbbb';
const videoA = 'videoA00001';
const videoB = 'videoB00001';
Map<String, Object?> video(String id, String channel, {bool live = true, bool upcoming = false}) => {
  'videoId': id,
  'title': {'simpleText': 'Public $id'},
  'ownerText': {
    'runs': [
      {
        'text': 'Creator',
        'navigationEndpoint': {
          'browseEndpoint': {'browseId': channel},
        },
      },
    ],
  },
  'viewCountText': {'simpleText': live ? '5 watching' : '10 views'},
  if (upcoming) 'upcomingEventData': {'startTime': '0'},
  'thumbnailOverlays': [
    {
      'thumbnailOverlayTimeStatusRenderer': {'style': live ? 'LIVE' : 'DEFAULT'},
    },
  ],
};
Map<String, Object?> grid(List<Map<String, Object?>> rows, {String? visitor, String? next, bool continuation = false}) {
  final items = <Object?>[
    for (final row in rows)
      {
        'richItemRenderer': {
          'content': {'videoRenderer': row},
        },
      },
    if (next != null)
      {
        'continuationItemRenderer': {
          'continuationEndpoint': {
            'continuationCommand': {'token': next},
          },
        },
      },
  ];
  return {
    'responseContext': {'visitorData': ?visitor},
    if (continuation)
      'onResponseReceivedActions': [
        {
          'appendContinuationItemsAction': {'continuationItems': items},
        },
      ]
    else
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'richGridRenderer': {'contents': items},
                },
              },
            },
          ],
        },
      },
  };
}

Map<String, Object?> shelf(String title, String params, Map<String, Object?> row) => {
  'richShelfRenderer': {
    'title': {'simpleText': title},
    'endpoint': {
      'browseEndpoint': {'browseId': YouTubeApi.liveDestination, 'params': params},
    },
    'contents': [
      {'videoRenderer': row},
    ],
  },
};
LiveArea area(String params) => LiveArea(
  platform: 'youtube',
  areaType: YouTubeApi.liveDestination,
  areaId: '${YouTubeApi.liveDestination}/$params',
  areaName: params,
);

class _Http implements LiveHttp {
  new(this.handle);
  final FutureOr<Map<String, Object?>> Function(Map<String, Object?>, LiveRequest) handle;
  final requests = <Map<String, Object?>>[];
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    final body = jsonDecode(utf8.decode(request.body!)) as Map<String, Object?>;
    requests.add(body);
    final result = await handle(body, request);
    return LiveResponse(status: 200, bytes: utf8.encode(jsonEncode(result)), url: request.url);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async =>
      throw UnsupportedError('no streams in category fixture');
  @override
  void close() {}
}

void main() {
  test('live categories use observed endpoints and exclude ended/upcoming and duplicate shelves', () {
    final body = jsonEncode({
      'contents': [
        shelf('Current news', 'NEWS', video(videoA, channelA)),
        shelf('Recent', 'RECENT', video(videoA, channelA, live: false)),
        shelf('Upcoming', 'UPCOMING', video(videoB, channelB, upcoming: true)),
        shelf('Duplicate', 'NEWS', video(videoA, channelA)),
        shelf('Gaming', 'GAMES', video(videoB, channelB)),
      ],
    });
    final areas = YouTubeApi.liveAreas(body);
    expect(areas.map((a) => a.areaName), ['Current news', 'Gaming']);
    expect(YouTubeApi.areaEndpoint(areas.first), (browseId: YouTubeApi.liveDestination, params: 'NEWS'));
  });
  test('category pages retain their own anonymous visitor context and independent continuations', () async {
    final http = _Http((body, request) {
      expect(request.site, 'youtube');
      expect(request.headers['cookie'], 'SOCS=CAI');
      if (body['params'] == 'NEWS') return grid([video(videoA, channelA)], visitor: 'SYNTHETIC_NEWS', next: 'NEWS_P2');
      if (body['params'] == 'GAMES') {
        return grid([video(videoB, channelB)], visitor: 'SYNTHETIC_GAMES', next: 'GAMES_P2');
      }
      final token = body['continuation'];
      final client = (body['context']! as Map)['client']! as Map;
      if (token == 'NEWS_P2') {
        expect(client['visitorData'], 'SYNTHETIC_NEWS');
        return grid([video(videoB, channelB)], continuation: true);
      }
      expect(token, 'GAMES_P2');
      expect(client['visitorData'], 'SYNTHETIC_GAMES');
      return grid([video(videoA, channelA)], continuation: true);
    });
    final site = YouTubeSite(http);
    expect((await site.getDirectoryPage(category: area('NEWS'))).hasMore, isTrue);
    expect((await site.getDirectoryPage(category: area('GAMES'))).hasMore, isTrue);
    final news = await site.getDirectoryPage(category: area('NEWS'), page: 2);
    final games = await site.getDirectoryPage(category: area('GAMES'), page: 2);
    expect(news.rooms.single.roomId, channelB);
    expect(games.rooms.single.roomId, channelA);
    expect(news.hasMore, isFalse);
    expect(games.hasMore, isFalse);
  });
  test('an empty recognized final page ends cleanly; context-only shape does not masquerade as empty', () async {
    final http = _Http(
      (body, _) => body.containsKey('continuation')
          ? grid([], continuation: true)
          : grid([video(videoA, channelA)], visitor: 'SYNTHETIC', next: 'NEXT'),
    );
    final site = YouTubeSite(http);
    await site.getDirectoryPage(category: area('NEWS'));
    final last = await site.getDirectoryPage(category: area('NEWS'), page: 2);
    expect(last.rooms, isEmpty);
    expect(last.hasMore, isFalse);
    expect(
      () => YouTubeApi.listing(jsonEncode({'responseContext': <String, Object?>{}}), search: false, category: true),
      throwsA(isA<ApiChanged>()),
    );
  });
  test('stale first pages cannot overwrite a newer refresh and its cursor', () async {
    final old = Completer<Map<String, Object?>>();
    var calls = 0;
    final http = _Http((body, _) {
      if (++calls == 1) return old.future;
      return grid([video(videoB, channelB)], visitor: 'SYNTHETIC_NEW', next: 'NEW_CURSOR');
    });
    final site = YouTubeSite(http);
    final first = site.getDirectoryPage(category: area('NEWS'));
    await Future<void>.delayed(Duration.zero);
    final second = await site.getDirectoryPage(category: area('NEWS'));
    expect(second.rooms.single.roomId, channelB);
    final rejecting = expectLater(
      first,
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
    );
    old.complete(grid([video(videoA, channelA)], visitor: 'SYNTHETIC_OLD', next: 'OLD_CURSOR'));
    await rejecting;
    await site.getDirectoryPage(category: area('NEWS'), page: 2);
    expect(http.requests.last['continuation'], 'NEW_CURSOR');
  });
  test('a cancelled page never populates its continuation state', () async {
    final gate = Completer<Map<String, Object?>>();
    final http = _Http((_, _) => gate.future);
    final site = YouTubeSite(http);
    final cancel = CancelToken();
    final first = site.getDirectoryPage(category: area('NEWS'), cancel: cancel);
    await Future<void>.delayed(Duration.zero);
    cancel.cancel();
    final rejecting = expectLater(first, throwsA(isA<TransportFailure>()));
    gate.complete(grid([video(videoA, channelA)], next: 'UNUSED'));
    await rejecting;
    expect((await site.getDirectoryPage(category: area('NEWS'), page: 2)).rooms, isEmpty);
    expect(http.requests, hasLength(1));
  });
  test('category catalog coalesces/caches and invalid endpoints never cause a request', () async {
    final http = _Http(
      (_, _) => {
        'contents': [shelf('News', 'NEWS', video(videoA, channelA))],
      },
    );
    final site = YouTubeSite(http);
    final result = await Future.wait([site.getCategories(1, 30), site.getCategories(1, 30)]);
    expect(result.first.single.children.single.areaName, 'News');
    expect(http.requests, hasLength(1));
    await site.getCategories(1, 30);
    expect(http.requests, hasLength(1));
    await expectLater(
      site.getDirectoryPage(
        category: const LiveArea(platform: 'youtube', areaType: 'https://evil.invalid', areaId: 'x'),
      ),
      throwsArgumentError,
    );
    expect(http.requests, hasLength(1));
  });
}
