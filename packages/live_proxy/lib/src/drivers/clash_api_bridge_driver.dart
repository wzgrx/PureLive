part of 'proxy_core_driver.dart';

/// Zero-binary Clash / Mihomo / sing-box External Controller REST API bridge.
///
/// Discovers nodes via `GET /proxies`, runs real per-node URL-tests via
/// `GET /proxies/{name}/delay?url=...&timeout=...`, and switches the active
/// selector group via `PUT /proxies/{group}` without restarting the client.
class ClashApiBridgeDriver implements ProxyCoreDriver {
  /// Creates a Clash External Controller bridge driver.
  new({
    required this.apiBaseUrl,
    required this.proxyRoute,
    this.secret = '',
    this.selectorGroup = 'PROXY',
    this.bucketRoutes,
    this.bucketSelectors,
    this.probeRoute,
    this.probeSelector,
  });

  /// Dedicated mixed listeners for embedded routing.
  final Map<SiteRoutingBucket, HttpProxyRoute>? bucketRoutes;

  /// Dedicated selectors for embedded routing.
  final Map<SiteRoutingBucket, String>? bucketSelectors;

  /// Independent probe path, when available.
  final HttpProxyRoute? probeRoute;

  /// Selector attached to the independent probe path.
  final String? probeSelector;

  Future<void> _queue = Future.value();
  HttpClient? _downloadClient;

  /// Whether a speed test can leave all playback groups untouched.
  bool get hasIsolatedProbe => probeRoute != null && probeSelector != null;

  /// Resolves the controller tag for an imported or discovered node.
  String targetNameFor(ProxyNode node) => node.clashProxyName ?? (bucketSelectors == null ? node.name : node.id);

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
      _disposed || bucket == SiteRoutingBucket.domesticDirect ? null : bucketRoutes?[bucket] ?? proxyRoute;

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
    final targetName = targetNameFor(node);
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
    final group = bucketSelectors?[bucket] ?? selectorGroup;
    if (hasIsolatedProbe) return await _switch(group, targetNameFor(node));
    return await _serialized(() => _switch(group, targetNameFor(node)));
  }

  // Serialize across simultaneous room races. External switches also wait
  // for any temporary probe selection to be restored.
  Future<T> _serialized<T>(Future<T> Function() operation) {
    final next = _queue.then((_) => operation());
    _queue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<bool> _switch(String group, String targetName) async {
    try {
      final req = await _http
          .putUrl(_endpoint('/proxies/${Uri.encodeComponent(group)}'))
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

  /// Reads the currently active node name from the configured selector group
  /// without mutating [selectorGroup] or racing temporary probe switches.
  Future<String?> fetchActiveSelection({Duration timeout = const Duration(seconds: 2)}) {
    if (_disposed) return Future.value();
    Future<String?> read() async {
      if (_disposed) return null;
      try {
        final direct = await _current(selectorGroup, timeout);
        final trimmed = direct?.trim();
        return trimmed == null || trimmed.isEmpty ? null : trimmed;
      } on Object {
        return null;
      }
    }

    return hasIsolatedProbe ? read() : _serialized(read);
  }

  Future<String?> _current(String group, Duration timeout) async {
    final request = await _http.getUrl(_endpoint('/proxies/${Uri.encodeComponent(group)}')).timeout(timeout);
    _applyAuth(request);
    final response = await request.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(body);
    return decoded is Map<String, Object?> ? decoded['now'] as String? : null;
  }

  @override
  Future<int?> verifyNodeUnlock(String nodeName, Uri probeUrl, {Duration timeout = const Duration(seconds: 3)}) =>
      _serialized(() async {
        if (_disposed || !hasIsolatedProbe || !await _switch(probeSelector!, nodeName) || _disposed) return null;
        final client = HttpClient()..findProxy = (_) => probeRoute!.directive;
        _downloadClient = client;
        Future<int> head() async {
          final request = await client.openUrl('HEAD', probeUrl);
          request.followRedirects = false;
          final response = await request.close();
          return response.statusCode;
        }

        try {
          return await head().timeout(timeout);
        } on Object {
          return null;
        } finally {
          client.close(force: true);
          _downloadClient = null;
        }
      });

  @override
  Future<double?> measureNodeThroughputMbps(
    ProxyNode node, {
    Uri? speedUrl,
    Duration timeout = const Duration(seconds: 5),
  }) => _serialized(() async {
    if (_disposed) return null;
    final group = hasIsolatedProbe ? probeSelector! : selectorGroup;
    final route = hasIsolatedProbe ? probeRoute! : proxyRoute;
    String? previous;
    try {
      if (!hasIsolatedProbe) {
        previous = await _current(group, timeout);
        if (previous == null || previous.isEmpty || _disposed) return null;
      }
      if (!await _switch(group, targetNameFor(node)) || _disposed) return null;
      final urls = [
        speedUrl ?? Uri.parse('https://speed.cloudflare.com/__down?bytes=393216'),
        if (speedUrl == null) Uri.parse('https://cachefly.cachefly.net/100kb.test'),
      ];
      final budget = Stopwatch()..start();
      for (final url in urls) {
        if (_disposed || budget.elapsed >= timeout) break;
        final client = HttpClient()
          ..autoUncompress = false
          ..findProxy = (_) => route.directive;
        _downloadClient = client;
        try {
          final sample = await _download(client, url).timeout(timeout - budget.elapsed);
          if (sample != null) return sample;
        } on Object {
          // The next endpoint may still be reachable through this node.
        } finally {
          client.close(force: true);
          _downloadClient = null;
        }
      }
    } on Object {
      return null;
    } finally {
      if (previous != null && previous.isNotEmpty) await _switch(group, previous);
    }
    return null;
  });

  Future<double?> _download(HttpClient client, Uri url) async {
    const limit = 384 * 1024;
    final request = await client.getUrl(url);
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close();
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        response.headers.contentType?.mimeType == 'text/html') {
      return null;
    }
    var bytes = 0;
    final timer = Stopwatch()..start();
    await for (final chunk in response) {
      bytes += chunk.length;
      if (bytes >= limit) {
        bytes = limit;
        break;
      }
    }
    final ms = timer.elapsedMilliseconds;
    if (bytes < 16 * 1024 || ms < 20) return null;
    return bytes * 8.0 / (ms * 1000.0);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _downloadClient?.close(force: true);
    if (!hasIsolatedProbe) await _queue;
    _http.close(force: true);
  }
}
