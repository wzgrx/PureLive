import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_net/live_net.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/services.dart';

part 'proxy_relay.dart';
part 'proxy_subscription_sources.dart';

/// Application-wide coordinator for VPN/proxy subscriptions, local client bridges
/// (`v2rayNG` / `Clash` / `Mihomo` / `sing-box`), per-platform split routing, and
/// live-stream-aware auto-best-node selection.
///
/// Strictly stores remote subscription URLs and Clash API secrets in [LiveStore.secrets]
/// (never in plaintext settings or logs) and keeps `ProxyRoutingMode.manual` as the
/// zero-overhead backward-compatible default.
final class ProxySubscriptionHost extends ChangeNotifier {
  /// Creates a host backed by [_store].
  new({required this._store, this._fetcher = const SubscriptionFetcher()}) {
    _selector = LiveNodeSelector(onFailover: _handleFailover);
    proxyPolicy = SmartProxyPolicy(selector: _selector, isEnabled: () => _routingMode != ProxyRoutingMode.manual);
    _hydrateFromStore();
  }

  final LiveStore _store;
  final SubscriptionFetcher _fetcher;
  late final LiveNodeSelector _selector;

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
  int _localRelayPort = 10809;
  bool _localRelayAlive = false;
  bool _apiLinked = false;
  bool _routeTranslation = false;
  bool _showRoomVpnBadge = true;
  final Map<String, ({int? latencyMs, int? speedKbps, bool ok, DateTime at})> _liveSiteMetrics = {};
  final Set<String> _probingSites = {};
  bool _busy = false;
  bool _statusIsError = false;
  String? _statusMessage;
  ProxyFailoverEvent? _lastFailover;
  bool _disposed = false;

  /// Underlying live node selector.
  LiveNodeSelector get selector => _selector;

  /// Active global routing mode.
  ProxyRoutingMode get routingMode => _routingMode;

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

  /// Active relay and verified controller state, independent of remote probe results.
  String? get activeRelayLabel {
    if (!_localRelayAlive) return '未连接本机代理';
    final client = switch (_localRelayPort) {
      10808 || 10809 => 'v2rayNG',
      7890 || 7897 => 'Clash',
      2080 => 'sing-box',
      _ => _apiLinked ? 'Clash' : '本机代理',
    };
    final suffix = _routingMode == ProxyRoutingMode.manual ? '（仅监听）' : (_apiLinked ? ' (API 已联控)' : '');
    return '$client :$_localRelayPort$suffix';
  }

  /// Whether Live Translation AI requests opt into smart proxy routing.
  bool get routeTranslation => _routeTranslation;

  /// Whether the live room header shows the real-time VPN latency pill.
  bool get showRoomVpnBadge => _showRoomVpnBadge;

  /// Latest measured live end-to-end latency in milliseconds for [site].
  int? liveLatencyMsFor(String site) {
    final key = site.trim().toLowerCase();
    final live = _liveSiteMetrics[key];
    if (live != null && live.ok && live.latencyMs != null) return live.latencyMs;
    final active = activeNodeFor(key);
    return active == null ? null : probeResultFor(active.id, site: key)?.ttfbMs;
  }

  /// Latest measured throughput in KB/s for [site], if probed.
  int? liveSpeedKbpsFor(String site) => _liveSiteMetrics[site.trim().toLowerCase()]?.speedKbps;

  /// Whether the latest live check for [site] failed.
  bool liveProbeFailed(String site) {
    final live = _liveSiteMetrics[site.trim().toLowerCase()];
    return live != null && !live.ok;
  }

  /// Whether a live room latency check is currently running for [site].
  bool isLiveProbing(String site) => _probingSites.contains(site.trim().toLowerCase());

