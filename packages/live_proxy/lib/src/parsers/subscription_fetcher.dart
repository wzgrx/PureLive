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

/// Downloads remote proxy subscriptions with strict scheme, size, UA negotiation, and TLS fallback guards.
final class SubscriptionFetcher {
  /// Creates a fetcher using optional [timeout] and [maxBytes] (default 16 MB for large Clash profiles).
  const new({this.timeout = const Duration(seconds: 15), this.maxBytes = 16 * 1024 * 1024});

  /// Request timeout for remote subscription fetches.
  final Duration timeout;

  /// Hard body size cap (default 16 MB).
  final int maxBytes;

  /// Ordered User-Agent candidates: request lightweight universal v2ray Base64 first,
  /// then fall back to Clash Verge / sing-box when an airport filters by client UA.
  static const List<String> _userAgents = ['v2rayNG/1.9.16', 'clash-verge/v2.2.3', 'sing-box/1.11.0'];

  /// Fetches and parses [rawUrl] (including `sub://` share URIs), optionally tunneling through [route].
  Future<FetchedSubscription> fetch(
    String rawUrl, {
    required String subscriptionId,
    ProxyRoute route = const DirectRoute(),
    String? fallbackTitle,
  }) async {
    final extracted = SubscriptionParser.extractSubscriptionUrl(rawUrl);
    final resolvedUrl = extracted?.url ?? rawUrl.replaceFirst('\uFEFF', '').trim();
    final resolvedTitle = (fallbackTitle != null && fallbackTitle.trim().isNotEmpty)
        ? fallbackTitle.trim()
        : extracted?.name;

    final uri = Uri.tryParse(resolvedUrl);
    if (uri == null || !uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      throw const FormatException('仅支持 http://、https:// 或 sub:// 订阅链接');
    }

    Object? lastError;
    FetchedSubscription? lastEmptyResult;

    for (var i = 0; i < _userAgents.length; i++) {
      final ua = _userAgents[i];
      try {
        final fetched = await _fetchWithUa(
          uri,
          userAgent: ua,
          subscriptionId: subscriptionId,
          route: route,
          fallbackTitle: resolvedTitle,
        );
        if (fetched.parseResult.nodes.isNotEmpty) return fetched;
        lastEmptyResult = fetched;
      } on HandshakeException catch (tlsErr) {
        lastError = HandshakeException('订阅服务器 TLS 证书校验失败（已拒绝不安全证书，请检查系统时间或先开启本机代理后重试）：${tlsErr.message}');
        break;
      } on SocketException {
        rethrow;
      } on TimeoutException {
        rethrow;
      } on Object catch (err) {
        lastError = err;
      }
    }

    if (lastEmptyResult != null) return lastEmptyResult;
    if (lastError != null) Error.throwWithStackTrace(lastError, StackTrace.current);
    throw const FormatException('订阅拉取失败：未返回任何有效节点');
  }

  Future<FetchedSubscription> _fetchWithUa(
    Uri uri, {
    required String userAgent,
    required String subscriptionId,
    required ProxyRoute route,
    String? fallbackTitle,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..autoUncompress = true
      ..findProxy = (_) => route.directive;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request
        ..followRedirects = true
        ..maxRedirects = 8;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'text/plain, application/yaml, application/json, */*');
      final response = await request.close().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('服务器返回 HTTP ${response.statusCode}', uri: uri);
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) {
          throw const FormatException('订阅响应体超过 16 MB 安全上限');
        }
      }

      final payload = utf8.decode(bytes, allowMalformed: true);
      final parsed = SubscriptionParser.parse(payload, subscriptionId: subscriptionId);
      if (parsed.nodes.isEmpty) {
        final trimmed = payload.trimLeft().toLowerCase();
        if (trimmed.startsWith('<!doctype html') || trimmed.startsWith('<html') || trimmed.contains('just a moment')) {
          throw const FormatException('订阅服务器返回了网页/人机验证页面（非节点列表）');
        }
      }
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
