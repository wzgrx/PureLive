import 'package:live_core/live_core.dart';

/// Target-scoped ephemeral guest transport; never receives an account store.
abstract final class PublicGuestTransport {
  /// Returns only a fixed public host/path, with all signing query removed.
  static Uri? target(Object? value) {
    if (value is! Map || !const {'bootstrap', 'native_request'}.contains(value['kind'])) return null;
    final raw = value['location'];
    final uri = raw is String && raw.length <= 16384 ? Uri.tryParse(raw) : null;
    if (uri == null || uri.userInfo.isNotEmpty || uri.hasFragment || (uri.hasPort && uri.port != 443)) {
      throw const ApiChanged('tiktok', 'Invalid visitor transport target');
    }
    final socket =
        value['kind'] == 'bootstrap' &&
        uri.scheme == 'wss' &&
        const {'webcast-ws.us.tiktok.com', 'webcast-ws.eu.tiktok.com', 'webcast-ws.tiktok.com'}.contains(uri.host) &&
        uri.path == '/webcast/im/ws_proxy/ws_reuse_supplement/';
    final read =
        value['kind'] == 'native_request' &&
        uri.scheme == 'https' &&
        const {
          'www.tiktok.com',
          'webcast.us.tiktok.com',
          'webcast.eu.tiktok.com',
          'webcast.tiktok.com',
        }.contains(uri.host) &&
        const {'/webcast/feed/', '/webcast/feed/drawer_tabs/'}.contains(uri.path);
    if (!socket && !read) throw const ApiChanged('tiktok', 'Invalid visitor transport target');
    return Uri(scheme: 'https', host: uri.host, path: uri.path);
  }

  /// Binds applicable cookies from the addressed private view only.
  static Map<Object?, Object?> attach(Map<Object?, Object?> value, Object? cookies) {
    if (target(value) == null) throw const ApiChanged('tiktok', 'Visitor capability missing');
    if (cookies is! List || cookies.length > 256) throw const ApiChanged('tiktok', 'Invalid visitor cookie scope');
    final parts = <String>[];
    for (final item in cookies) {
      if (item is! Map || item['name'] is! String || item['value'] is! String) {
        throw const ApiChanged('tiktok', 'Invalid visitor cookie');
      }
      final name = item['name'] as String;
      final data = item['value'] as String;
      if (!RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$").hasMatch(name) ||
          RegExp(r'[;\r\n]').hasMatch(data) ||
          RegExp(r'^(sessionid|sessionid_ss|sid_tt|sid_guard)$', caseSensitive: false).hasMatch(name)) {
        throw const ApiChanged('tiktok', 'Guest profile ownership unavailable');
      }
      parts.add('$name=$data');
    }
    final cookie = parts.join('; ');
    if (cookie.length > 16384) throw const ApiChanged('tiktok', 'Visitor cookie bounds');
    final previous = value['headers'];
    if (previous is! Map) throw const ApiChanged('tiktok', 'Visitor headers missing');
    return {
      ...value,
      'headers': {...previous, 'cookie': cookie},
    };
  }
}
