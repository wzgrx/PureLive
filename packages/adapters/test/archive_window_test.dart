import 'dart:convert';
import 'dart:io';

import 'package:astra_adapters/playlist_relay.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

class _Origin extends Fake implements HttpClient {
  _Origin(this.port);
  final int port;
  final client = HttpClient()..findProxy = (_) => 'DIRECT';

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    expect(url.host, 'fixture.huya.com');
    return client.getUrl(Uri.http('127.0.0.1:$port', url.path));
  }

  @override
  set connectionTimeout(Duration? d) => client.connectionTimeout = d;
  @override
  set maxConnectionsPerHost(int? n) => client.maxConnectionsPerHost = n;
  @override
  set autoUncompress(bool b) => client.autoUncompress = b;
  @override
  void close({bool force = false}) => client.close(force: force);
}

void main() {
  test('a 200 without media cannot confirm an archive seek', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final origin = _Origin(server.port);
    final requests = <String>[];
    List<int> packet(List<int> header) => [
      ...header,
      ...List.filled(188 - header.length, 0xff),
    ];
    final tables = [
      ...packet([0x47, 0x40, 0, 0x10, 0, 0, 0xb0]),
      ...packet([0x47, 0x50, 0, 0x10, 0, 2, 0xb0]),
    ];
    final media = [
      ...tables,
      ...packet([0x47, 0x41, 0, 0x30, 2, 0, 0, 0, 0, 1, 0xc0, 0, 8]),
    ];
    server.listen((request) async {
      final response = request.response;
      final path = request.uri.path;
      requests.add(path);
      if (path == '/index.m3u8') {
        response.write(
          '#EXTM3U\n#EXT-X-TARGETDURATION:6\n'
          '#EXTINF:6,\na.ts\n#EXTINF:6,\nb.ts\n#EXTINF:6,\nc.ts\n#EXT-X-ENDLIST\n',
        );
      } else if (path == '/a.ts' && requests.length == 2) {
        response.headers.contentType = ContentType.html;
        response.write('<html>error</html>');
      } else if (path == '/a.ts' && requests.length == 4) {
        response.add(tables.sublist(0, 120));
        await response.flush();
        response.add(tables.sublist(120));
      } else {
        response.contentLength = media.length;
        response.add(media);
      }
      await response.close();
    });
    final window = (await HttpOverrides.runZoned(
      () => const LocalHls().archive(
        Line(Uri.https('fixture.huya.com', '/index.m3u8')),
      ),
      createHttpClient: (_) => origin,
    ))!;
    addTearDown(window.close);
    final monitor = window as ArchiveOriginMonitor;
    final player = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => player.close(force: true));
    Future<List<int>> fetch(Uri uri, int status) async {
      final result = await (await player.getUrl(uri)).close();
      expect(result.statusCode, status);
      return result.fold<List<int>>([], (all, bytes) => all..addAll(bytes));
    }

    final playlist = utf8.decode(await fetch(window.entry, 200));
    final parts = const LineSplitter()
        .convert(playlist)
        .where((line) => line.endsWith('.ts'))
        .map(window.entry.resolve)
        .toList();
    expect(await fetch(parts.first, 502), isEmpty);
    expect(await fetch(parts[1], 200), media);
    expect(monitor.skippedOrigin(Duration.zero), isTrue);

    await fetch(window.entry, 200);
    expect(await fetch(parts.first, 502), isEmpty);
    expect(await fetch(parts.first, 200), media);
    expect(await fetch(parts[1], 200), media);
    expect(monitor.skippedOrigin(Duration.zero), isFalse);
    expect(requests, [
      '/index.m3u8',
      '/a.ts',
      '/b.ts',
      '/a.ts',
      '/a.ts',
      '/b.ts',
    ]);
  });
}
