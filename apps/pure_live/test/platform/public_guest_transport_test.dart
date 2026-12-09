import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:pure_live/platform/public_guest_transport.dart';

Map<String, Object?> capability({String? location, String kind = 'bootstrap'}) => {
  'kind': kind,
  'location': location ?? 'wss://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/?room_id=7700000000000000001&X-Gnarly=synthetic',
  'headers': {'origin': 'https://www.tiktok.com', 'cookie': 'wrong_page_cookie=synthetic'},
};
void main() {
  test('socket cookie scope uses actual host and path without capability query', () {
    expect(
      PublicGuestTransport.target(capability()).toString(),
      'https://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/',
    );
  });
  test('native feed cookie scope retains regional origin only', () {
    expect(
      PublicGuestTransport.target(
        capability(
          kind: 'native_request',
          location: 'https://webcast.eu.tiktok.com/webcast/feed/?channel_id=87&msToken=synthetic',
        ),
      ).toString(),
      'https://webcast.eu.tiktok.com/webcast/feed/',
    );
  });
  test('regional webcast feed and socket hosts are accepted while spoofed hosts are refused', () {
    expect(
      PublicGuestTransport.target(
        capability(kind: 'native_request', location: 'https://webcast-va.tiktok.com/webcast/feed/?channel_id=87'),
      ).toString(),
      'https://webcast-va.tiktok.com/webcast/feed/',
    );
    expect(
      PublicGuestTransport.target(
        capability(
          location:
              'wss://webcast16-ws-sg.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/?room_id=7700000000000000001',
        ),
      ).toString(),
      'https://webcast16-ws-sg.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/',
    );
    expect(
      () => PublicGuestTransport.target(
        capability(
          location: 'wss://www.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/?room_id=7700000000000000001',
        ),
      ),
      throwsA(isA<ApiChanged>()),
    );
  });
  test('nontransport values need no cookie access', () {
    expect(PublicGuestTransport.target({'kind': 'categories', 'groups': <Object?>[]}), isNull);
  });
  test('foreign scheme host port credentials fragment and path are refused', () {
    for (final url in [
      'https://evil.example/webcast/feed/',
      'wss://webcast-ws.us.tiktok.com:444/webcast/im/ws_proxy/ws_reuse_supplement/',
      'wss://user@webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/',
      'wss://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/#fragment',
      'wss://webcast-ws.us.tiktok.com/account/',
      'ws://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/',
    ]) {
      expect(() => PublicGuestTransport.target(capability(location: url)), throwsA(isA<ApiChanged>()));
    }
  });
  test('applicable jar replaces page cookie without mutating original', () {
    final input = capability();
    final result = PublicGuestTransport.attach(input, [
      {'name': 'ttwid', 'value': 'synthetic-httponly'},
      {'name': 'msToken', 'value': 'synthetic'},
    ]);
    expect(result['headers'], containsPair('cookie', 'ttwid=synthetic-httponly; msToken=synthetic'));
    expect(input['headers'], containsPair('cookie', 'wrong_page_cookie=synthetic'));
  });
  test('empty applicable jar removes unrelated page cookies', () {
    expect(PublicGuestTransport.attach(capability(), <Object?>[])['headers'], containsPair('cookie', ''));
  });
  test('account cookies cannot cross visitor boundary', () {
    for (final name in ['sessionid', 'SESSIONID_SS', 'sid_tt', 'sid_guard']) {
      expect(
        () => PublicGuestTransport.attach(capability(), [
          {'name': name, 'value': 'synthetic'},
        ]),
        throwsA(isA<ApiChanged>()),
      );
    }
  });
  test('malformed overlarge and header-injection cookies are refused', () {
    for (final cookies in [
      null,
      [
        {'name': 'bad=name', 'value': 'x'},
      ],
      [
        {'name': 'ttwid', 'value': 'x; sessionid=y'},
      ],
      [
        {'name': 'ttwid', 'value': 'x\r\ny'},
      ],
      [
        {'name': 'ttwid', 'value': 'x' * 16385},
      ],
      List.generate(257, (_) => {'name': 'ttwid', 'value': 'x'}),
    ]) {
      expect(() => PublicGuestTransport.attach(capability(), cookies), throwsA(isA<ApiChanged>()));
    }
  });
}
