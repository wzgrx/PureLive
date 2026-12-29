import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:live_net/live_net.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:test/test.dart';

ProxyNode _node(int index) => ProxyNode(
  id: 'n$index',
  name: 'Label $index',
  server: 'proxy.invalid',
  port: 443,
  protocol: ProxyProtocol.http,
  regionCode: 'SG',
);

NodeProbeResult _probe(ProxyNode node, int ms, [double? speed]) => NodeProbeResult(
  nodeId: node.id,
  site: 'twitch',
  reachable: true,
  unlocked: ms > 0,
  ttfbMs: ms,
  throughputMbps: speed,
  probedAt: DateTime.now().toUtc(),
);

final class _RaceDriver implements ProxyCoreDriver {
  int inFlight = 0;
  int maxParallel = 0;
  int probes = 0;
  final speeds = <String>[];
  String? active;
  SiteRoutingBucket? switchedBucket;
  Completer<void>? waitForSpeed;
  final speedStarted = Completer<void>();
  bool downloading = false;

  @override
  Future<int?> verifyNodeUnlock(String nodeName, Uri probeUrl, {Duration timeout = const Duration(seconds: 3)}) async =>
      null;

  @override
  bool isRunning = true;

  @override
  ProxyDriverKind get kind => ProxyDriverKind.singBoxLoopback;

  @override
  Future<void> dispose() async => isRunning = false;

  @override
  HttpProxyRoute? routeForBucket(SiteRoutingBucket bucket) =>
      bucket == SiteRoutingBucket.overseasGlobal ? const HttpProxyRoute('127.0.0.1', 10809) : null;

