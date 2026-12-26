import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/clash_yaml_parser.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';
import 'package:live_proxy/src/parsers/singbox_json_parser.dart';
import 'package:live_proxy/src/parsers/uri_node_parser.dart';
import 'package:meta/meta.dart';

/// Result of auto-detecting and parsing a subscription text or clipboard payload.
@immutable
final class SubscriptionParseResult {
  /// Creates a parse result.
  const new({
    required this.format,
    required this.nodes,
    this.announcements = const [],
    this.groupNames = const [],
    this.skippedLines = 0,
  });

  /// Detected wire format.
  final SubscriptionFormat format;

  /// Valid proxy nodes ready for probing and routing.
  final List<ProxyNode> nodes;

  /// Informational airport pseudo-nodes stripped from routing.
  final List<String> announcements;

  /// Optional proxy-group names extracted from Clash YAML.
  final List<String> groupNames;

  /// Number of unrecognized lines ignored.
  final int skippedLines;
}

/// Auto-detects Clash YAML, sing-box/Xray JSON, SIP008 JSON, Base64 v2ray lists, and raw URI lists.
abstract final class SubscriptionParser {
  /// Maximum number of parsed nodes kept from a single subscription payload.
  static const int maxNodesPerSubscription = 2000;

  static final RegExp _proxySchemePattern = RegExp(
    '(?:vless|vmess|trojan|ss|ssr|hysteria2|hy2|hysteria|tuic|anytls|wireguard|wg|socks5?)://',
    caseSensitive: false,
  );

  /// Extracts a remote subscription URL (`https://...`, `http://...`, or `sub://base64(...)`)
  /// when pasted clipboard text is a subscription link rather than raw proxy nodes.
  static ({String url, String? name})? extractSubscriptionUrl(String rawText) {
    final trimmed = rawText.replaceFirst('\uFEFF', '').trim();
    if (trimmed.isEmpty) return null;
    if (_proxySchemePattern.hasMatch(trimmed)) return null;
    if (RegExp(r'^proxies\s*:', multiLine: true).hasMatch(trimmed)) return null;
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) return null;

    // Shadowrocket / v2rayNG subscription share URI: sub://base64(url)#name
    final subMatch = RegExp(r'sub://([^\s#]+)(?:#([^\r\n]+))?', caseSensitive: false).firstMatch(trimmed);
    if (subMatch != null) {
      final decoded = decodeFlexibleBase64(subMatch.group(1)!)?.trim();
      if (decoded != null && (decoded.startsWith('http://') || decoded.startsWith('https://'))) {
        final name = subMatch.group(2) != null ? safeUriDecode(subMatch.group(2)!).trim() : null;
        return (url: decoded, name: (name == null || name.isEmpty) ? null : name);
      }
    }

