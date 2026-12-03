import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

Map<String, Object> shot({List<int> index = const [0, 10, 30, 60, 90, 120]}) => {
  'img_x_len': 2,
  'img_y_len': 2,
  'img_x_size': 160,
  'img_y_size': 90,
  'image': ['//i0.hdslb.com/bfs/videoshot/sheet0.jpg', 'https://i0.hdslb.com/bfs/videoshot/sheet1.jpg'],
  'index': [0, ...index],
};
String envelope(Object? data) => jsonEncode({'code': 0, 'data': data});

void main() {
  test('uses actual nonuniform clock and sheet boundaries without inventing intermediate frames', () {
    final board = VodParse.storyboard(envelope(shot()))!;
    final first = board.frameAt(Duration.zero)!;
    expect((first.column, first.row, first.width, first.height), (0, 0, 160, 90));
    final middle = board.frameAt(const Duration(seconds: 59))!;
    expect(middle.position, const Duration(seconds: 30));
    expect((middle.column, middle.row), (0, 1));
    final next = board.frameAt(const Duration(seconds: 91))!;
    expect(next.image, endsWith('sheet1.jpg'));
    expect((next.column, next.row), (0, 0));
    expect(board.frameAt(const Duration(hours: 1))!.position, const Duration(seconds: 120));
    expect(board.frameAt(const Duration(seconds: -1)), isNull);
    expect(first.image, startsWith('https://'));
    expect(VodParse.storyboard(envelope({...shot(), 'img_x_size': 160.0}))!.width, 160);
  });

  test('actual Bili wire sentinel is not a tile and ties preserve exact offered frame ordinals', () {
    final value = {
      ...shot(),
      'img_x_len': 10,
      'img_y_len': 10,
      'index': [0, 0, 16, 33, 50, 66, 83, 100, 116, 133],
    };
    final board = VodParse.storyboard(envelope(value))!;
    expect(board.positions, hasLength(9));
    expect(board.frameAt(Duration.zero)!.column, 0);
    expect(board.frameAt(const Duration(seconds: 16))!.column, 1);
    expect(board.frameAt(const Duration(seconds: 33))!.column, 2);
    expect(board.frameAt(const Duration(seconds: 132))!.column, 7);
    expect(board.frameAt(const Duration(seconds: 133))!.column, 8);
    final tied = VodParse.storyboard(
      envelope({
        ...shot(),
        'index': [0, 0, 0, 5, 5, 10],
      }),
    )!;
    expect(tied.frameAt(Duration.zero)!.column, 1);
    expect((tied.frameAt(const Duration(seconds: 5))!.column, tied.frameAt(const Duration(seconds: 5))!.row), (1, 1));
    expect(tied.positions, hasLength(5));
  });

  test('missing official snapshots remain unavailable, including targets before the first timestamp', () {
    expect(VodParse.storyboard(envelope({'image': <String>[], 'index': <int>[]})), isNull);
    expect(VodParse.storyboard(envelope(null)), isNull);
    final board = VodParse.storyboard(envelope(shot(index: [5, 10])))!;
    expect(board.frameAt(Duration.zero), isNull);
    expect(board.frameAt(const Duration(seconds: 5))!.position, const Duration(seconds: 5));
  });

  test('rejects malformed or excessive geometry and timestamps', () {
    final changed = <Map<String, Object>>[
      {...shot(), 'img_x_len': 0},
      {...shot(), 'img_y_size': 0},
      {...shot(), 'img_x_size': 1000000},
      {...shot(), 'img_x_len': 50, 'img_y_len': 50, 'img_x_size': 1000, 'img_y_size': 1000},
      {...shot(), 'img_x_size': '160'},
      {
        ...shot(),
        'index': [-1, 10],
      },
      {
        ...shot(),
        'index': [10, 0],
      },
      {
        ...shot(),
        'index': [0, 0, 10, 9],
      },
      {
        ...shot(),
        'index': [0, 0x7fffffffffffffff],
      },
      {
        ...shot(),
        'index': [0, 1.5],
      },
      {
        ...shot(),
        'image': ['https://i0.hdslb.com/a.jpg'],
        'index': [0, 0, 10, 20, 30, 40],
      },
      {
        ...shot(),
        'image': ['file:///tmp/frame.png'],
      },
      {
        ...shot(),
        'image': ['https://user:pass@example.invalid/frame.jpg'],
      },
      {...shot(), 'index': List.generate(20002, (i) => i)},
    ];
    for (final value in changed) {
      expect(() => VodParse.storyboard(envelope(value)), throwsA(isA<ApiChanged>()), reason: '$value');
    }
  });

  test('metadata and public headers stay immutable and credentials cannot become image request context', () {
    final positions = [Duration.zero];
    final images = ['https://i0.hdslb.com/a.jpg'];
    final headers = {'referer': 'https://www.bilibili.com/'};
    final board = VodStoryboard(
      positions: positions,
      images: images,
      columns: 1,
      rows: 1,
      width: 160,
      height: 90,
      headers: headers,
    );
    positions.clear();
    images.clear();
    headers.clear();
    expect(board.frameAt(Duration.zero)!.headers, {'referer': 'https://www.bilibili.com/'});
    expect(board.positions.clear, throwsUnsupportedError);
    expect(board.images.clear, throwsUnsupportedError);
    expect(board.headers.clear, throwsUnsupportedError);
    expect(
      () => VodParse.storyboard(envelope(shot()), imageHeaders: {'cookie': 'fixture'}),
      throwsA(isA<ApiChanged>()),
    );
  });

  test('HTTP refusal and account restrictions do not become a successful empty storyboard', () {
    expect(() => VodParse.storyboard('{"code":-352}'), throwsA(isA<RiskControl>()));
    expect(() => VodParse.storyboard('{"code":-101}'), throwsA(isA<NeedsLogin>()));
    expect(() => VodParse.storyboard(envelope(shot()), status: 412), throwsA(isA<RateLimited>()));
    expect(() => VodParse.storyboard(envelope({'image': 'not a list', 'index': <int>[]})), throwsA(isA<ApiChanged>()));
  });

  test('optional Bili source requests exact part identity with cancellation and public-only image headers', () async {
    final http = _Http();
    final source = BilibiliReplayApi(BilibiliVodClient(http));
    expect(source, isA<BilibiliStoryboardSource>());
    final cancel = CancelToken();
    final board = (await source.storyboard('BV1234567890', 7, cancel: cancel))!;
    final request = http.requests.singleWhere((r) => r.url.path == '/x/player/videoshot');
    expect(request.url.queryParameters, {'bvid': 'BV1234567890', 'cid': '7', 'index': '1'});
    expect(request.site, SiteIds.bilibili);
    expect(request.cancel, same(cancel));
    expect(request.headers['referer'], 'https://www.bilibili.com/video/BV1234567890/');
    expect(request.headers.containsKey('cookie'), isFalse);
    expect(http.requests.where((r) => r.url.path == '/x/frontend/finger/spi'), isEmpty);
    expect(board.headers.keys, unorderedEquals(['user-agent', 'referer']));
    expect(board.headers.containsKey('cookie'), isFalse);
    expect(board.headers.containsKey('authorization'), isFalse);
  });

  test('invalid identities fail before any HTTP or visitor-cookie request', () async {
    final http = _Http();
    final api = BilibiliUgcApi(BilibiliVodClient(http));
    await expectLater(api.storyboard(bvid: 'wrong', cid: 7), throwsFormatException);
    await expectLater(api.storyboard(bvid: 'BV1234567890', cid: 0), throwsFormatException);
    expect(http.requests, isEmpty);
  });
}

final class _Http implements LiveHttp {
  final requests = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    requests.add(request);
    final data = request.url.path.endsWith('/spi') ? {'b_3': 'fixture', 'b_4': 'fixture4'} : shot();
    return LiveResponse(url: request.url, status: 200, bytes: utf8.encode(envelope(data)));
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}
