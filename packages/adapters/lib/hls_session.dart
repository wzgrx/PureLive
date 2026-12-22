import 'dart:io';

import 'package:astra_contracts/astra_contracts.dart';

/// A single public media playlist owns its guest cookies. No account,
/// transport, relay response or recording metadata inherits them.
final class TwitCastingSession {
  TwitCastingSession._(this._root) : _directory = _root.resolve('.').path;

  static TwitCastingSession? open(String site, Uri root) =>
      site == 'twitcasting' && TwitCastingMedia.stream(root) != null
      ? TwitCastingSession._(root)
      : null;

  final Uri _root;
  final String _directory;
  final _cookies = <String, ({String value, String path, DateTime until})>{};

  bool allows(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host == _root.host &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      uri.toString().length <= 16384 &&
      uri.path.startsWith(_directory) &&
      !uri.path.contains('%');

  static bool _matches(String path, String scope) =>
      path == scope || path.startsWith(scope.endsWith('/') ? scope : '$scope/');

  void observe(Uri uri, HttpClientResponse response) {
    if (uri != _root || response.statusCode != HttpStatus.ok) return;
    final now = DateTime.now();
    _expire(now);
    for (final raw
        in response.headers[HttpHeaders.setCookieHeader] ?? const <String>[]) {
      if (raw.length > 4096) continue;
      final Cookie cookie;
      try {
        cookie = Cookie.fromSetCookieValue(raw);
      } on FormatException {
        continue;
      }
      if (cookie.domain != null) continue;
      final path = cookie.path ?? _directory;
      if (!path.startsWith('/') || !_matches(uri.path, path)) continue;
      final age = cookie.maxAge;
      final limit = now.add(const Duration(minutes: 10));
      final until = age == null
          ? cookie.expires ?? limit
          : now.add(Duration(seconds: age.clamp(0, 600)));
      if (!until.isAfter(now) || cookie.value.isEmpty) {
        _cookies.remove(cookie.name);
      } else if (_cookies.length < 4 || _cookies.containsKey(cookie.name)) {
        _cookies[cookie.name] = (
          value: cookie.value,
          path: path,
          until: until.isBefore(limit) ? until : limit,
        );
      }
    }
  }

  void apply(Uri uri, HttpClientRequest request) {
    if (!allows(uri)) return;
    _expire(DateTime.now());
    for (final entry in _cookies.entries) {
      if (_matches(uri.path, entry.value.path)) {
        request.cookies.add(Cookie(entry.key, entry.value.value));
      }
    }
  }

  void _expire(DateTime now) =>
      _cookies.removeWhere((_, item) => !item.until.isAfter(now));

  void clear() => _cookies.clear();
}
