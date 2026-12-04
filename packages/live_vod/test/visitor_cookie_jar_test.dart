import 'package:live_core/live_core.dart';
import 'package:live_vod/src/catalog/visitor_cookie_jar.dart';
import 'package:test/test.dart';

void main() {
  final page = Uri.parse('https://www.tiktok.com/@author/video/1234567890123456789');
  final cdn = Uri.parse('https://v16-webapp-prime.us.tiktok.com/video/content');
  test('fresh jar starts empty and respects domain, host-only and cookie path', () {
    final jar = VisitorCookieJar();
    expect(jar.header(page), isEmpty);
    jar.absorb(page, {
      'set-cookie': [
        'ttwid=visitor; Domain=.tiktok.com; Path=/; Secure; HttpOnly',
        'local=host; Path=/; Secure',
        'deep=only; Domain=.tiktok.com; Path=/video; Secure',
        'foreign=rejected; Domain=evil.example; Path=/',
      ],
    });
    expect(jar.header(page).split('; '), unorderedEquals(['ttwid=visitor', 'local=host']));
    expect(jar.header(cdn), 'deep=only; ttwid=visitor');
    expect(jar.header(Uri.parse('https://v16-webapp-prime.us.tiktok.com/videos')), 'ttwid=visitor');
    expect(jar.header(Uri.parse('https://evil.example/video')), isEmpty);
    expect(jar.header(Uri.parse('http://www.tiktok.com/')), isEmpty);
    expect(jar.header(Uri.parse('https://www.tiktok.com:8443/')), isEmpty);
  });
  test('repeated Set-Cookie stays separate, Expires commas do not corrupt the next cookie', () {
    final jar = VisitorCookieJar(now: () => DateTime.utc(2026))
      ..absorb(page, {
        'set-cookie': [
          'ttwid=one; Domain=.tiktok.com; Path=/; Expires=Fri, 01 Jan 2027 00:00:00 GMT',
          'tt_chain_token=two; Domain=.tiktok.com; Path=/; Max-Age=60',
        ],
      });
    expect(jar.header(cdn), 'ttwid=one; tt_chain_token=two');
  });
  test('account response state terminates selection and clears the entire jar', () {
    for (final name in ['sessionid', 'SESSIONID_SS', 'sid_tt', 'sid_guard', 'uid_tt']) {
      final jar = VisitorCookieJar()
        ..absorb(page, {
          'set-cookie': ['ttwid=visitor; Domain=.tiktok.com; Path=/'],
        });
      expect(
        () => jar.absorb(page, {
          'set-cookie': ['$name=not-an-account-fixture; Domain=.tiktok.com; Path=/'],
        }),
        throwsA(isA<RiskControl>()),
      );
      expect(jar.header(page), isEmpty);
    }
  });
  test('expiry, deletion and a thirty-minute lifetime cap do not persist a visitor', () {
    var now = DateTime.utc(2026);
    final jar = VisitorCookieJar(now: () => now)
      ..absorb(page, {
        'set-cookie': ['ttwid=one; Domain=.tiktok.com; Path=/; Max-Age=999999'],
      });
    now = now.add(const Duration(minutes: 29));
    expect(jar.header(cdn), 'ttwid=one');
    now = now.add(const Duration(minutes: 1));
    expect(jar.header(cdn), isEmpty);
    jar
      ..absorb(page, {
        'set-cookie': ['ttwid=two; Domain=.tiktok.com; Path=/'],
      })
      ..absorb(page, {
        'set-cookie': ['ttwid=; Domain=.tiktok.com; Path=/; Max-Age=0'],
      });
    expect(jar.header(cdn), isEmpty);
    final another = VisitorCookieJar();
    expect(another.header(page), isEmpty);
  });
}