    // Single HTTP(S) subscription URL (even when wrapped in short Chinese text/spaces).
    final urlMatches = RegExp(r'https?://[^\s<>"]+', caseSensitive: false).allMatches(trimmed).toList();
    if (urlMatches.length == 1 && trimmed.length <= 2048) {
      final candidate = urlMatches.first.group(0)!.replaceAll(RegExp(r'[),.;。，；]+$'), '');
      final uri = Uri.tryParse(candidate);
      if (uri != null && uri.host.isNotEmpty) {
        // Distinguish a subscription URL from an explicit `http://user:pass@proxy:8080` node.
        final isExplicitHttpProxyNode = uri.hasPort && uri.userInfo.isNotEmpty && (uri.path.isEmpty || uri.path == '/');
        if (!isExplicitHttpProxyNode) {
          return (url: candidate, name: null);
        }
      }
    }
    return null;
  }

  /// Parses [rawPayload] using format auto-detection.
  static SubscriptionParseResult parse(String rawPayload, {String subscriptionId = ''}) {
    final trimmed = rawPayload.replaceFirst('\uFEFF', '').trim();
    if (trimmed.isEmpty) {
      return const SubscriptionParseResult(format: SubscriptionFormat.unknown, nodes: []);
    }

    // 1. JSON (sing-box, v2rayNG/Xray full JSON, or SIP008).
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      final jsonResult = SingBoxJsonParser.parse(trimmed, subscriptionId: subscriptionId);
      if (jsonResult.format != SubscriptionFormat.unknown &&
          (jsonResult.nodes.isNotEmpty || jsonResult.announcements.isNotEmpty)) {
        return SubscriptionParseResult(
          format: jsonResult.format,
          nodes: jsonResult.nodes.take(maxNodesPerSubscription).toList(),
          announcements: jsonResult.announcements,
        );
      }
    }

    // 2. Clash / Mihomo YAML.
    if (RegExp(r'^proxies\s*:', multiLine: true).hasMatch(trimmed)) {
      final yamlResult = ClashYamlParser.parse(trimmed, subscriptionId: subscriptionId);
      if (yamlResult.nodes.isNotEmpty || yamlResult.announcements.isNotEmpty) {
        return SubscriptionParseResult(
          format: SubscriptionFormat.clashYaml,
          nodes: yamlResult.nodes.take(maxNodesPerSubscription).toList(),
          announcements: yamlResult.announcements,
          groupNames: yamlResult.groupNames,
        );
      }
    }

    // 3. Plain URI list (including pasted text with mixed commentary lines).
    if (_looksLikeUriList(trimmed)) {
      final uriRes = _parseUriLines(trimmed, SubscriptionFormat.uriList, subscriptionId);
      if (uriRes.nodes.isNotEmpty || uriRes.announcements.isNotEmpty) return uriRes;
    }

    // 4. Base64-wrapped v2rayN / v2rayNG / Shadowrocket subscription (supports double-Base64).
    var current = trimmed;
    for (var depth = 0; depth < 2; depth++) {
      final decoded = decodeFlexibleBase64(current);
      if (decoded == null || decoded.trim().isEmpty || decoded.trim() == current) break;
      final inner = decoded.replaceFirst('\uFEFF', '').trim();
      if (inner.startsWith('{') || inner.startsWith('[')) {
        final nestedJson = SingBoxJsonParser.parse(inner, subscriptionId: subscriptionId);
        if (nestedJson.format != SubscriptionFormat.unknown &&
            (nestedJson.nodes.isNotEmpty || nestedJson.announcements.isNotEmpty)) {
          return SubscriptionParseResult(
            format: nestedJson.format,
            nodes: nestedJson.nodes.take(maxNodesPerSubscription).toList(),
            announcements: nestedJson.announcements,
          );
        }
      }
      if (RegExp(r'^proxies\s*:', multiLine: true).hasMatch(inner)) {
        final nestedYaml = ClashYamlParser.parse(inner, subscriptionId: subscriptionId);
        if (nestedYaml.nodes.isNotEmpty || nestedYaml.announcements.isNotEmpty) {
          return SubscriptionParseResult(
            format: SubscriptionFormat.clashYaml,
            nodes: nestedYaml.nodes.take(maxNodesPerSubscription).toList(),
            announcements: nestedYaml.announcements,
            groupNames: nestedYaml.groupNames,
          );
        }
      }
      final uriRes = _parseUriLines(inner, SubscriptionFormat.v2rayBase64, subscriptionId);
      if (uriRes.nodes.isNotEmpty || uriRes.announcements.isNotEmpty) return uriRes;
      current = inner;
    }

    return const SubscriptionParseResult(format: SubscriptionFormat.unknown, nodes: []);
  }

  /// Parses a provider `Subscription-Userinfo` header into [SubscriptionUserInfo].
  static SubscriptionUserInfo? parseUserInfoHeader(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    var upload = 0;
    var download = 0;
    var total = 0;
    int? expire;
    var found = false;
    for (final part in header.split(';')) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final key = part.substring(0, eq).trim().toLowerCase();
      final val = int.tryParse(part.substring(eq + 1).trim());
      if (val == null) continue;
      found = true;
      switch (key) {
        case 'upload':
          upload = val;
        case 'download':
          download = val;
        case 'total':
          total = val;
        case 'expire':
          expire = val;
      }
    }
    return found
        ? SubscriptionUserInfo(
            uploadBytes: upload,
            downloadBytes: download,
            totalBytes: total,
            expireEpochSeconds: expire,
          )
        : null;
  }

  static bool _looksLikeUriList(String text) {
    if (_proxySchemePattern.hasMatch(text)) return true;
    // Only treat `http(s)://` as proxy node lines when explicit `host:port` without long web path.
    return RegExp(r'^https?://[^/\s]+:\d+/?(?:#.*)?$', caseSensitive: false, multiLine: true).hasMatch(text);
  }

  static SubscriptionParseResult _parseUriLines(String text, SubscriptionFormat format, String subId) {
    final nodes = <ProxyNode>[];
    final announcements = <String>[];
    final seenIds = <String>{};
    var skipped = 0;

    for (final rawLine in text.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      // Extract share URI even if a line has leading label text before `vless://...`.
      final schemeMatch = _proxySchemePattern.firstMatch(line);
      final candidate = schemeMatch != null && schemeMatch.start > 0 ? line.substring(schemeMatch.start) : line;
      final parsed = UriNodeParser.parseLine(candidate, subscriptionId: subId);
      if (parsed == null) {
        skipped++;
        continue;
      }
      if (NodeRegionClassifier.isNoisePseudoNode(name: parsed.name, server: parsed.server, port: parsed.port)) {
        announcements.add(parsed.name);
        continue;
      }
      if (seenIds.add(parsed.id) && nodes.length < maxNodesPerSubscription) {
        nodes.add(parsed);
      }
    }
    return SubscriptionParseResult(format: format, nodes: nodes, announcements: announcements, skippedLines: skipped);
  }
}
