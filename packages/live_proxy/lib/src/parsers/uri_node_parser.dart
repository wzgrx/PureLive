import 'dart:convert';

import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';

part 'share_uri_encoder.dart';
part 'uri_node_protocols.dart';

/// Strips UTF-8 BOM and decodes standard, URL-safe, or percent-encoded Base64 strings.
String? decodeFlexibleBase64(String input) {
  var cleaned = input.replaceFirst('\uFEFF', '').trim();
  if (cleaned.isEmpty) return null;
  if (cleaned.contains('%')) {
    try {
      cleaned = Uri.decodeComponent(cleaned);
    } on Object {
      // Keep original string when % is literal.
    }
  }
  final compact = cleaned.replaceAll(RegExp(r'\s+'), '').replaceAll('-', '+').replaceAll('_', '/');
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

/// Safely percent-decodes [raw] without throwing `ArgumentError` on literal `%` (e.g. `50%`).
String safeUriDecode(String raw) {
  if (!raw.contains('%')) return raw;
  final safe = raw.replaceAllMapped(RegExp('%(?![0-9a-fA-F]{2})'), (_) => '%25');
  try {
    return Uri.decodeComponent(safe);
  } on Object {
    return raw;
  }
}

final class _RawProxyUri {
  const new({
    required this.scheme,
    required this.userInfo,
    required this.host,
    required this.port,
    required this.query,
    required this.fragment,
    this.portHopping,
  });

  final String scheme;
  final String userInfo;
  final String host;
  final int port;
  final Map<String, String> query;
  final String fragment;
  final String? portHopping;
}

/// Tolerantly parses proxy share URIs that violate strict RFC 3986 (raw spaces, `[`, `]`, `|`,
/// unescaped `%` in `#fragment` or `?query`, Hysteria2 port-hopping `443,20000-30000`, IPv6).
_RawProxyUri? _parseRawProxyUri(String line, {int defaultPort = 0}) {
  final schemeSep = line.indexOf('://');
  if (schemeSep <= 0) return null;
  final scheme = line.substring(0, schemeSep).toLowerCase();
  var rest = line.substring(schemeSep + 3).trim();
  if (rest.isEmpty) return null;

  var fragment = '';
  final hashIdx = rest.indexOf('#');
  if (hashIdx >= 0) {
    fragment = safeUriDecode(rest.substring(hashIdx + 1)).trim();
    rest = rest.substring(0, hashIdx);
  }

  final query = <String, String>{};
  final qIdx = rest.indexOf('?');
  if (qIdx >= 0) {
    final queryStr = rest.substring(qIdx + 1);
    rest = rest.substring(0, qIdx);
    for (final pair in queryStr.split('&')) {
      if (pair.isEmpty) continue;
      final eq = pair.indexOf('=');
      if (eq < 0) {
        query[safeUriDecode(pair).trim()] = '';
      } else {
        final k = safeUriDecode(pair.substring(0, eq)).trim();
        final v = safeUriDecode(pair.substring(eq + 1)).trim();
        if (k.isNotEmpty) query[k] = v;
      }
    }
  }

  final slashIdx = rest.indexOf('/');
  if (slashIdx >= 0) rest = rest.substring(0, slashIdx);

  var userInfo = '';
  var hostPort = rest;
  final atIdx = rest.lastIndexOf('@');
  if (atIdx >= 0) {
    userInfo = safeUriDecode(rest.substring(0, atIdx));
    hostPort = rest.substring(atIdx + 1);
  }

  String host;
  var portRaw = '';
  if (hostPort.startsWith('[')) {
    final endBracket = hostPort.indexOf(']');
    if (endBracket <= 1) return null;
    host = hostPort.substring(1, endBracket).trim();
    final after = hostPort.substring(endBracket + 1);
    if (after.startsWith(':')) portRaw = after.substring(1).trim();
  } else {
    final colonIdx = hostPort.lastIndexOf(':');
    if (colonIdx > 0) {
      host = hostPort.substring(0, colonIdx).trim();
      portRaw = hostPort.substring(colonIdx + 1).trim();
    } else {
      host = hostPort.trim();
    }
  }
  if (host.isEmpty) return null;

  String? portHopping;
  int port;
  if (portRaw.isEmpty) {
    port = defaultPort;
  } else if (portRaw.contains(',') || portRaw.contains('-')) {
    portHopping = portRaw;
    final firstNum = RegExp(r'\d+').firstMatch(portRaw)?.group(0);
    port = int.tryParse(firstNum ?? '') ?? defaultPort;
  } else {
    port = int.tryParse(portRaw) ?? defaultPort;
  }
  if (port <= 0 || port > 65535) return null;

  return _RawProxyUri(
    scheme: scheme,
    userInfo: userInfo,
    host: host,
    port: port,
    query: query,
    fragment: fragment,
    portHopping: portHopping,
  );
}

/// Parses individual proxy share URIs (`vless://`, `vmess://`, `trojan://`, `ss://`, `ssr://`,
/// `hysteria2://`, `hy2://`, `hysteria://`, `tuic://`, `anytls://`, `wireguard://`, `wg://`,
/// `http://`, `socks5://`).
abstract final class UriNodeParser {
  // Preserve client-specific options that the canonical model does not interpret.
  // The weak association expires with the node and is never serialized into settings.
  static final _originalLinks = Expando<String>();

  /// Exports a credential-bearing link for a supported node, or `null` for metadata-only entries.
  static String? encodeShareUri(ProxyNode node) => _originalLinks[node] ?? _encodeShareUri(node);

  /// Returns a parsed [ProxyNode] or `null` when [rawLine] is unsupported or malformed.
  static ProxyNode? parseLine(String rawLine, {String subscriptionId = '', bool allowLoopback = false}) {
    final line = rawLine.replaceFirst('\uFEFF', '').trim();
    if (line.isEmpty || line.startsWith('#')) return null;
    final schemeSep = line.indexOf('://');
    if (schemeSep <= 0) return null;
    final scheme = line.substring(0, schemeSep).toLowerCase();
    final node = switch (scheme) {
      'vless' => _parseVless(line, subscriptionId),
      'vmess' => _parseVmess(line, subscriptionId),
      'trojan' || 'anytls' => _parseTrojanOrAnyTls(line, subscriptionId, isAnyTls: scheme == 'anytls'),
      'ss' => _parseShadowsocks(line, subscriptionId),
      'ssr' => _parseShadowsocksR(line, subscriptionId),
      'hysteria2' || 'hy2' || 'hysteria' => _parseHysteria2(line, subscriptionId),
      'tuic' => _parseTuic(line, subscriptionId),
      'wireguard' || 'wg' => _parseWireGuard(line, subscriptionId),
      'http' || 'https' => _parseHttpOrSocks(line, ProxyProtocol.http, subscriptionId),
      'socks' || 'socks5' => _parseHttpOrSocks(line, ProxyProtocol.socks5, subscriptionId),
      _ => null,
    };
    if (node != null && const {'vless', 'vmess', 'trojan', 'ss', 'hysteria2', 'tuic'}.contains(scheme)) {
      _originalLinks[node] = line;
    }
    return node;
  }

  static ProxyNode? _parseVless(String line, String subId) {
    final u = _parseRawProxyUri(line, defaultPort: 443);
    if (u == null || u.userInfo.isEmpty) return null;
    final q = u.query;
    final name = _label(u);
    final security = (q['security'] ?? '').toLowerCase();
    final tls = security == 'tls' || security == 'reality' || security == 'xtls';
    final sni = q['sni'] ?? q['peer'];
    final path = q['path'] ?? q['serviceName'];
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.vless,
        server: u.host,
        port: u.port,
        sni: sni,
        path: path,
        credentialSeed: u.userInfo,
      ),
      name: name,
      protocol: ProxyProtocol.vless,
      server: u.host,
      port: u.port,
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
      credentials: {'uuid': u.userInfo},
    );
  }

  static ProxyNode? _parseVmess(String line, String subId) {
    final rawBody = line.substring('vmess://'.length).trim();
    if (rawBody.isEmpty) return null;
    // Strip optional trailing #fragment or ?query appended to Base64 vmess links.
    final hashIdx = rawBody.indexOf('#');
    final trailingName = hashIdx >= 0 ? safeUriDecode(rawBody.substring(hashIdx + 1)).trim() : '';
    final withoutHash = hashIdx >= 0 ? rawBody.substring(0, hashIdx) : rawBody;
    final qIdx = withoutHash.indexOf('?');
    final b64Candidate = qIdx >= 0 ? withoutHash.substring(0, qIdx) : withoutHash;

    final decoded = decodeFlexibleBase64(b64Candidate);
    if (decoded != null) {
      final cleanDecoded = decoded.replaceFirst('\uFEFF', '').trim();
      if (cleanDecoded.startsWith('{')) {
        try {
          final raw = jsonDecode(cleanDecoded);
          if (raw is Map<String, Object?>) {
            final server = (raw['add'] ?? '').toString().trim();
            final port = int.tryParse('${raw['port'] ?? ''}') ?? 0;
            final uuid = (raw['id'] ?? '').toString().trim();
            if (server.isNotEmpty && port > 0 && uuid.isNotEmpty) {
              final ps = (raw['ps'] ?? '').toString().trim();
              final name = ps.isNotEmpty ? ps : (trailingName.isNotEmpty ? trailingName : '$server:$port');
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
            }
          }
        } on FormatException {
          // Fall through to Shadowrocket / URI syntax.
        }
      } else if (cleanDecoded.contains('@') && cleanDecoded.contains(':')) {
        // Shadowrocket style: vmess://base64(method:uuid@host:port)?remarks=...
        final query = qIdx >= 0 ? withoutHash.substring(qIdx) : '';
        final fragment = trailingName.isEmpty ? '' : '#$trailingName';
        final rebuilt = 'vmess://$cleanDecoded$query$fragment';
        return _parseVmessUri(rebuilt, subId);
      }
    }
    return _parseVmessUri(line, subId);
  }

  static ProxyNode? _parseVmessUri(String line, String subId) {
    final u = _parseRawProxyUri(line, defaultPort: 443);
    if (u == null || u.userInfo.isEmpty) return null;
    final sep = u.userInfo.indexOf(':');
    final cipher = sep > 0 ? u.userInfo.substring(0, sep) : (u.query['encryption'] ?? 'auto');
    final uuid = sep > 0 ? u.userInfo.substring(sep + 1) : u.userInfo;
    if (uuid.isEmpty) return null;
    final q = u.query;
    final name = u.fragment.isNotEmpty
        ? u.fragment
        : ((q['remarks'] ?? '').isNotEmpty ? q['remarks']! : '${u.host}:${u.port}');
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.vmess,
        server: u.host,
        port: u.port,
        sni: q['sni'] ?? q['peer'],
        path: q['path'],
        credentialSeed: uuid,
      ),
      name: name,
      protocol: ProxyProtocol.vmess,
      server: u.host,
      port: u.port,
      regionCode: NodeRegionClassifier.inferRegion(name),
      subscriptionId: subId,
      tls: (q['security'] ?? q['tls'] ?? '').toLowerCase() == 'tls' || _isTruthy(q['tls']),
      sni: q['sni'] ?? q['peer'],
      network: (q['type'] ?? q['obfs'] ?? 'tcp').toLowerCase(),
      path: q['path'],
      hostHeader: q['host'] ?? q['obfsParam'],
      cipher: cipher,
      credentials: {'uuid': uuid, 'alterId': q['alterId'] ?? '0'},
    );
  }

  static ProxyNode? _parseTrojanOrAnyTls(String line, String subId, {required bool isAnyTls}) {
    final u = _parseRawProxyUri(line, defaultPort: 443);
    if (u == null || u.userInfo.isEmpty) return null;
    final q = u.query;
    final name = _label(u);
    final sni = q['sni'] ?? q['peer'];
    final path = q['path'] ?? q['serviceName'];
    return ProxyNode(
      id: NodeRegionClassifier.computeNodeId(
        protocol: ProxyProtocol.trojan,
        server: u.host,
        port: u.port,
        sni: sni,
        path: path,
        credentialSeed: u.userInfo,
      ),
      name: name,
      protocol: ProxyProtocol.trojan,
      server: u.host,
      port: u.port,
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
      credentials: {'password': u.userInfo, if (isAnyTls) 'variant': 'anytls'},
    );
  }
}
