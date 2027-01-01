import 'dart:io';

import 'package:live_net/live_net.dart';
import 'package:live_proxy/src/drivers/proxy_core_driver.dart';
import 'package:live_proxy/src/engine/site_routing_defaults.dart';
import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:meta/meta.dart';

/// A point-in-time view of the system's proxy settings.
@immutable
final class SystemProxySnapshot {
  /// Creates a snapshot from resolved settings.
  const new({
    HttpProxyRoute? httpRoute,
    HttpProxyRoute? httpProxyRoute,
    HttpProxyRoute? httpsProxyRoute,
    this.socksOnlyEndpoint,
    this.unsupportedTlsProxyEndpoint,
    this.bypassRules = const [],
    this.source = 'none',
  }) : httpProxyRoute = httpProxyRoute ?? httpRoute,
       httpsProxyRoute = httpsProxyRoute ?? httpRoute;

  /// No enabled proxy.
  static const none = SystemProxySnapshot();

  /// HTTP proxy endpoint for `http://` / `ws://` destinations.
  final HttpProxyRoute? httpProxyRoute;

  /// HTTP CONNECT proxy endpoint for `https://` / `wss://` destinations.
  final HttpProxyRoute? httpsProxyRoute;

  /// Primary display/fallback HTTP proxy endpoint (`https` preferred over `http`).
  HttpProxyRoute? get httpRoute => httpsProxyRoute ?? httpProxyRoute;

  /// Diagnostic endpoint when only SOCKS is configured.
  final String? socksOnlyEndpoint;

  /// Diagnostic endpoint when the proxy server itself requires `https://` TLS transport.
  final String? unsupportedTlsProxyEndpoint;

  /// Hosts and patterns routed directly by the OS.
  final List<String> bypassRules;

  /// Origin of the settings.
  final String source;

  /// Whether the system has at least one usable HTTP/CONNECT proxy route.
  bool get hasUsableHttpProxy => httpsProxyRoute != null || httpProxyRoute != null;

  /// Whether the proxy requires a SOCKS client.
  bool get isSocksOnly => !hasUsableHttpProxy && socksOnlyEndpoint != null;

  /// Whether any destination proxy requires TLS-to-proxy transport (`https://proxy:port`).
  bool get isUnsupportedTlsProxy => unsupportedTlsProxyEndpoint != null;

  /// Whether native OS settings configured an active HTTP, SOCKS or unsupported TLS proxy.
  bool get hasConfiguredProxy => hasUsableHttpProxy || isSocksOnly || isUnsupportedTlsProxy;

  /// Selects the scheme-matched HTTP proxy route, or null for bypassed/unconfigured destinations.
  HttpProxyRoute? routeForUri(Uri uri) {
    if (!hasUsableHttpProxy || bypassesHost(uri.host)) return null;
    return switch (uri.scheme.toLowerCase()) {
      'https' || 'wss' => httpsProxyRoute,
      'http' || 'ws' => httpProxyRoute,
      _ => httpRoute,
    };
  }

  /// Matches loopback, single-label names, domain suffixes and wildcard rules.
  bool bypassesHost(String host) {
    final name = host.trim().toLowerCase();
    if (const {'localhost', '127.0.0.1', '::1', '[::1]'}.contains(name)) return true;
    for (final raw in bypassRules) {
      final rule = raw.trim().toLowerCase();
      if (rule == name) return true;
      if (rule == '<local>' && !name.contains('.') && !name.contains(':')) return true;
      if (rule.startsWith('.') && (name == rule.substring(1) || name.endsWith(rule))) return true;
      if (rule.contains('*')) {
        final pattern = rule.split('*').map(RegExp.escape).join('.*');
        if (RegExp('^$pattern\$').hasMatch(name)) return true;
      }
    }
    return false;
  }
}

/// Parses platform settings without accessing the host OS.
abstract final class SystemProxyParser {
  /// Reads Windows Internet Settings values.
  static SystemProxySnapshot parseWindowsRegistry({
    required int? proxyEnable,
    required String? proxyServer,
    String? proxyOverride,
  }) {
    if (proxyEnable == null || proxyEnable == 0 || proxyServer == null || proxyServer.trim().isEmpty) {
      return SystemProxySnapshot.none;
    }
    String? shared;
    final servers = <String, String>{};
    for (final part in proxyServer.split(';')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final index = trimmed.indexOf('=');
      if (index < 0) {
        shared ??= trimmed;
        continue;
      }
      final key = trimmed.substring(0, index).trim().toLowerCase();
      final value = trimmed.substring(index + 1).trim();
      if (value.isEmpty) continue;
      servers[key] = key.startsWith('socks') && !value.contains('://') ? '$key://$value' : value;
    }
    return _resolve(
      'windows-registry',
      httpCandidates: [servers['http'], shared],
      httpsCandidates: [servers['https'], shared],
      fallbackCandidates: [
        for (final key in ['socks', 'socks4', 'socks5']) servers[key],
      ],
      rules: (proxyOverride ?? '').split(';'),
    );
  }

