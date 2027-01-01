part of 'proxy_subscription_host.dart';

/// System proxy detection and opt-in control of external Clash clients.
extension ProxySystemAndBridgeOps on ProxySubscriptionHost {
  /// Whether the local bridge may change the external client's selector.
  bool get allowClashControl => _allowClashControl;

  /// Settings from the most recent system probe.
  SystemProxySnapshot get systemProxySnapshot => _systemProxySnapshot;

  /// Whether subscription routing may overlap an existing tunnel.
  bool get outerVpnConflictActive => _routingMode == ProxyRoutingMode.subscription && _outerSystemVpnDetected;

  /// Applies control changes immediately to the external bridge.
  Future<void> setAllowClashControl(bool enabled) async {
    if (_allowClashControl == enabled) return;
    _allowClashControl = enabled;
    if (_routingMode == ProxyRoutingMode.localBridge) {
      _rebuildDriver();
      _syncSelectorState();
      _invalidateRouteMetrics();
    }
    await _persistSetting(Settings.proxyAllowClashControl, enabled);
    if (!_disposed && _routingMode == ProxyRoutingMode.localBridge) {
      await _checkRelay();
      if (enabled) await _syncController();
    }
    _safeNotify();
  }

  /// Refreshes system routing and detects overlapping VPNs without starting a core.
  Future<void> refreshSystemProxyState() async {
    final generation = ++_systemProbeGeneration;
    final inTest = ProxySubscriptionHost._inFlutterTest;
    final readProxy = systemProxyProbe ?? (inTest ? null : SystemProxyPlatformProbe.readSystemProxy);
    final detectVpn = outerVpnProbe ?? (inTest ? null : SystemProxyPlatformProbe.detectOuterSystemVpn);
    final snapshot = await readProxy?.call() ?? SystemProxySnapshot.none;
    final vpn = await detectVpn?.call() ?? false;
    if (_disposed || generation != _systemProbeGeneration) return;

    final previous = _systemProxySnapshot;
    _systemProxySnapshot = snapshot;
    _outerSystemVpnDetected = vpn;
    if (_routingMode == ProxyRoutingMode.system) {
      _localRelayAlive = snapshot.hasUsableHttpProxy;
      if (snapshot.isSocksOnly) {
        _statusIsError = true;
        _statusMessage = '检测到系统仅开启 SOCKS 代理 (${snapshot.socksOnlyEndpoint})，请在代理客户端开启 HTTP / Mixed 端口';
      } else if (snapshot.isUnsupportedTlsProxy) {
        _statusIsError = true;
        _statusMessage = '检测到系统配置了 HTTPS 加密传输代理 (${snapshot.unsupportedTlsProxyEndpoint})，请改用本机 HTTP / Mixed 端口';
      } else if ((previous.isSocksOnly || previous.isUnsupportedTlsProxy) &&
          _statusMessage?.startsWith('检测到系统') == true) {
        _statusIsError = false;
        _statusMessage = null;
      }
    }
    if (previous.httpProxyRoute != snapshot.httpProxyRoute ||
        previous.httpsProxyRoute != snapshot.httpsProxyRoute ||
        !listEquals(previous.bypassRules, snapshot.bypassRules)) {
      _invalidateRouteMetrics();
    }
    _safeNotify();
  }
}

extension _ProxyRelay on ProxySubscriptionHost {
  String get _activeRelayLabel {
    if (_routingMode == ProxyRoutingMode.system) {
      if (_systemProxySnapshot.httpRoute case final r?) return '系统代理 ${r.host}:${r.port}';
      if (_systemProxySnapshot.isSocksOnly) return '系统仅 SOCKS (${_systemProxySnapshot.socksOnlyEndpoint})';
      if (_systemProxySnapshot.isUnsupportedTlsProxy) {
        return '系统 HTTPS 传输代理不支持 (${_systemProxySnapshot.unsupportedTlsProxyEndpoint})';
      }
      return '未检测到系统 HTTP 代理';
    }
    if (embeddedCoreActive) return '内置 sing-box 核心';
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
    final useApi = _routingMode == ProxyRoutingMode.localBridge && _allowClashControl && _clashApiUrl.trim().isNotEmpty;
    if (!useApi || (old is ClashApiBridgeDriver && old.apiBaseUrl != _clashApiUrl)) {
      _nodes = _nodes.where((n) => n.subscriptionId.isNotEmpty || n.clashProxyName == null).toList();
    }
    final ProxyCoreDriver? next;
    if (_routingMode == ProxyRoutingMode.manual) {
      next = null;
    } else if (_routingMode == ProxyRoutingMode.system) {
      next = SystemProxyDriver(readSnapshot: () => _systemProxySnapshot);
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
    if (_routingMode == ProxyRoutingMode.system) {
      _localRelayAlive = _systemProxySnapshot.hasUsableHttpProxy;
      return;
    }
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
    bool? allowClashControl,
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
      if (allowClashControl != null) _allowClashControl = allowClashControl;
      _rebuildDriver();
      _syncSelectorState();
      _invalidateRouteMetrics();
      await _persistSetting(Settings.proxyLocalRelayPort, _configuredRelayPort);
      await _persistSetting(Settings.proxyClashApiUrl, _clashApiUrl);
      await _persistSetting(Settings.proxyClashGroup, _clashGroup);
      if (allowClashControl != null) await _persistSetting(Settings.proxyAllowClashControl, allowClashControl);
      if (takeOver) await _persistSetting(Settings.proxyRoutingMode, _routingMode.name);
      await _checkRelay();
      _statusMessage = switch (_routingMode) {
        ProxyRoutingMode.manual => '端口已保存，切换至「本机软件接管」即可使用',
        ProxyRoutingMode.subscription => '已更新订阅分流端口 :$_localRelayPort',
        ProxyRoutingMode.localBridge => '已接管 $activeRelayLabel，海外走代理，国内直连',
        ProxyRoutingMode.system => '已保存桥接端口，当前仍处于「跟随系统代理」模式',
      };
      await _syncController();
      if (_routingMode != ProxyRoutingMode.system && !_localRelayAlive) {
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