  /// Whether a network import, discovery, or latency probe is in progress.
  bool get busy => _busy;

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
  }

  void _handleFailover(ProxyFailoverEvent event) {
    _lastFailover = event;
    _statusIsError = false;
    _statusMessage = '已自动切换节点：${event.nextNode.name} (${event.ttfbMs} ms)';
    _safeNotify();
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  /// Switches the global proxy routing mode (`manual`, `subscription`, `localBridge`).
  Future<void> setRoutingMode(ProxyRoutingMode mode) async {
    if (_routingMode == mode) return;
    _routingMode = mode;
    _rebuildDriver();
    _syncSelectorState();
    _statusIsError = false;
    _statusMessage = null;
    _safeNotify();
    await _persistSetting(Settings.proxyRoutingMode, mode.name);
    if (mode == ProxyRoutingMode.manual) {
      _localRelayAlive = false;
    } else {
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

  /// Toggles whether the live room header displays the real-time VPN latency badge.
  Future<void> setShowRoomVpnBadge(bool enabled) async {
    if (_showRoomVpnBadge == enabled) return;
    _showRoomVpnBadge = enabled;
    await _persistSetting(Settings.proxyShowRoomBadge, enabled);
    _safeNotify();
  }

  /// Performs a lightweight real end-to-end TTFB + throughput probe for [site]
  /// through the active local proxy (or direct if the site is direct).
  Future<int?> probeLiveSiteLatency(String site, {bool measureSpeed = false}) async {
    final key = site.trim().toLowerCase();
    if (_disposed || _probingSites.contains(key)) return liveLatencyMsFor(key);
    _probingSites.add(key);
    _safeNotify();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final rule = ruleFor(key);
      final useRelay = _routingMode != ProxyRoutingMode.manual && rule.mode != SiteRouteMode.direct;
      if (useRelay) {
        final port = _localRelayPort;
        client.findProxy = (_) => 'PROXY 127.0.0.1:$port';
      } else {
        client.findProxy = (_) => 'DIRECT';
      }
      final uri = switch (key) {
        'twitch' => Uri.parse('https://www.twitch.tv/favicon.ico'),
        'youtube' => Uri.parse('https://www.youtube.com/generate_204'),
        'kick' => Uri.parse('https://kick.com/favicon.ico'),
        'chzzk' => Uri.parse('https://chzzk.naver.com/favicon.ico'),
        'soop' => Uri.parse('https://www.sooplive.co.kr/favicon.ico'),
        'bilibili' => Uri.parse('https://api.live.bilibili.com/'),
        _ => Uri.parse('https://www.gstatic.com/generate_204'),
      };
      final sw = Stopwatch()..start();
      final req = await (measureSpeed ? client.getUrl(uri) : client.headUrl(uri));
      req.headers.set(HttpHeaders.userAgentHeader, 'PureLive/6.1');
      final res = await req.close().timeout(const Duration(seconds: 4));
      final ttfb = sw.elapsedMilliseconds.clamp(1, 9999);
      var bytes = 0;
      if (measureSpeed) {
        await for (final chunk in res.timeout(const Duration(seconds: 3))) {
          bytes += chunk.length;
          if (bytes >= 65536) break;
        }
      } else {
        await res.drain<void>();
      }
      final totalMs = sw.elapsedMilliseconds.clamp(1, 99999);
      final kbps = bytes >= 1024 ? ((bytes / 1024.0) / (totalMs / 1000.0)).round() : null;
      if (useRelay) _localRelayAlive = true;
      _liveSiteMetrics[key] = (latencyMs: ttfb, speedKbps: kbps, ok: true, at: DateTime.now());
      return ttfb;
    } on Object {
      _liveSiteMetrics[key] = (latencyMs: null, speedKbps: null, ok: false, at: DateTime.now());
      return null;
    } finally {
      client.close(force: true);
      _probingSites.remove(key);
      _safeNotify();
    }
  }

  /// Updates a single platform's split-routing rule and persists it.
  Future<void> setSiteRule(SiteProxyRule rule) async {
    final key = rule.site.trim().toLowerCase();
    final next = Map<String, SiteProxyRule>.of(_siteRules);
    if (rule.mode == SiteRouteMode.auto) {
      next.remove(key);
    } else {
      next[key] = rule;
    }
    _siteRules = next;
    _syncSelectorState();
    await _persistRules();
    _safeNotify();
  }

  Future<void> _persistRules() =>
      _persistSetting(Settings.proxySiteRulesJson, jsonEncode([for (final r in _siteRules.values) r.toJson()]));

  void _begin(String message) {
    _busy = true;
    _statusIsError = false;
    _statusMessage = message;
    _safeNotify();
  }

  void _finish() {
    _busy = false;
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

  /// Attaches to a discovered client and synchronizes Clash when available.
  Future<void> connectLocalClient(LocalClientCandidate candidate, {String clashSecret = ''}) => _applyBridge(
    relayPort: candidate.httpPort,
    api: candidate.clashApiUrl ?? '',
    secret: clashSecret,
    group: _clashGroup,
    takeOver: true,
  );

  /// Saves and checks the relay without changing the selected routing mode.
  Future<void> configureBridge({
    required int relayPort,
    String clashApiUrl = '',
    String clashSecret = '',
    String selectorGroup = 'PROXY',
  }) => _applyBridge(relayPort: relayPort, api: clashApiUrl, secret: clashSecret, group: selectorGroup);

  /// Returns a stable latency ordering, followed by untested and then failed nodes.
  List<ProxyNode> sortedNodes({String region = 'ALL'}) {
    final code = region.trim().toUpperCase();
    final pool = _selector.nodes.where((n) => code == 'ALL' || n.regionCode.toUpperCase() == code);
    final ranked =
        pool.map((node) {
          final probe = probeResultFor(node.id);
          final tier = probe == null ? 1 : (probe.isHealthy ? 0 : 2);
          return (node: node, tier: tier, ms: tier == 0 ? probe!.ttfbMs! : 0);
        }).toList()..sort((a, b) {
          if (a.tier != b.tier) return a.tier.compareTo(b.tier);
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
    _begin('正在设置优选节点…');
    try {
      if (_routingMode == ProxyRoutingMode.manual) await setRoutingMode(ProxyRoutingMode.subscription);
      final clash = _selector.driver is ClashApiBridgeDriver;
      if (!await _selector.activateOverseasNode(node)) {
        _statusIsError = true;
        _statusMessage = clash ? 'Clash 切换失败，请检查 API 与策略组「$_clashGroup」中的节点名称' : '节点已失效，请刷新订阅';
        return;
      }
      _siteRules = {
        ..._siteRules,
        for (final site in SiteRoutingDefaults.overseasSites)
          site: SiteProxyRule(site: site, mode: SiteRouteMode.pinnedNode, pinnedNodeId: node.id),
      };
      _syncSelectorState();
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

  /// Runs Stage 2+3 platform unlock + speed race for [site] and activates the best node.
  Future<List<ScoredProxyNode>> selectBestForSite(String site, {bool forceReprobe = false}) async {
    _begin('正在为 $site 选择节点…');
    try {
      final ranked = await _selector.selectBestNodeForSite(site, forceReprobe: forceReprobe);
      if (ranked.isNotEmpty) {
        _statusMessage = '$site 最优节点：${ranked.first.node.name} (${ranked.first.ttfbMs} ms)';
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
  Future<ProxyFailoverEvent?> reportPlaybackStall(String site, {String reason = 'playback_stall'}) =>
      _selector.reportPlaybackEvent(site, failedOrStalled: true, reason: reason);

  @override
  void dispose() {
    _disposed = true;
    unawaited(_selector.driver?.dispose());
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
