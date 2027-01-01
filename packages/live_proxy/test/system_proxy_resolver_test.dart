import 'dart:io';

import 'package:live_net/live_net.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:test/test.dart';

void main() {
  const node = ProxyNode(id: 'n', name: 'node', protocol: ProxyProtocol.http, server: 'remote.invalid', port: 8888);
  final target = Uri.parse('http://media.example.org/stream');

  test('Windows ignores inactive and invalid settings and accepts a single endpoint', () {
    const parse = SystemProxyParser.parseWindowsRegistry;
    for (final enable in [null, 0]) {
      expect(parse(proxyEnable: enable, proxyServer: 'proxy:80'), same(SystemProxySnapshot.none));
    }
    for (final server in [null, '  ', 'host:0', 'host:65536', 'http://:8080', 'proxy:bad']) {
      expect(parse(proxyEnable: 1, proxyServer: server), same(SystemProxySnapshot.none));
    }
    for (final server in ['proxy:80', 'http://proxy:80/']) {
      expect(parse(proxyEnable: 1, proxyServer: server).httpRoute, const HttpProxyRoute('proxy', 80));
    }
    expect(parse(proxyEnable: 1, proxyServer: '[::1]:7890').httpRoute, const HttpProxyRoute('::1', 7890));
  });

  test('Windows routes HTTP and HTTPS destinations separately and honors override boundaries', () {
    final snapshot = SystemProxyParser.parseWindowsRegistry(
      proxyEnable: 1,
      proxyServer: 'http=plain:80;; HTTPS=secure:443; socks=other:1080;',
      proxyOverride: '<local>; *.Example.com; 192.168.*; Exact.org;;',
    );
    expect(snapshot.source, 'windows-registry');
    expect(snapshot.routeForUri(target), const HttpProxyRoute('plain', 80));
    expect(snapshot.routeForUri(Uri.parse('https://media.example.org/stream')), const HttpProxyRoute('secure', 443));
    expect(snapshot.socksOnlyEndpoint, isNull);
    expect(snapshot.bypassRules, ['<local>', '*.Example.com', '192.168.*', 'Exact.org']);
    for (final host in [
      'localhost',
      '127.0.0.1',
      '::1',
      '[::1]',
      'printer',
      'a.EXAMPLE.com',
      '192.168.1.2',
      'exact.ORG',
    ]) {
      expect(snapshot.bypassesHost(host), isTrue, reason: host);
    }
    for (final host in ['2001:db8::2', 'badexample.com', '192x168.1.2', 'sub.exact.org']) {
      expect(snapshot.bypassesHost(host), isFalse, reason: host);
    }
    expect(snapshot.routeForUri(Uri.parse('http://printer')), isNull);
  });

  test('Windows keeps SOCKS-only endpoints out of HTTP routing', () {
    for (final prefix in ['socks=', 'socks4=', 'socks5=', 'socks5://']) {
      final snapshot = SystemProxyParser.parseWindowsRegistry(
        proxyEnable: 1,
        proxyServer: '${prefix}proxy:1080',
        proxyOverride: '*.lan',
      );
      expect(snapshot.isSocksOnly, isTrue);
      expect(snapshot.routeForUri(target), isNull);
      expect(snapshot.socksOnlyEndpoint, 'proxy:1080');
      expect(snapshot.bypassRules, ['*.lan']);
    }
  });

  test('scutil respects enable flags, priority and the exception array', () {
    const raw = '''
<dictionary> {
  ExceptionsList : <array> {
    0 : *.local
    1 : .example.org
  }
  HTTPEnable : 1
  HTTPProxy : plain
  HTTPPort : 8080
  HTTPSEnable : 1
  HTTPSProxy : secure
  HTTPSPort : 8443
  SOCKSEnable : 1
  SOCKSProxy : localhost
  SOCKSPort : 1080
}
''';
    const parse = SystemProxyParser.parseMacOsScutil;
    final snapshot = parse(raw);
    expect(snapshot.source, 'macos-scutil');
    expect(snapshot.httpRoute, const HttpProxyRoute('secure', 8443));
    expect(snapshot.routeForUri(Uri.parse('http://stream.test/live.m3u8')), const HttpProxyRoute('plain', 8080));
    expect(snapshot.routeForUri(Uri.parse('https://stream.test/live.m3u8')), const HttpProxyRoute('secure', 8443));
    expect(snapshot.bypassRules, ['*.local', '.example.org']);
    expect(snapshot.routeForUri(target), isNull);
    final http = raw.replaceFirst('HTTPSEnable : 1', 'HTTPSEnable : 0');
    expect(parse(http).httpRoute, const HttpProxyRoute('plain', 8080));
    final socks = parse(http.replaceFirst('HTTPEnable : 1', 'HTTPEnable : 0'));
    expect(socks.isSocksOnly, isTrue);
    expect(socks.socksOnlyEndpoint, 'localhost:1080');
  });

  test('environment selects per destination scheme, rejects https:// TLS proxy downgrade and parses NO_PROXY', () {
    const parse = SystemProxyParser.parseEnvironment;
    final snapshot = parse({
      'https_proxy': 'http://[::1]:7890',
      'HTTP_PROXY': 'other:80',
      'NO_PROXY': ' .example.org, *.lan, ,',
    });
    expect(snapshot.source, 'environment');
    expect(snapshot.httpRoute, const HttpProxyRoute('::1', 7890));
    expect(snapshot.routeForUri(Uri.parse('http://stream.test/a')), const HttpProxyRoute('other', 80));
    expect(snapshot.routeForUri(Uri.parse('https://stream.test/a')), const HttpProxyRoute('::1', 7890));
    expect(snapshot.routeForUri(target), isNull);
    expect(snapshot.bypassesHost('example.org'), isTrue);
    expect(snapshot.bypassesHost('badexample.org'), isFalse);
    final tlsProxy = parse({'HTTPS_PROXY': 'https://proxy:443'});
    expect(tlsProxy.hasUsableHttpProxy, isFalse);
    expect(tlsProxy.isUnsupportedTlsProxy, isTrue);
    expect(tlsProxy.hasConfiguredProxy, isTrue);
    expect(tlsProxy.unsupportedTlsProxyEndpoint, 'https://proxy:443');
    final mixedTls = parse({'HTTP_PROXY': 'https://secure.example:8443', 'ALL_PROXY': 'http://fallback.example:3128'});
    expect(mixedTls.routeForUri(target), isNull);
    expect(
      mixedTls.routeForUri(Uri.parse('https://media.example.org/stream')),
      const HttpProxyRoute('fallback.example', 3128),
    );
    expect(mixedTls.isUnsupportedTlsProxy, isTrue);
    expect(mixedTls.unsupportedTlsProxyEndpoint, 'https://secure.example:8443');
    final mixedImplicitTls = parse({
      'HTTP_PROXY': 'https://secure.example',
      'ALL_PROXY': 'http://fallback.example:3128',
    });
    expect(mixedImplicitTls.routeForUri(target), isNull);
    expect(mixedImplicitTls.isUnsupportedTlsProxy, isTrue);
    expect(mixedImplicitTls.unsupportedTlsProxyEndpoint, 'https://secure.example:443');
    final winTls = SystemProxyParser.parseWindowsRegistry(proxyEnable: 1, proxyServer: 'https://secure.example');
    expect(winTls.hasUsableHttpProxy, isFalse);
    expect(winTls.isSocksOnly, isFalse);
    expect(winTls.isUnsupportedTlsProxy, isTrue);
    expect(winTls.hasConfiguredProxy, isTrue);
    expect(winTls.unsupportedTlsProxyEndpoint, 'https://secure.example:443');
    expect(
      parse({'HTTPS_PROXY': 'invalid:99999', 'http_proxy': 'host:81'}).httpRoute,
      const HttpProxyRoute('host', 81),
    );
    expect(parse({'ALL_PROXY': 'socks5://user:pass@host:1080'}).socksOnlyEndpoint, 'host:1080');
    expect(
      parse({'all_proxy': 'host:3128'}).routeForUri(Uri.parse('https://stream.test/a')),
      const HttpProxyRoute('host', 3128),
    );
    expect(parse({'all_proxy': 'host:3128', 'no_proxy': '*'}).routeForUri(target), isNull);
  });

  test('system driver follows changes and only probes applicable routes through the relay', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.method, 'HEAD');
      request.response.statusCode = 204;
      await request.response.close();
    });
    final route = HttpProxyRoute(server.address.address, server.port);
    var snapshot = SystemProxySnapshot(httpRoute: route);
    var clients = 0;
    final driver = SystemProxyDriver(
      readSnapshot: () => snapshot,
      clientFactory: () {
        clients++;
        return HttpClient();
      },
    );
    expect(driver.kind, ProxyDriverKind.systemProxy);
    expect(driver.isRunning, isTrue);
    expect(driver.routeForBucket(SiteRoutingBucket.domesticDirect), isNull);
    expect(driver.routeForBucket(SiteRoutingBucket.overseasGlobal), route);
    expect(await driver.selectNodeForBucket(SiteRoutingBucket.overseasJapan, node), isTrue);
    final result = await driver.probeNode(node, probeUrl: target, site: 'example');
    expect(result.httpStatus, 204);
    expect(result.site, 'example');
    expect(await driver.verifyNodeUnlock(node.name, target), 204);
    expect(await driver.verifyNodeUnlock(node.name, Uri.parse('http://localhost')), isNull);
    snapshot = const SystemProxySnapshot(socksOnlyEndpoint: 'localhost:1080');
    expect(driver.isRunning, isFalse);
    expect(driver.routeForBucket(SiteRoutingBucket.overseasGlobal), isNull);
    expect((await driver.probeNode(node, probeUrl: target)).reachable, isFalse);
    expect(clients, 2);
    await driver.dispose();
    snapshot = SystemProxySnapshot(httpRoute: route);
    expect(driver.isRunning, isFalse);
  });

  test('active VPN detection requires both a tunnel name and a usable address', () {
    bool active(String name, {bool mac = false, List<String> addresses = const ['10.0.0.1']}) =>
        OuterVpnDetector.hasActiveVpnInterface([(name: name, addresses: addresses)], isMacOs: mac);

    for (final name in [
      'tun0',
      'TAP1',
      'ppp2',
      'wg0',
      'WireGuard VPN',
      'sing-box',
      'FlClash',
      'Mihomo',
      'Wintun',
      'v2ray',
    ]) {
      expect(active(name), isTrue, reason: name);
    }
    expect(active('utun0', mac: true), isFalse);
    expect(active('utun0'), isTrue);
    expect(active('eth0'), isFalse);
    expect(active('tunnel'), isFalse);
    expect(active('wg1', addresses: []), isFalse);
    expect(active('tun0', addresses: ['', '127.1.2.3', '::1', '169.254.1.1', 'fe80::1%tun0']), isFalse);
    expect(active('tun0', addresses: ['::1', 'fd00::1']), isTrue);
  });
}
