import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';
import 'package:yaml/yaml.dart';

/// Extracts canonical [ProxyNode]s and announcements from Clash / Mihomo YAML configs.
///
/// Includes a resilient section-slicer & flow-map fallback so dirty airport YAML
/// (huge `rules:`, unquoted `@`/`:`/`%` in names, or tab indents) still parses cleanly.
abstract final class ClashYamlParser {
  /// Parses a Clash/Mihomo YAML payload into nodes and separated announcements.
  static ({List<ProxyNode> nodes, List<String> announcements, List<String> groupNames}) parse(
    String rawYaml, {
    String subscriptionId = '',
  }) {
    final clean = rawYaml.replaceFirst('\uFEFF', '');
    final strict = _tryStrictYaml(clean, subscriptionId);
    if (strict != null && (strict.nodes.isNotEmpty || strict.announcements.isNotEmpty)) {
      return strict;
    }

    // Fallback 1: Slice ONLY `proxies:` section (avoids broken `rules:` / `proxy-groups:` blocks).
    final sliced = _sliceTopLevelSection(clean, 'proxies');
    if (sliced != null) {
      final partial = _tryStrictYaml(sliced, subscriptionId);
      if (partial != null && (partial.nodes.isNotEmpty || partial.announcements.isNotEmpty)) {
        return (nodes: partial.nodes, announcements: partial.announcements, groupNames: strict?.groupNames ?? const []);
      }
      // Fallback 2: Tolerant line-by-line flow-map `{name: ..., type: ..., server: ..., port: ...}` extractor.
      final fallback = _parseTolerantProxyLines(sliced, subscriptionId);
      if (fallback.nodes.isNotEmpty || fallback.announcements.isNotEmpty) {
        return (
          nodes: fallback.nodes,
          announcements: fallback.announcements,
          groupNames: strict?.groupNames ?? const [],
        );
      }
    }

    return strict ?? (nodes: const [], announcements: const [], groupNames: const []);
  }

  static ({List<ProxyNode> nodes, List<String> announcements, List<String> groupNames})? _tryStrictYaml(
    String text,
    String subscriptionId,
  ) {
    final Object? doc;
    try {
      doc = loadYaml(text);
    } on YamlException {
      return null;
    }
    if (doc is! YamlMap) return null;
    final proxies = doc['proxies'];
    final groups = doc['proxy-groups'];
    final groupNames = <String>[];
    if (groups is YamlList) {
      for (final g in groups) {
        if (g is YamlMap && g['name'] is String) groupNames.add((g['name']! as String).trim());
      }
    }
    if (proxies is! YamlList) return (nodes: const [], announcements: const [], groupNames: groupNames);

    final nodes = <ProxyNode>[];
    final announcements = <String>[];
    final seenIds = <String>{};
    for (final entry in proxies) {
      if (entry is! Map<Object?, Object?>) continue;
      final parsed = _parseEntry(entry, subscriptionId);
      if (parsed == null) continue;
      if (NodeRegionClassifier.isNoisePseudoNode(name: parsed.name, server: parsed.server, port: parsed.port)) {
        announcements.add(parsed.name);
        continue;
      }
      if (seenIds.add(parsed.id)) nodes.add(parsed);
    }
    return (nodes: nodes, announcements: announcements, groupNames: groupNames);
  }

  static String? _sliceTopLevelSection(String yaml, String key) {
    final lines = yaml.split(RegExp(r'\r?\n'));
    final header = RegExp('^$key\\s*:\\s*(?:#.*)?\$');
    final nextTop = RegExp(r'^[A-Za-z0-9_-]+\s*:');
    var start = -1;
    for (var i = 0; i < lines.length; i++) {
      if (header.hasMatch(lines[i])) {
        start = i;
        break;
      }
    }
    if (start < 0) return null;
    final buf = StringBuffer()..writeln('proxies:');
    for (var i = start + 1; i < lines.length; i++) {
      final line = lines[i];
      if (line.isNotEmpty &&
          !line.startsWith(' ') &&
          !line.startsWith('\t') &&
          !line.startsWith('-') &&
          !line.startsWith('#') &&
          nextTop.hasMatch(line)) {
        break;
      }
      buf.writeln(line.replaceAll('\t', '  '));
    }
    return buf.toString();
  }