  /// Reads the dictionary printed by scutil --proxy.
  static SystemProxySnapshot parseMacOsScutil(String raw) {
    final fields = {
      for (final m in RegExp(r'^\s*(\w+)\s*:\s*(.+)$', multiLine: true).allMatches(raw)) m[1]!: m[2]!.trim(),
    };
    final exceptions = RegExp(r'ExceptionsList\s*:\s*<array>\s*\{([^}]*)\}').firstMatch(raw)?[1] ?? '';
    final rules = RegExp(r'\d+\s*:\s*(\S+)').allMatches(exceptions).map((m) => m[1]!);
    String? endpoint(String key, {String transportScheme = 'http'}) {
      if (fields['${key}Enable'] != '1') return null;
      final host = fields['${key}Proxy'] ?? '';
      final port = fields['${key}Port'] ?? '';
      final address = host.contains(':') && !host.startsWith('[') ? '[$host]' : host;
      return '$transportScheme://$address:$port';
    }

    return _resolve(
      'macos-scutil',
      httpCandidates: [endpoint('HTTP')],
      httpsCandidates: [endpoint('HTTPS')],
      fallbackCandidates: [endpoint('SOCKS', transportScheme: 'socks')],
      rules: rules,
    );
  }

  /// Reads HTTP, HTTPS and fallback proxy variables in priority order.
  static SystemProxySnapshot parseEnvironment(Map<String, String> env) => _resolve(
    'environment',
    httpCandidates: [env['HTTP_PROXY'], env['http_proxy'], env['ALL_PROXY'], env['all_proxy']],
    httpsCandidates: [env['HTTPS_PROXY'], env['https_proxy'], env['ALL_PROXY'], env['all_proxy']],
    fallbackCandidates: const [],
    rules: (env['NO_PROXY'] ?? env['no_proxy'] ?? '').split(','),
  );

  static SystemProxySnapshot _resolve(
    String source, {
    required List<String?> httpCandidates,
    required List<String?> httpsCandidates,
    required List<String?> fallbackCandidates,
    required Iterable<String> rules,
  }) {
    final bypass = List<String>.unmodifiable(rules.map((r) => r.trim()).where((r) => r.isNotEmpty));
    String? socks;
    String? tlsProxy;

    HttpProxyRoute? pickRoute(List<String?> candidates) {
      for (final raw in candidates.whereType<String>()) {
        final value = normalizeProxyHost(raw);
        if (value.isEmpty || value.contains(';')) continue;
        final separator = value.indexOf('://');
        final scheme = separator < 0 ? 'http' : value.substring(0, separator).toLowerCase();
        // Keep explicit schemes intact so https:// inherits default port 443 (and http:// inherits 80),
        // while bare host:port values still require an explicit port via authority-only parsing.
        final uri = Uri.tryParse(separator < 0 ? '//$value' : value);
        if (uri == null || uri.host.isEmpty) continue;
        final isSocksScheme = const {'socks', 'socks4', 'socks5'}.contains(scheme);
        final port = (separator >= 0 && !uri.hasPort && isSocksScheme) ? 1080 : uri.port;
        if (!isValidProxyPort(port)) continue;
        final formatted = uri.host.contains(':') ? '[${uri.host}]:$port' : '${uri.host}:$port';
        if (scheme == 'http') {
          return HttpProxyRoute(uri.host, port);
        }
        if (scheme == 'https') {
          // Never silently downgrade TLS-to-proxy (`https://proxy[:port]`) or fall back to plaintext.
          tlsProxy ??= 'https://$formatted';
          return null;
        }
        if (isSocksScheme) {
          socks ??= formatted;
          return null;
        }
      }
      return null;
    }

    final httpRoute = pickRoute(httpCandidates);
    final httpsRoute = pickRoute(httpsCandidates);
    final hasHttp = httpRoute != null || httpsRoute != null;
    if (!hasHttp) pickRoute(fallbackCandidates);
    if (!hasHttp && socks == null && tlsProxy == null) {
      return SystemProxySnapshot.none;
    }
    return SystemProxySnapshot(
      httpProxyRoute: httpRoute,
      httpsProxyRoute: httpsRoute,
      socksOnlyEndpoint: hasHttp ? null : socks,
      unsupportedTlsProxyEndpoint: tlsProxy,
      bypassRules: bypass,
      source: source,
    );
  }
}

