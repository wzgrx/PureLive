// The pure-HTTP room API: local identity and signed activation, the exact
// sorted query `current_room_info` is signed over, and the snake-case answer.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

final _now = DateTime.fromMillisecondsSinceEpoch(1790000000000);

String _body(Object data) => jsonEncode({'code': 0, 'success': true, 'msg': '成功', 'data': data});

const _roomId = '570565765145275512';
const _uid = '6b0ebab10000000005039c04';

Map<String, Object?> _roomInfo({bool streams = false}) => {
  'room_info': {
    'room_id': _roomId,
    'room_title': '温柔稳定的国一小乔 单排只玩小乔上百星！',
    'status': 2,
    'monetize_type': 0,
    'join_limit_types': [0],
    'display_viewer_count': '2.5万',
    'pull_config': jsonEncode({
      'streams': [
        if (streams)
          {
            'master_url': 'http://live-source-play.xhscdn.com/live/${_roomId}_hcv5401.flv',
            'quality_type': 'HCV5401',
            'quality_type_name': '1080P 高帧率',
            'codec_v2': 'EF5',
          },
        if (streams)
          {
            'master_url': 'http://live-source-play.xhscdn.com/live/$_roomId.flv',
            'quality_type': 'FLV',
            'quality_type_name': '原画',
            'codec_v2': 'EF4',
          },
      ],
    }),
  },
  'host_info': {'nick_name': '阿泽', 'user_id': '61b82f85000000001000d66d'},
};

final class _QueueHttp implements LiveHttp {
  new(this.answers, {this.headers = const []});

  final List<({int status, String body})> answers;
  final List<Map<String, List<String>>> headers;
  final List<LiveRequest> requests = [];

