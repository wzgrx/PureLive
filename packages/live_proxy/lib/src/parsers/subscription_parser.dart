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

/// Auto-detects Clash YAML, sing-box JSON, SIP008 JSON, Base64 v2ray lists, and raw URI lists.
abstract final class SubscriptionParser {
  /// Maximum number of parsed nodes kept from a single subscription payload.
  static const int maxNodesPerSubscription = 2000;

  /// Parses [rawPayload] using format auto-detection.
  static SubscriptionParseResult parse(String rawPayload, {String subscriptionId = ''}) {
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) {
      return const SubscriptionParseResult(format: SubscriptionFormat.unknown, nodes: []);
    }

    // 1. JSON (sing-box or SIP008).
    if (trimmed.startsWith('{')) {
      final jsonResult = SingBoxJsonParser.parse(trimmed, subscriptionId: subscriptionId);
      if (jsonResult.format != SubscriptionFormat.unknown) {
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

    // 3. Plain URI list.
    if (_looksLikeUriList(trimmed)) {
      return _parseUriLines(trimmed, SubscriptionFormat.uriList, subscriptionId);
    }

    // 4. Base64-wrapped v2rayN / v2rayNG / Shadowrocket subscription.
    final decoded = decodeFlexibleBase64(trimmed);
    if (decoded != null && decoded.trim().isNotEmpty) {
      final inner = decoded.trim();
      if (inner.startsWith('{')) {
        final nestedJson = SingBoxJsonParser.parse(inner, subscriptionId: subscriptionId);
        if (nestedJson.format != SubscriptionFormat.unknown) {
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

  static bool _looksLikeUriList(String text) => RegExp(
    '^(?:vless|vmess|trojan|ss|hysteria2|hy2|tuic|wireguard|wg|socks5?|https?)://',
    caseSensitive: false,
    multiLine: true,
  ).hasMatch(text);

  static SubscriptionParseResult _parseUriLines(String text, SubscriptionFormat format, String subId) {
    final nodes = <ProxyNode>[];
    final announcements = <String>[];
    final seenIds = <String>{};
    var skipped = 0;

    for (final rawLine in text.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final parsed = UriNodeParser.parseLine(line, subscriptionId: subId);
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
