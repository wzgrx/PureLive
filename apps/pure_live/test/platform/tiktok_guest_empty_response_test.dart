import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/platform/tiktok_guest.dart';

final class _EmptyHttp implements LiveHttp {
  @override
  Future<LiveResponse> send(LiveRequest request) async => LiveResponse(status: 200, url: request.url, bytes: const []);
  @override
  Future<LiveStreamedResponse> open(LiveRequest request) => throw UnimplementedError();
  @override
  void close() {}
}

void main() {
  test('an empty native HTTP body is transport unavailability, not proof of login or verification', () async {
    final guest = WebViewTikTokGuest(
      http: _EmptyHttp(),
      proxy: const FixedProxyPolicy(),
      page: ({required site, required page, required capture, required script, cancel}) async => {
        'kind': 'native_request',
        'location': 'https://www.tiktok.com/webcast/feed/?channel_id=87&related_live_tag=',
        'headers': {'origin': 'https://www.tiktok.com', 'user-agent': 'Synthetic browser'},
      },
    );
    await expectLater(guest.directory(), throwsA(isA<NetworkFailure>()));
  });
}
