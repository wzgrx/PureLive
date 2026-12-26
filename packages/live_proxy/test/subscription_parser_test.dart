import 'dart:convert';
import 'dart:io';

import 'package:live_proxy/live_proxy.dart';
import 'package:test/test.dart';

void main() {
  group('SubscriptionParser universal format coverage', () {
    test('parses v2rayN Base64 subscription with vless+reality, vmess, trojan, ss, hy2, tuic, wg and strips pseudo-nodes', () {
      final vmessJson = jsonEncode({
        'v': '2',
        'ps': '🇰🇷 首尔-01 高速',
        'add': 'kr1.example.net',
        'port': '443',
        'id': '11111111-2222-3333-4444-555555555555',
        'aid': '0',
        'scy': 'auto',
        'net': 'ws',
        'host': 'cdn.kr1.example.net',
        'path': '/live',
        'tls': 'tls',
        'sni': 'kr1.example.net',
      });
      final ssSip002 = base64Url.encode(utf8.encode('aes-256-gcm:secret-pass'));
      final ssLegacy = base64.encode(utf8.encode('chacha20-ietf-poly1305:legacy-pass@sg2.example.net:8388'));
      final rawLines = [
        'vless://aaaa-bbbb@jp1.example.net:443?encryption=none&security=reality&pbk=PUBKEY123&sid=abcd&fp=chrome&sni=www.cloudflare.com&flow=xtls-rprx-vision&type=tcp#%F0%9F%87%AF%F0%9F%87%B5%20Tokyo-01',
        'vmess://${base64.encode(utf8.encode(vmessJson))}',
        'trojan://tr-pass@tw1.example.net:443?sni=tw1.example.net&type=ws&path=/ws#%E5%8F%B0%E5%8C%97-02',
        'ss://$ssSip002@sg1.example.net:443#Singapore-01',
        'ss://$ssLegacy#新加坡-02',
        'hy2://hy2-auth@us1.example.net:443?sni=us1.example.net&obfs=salamander&obfs-password=obfspw#Los%20Angeles-01',
        'tuic://u123:p456@hk1.example.net:443?sni=hk1.example.net&congestion_control=bbr&alpn=h3#香港-01',
        'wireguard://priv123@de1.example.net:51820?publickey=pub456&address=10.0.0.2/32#Frankfurt-WG',
        // Airport info noise pseudo-nodes must be separated into announcements
        'trojan://dummy@127.0.0.1:443#%E5%89%A9%E4%BD%99%E6%B5%81%E9%87%8F%EF%BC%9A120GB',
        'vless://dummy@info.example.net:443#%E5%A5%97%E9%A4%90%E5%88%B0%E6%9C%9F%EF%BC%9A2027-01-01',
      ].join('\n');

      final encoded = base64.encode(utf8.encode(rawLines));
      final res = SubscriptionParser.parse(encoded, subscriptionId: 'sub-v2ray');

      expect(res.format, SubscriptionFormat.v2rayBase64);
      expect(res.nodes, hasLength(8));
      expect(res.announcements, hasLength(2));

      final vless = res.nodes[0];
      expect(vless.protocol, ProxyProtocol.vless);
      expect(vless.protocolBadge, 'REALITY');
      expect(vless.regionCode, 'JP');
      expect(vless.realityPublicKey, 'PUBKEY123');
      expect(vless.flow, 'xtls-rprx-vision');
      expect(vless.toString(), isNot(contains('aaaa-bbbb')));

      expect(res.nodes[1].protocol, ProxyProtocol.vmess);
      expect(res.nodes[1].regionCode, 'KR');
      expect(res.nodes[2].protocol, ProxyProtocol.trojan);
      expect(res.nodes[2].regionCode, 'TW');
      expect(res.nodes[3].protocol, ProxyProtocol.shadowsocks);
      expect(res.nodes[3].regionCode, 'SG');
      expect(res.nodes[4].protocol, ProxyProtocol.shadowsocks);
      expect(res.nodes[4].regionCode, 'SG');
      expect(res.nodes[5].protocol, ProxyProtocol.hysteria2);
      expect(res.nodes[5].regionCode, 'US');
      expect(res.nodes[6].protocol, ProxyProtocol.tuic);
      expect(res.nodes[6].regionCode, 'HK');
      expect(res.nodes[7].protocol, ProxyProtocol.wireguard);
      expect(res.nodes[7].regionCode, 'DE');

      // Deterministic IDs stay identical on re-parse.
      final res2 = SubscriptionParser.parse(encoded, subscriptionId: 'sub-v2ray');
      expect(res2.nodes.map((n) => n.id).toList(), res.nodes.map((n) => n.id).toList());
    });

    test('parses Clash / Mihomo YAML profile and extracts groups and nodes', () {
      const yaml = '''
proxies:
  - name: "日本-东京-REALITY"
    type: vless
    server: jp-clash.example.net
    port: 443
    uuid: 9999-8888
    tls: true
    servername: www.microsoft.com
    flow: xtls-rprx-vision
    client-fingerprint: chrome
    reality-opts:
      public-key: REALITY_PUB
      short-id: 1234
  - name: "新加坡-HY2"
    type: hysteria2
    server: sg-clash.example.net
    port: 8443
    password: secret
    sni: sg-clash.example.net
    skip-cert-verify: true
  - name: "官网：example.net"
    type: trojan
    server: 127.0.0.1
    port: 443
    password: none
proxy-groups:
  - name: "PROXY"
    type: select
    proxies:
      - "日本-东京-REALITY"
      - "新加坡-HY2"
''';
      final res = SubscriptionParser.parse(yaml, subscriptionId: 'sub-clash');
      expect(res.format, SubscriptionFormat.clashYaml);
      expect(res.nodes, hasLength(2));
      expect(res.announcements, ['官网：example.net']);
      expect(res.groupNames, ['PROXY']);
      expect(res.nodes.first.regionCode, 'JP');
      expect(res.nodes.first.realityPublicKey, 'REALITY_PUB');
      expect(res.nodes.last.protocol, ProxyProtocol.hysteria2);
      expect(res.nodes.last.regionCode, 'SG');
    });

    test('parses sing-box JSON and SIP008 JSON cleanly', () {
      final singBox = jsonEncode({
        'outbounds': [
          {'type': 'direct', 'tag': 'direct'},
          {
            'type': 'vless',
            'tag': 'JP-Osaka-01',
            'server': 'osaka.example.net',
            'server_port': 443,
            'uuid': 'sb-uuid',
            'tls': {
              'enabled': true,
              'server_name': 'osaka.example.net',
              'reality': {'enabled': true, 'public_key': 'SB_PUB', 'short_id': '01'},
            },
          },
        ],
      });
      final sbRes = SubscriptionParser.parse(singBox);
      expect(sbRes.format, SubscriptionFormat.singBoxJson);
      expect(sbRes.nodes, hasLength(1));
      expect(sbRes.nodes.first.regionCode, 'JP');

      final sip008 = jsonEncode({
        'version': 1,
        'servers': [
          {
            'remarks': '韩国-首尔-SS',
            'server': 'kr-ss.example.net',
            'server_port': 443,
            'method': '2022-blake3-aes-128-gcm',
            'password': 'base64key==',
          },
        ],
      });
      final sipRes = SubscriptionParser.parse(sip008);
      expect(sipRes.format, SubscriptionFormat.sip008Json);
      expect(sipRes.nodes, hasLength(1));
      expect(sipRes.nodes.first.regionCode, 'KR');
    });

    test('parses Subscription-Userinfo header and generates zero-TUN sing-box loopback config', () {
      final info = SubscriptionParser.parseUserInfoHeader(
        'upload=1073741824; download=4294967296; total=107374182400; expire=1900000000',
      );
      expect(info, isNotNull);
      expect(info!.usedBytes, 5368709120);
      expect(info.remainingBytes, 107374182400 - 5368709120);
      expect(info.usageRatio, closeTo(0.05, 0.001));

      final node = UriNodeParser.parseLine(
        'vless://u1@jp.example.net:443?security=reality&pbk=PK&sid=12&sni=example.com#Tokyo-01',
      )!;
      final config = SingBoxConfigBuilder.buildLoopbackConfig(
        nodes: [node],
        bucketPorts: {SiteRoutingBucket.overseasGlobal: 18901, SiteRoutingBucket.overseasJapan: 18902},
        clashApiPort: 18990,
        clashApiSecret: 'rand-secret',
      );
      final inbounds = config['inbounds']! as List<Object?>;
      expect(inbounds, hasLength(2));
      for (final inbound in inbounds.cast<Map<String, Object?>>()) {
        expect(inbound['type'], 'mixed');
        expect(inbound['listen'], '127.0.0.1');
      }
    });

    test('tolerates real-world v2rayNG dirty fragments ([], |, spaces, %), port hopping, %3D SS, vmess#tag, ssr, anytls & Xray JSON', () {
      final vmessJson = jsonEncode({
        'v': '2',
        'ps': '',
        'add': 'vm.example.net',
        'port': '443',
        'id': '11111111-2222-3333-4444-555555555555',
        'net': 'ws',
        'path': '/ws?ed=2048',
        'tls': 'tls',
      });
      final ssPercentEncoded = Uri.encodeComponent(base64.encode(utf8.encode('aes-256-gcm:pass==')));
      final ssrPass = base64Url.encode(utf8.encode('ssrpass')).replaceAll('=', '');
      final ssrRemark = base64Url.encode(utf8.encode('🇯🇵 日本 SSR 01')).replaceAll('=', '');
      final ssrRaw = base64Url.encode(
        utf8.encode('ssr.example.net:443:origin:aes-256-cfb:plain:$ssrPass/?remarks=$ssrRemark'),
      );

      final dirtyLines = [
        '\uFEFFvless://uuid-1@hk.example.net:443?security=reality&sni=a.com&pbk=PK#🇭🇰 香港 01 [IEPL] | 50% 负载',
        'hy2://pw123@jp.example.net:443,20000-30000?sni=jp.example.net&insecure=1#日本 [HY2] 100%',
        'ss://$ssPercentEncoded@sg.example.net:443/?plugin=obfs-local#新加坡 | 2x [VIP]',
        'vmess://${base64.encode(utf8.encode(vmessJson))}#台湾 01 [WS]',
        'ssr://$ssrRaw',
        'anytls://anypass@us.example.net:443?sni=us.example.net#美国 AnyTLS [01]',
      ].join('\n');

      final res = SubscriptionParser.parse(dirtyLines, subscriptionId: 'sub-dirty');
      expect(res.nodes, hasLength(6));
      expect(res.nodes[0].regionCode, 'HK');
      expect(res.nodes[1].port, 443);
      expect(res.nodes[1].credentials['mport'], '443,20000-30000');
      expect(res.nodes[2].protocol, ProxyProtocol.shadowsocks);
      expect(res.nodes[2].regionCode, 'SG');
      expect(res.nodes[3].name, '台湾 01 [WS]');
      expect(res.nodes[3].regionCode, 'TW');
      expect(res.nodes[4].regionCode, 'JP');
      expect(res.nodes[5].credentials['variant'], 'anytls');
      expect(res.nodes[5].regionCode, 'US');

      // v2rayNG full Xray JSON export
      final xrayJson = jsonEncode({
        'inbounds': const <Object?>[],
        'outbounds': [
          {
            'tag': '🇯🇵 东京 Xray',
            'protocol': 'vless',
            'settings': {
              'vnext': [
                {
                  'address': 'xray-jp.example.net',
                  'port': 443,
                  'users': [
                    {'id': 'xray-uuid', 'encryption': 'none', 'flow': 'xtls-rprx-vision'},
                  ],
                },
              ],
            },
            'streamSettings': {
              'network': 'tcp',
              'security': 'reality',
              'realitySettings': {'serverName': 'www.cloudflare.com', 'publicKey': 'XRAY_PK', 'shortId': 'ab'},
            },
          },
        ],
      });
      final xrayRes = SubscriptionParser.parse(xrayJson);
      expect(xrayRes.nodes, hasLength(1));
      expect(xrayRes.nodes.first.regionCode, 'JP');
      expect(xrayRes.nodes.first.realityPublicKey, 'XRAY_PK');
    });

    test(
      'parses dirty Clash YAML with broken rules section and flow maps, and extracts subscription URLs from clipboard',
      () {
        const dirtyYaml = '''
proxies:
  - {name: 🇭🇰 香港 [IEPL] @1x, type: trojan, server: hk1.example.net, port: 443, password: pw1}
  - {name: 🇸🇬 新加坡: 高速, type: vmess, server: sg1.example.net, port: 443, uuid: u1, tls: true}
rules:
  - BROKEN: [unclosed: yaml: syntax
''';
        final res = SubscriptionParser.parse(dirtyYaml);
        expect(res.format, SubscriptionFormat.clashYaml);
        expect(res.nodes, hasLength(2));
        expect(res.nodes[0].regionCode, 'HK');
        expect(res.nodes[1].regionCode, 'SG');

        // Extract http(s):// and sub:// subscription URLs pasted into clipboard
        final directUrl = SubscriptionParser.extractSubscriptionUrl(
          '我的订阅：https://sub.example.net/api/v1/subscribe?token=abc123',
        );
        expect(directUrl?.url, 'https://sub.example.net/api/v1/subscribe?token=abc123');

        final subLink = 'sub://${base64Url.encode(utf8.encode('https://sub.example.net/link?t=1'))}#机场A';
        final subExtracted = SubscriptionParser.extractSubscriptionUrl(subLink);
        expect(subExtracted?.url, 'https://sub.example.net/link?t=1');
        expect(subExtracted?.name, '机场A');

        // Do not mistake an explicit HTTP proxy node for a subscription URL
        expect(SubscriptionParser.extractSubscriptionUrl('http://user:pass@1.2.3.4:8080'), isNull);
      },
    );

    test(
      'SubscriptionFetcher negotiates v2rayNG UA first and falls back to clash-verge UA when server requires Clash',
      () async {
        final seenUas = <String>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        server.listen((req) async {
          final ua = req.headers.value(HttpHeaders.userAgentHeader) ?? '';
          seenUas.add(ua);
          if (ua.toLowerCase().contains('clash')) {
            req.response
              ..statusCode = 200
              ..write(
                'proxies:\n  - {name: JP-Clash-OK, type: trojan, server: jp.example.net, port: 443, password: p}\n',
              );
          } else {
            req.response
              ..statusCode = 403
              ..write('Forbidden');
          }
          await req.response.close();
        });

        final fetched = await const SubscriptionFetcher().fetch(
          'http://127.0.0.1:${server.port}/sub',
          subscriptionId: 'sub-ua',
        );
        expect(seenUas.first, startsWith('v2rayNG/'));
        expect(seenUas.any((u) => u.toLowerCase().contains('clash')), isTrue);
        expect(fetched.parseResult.nodes, hasLength(1));
        expect(fetched.parseResult.nodes.first.name, 'JP-Clash-OK');
      },
    );
  });
}
