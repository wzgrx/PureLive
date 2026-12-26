part of 'proxy_core_driver.dart';

/// Zero-binary Clash / Mihomo / sing-box External Controller REST API bridge.
///
/// Discovers nodes via `GET /proxies`, runs real per-node URL-tests via
/// `GET /proxies/{name}/delay?url=...&timeout=...`, and switches the active
/// selector group via `PUT /proxies/{group}` without restarting the client.
final class ClashApiBridgeDriver implements ProxyCoreDriver {
  /// Creates a Clash External Controller bridge driver.
  new({required this.apiBaseUrl, required this.proxyRoute, this.secret = '', this.selectorGroup = 'PROXY'});

  /// External controller base URL (e.g. `http://127.0.0.1:9090`).
  final String apiBaseUrl;

  /// Data-plane local HTTP proxy port exposed by the same Clash/Mihomo core.
  final HttpProxyRoute proxyRoute;

  /// Optional Clash External Controller Bearer secret.
  final String secret;

  /// Active selector group name switched by `PUT /proxies/{group}`.
  String selectorGroup;

  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..findProxy = (_) => 'DIRECT';
  bool _disposed = false;

  @override
  ProxyDriverKind get kind => ProxyDriverKind.clashApiBridge;

  @override
  bool get isRunning => !_disposed;

  @override
  HttpProxyRoute? routeForBucket(SiteRoutingBucket bucket) =>
      _disposed || bucket == SiteRoutingBucket.domesticDirect ? null : proxyRoute;

  Uri _endpoint(String path, [Map<String, String>? query]) {
    final base = Uri.parse(apiBaseUrl.endsWith('/') ? apiBaseUrl.substring(0, apiBaseUrl.length - 1) : apiBaseUrl);
    return base.replace(path: '${base.path}$path', queryParameters: query);
  }

  void _applyAuth(HttpClientRequest req) {
    if (secret.trim().isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${secret.trim()}');
    }
  }

  /// Fetches selectable nodes and candidate selector group names from `GET /proxies`.
  Future<({List<ProxyNode> nodes, List<String> selectorGroups, String? activeSelection})> fetchProxies({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final req = await _http.getUrl(_endpoint('/proxies')).timeout(timeout);
    _applyAuth(req);
    final res = await req.close().timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      await res.drain<void>().timeout(timeout);
      throw HttpException('Clash API /proxies returned HTTP ${res.statusCode}');
    }
    final body = await res.transform(utf8.decoder).join().timeout(timeout);
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, Object?> || decoded['proxies'] is! Map<String, Object?>) {
      throw const FormatException('Clash API /proxies');
    }
    final proxiesMap = decoded['proxies']! as Map<String, Object?>;
    final selectorGroups = <String>[];
    final nodes = <ProxyNode>[];
    String? activeSelection;

    for (final entry in proxiesMap.entries) {
      final raw = entry.value;
      if (raw is! Map<String, Object?>) continue;
      final type = (raw['type'] ?? '').toString();
      final lowerType = type.toLowerCase();
      if (lowerType == 'selector') {
        selectorGroups.add(entry.key);
        if (entry.key == selectorGroup) {
          activeSelection = raw['now']?.toString();
        }
        continue;
      }
      if (const {
        'direct',
        'reject',
        'rejectdrop',
        'pass',
        'compatible',
        'urltest',
        'fallback',
        'loadbalance',
        'relay',
      }.contains(lowerType)) {
        continue;
      }
      final protocol = switch (lowerType) {
        'vless' => ProxyProtocol.vless,
        'vmess' => ProxyProtocol.vmess,
        'trojan' => ProxyProtocol.trojan,
        'shadowsocks' || 'ss' => ProxyProtocol.shadowsocks,
        'hysteria2' || 'hy2' => ProxyProtocol.hysteria2,
        'tuic' => ProxyProtocol.tuic,
        'wireguard' => ProxyProtocol.wireguard,
        'socks5' => ProxyProtocol.socks5,
        _ => ProxyProtocol.http,
      };
      final name = entry.key;
      if (NodeRegionClassifier.isNoisePseudoNode(
        name: name,
        server: proxyRoute.host,
        port: proxyRoute.port,
        allowLoopback: true,
      )) {
        continue;
      }
      nodes.add(
        ProxyNode(
          id: NodeRegionClassifier.computeNodeId(
            protocol: protocol,
            server: proxyRoute.host,
            port: proxyRoute.port,
            credentialSeed: 'clash:$name',
          ),
          name: name,
          protocol: protocol,
          server: proxyRoute.host,
          port: proxyRoute.port,
          regionCode: NodeRegionClassifier.inferRegion(name),
          clashProxyName: name,
        ),
      );
    }
    if (selectorGroups.isNotEmpty && !selectorGroups.contains(selectorGroup)) {
      selectorGroup = selectorGroups.first;
      final firstRaw = proxiesMap[selectorGroup];
      if (firstRaw is Map<String, Object?>) activeSelection = firstRaw['now']?.toString();
    }
    return (nodes: nodes, selectorGroups: selectorGroups, activeSelection: activeSelection);
  }

  @override
  Future<NodeProbeResult> probeNode(
    ProxyNode node, {
    required Uri probeUrl,
    String? site,
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final now = DateTime.now().toUtc();
    final targetName = node.clashProxyName ?? node.name;
    final uri = _endpoint('/proxies/${Uri.encodeComponent(targetName)}/delay', {
      'url': probeUrl.toString(),
      'timeout': '${timeout.inMilliseconds}',
    });
    try {
      final req = await _http.getUrl(uri).timeout(timeout + const Duration(milliseconds: 500));
      _applyAuth(req);
      final res = await req.close().timeout(timeout + const Duration(milliseconds: 500));
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return NodeProbeResult(
          nodeId: node.id,
          site: site,
          reachable: false,
          unlocked: false,
          httpStatus: res.statusCode,
          probedAt: DateTime.now().toUtc(),
          error: 'HTTP ${res.statusCode}',
        );
      }
      final parsed = jsonDecode(body);
      final delay = parsed is Map<String, Object?> ? (parsed['delay'] as num?)?.toInt() : null;
      final ok = delay != null && delay > 0;
      return NodeProbeResult(
        nodeId: node.id,
        site: site,
        reachable: ok,
        unlocked: ok,
        ttfbMs: ok ? delay : null,
        httpStatus: 200,
        probedAt: DateTime.now().toUtc(),
        error: ok ? null : 'zero delay',
      );
    } on Object catch (err) {
      return NodeProbeResult(
        nodeId: node.id,
        site: site,
        reachable: false,
        unlocked: false,
        probedAt: now,
        error: err.runtimeType.toString(),
      );
    }
  }

  @override
  Future<bool> selectNodeForBucket(SiteRoutingBucket bucket, ProxyNode node) async {
    if (_disposed || bucket == SiteRoutingBucket.domesticDirect) return false;
    final targetName = node.clashProxyName ?? node.name;
    try {
      final req = await _http
          .putUrl(_endpoint('/proxies/${Uri.encodeComponent(selectorGroup)}'))
          .timeout(const Duration(seconds: 3));
      _applyAuth(req);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'name': targetName}));
      final res = await req.close().timeout(const Duration(seconds: 3));
      await res.drain<void>().timeout(const Duration(seconds: 3));
      return res.statusCode >= 200 && res.statusCode < 300;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _http.close(force: true);
  }
}
