import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';
import 'package:yaml/yaml.dart';

/// Extracts canonical [ProxyNode]s and announcements from Clash / Mihomo YAML configs.
abstract final class ClashYamlParser {
  /// Parses a Clash/Mihomo YAML payload into nodes and separated announcements.
  static ({List<ProxyNode> nodes, List<String> announcements, List<String> groupNames}) parse(
    String rawYaml, {
    String subscriptionId = '',
  }) {
    final Object? doc;
    try {
      doc = loadYaml(rawYaml);
    } on YamlException {
      return (nodes: const [], announcements: const [], groupNames: const []);
    }
    if (doc is! YamlMap) return (nodes: const [], announcements: const [], groupNames: const []);
    final proxies = doc['proxies'];
    final groups = doc['proxy-groups'];
    final groupNames = <String>[];
    if (groups is YamlList) {
      for (final g in groups) {
        if (g is YamlMap && g['name'] is String) {
          groupNames.add((g['name']! as String).trim());
        }
      }
    }
    if (proxies is! YamlList) return (nodes: const [], announcements: const [], groupNames: groupNames);

    final nodes = <ProxyNode>[];
    final announcements = <String>[];
    final seenIds = <String>{};

    for (final entry in proxies) {
      if (entry is! YamlMap) continue;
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

  static ProxyNode? _parseEntry(YamlMap map, String subId) {
    final type = _str(map['type']).toLowerCase();
    final protocol = switch (type) {
      'vless' => ProxyProtocol.vless,
      'vmess' => ProxyProtocol.vmess,
      'trojan' => ProxyProtocol.trojan,
      'ss' || 'shadowsocks' => ProxyProtocol.shadowsocks,
      'hysteria2' || 'hy2' => ProxyProtocol.hysteria2,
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

    final wsOpts = map['ws-opts'] is YamlMap ? map['ws-opts']! as YamlMap : null;
    final grpcOpts = map['grpc-opts'] is YamlMap ? map['grpc-opts']! as YamlMap : null;
    final realityOpts = map['reality-opts'] is YamlMap ? map['reality-opts']! as YamlMap : null;

    final sni = _optStr(map['servername']) ?? _optStr(map['sni']);
    final path = _optStr(wsOpts?['path']) ?? _optStr(grpcOpts?['grpc-service-name']);
    String? hostHeader;
    if (wsOpts?['headers'] is YamlMap) {
      final headers = wsOpts!['headers']! as YamlMap;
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
    if (map['alpn'] is YamlList) {
      for (final item in map['alpn']! as YamlList) {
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