  @override
  Future<NodeProbeResult> probeNode(
    ProxyNode node, {
    required Uri probeUrl,
    String? site,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (site == 'twitch') expect(probeUrl.host, 'static-cdn.jtvnw.net');
    probes++;
    inFlight++;
    if (inFlight > maxParallel) maxParallel = inFlight;
    await Future<void>.value();
    inFlight--;
    return _probe(node, int.parse(node.id.substring(1)) * 40);
  }

  @override
  Future<double?> measureNodeThroughputMbps(
    ProxyNode node, {
    Uri? speedUrl,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    expect(inFlight, 0);
    expect(downloading, isFalse);
    downloading = true;
    speeds.add(node.id);
    if (!speedStarted.isCompleted) speedStarted.complete();
    await waitForSpeed?.future;
    await Future<void>.value();
    downloading = false;
    return node.id == 'n4' ? 25 : 3;
  }

  @override
  Future<bool> selectNodeForBucket(SiteRoutingBucket bucket, ProxyNode node) async {
    switchedBucket = bucket;
    active = node.id;
    return true;
  }
}

final class _LoopbackBridge extends ClashApiBridgeDriver {
  new(int api, int proxy)
    : super(
        apiBaseUrl: 'http://127.0.0.1:$api',
        proxyRoute: const HttpProxyRoute('127.0.0.1', 1),
        probeRoute: HttpProxyRoute('127.0.0.1', proxy),
        probeSelector: 'sel-probe',
        bucketSelectors: {SiteRoutingBucket.overseasGlobal: 'live'},
      );

  @override
  Future<int?> verifyNodeUnlock(String nodeName, Uri probeUrl, {Duration timeout = const Duration(seconds: 3)}) =>
      super.verifyNodeUnlock(nodeName, Uri.parse('http://fixture.invalid/'), timeout: timeout);
}

void main() {
  test('P1-03 failed readiness rolls back before queued start and stale stop', () async {
    final lifecycle = ProxyCoreLifecycle();
    final ready = Completer<void>();
    final events = <String>[];
    late Object stale;
    final first = lifecycle.start((session) async {
      stale = session;
      events.add('start1');
      await ready.future;
      throw StateError('not ready');
    }, () => events.add('stop1'));
    final second = lifecycle.start((session) async {
      events.add('start2');
      return session;
    }, () => events.add('stop2'));
    await Future<void>.value();
    expect(events, ['start1']);
    ready.complete();
    await expectLater(first, throwsStateError);
    final active = await second;
    await lifecycle.stop(stale);
    expect(lifecycle.owns(active), isTrue);
    await lifecycle.stop();
    expect(events, ['start1', 'stop1', 'start2', 'stop2']);
  });

  test('P1-04/05 domestic overrides share the live global selection and exclude its failure', () async {
    final driver = _RaceDriver();
    final selector = LiveNodeSelector(strategy: NodeSelectionStrategy.lowestLatency)
      ..attachDriver(driver)
      ..setNodes([_node(1), _node(2)])
      ..setSiteRules([
        const SiteProxyRule(site: 'douyin', mode: SiteRouteMode.proxyAuto),
        const SiteProxyRule(site: 'bilibili', mode: SiteRouteMode.pinnedNode, pinnedNodeId: 'n2'),
      ]);
    expect(selector.activeRouteForSite('douyin'), isNotNull);
    await selector.selectBestNodeForSite('douyin');
    expect(driver.switchedBucket, SiteRoutingBucket.overseasGlobal);
    expect(selector.activeNodeFor('twitch')?.id, 'n1');
    await selector.selectBestNodeForSite('bilibili');
    expect(driver.switchedBucket, SiteRoutingBucket.overseasGlobal);
    expect(selector.activeNodeFor('youtube')?.id, 'n2');
    await selector.selectNode('twitch', _node(1));
    expect(selector.activeNodeFor('youtube')?.id, 'n1');
    final event = await selector.reportPlaybackEvent('douyin', failedOrStalled: true);
    expect(event?.previousNode?.id, 'n1');
    expect(event?.nextNode.id, 'n2');
    expect(driver.switchedBucket, SiteRoutingBucket.overseasGlobal);
    expect(selector.activeNodeFor('twitch')?.id, 'n2');
    expect(selector.activeNodeFor('huya'), isNull);
  });

  test('P1-06 restore valid pins in native config and bridge without automatic selection', () async {
    final selector = LiveNodeSelector()
      ..setNodes([_node(1), _node(2)])
      ..setSiteRules([
        const SiteProxyRule(site: 'douyin', mode: SiteRouteMode.pinnedNode, pinnedNodeId: 'n2'),
        const SiteProxyRule(site: 'soop', mode: SiteRouteMode.pinnedNode, pinnedNodeId: 'missing'),
      ]);
    const bucket = SiteRoutingBucket.overseasGlobal;
    expect(selector.initialSelections, {bucket: 'n2'});
    final config = SingBoxConfigBuilder.buildLoopbackConfig(
      nodes: selector.nodes,
      bucketPorts: {bucket: 10801},
      clashApiPort: 10802,
      clashApiSecret: 'test',
      initialSelections: selector.initialSelections,
    );
    expect((config['outbounds']! as List<Map<String, Object?>>).last['default'], 'n2');
    final bridge = _RaceDriver();
    selector.attachDriver(bridge);
    await selector.applyPinnedSelections();
    expect(bridge.active, 'n2');
    expect(bridge.probes, 0);
    expect(selector.activeNodeFor('twitch')?.id, 'n2');
  });

  for (final pin in [true, false]) {
    test('P1-07 pending speed race yields to manual ${pin ? "pin" : "strategy"} change', () async {
      final driver = _RaceDriver()..waitForSpeed = Completer<void>();
      final selector = LiveNodeSelector()
        ..attachDriver(driver)
        ..setNodes([_node(1), _node(4)]);
      final race = selector.selectBestNodeForSite('twitch');
      await driver.speedStarted.future;
      if (pin) {
        selector.setSiteRules([
          const SiteProxyRule(site: 'twitch', mode: SiteRouteMode.pinnedNode, pinnedNodeId: 'n1'),
        ]);
        await selector.applyPinnedSelections();
      } else {
        selector.strategy = NodeSelectionStrategy.lowestLatency;
      }
      driver.waitForSpeed!.complete();
      expect(await race, isEmpty);
      expect(driver.active, pin ? 'n1' : null);
    });
  }

  test('P1-08 positive delays cannot mask 403/407/429/451 from isolated HTTP probes', () async {
    final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => api.close(force: true));
    addTearDown(() => proxy.close(force: true));
    const codes = {'n1': 403, 'n2': 407, 'n3': 429, 'n4': 451, 'n5': 302};
    String? probing;
    String? active;
    api.listen((req) async {
      if (req.method == 'GET') {
        req.response.write(jsonEncode({'delay': int.parse(req.uri.pathSegments[1].substring(1))}));
      } else {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;
        final name = body['name']! as String;
        if (req.uri.path.endsWith('sel-probe')) {
          probing = name;
        } else {
          active = name;
        }
        req.response.statusCode = 204;
      }
      await req.response.close();
    });
    proxy.listen((req) async {
      expect(req.method, 'HEAD');
      req.response.statusCode = codes[probing]!;
      await req.response.close();
    });
    final driver = _LoopbackBridge(api.port, proxy.port);
    addTearDown(driver.dispose);
    final selector = LiveNodeSelector(strategy: NodeSelectionStrategy.lowestLatency)
      ..attachDriver(driver)
      ..setNodes([for (var i = 1; i <= 5; i++) _node(i)]);
    final ranked = await selector.selectBestNodeForSite('twitch');
    expect(ranked.single.node.id, 'n5');
    expect(active, 'n5');
    for (final entry in codes.entries) {
      final result = selector.probeResultFor(entry.key, site: 'twitch')!;
      expect(result.httpStatus, entry.value);
      expect(result.unlocked, entry.value == 302);
    }
  });

  test('all three strategies prefer distinct winners and penalize crawling nodes', () {
    final scorer = LiveNodeScorer();
    final candidates = [
      (_node(1), _probe(_node(1), 40, 3)),
      (_node(2), _probe(_node(2), 240, 20)),
      (_node(3), _probe(_node(3), 720, 25)),
    ];
    String winner(NodeSelectionStrategy strategy) =>
        scorer.rank(site: 'twitch', candidates: candidates, strategy: strategy).first.node.id;
    expect(winner(NodeSelectionStrategy.lowestLatency), 'n1');
    expect(winner(NodeSelectionStrategy.highestSpeed), 'n3');
    expect(winner(NodeSelectionStrategy.balanced), 'n2');
    final probe = _probe(_node(1), 40, 1);
    expect(probe.copyWith().throughputMbps, 1);
    const speed = NodeSelectionStrategy.highestSpeed;
    final slow = scorer.score(node: _node(1), site: 'twitch', probe: probe, strategy: speed);
    expect(slow.score, closeTo(0.68 / 25 + 0.16 + 0.085 + 0.06 - 0.20, 1e-9));
  });

  test('probe listener and selector are opt-in, isolated and deduplicated', () {
    Map<String, Object?> config([int? port]) => SingBoxConfigBuilder.buildLoopbackConfig(
      nodes: [_node(1), _node(2), _node(1)],
      bucketPorts: {SiteRoutingBucket.overseasJapan: 10801},
      clashApiPort: 10901,
      clashApiSecret: 'test',
      probePort: port,
    );
    expect(jsonEncode(config()), isNot(contains('in-probe')));
    final result = config(10802);
    expect(
      result['inbounds'],
      contains(equals({'type': 'mixed', 'tag': 'in-probe', 'listen': '127.0.0.1', 'listen_port': 10802})),
    );
    final selector = (result['outbounds']! as List<Map<String, Object?>>).last;
    expect(selector['type'], 'selector');
    expect(selector['tag'], 'sel-probe');
    expect(selector['outbounds'], ['n1', 'n2', 'direct']);
    final route = result['route']! as Map<String, Object?>;
    final rule = (route['rules']! as List<Map<String, Object?>>).last;
    expect(rule['inbound'], ['in-probe']);
    expect(rule['outbound'], 'sel-probe');
    expect(route['default_domain_resolver'], 'dns-direct');
    expect(result['dns'], {
      'servers': [
        {'type': 'udp', 'tag': 'dns-direct', 'server': '223.5.5.5'},
        {'type': 'udp', 'tag': 'dns-fallback', 'server': '1.1.1.1'},
      ],
      'final': 'dns-direct',
    });
    expect(result, isNot(contains('endpoints')));
  });

  test('sing-box selectors include WireGuard endpoints alongside native AnyTLS outbounds', () {
    final wg = UriNodeParser.parseLine('wg://priv@wg.example.net:51820?publickey=pub')!;
    final any = UriNodeParser.parseLine('anytls://pass@tls.example.net:443?sni=example.net')!;
    final config = SingBoxConfigBuilder.buildLoopbackConfig(
      nodes: [wg, any],
      bucketPorts: {SiteRoutingBucket.overseasGlobal: 10801},
      clashApiPort: 10901,
      clashApiSecret: 'test',
    );
    expect(SingBoxConfigBuilder.convertNodeToOutbound(wg), isNull);
    final endpoint = (config['endpoints']! as List<Map<String, Object?>>).single;
    expect(endpoint['type'], 'wireguard');
    expect(endpoint['tag'], wg.id);
    expect(endpoint['address'], ['10.0.0.2/32']);
    expect(endpoint['private_key'], 'priv');
    final peer = (endpoint['peers']! as List<Map<String, Object?>>).single;
    expect(peer['address'], wg.server);
    expect(peer['port'], wg.port);
    expect(peer['public_key'], 'pub');
    expect(peer['allowed_ips'], ['0.0.0.0/0', '::/0']);
    final outbounds = config['outbounds']! as List<Map<String, Object?>>;
    expect(outbounds.map((entry) => entry['type']), ['direct', 'anytls', 'selector']);
    expect(outbounds[1]['password'], 'pass');
    expect(outbounds[1]['tls'], {'enabled': true, 'server_name': 'example.net'});
    expect(outbounds.last['outbounds'], [wg.id, any.id, 'direct']);
  });

  test('parallel probe cap, fastest four healthy downloads, caches and failover', () async {
    final driver = _RaceDriver();
    final selector = LiveNodeSelector(strategy: NodeSelectionStrategy.highestSpeed)
      ..attachDriver(driver)
      ..setNodes(List.generate(13, _node));
    final ranked = await selector.selectBestNodeForSite('twitch');
    expect(driver.probes, 12);
    expect(driver.maxParallel, 12);
    expect(driver.speeds, ['n1', 'n2', 'n3', 'n4']);
    expect(ranked.first.node.id, 'n4');
    expect(driver.active, 'n4');
    expect(selector.probeResultFor('n4')?.throughputMbps, 25);
    expect(selector.probeResultFor('n4', site: 'twitch')?.throughputMbps, 25);
    final event = await selector.reportPlaybackEvent('twitch', failedOrStalled: true);
    expect(event?.previousNode?.id, 'n4');
    expect(event?.nextNode.id, isNot('n4'));
    expect(driver.active, event?.nextNode.id);
  });

  test('latency-only skips speed unless requested, same-node retry is not a switch', () async {
    final driver = _RaceDriver();
    final selector = LiveNodeSelector(strategy: NodeSelectionStrategy.lowestLatency)
      ..attachDriver(driver)
      ..setNodes([_node(1)]);
    await selector.selectBestNodeForSite('twitch');
    expect(driver.speeds, isEmpty);
    await selector.selectBestNodeForSite('twitch', measureSpeed: true);
    expect(driver.speeds, ['n1']);
    expect(await selector.reportPlaybackEvent('twitch', failedOrStalled: true), isNull);
  });

  for (final isolated in [true, false]) {
    test('real loopback transfer, HTML/small rejection and selector restoration (isolated=$isolated)', () async {
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => api.close(force: true));
      addTearDown(() => proxy.close(force: true));
      final calls = <String>[];
      api.listen((req) async {
        if (req.method == 'GET') {
          calls.add('read ${req.uri.path}');
          req.response.write(jsonEncode({'now': 'old'}));
        } else {
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;
          calls.add('${req.uri.path} ${body['name']}');
          req.response.statusCode = 204;
        }
        await req.response.close();
      });
      proxy.listen((req) async {
        expect(req.uri.host, 'payload.invalid');
        final res = req.response;
        if (req.uri.path == '/html') {
          res.headers.contentType = ContentType.html;
          res.write('<html>error</html>');
        } else {
          res.add(List.filled(1024, 1));
          if (req.uri.path == '/valid') {
            await res.flush();
            await Future<void>.delayed(const Duration(seconds: 1));
            res.add(List.filled(64 * 1024, 1));
          }
        }
        await res.close();
      });
      final route = HttpProxyRoute('127.0.0.1', proxy.port);
      const bucket = SiteRoutingBucket.overseasJapan;
      final bridge = ClashApiBridgeDriver(
        apiBaseUrl: 'http://127.0.0.1:${api.port}',
        proxyRoute: isolated ? const HttpProxyRoute('127.0.0.1', 1) : route,
        bucketRoutes: isolated ? {bucket: route} : null,
        bucketSelectors: isolated ? {bucket: 'sel-jp'} : null,
        probeRoute: isolated ? route : null,
        probeSelector: isolated ? 'sel-probe' : null,
      );
      addTearDown(bridge.dispose);
      expect(bridge.routeForBucket(bucket), route);
      expect(bridge.routeForBucket(SiteRoutingBucket.domesticDirect), isNull);
      expect(await bridge.selectNodeForBucket(bucket, _node(2)), isTrue);
      expect(calls.single, isolated ? '/proxies/sel-jp n2' : '/proxies/PROXY Label 2');
      calls.clear();
      Future<double?> measure(String path) =>
          bridge.measureNodeThroughputMbps(_node(1), speedUrl: Uri.parse('http://payload.invalid/$path'));
      expect(await measure('valid'), inInclusiveRange(0.1, 0.7));
      expect(await measure('html'), isNull);
      expect(await measure('small'), isNull);
      expect(calls, [
        for (var i = 0; i < 3; i++)
          if (isolated)
            '/proxies/sel-probe n1'
          else ...[
            'read /proxies/PROXY',
            '/proxies/PROXY Label 1',
            '/proxies/PROXY old',
          ],
      ]);
    });
  }

