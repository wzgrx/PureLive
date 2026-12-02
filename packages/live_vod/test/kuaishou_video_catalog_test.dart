import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

class _Http implements LiveHttp {
  new(this.answer);
  final Map<String, Object?> Function(Map<String, dynamic> payload) answer;
  final calls = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    calls.add(request);
    return LiveResponse(
      status: 200,
      bytes: utf8.encode(jsonEncode(answer(jsonDecode(utf8.decode(request.body!)) as Map<String, dynamic>))),
      url: request.url,
    );
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

const selected = PublicWebVideo(site: 'kuaishou', id: 'publicVideo12345', title: 'Title');
void main() {
  test('Photo union feed preserves its server cursor and explicit video identity', () async {
    final http = _Http(
      (payload) => {
        'data': {
          'brilliantTypeData': {
            'result': 1,
            'pcursor': 'next-page',
            'feeds': [
              {
                'type': 1,
                'author': {'id': 'creator', 'name': 'Author'},
                'photo': {
                  '__typename': 'PhotoEntity',
                  'id': selected.id,
                  'caption': selected.title,
                  'coverUrl': '//example.test/cover.jpg',
                },
              },
              {
                'type': 1,
                'photo': {'__typename': 'recoPhotoEntity', 'id': 'second', 'caption': 'Second'},
              },
              {
                'type': 2,
                'photo': {'__typename': 'PhotoEntity', 'id': 'ad', 'caption': 'Advertisement'},
              },
            ],
          },
        },
      },
    );
    final source = KuaishouVideoCatalog(http);
    const category = VideoCatalogCategory(site: 'kuaishou', id: '00', name: '推荐');
    final first = await source.page(category);
    expect(first.items.map((v) => v.id), [selected.id, 'second']);
    expect(first.items.first.video, isA<PublicWebVideo>());
    expect((first.items.first.video as PublicWebVideo).authorId, 'creator');
    expect(first.nextCursor, 'next-page');
    await source.page(category, page: 2, cursor: first.nextCursor);
    final variables = (jsonDecode(utf8.decode(http.calls.last.body!)) as Map)['variables'] as Map;
    expect(variables['pcursor'], 'next-page');
    expect(http.calls.every((r) => !r.headers.keys.any((k) => k.toLowerCase() == 'cookie')), isTrue);
    expect(await source.page(category, page: 3, cursor: 'no_more').then((p) => p.items), isEmpty);
    expect(http.calls, hasLength(2));
  });
  test('selected detail uses the official SDK operation and requires matching concrete photo', () async {
    var calls = 0;
    final source = KuaishouVideoCatalog(
      _Http((_) => throw StateError('No direct detail retry')),
      guest: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        expect(site, 'kuaishou');
        expect(page.path, '/brilliant');
        expect(script, contains('visionVideoDetail'));
        expect(script, contains(selected.id));
        return jsonEncode({
          'data': {
            'visionVideoDetail': {
              'status': 1,
              'photo': {
                'id': selected.id,
                'caption': selected.title,
                'duration': 90000,
                'photoUrl': 'https://example.test/video.mp4',
              },
            },
          },
        });
      },
    );
    final parts = await source.detail(selected);
    expect(calls, 1);
    expect(parts.single.id, '${selected.id}:1');
    expect(parts.single.duration, const Duration(seconds: 90));
    expect(parts.single.qualities.single.playable, isTrue);
    expect(parts.single.qualities.single.format, StreamFormat.other);
    expect(
      () => KuaishouVideoCatalog.parseDetail({
        'visionVideoDetail': {
          'status': 1,
          'photo': {'id': 'different', 'photoUrl': 'https://example.test/video.mp4'},
        },
      }, selected),
      throwsA(isA<ApiChanged>()),
    );
  });
  test('HTTP 200 SDK envelope is a verification failure, not an empty video or a media URL', () async {
    final source = KuaishouVideoCatalog(
      _Http(
        (_) => {
          'data': {'result': 1, 'jsSdkUrl': 'https://example.test/sdk.js', 'url': 'https://example.test/challenge'},
        },
      ),
    );
    await expectLater(source.detail(selected), throwsA(isA<RiskControl>()));
    await expectLater(source.categories(), throwsA(isA<RiskControl>()));
    expect(
      () => KuaishouVideoCatalog.parseDetail({
        'visionVideoDetail': {
          'status': 1,
          'photo': {'id': selected.id, 'photoUrl': 'file:///private-file'},
        },
      }, selected),
      throwsA(isA<StreamUnavailable>()),
    );
  });
  test('refused anonymous configuration uses one official isolated SDK fallback', () async {
    var guests = 0;
    final http = _Http(
      (_) => {
        'data': {'jsSdkUrl': 'https://example.test/sdk.js'},
      },
    );
    final source = KuaishouVideoCatalog(
      http,
      guest: ({required site, required page, required capture, required script, cancel}) async {
        guests++;
        expect(script, contains('brilliantConfigQuery'));
        return jsonEncode({
          'data': {
            'brilliantConfig': {
              'channels': [
                {'id': '00', 'name': 'Recommended'},
              ],
            },
          },
        });
      },
    );
    expect((await source.categories()).single.id, '00');
    expect(guests, 1);
    expect(http.calls, hasLength(1));
  });
}
