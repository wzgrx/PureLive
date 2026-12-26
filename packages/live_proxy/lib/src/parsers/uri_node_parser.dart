import 'dart:convert';

import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';

/// Decodes standard or URL-safe Base64 strings with tolerant padding and whitespace.
String? decodeFlexibleBase64(String input) {
  final compact = input.replaceAll(RegExp(r'\s+'), '').replaceAll('-', '+').replaceAll('_', '/');
  if (compact.isEmpty) return null;
  final remainder = compact.length % 4;
  if (remainder == 1) return null;
  final padded = remainder == 0 ? compact : compact + '=' * (4 - remainder);
  try {
    return utf8.decode(base64.decode(padded), allowMalformed: true);
  } on FormatException {
    return null;
  }
}

/// Parses individual proxy share URIs (`vless://`, `vmess://`, `trojan://`, `ss://`,
/// `hysteria2://`, `hy2://`, `tuic://`, `wireguard://`, `wg://`, `http://`, `socks5://`).
abstract final class UriNodeParser {
  /// Returns a parsed [ProxyNode] or `null` when [rawLine] is unsupported or malformed.
  static ProxyNode? parseLine(String rawLine, {String subscriptionId = '', bool allowLoopback = false}) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) return null;
    final schemeSep = line.indexOf('://');
    if (schemeSep <= 0) return null;
    final scheme = line.substring(0, schemeSep).toLowerCase();
    return switch (scheme) {
      'vless' => _parseVless(line, subscriptionId, allowLoopback: allowLoopback),
      'vmess' => _parseVmess(line, subscriptionId, allowLoopback: allowLoopback),
      'trojan' => _parseTrojan(line, subscriptionId, allowLoopback: allowLoopback),
      'ss' => _parseShadowsocks(line, subscriptionId, allowLoopback: allowLoopback),
      'hysteria2' || 'hy2' => _parseHysteria2(line, subscriptionId, allowLoopback: allowLoopback),
      'tuic' => _parseTuic(line, subscriptionId, allowLoopback: allowLoopback),
      'wireguard' || 'wg' => _parseWireGuard(line, subscriptionId, allowLoopback: allowLoopback),
      'http' || 'https' => _parseHttpOrSocks(line, ProxyProtocol.http, subscriptionId, allowLoopback: allowLoopback),
      'socks' ||
      'socks5' => _parseHttpOrSocks(line, ProxyProtocol.socks5, subscriptionId, allowLoopback: allowLoopback),
      _ => null,
    };
  }

  static String _decodeFragment(Uri uri, String fallback) {
    if (uri.fragment.isEmpty) return fallback;
    try {
      final decoded = Uri.decodeComponent(uri.fragment).trim();
      return decoded.isEmpty ? fallback : decoded;
    } on Object {
      return uri.fragment.trim();
    }
  }

  static List<String> _splitAlpn(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    return raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  static bool _isTruthy(String? raw) => raw == '1' || raw?.toLowerCase() == 'true';

  static ProxyNode? _parseVless(String line, String subId, {required bool allowLoopback}) {
    final uri = Uri.tryParse(line);
    if (uri == null || uri.host.isEmpty || uri.port <= 0) return null;
    final uuid = Uri.decodeComponent(uri.userInfo);
    if (uuid.isEmpty) return null;
    final q = uri.queryParameters;
    final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
    final security = (q['security'] ?? '').toLowerCase();
    final tls = security == 'tls' || security == 'reality' || security == 'xtls';
    final sni = q['sni'] ?? q['peer'];
    final path = q['path'] ?? q['serviceName'];
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.vless,
        server: uri.host,
        port: uri.port,
        sni: sni,
        path: path,
        credentialSeed: uuid,
      ),
      name: name,
      protocol: ProxyProtocol.vless,
      server: uri.host,
      port: uri.port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      tls: tls,
      sni: sni,
      allowInsecure: _isTruthy(q['allowInsecure'] ?? q['insecure']),
      network: (q['type'] ?? 'tcp').toLowerCase(),
      path: path,
      hostHeader: q['host'],
      alpn: _splitAlpn(q['alpn']),
      fingerprint: q['fp'],
      realityPublicKey: q['pbk'],
      realityShortId: q['sid'],
      flow: q['flow'],
      cipher: q['encryption'] ?? 'none',
      credentials: {'uuid': uuid},
    );
  }

  static ProxyNode? _parseVmess(String line, String subId, {required bool allowLoopback}) {
    final body = line.substring('vmess://'.length).trim();
    if (body.isEmpty) return null;
    final decoded = decodeFlexibleBase64(body);
    if (decoded != null && decoded.trimLeft().startsWith('{')) {
      try {
        final raw = jsonDecode(decoded);
        if (raw is! Map<String, Object?>) return null;
        final server = (raw['add'] ?? '').toString().trim();
        final port = int.tryParse('${raw['port'] ?? ''}') ?? 0;
        final uuid = (raw['id'] ?? '').toString().trim();
        if (server.isEmpty || port <= 0 || uuid.isEmpty) return null;
        final name = (raw['ps']?.toString().trim().isNotEmpty ?? false) ? raw['ps'].toString().trim() : '$server:$port';
        final tls = (raw['tls'] ?? '').toString().toLowerCase() == 'tls';
        final sni = (raw['sni'] ?? '').toString().trim();
        final path = (raw['path'] ?? '').toString().trim();
        final hostHeader = (raw['host'] ?? '').toString().trim();
        final alterId = int.tryParse('${raw['aid'] ?? 0}') ?? 0;
        return ProxyNode(
          id: NodeRegionClassifier.computeNodeId(
            protocol: ProxyProtocol.vmess,
            server: server,
            port: port,
            sni: sni.isEmpty ? null : sni,
            path: path.isEmpty ? null : path,
            credentialSeed: uuid,
          ),
          name: name,
          protocol: ProxyProtocol.vmess,
          server: server,
          port: port,
          regionCode: NodeRegionClassifier.inferRegion(name),
          subscriptionId: subId,
          tls: tls,
          sni: sni.isEmpty ? null : sni,
          allowInsecure: _isTruthy(raw['skip-cert-verify']?.toString()),
          network: (raw['net'] ?? 'tcp').toString().toLowerCase(),
          path: path.isEmpty ? null : path,
          hostHeader: hostHeader.isEmpty ? null : hostHeader,
          alpn: _splitAlpn(raw['alpn']?.toString()),
          fingerprint: (raw['fp'] ?? '').toString().trim().isEmpty ? null : raw['fp'].toString().trim(),
          cipher: (raw['scy'] ?? 'auto').toString(),
          credentials: {'uuid': uuid, 'alterId': '$alterId'},
        );
      } on FormatException {
        return null;
      }
    }
    // URI-style fallback: vmess://uuid@host:port?...#name
    final uri = Uri.tryParse(line);
    if (uri == null || uri.host.isEmpty || uri.port <= 0) return null;
    final uuid = Uri.decodeComponent(uri.userInfo);
    if (uuid.isEmpty) return null;
    final q = uri.queryParameters;
    final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.vmess,
        server: uri.host,
        port: uri.port,
        sni: q['sni'],
        path: q['path'],
        credentialSeed: uuid,
      ),
      name: name,
      protocol: ProxyProtocol.vmess,
      server: uri.host,
      port: uri.port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      tls: (q['security'] ?? q['tls'] ?? '').toLowerCase() == 'tls',
      sni: q['sni'],
      network: (q['type'] ?? 'tcp').toLowerCase(),
      path: q['path'],
      hostHeader: q['host'],
      cipher: q['encryption'] ?? 'auto',
      credentials: {'uuid': uuid, 'alterId': '0'},
    );
  }

  static ProxyNode? _parseTrojan(String line, String subId, {required bool allowLoopback}) {
    final uri = Uri.tryParse(line);
    if (uri == null || uri.host.isEmpty || uri.port <= 0) return null;
    final password = Uri.decodeComponent(uri.userInfo);
    if (password.isEmpty) return null;
    final q = uri.queryParameters;
    final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
    final sni = q['sni'] ?? q['peer'];
    final path = q['path'] ?? q['serviceName'];
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.trojan,
        server: uri.host,
        port: uri.port,
        sni: sni,
        path: path,
        credentialSeed: password,
      ),
      name: name,
      protocol: ProxyProtocol.trojan,
      server: uri.host,
      port: uri.port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      tls: true,
      sni: sni,
      allowInsecure: _isTruthy(q['allowInsecure'] ?? q['insecure']),
      network: (q['type'] ?? 'tcp').toLowerCase(),
      path: path,
      hostHeader: q['host'],
      alpn: _splitAlpn(q['alpn']),
      fingerprint: q['fp'],
      realityPublicKey: q['pbk'],
      realityShortId: q['sid'],
      credentials: {'password': password},
    );
  }

  static ProxyNode? _parseShadowsocks(String line, String subId, {required bool allowLoopback}) {
    final raw = line.substring('ss://'.length).trim();
    if (raw.isEmpty) return null;
    final hashIdx = raw.indexOf('#');
    final fragment = hashIdx >= 0 ? raw.substring(hashIdx + 1) : '';
    final mainPart = hashIdx >= 0 ? raw.substring(0, hashIdx) : raw;
    final queryIdx = mainPart.indexOf('?');
    final authorityAndUser = queryIdx >= 0 ? mainPart.substring(0, queryIdx) : mainPart;

    String method;
    String password;
    String host;
    int port;

    if (authorityAndUser.contains('@')) {
      // SIP002: base64(method:password)@host:port or plaintext method:password@host:port
      final at = authorityAndUser.lastIndexOf('@');
      final userPart = authorityAndUser.substring(0, at);
      final hostPort = authorityAndUser.substring(at + 1);
      final decodedUser = userPart.contains(':')
          ? Uri.decodeComponent(userPart)
          : (decodeFlexibleBase64(userPart) ?? '');
      final colon = decodedUser.indexOf(':');
      if (colon <= 0) return null;
      method = decodedUser.substring(0, colon);
      password = decodedUser.substring(colon + 1);
      final parsedHost = Uri.tryParse('http://$hostPort');
      if (parsedHost == null || parsedHost.host.isEmpty || parsedHost.port <= 0) return null;
      host = parsedHost.host;
      port = parsedHost.port;
    } else {
      // Legacy ss://base64(method:password@host:port)
      final decoded = decodeFlexibleBase64(authorityAndUser);
      if (decoded == null || !decoded.contains('@')) return null;
      final at = decoded.lastIndexOf('@');
      final creds = decoded.substring(0, at);
      final hostPort = decoded.substring(at + 1);
      final colon = creds.indexOf(':');
      if (colon <= 0) return null;
      method = creds.substring(0, colon);
      password = creds.substring(colon + 1);
      final parsedHost = Uri.tryParse('http://$hostPort');
      if (parsedHost == null || parsedHost.host.isEmpty || parsedHost.port <= 0) return null;
      host = parsedHost.host;
      port = parsedHost.port;
    }

    String name;
    try {
      name = fragment.isEmpty ? '$host:$port' : Uri.decodeComponent(fragment).trim();
    } on Object {
      name = fragment.trim();
    }
    if (name.isEmpty) name = '$host:$port';
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.shadowsocks,
        server: host,
        port: port,
        credentialSeed: '$method:$password',
      ),
      name: name,
      protocol: ProxyProtocol.shadowsocks,
      server: host,
      port: port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      cipher: method,
      credentials: {'password': password},
    );
  }

  static ProxyNode? _parseHysteria2(String line, String subId, {required bool allowLoopback}) {
    final normalized = line.replaceFirst(RegExp('^hy2://', caseSensitive: false), 'hysteria2://');
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty || uri.port <= 0) return null;
    final auth = Uri.decodeComponent(uri.userInfo);
    if (auth.isEmpty) return null;
    final q = uri.queryParameters;
    final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
    final sni = q['sni'];
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.hysteria2,
        server: uri.host,
        port: uri.port,
        sni: sni,
        credentialSeed: auth,
      ),
      name: name,
      protocol: ProxyProtocol.hysteria2,
      server: uri.host,
      port: uri.port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      tls: true,
      sni: sni,
      allowInsecure: _isTruthy(q['insecure']),
      network: 'quic',
      alpn: _splitAlpn(q['alpn']),
      credentials: {
        'password': auth,
        if (q['obfs'] != null) 'obfs': q['obfs']!,
        if (q['obfs-password'] != null) 'obfsPassword': q['obfs-password']!,
        if (q['mport'] != null) 'mport': q['mport']!,
      },
    );
  }

  static ProxyNode? _parseTuic(String line, String subId, {required bool allowLoopback}) {
    final uri = Uri.tryParse(line);
    if (uri == null || uri.host.isEmpty || uri.port <= 0) return null;
    final userInfo = Uri.decodeComponent(uri.userInfo);
    final sep = userInfo.indexOf(':');
    final uuid = sep >= 0 ? userInfo.substring(0, sep) : userInfo;
    final password = sep >= 0 ? userInfo.substring(sep + 1) : '';
    if (uuid.isEmpty) return null;
    final q = uri.queryParameters;
    final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.tuic,
        server: uri.host,
        port: uri.port,
        sni: q['sni'],
        credentialSeed: '$uuid:$password',
      ),
      name: name,
      protocol: ProxyProtocol.tuic,
      server: uri.host,
      port: uri.port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      tls: true,
      sni: q['sni'],
      allowInsecure: _isTruthy(q['allow_insecure'] ?? q['insecure']),
      network: 'quic',
      alpn: _splitAlpn(q['alpn']),
      credentials: {
        'uuid': uuid,
        'password': password,
        if (q['congestion_control'] != null) 'congestionControl': q['congestion_control']!,
      },
    );
  }

  static ProxyNode? _parseWireGuard(String line, String subId, {required bool allowLoopback}) {
    final normalized = line.replaceFirst(RegExp('^wg://', caseSensitive: false), 'wireguard://');
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty || uri.port <= 0) return null;
    final privateKey = Uri.decodeComponent(uri.userInfo);
    final q = uri.queryParameters;
    final publicKey = q['publickey'] ?? q['peer_public_key'] ?? '';
    if (privateKey.isEmpty || publicKey.isEmpty) return null;
    final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.wireguard,
        server: uri.host,
        port: uri.port,
        credentialSeed: publicKey,
      ),
      name: name,
      protocol: ProxyProtocol.wireguard,
      server: uri.host,
      port: uri.port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      network: 'udp',
      credentials: {
        'privateKey': privateKey,
        'publicKey': publicKey,
        if (q['address'] != null) 'address': q['address']!,
        if (q['mtu'] != null) 'mtu': q['mtu']!,
        if (q['reserved'] != null) 'reserved': q['reserved']!,
      },
    );
  }

  static ProxyNode? _parseHttpOrSocks(
    String line,
    ProxyProtocol protocol,
    String subId, {
    required bool allowLoopback,
  }) {
    final uri = Uri.tryParse(line);
    if (uri == null || uri.host.isEmpty || uri.port <= 0) return null;
    final name = _decodeFragment(uri, '${uri.host}:${uri.port}');
    final userInfo = uri.userInfo.isEmpty ? '' : Uri.decodeComponent(uri.userInfo);
    final sep = userInfo.indexOf(':');
    final username = sep >= 0 ? userInfo.substring(0, sep) : userInfo;
    final password = sep >= 0 ? userInfo.substring(sep + 1) : '';
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: protocol,
        server: uri.host,
        port: uri.port,
        credentialSeed: username,
      ),
      name: name,
      protocol: protocol,
      server: uri.host,
      port: uri.port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      tls: uri.scheme.toLowerCase() == 'https',
      credentials: {if (username.isNotEmpty) 'username': username, if (password.isNotEmpty) 'password': password},
    );
  }
}
