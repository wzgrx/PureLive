import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/bootstrap.dart';
import 'package:pure_live/app/launch_args.dart';
import 'package:pure_live/app/platforms.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/proxy/proxy_subscription_page.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';

import '../../support.dart';

Future<LiveStore> _openTempStore(Directory dir) => LiveStore.open(dir, cipher: FakeCipher());

void main() {
  group('ProxySubscriptionHost + SettingsProxyPolicy + PlaybackProxyPolicy real loopback E2E', () {
    test(
      'bridges real Clash API server, splits domestic Direct vs overseas Proxy, and seals URLs in SecretStore',
      () async {
        final previousOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() => HttpOverrides.global = previousOverrides);
        final dir = await Directory.systemTemp.createTemp('purelive_proxy_e2e_');
        final store = await _openTempStore(dir);
        final apiServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final dataPort = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final subServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final dataSub = dataPort.listen((s) => s.destroy());

        final switchedNodes = <String>[];
        apiServer.listen((req) async {
          if (req.headers.value(HttpHeaders.authorizationHeader) != 'Bearer my-clash-token') {
            req.response.statusCode = 401;
            await req.response.close();
            return;
          }
          if (req.method == 'GET' && req.uri.path == '/proxies') {
            req.response
              ..statusCode = 200
              ..headers.contentType = ContentType.json
              ..write(
                jsonEncode({
                  'proxies': {
                    'PROXY': {'type': 'Selector', 'now': 'JP-01'},
                    'JP-01': {'type': 'VLESS'},
                    'SG-01': {'type': 'Hysteria2'},
                    'KR-01': {'type': 'Trojan'},
                  },
                }),
              );
            await req.response.close();
            return;
          }
          if (req.method == 'GET' && req.uri.path.endsWith('/delay')) {
            final name = Uri.decodeComponent(req.uri.path.split('/')[2]);
            final delay = switch (name) {
              'SG-01' => 36,
              'JP-01' => 44,
              'KR-01' => 49,
              _ => 120,
            };
            req.response
              ..statusCode = 200
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'delay': delay}));
            await req.response.close();
            return;
          }
          if (req.method == 'PUT' && req.uri.path == '/proxies/PROXY') {
            final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;
            switchedNodes.add(body['name']! as String);
            req.response.statusCode = 204;
            await req.response.close();
            return;
          }
          req.response.statusCode = 404;
          await req.response.close();
        });

        subServer.listen((req) async {
          final raw = base64.encode(
            utf8.encode(
              'vless://secret-uuid@jp-sub.example.net:443?security=reality&pbk=PK&sid=01&sni=example.com#Tokyo-Sub\n',
            ),
          );
          req.response
            ..statusCode = 200
            ..headers.set('subscription-userinfo', 'upload=100; download=400; total=10000; expire=1900000000')
            ..write(raw);
          await req.response.close();
        });

        final services = AppBootstrap.wire(
          store: store,
          cipher: FakeCipher(),
          launch: const LaunchArgs(),
          dataRoot: dir,
          background: false,
        );

        addTearDown(() async {
          await services.close();
          await dataSub.cancel();
          await dataPort.close();
          await apiServer.close(force: true);
          await subServer.close(force: true);
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });

        final host = services.proxyHost!;
        expect(host.routingMode, ProxyRoutingMode.manual);

        // 1. Remote subscription import seals raw secret URL inside SecretStore only.
        final secretUrl = 'http://127.0.0.1:${subServer.port}/sub?token=SUPER_SECRET_SUB_TOKEN';
        await host.importFromUrl(secretUrl, name: '我的机场');
        expect(host.subscriptions, hasLength(1));
        expect(host.nodes, hasLength(1));
        expect(store.settings.get(Settings.proxySubscriptionsJson), isNot(contains('SUPER_SECRET_SUB_TOKEN')));
        expect(store.settings.get(Settings.proxyNodesMetaJson), isNot(contains('secret-uuid')));
        expect(store.secrets.read(SecretRefs.proxySubscriptionUrl(host.subscriptions.first.id)), secretUrl);

        // 1b. Pasting a subscription URL directly into clipboard import auto-fetches it cleanly.
        final clipRes = await host.importFromText('我的订阅：$secretUrl', name: '剪贴板链接');
        expect(clipRes.nodes, hasLength(1));
        expect(host.subscriptions, hasLength(2));
        expect(host.statusIsError, isFalse);
        await host.removeSubscription(host.subscriptions.last.id);

        // 2. Discover & connect real Clash API bridge.
        final found = await host.discoverLocalClients(
          presets: [
            LocalClientPreset(
              name: 'Mock Clash',
              kind: ProxyDriverKind.clashApiBridge,
              httpPort: dataPort.port,
              clashApiPort: apiServer.port,
            ),
          ],
        );
        expect(found, hasLength(1));
        await host.connectLocalClient(found.first, clashSecret: 'my-clash-token');
        expect(host.routingMode, ProxyRoutingMode.localBridge);
        expect(host.allowClashControl, isFalse);
        expect(host.selector.driver, isA<LocalRelayDriver>());
        expect(host.effectivePlaybackRouteFor(SiteIds.twitch), HttpProxyRoute('127.0.0.1', dataPort.port));
        expect(host.effectivePlaybackRouteFor(SiteIds.bilibili), const DirectRoute());
        expect(switchedNodes, isEmpty);

        await host.setAllowClashControl(true);
        expect(host.allowClashControl, isTrue);
        expect(store.settings.get(Settings.proxyAllowClashControl), isTrue);
        expect(host.nodes.map((n) => n.clashProxyName).nonNulls, ['JP-01', 'SG-01', 'KR-01']);

        // 3. Real Stage 1 + Stage 2 selection picks geo-matched fastest node.
        await host.sweepAllNodes();
        final twitchRanked = await host.selectBestForSite(SiteIds.twitch);
        expect(twitchRanked.first.node.name, 'SG-01');
        final soopRanked = await host.selectBestForSite(SiteIds.soop);
        expect(soopRanked.first.node.name, 'KR-01');
        expect(switchedNodes, ['SG-01', 'KR-01']);

        // 4. Both SettingsProxyPolicy and PlaybackProxyPolicy split domestic Direct vs overseas Proxy consistently.
        final appPolicy = services.proxy;
        final playbackPolicy = PlaybackProxyPolicy(store.settings, smart: host.proxyPolicy);
        expect(appPolicy.routeFor(SiteIds.bilibili, Uri.parse('https://api.live.bilibili.com/')), const DirectRoute());
        expect(
          playbackPolicy.routeFor(SiteIds.douyu, Uri.parse('https://stream.douyu.com/live.flv')),
          const DirectRoute(),
        );
        expect(
          appPolicy.routeFor(SiteIds.twitch, Uri.parse('https://gql.twitch.tv/gql')),
          HttpProxyRoute('127.0.0.1', dataPort.port),
        );
        expect(
          playbackPolicy.routeFor(SiteIds.twitch, Uri.parse('https://video.ttvnw.net/hls.m3u8')),
          HttpProxyRoute('127.0.0.1', dataPort.port),
        );
        // P1-19: siteUsesProxy matches exact playback routing (domestic auto = DIRECT, overseas auto = PROXY).
        expect(host.siteUsesProxy(SiteIds.huya), isFalse);
        expect(host.siteUsesProxy(SiteIds.bilibili), isFalse);
        expect(host.siteUsesProxy(SiteIds.douyu), isFalse);
        expect(host.siteUsesProxy(SiteIds.twitch), isTrue);
        expect(host.siteUsesProxy(SiteIds.youtube), isTrue);
      },
    );

    test('system mode follows HTTP changes and only subscription mode flags an outer VPN', () async {
      final dir = await Directory.systemTemp.createTemp('purelive_system_proxy_');
      final store = await _openTempStore(dir);
      const route = HttpProxyRoute('127.0.0.1', 7890);
      var snapshot = const SystemProxySnapshot(httpRoute: route);
      final host = ProxySubscriptionHost(
        store: store,
        systemProxyProbe: () async => snapshot,
        outerVpnProbe: () async => true,
      );
      addTearDown(() async {
        host.dispose();
        await store.close();
        dir.deleteSync(recursive: true);
      });

      await host.setRoutingMode(ProxyRoutingMode.system);
      expect(host.outerVpnConflictActive, isFalse);
      expect(host.activeRelayLabel, '系统代理 127.0.0.1:7890');
      expect(host.localRelayAlive, isTrue);
      expect(host.effectivePlaybackRouteFor(SiteIds.twitch), route);
      expect(host.effectivePlaybackRouteFor(SiteIds.bilibili), const DirectRoute());
      final epoch = host.routeEpoch;
      snapshot = const SystemProxySnapshot(socksOnlyEndpoint: '127.0.0.1:1080');
      await host.refreshSystemProxyState();
      expect(host.routeEpoch, greaterThan(epoch));
      expect(host.activeRelayLabel, '系统仅 SOCKS (127.0.0.1:1080)');
      expect(host.localRelayAlive, isFalse);
      expect(host.statusIsError, isTrue);
      expect(host.statusMessage, contains('HTTP / Mixed'));
      expect(host.effectivePlaybackRouteFor(SiteIds.twitch), const DirectRoute());

      snapshot = SystemProxySnapshot.none;
      await host.refreshSystemProxyState();
      expect(host.activeRelayLabel, '未检测到系统 HTTP 代理');
      expect(host.statusIsError, isFalse);
      await host.setRoutingMode(ProxyRoutingMode.subscription);
      expect(host.outerVpnConflictActive, isTrue);
    });
  });

  group('ProxySubscriptionPage widget flow', () {
    testWidgets('imports v2rayN Base64 subscription, switches modes, and renders node pool & site rules', (
      tester,
    ) async {
      final dir = await tester.runAsync(() => Directory.systemTemp.createTemp('purelive_proxy_ui_'));
      final store = await tester.runAsync(() => _openTempStore(dir!));
      final services = AppBootstrap.wire(
        store: store!,
        cipher: FakeCipher(),
        launch: const LaunchArgs(),
        dataRoot: dir!,
        background: false,
      );
      addTearDown(
        () => tester.runAsync(() async {
          await services.close();
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        }),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: const MaterialApp(home: ProxySubscriptionPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byKey(const ValueKey('settings-page-proxy-subscriptions')), findsOneWidget);
      expect(find.text('代理订阅与智能选优'), findsOneWidget);

      // Import a v2rayN Base64 subscription via host and verify UI reflects nodes & subscription card.
      final raw = base64.encode(
        utf8.encode(
          'vless://u1@jp.example.net:443?security=reality&pbk=PK&sid=01&sni=example.com#Tokyo-01\n'
          'hy2://pw@sg.example.net:443?sni=sg.example.net#Singapore-HY2\n',
        ),
      );
      await tester.runAsync(() => services.proxyHost!.importFromText(raw, name: 'v2rayNG 订阅'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('v2rayNG 订阅'), findsOneWidget);
      expect(find.text('Tokyo-01'), findsOneWidget);
      expect(find.text('Singapore-HY2'), findsOneWidget);

      // Toggle Live Translation AI proxy switch cleanly.
      final switchFinder = find.byKey(const ValueKey('proxy-route-translation-switch'));
      await tester.scrollUntilVisible(switchFinder, 250, scrollable: find.byType(Scrollable).first);
      await tester.tap(switchFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(services.proxyHost!.routeTranslation, isTrue);
    });
  });

  group('VPN probe integrity (VPN-01, VPN-02, VPN-03, VPN-04)', () {
    test('rejects HTTP 403/407, isolates route-epoch switches, expires speed after 90s across 4h HEAD loop, and records live CDN speed', () async {
      final dir = await Directory.systemTemp.createTemp('purelive_vpn_probe_');
      final store = await _openTempStore(dir);
      var fakeNow = DateTime(2026, 12, 27, 12);
      final gateCompleter = Completer<void>();
      var probeCalls = 0;
      var nextStatus = 200;
      var nextSpeed = 850;
      var blockFirstProbe = false;

      final host = ProxySubscriptionHost(
        store: store,
        clock: () => fakeNow,
        liveProbeOverride: (site, {required measureSpeed, required route}) async {
          probeCalls++;
          if (blockFirstProbe && probeCalls == 1) {
            await gateCompleter.future;
          }
          return (
            latencyMs: nextStatus < 400 ? 45 : null,
            speedKbps: measureSpeed ? nextSpeed : null,
            ok: true,
            httpStatus: nextStatus,
          );
        },
      );
      addTearDown(() async {
        host.dispose();
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      // VPN-01: HTTP 403 & 407 must be recorded as failure even if transport answered.
      nextStatus = 403;
      expect(await host.probeLiveSiteLatency(SiteIds.twitch), isNull);
      expect(host.liveProbeFailed(SiteIds.twitch), isTrue);
      expect(host.liveProbeHttpStatusFor(SiteIds.twitch), 403);

      nextStatus = 407;
      expect(await host.probeLiveSiteLatency(SiteIds.twitch), isNull);
      expect(host.liveProbeFailed(SiteIds.twitch), isTrue);

      // VPN-03: Initial speed measurement at T=0; periodic HEAD probes every 20s for 4 hours
      // must keep latency fresh while expiring speed after 90s (never infinitely renewed!).
      nextStatus = 200;
      nextSpeed = 1200;
      expect(await host.probeLiveSiteLatency(SiteIds.twitch, measureSpeed: true), 45);
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), 1200);

      for (var sec = 20; sec <= 4 * 3600; sec += 20) {
        fakeNow = DateTime(2026, 12, 27, 12).add(Duration(seconds: sec));
        expect(await host.probeLiveSiteLatency(SiteIds.twitch), 45);
        if (sec <= 90) {
          expect(host.liveSpeedKbpsFor(SiteIds.twitch), 1200);
        } else {
          expect(host.liveSpeedKbpsFor(SiteIds.twitch), isNull);
        }
      }

      // VPN-02: Route switch while a probe is in flight starts a fresh epoch Future and discards stale result.
      probeCalls = 0;
      blockFirstProbe = true;
      final staleFuture = host.probeLiveSiteLatency(SiteIds.twitch);
      await host.setSiteRule(const SiteProxyRule(site: SiteIds.twitch, mode: SiteRouteMode.direct));
      final freshFuture = host.probeLiveSiteLatency(SiteIds.twitch);
      expect(identical(staleFuture, freshFuture), isFalse);
      expect(await freshFuture, 45);
      gateCompleter.complete();
      expect(await staleFuture, isNull);

      // VPN-04: Passive live stream CDN throughput updates speed directly with live-stream provenance,
      // and active synthetic probes must NOT overwrite fresh live-stream CDN speed (B24).
      host.recordLiveStreamThroughput(
        site: SiteIds.twitch,
        bytes: 512 * 1024,
        elapsedMs: 250,
        viaProxy: false,
        expectedRouteEpoch: host.routeEpoch,
        downloadCompletedAt: fakeNow,
        sampleKey: 'S:0:https://cdn.example/seg0.ts',
      );
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), 2048);
      expect(host.isThroughputFromLiveStream(SiteIds.twitch), isTrue);

      // B24: Cached re-delivery of the exact same sampleKey must NOT refresh TTL!
      fakeNow = fakeNow.add(const Duration(seconds: 50));
      host.recordLiveStreamThroughput(
        site: SiteIds.twitch,
        bytes: 512 * 1024,
        elapsedMs: 100,
        viaProxy: false,
        expectedRouteEpoch: host.routeEpoch,
        downloadCompletedAt: fakeNow,
        sampleKey: 'S:0:https://cdn.example/seg0.ts',
      );
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), 2048);

      // B24: Out-of-order older completion (completed 5s earlier) must NOT overwrite newer live CDN sample!
      final newerCompletedAt = fakeNow;
      host
        ..recordLiveStreamThroughput(
          site: SiteIds.twitch,
          bytes: 1000 * 1024,
          elapsedMs: 200,
          viaProxy: false,
          expectedRouteEpoch: host.routeEpoch,
          downloadCompletedAt: newerCompletedAt,
          sampleKey: 'S:2:https://cdn.example/seg2.ts',
        )
        ..recordLiveStreamThroughput(
          site: SiteIds.twitch,
          bytes: 160 * 1024,
          elapsedMs: 200,
          viaProxy: false,
          expectedRouteEpoch: host.routeEpoch,
          downloadCompletedAt: newerCompletedAt.subtract(const Duration(seconds: 5)),
          sampleKey: 'S:1:https://cdn.example/seg1.ts',
        );
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), 5000);

      nextSpeed = 400;
      expect(await host.probeLiveSiteLatency(SiteIds.twitch, measureSpeed: true), 45);
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), 5000);
      expect(host.isThroughputFromLiveStream(SiteIds.twitch), isTrue);

      // B24: Advance past 90s TTL of newerCompletedAt -> live CDN speed expires cleanly.
      fakeNow = newerCompletedAt.add(const Duration(seconds: 95));
      nextSpeed = 750;
      expect(await host.probeLiveSiteLatency(SiteIds.twitch, measureSpeed: true), 45);
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), 750);
      expect(host.liveSpeedProbeFailed(SiteIds.twitch), isFalse);

      nextSpeed = 0;
      expect(await host.probeLiveSiteLatency(SiteIds.twitch, measureSpeed: true), 45);
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), isNull);
      expect(host.liveSpeedProbeFailed(SiteIds.twitch), isTrue);

      // B24: Subsequent ordinary HEAD probe must NOT wipe the fresh speedtest failure flag.
      expect(await host.probeLiveSiteLatency(SiteIds.twitch), 45);
      expect(host.liveSpeedProbeFailed(SiteIds.twitch), isTrue);

      // B23: Passive CDN download started under old routeEpoch OR at identical timestamp T==T
      // OR with null timestamp after route switch must all be discarded cleanly!
      final oldEpoch = host.routeEpoch;
      final sameClockT = fakeNow;
      await host.setSiteRule(const SiteProxyRule(site: SiteIds.twitch, mode: SiteRouteMode.direct));
      host
        ..recordLiveStreamThroughput(
          site: SiteIds.twitch,
          bytes: 512 * 1024,
          elapsedMs: 250,
          viaProxy: false,
          expectedRouteEpoch: oldEpoch,
          downloadStartedAt: sameClockT,
        )
        ..recordLiveStreamThroughput(
          site: SiteIds.twitch,
          bytes: 512 * 1024,
          elapsedMs: 250,
          viaProxy: false,
          downloadStartedAt: sameClockT,
        )
        ..recordLiveStreamThroughput(site: SiteIds.twitch, bytes: 512 * 1024, elapsedMs: 250, viaProxy: false);
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), isNull);

      // B23: Changing manual proxy settings invalidates cached direct metrics immediately via routeId check.
      await host.probeLiveSiteLatency(SiteIds.twitch);
      expect(host.liveLatencyMsFor(SiteIds.twitch), 45);
      await store.settings.set(Settings.enableProxy, true);
      await store.settings.set(Settings.proxyHost, '127.0.0.1');
      await store.settings.set(Settings.proxyPort, 18080);
      expect(host.liveLatencyMsFor(SiteIds.twitch), isNull);
      expect(host.liveSpeedKbpsFor(SiteIds.twitch), isNull);
    });
  });
}