  static ({List<ProxyNode> nodes, List<String> announcements}) _parseTolerantProxyLines(String section, String subId) {
    final nodes = <ProxyNode>[];
    final announcements = <String>[];
    final seenIds = <String>{};

    for (final rawLine in section.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('-') || !line.contains('{') || !line.contains('}')) continue;
      final start = line.indexOf('{');
      final end = line.lastIndexOf('}');
      if (end <= start) continue;
      final map = _extractFlatFlowFields(line.substring(start + 1, end));
      final parsed = _parseEntry(map, subId);
      if (parsed == null) continue;
      if (NodeRegionClassifier.isNoisePseudoNode(name: parsed.name, server: parsed.server, port: parsed.port)) {
        announcements.add(parsed.name);
        continue;
      }
      if (seenIds.add(parsed.id)) nodes.add(parsed);
    }
    return (nodes: nodes, announcements: announcements);
  }

  static Map<String, Object?> _extractFlatFlowFields(String inner) {
    final out = <String, Object?>{};
    var depth = 0;
    String? quote;
    final parts = <String>[];
    var start = 0;
    for (var i = 0; i < inner.length; i++) {
      final ch = inner[i];
      if (quote != null) {
        if (ch == quote && (i == 0 || inner[i - 1] != r'\')) quote = null;
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == '{' || ch == '[') {
        depth++;
      } else if (ch == '}' || ch == ']') {
        if (depth > 0) depth--;
      } else if (ch == ',' && depth == 0) {
        parts.add(inner.substring(start, i));
        start = i + 1;
      }
    }
    parts.add(inner.substring(start));
    for (final part in parts) {
      final colon = part.indexOf(':');
      if (colon <= 0) continue;
      final k = _unquote(part.substring(0, colon));
      final v = _unquote(part.substring(colon + 1));
      if (k.isNotEmpty) out[k] = v == 'true' ? true : (v == 'false' ? false : v);
    }
    return out;
  }

  static String _unquote(String s) {
    final t = s.trim();
    if (t.length >= 2 && ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'")))) {
      return t.substring(1, t.length - 1).trim();
    }
    return t;
  }

  static ProxyNode? _parseEntry(Map<Object?, Object?> map, String subId) {
    final type = _str(map['type']).toLowerCase();
    final protocol = switch (type) {
      'vless' => ProxyProtocol.vless,
      'vmess' => ProxyProtocol.vmess,
      'trojan' || 'anytls' => ProxyProtocol.trojan,
      'ss' || 'shadowsocks' || 'ssr' => ProxyProtocol.shadowsocks,
      'hysteria2' || 'hy2' || 'hysteria' => ProxyProtocol.hysteria2,
      'tuic' => ProxyProtocol.tuic,
      'wireguard' => ProxyProtocol.wireguard,
      'http' => ProxyProtocol.http,
      'socks5' => ProxyProtocol.socks5,
      _ => null,
    };
    if (protocol == null) return null;
    final server = _str(map['server']);
    final port = _int(map['port']);
    if (server.isEmpty || port <= 0) return null;
    final name = _str(map['name']).isNotEmpty ? _str(map['name']) : '$server:$port';

    final wsOpts = map['ws-opts'] is Map<Object?, Object?> ? map['ws-opts']! as Map<Object?, Object?> : null;
    final grpcOpts = map['grpc-opts'] is Map<Object?, Object?> ? map['grpc-opts']! as Map<Object?, Object?> : null;
    final realityOpts = map['reality-opts'] is Map<Object?, Object?>
        ? map['reality-opts']! as Map<Object?, Object?>
        : null;

    final sni = _optStr(map['servername']) ?? _optStr(map['sni']);
    final path = _optStr(wsOpts?['path']) ?? _optStr(grpcOpts?['grpc-service-name']);
    String? hostHeader;
    if (wsOpts?['headers'] is Map<Object?, Object?>) {
      final headers = wsOpts!['headers']! as Map<Object?, Object?>;
      hostHeader = _optStr(headers['Host']) ?? _optStr(headers['host']);
    }

    final creds = <String, String>{};
    for (final key in const [
      'uuid',
      'password',
      'username',
      'private-key',
      'public-key',
      'obfs',
      'obfs-password',
      'congestion-control',
    ]) {
      final val = _optStr(map[key]);
      if (val != null) creds[_camel(key)] = val;
    }
    if (map['alterId'] != null) creds['alterId'] = '${_int(map['alterId'])}';

    final alpn = <String>[];
    if (map['alpn'] is List<Object?>) {
      for (final item in map['alpn']! as List<Object?>) {
        final s = _str(item);
        if (s.isNotEmpty) alpn.add(s);
      }
    }

    final credSeed = creds['uuid'] ?? creds['password'] ?? creds['publicKey'] ?? creds['username'] ?? '';
    final tls =
        map['tls'] == true ||
        protocol == ProxyProtocol.trojan ||
        protocol == ProxyProtocol.hysteria2 ||
        protocol == ProxyProtocol.tuic ||
        realityOpts != null;

    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: protocol,
        server: server,
        port: port,
        sni: sni,
        path: path,
        credentialSeed: credSeed,
      ),
      name: name,
      protocol: protocol,
      server: server,
      port: port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      tls: tls,
      sni: sni,
      allowInsecure: map['skip-cert-verify'] == true,
      network:
          _optStr(map['network'])?.toLowerCase() ??
          (protocol == ProxyProtocol.hysteria2 || protocol == ProxyProtocol.tuic ? 'quic' : 'tcp'),
      path: path,
      hostHeader: hostHeader,
      alpn: alpn,
      fingerprint: _optStr(map['client-fingerprint']) ?? _optStr(map['fingerprint']),
      realityPublicKey: _optStr(realityOpts?['public-key']),
      realityShortId: _optStr(realityOpts?['short-id']),
      flow: _optStr(map['flow']),
      cipher: _optStr(map['cipher']),
      credentials: creds,
      clashProxyName: name,
    );
  }

  static String _str(Object? v) => v == null ? '' : v.toString().trim();
  static String? _optStr(Object? v) {
    final s = _str(v);
    return s.isEmpty ? null : s;
  }

  static int _int(Object? v) => v is int ? v : (int.tryParse(_str(v)) ?? 0);

  static String _camel(String key) => switch (key) {
    'private-key' => 'privateKey',
    'public-key' => 'publicKey',
    'obfs-password' => 'obfsPassword',
    'congestion-control' => 'congestionControl',
    _ => key,
  };
}
