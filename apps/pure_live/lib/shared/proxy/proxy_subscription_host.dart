import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_net/live_net.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/services.dart';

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
  bool _routeTranslation = false;
  bool _busy = false;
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

  /// Whether Live Translation AI requests opt into smart proxy routing.
  bool get routeTranslation => _routeTranslation;

  /// Whether a network import, discovery, or latency probe is in progress.
  bool get busy => _busy;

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

  void _hydrateFromStore() {
    try {
      final settings = _store.settings;
      _routingMode = ProxyRoutingMode.values.firstWhere(
        (m) => m.name == settings.get(Settings.proxyRoutingMode),
        orElse: () => ProxyRoutingMode.manual,
      );
      _clashApiUrl = settings.get(Settings.proxyClashApiUrl);
      _clashGroup = settings.get(Settings.proxyClashGroup);
      _localRelayPort = settings.get(Settings.proxyLocalRelayPort);
      _routeTranslation = settings.get(Settings.proxyRouteTranslation);
      _subscriptions = _decodeSubscriptions(settings.get(Settings.proxySubscriptionsJson));
      _nodes = _decodeNodes(settings.get(Settings.proxyNodesMetaJson));
      _siteRules = _decodeRules(settings.get(Settings.proxySiteRulesJson));
      _syncSelectorState();
      _rebuildDriver();
    } on Object {
      // Closed or uninitialized test stores safely default to manual mode.
    }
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
  }

  void _rebuildDriver() {
    final old = _selector.driver;
    if (_routingMode == ProxyRoutingMode.manual) {
      _selector.attachDriver(null);
      unawaited(old?.dispose());
      return;
    }
    final route = HttpProxyRoute('127.0.0.1', _localRelayPort);
    final trimmedApi = _clashApiUrl.trim();
    final ProxyCoreDriver next;
    if (_routingMode == ProxyRoutingMode.localBridge && trimmedApi.isNotEmpty) {
      next = ClashApiBridgeDriver(
        apiBaseUrl: trimmedApi,
        proxyRoute: route,
        secret: clashApiSecret,
        selectorGroup: _clashGroup,
      );
    } else {
      next = LocalRelayDriver(route, clientName: 'Loopback Relay :$_localRelayPort');
    }
    _selector.attachDriver(next);
    unawaited(old?.dispose());
  }

  void _handleFailover(ProxyFailoverEvent event) {
    _lastFailover = event;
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
    await _persistSetting(Settings.proxyRoutingMode, mode.name);
    _safeNotify();
  }

  /// Toggles whether Live Translation AI API requests route through the smart proxy.
  Future<void> setRouteTranslation(bool enabled) async {
    _routeTranslation = enabled;
    _syncSelectorState();
    await _persistSetting(Settings.proxyRouteTranslation, enabled);
    _safeNotify();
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
    await _persistSetting(Settings.proxySiteRulesJson, jsonEncode([for (final r in _siteRules.values) r.toJson()]));
    _safeNotify();
  }

  /// Imports nodes from pasted subscription text (v2rayN Base64, Clash YAML, sing-box JSON, SIP008, or URI list).
  Future<SubscriptionParseResult> importFromText(String rawText, {String? name}) async {
    final subId = 'sub_${DateTime.now().millisecondsSinceEpoch}';
    final result = SubscriptionParser.parse(rawText, subscriptionId: subId);
    if (result.nodes.isEmpty) {
      _statusMessage = '未识别到有效代理节点，请检查 v2ray / Clash / sing-box 订阅内容';
      _safeNotify();
      return result;
    }
    final title = (name != null && name.trim().isNotEmpty) ? name.trim() : '导入订阅 (${result.format.name})';
    final sub = ProxySubscription(
      id: subId,
      name: title,
      format: result.format,
      updatedAt: DateTime.now().toUtc(),
      announcements: result.announcements,
      nodeCount: result.nodes.length,
    );
    _subscriptions = [..._subscriptions, sub];
    _nodes = [..._nodes, ...result.nodes];
    if (_routingMode == ProxyRoutingMode.manual) {
      _routingMode = ProxyRoutingMode.subscription;
      _rebuildDriver();
      await _persistSetting(Settings.proxyRoutingMode, _routingMode.name);
    }
    _syncSelectorState();
    await _persistSubscriptionsAndNodes();
    _statusMessage = '已导入「$title」：${result.nodes.length} 个可用节点';
    _safeNotify();
    return result;
  }

  /// Downloads and imports a remote subscription URL (saving the raw URL exclusively in `SecretStore`).
  Future<FetchedSubscription> importFromUrl(String rawUrl, {String? name, bool viaLocalRelay = false}) async {
    _busy = true;
    _statusMessage = '正在获取订阅...';
    _safeNotify();
    try {
      final subId = 'sub_${DateTime.now().millisecondsSinceEpoch}';
      final route = viaLocalRelay ? HttpProxyRoute('127.0.0.1', _localRelayPort) : const DirectRoute();
      final fetched = await _fetcher.fetch(rawUrl, subscriptionId: subId, route: route, fallbackTitle: name);
      if (fetched.parseResult.nodes.isEmpty) {
        throw const FormatException('订阅已下载，但未解析出有效节点');
      }
      await _store.secrets.write(SecretRefs.proxySubscriptionUrl(subId), rawUrl.trim());
      final sub = ProxySubscription(
        id: subId,
        name: (name != null && name.trim().isNotEmpty) ? name.trim() : fetched.title,
        format: fetched.parseResult.format,
        hasRemoteUrl: true,
        updatedAt: DateTime.now().toUtc(),
        userInfo: fetched.userInfo,
        announcements: fetched.parseResult.announcements,
        nodeCount: fetched.parseResult.nodes.length,
      );
      _subscriptions = [..._subscriptions, sub];
      _nodes = [..._nodes, ...fetched.parseResult.nodes];
      if (_routingMode == ProxyRoutingMode.manual) {
        _routingMode = ProxyRoutingMode.subscription;
        _rebuildDriver();
        await _persistSetting(Settings.proxyRoutingMode, _routingMode.name);
      }
      _syncSelectorState();
      await _persistSubscriptionsAndNodes();
      _statusMessage = '订阅「${sub.name}」导入成功（${sub.nodeCount} 节点）';
      return fetched;
    } catch (err) {
      _statusMessage = '订阅导入失败：$err';
      rethrow;
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  /// Refreshes an existing URL-backed subscription in place.
  Future<void> refreshSubscription(String subId, {bool viaLocalRelay = false}) async {
    final idx = _subscriptions.indexWhere((s) => s.id == subId);
    if (idx < 0) return;
    final url = _store.secrets.read(SecretRefs.proxySubscriptionUrl(subId));
    if (url == null || url.isEmpty) return;
    _busy = true;
    _safeNotify();
    try {
      final route = viaLocalRelay ? HttpProxyRoute('127.0.0.1', _localRelayPort) : const DirectRoute();
      final fetched = await _fetcher.fetch(
        url,
        subscriptionId: subId,
        route: route,
        fallbackTitle: _subscriptions[idx].name,
      );
      final updated = _subscriptions[idx].copyWith(
        format: fetched.parseResult.format,
        updatedAt: DateTime.now().toUtc(),
        userInfo: fetched.userInfo,
        announcements: fetched.parseResult.announcements,
        nodeCount: fetched.parseResult.nodes.length,
      );
      _subscriptions = [..._subscriptions]..[idx] = updated;
      _nodes = [..._nodes.where((n) => n.subscriptionId != subId), ...fetched.parseResult.nodes];
      _syncSelectorState();
      await _persistSubscriptionsAndNodes();
      _statusMessage = '已更新「${updated.name}」（${updated.nodeCount} 节点）';
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  /// Deletes a subscription, its parsed nodes, and any sealed remote URL.
  Future<void> removeSubscription(String subId) async {
    _subscriptions = _subscriptions.where((s) => s.id != subId).toList();
    _nodes = _nodes.where((n) => n.subscriptionId != subId).toList();
    try {
      await _store.secrets.write(SecretRefs.proxySubscriptionUrl(subId), null);
    } on Object {
      // Ignore if secret was absent.
    }
    _syncSelectorState();
    await _persistSubscriptionsAndNodes();
    _safeNotify();
  }

  /// Probes `127.0.0.1` for installed & running `v2rayNG`, `Clash`, `Mihomo`, and `sing-box` clients.
  Future<List<LocalClientCandidate>> discoverLocalClients({List<LocalClientPreset>? presets}) async {
    _busy = true;
    _statusMessage = '正在探测本机 v2ray / Clash / sing-box...';
    _safeNotify();
    try {
      _discoveredClients = await LocalClientDiscovery.probe(presets: presets ?? LocalClientDiscovery.defaultPresets);
      _statusMessage = _discoveredClients.isEmpty
          ? '未检测到运行中的本机代理端口（请确认 v2rayNG / Clash 已开启本地监听）'
          : '检测到 ${_discoveredClients.length} 个本机代理客户端';
      return _discoveredClients;
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  /// Connects directly to a discovered [candidate] (`v2rayNG :10809` relay or `Clash :9090` API bridge).
  Future<void> connectLocalClient(LocalClientCandidate candidate, {String clashSecret = ''}) async {
    _busy = true;
    _safeNotify();
    try {
      _localRelayPort = candidate.httpPort;
      _clashApiUrl = candidate.clashApiUrl ?? '';
      _routingMode = ProxyRoutingMode.localBridge;
      await _persistSetting(Settings.proxyLocalRelayPort, _localRelayPort);
      await _persistSetting(Settings.proxyClashApiUrl, _clashApiUrl);
      await _persistSetting(Settings.proxyRoutingMode, _routingMode.name);
      if (clashSecret.isNotEmpty) {
        await _store.secrets.write(SecretRefs.proxyClashSecret, clashSecret.trim());
      }
      _rebuildDriver();
      final driver = _selector.driver;
      if (driver is ClashApiBridgeDriver) {
        final fetched = await driver.fetchProxies();
        _clashGroups = fetched.selectorGroups;
        _clashGroup = driver.selectorGroup;
        await _persistSetting(Settings.proxyClashGroup, _clashGroup);
        final localNonBridge = _nodes.where((n) => n.subscriptionId.isNotEmpty).toList();
        _nodes = [...localNonBridge, ...fetched.nodes];
        _syncSelectorState();
        await _persistSubscriptionsAndNodes();
        _statusMessage = '已接管 ${candidate.name}：同步 ${fetched.nodes.length} 个实时节点（端口 $_localRelayPort）';
      } else {
        _syncSelectorState();
        _statusMessage = '已接管 ${candidate.name}（127.0.0.1:$_localRelayPort，海外自动分流、国内直连）';
      }
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  /// Saves manual local relay / Clash External Controller bridge settings and reconnects.
  Future<void> configureBridge({
    required int relayPort,
    String clashApiUrl = '',
    String clashSecret = '',
    String selectorGroup = 'PROXY',
  }) async {
    _localRelayPort = relayPort.clamp(1, 65535);
    _clashApiUrl = clashApiUrl.trim();
    _clashGroup = selectorGroup.trim().isEmpty ? 'PROXY' : selectorGroup.trim();
    await _persistSetting(Settings.proxyLocalRelayPort, _localRelayPort);
    await _persistSetting(Settings.proxyClashApiUrl, _clashApiUrl);
    await _persistSetting(Settings.proxyClashGroup, _clashGroup);
    if (clashSecret.trim().isNotEmpty) {
      await _store.secrets.write(SecretRefs.proxyClashSecret, clashSecret.trim());
    }
    _rebuildDriver();
    _syncSelectorState();
    _safeNotify();
  }

  /// Runs Stage 1 parallel latency sweep across all active nodes.
  Future<Map<String, NodeProbeResult>> sweepAllNodes() async {
    _busy = true;
    _statusMessage = '正在并发测速...';
    _safeNotify();
    try {
      final results = await _selector.sweepAllNodes();
      final healthy = results.values.where((r) => r.isHealthy).length;
      _statusMessage = '测速完成：$healthy / ${results.length} 个节点可用';
      return results;
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  /// Runs Stage 2+3 platform unlock + speed race for [site] and activates the best node.
  Future<List<ScoredProxyNode>> selectBestForSite(String site, {bool forceReprobe = false}) async {
    _busy = true;
    _safeNotify();
    try {
      final ranked = await _selector.selectBestNodeForSite(site, forceReprobe: forceReprobe);
      if (ranked.isNotEmpty) {
        _statusMessage = '$site 最优节点：${ranked.first.node.name} (${ranked.first.ttfbMs} ms)';
      }
      return ranked;
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  /// Feeds playback stall / connect failure to trigger automatic failover for [site].
  Future<ProxyFailoverEvent?> reportPlaybackStall(String site, {String reason = 'playback_stall'}) =>
      _selector.reportPlaybackEvent(site, failedOrStalled: true, reason: reason);

  Future<void> _persistSetting<T extends Object>(Setting<T> setting, T value) async {
    try {
      await _store.settings.set(setting, value);
    } on Object {
      // Ignore on disposed test store.
    }
  }

  Future<void> _persistSubscriptionsAndNodes() async {
    await _persistSetting(Settings.proxySubscriptionsJson, jsonEncode([for (final s in _subscriptions) s.toJson()]));
    await _persistSetting(Settings.proxyNodesMetaJson, jsonEncode([for (final n in _nodes) n.toJson()]));
  }

  static List<ProxySubscription> _decodeSubscriptions(String raw) {
    try {
      final list = jsonDecode(raw);
      if (list is! List<Object?>) return const [];
      return [
        for (final item in list)
          if (item is Map<Object?, Object?>) ProxySubscription.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ];
    } on Object {
      return const [];
    }
  }

  static List<ProxyNode> _decodeNodes(String raw) {
    try {
      final list = jsonDecode(raw);
      if (list is! List<Object?>) return const [];
      return [
        for (final item in list)
          if (item is Map<Object?, Object?>) ProxyNode.fromJson(item.map((k, v) => MapEntry(k.toString(), v))),
      ];
    } on Object {
      return const [];
    }
  }

  static Map<String, SiteProxyRule> _decodeRules(String raw) {
    try {
      final list = jsonDecode(raw);
      if (list is! List<Object?>) return const {};
      final map = <String, SiteProxyRule>{};
      for (final item in list) {
        if (item is Map<Object?, Object?>) {
          final rule = SiteProxyRule.fromJson(item.map((k, v) => MapEntry(k.toString(), v)));
          if (rule.site.isNotEmpty) map[rule.site] = rule;
        }
      }
      return map;
    } on Object {
      return const {};
    }
  }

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
