import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/youtube.dart';
import 'package:test/test.dart';

const _channel = 'UCAAAAAAAAAAAAAAAAAAAAAA';
const _selected = PublicWebVideo(site: 'youtube', id: 'AAAAAAAAAAA', title: 'Selected');
Map<String, Object?> _card(String id, {String duration = '0:45', bool live = false}) => {
  'videoId': id,
  'title': {'simpleText': 'Ordinary $id'},
  'bylineText': {
    'runs': [
      {
        'text': 'Author',
        'navigationEndpoint': {
          'browseEndpoint': {'browseId': _channel},
        },
      },
    ],
  },
  'lengthText': {'simpleText': duration},
  'thumbnail': {
    'thumbnails': [
      {'url': 'https://i.ytimg.com/vi/$id/hqdefault.jpg', 'width': 480},
    ],
  },
  'navigationEndpoint': {
    'watchEndpoint': {'videoId': id},
  },
  if (live)
    'thumbnailOverlays': [
      {
        'thumbnailOverlayTimeStatusRenderer': {'style': 'LIVE'},
      },
    ],
};
String _id(int n) => n.toString().padLeft(11, 'A');
String _catalog() =>
    '<script>var ytInitialData = ${jsonEncode({
      'contents': {
        'sectionListRenderer': {
          'contents': [
            {
              'horizontalCardListRenderer': {
                'header': {
                  'richListHeaderRenderer': {
                    'title': {'simpleText': 'Trending videos'},
                    'endpoint': {
                      'commandMetadata': {
                        'webCommandMetadata': {'url': '/gaming/trending'},
                      },
                    },
                  },
                },
                'cards': [
                  for (var i = 0; i < 21; i++) {'videoCardRenderer': _card(_id(i))},
                  {'videoCardRenderer': _card('LLLLLLLLLLL', live: true)},
                ],
              },
            },
            {
              'reelShelfRenderer': {
                'title': {'simpleText': 'Game topic'},
                'items': [
                  {
                    'shortsLockupViewModel': {
                      'entityId': 'not-a-video-identity',
                      'onTap': {
                        'innertubeCommand': {
                          'reelWatchEndpoint': {'videoId': 'SSSSSSSSSSS'},
                        },
                      },
                      'overlayMetadata': {
                        'primaryText': {'content': 'Actual Short'},
                      },
                      'thumbnailViewModel': {
                        'thumbnailViewModel': {
                          'image': {
                            'sources': [
                              {'url': 'https://i.ytimg.com/vi/SSSSSSSSSSS/hqdefault.jpg', 'width': 405},
                            ],
                          },
                        },
                      },
                    },
                  },
                ],
              },
            },
          ],
        },
      },
    })};</script>';
Map<String, Object?> _player({String status = 'OK', String id = 'AAAAAAAAAAA', bool clear = false}) => {
  'playabilityStatus': {'status': status},
  'videoDetails': {'videoId': id, 'title': 'Selected current title', 'channelId': _channel, 'lengthSeconds': '45'},
  'streamingData': {
    'formats': [
      if (clear)
        {
          'itag': 18,
          'height': 360,
          'qualityLabel': '360p',
          'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
          'url': 'https://r1.googlevideo.com/videoplayback?id=synthetic&sig=synthetic-private-value',
        },
    ],
  },
};
String _watch(Map<String, Object?> player) => '<script>var ytInitialPlayerResponse = ${jsonEncode(player)};</script>';

final class _Http implements LiveHttp {
  new(this.reply);
  final Future<LiveResponse> Function(LiveRequest) reply;
  final requests = <LiveRequest>[];
  final mediaRequests = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest request) {
    requests.add(request);
    return reply(request);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async {
    mediaRequests.add(request);
    return LiveStreamedResponse(
      status: 206,
      url: request.url,
      body: Stream.value([0, 0, 0, 24, 102, 116, 121, 112, 109, 112, 52, 50, ...List.filled(1012, 0)]),
    );
  }

  @override
  void close() {}
}

LiveResponse _response(LiveRequest request, String text) =>
    LiveResponse(status: 200, bytes: utf8.encode(text), url: request.url);

