part of 'uri_node_parser.dart';

String? _encodeShareUri(ProxyNode node) {
  final server = node.server.trim();
  if (server.isEmpty || node.port < 1 || node.port > 65535) return null;
  final host = server.contains(':') && !server.startsWith('[') ? '[$server]' : server;
  final endpoint = '$host:${node.port}';
  final credentials = node.credentials;
  final uuid = credentials['uuid'] ?? '';
  final password = credentials['password'] ?? '';
  final tag = Uri.encodeComponent(node.name);
  final alpn = node.alpn.join(',');
  final tlsOptions = <String, String?>{'sni': node.sni, if (alpn.isNotEmpty) 'alpn': alpn};

  String link(String scheme, String userInfo, Map<String, String?> options) {
    // The tolerant URI reader decodes percent escapes literally, including '+'.
    final query = [
      for (final entry in options.entries)
        if (entry.value != null) '${entry.key}=${Uri.encodeComponent(entry.value!)}',
    ].join('&');
    final suffix = query.isEmpty ? '' : '?$query';
    return '$scheme://$userInfo@$endpoint$suffix#$tag';
  }

  switch (node.protocol) {
    case ProxyProtocol.vless:
    case ProxyProtocol.trojan:
      final vless = node.protocol == ProxyProtocol.vless;
      final user = vless ? uuid : password;
      if (user.isEmpty || credentials['variant'] == 'anytls') return null;
      final reality = node.realityPublicKey?.isNotEmpty ?? false;
      final security = reality ? 'reality' : (node.tls || !vless ? 'tls' : 'none');
      return link(node.protocol.name, Uri.encodeComponent(user), {
        'security': security,
        'type': node.network,
        if (vless) 'encryption': node.cipher ?? 'none',
        if (vless) 'flow': node.flow,
        ...tlsOptions,
        if (node.allowInsecure) 'allowInsecure': '1',
        'fp': node.fingerprint,
        'pbk': node.realityPublicKey,
        'sid': node.realityShortId,
        'host': node.hostHeader,
        if (node.network == 'grpc') 'serviceName': node.path else 'path': node.path,
      });
    case ProxyProtocol.vmess:
      if (uuid.isEmpty) return null;
      final profile = jsonEncode({
        'v': '2',
        'ps': node.name,
        'add': server,
        'port': '${node.port}',
        'id': uuid,
        'aid': credentials['alterId'] ?? '0',
        'scy': node.cipher ?? 'auto',
        'net': node.network,
        'type': 'none',
        'host': node.hostHeader ?? '',
        'path': node.path ?? '',
        'tls': node.tls ? 'tls' : '',
        'sni': node.sni ?? '',
        'alpn': alpn,
        'fp': node.fingerprint ?? '',
        if (node.allowInsecure) 'skip-cert-verify': true,
      });
      return 'vmess://${base64.encode(utf8.encode(profile))}';
    case ProxyProtocol.shadowsocks:
      final method = node.cipher ?? '';
      if (method.isEmpty || password.isEmpty || credentials.containsKey('ssrProtocol')) return null;
      final user = method.startsWith('2022-')
          ? '${Uri.encodeComponent(method)}:${Uri.encodeComponent(password)}'
          : base64Url.encode(utf8.encode('$method:$password')).replaceAll('=', '');
      return 'ss://$user@$endpoint#$tag';
    case ProxyProtocol.hysteria2:
      if (password.isEmpty) return null;
      return link('hysteria2', Uri.encodeComponent(password), {
        ...tlsOptions,
        if (node.allowInsecure) 'insecure': '1',
        'obfs': credentials['obfs'],
        'obfs-password': credentials['obfsPassword'],
        'mport': credentials['mport'],
      });
    case ProxyProtocol.tuic:
      if (uuid.isEmpty || password.isEmpty) return null;
      return link('tuic', '${Uri.encodeComponent(uuid)}:${Uri.encodeComponent(password)}', {
        ...tlsOptions,
        if (node.allowInsecure) 'allow_insecure': '1',
        'congestion_control': credentials['congestionControl'],
      });
    case ProxyProtocol.wireguard:
    case ProxyProtocol.http:
    case ProxyProtocol.socks5:
      return null;
  }
}
