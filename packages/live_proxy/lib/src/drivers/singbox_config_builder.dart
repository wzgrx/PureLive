import 'package:live_proxy/src/engine/site_routing_defaults.dart';
import 'package:live_proxy/src/models/proxy_node.dart';

/// Builds a deterministic, zero-TUN loopback-only `sing-box` JSON configuration
/// ready for Phase 3 embedded `libbox` / desktop sidecar execution.
///
/// Never emits a `tun` inbound so PureLive never collides with Android `VpnService`.
abstract final class SingBoxConfigBuilder {
  /// Builds the complete `sing-box` configuration map for [nodes] and per-bucket
  /// loopback ports [bucketPorts].
  static Map<String, Object?> buildLoopbackConfig({
    required List<ProxyNode> nodes,
    required Map<SiteRoutingBucket, int> bucketPorts,
    required int clashApiPort,
    required String clashApiSecret,
    int? probePort,
    Map<SiteRoutingBucket, String> initialSelections = const {},
  }) {
    final outbounds = <Map<String, Object?>>[
      {'type': 'direct', 'tag': 'direct'},
    ];
    final endpoints = <Map<String, Object?>>[];
    final nodeTags = <String>{};
    for (final node in nodes) {
      final isEndpoint = node.protocol == ProxyProtocol.wireguard;
      final converted = isEndpoint ? convertNodeToEndpoint(node) : convertNodeToOutbound(node);
      if (converted != null && nodeTags.add(node.id)) {
        (isEndpoint ? endpoints : outbounds).add(converted);
      }
    }

    final inbounds = <Map<String, Object?>>[];
    final routeRules = <Map<String, Object?>>[];
    void addSelector(String name, int port, [String? defaultNode]) {
      final inboundTag = 'in-$name';
      final selectorTag = 'sel-$name';
      inbounds.add({'type': 'mixed', 'tag': inboundTag, 'listen': '127.0.0.1', 'listen_port': port});
      outbounds.add({
        'type': 'selector',
        'tag': selectorTag,
        'outbounds': [...nodeTags, 'direct'],
        if (defaultNode != null && nodeTags.contains(defaultNode)) 'default': defaultNode,
      });
      routeRules.add({
        'inbound': [inboundTag],
        'outbound': selectorTag,
      });
    }

    for (final entry in bucketPorts.entries) {
      if (entry.key == SiteRoutingBucket.domesticDirect) continue;
      addSelector(entry.key.name, entry.value, initialSelections[entry.key]);
    }
    if (probePort != null) addSelector('probe', probePort);

    return {
      'dns': {
        'servers': [
          {'type': 'udp', 'tag': 'dns-direct', 'server': '223.5.5.5'},
          {'type': 'udp', 'tag': 'dns-fallback', 'server': '1.1.1.1'},
        ],
        'final': 'dns-direct',
      },
      'log': {'level': 'warn', 'timestamp': false},
      'experimental': {
        'clash_api': {'external_controller': '127.0.0.1:$clashApiPort', 'secret': clashApiSecret},
      },
      'inbounds': inbounds,
      'outbounds': outbounds,
      if (endpoints.isNotEmpty) 'endpoints': endpoints,
      'route': {'default_domain_resolver': 'dns-direct', 'rules': routeRules, 'final': 'direct'},
    };
  }

  /// Converts a WireGuard node with both keys into a `sing-box` endpoint.
  static Map<String, Object?>? convertNodeToEndpoint(ProxyNode node) {
    if (node.protocol != ProxyProtocol.wireguard) return null;
    final privateKey = node.credentials['privateKey']?.trim() ?? '';
    final publicKey = node.credentials['publicKey']?.trim() ?? '';
    if (privateKey.isEmpty || publicKey.isEmpty) return null;

    return {
      'type': 'wireguard',
      'tag': node.id,
      'address': [node.credentials['address'] ?? '10.0.0.2/32'],
      'private_key': privateKey,
      'peers': [
        {
          'address': node.server,
          'port': node.port,
          'public_key': publicKey,
          'allowed_ips': ['0.0.0.0/0', '::/0'],
        },
      ],
    };
  }

