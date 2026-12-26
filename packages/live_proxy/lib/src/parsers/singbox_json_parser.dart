import 'dart:convert';

import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';

/// Parses sing-box JSON (`outbounds` with `type:`), v2rayNG / Xray full JSON configs
/// (`outbounds` with `protocol:` + `settings.vnext`/`servers`), and SIP008 Shadowsocks JSON.
abstract final class SingBoxJsonParser {
  /// Parses a JSON subscription or exported config payload into canonical [ProxyNode]s.
  static ({SubscriptionFormat format, List<ProxyNode> nodes, List<String> announcements}) parse(
    String rawJson, {
    String subscriptionId = '',
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson.replaceFirst('\uFEFF', ''));
    } on FormatException {
      return (format: SubscriptionFormat.unknown, nodes: const [], announcements: const []);
    }
    if (decoded is List<Object?>) {
      final result = _parseOutbounds(decoded, subscriptionId);
      if (result.nodes.isNotEmpty || result.announcements.isNotEmpty) {
        return (format: SubscriptionFormat.singBoxJson, nodes: result.nodes, announcements: result.announcements);
      }
      return (format: SubscriptionFormat.unknown, nodes: const [], announcements: const []);
    }
    if (decoded is! Map<String, Object?>) {
      return (format: SubscriptionFormat.unknown, nodes: const [], announcements: const []);
    }
    if (decoded['outbounds'] is List<Object?>) {
      final result = _parseOutbounds(decoded['outbounds']! as List<Object?>, subscriptionId);
      return (format: SubscriptionFormat.singBoxJson, nodes: result.nodes, announcements: result.announcements);
    }
    if (decoded['servers'] is List<Object?>) {
      final result = _parseSip008Servers(decoded['servers']! as List<Object?>, subscriptionId);
      return (format: SubscriptionFormat.sip008Json, nodes: result.nodes, announcements: result.announcements);
    }
    return (format: SubscriptionFormat.unknown, nodes: const [], announcements: const []);
  }

  static ({List<ProxyNode> nodes, List<String> announcements}) _parseOutbounds(List<Object?> outbounds, String subId) {
    final nodes = <ProxyNode>[];
    final announcements = <String>[];
    final seenIds = <String>{};

    void record(ProxyNode? node) {
      if (node == null) return;
      if (NodeRegionClassifier.isNoisePseudoNode(name: node.name, server: node.server, port: node.port)) {
        announcements.add(node.name);
        return;
      }
      if (seenIds.add(node.id)) nodes.add(node);
    }

    for (final raw in outbounds) {
      if (raw is! Map<String, Object?>) continue;
      if (raw['type'] != null) {
        record(_parseSingBoxEntry(raw, subId));
      } else if (raw['protocol'] != null) {
        _parseXrayEntry(raw, subId).forEach(record);
      }
    }
    return (nodes: nodes, announcements: announcements);
  }

  static ProxyNode? _parseSingBoxEntry(Map<String, Object?> raw, String subId) {
    final type = (raw['type'] ?? '').toString().toLowerCase();
    final protocol = switch (type) {
      'vless' => ProxyProtocol.vless,
      'vmess' => ProxyProtocol.vmess,
      'trojan' || 'anytls' => ProxyProtocol.trojan,
      'shadowsocks' => ProxyProtocol.shadowsocks,
      'hysteria2' || 'hysteria' => ProxyProtocol.hysteria2,
      'tuic' => ProxyProtocol.tuic,
      'wireguard' => ProxyProtocol.wireguard,
      'http' => ProxyProtocol.http,
      'socks' => ProxyProtocol.socks5,
      _ => null,
    };
    if (protocol == null) return null;
    final server = (raw['server'] ?? '').toString().trim();
    final port = (raw['server_port'] as num?)?.toInt() ?? int.tryParse('${raw['server_port'] ?? ''}') ?? 0;
    if (server.isEmpty || port <= 0) return null;
    final name = (raw['tag'] ?? '').toString().trim().isNotEmpty ? raw['tag'].toString().trim() : '$server:$port';

    final tlsMap = raw['tls'] is Map<String, Object?> ? raw['tls']! as Map<String, Object?> : null;
    final realityMap = tlsMap?['reality'] is Map<String, Object?> ? tlsMap!['reality']! as Map<String, Object?> : null;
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

    return ProxyNode(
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
  }

  /// Parses v2rayNG / v2rayN / Xray `outbounds[]` entries (`protocol` + `settings.vnext`/`servers`).
  static List<ProxyNode> _parseXrayEntry(Map<String, Object?> raw, String subId) {
    final protoStr = (raw['protocol'] ?? '').toString().toLowerCase();
    final protocol = switch (protoStr) {
      'vless' => ProxyProtocol.vless,
      'vmess' => ProxyProtocol.vmess,
      'trojan' => ProxyProtocol.trojan,
      'shadowsocks' => ProxyProtocol.shadowsocks,
      'http' => ProxyProtocol.http,
      'socks' => ProxyProtocol.socks5,
      _ => null,
    };
    if (protocol == null) return const [];
    final settings = raw['settings'] is Map<String, Object?> ? raw['settings']! as Map<String, Object?> : null;
    if (settings == null) return const [];
    final stream = raw['streamSettings'] is Map<String, Object?>
        ? raw['streamSettings']! as Map<String, Object?>
        : null;
    final tag = (raw['tag'] ?? '').toString().trim();

    final security = (stream?['security'] ?? '').toString().toLowerCase();
    final tlsMap = stream?['tlsSettings'] is Map<String, Object?>
        ? stream!['tlsSettings']! as Map<String, Object?>
        : null;
    final realityMap = stream?['realitySettings'] is Map<String, Object?>
        ? stream!['realitySettings']! as Map<String, Object?>
        : null;
    final wsMap = stream?['wsSettings'] is Map<String, Object?> ? stream!['wsSettings']! as Map<String, Object?> : null;
    final grpcMap = stream?['grpcSettings'] is Map<String, Object?>
        ? stream!['grpcSettings']! as Map<String, Object?>
        : null;
    final sni = realityMap?['serverName']?.toString() ?? tlsMap?['serverName']?.toString();
    final path = wsMap?['path']?.toString() ?? grpcMap?['serviceName']?.toString();
    final wsHeaders = wsMap?['headers'] is Map<String, Object?> ? wsMap!['headers']! as Map<String, Object?> : null;
    final hostHeader = wsHeaders?['Host']?.toString() ?? wsHeaders?['host']?.toString();
    final network = (stream?['network'] ?? 'tcp').toString().toLowerCase();
    final tls = security == 'tls' || security == 'reality' || protocol == ProxyProtocol.trojan;

    final out = <ProxyNode>[];
    if (settings['vnext'] is List<Object?>) {
      for (final item in settings['vnext']! as List<Object?>) {
        if (item is! Map<String, Object?>) continue;
        final server = (item['address'] ?? '').toString().trim();
        final port = (item['port'] as num?)?.toInt() ?? int.tryParse('${item['port'] ?? ''}') ?? 0;
        final users = item['users'] is List<Object?> ? item['users']! as List<Object?> : const <Object?>[];
        final firstUser = users.isNotEmpty && users.first is Map<String, Object?>
            ? users.first! as Map<String, Object?>
            : null;
        final uuid = (firstUser?['id'] ?? '').toString().trim();
        if (server.isEmpty || port <= 0 || uuid.isEmpty) continue;
        final name = (tag.isNotEmpty && tag != 'proxy') ? tag : '$server:$port';
        out.add(
          ProxyNode(
            id: NodeRegionClassifier.computeNodeId(
              protocol: protocol,
              server: server,
              port: port,
              sni: sni,
              path: path,
              credentialSeed: uuid,
            ),
            name: name,
            protocol: protocol,
            server: server,
            port: port,
            regionCode: NodeRegionClassifier.inferRegion(name),
            subscriptionId: subId,
            tls: tls,
            sni: sni,
            allowInsecure: tlsMap?['allowInsecure'] == true,
            network: network,
            path: path,
            hostHeader: hostHeader,
            fingerprint: realityMap?['fingerprint']?.toString() ?? tlsMap?['fingerprint']?.toString(),
            realityPublicKey: realityMap?['publicKey']?.toString(),
            realityShortId: realityMap?['shortId']?.toString(),
            flow: firstUser?['flow']?.toString(),
            cipher: firstUser?['encryption']?.toString() ?? firstUser?['security']?.toString(),
            credentials: {'uuid': uuid},
          ),
        );
      }
    }
    if (settings['servers'] is List<Object?>) {
      for (final item in settings['servers']! as List<Object?>) {
        if (item is! Map<String, Object?>) continue;
        final server = (item['address'] ?? '').toString().trim();
        final port = (item['port'] as num?)?.toInt() ?? int.tryParse('${item['port'] ?? ''}') ?? 0;
        final password = (item['password'] ?? '').toString();
        final method = (item['method'] ?? '').toString();
        if (server.isEmpty || port <= 0) continue;
        final name = (tag.isNotEmpty && tag != 'proxy') ? tag : '$server:$port';
        out.add(
          ProxyNode(
            id: NodeRegionClassifier.computeNodeId(
              protocol: protocol,
              server: server,
              port: port,
              sni: sni,
              path: path,
              credentialSeed: '$method:$password',
            ),
            name: name,
            protocol: protocol,
            server: server,
            port: port,
            regionCode: NodeRegionClassifier.inferRegion(name),
            subscriptionId: subId,
            tls: tls,
            sni: sni,
            allowInsecure: tlsMap?['allowInsecure'] == true,
            network: network,
            path: path,
            hostHeader: hostHeader,
            cipher: method.isEmpty ? null : method,
            credentials: {if (password.isNotEmpty) 'password': password},
          ),
        );
      }
    }
    return out;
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
      final port = (raw['server_port'] as num?)?.toInt() ?? int.tryParse('${raw['server_port'] ?? ''}') ?? 0;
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
