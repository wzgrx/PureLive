import 'dart:convert';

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
  });
}
