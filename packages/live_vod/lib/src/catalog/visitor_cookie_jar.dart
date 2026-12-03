import 'dart:io';

import 'package:live_core/live_core.dart';

/// A fresh operation's response cookies, held only in memory.
/// It has no API for importing an account, browser profile or persisted state.
final class VisitorCookieJar {
  /// The owner supplies a clock for deterministic expiration tests.
  new({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final _entries = <String, _VisitorCookie>{};
  static final _account = RegExp(
    r'^(?:sessionid(?:_ss)?|sid_tt|sid_guard|passport_auth_status|uid_tt|uid_tt_ss)$',
    caseSensitive: false,
  );

  /// Accepts only cookies naturally returned by this operation's TikTok hosts.
  /// An account cookie terminates the operation instead of entering the jar.
  void absorb(Uri source, Map<String, List<String>> headers) {
    if (!_host(source.host) || source.scheme != 'https') return;
    final at = _now().toUtc();
    final pending = <String, _VisitorCookie>{};
    for (final line in headers['set-cookie'] ?? const <String>[]) {
      if (line.length > 8192 || RegExp(r'[\r\n\x00]').hasMatch(line)) continue;
      Cookie cookie;
      try {
        cookie = Cookie.fromSetCookieValue(line);
      } on Object {
        // Parser failures must not expose the response cookie in diagnostics.
        continue;
      }
      if (_account.hasMatch(cookie.name)) {
        clear();
        throw const RiskControl('tiktok', detail: 'Visitor response contained account state');
      }
      if (!RegExp(r'^[!#$%&*+.^_`|~0-9A-Za-z-]{1,128}$').hasMatch(cookie.name) ||
          cookie.value.length > 4096 ||
          RegExp(r'[;\r\n\x00]').hasMatch(cookie.value)) {
        continue;
      }
      final requested = cookie.domain?.toLowerCase().replaceFirst(RegExp(r'^\.'), '') ?? '';
      final domain = requested.isEmpty ? source.host : requested;
      if (!_host(domain) || !(source.host == domain || source.host.endsWith('.$domain'))) continue;
      final path = cookie.path?.startsWith('/') == true ? cookie.path! : _defaultPath(source.path);
      final cap = at.add(const Duration(minutes: 30));
      var until = cookie.expires?.toUtc() ?? cap;
      if (cookie.maxAge case final int seconds) until = at.add(Duration(seconds: seconds.clamp(-1, 1800)));
      if (until.isAfter(cap)) until = cap;
      final entry = _VisitorCookie(cookie.name, cookie.value, domain, path, requested.isEmpty, until);
      pending['$domain|$path|${cookie.name}'] = entry;
    }
    _entries.removeWhere((_, value) => !value.until.isAfter(at));
    for (final entry in pending.entries) {
      if (!entry.value.until.isAfter(at)) {
        _entries.remove(entry.key);
      } else {
        _entries[entry.key] = entry.value;
      }
    }
    while (_entries.length > 64) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// Domain/path/expiry scoped header for a current official request only.
  String header(Uri target) {
    if (target.scheme != 'https' || target.userInfo.isNotEmpty || target.port != 443 || !_host(target.host)) return '';
    final at = _now().toUtc();
    _entries.removeWhere((_, value) => !value.until.isAfter(at));
    final matches = _entries.values.where((entry) {
      final domain = target.host == entry.domain || !entry.hostOnly && target.host.endsWith('.${entry.domain}');
      final path = target.path.isEmpty ? '/' : target.path;
      return domain &&
          (path == entry.path || path.startsWith(entry.path.endsWith('/') ? entry.path : '${entry.path}/'));
    }).toList()..sort((a, b) => b.path.length.compareTo(a.path.length));
    return matches.map((entry) => '${entry.name}=${entry.value}').join('; ');
  }

  /// Releases response state when the finite selection ends.
  void clear() => _entries.clear();

  static bool _host(String value) => value == 'tiktok.com' || value.endsWith('.tiktok.com');
  static String _defaultPath(String path) {
    if (!path.startsWith('/') || path.lastIndexOf('/') <= 0) return '/';
    return path.substring(0, path.lastIndexOf('/'));
  }
}

final class _VisitorCookie {
  const new(this.name, this.value, this.domain, this.path, this.hostOnly, this.until);
  final String name;
  final String value;
  final String domain;
  final String path;
  final bool hostOnly;
  final DateTime until;
}