  @override
  Future<LiveResponse> send(LiveRequest request) async {
    if (request.url.host == 'as.xiaohongshu.com') {
      return LiveResponse(status: 200, bytes: utf8.encode("function getdss(){ return '123456' }"), url: request.url);
    }
    requests.add(request);
    final index = requests.length - 1;
    final answer = answers.removeAt(0);
    return LiveResponse(
      status: answer.status,
      bytes: utf8.encode(answer.body),
      url: request.url,
      headers: index < headers.length ? headers[index] : const {},
    );
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async => throw UnimplementedError();

  @override
  void close() {}
}

void main() {
  test('anonymous a1 is 52 characters and webId is its MD5', () {
    final anonymous = xiaohongshuAnonymous(random: Random(7), now: _now);
    expect(anonymous.a1, hasLength(52));
    expect(anonymous.webId, md5.convert(utf8.encode(anonymous.a1)).toString());
    expect(
      anonymous.deviceId,
      matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
    );
    expect(anonymous.cookies['xsecappid'], 'xhs-pc-web');
    expect(anonymous.cookies['webBuild'], '6.57.6');
    expect(anonymous.cookies['ets'], isNotEmpty);
    expect(anonymous.loadTs, inInclusiveRange(_now.millisecondsSinceEpoch + 50, _now.millisecondsSinceEpoch + 200));
  });

  test('activation body is 32 random bytes, base64', () {
    final body = jsonDecode(xiaohongshuActivateBody(random: Random(1))) as Map<String, dynamic>;
    final key = base64Decode(body['client_public_key_base64'] as String);
    expect(key, hasLength(32));
  });

  test('signed headers carry x-s and a sorted x-s-common', () {
    final anonymous = xiaohongshuAnonymous(random: Random(2), now: _now);
    final headers = xiaohongshuSignHeaders(
      method: 'GET',
      uri: '/api/sns/red/live/web/v1/room/current_room_info',
      cookies: anonymous.cookies,
      query: {'room_id': _roomId, 'request_user_id': _uid, 'source': 'web_live', 'client_type': '1'},
      now: _now,
      random: Random(3),
    );
    expect(headers['x-s'], startsWith('XYS_'));
    expect(headers['x-s-common'], isNotEmpty);
    expect(headers['x-s-common'], isNot(contains('x1')));
    expect(headers['x-mns'], 'unload');
    expect(int.parse(headers['xy-direction']!), inInclusiveRange(10, 100));
  });

  test('apiRoom reads the snake-case room_info answer', () {
    final data = XiaohongshuApi.apiRoom(_body(_roomInfo(streams: true)), requestedId: _roomId)!;
    expect(data.live, true);
    expect(data.restriction, LiveRestriction.none);
    expect(data.displayViewers, '2.5万');
    final streams = XiaohongshuApi.playable(data);
    expect(streams, hasLength(2));
    expect(streams.map((stream) => stream.codec), ['h265', 'h264']);
    expect(streams.map((stream) => stream.quality), ['HCV5401', 'FLV']);
    expect(streams.map((stream) => stream.label), ['1080P 高帧率', '原画']);
  });

  test('apiRoom refuses a different room or an unsuccessful answer', () {
    expect(XiaohongshuApi.apiRoom(_body(_roomInfo()), requestedId: '570305058583373361'), isNull);
    expect(XiaohongshuApi.apiRoom('{"code":-1,"success":false}', requestedId: _roomId), isNull);
  });

  test('activation then a sorted, signed room query', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': '030037ac3deec573d973fdfc762c4abc430988'})),
      (status: 200, body: _body(_roomInfo(streams: true))),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(5), now: () => _now);
    final data = await api.room(_roomId);
    expect(data?.live, true);
    expect(http.requests, hasLength(2));

    final activation = http.requests.first;
    expect(activation.method, 'POST');
    expect(activation.url.toString(), 'https://edith.xiaohongshu.com/api/sns/web/v1/login/activate');
    expect(activation.headers['x-s'], startsWith('XYS_'));
    expect(activation.headers['cookie'], contains('a1='));
    expect(activation.headers['cookie'], isNot(contains('web_session=')));

    final room = http.requests.last;
    expect(room.method, 'GET');
    expect(
      room.url.toString(),
      'https://live-room.xiaohongshu.com/api/sns/red/live/web/v1/room/current_room_info?'
      'room_id=$_roomId&request_user_id=$_uid&source=web_live&client_type=1',
    );
    expect(room.headers['cookie'], contains('web_session=030037ac3deec573d973fdfc762c4abc430988'));
    expect(room.headers['x-ratelimit-meta'], 'roomId=$_roomId');
  });

  test('a stored login cookie is merged into the signed room request', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': '030037ac3deec573d973fdfc762c4abc430988'})),
      (status: 200, body: _body(_roomInfo())),
    ]);
    final vault = MemoryCookieVault()..set('xiaohongshu', 'a1=login-a1; web_session=login-session; foo=bar');
    final api = XiaohongshuRoomApi(http, random: Random(11), now: () => _now, loginCookies: vault);
    expect((await api.room(_roomId))?.live, true);
    expect(http.requests, hasLength(2));
    expect(http.requests.first.headers['cookie'], isNot(contains('login-session')));
    final room = http.requests.last;
    expect(room.headers['cookie'], contains('web_session=login-session'));
    expect(room.headers['cookie'], contains('a1=login-a1'));
    expect(room.headers['cookie'], contains('foo=bar'));
  });

  test('an expired login cookie falls back to the guest session and is skipped afterwards', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': '030037ac3deec573d973fdfc762c4abc430988'})),
      (status: 200, body: '{"code":-100,"success":false,"msg":"登录已过期"}'),
      (status: 200, body: _body(_roomInfo())),
      (status: 200, body: _body(_roomInfo())),
    ]);
    final vault = MemoryCookieVault()..set('xiaohongshu', 'a1=login-a1; web_session=login-session');
    final api = XiaohongshuRoomApi(http, random: Random(12), now: () => _now, loginCookies: vault);
    expect((await api.room(_roomId))?.live, true);
    expect(http.requests, hasLength(3));
    expect(http.requests[1].headers['cookie'], contains('web_session=login-session'));
    expect(http.requests[2].headers['cookie'], contains('web_session=030037ac3deec573d973fdfc762c4abc430988'));
    expect(http.requests[2].headers['cookie'], isNot(contains('login-session')));
    expect((await api.room(_roomId))?.live, true);
    expect(http.requests.last.headers['cookie'], isNot(contains('login-session')));
  });

  test('a transient activation refusal retries with the gateway cookie', () async {
    final http = _QueueHttp(
      [
        (status: 200, body: '{"msg":"error","data":null,"code":-1,"success":false}'),
        (status: 200, body: _body({'user_id': _uid, 'session': 'a'})),
        (status: 200, body: _body(_roomInfo())),
      ],
      headers: [
        {
          'set-cookie': ['acw_tc=gateway-token;path=/;HttpOnly;Max-Age=1800'],
        },
        {},
      ],
    );
    final api = XiaohongshuRoomApi(http, random: Random(6), now: () => _now);
    expect((await api.room(_roomId))?.live, true);
    expect(http.requests, hasLength(3));
    expect(http.requests.take(2).map((request) => request.method), ['POST', 'POST']);
    expect(http.requests[0].headers['cookie'], isNot(contains('acw_tc=')));
    expect(http.requests[1].headers['cookie'], contains('acw_tc=gateway-token'));
    expect(http.requests[2].headers['cookie'], contains('acw_tc=gateway-token'));
  });

  test('three refused activations report the body code', () async {
    final http = _QueueHttp(<({int status, String body})>[
      for (var i = 0; i < 3; i++) (status: 200, body: '{"msg":"error","data":null,"code":-1,"success":false}'),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(6), now: () => _now);
    await expectLater(
      api.categories(),
      throwsA(isA<ApiChanged>().having((error) => error.detail, 'detail', contains('code -1'))),
    );
    expect(http.requests, hasLength(3));
  });

  test('a refused guest session activates once more, then retries once', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 'a'})),
      (status: 406, body: '{"code":-1,"success":false}'),
      (status: 200, body: _body({'user_id': _uid, 'session': 'b'})),
      (status: 200, body: _body(_roomInfo())),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(6), now: () => _now);
    expect((await api.room(_roomId))?.live, true);
    expect(http.requests, hasLength(4));
  });

  test('a second refusal returns null, never loops', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 'a'})),
      (status: 406, body: '{"code":-1,"success":false}'),
      (status: 200, body: _body({'user_id': _uid, 'session': 'b'})),
      (status: 406, body: '{"code":-1,"success":false}'),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(6), now: () => _now);
    expect(await api.room(_roomId), isNull);
    expect(http.requests, hasLength(4));
  });

  _publicApiTests();
}

