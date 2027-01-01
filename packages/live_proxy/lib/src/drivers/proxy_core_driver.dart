import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:live_net/live_net.dart';
import 'package:live_proxy/src/engine/site_routing_defaults.dart';
import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:live_proxy/src/parsers/node_region_classifier.dart';
import 'package:meta/meta.dart';

part 'clash_api_bridge_driver.dart';

/// Serializes ownership of a process-wide native core, including its readiness check.
final class ProxyCoreLifecycle {
  Future<void> _opChain = Future.value();
  Object? _session;
  void Function()? _close;

  /// A disposed driver cannot stop a newer session.
  bool owns(Object session) => identical(_session, session);

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _opChain.then((_) => action());
    _opChain = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  void _release() {
    final close = _close;
    _close = null;
    _session = null;
    close?.call();
  }

  /// Release a previous core first and roll back any partially started core.
  Future<T> start<T>(Future<T> Function(Object) open, void Function() close) => _enqueue(() async {
    _release();
    final session = Object();
    _session = session;
    _close = close;
    try {
      return await open(session);
    } on Object {
      _release();
      rethrow;
    }
  });

  /// Queue shutdown behind any in-flight startup.
  Future<void> stop([Object? session]) => _enqueue(() async {
    if (session == null || owns(session)) _release();
  });
}

/// Pluggable execution backend turning selected [ProxyNode]s into loopback [HttpProxyRoute]s.
abstract interface class ProxyCoreDriver {
  /// Backend kind.
  ProxyDriverKind get kind;

  /// Whether the driver currently exposes a usable local proxy endpoint.
  bool get isRunning;

  /// Measures endpoint connectivity, or URL reachability when the backend supports it.
  Future<NodeProbeResult> probeNode(
    ProxyNode node, {
    required Uri probeUrl,
    String? site,
    Duration timeout = const Duration(milliseconds: 2500),
  });

  /// Real HTTP status through an isolated selector, or null if unavailable.
  Future<int?> verifyNodeUnlock(String nodeName, Uri probeUrl, {Duration timeout = const Duration(seconds: 3)});

  /// Returns sustained download Mbps, or null for an unsupported or invalid sample.
  Future<double?> measureNodeThroughputMbps(
    ProxyNode node, {
    Uri? speedUrl,
    Duration timeout = const Duration(seconds: 5),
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
    LocalClientPreset(
      name: 'v2rayNG (Mixed :10808)',
      kind: ProxyDriverKind.localRelay,
      httpPort: 10808,
      socksPort: 10808,
    ),
    LocalClientPreset(
      name: 'v2rayNG / v2rayN (:10809)',
      kind: ProxyDriverKind.localRelay,
      httpPort: 10809,
      socksPort: 10808,
    ),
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
  Future<int?> verifyNodeUnlock(String nodeName, Uri probeUrl, {Duration timeout = const Duration(seconds: 3)}) async =>
      null;

  @override
  Future<double?> measureNodeThroughputMbps(
    ProxyNode node, {
    Uri? speedUrl,
    Duration timeout = const Duration(seconds: 5),
  }) async => null;

  @override
  Future<bool> selectNodeForBucket(SiteRoutingBucket bucket, ProxyNode node) async => !_disposed;

  @override
  Future<NodeProbeResult> probeNode(
    ProxyNode node, {
    required Uri probeUrl,
    String? site,
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final host = node.server.trim().toLowerCase();
    if (!_disposed && host.isNotEmpty && host != '127.0.0.1' && host != 'localhost' && host != '::1') {
      return await _probeRemote(node, site, timeout);
    }
    return await probeThroughRelay(node.id, probeUrl, site: site, timeout: timeout);
  }

  /// Checks a URL through this relay independently of a subscription node's address.
  Future<NodeProbeResult> probeThroughRelay(
    String nodeId,
    Uri probeUrl, {
    required Duration timeout,
    String? site,
    HttpClient Function()? clientFactory,
  }) async {
    if (_disposed) {
      return NodeProbeResult(
        nodeId: nodeId,
        site: site,
        reachable: false,
        unlocked: false,
        probedAt: DateTime.now().toUtc(),
        error: 'disposed',
      );
    }
    final client = (clientFactory ?? HttpClient.new)()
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
        nodeId: nodeId,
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
        nodeId: nodeId,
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

  /// Checks the configured listener independently of remote node measurements.
  Future<bool> checkLocalRelayReachable({Duration timeout = const Duration(milliseconds: 500)}) async {
    if (_disposed) return false;
    final listening = await LocalClientDiscovery._canConnect(route.host, route.port, timeout);
    return listening && !_disposed;
  }

  // A timing-only handshake sends no credentials or HTTP requests. The synthetic
  // success status represents transport reachability, not a site unlock check.
  Future<NodeProbeResult> _probeRemote(ProxyNode node, String? site, Duration timeout) async {
    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(node.server, node.port, timeout: timeout);
      if (node.tls) {
        final handshake = SecureSocket.secure(socket, host: node.sni ?? node.server, onBadCertificate: (_) => true);
        socket = await handshake.timeout(
          timeout,
          onTimeout: () {
            // The TLS upgrade can outlive the timeout and take ownership of the socket.
            unawaited(handshake.then<void>((lateSocket) => lateSocket.destroy(), onError: (Object _) {}));
            throw TimeoutException('TLS', timeout);
          },
        );
      }
      return NodeProbeResult(
        nodeId: node.id,
        site: site,
        reachable: true,
        ttfbMs: sw.elapsedMilliseconds.clamp(1, 60000),
        httpStatus: 200,
        probedAt: DateTime.now().toUtc(),
      );
    } on Object catch (error) {
      final timedOut =
          error is TimeoutException ||
          (error is SocketException &&
              (error.message.toLowerCase().contains('timed out') ||
                  const {60, 110, 10060}.contains(error.osError?.errorCode) ||
                  sw.elapsed >= timeout));
      return NodeProbeResult(
        nodeId: node.id,
        site: site,
        reachable: false,
        unlocked: false,
        probedAt: DateTime.now().toUtc(),
        error: timedOut ? '连接超时' : '连接失败',
      );
    } finally {
      socket?.destroy();
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
  }
}
