import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:live_net/live_net.dart';
import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/subscription_parser.dart';
import 'package:meta/meta.dart';

/// Result of downloading and parsing a remote subscription URL.
@immutable
final class FetchedSubscription {
  /// Creates a fetched subscription result.
  const new({required this.title, required this.parseResult, this.userInfo});

  /// Display title resolved from `Profile-Title`, `Content-Disposition`, or URL host.
  final String title;

  /// Parsed proxy nodes and announcements.
  final SubscriptionParseResult parseResult;

  /// Optional provider usage metadata from `Subscription-Userinfo`.
  final SubscriptionUserInfo? userInfo;
}

/// Downloads remote proxy subscriptions with strict scheme, size, and timeout guards.
final class SubscriptionFetcher {
  /// Creates a fetcher using optional [timeout] and [maxBytes].
  const new({this.timeout = const Duration(seconds: 12), this.maxBytes = 4 * 1024 * 1024});

  /// Request timeout for remote subscription fetches.
  final Duration timeout;

  /// Hard body size cap (default 4 MB).
  final int maxBytes;

  /// Fetches and parses [rawUrl], optionally tunneling through [route] when direct access is blocked.
  Future<FetchedSubscription> fetch(
    String rawUrl, {
    required String subscriptionId,
    ProxyRoute route = const DirectRoute(),
    String? fallbackTitle,
  }) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      throw const FormatException('Only http:// and https:// subscription URLs are supported');
    }
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..findProxy = (_) => route.directive;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'PureLive/6.1 (clash.meta; v2rayN)');
      request.headers.set(HttpHeaders.acceptHeader, 'text/plain, application/yaml, application/json, */*');
      final response = await request.close().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('Subscription server returned HTTP ${response.statusCode}', uri: uri);
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) {
          throw const FormatException('Subscription payload exceeds 4 MB safety limit');
        }
      }

      final payload = utf8.decode(bytes, allowMalformed: true);
      final parsed = SubscriptionParser.parse(payload, subscriptionId: subscriptionId);
      final userInfo = SubscriptionParser.parseUserInfoHeader(response.headers.value('subscription-userinfo'));
      final title = _resolveTitle(
        profileTitle: response.headers.value('profile-title'),
        contentDisposition: response.headers.value('content-disposition'),
        fallback: fallbackTitle ?? uri.host,
      );
      return FetchedSubscription(title: title, parseResult: parsed, userInfo: userInfo);
    } finally {
      client.close(force: true);
    }
  }

  static String _resolveTitle({required String fallback, String? profileTitle, String? contentDisposition}) {
    if (profileTitle != null && profileTitle.trim().isNotEmpty) {
      final trimmed = profileTitle.trim();
      if (trimmed.toLowerCase().startsWith('base64:')) {
        final raw = trimmed.substring(7).trim();
        try {
          final decoded = utf8.decode(base64.decode(raw), allowMalformed: true).trim();
          if (decoded.isNotEmpty) return decoded;
        } on FormatException {
          // Fall through to raw title.
        }
      }
      return trimmed;
    }
    if (contentDisposition != null) {
      final star = RegExp(r"filename\*=UTF-8''([^;\r\n]+)", caseSensitive: false).firstMatch(contentDisposition);
      if (star != null) {
        try {
          final decoded = Uri.decodeComponent(star.group(1)!.trim());
          if (decoded.isNotEmpty) return decoded;
        } on Object {
          // Ignore malformed filename*.
        }
      }
      final plain = RegExp(r'filename="?([^";\r\n]+)"?', caseSensitive: false).firstMatch(contentDisposition);
      if (plain != null && plain.group(1)!.trim().isNotEmpty) return plain.group(1)!.trim();
    }
    return fallback;
  }
}