// The HTTP replacements for the browser visitor: categories, the square
// feed and the RWP `celestial/lt` token.
void _publicApiTests() {
  test('account verifies the supplied cookie and returns its nickname', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 'guest-session'})),
      (
        status: 200,
        body: _body({
          'basic_info': {'nickname': '小红', 'red_id': '5832602656'},
          'result': {'success': true},
        }),
      ),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(13), now: () => _now);
    expect(await api.account(cookie: 'a1=login-a1; web_session=login-session'), '小红');
    final check = http.requests.last;
    expect(check.url.toString(), 'https://edith.xiaohongshu.com/api/sns/web/v1/user/selfinfo');
    expect(check.headers['cookie'], contains('web_session=login-session'));
    expect(check.headers['cookie'], contains('a1=login-a1'));
  });

  test('account reports an expired cookie as NeedsLogin', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 'guest-session'})),
      (status: 200, body: '{"code":-100,"success":false,"msg":"登录已过期"}'),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(14), now: () => _now);
    await expectLater(api.account(cookie: 'web_session=expired'), throwsA(isA<NeedsLogin>()));
  });

  test('searchUsers posts the nested request with the stored login cookie', () async {
    final body = jsonEncode({
      'code': 1000,
      'success': true,
      'msg': '成功',
      'data': {
        'users': [
          {
            'id': '65084a3c000000001603822b',
            'name': '小风',
            'image': 'https://sns-avatar-qc.xhscdn.com/avatar/a.jpg',
            'fans': '7',
            'live_info': {
              'status': 2,
              'start_time': 1796117554000,
              'room_id': '570565806969518578',
              'user_id': '58b630a650c4b43fb0f89fe2',
            },
          },
        ],
        'has_more': false,
      },
    });
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 'guest-session'})),
      (status: 200, body: body),
    ]);
    final vault = MemoryCookieVault()..set('xiaohongshu', 'a1=login-a1; web_session=login-session');
    final api = XiaohongshuRoomApi(http, random: Random(15), now: () => _now, loginCookies: vault);
    expect(await api.searchUsers('小风', pageSize: 20), body);
    final search = http.requests.last;
    expect(search.method, 'POST');
    expect(search.url.toString(), 'https://edith.xiaohongshu.com/api/sns/web/v1/search/usersearch');
    expect(search.headers['cookie'], contains('web_session=login-session'));
    expect(search.headers['x-s'], startsWith('XYS_'));
    expect(search.headers['content-type'], startsWith('application/json'));
    final sent = jsonDecode(utf8.decode(search.body!)) as Map<String, dynamic>;
    final request = sent['search_user_request'] as Map<String, dynamic>;
    expect(request['keyword'], '小风');
    expect(request['page'], 1);
    expect(request['page_size'], 20);
    expect(request['biz_type'], 'web_search');
    expect(
      request['request_id'],
      matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
    );
  });

  test('searchUsers without a login cookie is NeedsLogin', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 'guest-session'})),
      (status: 200, body: '{"code":-104,"success":false,"msg":"无权限"}'),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(16), now: () => _now);
    await expectLater(api.searchUsers('小风'), throwsA(isA<NeedsLogin>()));
  });

  test('searchUsers retires an expired login and then reports NeedsLogin', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 'guest-session'})),
      (status: 200, body: '{"code":-100,"success":false,"msg":"登录已过期"}'),
      (status: 200, body: '{"code":-104,"success":false,"msg":"无权限"}'),
    ]);
    final vault = MemoryCookieVault()..set('xiaohongshu', 'a1=login-a1; web_session=expired');
    final api = XiaohongshuRoomApi(http, random: Random(17), now: () => _now, loginCookies: vault);
    await expectLater(api.searchUsers('小风'), throwsA(isA<NeedsLogin>()));
    expect(http.requests[1].headers['cookie'], contains('web_session=expired'));
    expect(http.requests[2].headers['cookie'], isNot(contains('web_session=expired')));
  });

  test('categories is one signed live-room request', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 's'})),
      (
        status: 200,
        body: _body({
          'categories': [
            {'id': 0, 'desc': '全部'},
          ],
        }),
      ),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(8), now: () => _now);
    expect(await api.categories(), contains('categories'));
    expect(http.requests.last.url.path, '/api/sns/red/live/web/feed/category');
    expect(http.requests.last.headers['x-s'], startsWith('XYS_'));
  });

  test('directory signs the exact encoded cursor and extra_info query', () async {
    final http = _QueueHttp(<({int status, String body})>[
      (status: 200, body: _body({'user_id': _uid, 'session': 's'})),
      (status: 200, body: _body({'feeds': <Object?>[]})),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(9), now: () => _now);
    await api.directory(category: '3', cursor: '1.0');
    expect(
      http.requests.last.url.toString(),
      'https://live-room.xiaohongshu.com/api/sns/red/live/web/feed/v1/squarefeed?'
      'source=13&category=3&pre_source=&'
      'extra_info=%7B%22image_formats%22:%5B%22jpg%22,%22webp%22,%22avif%22%5D%7D&'
      'size=27&cursor_score=1.0',
    );
  });

  test('push identity stays on the guest session even with a stored login', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 'guest-session'})),
      (status: 200, body: _body({'a_lt': 'a1:token', 'r_lt': 'r', 'expired_time': 10080})),
    ]);
    final vault = MemoryCookieVault()..set('xiaohongshu', 'a1=login-a1; web_session=login-session');
    final api = XiaohongshuRoomApi(http, random: Random(18), now: () => _now, loginCookies: vault);
    final identity = await api.pushIdentity(_roomId);
    expect(http.requests.last.headers['cookie'], isNot(contains('web_session=login-session')));
    expect(http.requests.last.headers['cookie'], contains('web_session=guest-session'));
    expect(identity.cookie, isNot(contains('web_session=login-session')));
    expect(identity.cookie, contains('web_session=guest-session'));
  });

  test('push identity comes from celestial/lt with the device header', () async {
    final http = _QueueHttp([
      (status: 200, body: _body({'user_id': _uid, 'session': 's'})),
      (status: 200, body: _body({'a_lt': 'a1:token', 'r_lt': 'r', 'expired_time': 10080})),
    ]);
    final api = XiaohongshuRoomApi(http, random: Random(10), now: () => _now);
    final identity = await api.pushIdentity(_roomId);
    expect(identity.sid, 'a1:token');
    expect(identity.uid, _uid);
    expect(identity.fingerprint, '${_now.millisecondsSinceEpoch}');
    expect(http.requests.last.url.toString(), 'https://edith.xiaohongshu.com/api/sns/web/v1/celestial/lt');
    expect(http.requests.last.headers['c_device_id'], identity.deviceId);
  });
}
