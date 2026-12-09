import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/platform/tiktok_guest.dart';

const room = '7700000000000000001';

class _Http implements LiveHttp {
  final requests = <LiveRequest>[];
  int status = 200;
  Map<String, Object?> response = {
    'status_code': 0,
    'data': [
      {
        'tab_type': 'gaming',
        'tab_name': '游戏',
        'sub_tabs': [
          {'tab_type': 'Example Game', 'tab_name': 'Example Game'},
        ],
      },
    ],
  };
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    requests.add(request);
    return LiveResponse(status: status, bytes: utf8.encode(jsonEncode(response)), url: request.url);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

Map<String, Object?> categories() => {
  'kind': 'categories',
  'groups': [
    {
      'kind': 'gaming',
      'name': '游戏',
      'items': [
        {'id': 'Example Game', 'name': 'Example Game'},
      ],
    },
  ],
};
void main() {
  test('native feed accepts bounded official metadata without copying it to room DTO', () async {
    final http = _Http()
      ..response = {
        'status_code': 0,
        'data': [
          {
            'data': {
              'status': 2,
              'id_str': room,
              'owner': {'display_id': 'creator', 'id_str': '7'},
              'title': 'Live',
            },
          },
        ],
        'extra': {'has_more': true},
        'padding': 'x' * (2 * 1024 * 1024),
      };
    final guest = WebViewTikTokGuest(
      http: http,
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'native_request',
        'location': 'https://www.tiktok.com/webcast/feed/?channel_id=87&related_live_tag=',
        'headers': {'origin': 'https://www.tiktok.com'},
      },
    );
    final feed = await guest.directory();
    expect(feed.rooms.single.roomId, 'creator');
    expect(jsonEncode(feed.rooms.single.toJson()).length, lessThan(4096));
    http.response['padding'] = 'x' * (4 * 1024 * 1024);
    await expectLater(guest.directory(), throwsA(isA<ApiChanged>()));
  });
  test('native feed fallback preserves the exact observed request and public room identities', () async {
    final http = _Http()
      ..response = {
        'status_code': 0,
        'data': [
          {
            'data': {
              'status': 2,
              'id_str': room,
              'title': 'Live',
              'user_count': 42,
              'owner': {'display_id': 'creator', 'id_str': '7700000000000000002', 'nickname': 'Creator'},
              'stream_url': {'private': 'not-persisted'},
            },
          },
        ],
        'extra': {'has_more': true},
      };
    const url = 'https://www.tiktok.com/webcast/feed/?channel_id=87&related_live_tag=&msToken=synthetic%2Fvalue';
    final guest = WebViewTikTokGuest(
      http: http,
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'native_request',
        'location': url,
        'headers': {'origin': 'https://www.tiktok.com', 'cookie': 'ttwid=synthetic'},
      },
    );
    final value = await guest.directory();
    expect(value.rooms.single.roomId, 'creator');
    expect(value.rooms.single.broadcastId, room);
    expect(value.rooms.single.link, 'https://www.tiktok.com/@creator/live');
    expect(value.hasMore, isFalse);
    expect(http.requests.single.url.toString(), url);
    expect(http.requests.single.followRedirects, isFalse);
    expect(jsonEncode(WebViewTikTokGuest.projectFeed(http.response)), isNot(contains('not-persisted')));
  });
  test('native feed fallback rejects a different category or duplicate channel before HTTP', () async {
    final http = _Http();
    var location = 'https://www.tiktok.com/webcast/feed/?channel_id=87';
    final guest = WebViewTikTokGuest(
      http: http,
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'native_request',
        'location': location,
        'headers': {'origin': 'https://www.tiktok.com'},
      },
    );
    const category = LiveArea(platform: 'tiktok', areaType: 'gaming', areaId: 'Example Game', areaName: 'Example Game');
    await expectLater(guest.directory(category: category), throwsA(isA<ApiChanged>()));
    expect(http.requests, isEmpty);
    location = 'https://www.tiktok.com/webcast/feed/?channel_id=87&channel_id=87';
    await expectLater(guest.directory(), throwsA(isA<ApiChanged>()));
    expect(http.requests, isEmpty);
  });
  test('native feed projection distinguishes an actual empty feed from missing live identities', () {
    expect(WebViewTikTokGuest.projectFeed({'status_code': 0, 'data': <Object?>[]})['rooms'], isEmpty);
    expect(
      () => WebViewTikTokGuest.projectFeed({
        'status_code': 0,
        'data': [
          {
            'data': {
              'status': 2,
              'owner': {'display_id': 'creator'},
            },
          },
        ],
      }),
      throwsA(isA<ApiChanged>()),
    );
    final value = WebViewTikTokGuest.projectFeed({
      'status_code': 0,
      'data': [
        {
          'data': {
            'status': 2,
            'id_str': room,
            'owner': {'display_id': 'creator'},
            'age_restricted': 1,
          },
        },
      ],
    });
    expect(TikTokGuestApi.directory(value, page: 1).rooms.single.danmakuData, isNull);
  });
  test('native bridge object-keyed categories preserve the real official tags', () async {
    final guest = WebViewTikTokGuest(
      http: _Http(),
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => <Object?, Object?>{
        ...categories(),
      },
    );
    expect((await guest.categories()).single.children.single.areaId, 'Example Game');
  });
  test('official SDK categories retain namespace and exact game tag without native unsigned requests', () async {
    final http = _Http();
    final drawer = {
      'status_code': 0,
      'data': [
        {
          'tab_type': 'gaming',
          'tab_name': '游戏',
          'sub_tabs': [
            {'tab_type': 'Example Game', 'tab_name': 'Game display name'},
          ],
        },
        {
          'tab_type': 'lifestyle',
          'tab_name': '生活',
          'sub_tabs': [
            {'tab_type': 'Example Game', 'tab_name': 'Lifestyle display name'},
          ],
        },
      ],
    };
    var calls = 0;
    final guest = WebViewTikTokGuest(
      http: http,
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        expect(site, 'tiktok');
        expect(page.toString(), 'https://www.tiktok.com/live/category/gaming');
        // The Node contract suite executes the real SDK call; this checks its DTO boundary.
        return WebViewTikTokGuest.projectDrawer(drawer);
      },
    );
    final groups = await guest.categories();
    expect(groups.map((group) => group.id), ['gaming', 'lifestyle']);
    expect(
      groups
          .expand((group) => group.children)
          .map((area) => (area.platform, area.areaType, area.areaId, area.shortName)),
      [('tiktok', 'gaming', 'Example Game', 'Example_Game'), ('tiktok', 'lifestyle', 'Example Game', 'Example Game')],
    );
    expect(groups.map((group) => group.children.single.areaName), ['Game display name', 'Lifestyle display name']);
    expect(calls, 1);
    expect(http.requests, isEmpty);
  });
  test('native drawer fallback consumes only the exact official signed read-only request', () async {
    final http = _Http();
    const url = 'https://webcast.us.tiktok.com/webcast/feed/drawer_tabs/?scene=2&msToken=synthetic%2Fvalue';
    final guest = WebViewTikTokGuest(
      http: http,
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'native_request',
        'location': url,
        'headers': {
          'origin': 'https://www.tiktok.com',
          'referer': 'https://www.tiktok.com/live',
          'cookie': 'ttwid=synthetic',
        },
      },
    );
    expect((await guest.categories()).single.children.single.areaId, 'Example Game');
    expect(http.requests.single.url.toString(), url);
    expect(http.requests.single.method, 'GET');
    expect(http.requests.single.followRedirects, isFalse);
  });
  test('native fallback rejects foreign paths, account material and explicit server refusal', () async {
    final http = _Http();
    var url = 'https://foreign.test/webcast/feed/drawer_tabs/?scene=2';
    var cookie = 'ttwid=synthetic';
    final guest = WebViewTikTokGuest(
      http: http,
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'native_request',
        'location': url,
        'headers': {'origin': 'https://www.tiktok.com', 'cookie': cookie},
      },
    );
    await expectLater(guest.categories(), throwsA(isA<ApiChanged>()));
    expect(http.requests, isEmpty);
    url = 'https://webcast.us.tiktok.com/webcast/feed/drawer_tabs/?scene=2';
    cookie = 'sessionid=synthetic-account';
    await expectLater(guest.categories(), throwsA(isA<ApiChanged>()));
    expect(http.requests, isEmpty);
    cookie = 'ttwid=synthetic';
    http.status = 403;
    await expectLater(guest.categories(), throwsA(isA<RiskControl>()));
    expect(http.requests, hasLength(1));
  });
  test('directory keeps current room identity, and cancellation never publishes a result', () async {
    final cancel = CancelToken();
    var calls = 0;
    final guest = WebViewTikTokGuest(
      http: _Http(),
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async {
        calls++;
        return {
          'kind': 'directory',
          'rooms': [
            {'username': 'creator', 'roomId': room, 'status': 2, 'title': 'Live'},
          ],
          'hasMore': false,
        };
      },
    );
    final page = await guest.directory(cancel: cancel);
    expect(page.rooms.single.broadcastId, room);
    cancel.cancel();
    await expectLater(guest.directory(cancel: cancel), throwsA(isA<TransportFailure>()));
    expect(calls, 1);
  });
  test('bootstrap returns a nonserialized same-room capability with the real visitor agent', () async {
    final guest = WebViewTikTokGuest(
      http: _Http(),
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async {
        expect(page.path, '/@creator/live');
        expect(script, contains(room));
        return {
          'kind': 'bootstrap',
          'location':
              'wss://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/?room_id=$room&msToken=synthetic',
          'headers': {
            'origin': 'https://www.tiktok.com',
            'referer': 'https://www.tiktok.com/@creator/live',
            'user-agent': 'Synthetic browser',
            'cookie': 'ttwid=synthetic',
          },
        };
      },
    );
    final seed = await guest.bootstrap(const TikTokDanmakuArgs(username: 'creator', liveRoomId: room));
    expect(seed.liveRoomId, room);
    expect(seed.headers['user-agent'], 'Synthetic browser');
    expect(seed.toString(), isNot(contains('msToken')));
  });
  test('drawer projection excludes lifestyle aggregate and never infers categories from feed taxonomy', () {
    final projected = WebViewTikTokGuest.projectDrawer({
      'status_code': 0,
      'data': [
        {
          'tab_type': 'lifestyle',
          'tab_name': '生活',
          'sub_tabs': [
            {'tab_type': 'lifestyle', 'tab_name': 'Aggregate'},
            {'tab_type': 'chatting', 'tab_name': '聊天'},
          ],
        },
        {
          'tab_type': 'unknown',
          'tab_name': 'Unknown',
          'sub_tabs': [
            {'tab_type': 'unsafe', 'tab_name': 'Not a category'},
          ],
        },
      ],
    });
    final groups = TikTokGuestApi.categories(projected);
    expect(groups, hasLength(1));
    expect(groups.single.children.map((item) => item.areaId), ['chatting']);
  });

  test('issue229: regional webcast*.tiktok.com hosts are allowed while spoofed hosts are refused', () async {
    for (final host in [
      'www.tiktok.com',
      'webcast.tiktok.com',
      'webcast.us.tiktok.com',
      'webcast.eu.tiktok.com',
      'webcast.sg.tiktok.com',
      'webcast.jp.tiktok.com',
      'webcast.ap.tiktok.com',
      'webcast-sg.tiktok.com',
      'webcast16-normal-c-useast2a.tiktok.com',
    ]) {
      expect(WebViewTikTokGuest.isAllowedWebcastHost(host), isTrue, reason: host);
    }
    for (final host in [
      'webcast.tiktok.com.evil.com',
      'evilwebcast.tiktok.com',
      'webcasttiktok.com',
      'webcast-.tiktok.com',
      'webcast..tiktok.com',
      'webcast.a.b.tiktok.com',
      'api.tiktok.com',
      'foreign.test',
    ]) {
      expect(WebViewTikTokGuest.isAllowedWebcastHost(host), isFalse, reason: host);
    }
    final http = _Http();
    const apacUrl = 'https://webcast.sg.tiktok.com/webcast/feed/drawer_tabs/?scene=2&msToken=synthetic';
    final guest = WebViewTikTokGuest(
      http: http,
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'native_request',
        'location': apacUrl,
        'headers': {'origin': 'https://www.tiktok.com', 'cookie': 'ttwid=synthetic'},
      },
    );
    expect((await guest.categories()).single.children.single.areaId, 'Example Game');
    expect(http.requests.single.url.toString(), apacUrl);
  });

  test('issue229: HTTP 451 and region_blocked map to RegionBlocked; HTTP 429 maps to RateLimited', () async {
    final http = _Http()..status = 451;
    final guest = WebViewTikTokGuest(
      http: http,
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'native_request',
        'location': 'https://webcast.jp.tiktok.com/webcast/feed/drawer_tabs/?scene=2',
        'headers': {'origin': 'https://www.tiktok.com', 'cookie': 'ttwid=synthetic'},
      },
    );
    await expectLater(guest.categories(), throwsA(isA<RegionBlocked>()));
    http.status = 429;
    await expectLater(guest.categories(), throwsA(isA<RateLimited>()));

    final regionGuest = WebViewTikTokGuest(
      http: _Http(),
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'region_blocked',
      },
    );
    await expectLater(regionGuest.directory(), throwsA(isA<RegionBlocked>()));
  });
}
