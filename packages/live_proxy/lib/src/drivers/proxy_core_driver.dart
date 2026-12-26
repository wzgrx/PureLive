import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:live_net/live_net.dart';
import 'package:live_proxy/src/engine/site_routing_defaults.dart';
import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';
import 'package:meta/meta.dart';

/// Pluggable execution backend turning selected [ProxyNode]s into loopback [HttpProxyRoute]s.
abstract interface class ProxyCoreDriver {
  /// Backend kind.
  ProxyDriverKind get kind;

  /// Whether the driver currently exposes a usable local proxy endpoint.
  bool get isRunning;

  /// Probes [node] against [probeUrl] and returns real latency & unlock status.
  Future<NodeProbeResult> probeNode(
    ProxyNode node, {
    required Uri probeUrl,
    String? site,
    Duration timeout = const Duration(milliseconds: 2500),
  });

  /// Activates [node] for [bucket] (returns true when switch succeeded).
  Future<bool> selectNodeForBucket(SiteRoutingBucket bucket, ProxyNode node);

  /// Current local HTTP proxy route for [bucket], or `null` if unavailable.
  HttpProxyRoute? routeForBucket(SiteRoutingBucket bucket);

  /// Releases driver sockets or resources.
  Future<void> dispose();
}

/// Well-known local VPN software endpoint preset probed on `127.0.0.1`.
@immutable
final class LocalClientPreset {
  /// Creates a local client probe preset.
  const new({required this.name, required this.kind, required this.httpPort, this.socksPort, this.clashApiPort});

  /// Display name (e.g. `v2rayNG / v2rayN`).
  final String name;

  /// Driver kind best suited for this client.
  final ProxyDriverKind kind;

  /// Loopback HTTP proxy port.
  final int httpPort;

  /// Optional loopback SOCKS5 port.
  final int? socksPort;

  /// Optional Clash External Controller API port.
  final int? clashApiPort;
}

/// Discovered running local VPN/proxy client on `127.0.0.1`.
@immutable
final class LocalClientCandidate {
  /// Creates a discovery result.
  const new({
    required this.name,
    required this.kind,
    required this.host,
    required this.httpPort,
    required this.latencyMs,
    this.socksPort,
    this.clashApiUrl,
  });

  /// Client display name.
  final String name;

  /// Recommended driver kind.
  final ProxyDriverKind kind;

  /// Loopback host (`127.0.0.1`).
  final String host;

  /// Verified reachable local HTTP proxy port.
  final int httpPort;

  /// Optional SOCKS5 port.
  final int? socksPort;

  /// Optional verified Clash External Controller base URL.
  final String? clashApiUrl;

  /// Local TCP connect time in milliseconds.
  final int latencyMs;
}

/// Probes common local VPN client ports on `127.0.0.1` (`v2rayNG`, `Clash`, `Mihomo`, `sing-box`).
abstract final class LocalClientDiscovery {
  /// Default ports used by popular Android & desktop proxy clients.
  static const List<LocalClientPreset> defaultPresets = [
    LocalClientPreset(name: 'v2rayNG / v2rayN', kind: ProxyDriverKind.localRelay, httpPort: 10809, socksPort: 10808),
    LocalClientPreset(
      name: 'Clash Verge / Mihomo / FlClash',
      kind: ProxyDriverKind.clashApiBridge,
      httpPort: 7897,
      socksPort: 7897,
      clashApiPort: 9097,
    ),
    LocalClientPreset(
      name: 'Clash / Clash Meta',
      kind: ProxyDriverKind.clashApiBridge,
      httpPort: 7890,
      socksPort: 7891,
      clashApiPort: 9090,
    ),
    LocalClientPreset(
      name: 'sing-box / Nekobox',
      kind: ProxyDriverKind.clashApiBridge,
      httpPort: 2080,
      socksPort: 2081,
      clashApiPort: 9090,
    ),
  ];

  /// Scans [presets] concurrently on `127.0.0.1` and returns reachable local clients.
  static Future<List<LocalClientCandidate>> probe({
    List<LocalClientPreset> presets = defaultPresets,
    Duration timeout = const Duration(milliseconds: 350),
  }) async {
    final results = await Future.wait([for (final preset in presets) _probeOne(preset, timeout)]);
    return results.whereType<LocalClientCandidate>().toList();
  }

