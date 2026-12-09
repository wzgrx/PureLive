import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

const broadcast = '7700000000000000001';

class _Guest implements TikTokGuest {
  int directories = 0;
  int drawers = 0;
  @override
  Future<List<LiveCategory>> categories({CancelToken? cancel}) async {
    drawers++;
    return [
      LiveCategory(
        id: 'gaming',
        name: '游戏',
        children: const [
          LiveArea(platform: 'tiktok', areaType: 'gaming', areaId: 'Example Game', areaName: 'Example Game'),
        ],
      ),
    ];
  }

  @override
  Future<LiveDirectoryPage> directory({int page = 1, LiveArea? category, CancelToken? cancel}) async {
    directories++;
    return TikTokGuestApi.directory({
      'kind': 'directory',
      'rooms': [
        {
          'username': 'creator',
          'roomId': broadcast,
          'status': 2,
          'nickname': 'Creator',
          'title': 'Live',
          'ownerId': '123',
          'online': '42',
          'cover': 'https://example.test/cover.jpg',
        },
      ],
      'hasMore': false,
    }, page: page);
  }

  @override
  Future<TikTokSocketSeed> bootstrap(TikTokDanmakuArgs room, {CancelToken? cancel}) => throw UnimplementedError();
}

class _Http implements LiveHttp {
  int calls = 0;
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    calls++;
    throw StateError('Not a directory HTTP operation');
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

void main() {
  test('worker defaults remain link-only, an injected app guest owns discovery', () async {
    final http = _Http();
    final worker = TikTokSite(http);
    expect((await worker.getDirectoryPage()).rooms, isEmpty);
    expect(await worker.getCategories(1, 30), isEmpty);
    expect(await worker.getRecommendRooms(page: 0), isEmpty);
    final guest = _Guest();
    final app = TikTokSite(http, guest: guest);
    final groups = await app.getCategories(1, 30);
    expect(groups.single.children.single.areaId, 'Example Game');
    final page = await app.getDirectoryPage();
    expect(page.rooms.single.roomId, 'creator');
    expect(page.rooms.single.broadcastId, broadcast);
    expect((page.rooms.single.danmakuData! as TikTokDanmakuArgs).liveRoomId, broadcast);
    expect(guest.drawers, 1);
    expect(guest.directories, 1);
    expect(http.calls, 0);
  });
  test('category tag, namespace and creator/broadcast identifiers never collapse', () {
    final groups = TikTokGuestApi.categories({
      'kind': 'categories',
      'groups': [
        {
          'kind': 'gaming',
          'name': '游戏',
          'items': [
            {'id': 'shared', 'name': 'Game'},
          ],
        },
        {
          'kind': 'lifestyle',
          'name': '生活',
          'items': [
            {'id': 'shared', 'name': 'Lifestyle'},
          ],
        },
      ],
    });
    expect(groups, hasLength(2));
    expect(groups[0].children.single.identityKey, isNot(groups[1].children.single.identityKey));
    expect(TikTokGuestApi.validTag('Example Game'), isTrue);
    for (final invalid in ['../path', 'part/name', 'query?token', 'fragment#', 'bad\nname']) {
      expect(TikTokGuestApi.validTag(invalid), isFalse);
    }
  });
  test('explicit live status and lossless public identities are mandatory', () {
    final page = TikTokGuestApi.directory({
      'kind': 'directory',
      'hasMore': true,
      'rooms': [
        {
          'username': 'Creator',
          'roomId': broadcast,
          'ownerId': '777',
          'status': 2,
          'online': '42',
          'ageRestricted': true,
        },
        {'username': 'creator', 'roomId': broadcast, 'status': 2},
        {'username': 'offline', 'roomId': broadcast, 'status': 4},
        {'username': 'bad/name', 'roomId': broadcast, 'status': 2},
      ],
    }, page: 1);
    expect(page.rooms, hasLength(1));
    expect(page.rooms.single.roomId, 'creator');
    expect(page.rooms.single.userId, '777');
    expect(page.rooms.single.onlineViewers, '42');
    expect(page.rooms.single.restriction, LiveRestriction.adult);
    expect(page.rooms.single.toJson().containsKey('danmakuData'), isFalse);
  });
  test('native capability accepts the exact SDK URI without rebuilding its signed query', () {
    const url =
        'wss://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/?room_id=$broadcast&msToken=synthetic%2Fvalue';
    final seed = TikTokSocketSeed(
      username: 'creator',
      liveRoomId: broadcast,
      location: url,
      headers: const {
        'origin': 'https://www.tiktok.com',
        'user-agent': 'Mozilla Windows synthetic agent',
        'cookie': 'ttwid=synthetic',
      },
    );
    expect(seed.socket.toString(), url);
    expect(seed.headers['user-agent'], contains('Windows'));
    final regionalSeed = TikTokSocketSeed(
      username: 'creator',
      liveRoomId: broadcast,
      location: url.replaceFirst('webcast-ws.us.tiktok.com', 'webcast16-ws-sg.tiktok.com'),
      headers: const {'origin': 'https://www.tiktok.com'},
    );
    expect(regionalSeed.socket.host, 'webcast16-ws-sg.tiktok.com');
    for (final invalid in [
      url.replaceFirst('webcast-ws.us.tiktok.com', 'foreign.test'),
      url.replaceFirst('webcast-ws.us.tiktok.com', 'www.tiktok.com'),
      url.replaceFirst('webcast-ws.us.tiktok.com', 'webcast.evil.com'),
      url.replaceFirst(broadcast, '7700000000000000002'),
      '$url&room_id=7700000000000000002',
      url.replaceFirst('wss:', 'ws:'),
    ]) {
      expect(
        () => TikTokSocketSeed(
          username: 'creator',
          liveRoomId: broadcast,
          location: invalid,
          headers: const {'origin': 'https://www.tiktok.com'},
        ),
        throwsA(isA<ApiChanged>()),
      );
    }
    expect(
      () => TikTokSocketSeed(
        username: 'creator',
        liveRoomId: broadcast,
        location: url,
        headers: const {'origin': 'https://www.tiktok.com', 'cookie': '  sessionid=synthetic-login'},
      ),
      throwsA(isA<ApiChanged>()),
    );
    expect(
      () => TikTokSocketSeed(
        username: 'creator',
        liveRoomId: broadcast,
        location: url,
        headers: const {'origin': 'https://www.tiktok.com', 'user-agent': 'bad\r\nheader'},
      ),
      throwsA(isA<ApiChanged>()),
    );
  });
}