  test('P1-02 external single-selector Clash syncs active node across all buckets on switch and failover', () async {
    final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => api.close(force: true));
    var current = 'Label 1';
    api.listen((req) async {
      if (req.method == 'GET' && req.uri.path == '/proxies/PROXY') {
        req.response.write(jsonEncode({'now': current}));
      } else if (req.method == 'GET' && req.uri.path.endsWith('/delay')) {
        final name = Uri.decodeComponent(req.uri.path.split('/')[2]);
        final delay = switch (name) {
          'Label 1' => 120,
          'Label 2' => 40,
          'Label 3' => 60,
          _ => 200,
        };
        req.response.write(jsonEncode({'delay': delay}));
      } else if (req.method == 'PUT' && req.uri.path == '/proxies/PROXY') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;
        current = body['name']! as String;
        req.response.statusCode = 204;
      }
      await req.response.close();
    });

    final bridge = ClashApiBridgeDriver(
      apiBaseUrl: 'http://127.0.0.1:${api.port}',
      proxyRoute: const HttpProxyRoute('127.0.0.1', 7897),
    );
    addTearDown(bridge.dispose);
    final nodes = [_node(1), _node(2), _node(3)];
    final selector = LiveNodeSelector(strategy: NodeSelectionStrategy.lowestLatency)
      ..attachDriver(bridge)
      ..setNodes(nodes)
      ..syncSharedActiveNode('Label 1');