  static Future<LocalClientCandidate?> _probeOne(LocalClientPreset preset, Duration timeout) async {
    final sw = Stopwatch()..start();
    if (!await _canConnect('127.0.0.1', preset.httpPort, timeout)) return null;
    final latency = sw.elapsedMilliseconds;
    String? apiUrl;
    var kind = preset.kind;
    if (preset.clashApiPort != null && await _canConnect('127.0.0.1', preset.clashApiPort!, timeout)) {
      apiUrl = 'http://127.0.0.1:${preset.clashApiPort}';
    } else if (kind == ProxyDriverKind.clashApiBridge) {
      kind = ProxyDriverKind.localRelay;
    }
    return LocalClientCandidate(
      name: preset.name,
      kind: kind,
      host: '127.0.0.1',
      httpPort: preset.httpPort,
      socksPort: preset.socksPort,
      clashApiUrl: apiUrl,
      latencyMs: latency,
    );
  }

  static Future<bool> _canConnect(String host, int port, Duration timeout) async {
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      socket.destroy();
      return true;
    } on Object {
      return false;
    }
  }
}

/// Zero-binary local HTTP proxy relay driver (works directly with running `v2rayNG` `:10809`
/// or Clash mixed port `:7897` without requesting Android `VpnService`).
final class LocalRelayDriver implements ProxyCoreDriver {
  /// Creates a relay driver pointing at [route].
  new(this.route, {this.clientName = 'Local Proxy Relay'});

  /// Loopback proxy route (e.g. `HttpProxyRoute('127.0.0.1', 10809)`).
  final HttpProxyRoute route;

  /// Human-readable client label.
  final String clientName;

  bool _disposed = false;

  @override
  ProxyDriverKind get kind => ProxyDriverKind.localRelay;

  @override
  bool get isRunning => !_disposed;

  @override
  HttpProxyRoute? routeForBucket(SiteRoutingBucket bucket) =>
      _disposed || bucket == SiteRoutingBucket.domesticDirect ? null : route;

  @override
  Future<bool> selectNodeForBucket(SiteRoutingBucket bucket, ProxyNode node) async => !_disposed;

  @override
  Future<NodeProbeResult> probeNode(
    ProxyNode node, {
    required Uri probeUrl,
    String? site,
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final now = DateTime.now().toUtc();
    if (_disposed) {
      return NodeProbeResult(
        nodeId: node.id,
        site: site,
        reachable: false,
        unlocked: false,
        probedAt: now,
        error: 'disposed',
      );
    }
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..findProxy = (_) => route.directive;
    final sw = Stopwatch()..start();
    try {
      final req = await client.openUrl('HEAD', probeUrl).timeout(timeout);
      req.headers.set(HttpHeaders.userAgentHeader, 'PureLive/6.1');
      final res = await req.close().timeout(timeout);
      await res.drain<void>().timeout(timeout);
      final elapsed = sw.elapsedMilliseconds.clamp(1, 60000);
      final status = res.statusCode;
      final unlocked = status != 403 && status != 451 && status != 429 && status < 500;
      return NodeProbeResult(
        nodeId: node.id,
        site: site,
        reachable: true,
        unlocked: unlocked,
        ttfbMs: elapsed,
        httpStatus: status,
        probedAt: DateTime.now().toUtc(),
        error: unlocked ? null : 'HTTP $status',
      );
    } on Object catch (err) {
      return NodeProbeResult(
        nodeId: node.id,
        site: site,
        reachable: false,
        unlocked: false,
        probedAt: DateTime.now().toUtc(),
        error: err.runtimeType.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
  }
}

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
      throw HttpException('Clash API /proxies returned HTTP ${res.statusCode}');
    }
    final body = await res.transform(utf8.decoder).join().timeout(timeout);
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, Object?> || decoded['proxies'] is! Map<String, Object?>) {
      return (nodes: const <ProxyNode>[], selectorGroups: const <String>[], activeSelection: null);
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
      await res.drain<void>();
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
