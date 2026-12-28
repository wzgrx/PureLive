part of 'proxy_subscription_host.dart';

extension _ProxyRelay on ProxySubscriptionHost {
  HttpProxyRoute get _relayRoute => HttpProxyRoute('127.0.0.1', _localRelayPort);

  void _rebuildDriver() {
    final old = _selector.driver;
    _embeddedStartup = null;
    _embeddedNodes = const [];
    _embeddedCoreError = null;
    if (_localRelayPort != _configuredRelayPort) _localRelayAlive = false;
    _localRelayPort = _configuredRelayPort;
    _apiLinked = false;
    _clashGroups = const [];
    final useApi = _routingMode == ProxyRoutingMode.localBridge && _clashApiUrl.trim().isNotEmpty;
    if (!useApi || (old is ClashApiBridgeDriver && old.apiBaseUrl != _clashApiUrl)) {
      _nodes = _nodes.where((n) => n.subscriptionId.isNotEmpty || n.clashProxyName == null).toList();
    }
    final ProxyCoreDriver? next;
    if (_routingMode == ProxyRoutingMode.manual) {
      next = null;
    } else if (useApi) {
      next = ClashApiBridgeDriver(
        apiBaseUrl: _clashApiUrl.trim(),
        proxyRoute: _relayRoute,
        secret: clashApiSecret,
        selectorGroup: _clashGroup,
      );
    } else {
      next = LocalRelayDriver(_relayRoute);
    }
    _selector.attachDriver(next, clearCache: old is ClashApiBridgeDriver || useApi);
    unawaited(old?.dispose());
  }

  Future<void> _ensureEmbeddedCore(List<ProxyNode> nodes) async {
    try {
      final selections = _selector.initialSelections;
      final driver = await _embedded!.start(nodes, initialSelections: selections);
      if (_disposed || !identical(nodes, _embeddedNodes)) {
        await driver.dispose();
        return;
      }
      final previous = _selector.driver;
      _selector.attachDriver(
        driver,
        clearCache: true,
        initialSelections: {
          for (final bucket in SiteRoutingBucket.values)
            if (bucket != SiteRoutingBucket.domesticDirect) bucket: selections[bucket] ?? nodes.first.id,
        },
      );
      _localRelayPort = driver.proxyRoute.port;
      _localRelayAlive = true;
      _invalidateRouteMetrics();
      unawaited(previous?.dispose());
      // Rules may have changed while native startup was awaiting readiness.
      await _selector.applyPinnedSelections();
    } on Object catch (error) {
      if (_disposed || !identical(nodes, _embeddedNodes)) return;
      _embeddedCoreError = 'sing-box: ${error.runtimeType}';
    }
    _safeNotify();
  }

  // Diagnostics in manual mode must not implicitly enable smart routing.
  Future<T> _withProbeDriver<T>(Future<T> Function(ProxyCoreDriver) run) async {
    await _embeddedStartup;
    final driver = _selector.driver;
    if (driver != null) return await run(driver);
    final temporary = LocalRelayDriver(_relayRoute);
    try {
      return await run(temporary);
    } finally {
      await temporary.dispose();
    }
  }

  Future<void> _checkRelay() async {
    final port = _localRelayPort;
    final active = _selector.driver;
    final relay = active is LocalRelayDriver ? active : LocalRelayDriver(_relayRoute);
    try {
      final alive = await relay.checkLocalRelayReachable();
      if (!_disposed && port == _localRelayPort && identical(active, _selector.driver)) {
        _localRelayAlive = alive;
      }
    } finally {
      if (!identical(relay, active)) await relay.dispose();
    }
  }

  Future<void> _syncController() async {
    final driver = _selector.driver;
    if (_routingMode != ProxyRoutingMode.localBridge || driver is! ClashApiBridgeDriver) return;
    try {
      final fetched = await driver.fetchProxies();
      if (_disposed || !identical(driver, _selector.driver)) return;
      _clashGroups = fetched.selectorGroups;
      _clashGroup = driver.selectorGroup;
      _apiLinked = _clashGroups.isNotEmpty;
      _nodes = [..._nodes.where((n) => n.subscriptionId.isNotEmpty || n.clashProxyName == null), ...fetched.nodes];
      _syncSelectorState();
      _selector.syncSharedActiveNode(fetched.activeSelection);
      await _selector.applyPinnedSelections();
      if (_disposed || !identical(driver, _selector.driver)) return;
      await _persistSetting(Settings.proxyClashGroup, _clashGroup);
      await _persistSubscriptionsAndNodes();
      if (!_apiLinked) {
        _statusIsError = true;
        _statusMessage = 'Clash 已响应，请在客户端添加可切换的策略组';
      } else {
        _statusMessage = '已同步 ${fetched.nodes.length} 个 Clash 节点 · 策略组 $_clashGroup';
      }
    } on Object {
      if (_disposed || !identical(driver, _selector.driver)) return;
      _apiLinked = false;
      _statusIsError = true;
      _statusMessage = 'Clash API 连接失败，请检查控制地址、密钥与策略组';
    }
  }

  Future<void> _applyBridge({
    required int relayPort,
    required String api,
    required String secret,
    required String group,
    bool takeOver = false,
  }) async {
    _begin('正在检查本机代理端口…');
    try {
      final changedApi = api.trim() != _clashApiUrl;
      if (secret.trim().isNotEmpty || (changedApi && clashApiSecret.isNotEmpty)) {
        // A different controller must not inherit credentials for the previous one.
        await _store.secrets.write(SecretRefs.proxyClashSecret, secret.trim().isEmpty ? null : secret.trim());
      }
      _configuredRelayPort = relayPort.clamp(1, 65535);
      _localRelayAlive = false;
      _clashApiUrl = api.trim();
      _clashGroup = group.trim().isEmpty ? 'PROXY' : group.trim();
      if (takeOver) _routingMode = ProxyRoutingMode.localBridge;
      _rebuildDriver();
      _syncSelectorState();
      _invalidateRouteMetrics();
      await _persistSetting(Settings.proxyLocalRelayPort, _configuredRelayPort);
      await _persistSetting(Settings.proxyClashApiUrl, _clashApiUrl);
      await _persistSetting(Settings.proxyClashGroup, _clashGroup);
      if (takeOver) await _persistSetting(Settings.proxyRoutingMode, _routingMode.name);
      await _checkRelay();
      _statusMessage = switch (_routingMode) {
        ProxyRoutingMode.manual => '端口已保存，切换至「本机软件接管」即可使用',
        ProxyRoutingMode.subscription => '已更新订阅分流端口 :$_localRelayPort',
        ProxyRoutingMode.localBridge => '已接管 $activeRelayLabel，海外走代理，国内直连',
      };
      await _syncController();
      if (!_localRelayAlive) {
        _statusIsError = true;
        _statusMessage = '本机端口 :$_localRelayPort 未监听，请检查客户端的 HTTP 或 Mixed 端口';
      }
    } on Object {
      _statusIsError = true;
      _statusMessage = '保存本机代理配置失败，请检查密钥存储';
    } finally {
      _finish();
    }
  }
}