  /// Converts one canonical [ProxyNode] into a `sing-box` outbound JSON object.
  static Map<String, Object?>? convertNodeToOutbound(ProxyNode node) {
    final isAnyTls = node.credentials['variant'] == 'anytls';
    final tls = node.tls || isAnyTls
        ? <String, Object?>{
            'enabled': true,
            if (node.sni != null && node.sni!.isNotEmpty) 'server_name': node.sni,
            if (node.allowInsecure) 'insecure': true,
            if (node.alpn.isNotEmpty) 'alpn': node.alpn,
            if (node.fingerprint != null && node.fingerprint!.isNotEmpty)
              'utls': {'enabled': true, 'fingerprint': node.fingerprint},
            if (node.realityPublicKey != null && node.realityPublicKey!.isNotEmpty)
              'reality': {
                'enabled': true,
                'public_key': node.realityPublicKey,
                if (node.realityShortId != null) 'short_id': node.realityShortId,
              },
          }
        : null;

    final transport = switch (node.network) {
      'ws' => <String, Object?>{
        'type': 'ws',
        if (node.path != null) 'path': node.path,
        if (node.hostHeader != null) 'headers': {'Host': node.hostHeader},
      },
      'grpc' => <String, Object?>{'type': 'grpc', if (node.path != null) 'service_name': node.path},
      'httpupgrade' => <String, Object?>{
        'type': 'httpupgrade',
        if (node.path != null) 'path': node.path,
        if (node.hostHeader != null) 'host': node.hostHeader,
      },
      _ => null,
    };

    return switch (node.protocol) {
      ProxyProtocol.wireguard => null,
      _ when isAnyTls => {
        'type': 'anytls',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        'password': node.credentials['password'] ?? '',
        'tls': tls,
      },
      ProxyProtocol.vless => {
        'type': 'vless',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        'uuid': node.credentials['uuid'] ?? '',
        if (node.flow != null && node.flow!.isNotEmpty) 'flow': node.flow,
        'tls': ?tls,
        'transport': ?transport,
      },
      ProxyProtocol.vmess => {
        'type': 'vmess',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        'uuid': node.credentials['uuid'] ?? '',
        'security': node.cipher ?? 'auto',
        'alter_id': int.tryParse(node.credentials['alterId'] ?? '0') ?? 0,
        'tls': ?tls,
        'transport': ?transport,
      },
      ProxyProtocol.trojan => {
        'type': 'trojan',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        'password': node.credentials['password'] ?? '',
        'tls': ?tls,
        'transport': ?transport,
      },
      ProxyProtocol.shadowsocks => {
        'type': 'shadowsocks',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        'method': node.cipher ?? 'aes-256-gcm',
        'password': node.credentials['password'] ?? '',
      },
      ProxyProtocol.hysteria2 => {
        'type': 'hysteria2',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        'password': node.credentials['password'] ?? '',
        if (node.credentials['obfs'] != null)
          'obfs': {
            'type': node.credentials['obfs'],
            if (node.credentials['obfsPassword'] != null) 'password': node.credentials['obfsPassword'],
          },
        'tls': ?tls,
      },
      ProxyProtocol.tuic => {
        'type': 'tuic',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        'uuid': node.credentials['uuid'] ?? '',
        'password': node.credentials['password'] ?? '',
        if (node.credentials['congestionControl'] != null) 'congestion_control': node.credentials['congestionControl'],
        'tls': ?tls,
      },
      ProxyProtocol.http => {
        'type': 'http',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        if (node.credentials['username'] != null) 'username': node.credentials['username'],
        if (node.credentials['password'] != null) 'password': node.credentials['password'],
        'tls': ?tls,
      },
      ProxyProtocol.socks5 => {
        'type': 'socks',
        'tag': node.id,
        'server': node.server,
        'server_port': node.port,
        if (node.credentials['username'] != null) 'username': node.credentials['username'],
        if (node.credentials['password'] != null) 'password': node.credentials['password'],
      },
    };
  }
}
