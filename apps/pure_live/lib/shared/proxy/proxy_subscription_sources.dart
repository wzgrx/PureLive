part of 'proxy_subscription_host.dart';

extension _SubscriptionSources on ProxySubscriptionHost {
  static const _credentialsRef = 'proxy/node_credentials';

  void _hydrateFromStore() {
    try {
      final settings = _store.settings;
      _routingMode = ProxyRoutingMode.values.firstWhere(
        (m) => m.name == settings.get(Settings.proxyRoutingMode),
        orElse: () => ProxyRoutingMode.manual,
      );
      _allowClashControl = settings.get(Settings.proxyAllowClashControl);
      _clashApiUrl = settings.get(Settings.proxyClashApiUrl);
      _clashGroup = settings.get(Settings.proxyClashGroup);
      _configuredRelayPort = settings.get(Settings.proxyLocalRelayPort);
      _selector.strategy = _selectionStrategy = NodeSelectionStrategy.values.firstWhere(
        (strategy) => strategy.name == settings.get(Settings.proxySelectionStrategy),
        orElse: () => NodeSelectionStrategy.balanced,
      );
      _autoSelectBest = settings.get(Settings.proxyAutoSelectBest);
      _routeTranslation = settings.get(Settings.proxyRouteTranslation);
      _showRoomVpnBadge = settings.get(Settings.proxyShowRoomBadge);
      _subscriptions = _decodeSubscriptions(settings.get(Settings.proxySubscriptionsJson));
      _nodes = _decodeNodes(settings.get(Settings.proxyNodesMetaJson), _store.secrets.read(_credentialsRef));
      _siteRules = _decodeRules(settings.get(Settings.proxySiteRulesJson));
      _rebuildDriver();
      _syncSelectorState();
      if (_routingMode == ProxyRoutingMode.localBridge) {
        if (_allowClashControl && _clashApiUrl.trim().isNotEmpty) {
          unawaited(_syncController());
        } else if (_selector.initialSelections.isNotEmpty) {
          unawaited(_selector.applyPinnedSelections());
        }
      } else if (_routingMode == ProxyRoutingMode.system || _routingMode == ProxyRoutingMode.subscription) {
        unawaited(refreshSystemProxyState());
      }
    } on Object {
      // Closed or uninitialized test stores safely default to manual mode.
    }
  }

