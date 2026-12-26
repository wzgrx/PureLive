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
        expect(host.nodes.map((n) => n.name), containsAll(['JP-01', 'SG-01', 'KR-01']));

        // 3. Real Stage 1 + Stage 2 selection picks geo-matched fastest node.
        await host.sweepAllNodes();
        final twitchRanked = await host.selectBestForSite(SiteIds.twitch);
        expect(twitchRanked.first.node.name, 'SG-01');
        final soopRanked = await host.selectBestForSite(SiteIds.soop);
        expect(soopRanked.first.node.name, 'KR-01');
        expect(switchedNodes, containsAll(['SG-01', 'KR-01']));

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
      },
    );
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
}
