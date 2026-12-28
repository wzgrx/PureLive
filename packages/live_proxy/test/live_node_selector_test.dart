import 'dart:convert';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:test/test.dart';

void main() {
  group('Real loopback Clash API Bridge, Local Relay & SmartProxyPolicy E2E', () {
    test('discovers local client, probes real Clash API /delay, enforces geo-affinity & failover', () async {
      final selectedCalls = <String>[];
      final probedUrls = <String, List<String>>{};
      var currentProxy = 'US-01';
      var jp1Broken = false;

      // Real OS loopback HTTP server acting as Clash / Mihomo External Controller API.
      final apiServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      // Real OS loopback socket acting as Clash/v2ray data-plane proxy port.
      final dataPortServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final sub = dataPortServer.listen((socket) => socket.destroy());

      apiServer.listen((req) async {
        final path = req.uri.path;
        if (req.headers.value(HttpHeaders.authorizationHeader) != 'Bearer test-secret') {
          req.response
            ..statusCode = 401
            ..close().ignore();
          return;
        }
        if (req.method == 'GET' && path == '/proxies') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'proxies': {
                  'PROXY': {'type': 'Selector', 'now': currentProxy},
                  'JP-Tokyo-01': {'type': 'VLESS'},
                  'JP-Osaka-02': {'type': 'Hysteria2'},
                  'KR-Seoul-01': {'type': 'VMess'},
                  'SG-Fast-01': {'type': 'Trojan'},
                  'HK-Blocked-01': {'type': 'Shadowsocks'},
                  '剩余流量：99GB': {'type': 'Shadowsocks'},
                },
              }),
            );
          await req.response.close();
          return;
        }
        if (req.method == 'GET' && path.endsWith('/delay')) {
          final rawName = Uri.decodeComponent(path.substring('/proxies/'.length, path.length - '/delay'.length));
          final targetUrl = req.uri.queryParameters['url'] ?? '';
          probedUrls.putIfAbsent(rawName, () => []).add(targetUrl);

          if (rawName == 'HK-Blocked-01' && targetUrl.contains('ttvnw')) {
            req.response
              ..statusCode = 504
              ..write(jsonEncode({'message': 'blocked'}));
            await req.response.close();
            return;
          }
          if (rawName == 'JP-Tokyo-01' && jp1Broken) {
            req.response
              ..statusCode = 504
              ..write(jsonEncode({'message': 'timeout'}));
            await req.response.close();
            return;
          }
          final delay = switch (rawName) {
            'JP-Tokyo-01' => 45,
            'JP-Osaka-02' => 72,
            'KR-Seoul-01' => 52,
            'SG-Fast-01' => 38,
            'HK-Blocked-01' => 28,
            _ => 180,
          };
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'delay': delay}));
          await req.response.close();
          return;
        }
        if (req.method == 'GET' && path == '/proxies/PROXY') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'name': 'PROXY', 'type': 'Selector', 'now': currentProxy}));
          await req.response.close();
          return;
        }
        if (req.method == 'PUT' && path == '/proxies/PROXY') {
          final body = await utf8.decoder.bind(req).join();
          final parsed = jsonDecode(body) as Map<String, Object?>;
          currentProxy = parsed['name']! as String;
          selectedCalls.add(currentProxy);
          req.response.statusCode = 204;
          await req.response.close();
          return;
        }
        req.response.statusCode = 404;
        await req.response.close();
      });

      addTearDown(() async {
        await sub.cancel();
        await dataPortServer.close();
        await apiServer.close(force: true);
      });

      // 1. Real LocalClientDiscovery detects loopback port + Clash API.
      final discovered = await LocalClientDiscovery.probe(
        presets: [
          LocalClientPreset(
            name: 'Mock Clash/Mihomo',
            kind: ProxyDriverKind.clashApiBridge,
            httpPort: dataPortServer.port,
            clashApiPort: apiServer.port,
          ),
        ],
      );
      expect(discovered, hasLength(1));
      expect(discovered.first.kind, ProxyDriverKind.clashApiBridge);
      expect(discovered.first.clashApiUrl, 'http://127.0.0.1:${apiServer.port}');

      // 2. ClashApiBridgeDriver fetches nodes (filtering out pseudo-node '剩余流量：99GB').
      final bridge = ClashApiBridgeDriver(
        apiBaseUrl: discovered.first.clashApiUrl!,
        proxyRoute: HttpProxyRoute('127.0.0.1', dataPortServer.port),
        secret: 'test-secret',
      );
      addTearDown(bridge.dispose);

      final fetched = await bridge.fetchProxies();
      expect(fetched.nodes.map((n) => n.name), isNot(contains('剩余流量：99GB')));
      expect(fetched.nodes, hasLength(5));

      final failovers = <ProxyFailoverEvent>[];
      final selector = LiveNodeSelector(onFailover: failovers.add)
        ..attachDriver(bridge)
        ..setNodes(fetched.nodes);

      // 3. Stage 1 sweep populates generic 204 latencies.
      final sweep = await selector.sweepAllNodes(concurrency: 4);
      expect(sweep.length, 5);
      expect(sweep.values.every((r) => r.isHealthy), isTrue);

      // 4. Stage 2+3 selection respects site geo-affinity & unlock:
      //    - Niconico (JP-affinity) picks JP-Tokyo-01
      //    - SOOP (KR-affinity) picks KR-Seoul-01
      //    - Twitch (Global, HK blocked) picks SG-Fast-01 (not HK-Blocked-01)
      final nicoRanked = await selector.selectBestNodeForSite(SiteIds.niconico);
      expect(nicoRanked.first.node.name, 'JP-Tokyo-01');
      expect(selector.activeNodeFor(SiteIds.niconico)?.name, 'JP-Tokyo-01');

      final soopRanked = await selector.selectBestNodeForSite(SiteIds.soop);
      expect(soopRanked.first.node.name, 'KR-Seoul-01');

      final twitchRanked = await selector.selectBestNodeForSite(SiteIds.twitch);
      expect(twitchRanked.first.node.name, 'SG-Fast-01');
      expect(selectedCalls, containsAll(['JP-Tokyo-01', 'KR-Seoul-01', 'SG-Fast-01']));

      // 5. SmartProxyPolicy splits domestic (Direct) vs overseas (Loopback Proxy) vs loopback bypass.
      final policy = SmartProxyPolicy(selector: selector, isEnabled: () => true);
      expect(policy.routeFor(SiteIds.bilibili, Uri.parse('https://api.live.bilibili.com/')), const DirectRoute());
      expect(policy.routeFor(SiteIds.douyu, Uri.parse('https://www.douyu.com/')), const DirectRoute());
      expect(
        policy.routeFor(SiteIds.twitch, Uri.parse('https://gql.twitch.tv/gql')),
        HttpProxyRoute('127.0.0.1', dataPortServer.port),
      );
      expect(policy.routeFor(SiteIds.twitch, Uri.parse('http://127.0.0.1:8080/local')), const DirectRoute());

      // 6. Re-entering Niconico selects JP-Tokyo-01 on the shared selector, then stall failover promotes JP-Osaka-02!
      await selector.selectBestNodeForSite(SiteIds.niconico);
      expect(selector.activeNodeFor(SiteIds.niconico)?.name, 'JP-Tokyo-01');
      jp1Broken = true;
      final event = await selector.reportPlaybackEvent(SiteIds.niconico, failedOrStalled: true);
      expect(event, isNotNull);
      expect(event!.previousNode?.name, 'JP-Tokyo-01');
      expect(event.nextNode.name, 'JP-Osaka-02');
      expect(failovers, hasLength(1));
      expect(selector.activeNodeFor(SiteIds.niconico)?.name, 'JP-Osaka-02');
    });

    test(
      'SubscriptionFetcher downloads real loopback subscription with Subscription-Userinfo & Profile-Title',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        final payload = base64.encode(
          utf8.encode('vless://u1@jp.example.net:443?security=tls&sni=jp.example.net#Japan-Direct\n'),
        );
        server.listen((req) async {
          req.response
            ..statusCode = 200
            ..headers.set('subscription-userinfo', 'upload=100; download=900; total=10000; expire=1900000000')
            ..headers.set('profile-title', 'base64:${base64.encode(utf8.encode('我的极速机场'))}')
            ..write(payload);
          await req.response.close();
        });

        const fetcher = SubscriptionFetcher();
        final fetched = await fetcher.fetch('http://127.0.0.1:${server.port}/sub', subscriptionId: 'sub-1');
        expect(fetched.title, '我的极速机场');
        expect(fetched.parseResult.nodes, hasLength(1));
        expect(fetched.parseResult.nodes.first.regionCode, 'JP');
        expect(fetched.userInfo?.usedBytes, 1000);
        expect(fetched.userInfo?.totalBytes, 10000);
      },
    );

    test(
      'LocalRelayDriver probes real loopback HTTP proxy (204 unlock vs 403 block) and enforces 3/2min failover cap',
      () async {
        final proxyServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => proxyServer.close(force: true));
        var blockTarget = false;
        proxyServer.listen((req) async {
          req.response.statusCode = blockTarget ? 403 : 204;
          await req.response.close();
        });

        final relay = LocalRelayDriver(HttpProxyRoute('127.0.0.1', proxyServer.port), clientName: 'v2rayNG');
        addTearDown(relay.dispose);
        const node = ProxyNode(
          id: 'relay-default',
          name: 'v2rayNG-Active',
          protocol: ProxyProtocol.vless,
          server: '127.0.0.1',
          port: 10809,
          regionCode: 'SG',
        );
        final okRes = await relay.probeNode(
          node,
          probeUrl: Uri.parse('http://example.invalid/check'),
          site: SiteIds.twitch,
        );
        expect(okRes.isHealthy, isTrue);
        expect(okRes.httpStatus, 204);

        blockTarget = true;
        final blockedRes = await relay.probeNode(
          node,
          probeUrl: Uri.parse('http://example.invalid/check'),
          site: SiteIds.twitch,
        );
        expect(blockedRes.reachable, isTrue);
        expect(blockedRes.unlocked, isFalse);
        expect(blockedRes.isHealthy, isFalse);
        expect(blockedRes.httpStatus, 403);

        final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => api.close(force: true));
        var active = 'SG-01';
        api.listen((req) async {
          if (req.method == 'GET' && req.uri.path == '/proxies/PROXY') {
            req.response
              ..statusCode = 200
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'now': active}));
          } else if (req.method == 'PUT' && req.uri.path == '/proxies/PROXY') {
            final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;
            active = body['name']! as String;
            req.response.statusCode = 204;
          } else {
            req.response
              ..statusCode = 200
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'delay': 42}));
          }
          await req.response.close();
        });
        final bridge = ClashApiBridgeDriver(
          apiBaseUrl: 'http://127.0.0.1:${api.port}',
          proxyRoute: HttpProxyRoute('127.0.0.1', proxyServer.port),
        );
        addTearDown(bridge.dispose);
        final fixedNow = DateTime.utc(2026, 12, 26, 12);
        final selector = LiveNodeSelector(clock: () => fixedNow)
          ..attachDriver(bridge)
          ..setNodes([
            node,
            const ProxyNode(
              id: 'n2',
              name: 'JP-02',
              protocol: ProxyProtocol.trojan,
              server: 'jp.test',
              port: 443,
              regionCode: 'JP',
            ),
          ]);
        expect(await selector.reportPlaybackEvent(SiteIds.twitch, failedOrStalled: true), isNotNull);
        expect(await selector.reportPlaybackEvent(SiteIds.twitch, failedOrStalled: true), isNotNull);
        expect(await selector.reportPlaybackEvent(SiteIds.twitch, failedOrStalled: true), isNotNull);
        expect(await selector.reportPlaybackEvent(SiteIds.twitch, failedOrStalled: true), isNull);
      },
    );
  });
}
