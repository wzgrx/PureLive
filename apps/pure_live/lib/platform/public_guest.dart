import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/platform/xiaohongshu_guest.dart';

/// Finite public website operations in an account-independent visitor profile.
/// Native entry URLs are separately restricted to these official sites/pages.
final class PublicGuestBrowser {
  /// Uses the app proxy policy and existing isolated browser lifecycle.
  const new(this.proxy);

  /// Per-platform configured route; unsupported overrides fail explicitly.
  final ProxyPolicy proxy;

  /// [capture] and [script] are fixed application code, with JSON-encoded inputs.
  Future<Object?> run({
    required String site,
    required Uri page,
    required String capture,
    required String script,
    CancelToken? cancel,
  }) async {
    if (!publicGuestPageAllowed(site, page) || capture.length > 32768 || script.length > 65536) {
      throw ArgumentError('Invalid public guest operation');
    }
    final route = proxy.routeFor(site, page);
    return await InAppXiaohongshuGuestBrowser(
      site: site,
      capture: capture,
      requestTimeout: const Duration(seconds: 60),
    ).run(
      page: page,
      script: script,
      cancel: cancel,
      proxyRule: route is HttpProxyRoute ? Uri(scheme: 'http', host: route.host, port: route.port).authority : null,
    );
  }
}

/// Matches the native entry boundary on every desktop/mobile backend.
/// No generic account page, external origin, credential or arbitrary port.
bool publicGuestPageAllowed(String site, Uri page) {
  if (page.toString().length > 4096 ||
      page.scheme != 'https' ||
      page.userInfo.isNotEmpty ||
      page.port != 443 ||
      page.hasFragment) {
    return false;
  }
  final expected = switch (site) {
    SiteIds.tiktok => 'www.tiktok.com',
    SiteIds.douyin => 'www.douyin.com',
    SiteIds.kuaishou => 'www.kuaishou.com',
    SiteIds.xiaohongshu => 'www.xiaohongshu.com',
    'instagram' => 'www.instagram.com',
    _ => '',
  };
  if (expected.isEmpty || page.host != expected) return false;
  final path = page.path;
  if (site == SiteIds.xiaohongshu) {
    if (!page.hasQuery && (path == '/livelist' || RegExp(r'^/livestream/[0-9]{9,20}$').hasMatch(path))) return true;
    if (path != '/explore' && !RegExp(r'^/explore/[0-9a-f]{24}$').hasMatch(path)) return false;
    return page.queryParametersAll.entries.every(
      (e) =>
          const {'xsec_token', 'xsec_source'}.contains(e.key) && e.value.length == 1 && e.value.single.length <= 1024,
    );
  }
  if (page.hasQuery) return false;
  return switch (site) {
    SiteIds.tiktok =>
      path == '/explore' ||
          path == '/live' ||
          RegExp(r'^/live/category/[a-z0-9_-]{1,64}$').hasMatch(path) ||
          RegExp(r'^/@[A-Za-z0-9_.]{1,24}/live$').hasMatch(path),
    SiteIds.douyin => const {'/discover', '/jingxuan'}.contains(path) || RegExp(r'^/video/[0-9]{1,20}$').hasMatch(path),
    SiteIds.kuaishou => path == '/brilliant' || RegExp(r'^/short-video/[A-Za-z0-9_-]{1,64}$').hasMatch(path),
    'instagram' => _instagramGuestPathAllowed(page),
    _ => false,
  };
}

bool _instagramGuestPathAllowed(Uri page) {
  // Per-segment UTF-8 decoding can discard an initial BOM. Check its encoded form first.
  if (page.toString().toLowerCase().contains('%ef%bb%bf')) return false;
  if (const {'/explore', '/explore/', '/popular', '/popular/'}.contains(page.path)) return true;
  final parts = page.pathSegments.toList();
  if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
  if (parts.length != 2) return false;
  if (parts[0] == 'reel') return RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(parts[1]);
  final keyword = parts[1];
  return parts[0] == 'popular' &&
      keyword.isNotEmpty &&
      keyword.trim() == keyword &&
      keyword.runes.length <= 128 &&
      keyword != '.' &&
      keyword != '..' &&
      !keyword.runes.any(
        (rune) => rune < 32 || rune == 127 || rune == 0xfeff || const {35, 37, 47, 63, 92}.contains(rune),
      );
}
