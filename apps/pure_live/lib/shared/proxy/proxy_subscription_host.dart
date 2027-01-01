import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_net/live_net.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/platforms.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/platform/embedded_singbox.dart';
import 'package:pure_live/platform/system_proxy_probe.dart';

part 'proxy_relay.dart';
part 'proxy_subscription_sources.dart';

/// Independent latency + throughput snapshot for one live platform, enforcing
/// separate expiry timestamps so periodic HEAD probes never extend stale speed TTLs.
@immutable
final class _SiteLiveMetric {
  const new({
    required this.epoch,
    required this.routeId,
    required this.viaProxy,
    this.latencyMs,
    this.latencyMeasuredAt,
    this.latencyOk = false,
    this.httpStatus,
    this.throughputKiBps,
    this.throughputMeasuredAt,
    this.throughputOk = false,
    this.throughputAttempted = false,
    this.throughputFromLiveStream = false,
  });

  final int epoch;
  final String routeId;
  final bool viaProxy;
  final int? latencyMs;
  final DateTime? latencyMeasuredAt;
  final bool latencyOk;
  final int? httpStatus;
  final int? throughputKiBps;
  final DateTime? throughputMeasuredAt;
  final bool throughputOk;
  final bool throughputAttempted;
  final bool throughputFromLiveStream;
}

