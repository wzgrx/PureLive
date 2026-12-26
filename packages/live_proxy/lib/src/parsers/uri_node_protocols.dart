part of 'uri_node_parser.dart';

List<String> _splitAlpn(String? raw) => (raw == null || raw.trim().isEmpty)
    ? const []
    : raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

bool _isTruthy(String? raw) => raw == '1' || raw?.toLowerCase() == 'true';

String _label(_RawProxyUri u) => u.fragment.isNotEmpty ? u.fragment : '${u.host}:${u.port}';

ProxyNode? _parseShadowsocks(String line, String subId) {
  final raw = line.substring('ss://'.length).trim();
  if (raw.isEmpty) return null;
  final hashIdx = raw.indexOf('#');
  final fragment = hashIdx >= 0 ? safeUriDecode(raw.substring(hashIdx + 1)).trim() : '';
  final mainPart = hashIdx >= 0 ? raw.substring(0, hashIdx) : raw;
  final queryIdx = mainPart.indexOf('?');
  var authorityAndUser = queryIdx >= 0 ? mainPart.substring(0, queryIdx) : mainPart;
  final slashIdx = authorityAndUser.indexOf('/');
  if (slashIdx >= 0 && (!authorityAndUser.contains('@') || slashIdx > authorityAndUser.lastIndexOf('@'))) {
    authorityAndUser = authorityAndUser.substring(0, slashIdx);
  }

  String method;
  String password;
  String host;
  int port;

  if (authorityAndUser.contains('@')) {
    final at = authorityAndUser.lastIndexOf('@');
    final userPart = authorityAndUser.substring(0, at);
    final hostPort = authorityAndUser.substring(at + 1);
    final unescapedUser = safeUriDecode(userPart);
    final decodedUser = unescapedUser.contains(':') ? unescapedUser : (decodeFlexibleBase64(unescapedUser) ?? '');
    final colon = decodedUser.indexOf(':');
    if (colon <= 0) return null;
    method = decodedUser.substring(0, colon);
    password = decodedUser.substring(colon + 1);
    final hp = _parseRawProxyUri('ss://u@$hostPort');
    if (hp == null) return null;
    host = hp.host;
    port = hp.port;
  } else {
    final decoded = decodeFlexibleBase64(authorityAndUser);
    if (decoded == null || !decoded.contains('@')) return null;
    final at = decoded.lastIndexOf('@');
    final creds = decoded.substring(0, at);
    final hostPort = decoded.substring(at + 1);
    final colon = creds.indexOf(':');
    if (colon <= 0) return null;
    method = creds.substring(0, colon);
    password = creds.substring(colon + 1);
    final hp = _parseRawProxyUri('ss://u@$hostPort');
    if (hp == null) return null;
    host = hp.host;
    port = hp.port;
  }

  final name = fragment.isNotEmpty ? fragment : '$host:$port';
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

ProxyNode? _parseShadowsocksR(String line, String subId) {
  final decoded = decodeFlexibleBase64(line.substring('ssr://'.length).trim());
  if (decoded == null) return null;
  final slashIdx = decoded.indexOf('/?');
  final main = slashIdx >= 0 ? decoded.substring(0, slashIdx) : decoded;
  final parts = main.split(':');
  if (parts.length < 6) return null;
  final host = parts[0].trim();
  final port = int.tryParse(parts[1].trim()) ?? 0;
  final method = parts[3].trim();
  final password = decodeFlexibleBase64(parts[5].trim()) ?? '';
  if (host.isEmpty || port <= 0 || method.isEmpty) return null;
  var name = '$host:$port';
  if (slashIdx >= 0) {
    for (final kv in decoded.substring(slashIdx + 2).split('&')) {
      if (kv.startsWith('remarks=')) {
        final r = decodeFlexibleBase64(kv.substring(8))?.trim();
        if (r != null && r.isNotEmpty) name = r;
      }
    }
  }
  return ProxyNode(
    id: NodeRegionClassifier.computeNodeId(
      protocol: ProxyProtocol.shadowsocks,
      server: host,
      port: port,
      credentialSeed: 'ssr:$method:$password',
    ),
    name: name,
    protocol: ProxyProtocol.shadowsocks,
    server: host,
    port: port,
    regionCode: NodeRegionClassifier.inferRegion(name),
    subscriptionId: subId,
    cipher: method,
    credentials: {'password': password, 'ssrProtocol': parts[2], 'obfs': parts[4]},
  );
}

ProxyNode? _parseHysteria2(String line, String subId) {
  final u = _parseRawProxyUri(line, defaultPort: 443);
  if (u == null) return null;
  final q = u.query;
  final auth = u.userInfo.isNotEmpty ? u.userInfo : (q['auth'] ?? '');
  if (auth.isEmpty) return null;
  final name = _label(u);
  final sni = q['sni'] ?? q['peer'];
  return ProxyNode(
    id: NodeRegionClassifier.computeNodeId(
      protocol: ProxyProtocol.hysteria2,
      server: u.host,
      port: u.port,
      sni: sni,
      credentialSeed: auth,
    ),
    name: name,
    protocol: ProxyProtocol.hysteria2,
    server: u.host,
    port: u.port,
    regionCode: NodeRegionClassifier.inferRegion(name),
    subscriptionId: subId,
    tls: true,
    sni: sni,
    allowInsecure: _isTruthy(q['insecure'] ?? q['allowInsecure']),
    network: 'quic',
    alpn: _splitAlpn(q['alpn']),
    credentials: {
      'password': auth,
      if (q['obfs'] != null) 'obfs': q['obfs']!,
      if (q['obfs-password'] != null) 'obfsPassword': q['obfs-password']!,
      if (q['mport'] != null || u.portHopping != null) 'mport': q['mport'] ?? u.portHopping!,
    },
  );
}

ProxyNode? _parseTuic(String line, String subId) {
  final u = _parseRawProxyUri(line, defaultPort: 443);
  if (u == null || u.userInfo.isEmpty) return null;
  final sep = u.userInfo.indexOf(':');
  final uuid = sep >= 0 ? u.userInfo.substring(0, sep) : u.userInfo;
  final password = sep >= 0 ? u.userInfo.substring(sep + 1) : '';
  if (uuid.isEmpty) return null;
  final q = u.query;
  final name = _label(u);
  return ProxyNode(
    id: NodeRegionClassifier.computeNodeId(
      protocol: ProxyProtocol.tuic,
      server: u.host,
      port: u.port,
      sni: q['sni'],
      credentialSeed: '$uuid:$password',
    ),
    name: name,
    protocol: ProxyProtocol.tuic,
    server: u.host,
    port: u.port,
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

ProxyNode? _parseWireGuard(String line, String subId) {
  final u = _parseRawProxyUri(line, defaultPort: 51820);
  if (u == null || u.userInfo.isEmpty) return null;
  final q = u.query;
  final publicKey = q['publickey'] ?? q['peer_public_key'] ?? '';
  if (publicKey.isEmpty) return null;
  final name = _label(u);
  return ProxyNode(
    id: NodeRegionClassifier.computeNodeId(
      protocol: ProxyProtocol.wireguard,
      server: u.host,
      port: u.port,
      credentialSeed: publicKey,
    ),
    name: name,
    protocol: ProxyProtocol.wireguard,
    server: u.host,
    port: u.port,
    regionCode: NodeRegionClassifier.inferRegion(name),
    subscriptionId: subId,
    network: 'udp',
    credentials: {
      'privateKey': u.userInfo,
      'publicKey': publicKey,
      if (q['address'] != null) 'address': q['address']!,
      if (q['mtu'] != null) 'mtu': q['mtu']!,
      if (q['reserved'] != null) 'reserved': q['reserved']!,
    },
  );
}

ProxyNode? _parseHttpOrSocks(String line, ProxyProtocol protocol, String subId) {
  final u = _parseRawProxyUri(line);
  if (u == null) return null;
  final name = _label(u);
  final sep = u.userInfo.indexOf(':');
  final username = sep >= 0 ? u.userInfo.substring(0, sep) : u.userInfo;
  final password = sep >= 0 ? u.userInfo.substring(sep + 1) : '';
  return ProxyNode(
    id: NodeRegionClassifier.computeNodeId(protocol: protocol, server: u.host, port: u.port, credentialSeed: username),
    name: name,
    protocol: protocol,
    server: u.host,
    port: u.port,
    regionCode: NodeRegionClassifier.inferRegion(name),
    subscriptionId: subId,
    tls: u.scheme == 'https',
    credentials: {if (username.isNotEmpty) 'username': username, if (password.isNotEmpty) 'password': password},
  );
}