/// Follows the latest system settings without starting a proxy core.
final class SystemProxyDriver implements ProxyCoreDriver {
  /// Reads a fresh snapshot for each routing decision.
  new({required this._readSnapshot, this._clientFactory});

  final SystemProxySnapshot Function() _readSnapshot;
  final HttpClient Function()? _clientFactory;
  bool _disposed = false;

  SystemProxySnapshot get _snapshot => _disposed ? SystemProxySnapshot.none : _readSnapshot();

  @override
  ProxyDriverKind get kind => ProxyDriverKind.systemProxy;

  @override
  bool get isRunning => _snapshot.hasUsableHttpProxy;

  @override
  HttpProxyRoute? routeForBucket(SiteRoutingBucket bucket) =>
      bucket == SiteRoutingBucket.domesticDirect ? null : _snapshot.httpRoute;

  /// Resolves the scheme-specific and bypass-aware route for [uri].
  HttpProxyRoute? routeForUri(SiteRoutingBucket bucket, Uri uri) =>
      bucket == SiteRoutingBucket.domesticDirect ? null : _snapshot.routeForUri(uri);

  @override
  Future<bool> selectNodeForBucket(SiteRoutingBucket bucket, ProxyNode node) async => isRunning;

  @override
  Future<NodeProbeResult> probeNode(
    ProxyNode node, {
    required Uri probeUrl,
    String? site,
    Duration timeout = const Duration(milliseconds: 2500),
  }) => _probe(node.id, probeUrl, timeout, site);

  Future<NodeProbeResult> _probe(String id, Uri url, Duration timeout, String? site) async {
    final route = _snapshot.routeForUri(url);
    if (route == null) {
      return NodeProbeResult(
        nodeId: id,
        site: site,
        reachable: false,
        unlocked: false,
        probedAt: DateTime.now().toUtc(),
        error: _disposed ? 'disposed' : 'No applicable HTTP proxy',
      );
    }
    return await LocalRelayDriver(route)
        .probeThroughRelay(id, url, timeout: timeout, site: site, clientFactory: _clientFactory);
  }

  @override
  Future<int?> verifyNodeUnlock(String nodeName, Uri probeUrl, {Duration timeout = const Duration(seconds: 3)}) async =>
      (await _probe(nodeName, probeUrl, timeout, null)).httpStatus;

  @override
  Future<double?> measureNodeThroughputMbps(
    ProxyNode node, {
    Uri? speedUrl,
    Duration timeout = const Duration(seconds: 5),
  }) async => null;

  @override
  Future<void> dispose() async {
    _disposed = true;
  }
}

/// Detects an active outer tunnel independently of HTTP proxy settings.
abstract final class OuterVpnDetector {
  static final _tunnel = RegExp(r'^(tun|tap|ppp|wg)\d+$|wireguard|sing-?box|clash|mihomo|wintun|v2ray');
  static final _utun = RegExp(r'^utun\d+$');

  /// Ignores macOS system tunnels and interfaces without a routable address.
  static bool hasActiveVpnInterface(
    Iterable<({String name, List<String> addresses})> interfaces, {
    bool isMacOs = false,
  }) {
    for (final interface in interfaces) {
      final name = interface.name.toLowerCase();
      if (!_tunnel.hasMatch(name) && (isMacOs || !_utun.hasMatch(name))) continue;
      for (final raw in interface.addresses) {
        final ip = InternetAddress.tryParse(raw.trim().split('%').first);
        if (ip != null && !ip.isLoopback && !ip.isLinkLocal) return true;
      }
    }
    return false;
  }

  /// Returns false when the platform does not expose network interfaces.
  static Future<bool> detectFromSystem({bool? isMacOs}) async {
    try {
      // Keep the OS query's address filters explicit.
      // ignore: avoid_redundant_argument_values
      final interfaces = await NetworkInterface.list(includeLoopback: false, includeLinkLocal: false);
      return hasActiveVpnInterface(
        interfaces.map((i) => (name: i.name, addresses: i.addresses.map((a) => a.address).toList())),
        isMacOs: isMacOs ?? Platform.isMacOS,
      );
    } on Object {
      return false;
    }
  }
}