    expect(selector.activeNodeFor('twitch')?.id, 'n1');
    expect(selector.activeNodeFor('soop')?.id, 'n1');

    // Korea bucket switches shared selector to n2 -> global bucket must see n2 too.
    expect(await selector.selectNode('soop', nodes[1]), isTrue);
    expect(current, 'Label 2');
    expect(selector.activeNodeFor('twitch')?.id, 'n2');

    // Global failover must exclude the REAL active failing node n2 and switch to n3.
    final event = await selector.reportPlaybackEvent('twitch', failedOrStalled: true);
    expect(event?.previousNode?.id, 'n2');
    expect(event?.nextNode.id, 'n3');
    expect(current, 'Label 3');
  });

  test(
    'P1-02a/b cold-start failover reads remote Clash active node & single-selector applies latest pin only',
    () async {
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => api.close(force: true));
      var current = 'Label 1';
      final commits = <String>[];
      api.listen((req) async {
        if (req.method == 'GET' && req.uri.path == '/proxies/PROXY') {
          req.response.write(jsonEncode({'now': current}));
        } else if (req.method == 'GET' && req.uri.path.endsWith('/delay')) {
          final name = Uri.decodeComponent(req.uri.path.split('/')[2]);
          req.response.write(jsonEncode({'delay': name == 'Label 1' ? 20 : 50}));
        } else if (req.method == 'PUT' && req.uri.path == '/proxies/PROXY') {
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;
          current = body['name']! as String;
          commits.add(current);
          req.response.statusCode = 204;
        }
        await req.response.close();
      });

      final bridge = ClashApiBridgeDriver(
        apiBaseUrl: 'http://127.0.0.1:${api.port}',
        proxyRoute: const HttpProxyRoute('127.0.0.1', 7897),
      );
      addTearDown(bridge.dispose);
      final nodes = [_node(1), _node(2), _node(3)];
      final selector = LiveNodeSelector(strategy: NodeSelectionStrategy.lowestLatency)
        ..attachDriver(bridge)
        ..setNodes(nodes);

      // P1-02a: Cold start without prior sync — failover queries GET /proxies/PROXY, sees Label 1, switches away!
      final event = await selector.reportPlaybackEvent('twitch', failedOrStalled: true);
      expect(event?.previousNode?.id, 'n1');
      expect(event?.nextNode.id, isNot('n1'));
      expect(current, isNot('Label 1'));

      // P1-02b: Douyin -> n1, CHZZK -> n2, Twitch -> n3 => single-selector replay commits ONLY n3 (latest!).
      commits.clear();
      selector.setSiteRules([
        const SiteProxyRule(site: 'douyin', mode: SiteRouteMode.pinnedNode, pinnedNodeId: 'n1'),
        const SiteProxyRule(site: 'chzzk', mode: SiteRouteMode.pinnedNode, pinnedNodeId: 'n2'),
        const SiteProxyRule(site: 'twitch', mode: SiteRouteMode.pinnedNode, pinnedNodeId: 'n3'),
      ]);
      await selector.applyPinnedSelections();
      expect(commits, ['Label 3']);
      expect(current, 'Label 3');
    },
  );

  test('P1-02a duplicate names, external client switch, and query failure never fake-switch to same outlet', () async {
    final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => api.close(force: true));
    var current = 'Label 1';
    var failQuery = false;
    api.listen((req) async {
      if (req.method == 'GET' && (req.uri.path == '/proxies/PROXY' || req.uri.path == '/proxies')) {
        if (failQuery) {
          req.response.statusCode = 500;
        } else if (req.uri.path == '/proxies/PROXY') {
          req.response.write(jsonEncode({'now': current}));
        } else {
          req.response.write(
            jsonEncode({
              'proxies': {
                'PROXY': {'type': 'Selector', 'now': current},
              },
            }),
          );
        }
      } else if (req.method == 'GET' && req.uri.path.endsWith('/delay')) {
        final name = Uri.decodeComponent(req.uri.path.split('/')[2]);
        req.response.write(jsonEncode({'delay': name == 'Label 1' ? 15 : 40}));
      } else if (req.method == 'PUT' && req.uri.path == '/proxies/PROXY') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;
        current = body['name']! as String;
        req.response.statusCode = 204;
      }
      await req.response.close();
    });

    final bridge = ClashApiBridgeDriver(
      apiBaseUrl: 'http://127.0.0.1:${api.port}',
      proxyRoute: const HttpProxyRoute('127.0.0.1', 7897),
    );
    addTearDown(bridge.dispose);
    const subDup = ProxyNode(
      id: 'sub-1',
      subscriptionId: 'sub',
      name: 'Label 1',
      protocol: ProxyProtocol.vless,
      server: '1.invalid',
      port: 443,
      regionCode: 'SG',
    );
    final selector = LiveNodeSelector(strategy: NodeSelectionStrategy.lowestLatency)
      ..attachDriver(bridge)
      ..setNodes([subDup, _node(1), _node(2), _node(3)]);

    // 1) Duplicate target name 'Label 1' excluded across BOTH sub-1 and n1 -> switches away.
    final ev1 = await selector.reportPlaybackEvent('twitch', failedOrStalled: true);
    expect(ev1, isNotNull);
    expect(current, isNot('Label 1'));

    // 2) External client independently switches Clash back to 'Label 1' -> failover queries remote and leaves.
    current = 'Label 1';
    final ev2 = await selector.reportPlaybackEvent('youtube', failedOrStalled: true);
    expect(ev2, isNotNull);
    expect(current, isNot('Label 1'));

    // 3) Remote query fails (HTTP 500) -> refuses blind fake failover and returns null.
    final before = current;
    failQuery = true;
    final ev3 = await selector.reportPlaybackEvent('kick', failedOrStalled: true);
    expect(ev3, isNull);
    expect(current, before);
  });

  test('fetchActiveSelection never mutates missing selectorGroup and serializes behind probe switches', () async {
    final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => api.close(force: true));
    addTearDown(() => proxy.close(force: true));
    var current = 'Label 1';
    var missingGroup = false;
    final puts = <String>[];
    final speedHold = Completer<void>();
    final speedEntered = Completer<void>();
    api.listen((req) async {
      if (req.method == 'GET' && req.uri.path == '/proxies/PROXY') {
        if (missingGroup) {
          req.response.statusCode = 404;
        } else {
          req.response.write(jsonEncode({'now': current}));
        }
      } else if (req.method == 'GET' && req.uri.path == '/proxies') {
        req.response.write(
          jsonEncode({
            'proxies': {
              'OTHER': {'type': 'Selector', 'now': 'Label 2'},
            },
          }),
        );
      } else if (req.method == 'PUT') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;
        current = body['name']! as String;
        puts.add('${req.uri.path} $current');
        req.response.statusCode = 204;
      }
      await req.response.close();
    });
    proxy.listen((req) async {
      if (!speedEntered.isCompleted) speedEntered.complete();
      await speedHold.future;
      req.response.add(List.filled(1024, 1));
      await req.response.close();
    });

    final bridge = ClashApiBridgeDriver(
      apiBaseUrl: 'http://127.0.0.1:${api.port}',
      proxyRoute: HttpProxyRoute('127.0.0.1', proxy.port),
    );
    addTearDown(bridge.dispose);

    // 1) Missing group returns null and never mutates selectorGroup or writes to OTHER.
    missingGroup = true;
    expect(await bridge.fetchActiveSelection(), isNull);
    expect(bridge.selectorGroup, 'PROXY');
    expect(puts, isEmpty);

    // 2) Concurrent probe switch: fetchActiveSelection waits for restore and observes true outlet 'Label 1'.
    missingGroup = false;
    final probeFuture = bridge.measureNodeThroughputMbps(_node(2), speedUrl: Uri.parse('http://payload.invalid/x'));
    await speedEntered.future;
    final activeFuture = bridge.fetchActiveSelection();
    speedHold.complete();
    await probeFuture;
    expect(await activeFuture, 'Label 1');
  });
}