void main() {
  test('Gaming shelves retain ordinary short-duration videos and genuine Shorts separately', () {
    final categories = YouTubeVideoCatalog.parseCategories(_catalog());
    expect(categories.map((row) => row.name), ['Trending videos', 'Shorts · Game topic']);
    final ordinary = YouTubeVideoCatalog.parseItems(_catalog(), categories.first);
    expect(ordinary, hasLength(21));
    expect(ordinary.first.duration, const Duration(seconds: 45));
    expect((ordinary.first.video as PublicWebVideo).pageSource, 'videos');
    expect(ordinary.any((row) => row.id == 'LLLLLLLLLLL'), isFalse);
    final shorts = YouTubeVideoCatalog.parseItems(_catalog(), categories.last).single;
    expect(shorts.id, 'SSSSSSSSSSS');
    expect((shorts.video as PublicWebVideo).pageSource, 'shorts');
    expect(shorts.duration, Duration.zero, reason: 'classification is a real reel renderer, not inferred duration');
  });
  test('website snapshots page only their real bounded items and bind continuation to shelf', () async {
    final http = _Http((r) async => _response(r, _catalog()));
    final source = YouTubeVideoCatalog(http);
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
    expect(http.requests, hasLength(1));
    expect(http.requests.single.url.path, '/gaming');
  });
  test('known watch-page restrictions terminate before another client or media request', () async {
    for (final code in ['LOGIN_REQUIRED', 'AGE_CHECK_REQUIRED', 'CONTENT_CHECK_REQUIRED', 'UNPLAYABLE']) {
      final http = _Http((r) async => _response(r, _watch(_player(status: code))));
      await expectLater(YouTubeVideoCatalog(http).detail(_selected), throwsA(isA<SiteError>()));
      expect(http.requests, hasLength(1), reason: code);
      expect(http.mediaRequests, isEmpty);
    }
  });
  test('selected identity must match before asking Android for a clear format', () async {
    final http = _Http((r) async => _response(r, _watch(_player(id: 'BBBBBBBBBBB'))));
    await expectLater(YouTubeVideoCatalog(http).detail(_selected), throwsA(isA<ApiChanged>()));
    expect(http.requests, hasLength(1));
    expect(http.mediaRequests, isEmpty);
  });
  test('fresh clear muxed format is identity-bound and byte-verified before playback', () async {
    final http = _Http(
      (r) async => _response(r, r.method == 'POST' ? jsonEncode(_player(clear: true)) : _watch(_player())),
    );
    final part = (await YouTubeVideoCatalog(http).detail(_selected)).single;
    expect(part.id, 'AAAAAAAAAAA:1');
    expect(part.qualities.single.label, '360p');
    expect(part.qualities.single.codec, 'avc');
    expect(http.requests.map((r) => r.method), ['GET', 'POST']);
    final post = http.requests.last;
    expect((jsonDecode(utf8.decode(post.body!)) as Map)['videoId'], _selected.id);
    expect(post.site, 'youtube');
    expect(http.mediaRequests.single.followRedirects, isFalse);
    expect(http.mediaRequests.single.headers['range'], 'bytes=0-1023');
    expect(http.mediaRequests.single.url.queryParameters['sig'], 'synthetic-private-value');
    expect(part.qualities.single.headers.keys, isNot(contains('cookie')));
  });
  test('no clear audio+video format leaves an explicit failure instead of an empty playable list', () async {
    final http = _Http((r) async => _response(r, r.method == 'POST' ? jsonEncode(_player()) : _watch(_player())));
    await expectLater(YouTubeVideoCatalog(http).detail(_selected), throwsA(isA<StreamUnavailable>()));
    expect(http.mediaRequests, isEmpty);
  });
  test('cancellation after page receipt prevents follow-up player work', () async {
    final cancel = CancelToken();
    final http = _Http((r) async {
      cancel.cancel();
      return _response(r, _watch(_player()));
    });
    await expectLater(
      YouTubeVideoCatalog(http).detail(_selected, cancel: cancel),
      throwsA(isA<TransportFailure>().having((e) => e.reason, 'reason', TransportReason.cancelled)),
    );
    expect(http.requests, hasLength(1));
  });
  test('transport errors do not expose a player key or signed URL', () async {
    final http = _Http(
      (_) async => throw const TransportFailure('youtube', TransportReason.connect, 'synthetic-private-value'),
    );
    try {
      await YouTubeVideoCatalog(http).detail(_selected);
      fail('expected a safe failure');
    } on TransportFailure catch (error) {
      expect(error.toString(), isNot(contains('synthetic-private-value')));
    }
  });
  test('media boundary rejects credentials, foreign hosts, arbitrary paths and ports', () {
    expect(
      YouTubeVideoCatalog.mediaAllowed(Uri.parse('https://r1.googlevideo.com/videoplayback?id=synthetic')),
      isTrue,
    );
    for (final value in [
      'http://r1.googlevideo.com/videoplayback',
      'https://r1.googlevideo.com:8443/videoplayback',
      'https://user@r1.googlevideo.com/videoplayback',
      'https://evilgooglevideo.com/videoplayback',
      'https://r1.googlevideo.com/login',
      'https://r1.googlevideo.com/videoplayback#fragment',
    ]) {
      expect(YouTubeVideoCatalog.mediaAllowed(Uri.parse(value)), isFalse, reason: value);
    }
  });
}
