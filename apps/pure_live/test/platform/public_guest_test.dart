import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/platform/public_guest.dart';

void main() {
  test('official guest entries exclude accounts, foreign origins, ports and duplicate page tokens', () {
    final valid = {
      'tiktok': [
        'https://www.tiktok.com/live',
        'https://www.tiktok.com/live/category/gaming',
        'https://www.tiktok.com/@creator/live',
      ],
      'douyin': ['https://www.douyin.com/jingxuan', 'https://www.douyin.com/video/1234567890123456789'],
      'kuaishou': ['https://www.kuaishou.com/brilliant', 'https://www.kuaishou.com/short-video/public123'],
      'xiaohongshu': [
        'https://www.xiaohongshu.com/livelist',
        'https://www.xiaohongshu.com/explore/1234567890abcdef12345678?xsec_token=public-qa&xsec_source=pc_feed',
      ],
    };
    for (final e in valid.entries) {
      for (final value in e.value) {
        expect(publicGuestPageAllowed(e.key, Uri.parse(value)), isTrue, reason: value);
      }
      final origin = Uri.parse(e.value.first);
      for (final invalid in [
        origin.replace(scheme: 'http'),
        origin.replace(port: 8443),
        origin.replace(userInfo: 'somebody'),
        origin.replace(fragment: 'fragment'),
        origin.replace(host: 'evil.example'),
        origin.replace(path: '/login'),
        origin.replace(path: '/account'),
        origin.replace(query: 'redirect=https://evil.example'),
      ]) {
        expect(publicGuestPageAllowed(e.key, invalid), isFalse);
      }
    }
    expect(
      publicGuestPageAllowed(
        'xiaohongshu',
        Uri.parse('https://www.xiaohongshu.com/explore?xsec_token=one&xsec_token=two'),
      ),
      isFalse,
    );
    expect(publicGuestPageAllowed('douyin', Uri.parse('https://www.kuaishou.com/brilliant')), isFalse);
  });
}
