import 'dart:convert';

import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';

/// Parses sing-box JSON (`outbounds:`) and SIP008 Shadowsocks JSON (`servers:`).
abstract final class SingBoxJsonParser {
  /// Parses a JSON subscription payload into canonical [ProxyNode]s and announcements.
  static ({SubscriptionFormat format, List<ProxyNode> nodes, List<String> announcements}) parse(
    String rawJson, {
    String subscriptionId = '',
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      return (format: SubscriptionFormat.unknown, nodes: const [], announcements: const []);
    }
    if (decoded is! Map<String, Object?>) {
      return (format: SubscriptionFormat.unknown, nodes: const [], announcements: const []);
    }
    if (decoded['outbounds'] is List<Object?>) {
      final result = _parseSingBoxOutbounds(decoded['outbounds']! as List<Object?>, subscriptionId);
      return (format: SubscriptionFormat.singBoxJson, nodes: result.nodes, announcements: result.announcements);
    }
    if (decoded['servers'] is List<Object?>) {
      final result = _parseSip008Servers(decoded['servers']! as List<Object?>, subscriptionId);
      return (format: SubscriptionFormat.sip008Json, nodes: result.nodes, announcements: result.announcements);
    }
    return (format: SubscriptionFormat.unknown, nodes: const [], announcements: const []);
  }

  static ({List<ProxyNode> nodes, List<String> announcements}) _parseSingBoxOutbounds(
    List<Object?> outbounds,
    String subId,
  ) {
    final nodes = <ProxyNode>[];
    final announcements = <String>[];
    final seenIds = <String>{};

    for (final raw in outbounds) {
      if (raw is! Map<String, Object?>) continue;
      final type = (raw['type'] ?? '').toString().toLowerCase();
      final protocol = switch (type) {
        'vless' => ProxyProtocol.vless,
        'vmess' => ProxyProtocol.vmess,
        'trojan' => ProxyProtocol.trojan,
        'shadowsocks' => ProxyProtocol.shadowsocks,
        'hysteria2' => ProxyProtocol.hysteria2,
        'tuic' => ProxyProtocol.tuic,
        'wireguard' => ProxyProtocol.wireguard,
        'http' => ProxyProtocol.http,
        'socks' => ProxyProtocol.socks5,
        _ => null,
      };
      if (protocol == null) continue;
      final server = (raw['server'] ?? '').toString().trim();
      final port = (raw['server_port'] as num?)?.toInt() ?? 0;
      if (server.isEmpty || port <= 0) continue;
      final name = (raw['tag'] ?? '').toString().trim().isNotEmpty ? raw['tag'].toString().trim() : '$server:$port';

      final tlsMap = raw['tls'] is Map<String, Object?> ? raw['tls']! as Map<String, Object?> : null;
      final realityMap = tlsMap?['reality'] is Map<String, Object?>
          ? tlsMap!['reality']! as Map<String, Object?>
          : null;
      final utlsMap = tlsMap?['utls'] is Map<String, Object?> ? tlsMap!['utls']! as Map<String, Object?> : null;
      final transportMap = raw['transport'] is Map<String, Object?> ? raw['transport']! as Map<String, Object?> : null;

      final sni = tlsMap?['server_name']?.toString();
      final path = transportMap?['path']?.toString() ?? transportMap?['service_name']?.toString();
      final creds = <String, String>{};
      for (final key in const ['uuid', 'password', 'username', 'private_key', 'peer_public_key']) {
        final v = raw[key]?.toString().trim();
        if (v != null && v.isNotEmpty) creds[key] = v;
      }
      final seed = creds['uuid'] ?? creds['password'] ?? creds['peer_public_key'] ?? creds['username'] ?? '';

      final node = ProxyNode(
        id: NodeRegionClassifier.computeNodeId(
          protocol: protocol,
          server: server,
          port: port,
          sni: sni,
          path: path,
          credentialSeed: seed,
        ),
        name: name,
        protocol: protocol,
        server: server,
        port: port,
        regionCode: NodeRegionClassifier.inferRegion(name),
        subscriptionId: subId,
        tls: tlsMap?['enabled'] == true,
        sni: sni,
        allowInsecure: tlsMap?['insecure'] == true,
        network: transportMap?['type']?.toString().toLowerCase() ?? 'tcp',
        path: path,
        alpn: (tlsMap?['alpn'] as List<Object?>?)?.whereType<String>().toList() ?? const [],
        fingerprint: utlsMap?['fingerprint']?.toString(),
        realityPublicKey: realityMap?['public_key']?.toString(),
        realityShortId: realityMap?['short_id']?.toString(),
        flow: raw['flow']?.toString(),
        cipher: raw['method']?.toString() ?? raw['security']?.toString(),
        credentials: creds,
      );

      if (NodeRegionClassifier.isNoisePseudoNode(name: node.name, server: node.server, port: node.port)) {
        announcements.add(node.name);
        continue;
      }
      if (seenIds.add(node.id)) nodes.add(node);
    }
    return (nodes: nodes, announcements: announcements);
  }

  static ({List<ProxyNode> nodes, List<String> announcements}) _parseSip008Servers(
    List<Object?> servers,
    String subId,
  ) {
    final nodes = <ProxyNode>[];
    final announcements = <String>[];
    final seenIds = <String>{};

    for (final raw in servers) {
      if (raw is! Map<String, Object?>) continue;
      final server = (raw['server'] ?? '').toString().trim();
      final port = (raw['server_port'] as num?)?.toInt() ?? 0;
      final password = (raw['password'] ?? '').toString();
      final method = (raw['method'] ?? '').toString();
      if (server.isEmpty || port <= 0 || password.isEmpty || method.isEmpty) continue;
      final remarks = (raw['remarks'] ?? '').toString().trim();
      final name = remarks.isNotEmpty ? remarks : '$server:$port';
      final node = ProxyNode(
        id: NodeRegionClassifier.computeNodeId(
          protocol: ProxyProtocol.shadowsocks,
          server: server,
          port: port,
          credentialSeed: '$method:$password',
        ),
        name: name,
        protocol: ProxyProtocol.shadowsocks,
        server: server,
        port: port,
        regionCode: NodeRegionClassifier.inferRegion(name),
        subscriptionId: subId,
        cipher: method,
        credentials: {'password': password},
      );
      if (NodeRegionClassifier.isNoisePseudoNode(name: node.name, server: node.server, port: node.port)) {
        announcements.add(node.name);
        continue;
      }
      if (seenIds.add(node.id)) nodes.add(node);
    }
    return (nodes: nodes, announcements: announcements);
  }
}