  Future<SubscriptionParseResult> _importFromText(String rawText, {String? name}) async {
    final extractedUrl = SubscriptionParser.extractSubscriptionUrl(rawText);
    if (extractedUrl != null) {
      try {
        final fetched = await importFromUrl(
          extractedUrl.url,
          name: (name != null && name.trim().isNotEmpty) ? name.trim() : extractedUrl.name,
        );
        return fetched.parseResult;
      } on Object {
        return const SubscriptionParseResult(format: SubscriptionFormat.unknown, nodes: []);
      }
    }

    final subId = 'sub_${DateTime.now().millisecondsSinceEpoch}';
    final result = SubscriptionParser.parse(rawText, subscriptionId: subId);
    if (result.nodes.isEmpty) {
      _statusIsError = true;
      _statusMessage = '未识别到有效代理节点，请粘贴订阅链接、分享链接、Base64、Clash YAML 或 v2rayNG JSON';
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
    var routeChanged = false;
    if (_routingMode == ProxyRoutingMode.manual) {
      _routingMode = ProxyRoutingMode.subscription;
      _rebuildDriver();
      unawaited(refreshSystemProxyState());
      routeChanged = true;
    }
    _syncSelectorState();
    if (routeChanged) {
      _invalidateRouteMetrics();
      await _persistSetting(Settings.proxyRoutingMode, _routingMode.name);
    }
    await _persistSubscriptionsAndNodes();
    _statusIsError = false;
    _statusMessage = '已导入「$title」：${result.nodes.length} 个节点，可点击「一键测速」检查连通性';
    _safeNotify();
    return result;
  }

  Future<FetchedSubscription> _importFromUrl(String rawUrl, {String? name, bool viaLocalRelay = false}) async {
    _begin('正在获取订阅...');
    try {
      final extracted = SubscriptionParser.extractSubscriptionUrl(rawUrl);
      final targetUrl = extracted?.url ?? rawUrl.replaceFirst('\uFEFF', '').trim();
      final effectiveName = (name != null && name.trim().isNotEmpty) ? name.trim() : extracted?.name;
      final subId = 'sub_${DateTime.now().millisecondsSinceEpoch}';

      final (fetched, usedPort) = await _fetchWithAutoFallback(
        targetUrl,
        subscriptionId: subId,
        fallbackTitle: effectiveName,
        preferLocalRelay: viaLocalRelay,
      );
      if (fetched.parseResult.nodes.isEmpty) {
        throw const FormatException('订阅已下载，但未解析出有效节点（可能为空订阅或非节点内容）');
      }
      await _store.secrets.write(SecretRefs.proxySubscriptionUrl(subId), targetUrl);
      final sub = ProxySubscription(
        id: subId,
        name: (effectiveName != null && effectiveName.isNotEmpty) ? effectiveName : fetched.title,
        format: fetched.parseResult.format,
        hasRemoteUrl: true,
        updatedAt: DateTime.now().toUtc(),
        userInfo: fetched.userInfo,
        announcements: fetched.parseResult.announcements,
        nodeCount: fetched.parseResult.nodes.length,
      );
      _subscriptions = [..._subscriptions, sub];
      _nodes = [..._nodes, ...fetched.parseResult.nodes];
      var routeChanged = false;
      var portChanged = false;
      var modeChanged = false;
      if (usedPort != null && _routingMode != ProxyRoutingMode.localBridge && usedPort != _localRelayPort) {
        _configuredRelayPort = usedPort;
        if (_routingMode == ProxyRoutingMode.subscription) _rebuildDriver();
        routeChanged = true;
        portChanged = true;
      }
      if (_routingMode == ProxyRoutingMode.manual) {
        _routingMode = ProxyRoutingMode.subscription;
        _rebuildDriver();
        unawaited(refreshSystemProxyState());
        routeChanged = true;
        modeChanged = true;
      }
      if (usedPort != null && usedPort == _localRelayPort) _localRelayAlive = true;
      _syncSelectorState();
      if (routeChanged) _invalidateRouteMetrics();
      if (portChanged) await _persistSetting(Settings.proxyLocalRelayPort, _configuredRelayPort);
      if (modeChanged) await _persistSetting(Settings.proxyRoutingMode, _routingMode.name);
      await _persistSubscriptionsAndNodes();
      _statusIsError = false;
      final viaNote = usedPort == null ? '' : '（已自动经本机代理 :$usedPort 拉取）';
      _statusMessage = '订阅「${sub.name}」导入成功（${sub.nodeCount} 节点）$viaNote';
      return fetched;
    } catch (err) {
      _statusIsError = true;
      _statusMessage = _formatImportError(err);
      rethrow;
    } finally {
      _finish();
    }
  }

  Future<(FetchedSubscription, int?)> _fetchWithAutoFallback(
    String targetUrl, {
    required String subscriptionId,
    required bool preferLocalRelay,
    String? fallbackTitle,
  }) async {
    final routes = <(ProxyRoute, int?)>[
      if (preferLocalRelay)
        (HttpProxyRoute('127.0.0.1', _localRelayPort), _localRelayPort)
      else
        (const DirectRoute(), null),
    ];

    Object? firstError;
    try {
      final res = await _fetcher.fetch(
        targetUrl,
        subscriptionId: subscriptionId,
        route: routes.first.$1,
        fallbackTitle: fallbackTitle,
      );
      if (res.parseResult.nodes.isNotEmpty) return (res, routes.first.$2);
    } on Object catch (err) {
      firstError = err;
    }

    // Auto-discover any running local v2rayNG (:10808/:10809) / Clash (:7897/:7890) / sing-box (:2080) and retry.
    final fallbackCandidates = <(ProxyRoute, int?)>[];
    final seenPorts = <int>{if (preferLocalRelay) _localRelayPort};
    try {
      final discovered = await LocalClientDiscovery.probe(timeout: const Duration(milliseconds: 250));
      for (final c in discovered) {
        if (seenPorts.add(c.httpPort)) {
          fallbackCandidates.add((HttpProxyRoute(c.host, c.httpPort), c.httpPort));
        }
      }
    } on Object {
      // Ignore discovery failures.
    }
    if (preferLocalRelay) {
      fallbackCandidates.add((const DirectRoute(), null));
    }

    for (final (route, port) in fallbackCandidates) {
      try {
        final res = await _fetcher.fetch(
          targetUrl,
          subscriptionId: subscriptionId,
          route: route,
          fallbackTitle: fallbackTitle,
        );
        if (res.parseResult.nodes.isNotEmpty) return (res, port);
      } on Object {
        // Continue trying remaining routes.
      }
    }

    if (firstError != null) Error.throwWithStackTrace(firstError, StackTrace.current);
    throw const FormatException('订阅已下载，但未解析出有效节点');
  }

  // Fetch exceptions may include the complete subscription URL.
  static String _formatImportError(Object error) {
    if (error is FormatException) return '订阅导入失败，请检查订阅链接和内容格式';
    return '订阅导入失败，请检查网络与订阅链接，或开启本机代理后重试';
  }

  Future<void> _refreshSubscription(String subId, {bool viaLocalRelay = false}) async {
    final sub = _subscriptions.where((s) => s.id == subId).firstOrNull;
    if (sub == null || !sub.hasRemoteUrl) return;
    _begin('正在刷新「${sub.name}」…');
    try {
      final url = _store.secrets.read(SecretRefs.proxySubscriptionUrl(subId));
      if (url == null || url.isEmpty) {
        _statusIsError = true;
        _statusMessage = '订阅链接缺失，请重新导入';
        return;
      }
      final (fetched, _) = await _fetchWithAutoFallback(
        url,
        subscriptionId: subId,
        fallbackTitle: sub.name,
        preferLocalRelay: viaLocalRelay,
      );
      final idx = _subscriptions.indexWhere((s) => s.id == subId);
      if (idx < 0) return;
      final updated = sub.copyWith(
        format: fetched.parseResult.format,
        updatedAt: DateTime.now().toUtc(),
        userInfo: fetched.userInfo,
        announcements: fetched.parseResult.announcements,
        nodeCount: fetched.parseResult.nodes.length,
      );
      _subscriptions = [..._subscriptions]..[idx] = updated;
      _nodes = [..._nodes.where((n) => n.subscriptionId != subId), ...fetched.parseResult.nodes];
      _syncSelectorState();
      _invalidateRouteMetrics();
      await _persistSubscriptionsAndNodes();
      _statusMessage = '已更新「${updated.name}」 · ${updated.nodeCount} 节点';
    } on Object {
      _statusIsError = true;
      _statusMessage = '刷新失败，已保留原订阅，请检查网络与订阅链接';
    } finally {
      _finish();
    }
  }

  Future<void> _removeSubscription(String subId) async {
    _subscriptions = _subscriptions.where((s) => s.id != subId).toList();
    _nodes = _nodes.where((n) => n.subscriptionId != subId).toList();
    _syncSelectorState();
    _invalidateRouteMetrics();
    try {
      await _store.secrets.write(SecretRefs.proxySubscriptionUrl(subId), null);
    } on Object {
      // Ignore if secret was absent.
    }
    await _persistSubscriptionsAndNodes();
    _statusIsError = false;
    _statusMessage = '订阅已删除';
    _safeNotify();
  }

  Future<void> _persistSetting<T extends Object>(Setting<T> setting, T value) async {
    try {
      await _store.settings.set(setting, value);
    } on Object {
      // Ignore on disposed test store.
    }
  }

  Future<void> _persistSubscriptionsAndNodes() async {
    // The core needs authentication after restart. Keep it out of settings and WebDAV.
    final credentials = {
      for (final node in _nodes)
        if (node.credentials.isNotEmpty) node.id: node.credentials,
    };
    await _store.secrets.write(_credentialsRef, credentials.isEmpty ? null : jsonEncode(credentials));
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

  static List<ProxyNode> _decodeNodes(String raw, String? sealedCredentials) {
    try {
      final credentials = jsonDecode(sealedCredentials ?? '{}') as Map<String, Object?>;
      final list = jsonDecode(raw);
      if (list is! List<Object?>) return const [];
      return [
        for (final item in list)
          if (item is Map<String, Object?>) ProxyNode.fromJson({...item, 'credentials': credentials[item['id']]}),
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
}
