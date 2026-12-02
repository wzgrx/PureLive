import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/platform/native_http.dart';

void main() {
  test('Xiaohongshu web and API hosts use Android native TLS', () {
    for (final host in [
      'edith.xiaohongshu.com',
      'as.xiaohongshu.com',
      'live-room.xiaohongshu.com',
      'www.xiaohongshu.com',
    ]) {
      final url = Uri.parse('https://$host/api/sns/web/v1/login/activate');
      expect(AndroidNativeHttp.allows(url), isTrue, reason: host);
    }
    expect(AndroidNativeHttp.allows(Uri.parse('http://edith.xiaohongshu.com/')), isFalse);
    expect(AndroidNativeHttp.allows(Uri.parse('https://example.com/')), isFalse);
  });
}