/// Application-wide coordinator for VPN/proxy subscriptions, local client bridges
/// (`v2rayNG` / `Clash` / `Mihomo` / `sing-box`), per-platform split routing, and
/// live-stream-aware auto-best-node selection.
///
/// Strictly stores remote subscription URLs and Clash API secrets in [LiveStore.secrets]
/// (never in plaintext settings or logs) and keeps `ProxyRoutingMode.manual` as the
/// zero-overhead backward-compatible default.
final class ProxySubscriptionHost extends ChangeNotifier {
  /// Creates a host backed by [_store].
  new({
    required this._store,
    this._fetcher = const SubscriptionFetcher(),
    this.liveProbeOverride,
    this.systemProxyProbe,
    this.outerVpnProbe,
    EmbeddedSingBoxController? embeddedController,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _embedded = embeddedController ?? (_inFlutterTest ? null : EmbeddedSingBoxController()) {
    _selector = LiveNodeSelector(onFailover: _handleFailover, clock: _clock);
    proxyPolicy = SmartProxyPolicy(selector: _selector, isEnabled: () => _routingMode != ProxyRoutingMode.manual);
    _playbackPolicy = PlaybackProxyPolicy(_store.settings, smart: proxyPolicy);
    _hydrateFromStore();
  }

  final LiveStore _store;
  final SubscriptionFetcher _fetcher;
  final DateTime Function() _clock;
  late final LiveNodeSelector _selector;
  late final PlaybackProxyPolicy _playbackPolicy;

  /// Overrides native system proxy discovery.
  final Future<SystemProxySnapshot> Function()? systemProxyProbe;

  /// Overrides system tunnel detection.
  final Future<bool> Function()? outerVpnProbe;

  /// Optional deterministic probe override for unit/widget tests.
  /// Returns `httpStatus` (default 200 when ok) so tests can verify 4xx/5xx rejection cleanly.
  final Future<({int? latencyMs, int? speedKbps, bool ok, int? httpStatus})> Function(
    String site, {
    required bool measureSpeed,
    required ProxyRoute route,
  })?
  liveProbeOverride;

  /// Site-aware [ProxyPolicy] plugged into `SettingsProxyPolicy` & `PlaybackProxyPolicy`.
  late final SmartProxyPolicy proxyPolicy;

  ProxyRoutingMode _routingMode = ProxyRoutingMode.manual;
  List<ProxySubscription> _subscriptions = const [];
  List<ProxyNode> _nodes = const [];
  Map<String, SiteProxyRule> _siteRules = const {};
  List<LocalClientCandidate> _discoveredClients = const [];
  List<String> _clashGroups = const [];
  String _clashApiUrl = 'http://127.0.0.1:9090';
  String _clashGroup = 'PROXY';
  final EmbeddedSingBoxController? _embedded;
  List<ProxyNode> _embeddedNodes = const [];
  Future<void>? _embeddedStartup;
  String? _embeddedCoreError;
  int _configuredRelayPort = 10809;
  int _localRelayPort = 10809;
  NodeSelectionStrategy _selectionStrategy = NodeSelectionStrategy.balanced;
  bool _autoSelectBest = true;
  final Map<String, Future<void>> _selecting = {};
  bool _localRelayAlive = false;
  bool _apiLinked = false;
  bool _allowClashControl = false;
  SystemProxySnapshot _systemProxySnapshot = SystemProxySnapshot.none;
  bool _outerSystemVpnDetected = false;
  int _systemProbeGeneration = 0;
  bool _routeTranslation = false;
  bool _showRoomVpnBadge = true;
  bool _routeResolutionFailed = false;

  static const Duration _metricTtl = Duration(seconds: 90);
  int _routeEpoch = 0;
  DateTime? _lastRouteChangeAt;
  final Map<String, _SiteLiveMetric> _liveSiteMetrics = {};
  final Set<String> _seenThroughputKeys = {};
  final Map<String, Future<int?>> _inFlightProbes = {};
  final Set<HttpClient> _activeProbeClients = {};
  int _busyOps = 0;
  bool _statusIsError = false;
  String? _statusMessage;
  ProxyFailoverEvent? _lastFailover;
  bool _disposed = false;

  /// Underlying live node selector.
  LiveNodeSelector get selector => _selector;

  /// Active global routing mode.
  ProxyRoutingMode get routingMode => _routingMode;

  /// Current scoring preference for node selection.
  NodeSelectionStrategy get selectionStrategy => _selectionStrategy;

  /// Whether room entry should select a healthy node automatically.
  bool get autoSelectBest => _autoSelectBest;

  /// Whether subscription traffic uses the in-process controller.
  bool get embeddedCoreActive =>
      _routingMode == ProxyRoutingMode.subscription &&
      _selector.driver is ClashApiBridgeDriver &&
      _selector.driver!.isRunning;

  /// Last startup failure, without the subscription or credentials.
  String? get embeddedCoreError => _embeddedCoreError;

  /// Persists the default selection strategy.
  Future<void> setSelectionStrategy(NodeSelectionStrategy strategy) async {
    _selector.strategy = _selectionStrategy = strategy;
    await _persistSetting(Settings.proxySelectionStrategy, strategy.name);
    _safeNotify();
  }

  /// Enables automatic selection on room entry.
  Future<void> setAutoSelectBest(bool enabled) async {
    _selector.invalidateSelection();
    _autoSelectBest = enabled;
    await _persistSetting(Settings.proxyAutoSelectBest, enabled);
    _safeNotify();
  }

  /// Imported subscription profiles (non-secret metadata).
  List<ProxySubscription> get subscriptions => List.unmodifiable(_subscriptions);

  /// Parsed proxy nodes across enabled subscriptions or bridged Clash controller.
  List<ProxyNode> get nodes => List.unmodifiable(_nodes);

  /// Per-platform routing overrides keyed by lowercase site id.
  Map<String, SiteProxyRule> get siteRules => Map.unmodifiable(_siteRules);

  /// Last discovered running local VPN/proxy clients on `127.0.0.1`.
  List<LocalClientCandidate> get discoveredClients => List.unmodifiable(_discoveredClients);

  /// Available Clash selector groups discovered from the External Controller.
  List<String> get clashGroups => List.unmodifiable(_clashGroups);

  /// Configured Clash External Controller URL.
  String get clashApiUrl => _clashApiUrl;

  /// Configured Clash selector group name.
  String get clashGroup => _clashGroup;

  /// Configured local HTTP proxy port (v2rayNG `10809`, Clash `7897`, sing-box `2080`).
  int get localRelayPort => _localRelayPort;

  /// Whether the latest TCP check reached the configured loopback listener.
  bool get localRelayAlive => _localRelayAlive;

  /// Whether the last playback route lookup encountered a store/config error.
  bool get routeResolutionFailed => _routeResolutionFailed;

  /// Monotonic route epoch incremented on every routing/node/proxy configuration change.
  int get routeEpoch => _routeEpoch;

  /// Active relay and verified controller state, independent of remote probe results.
  String? get activeRelayLabel => _activeRelayLabel;

  /// Whether Live Translation AI requests opt into smart proxy routing.
  bool get routeTranslation => _routeTranslation;

  /// Whether the live room player bar shows the real-time VPN latency icon.
  bool get showRoomVpnBadge => _showRoomVpnBadge;

  /// Effective playback proxy route for [site], delegating directly to the canonical
  /// [PlaybackProxyPolicy] shared with the media player.
  ProxyRoute effectivePlaybackRouteFor(String site, [Uri? uri]) {
    final key = site.trim().toLowerCase();
    final target = uri ?? _latencyProbeUri(key);
    try {
      _routeResolutionFailed = false;
      return _playbackPolicy.routeFor(key, target);
    } on Object {
      _routeResolutionFailed = true;
      return const DirectRoute();
    }
  }

  /// Whether [site] currently routes playback through a proxy (false = direct).
  bool siteUsesProxy(String site, [Uri? uri]) => effectivePlaybackRouteFor(site, uri) is HttpProxyRoute;

  bool _isTimestampFresh(DateTime? at) => at != null && _clock().difference(at) <= _metricTtl;

  String? _verifiedRouteIdFor(String key) {
    final route = effectivePlaybackRouteFor(key);
    if (_routeResolutionFailed) return null;
    return _routeIdentity(route, activeNodeFor(key));
  }

  bool _isLatencyFresh(String key, _SiteLiveMetric? m) {
    if (m == null || m.epoch != _routeEpoch || !_isTimestampFresh(m.latencyMeasuredAt)) return false;
    final currentRouteId = _verifiedRouteIdFor(key);
    return currentRouteId != null && m.routeId == currentRouteId;
  }

  bool _isThroughputFresh(String key, _SiteLiveMetric? m) {
    if (m == null || m.epoch != _routeEpoch || !_isTimestampFresh(m.throughputMeasuredAt)) return false;
    final currentRouteId = _verifiedRouteIdFor(key);
    return currentRouteId != null && m.routeId == currentRouteId;
  }

  /// Latest measured live end-to-end latency in milliseconds for [site].
  int? liveLatencyMsFor(String site) {
    final key = site.trim().toLowerCase();
    final live = _liveSiteMetrics[key];
    if (_isLatencyFresh(key, live) && live!.latencyOk && live.latencyMs != null) return live.latencyMs;
    if (!siteUsesProxy(key)) return null;
    final active = activeNodeFor(key);
    return active == null ? null : probeResultFor(active.id, site: key)?.ttfbMs;
  }

  /// Latest measured payload throughput in KiB/s for [site], independently expired after 90s.
  /// (Retains `liveSpeedKbpsFor` getter name for UI compatibility; unit is KiB/s.)
  int? liveSpeedKbpsFor(String site) {
    final key = site.trim().toLowerCase();
    final live = _liveSiteMetrics[key];
    return (_isThroughputFresh(key, live) && live!.throughputOk) ? live.throughputKiBps : null;
  }

  /// Whether the latest active payload throughput test for [site] explicitly failed.
  bool liveSpeedProbeFailed(String site) {
    final key = site.trim().toLowerCase();
    final live = _liveSiteMetrics[key];
    return _isThroughputFresh(key, live) && live!.throughputAttempted && !live.throughputOk;
  }

  /// Latest HTTP status code observed on the live probe for [site], if fresh.
  int? liveProbeHttpStatusFor(String site) {
    final key = site.trim().toLowerCase();
    final live = _liveSiteMetrics[key];
    return _isLatencyFresh(key, live) ? live!.httpStatus : null;
  }

  /// Whether the latest live throughput sample came directly from real live stream traffic.
  bool isThroughputFromLiveStream(String site) {
    final key = site.trim().toLowerCase();
    final live = _liveSiteMetrics[key];
    return _isThroughputFresh(key, live) && live!.throughputOk && live.throughputFromLiveStream;
  }

  /// Whether the latest live check for [site] failed.
  bool liveProbeFailed(String site) {
    final key = site.trim().toLowerCase();
    final live = _liveSiteMetrics[key];
    return _isLatencyFresh(key, live) && !live!.latencyOk;
  }

  /// Whether a live room latency check is currently running for [site] in the current route epoch.
  bool isLiveProbing(String site) {
    final key = site.trim().toLowerCase();
    final prefix = '$key|$_routeEpoch|';
    return _inFlightProbes.keys.any((k) => k.startsWith(prefix));
  }

  /// Whether a network import, discovery, or latency probe is in progress.
  bool get busy => _busyOps > 0;

  /// Whether [statusMessage] represents an error requiring user attention.
  bool get statusIsError => _statusIsError;

  /// Latest user-facing operational status or error summary.
  String? get statusMessage => _statusMessage;

  /// Latest automatic failover event for subtle toast display.
  ProxyFailoverEvent? get lastFailover => _lastFailover;

  /// Sealed Clash API Bearer secret (read on demand from `SecretStore`).
  String get clashApiSecret {
    try {
      return _store.secrets.read(SecretRefs.proxyClashSecret) ?? '';
    } on Object {
      return '';
    }
  }

  /// Active winning node for [site], if one has been selected.
  ProxyNode? activeNodeFor(String site) => _selector.activeNodeFor(site);

  /// Latest probe measurement for [nodeId] (optional site-specific override).
  NodeProbeResult? probeResultFor(String nodeId, {String? site}) => _selector.probeResultFor(nodeId, site: site);

  /// Effective per-platform rule for [site].
  SiteProxyRule ruleFor(String site) => _selector.ruleFor(site);

  /// Feeds passive real live-stream CDN download throughput (bytes over elapsedMs)
  /// so throughput metrics reflect actual stream CDN speed rather than synthetic hosts.
  ///
  /// Enforces deterministic route isolation via [expectedRouteEpoch] (and strict timestamp
  /// fallback when omitted), deduplicates cached re-deliveries across observer re-binds via
  /// [sampleKey], and preserves actual [downloadCompletedAt] so stale cached samples never renew TTL.
  void recordLiveStreamThroughput({
    required String site,
    required int bytes,
    required int elapsedMs,
    required bool viaProxy,
    DateTime? downloadStartedAt,
    DateTime? downloadCompletedAt,
    int? expectedRouteEpoch,
    String? sampleKey,
  }) {
    if (_disposed || bytes < 16384 || elapsedMs < 20) return;
    if (expectedRouteEpoch != null) {
      if (expectedRouteEpoch != _routeEpoch) return;
    } else if (_lastRouteChangeAt != null) {
      if (downloadStartedAt == null || !downloadStartedAt.isAfter(_lastRouteChangeAt!)) {
        return;
      }
    }
    final key = site.trim().toLowerCase();
    final currentRouteId = _verifiedRouteIdFor(key);
    if (currentRouteId == null) return;
    final kiBps = ((bytes / 1024.0) / (elapsedMs / 1000.0)).round();
    if (kiBps <= 0) return;
    final now = _clock();
    final measuredAt = (downloadCompletedAt != null && !downloadCompletedAt.isAfter(now)) ? downloadCompletedAt : now;
    if (!_isTimestampFresh(measuredAt)) return;
    final prev = _liveSiteMetrics[key];
    // Enforce monotonic completion timestamps under the same route & epoch so an out-of-order
    // older download completion never overwrites a newer live CDN throughput sample (nor consumes
    // a dedup slot before passing validity checks).
    if (prev != null &&
        prev.epoch == _routeEpoch &&
        prev.routeId == currentRouteId &&
        prev.throughputOk &&
        prev.throughputFromLiveStream &&
        prev.throughputMeasuredAt != null &&
        _isTimestampFresh(prev.throughputMeasuredAt) &&
        !measuredAt.isAfter(prev.throughputMeasuredAt!)) {
      return;
    }
    if (sampleKey != null && sampleKey.isNotEmpty) {
      final dedup = '$_routeEpoch|$key|$sampleKey';
      if (!_seenThroughputKeys.add(dedup)) return;
      while (_seenThroughputKeys.length > 512) {
        _seenThroughputKeys.remove(_seenThroughputKeys.first);
      }
    }
    final keepLatency =
        prev != null && prev.epoch == _routeEpoch && prev.routeId == currentRouteId && prev.viaProxy == viaProxy;
    _liveSiteMetrics[key] = _SiteLiveMetric(
      epoch: _routeEpoch,
      routeId: currentRouteId,
      viaProxy: viaProxy,
      latencyMs: keepLatency ? prev.latencyMs : null,
      latencyMeasuredAt: keepLatency ? prev.latencyMeasuredAt : null,
      latencyOk: keepLatency && prev.latencyOk,
      httpStatus: keepLatency ? prev.httpStatus : null,
      throughputKiBps: kiBps,
      throughputMeasuredAt: measuredAt,
      throughputOk: true,
      throughputAttempted: true,
      throughputFromLiveStream: true,
    );
    _safeNotify();
  }

  void _invalidateRouteMetrics() {
    _routeEpoch++;
    _lastRouteChangeAt = _clock();
    _liveSiteMetrics.clear();
    _seenThroughputKeys.clear();
    for (final client in _activeProbeClients.toList(growable: false)) {
      client.close(force: true);
    }
    _activeProbeClients.clear();
  }

  void _syncSelectorState() {
    final enabledSubIds = {
      for (final s in _subscriptions)
        if (s.enabled) s.id,
    };
    final activeNodes = [
      for (final n in _nodes)
        if (n.subscriptionId.isEmpty || enabledSubIds.contains(n.subscriptionId)) n,
    ];
    _selector
      ..setNodes(activeNodes)
      ..setSiteRules([
        ..._siteRules.values,
        SiteProxyRule(
          site: SiteRoutingDefaults.translationSiteId,
          mode: _routeTranslation ? SiteRouteMode.proxyAuto : SiteRouteMode.direct,
        ),
      ]);
    if (_routingMode == ProxyRoutingMode.subscription && !listEquals(activeNodes, _embeddedNodes)) {
      if (_embeddedNodes.isNotEmpty) _rebuildDriver();
      if (activeNodes.isNotEmpty && (_embedded?.isSupported ?? false)) {
        _embeddedNodes = activeNodes;
        _embeddedStartup = _ensureEmbeddedCore(activeNodes);
      }
    }
  }

  void _handleFailover(ProxyFailoverEvent event) {
    _invalidateRouteMetrics();
    _lastFailover = event;
    _statusIsError = false;
    _statusMessage = '已自动切换节点：${event.nextNode.name} (${event.ttfbMs} ms)';
    _safeNotify();
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  bool _autoRefreshedMissingCreds = false;

  /// Whether imported subscription nodes are missing auth credentials (e.g. upgraded from an older build).
  bool get hasNodesMissingCredentials => _nodes.any(
    (n) =>
        n.subscriptionId.isNotEmpty &&
        n.credentials.isEmpty &&
        switch (n.protocol) {
          ProxyProtocol.vless ||
          ProxyProtocol.vmess ||
          ProxyProtocol.trojan ||
          ProxyProtocol.shadowsocks ||
          ProxyProtocol.hysteria2 ||
          ProxyProtocol.tuic => true,
          _ => false,
        },
  );

  /// Switches the global proxy routing mode.
  Future<void> setRoutingMode(ProxyRoutingMode mode) async {
    if (_routingMode == mode) return;
    _routingMode = mode;
    _rebuildDriver();
    _syncSelectorState();
    _invalidateRouteMetrics();
    _statusIsError = false;
    _statusMessage = null;
    _safeNotify();
    await _persistSetting(Settings.proxyRoutingMode, mode.name);
    if (mode == ProxyRoutingMode.subscription &&
        !_autoRefreshedMissingCreds &&
        hasNodesMissingCredentials &&
        _subscriptions.any((s) => s.hasRemoteUrl)) {
      _autoRefreshedMissingCreds = true;
      for (final sub in List<ProxySubscription>.of(_subscriptions)) {
        if (sub.hasRemoteUrl) {
          try {
            await refreshSubscription(sub.id);
          } on Object {
            // Keep existing nodes if subscription host is temporarily unreachable.
          }
        }
      }
    }
    await _embeddedStartup;
    if (_disposed || _routingMode != mode) return;
    if (mode == ProxyRoutingMode.system || mode == ProxyRoutingMode.subscription) {
      await refreshSystemProxyState();
      if (_disposed || _routingMode != mode) return;
    }
    if (mode == ProxyRoutingMode.manual) {
      _localRelayAlive = false;
    } else if (mode != ProxyRoutingMode.system) {
      await _checkRelay();
      await _syncController();
    }
    _safeNotify();
  }

  /// Toggles whether Live Translation AI API requests route through the smart proxy.
  Future<void> setRouteTranslation(bool enabled) async {
    _routeTranslation = enabled;
    _syncSelectorState();
    await _persistSetting(Settings.proxyRouteTranslation, enabled);
    _safeNotify();
  }

  /// Toggles whether the live room player bar displays the real-time VPN latency badge.
  Future<void> setShowRoomVpnBadge(bool enabled) async {
    if (_showRoomVpnBadge == enabled) return;
    _showRoomVpnBadge = enabled;
    await _persistSetting(Settings.proxyShowRoomBadge, enabled);
    _safeNotify();
  }

  static Uri _latencyProbeUri(String key) => switch (key) {
    'twitch' => Uri.parse('https://static-cdn.jtvnw.net/emoticons/v2/25/default/dark/1.0'),
    'youtube' => Uri.parse('https://www.youtube.com/generate_204'),
    'kick' => Uri.parse('https://kick.com/'),
    'chzzk' => Uri.parse('https://chzzk.naver.com/'),
    'soop' => Uri.parse('https://www.sooplive.co.kr/'),
    'bilibili' => Uri.parse('https://api.live.bilibili.com/room/v1/Area/getList'),
    'huya' => Uri.parse('https://www.huya.com/'),
    'douyu' => Uri.parse('https://www.douyu.com/'),
    'douyin' => Uri.parse('https://live.douyin.com/favicon.ico'),
    'kuaishou' => Uri.parse('https://live.kuaishou.com/'),
    'yy' => Uri.parse('https://www.yy.com/'),
    _ => Uri.parse('https://www.baidu.com/'),
  };

  static Uri _throughputProbeUri({required bool viaProxy}) => viaProxy
      ? Uri.parse('https://speed.cloudflare.com/__down?bytes=262144')
      : Uri.parse('https://i0.hdslb.com/bfs/static/jinkela/long/images/512.png');

  static bool _isHealthyProbeHttpStatus(int status) => status >= 200 && status < 400;

  static String _routeIdentity(ProxyRoute route, ProxyNode? activeNode) => switch (route) {
    HttpProxyRoute(:final host, :final port) => 'proxy:$host:$port:${activeNode?.id ?? ''}',
    DirectRoute() => 'direct',
  };

  static bool get _inFlutterTest =>
      Platform.environment.containsKey('FLUTTER_TEST') ||
      (HttpOverrides.current != null && HttpOverrides.current.runtimeType.toString().contains('TestHttpOverrides'));

  /// Performs a real end-to-end TTFB probe (and optional 256 KiB payload throughput benchmark)
  /// using the EXACT same [PlaybackProxyPolicy] route that live playback uses.
  Future<int?> probeLiveSiteLatency(String site, {bool measureSpeed = false}) {
    final key = site.trim().toLowerCase();
    if (_disposed) return Future.syncValue(null);
    if (liveProbeOverride == null && _inFlutterTest) {
      return Future.syncValue(liveLatencyMsFor(key));
    }
    final startEpoch = _routeEpoch;
    final latencyUri = _latencyProbeUri(key);
    final route = effectivePlaybackRouteFor(key, latencyUri);
    // Abort immediately when route resolution failed so we never probe DIRECT under a broken config.
    if (_routeResolutionFailed) {
      _safeNotify();
      return Future.syncValue(null);
    }
    final routeId = _routeIdentity(route, activeNodeFor(key));
    final flightKey = '$key|$startEpoch|$routeId|${measureSpeed ? 1 : 0}';
    final existing = _inFlightProbes[flightKey];
    if (existing != null) return existing;

    late final Future<int?> future;
    future = _runLiveSiteProbe(
      key,
      latencyUri: latencyUri,
      route: route,
      routeId: routeId,
      startEpoch: startEpoch,
      measureSpeed: measureSpeed,
      flightKey: flightKey,
      selfRef: () => future,
    );
    _inFlightProbes[flightKey] = future;
    _safeNotify();
    return future;
  }

  void _recordLatencyProbeResult({
    required String key,
    required int startEpoch,
    required String routeId,
    required bool viaProxy,
    required int? latencyMs,
    required bool latencyOk,
    required int? httpStatus,
    bool speedProbeAttempted = false,
    int? measuredThroughputKiBps,
  }) {
    if (_disposed || startEpoch != _routeEpoch) return;
    final currentRouteId = _verifiedRouteIdFor(key);
    if (currentRouteId == null || currentRouteId != routeId) return;
    final now = _clock();
    final prev = _liveSiteMetrics[key];
    // Preserve any still-fresh throughput sample ONLY with its OWN original timestamp
    // (never renew throughputMeasuredAt during an ordinary HEAD latency probe!).
    final hasFreshPrevSpeed =
        prev != null &&
        prev.epoch == startEpoch &&
        prev.routeId == routeId &&
        prev.viaProxy == viaProxy &&
        prev.throughputOk &&
        _isTimestampFresh(prev.throughputMeasuredAt);
    final hasFreshPrevSpeedFailure =
        prev != null &&
        prev.epoch == startEpoch &&
        prev.routeId == routeId &&
        prev.viaProxy == viaProxy &&
        prev.throughputAttempted &&
        !prev.throughputOk &&
        _isTimestampFresh(prev.throughputMeasuredAt);
    final hasFreshLiveCdn = hasFreshPrevSpeed && prev.throughputFromLiveStream;

    final int? nextSpeed;
    final DateTime? nextSpeedAt;
    final bool nextSpeedOk;
    final bool nextSpeedAttempted;
    final bool nextFromLive;
    if (hasFreshLiveCdn) {
      // Never overwrite a fresh real live-stream CDN throughput sample with a synthetic benchmark.
      nextSpeed = prev.throughputKiBps;
      nextSpeedAt = prev.throughputMeasuredAt;
      nextSpeedOk = true;
      nextSpeedAttempted = true;
      nextFromLive = true;
    } else if (measuredThroughputKiBps != null && measuredThroughputKiBps > 0) {
      nextSpeed = measuredThroughputKiBps;
      nextSpeedAt = now;
      nextSpeedOk = true;
      nextSpeedAttempted = true;
      nextFromLive = false;
    } else if (speedProbeAttempted) {
      // Active speedtest explicitly failed: clear stale prior speed and mark failure.
      nextSpeed = null;
      nextSpeedAt = now;
      nextSpeedOk = false;
      nextSpeedAttempted = true;
      nextFromLive = false;
    } else if (hasFreshPrevSpeed) {
      nextSpeed = prev.throughputKiBps;
      nextSpeedAt = prev.throughputMeasuredAt;
      nextSpeedOk = true;
      nextSpeedAttempted = prev.throughputAttempted;
      nextFromLive = false;
    } else if (hasFreshPrevSpeedFailure) {
      // Ordinary HEAD probes must NOT wipe a still-fresh active speedtest failure state.
      nextSpeed = null;
      nextSpeedAt = prev.throughputMeasuredAt;
      nextSpeedOk = false;
      nextSpeedAttempted = true;
      nextFromLive = false;
    } else {
      nextSpeed = null;
      nextSpeedAt = null;
      nextSpeedOk = false;
      nextSpeedAttempted = false;
      nextFromLive = false;
    }

    _liveSiteMetrics[key] = _SiteLiveMetric(
      epoch: startEpoch,
      routeId: routeId,
      viaProxy: viaProxy,
      latencyMs: latencyOk ? latencyMs : null,
      latencyMeasuredAt: now,
      latencyOk: latencyOk,
      httpStatus: httpStatus,
      throughputKiBps: nextSpeed,
      throughputMeasuredAt: nextSpeedAt,
      throughputOk: nextSpeedOk,
      throughputAttempted: nextSpeedAttempted,
      throughputFromLiveStream: nextFromLive,
    );
  }

  Future<int?> _runLiveSiteProbe(
    String key, {
    required Uri latencyUri,
    required ProxyRoute route,
    required String routeId,
    required int startEpoch,
    required bool measureSpeed,
    required String flightKey,
    required Future<int?> Function() selfRef,
  }) async {
    final viaProxy = route is HttpProxyRoute;
    final hasFreshLiveCdn = isThroughputFromLiveStream(key);

    if (liveProbeOverride != null) {
      try {
        final runSpeed = measureSpeed && !hasFreshLiveCdn;
        final res = await liveProbeOverride!(key, measureSpeed: runSpeed, route: route);
        final status = res.httpStatus ?? (res.ok ? HttpStatus.ok : HttpStatus.serviceUnavailable);
        final effectiveOk = res.ok && _isHealthyProbeHttpStatus(status);
        _recordLatencyProbeResult(
          key: key,
          startEpoch: startEpoch,
          routeId: routeId,
          viaProxy: viaProxy,
          latencyMs: res.latencyMs,
          latencyOk: effectiveOk,
          httpStatus: status,
          speedProbeAttempted: effectiveOk && runSpeed,
          measuredThroughputKiBps: (effectiveOk && runSpeed) ? res.speedKbps : null,
        );
        return (startEpoch == _routeEpoch && effectiveOk && _verifiedRouteIdFor(key) == routeId) ? res.latencyMs : null;
      } finally {
        if (identical(_inFlightProbes[flightKey], selfRef())) {
          unawaited(_inFlightProbes.remove(flightKey));
        }
        _safeNotify();
      }
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    _activeProbeClients.add(client);
    try {
      if (route case HttpProxyRoute(:final host, :final port)) {
        client.findProxy = (_) => 'PROXY $host:$port';
      } else {
        client.findProxy = (_) => 'DIRECT';
      }

      // Phase 1: Pure TTFB measurement over HEAD; reject 4xx (400/403/404/407/429) and 5xx.
      final ttfbSw = Stopwatch()..start();
      final req = await client.headUrl(latencyUri).timeout(const Duration(seconds: 4));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'PureLive/6.1');
      final res = await req.close().timeout(const Duration(seconds: 4));
      final ttfb = ttfbSw.elapsedMilliseconds.clamp(1, 9999);
      final status = res.statusCode;
      try {
        await res.drain<void>().timeout(const Duration(seconds: 2));
      } on Object {
        // Ignore trailing drain timeout on HEAD response.
      }
      if (!_isHealthyProbeHttpStatus(status)) {
        _recordLatencyProbeResult(
          key: key,
          startEpoch: startEpoch,
          routeId: routeId,
          viaProxy: viaProxy,
          latencyMs: null,
          latencyOk: false,
          httpStatus: status,
        );
        return null;
      }

      // Phase 2: Dedicated payload transfer benchmark when requested and no fresh live-CDN sample exists.
      final runSpeed = measureSpeed && !isThroughputFromLiveStream(key);
      int? measuredKiBps;
      if (runSpeed && !_disposed && startEpoch == _routeEpoch) {
        measuredKiBps = await _measurePayloadThroughputKiBps(client, viaProxy: viaProxy);
      }

      final routeStillValid = !_disposed && startEpoch == _routeEpoch && _verifiedRouteIdFor(key) == routeId;
      if (viaProxy && routeStillValid) _localRelayAlive = true;
      _recordLatencyProbeResult(
        key: key,
        startEpoch: startEpoch,
        routeId: routeId,
        viaProxy: viaProxy,
        latencyMs: ttfb,
        latencyOk: true,
        httpStatus: status,
        speedProbeAttempted: runSpeed,
        measuredThroughputKiBps: measuredKiBps,
      );
      return routeStillValid ? ttfb : null;
    } on Object {
      _recordLatencyProbeResult(
        key: key,
        startEpoch: startEpoch,
        routeId: routeId,
        viaProxy: viaProxy,
        latencyMs: null,
        latencyOk: false,
        httpStatus: null,
      );
      return null;
    } finally {
      _activeProbeClients.remove(client);
      client.close(force: true);
      if (identical(_inFlightProbes[flightKey], selfRef())) {
        unawaited(_inFlightProbes.remove(flightKey));
      }
      _safeNotify();
    }
  }

  Future<int?> _measurePayloadThroughputKiBps(HttpClient client, {required bool viaProxy}) async {
    try {
      final speedUri = _throughputProbeUri(viaProxy: viaProxy);
      final req = await client.getUrl(speedUri).timeout(const Duration(seconds: 4));
      req.headers.set(HttpHeaders.userAgentHeader, 'PureLive/6.1');
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final res = await req.close().timeout(const Duration(seconds: 4));
      if (res.statusCode != HttpStatus.ok && res.statusCode != HttpStatus.partialContent) {
        try {
          await res.drain<void>().timeout(const Duration(seconds: 1));
        } on Object {
          // Ignore.
        }
        return null;
      }
      final mime = res.headers.contentType?.mimeType.toLowerCase() ?? '';
      if (mime.contains('text/html')) {
        try {
          await res.drain<void>().timeout(const Duration(seconds: 1));
        } on Object {
          // Reject HTML block/captcha error pages masquerading as 200 OK.
        }
        return null;
      }
      final bodySw = Stopwatch()..start();
      var bytes = 0;
      await for (final chunk in res.timeout(const Duration(seconds: 4))) {
        bytes += chunk.length;
        if (bytes >= 262144 || bodySw.elapsedMilliseconds >= 3000) break;
      }
      bodySw.stop();
      final minBytes = viaProxy ? 65536 : 16384;
      if (bytes < minBytes || bodySw.elapsedMilliseconds < 20) return null;
      return ((bytes / 1024.0) / (bodySw.elapsedMilliseconds / 1000.0)).round();
    } on Object {
      return null;
    }
  }

  /// Updates a single platform's split-routing rule and persists it.
  Future<void> setSiteRule(SiteProxyRule rule) async {
    final key = rule.site.trim().toLowerCase();
    final next = Map<String, SiteProxyRule>.of(_siteRules)..remove(key);
    if (rule.mode != SiteRouteMode.auto) next[key] = rule;
    _siteRules = next;
    _syncSelectorState();
    if (rule.mode == SiteRouteMode.pinnedNode) {
      await _embeddedStartup;
      if (!_disposed) await _selector.applyPinnedSelections();
    }
    _invalidateRouteMetrics();
    await _persistRules();
    _safeNotify();
  }

  Future<void> _persistRules() =>
      _persistSetting(Settings.proxySiteRulesJson, jsonEncode([for (final r in _siteRules.values) r.toJson()]));

  void _begin(String message) {
    _busyOps++;
    _statusIsError = false;
    _statusMessage = message;
    _safeNotify();
  }

  void _finish() {
    if (_busyOps > 0) _busyOps--;
    _safeNotify();
  }

  /// Parses a clipboard payload, including single remote subscription links.
  Future<SubscriptionParseResult> importFromText(String rawText, {String? name}) =>
      _importFromText(rawText, name: name);

  /// Downloads a subscription, retaining its URL only in the secret store.
  Future<FetchedSubscription> importFromUrl(String rawUrl, {String? name, bool viaLocalRelay = false}) =>
      _importFromUrl(rawUrl, name: name, viaLocalRelay: viaLocalRelay);

  /// Refreshes a URL-backed profile in place.
  Future<void> refreshSubscription(String subId, {bool viaLocalRelay = false}) =>
      _refreshSubscription(subId, viaLocalRelay: viaLocalRelay);

  /// Removes the subscription, its nodes and any saved URL.
  Future<void> removeSubscription(String subId) => _removeSubscription(subId);

  /// Scans known local clients and independently checks the configured relay port.
  Future<List<LocalClientCandidate>> discoverLocalClients({List<LocalClientPreset>? presets}) async {
    _begin('正在探测本机 v2ray / Clash / sing-box…');
    try {
      _discoveredClients = await LocalClientDiscovery.probe(presets: presets ?? LocalClientDiscovery.defaultPresets);
      await _checkRelay();
      _statusIsError = _discoveredClients.isEmpty && !_localRelayAlive;
      _statusMessage = _discoveredClients.isNotEmpty
          ? '检测到 ${_discoveredClients.length} 个本机代理客户端'
          : (_localRelayAlive ? '本机端口 :$_localRelayPort 正在监听' : '未检测到本机代理，请先开启客户端的本地监听');
      return _discoveredClients;
    } finally {
      _finish();
    }
  }

  /// Attaches to a discovered client and synchronizes Clash when enabled.
  Future<void> connectLocalClient(LocalClientCandidate candidate, {String clashSecret = '', bool? allowClashControl}) =>
      _applyBridge(
        relayPort: candidate.httpPort,
        api: candidate.clashApiUrl ?? '',
        secret: clashSecret,
        group: _clashGroup,
        takeOver: true,
        allowClashControl: allowClashControl,
      );

  /// Saves and checks the relay without changing the selected routing mode.
  Future<void> configureBridge({
    required int relayPort,
    String clashApiUrl = '',
    String clashSecret = '',
    String selectorGroup = 'PROXY',
    bool? allowClashControl,
  }) => _applyBridge(
    relayPort: relayPort,
    api: clashApiUrl,
    secret: clashSecret,
    group: selectorGroup,
    allowClashControl: allowClashControl,
  );

  /// Sorts healthy nodes by strategy, followed by untested and then failed nodes.
  List<ProxyNode> sortedNodes({String region = 'ALL'}) {
    final code = region.trim().toUpperCase();
    final pool = _selector.nodes.where((n) => code == 'ALL' || n.regionCode.toUpperCase() == code);
    final ranked =
        pool.map((node) {
          final probe = probeResultFor(node.id);
          final tier = probe == null ? 1 : (probe.isHealthy ? 0 : 2);
          final ms = tier == 0 ? probe!.ttfbMs! : 0;
          final speed = probe?.throughputMbps;
          final score = switch (_selectionStrategy) {
            NodeSelectionStrategy.lowestLatency => 0.0,
            NodeSelectionStrategy.highestSpeed => speed ?? -1.0,
            NodeSelectionStrategy.balanced =>
              (1 - (ms - 40) / 960).clamp(0.0, 1.0) + (speed == null ? 0.65 : (speed / 25).clamp(0.0, 1.0)),
          };
          return (node: node, tier: tier, ms: ms, score: score);
        }).toList()..sort((a, b) {
          if (a.tier != b.tier) return a.tier.compareTo(b.tier);
          if (a.tier == 0 && a.score != b.score) return b.score.compareTo(a.score);
          if (a.ms != b.ms) return a.ms.compareTo(b.ms);
          final byName = a.node.name.compareTo(b.node.name);
          return byName != 0 ? byName : a.node.id.compareTo(b.node.id);
        });
    return [for (final item in ranked) item.node];
  }

  /// Remeasures a single node without changing the user's routing mode.
  Future<NodeProbeResult> probeSingleNode(ProxyNode node) async {
    _begin('正在测速 · ${node.name}');
    try {
      final result = await _withProbeDriver((driver) => _selector.probeSingleNode(node, probeDriver: driver));
      _statusIsError = !result.isHealthy;
      final label = result.isHealthy ? '${result.ttfbMs} ms' : (result.error ?? '连接失败');
      _statusMessage = '${node.name} · $label';
      return result;
    } finally {
      _finish();
    }
  }

  /// Activates a single preferred node and saves all overseas rules in one write.
  Future<void> pinNodeGlobally(ProxyNode node) async {
    _selector.invalidateSelection();
    _begin('正在设置优选节点…');
    try {
      if (_routingMode == ProxyRoutingMode.manual) await setRoutingMode(ProxyRoutingMode.subscription);
      await _embeddedStartup;
      final clash = _selector.driver is ClashApiBridgeDriver;
      if (!await _selector.activateOverseasNode(node)) {
        _statusIsError = true;
        _statusMessage = clash ? 'Clash 切换失败，请检查 API 与策略组「$_clashGroup」中的节点名称' : '节点已失效，请刷新订阅';
        return;
      }
      final nextRules = Map<String, SiteProxyRule>.of(_siteRules);
      for (final site in SiteRoutingDefaults.overseasSites) {
        nextRules
          ..remove(site)
          ..[site] = SiteProxyRule(site: site, mode: SiteRouteMode.pinnedNode, pinnedNodeId: node.id);
      }
      _siteRules = nextRules;
      _syncSelectorState();
      _invalidateRouteMetrics();
      await _persistRules();
      if (clash) _apiLinked = true;
      _statusMessage = clash ? 'Clash 已切换到「${node.name}」，并设为海外平台优选' : '已将「${node.name}」设为海外平台优选，请在本机代理客户端选中同一节点';
    } finally {
      _finish();
    }
  }

  /// Runs a bounded sweep and checks the relay independently.
  Future<Map<String, NodeProbeResult>> sweepAllNodes() async {
    _begin('正在并发测速…');
    try {
      await _checkRelay();
      final results = await _withProbeDriver((driver) => _selector.sweepAllNodes(probeDriver: driver));
      final healthy = results.values.where((r) => r.isHealthy).length;
      _statusIsError = results.isNotEmpty && healthy == 0;
      _statusMessage = results.isEmpty ? '请先导入订阅或接管本机客户端' : '测速完成 · $healthy / ${results.length} 个节点可用';
      return results;
    } finally {
      _finish();
    }
  }

  /// Shares concurrent room-entry requests without blocking playback startup.
  Future<void> ensureBestNodeForSite(String site) {
    final key = site.trim().toLowerCase();
    if (_disposed || !_autoSelectBest || _routingMode == ProxyRoutingMode.manual || !siteUsesProxy(key)) {
      return Future.value();
    }
    return _selecting.putIfAbsent(
      key,
      () => _selectOnEntry(key).whenComplete(() {
        unawaited(_selecting.remove(key));
      }),
    );
  }

  Future<void> _selectOnEntry(String key) async {
    final epoch = _selector.selectionEpoch;
    try {
      await _embeddedStartup;
      if (epoch != _selector.selectionEpoch) return;
      if (_disposed || !_autoSelectBest || _routingMode == ProxyRoutingMode.manual || !siteUsesProxy(key)) return;
      final active = activeNodeFor(key);
      final probe = active == null ? null : probeResultFor(active.id, site: key);
      final pin = _selector.ruleFor(key);
      final matchesRule = pin.mode != SiteRouteMode.pinnedNode || pin.pinnedNodeId == active?.id;
      if (matchesRule && probe != null && probe.site == key && probe.isHealthy) return;
      // External single-group controllers must never be borrowed for background downloads.
      await _selector.selectBestNodeForSite(key, strategy: _selectionStrategy);
      if (!_disposed && activeNodeFor(key) != active) _invalidateRouteMetrics();
      _safeNotify();
    } on Object {
      // Room entry remains independent of controller availability.
    }
  }

  /// Runs Stage 2+3 platform unlock + speed race for [site] and activates the best node.
  Future<List<ScoredProxyNode>> selectBestForSite(String site, {bool forceReprobe = false}) async {
    final key = site.trim().toLowerCase();
    if (forceReprobe && _siteRules[key]?.mode == SiteRouteMode.pinnedNode) {
      final nextRules = Map<String, SiteProxyRule>.of(_siteRules)..remove(key);
      _siteRules = nextRules;
      _syncSelectorState();
      await _persistRules();
    }
    _selector.invalidateSelection();
    final epoch = _selector.selectionEpoch;
    _begin('正在为 $site 自动选优并测速…');
    try {
      await _embeddedStartup;
      if (_disposed || epoch != _selector.selectionEpoch) return const [];
      final ranked = await _selector.selectBestNodeForSite(
        key,
        forceReprobe: forceReprobe,
        strategy: _selectionStrategy,
        measureSpeed: _selectionStrategy != NodeSelectionStrategy.lowestLatency || forceReprobe,
      );
      if (_disposed || epoch != _selector.selectionEpoch) return const [];
      _invalidateRouteMetrics();
      if (ranked.isNotEmpty) {
        final top = ranked.first;
        final speed = top.throughputMbps;
        final speedPart = speed != null && speed > 0 ? ' · ${(speed / 8).toStringAsFixed(1)} MB/s' : '';
        _statusMessage = '$site 最优节点：${top.node.name} (${top.ttfbMs} ms$speedPart)';
      } else {
        _statusIsError = true;
        _statusMessage = '$site 暂无可用节点';
      }
      return ranked;
    } finally {
      _finish();
    }
  }

  /// Feeds playback stall / connect failure to trigger automatic failover for [site].
  Future<ProxyFailoverEvent?> reportPlaybackStall(String site, {String reason = 'playback_stall'}) async {
    await _embeddedStartup;
    if (_disposed ||
        _routingMode == ProxyRoutingMode.manual ||
        !siteUsesProxy(site) ||
        _selector.driver is LocalRelayDriver) {
      return null;
    }
    return await _selector.reportPlaybackEvent(
      site,
      failedOrStalled: true,
      reason: reason,
      strategy: _selectionStrategy,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _invalidateRouteMetrics();
    _inFlightProbes.clear();
    final driver = _selector.driver;
    _selector.attachDriver(null);
    unawaited(driver?.dispose());
    super.dispose();
  }
}

/// Application-wide [ProxySubscriptionHost] provider sharing the exact singleton wired
/// into `SettingsProxyPolicy` and `PlaybackProxyPolicy`.
final Provider<ProxySubscriptionHost> proxySubscriptionHostProvider = Provider<ProxySubscriptionHost>((ref) {
  final services = ref.watch(appServicesProvider);
  if (services.proxyHost != null) return services.proxyHost!;
  final fallback = ProxySubscriptionHost(store: services.store);
  ref.onDispose(fallback.dispose);
  return fallback;
});
