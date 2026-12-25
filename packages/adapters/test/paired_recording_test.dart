import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:astra_adapters/hls_session.dart';
import 'package:astra_adapters/playlist_relay.dart';
import 'package:astra_adapters/recordings.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

// Keep the production HLS host checks. Only the test transport sees loopback.
class _LocalMedia extends Fake implements HttpClient {
  _LocalMedia(this.client, this.port, [this.host = 'fixture.ttvnw.net']);
  final String host;
  final HttpClient client;
  final int port;

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    expect(url.host, host);
    return client.getUrl(Uri.http('127.0.0.1:$port', url.path));
  }

  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;

  @override
  set autoUncompress(bool value) => client.autoUncompress = value;

  @override
  set maxConnectionsPerHost(int? value) => client.maxConnectionsPerHost = value;

  @override
  void close({bool force = false}) => client.close(force: force);
}

void main() {
  test('fixed live HLS keeps one segment ahead across slow reads and playlist refreshes', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final first = Completer<void>(), next = Completer<void>(), release = Completer<void>();
    final calls = <String>[];
    final cut = Completer<void>();
    addTearDown(() { if (!cut.isCompleted) cut.complete(); });
    addTearDown(() => upstream.close(force: true));
    var polls = 0;
    var rolled = false;
    upstream.listen((request) async {
      final path = request.uri.path;
      if (path.endsWith('.m3u8')) {
        // All four segments are already advertised. A stalled refresh
        // must not prevent the player from starting the next known read.
        if (++polls > 1 && !calls.contains('/4.ts')) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          await request.response.close();
          return;
        }
        final head = polls <= 3 ? 1 : 4;
        if (head == 4) rolled = true;
        request.response.write('#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXT-X-MEDIA-SEQUENCE:$head\n');
        request.response.write('#EXT-X-FIRST-SEGMENT-TIMESTAMP:1234\n');
        for (int n = head; n <= 4; n++) {
          request.response.write('#EXTINF:1,\n$n.ts\n');
        }
      } else {
        calls.add(path);
        request.response.headers.contentType = ContentType('video', 'mp2t');
        if (path == '/4.ts') {
          request.response.contentLength = 10;
          final socket = await request.response.detachSocket();
          socket.add(utf8.encode('half'));
          await socket.flush();
          await cut.future;
          // The player joined after ~4.3s. Continue across the original
          // speculative timeout, then truncate the final byte on purpose.
          try {
            socket.add(utf8.encode('-'));
            await socket.flush();
            await Future<void>.delayed(const Duration(milliseconds: 4400));
            socket.add(utf8.encode('sent'));
            await socket.flush();
          } on SocketException {
            // The prefix assertion below detects premature relay closure.
          } finally {
            socket.destroy();
          }
          return;
        }
        if (path == '/2.ts' && !first.isCompleted) {
          request.response.write('first');
          await request.response.flush();
          first.complete();
          await release.future;
        }
        if (path == '/3.ts' && !next.isCompleted) {
          // mpv can join immediately while a fresh connection is still
          // waiting for headers. Do not restart the same request at 1.2s.
          next.complete();
          await Future<void>.delayed(const Duration(milliseconds: 1450));
          request.response.bufferOutput = false;
          request.response.contentLength = 5;
          request.response.write('me');
          await request.response.flush();
          // Keep the body in flight as the playlist rolls past it.
          await Future<void>.delayed(const Duration(milliseconds: 2850));
          request.response.write('dia');
          await request.response.close();
          return;
        }
        request.response.write('media');
      }
      await request.response.close();
    });
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    final player = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => player.close(force: true));
    final root = Uri.https('fixture.sooplive.com', '/fixed.m3u8');
    final relay = (await HttpOverrides.runZoned(
      () => const LocalHls().live('soop', Line(root, label: 'hls')),
      createHttpClient: (_) => _LocalMedia(client, upstream.port, root.host),
    ))!;
    addTearDown(relay.close);
    Future<String> fetch(Uri uri) async {
      final response = await (await player.getUrl(uri)).close();
      expect(response.statusCode, 200);
      return utf8.decoder.bind(response).join();
    }
    final observed = <String>[];
    (relay as ObservableLocalPlaylist).setSegmentObserver(
        (_, bytes, _, _, _) => observed.add(utf8.decode(bytes)));
    final list = await fetch(relay.entry);
    final segments = const LineSplitter().convert(list).where((l) => l.endsWith('.ts')).toList();
    expect(calls, isEmpty);
    final current = fetch(relay.entry.resolve(segments[1]));
    try {
      await first.future.timeout(const Duration(seconds: 2));
      await next.future.timeout(const Duration(seconds: 2));
      expect(calls, ['/2.ts', '/3.ts']);
    } finally {
      release.complete();
      await current;
    }
    final request = await player.getUrl(relay.entry.resolve(segments[2]));
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-');
    final response = await request.close();
    expect(response.statusCode, 206);
    expect(response.headers.value(HttpHeaders.contentRangeHeader), 'bytes 0-4/5');
    final bytes = <int>[];
    await for (final block in response) {
      if (bytes.isEmpty) expect(rolled, isFalse, reason: 'first bytes must arrive during the slow read');
      bytes.addAll(block);
    }
    expect(utf8.decode(bytes), 'media');
    expect(polls, greaterThanOrEqualTo(3));
    expect(rolled, isTrue);
    // A truncated response must end this request. Appending a second
    // download would corrupt the decoder input and the speech observer.
    final last = await (await player.getUrl(relay.entry.resolve(segments[3]))).close();
    final prefix = <int>[];
    await expectLater(last.forEach((block) {
      prefix.addAll(block);
      if (!cut.isCompleted) cut.complete();
    }).timeout(const Duration(seconds: 7)), throwsA(isA<HttpException>()));
    expect(utf8.decode(prefix), 'half-sent');
    expect(calls, ['/2.ts', '/3.ts', '/4.ts']);
    expect(observed, ['firstmedia', 'media']);
  });

  test('fixed HLS skips obsolete reads but finishes overlapping player requests', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final resume = Completer<void>(), polled = Completer<void>();
    final skipped = Completer<void>(), jumped = Completer<void>();
    final calls = <String>[];
    var pages = 0;
    addTearDown(() async {
      if (!resume.isCompleted) resume.complete();
      if (!jumped.isCompleted) jumped.complete();
      await upstream.close(force: true);
    });
    upstream.listen((request) async {
      final path = request.uri.path;
      final out = request.response;
      if (path.endsWith('.m3u8')) {
        final start = ++pages;
        out.writeln('#EXTM3U');
        out.writeln('#EXT-X-TARGETDURATION:1');
        out.writeln('#EXT-X-MEDIA-SEQUENCE:$start');
        for (int i = start; i < start + 6; i++) {
          out.writeln('#EXTINF:1,');
          out.writeln('$i.ts');
        }
        await out.close();
        if (start == 2) polled.complete();
        return;
      }
      calls.add(path);
      out.headers.contentType = ContentType('video', 'mp2t');
      if (path == '/2.ts') {
        out.contentLength = 6;
        out.bufferOutput = false;
        out.write('fir');
        await out.flush();
        await resume.future;
        out.write('st!');
      } else {
        if (path == '/3.ts') {
          if (!skipped.isCompleted) skipped.complete();
          await jumped.future;
        }
        out.write('ok');
      }
      await out.close();
    });
    final player = HttpClient()..findProxy = (_) => 'DIRECT';
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => player.close(force: true));
    final root = Uri.https('fixture.sooplive.com', '/fixed.m3u8');
    final stream = (await HttpOverrides.runZoned(
      () => const LocalHls().live('soop', Line(root, label: 'hls')),
      createHttpClient: (_) => _LocalMedia(client, upstream.port, root.host),
    ))!;
    addTearDown(stream.close);
    Future<String> read(Uri uri) async =>
        utf8.decoder.bind(await (await player.getUrl(uri)).close()).join();
    final list = await read(stream.entry);
    final parts = const LineSplitter().convert(list).where((l) => l.endsWith('.ts'))
        .map(stream.entry.resolve).toList();
    await read(parts.first);
    final slow = await (await player.getUrl(parts[1])).close();
    await skipped.future.timeout(const Duration(seconds: 2));
    // After a jump the decoder may finish 5 before it has drained 2.
    expect(await read(parts[4]), 'ok');
    jumped.complete();
    resume.complete();
    expect(await utf8.decoder.bind(slow).join(), 'first!');
    await polled.future.timeout(const Duration(seconds: 3));
    expect(await read(stream.entry), contains('#EXT-X-MEDIA-SEQUENCE:2'));
    expect(pages, 2);
    expect(await read(stream.entry), contains('#EXT-X-MEDIA-SEQUENCE:3'));
    expect(calls.where((path) => path == '/2.ts'), hasLength(1));
    expect(calls, isNot(contains('/4.ts')));
  });

  test('direct speech starts from the first requested live-edge segment', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final calls = <String>[];
    upstream.listen((request) async {
      calls.add(request.uri.path);
      if (request.uri.path.endsWith('.m3u8')) {
        request.response.write('#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXT-X-MEDIA-SEQUENCE:100\n');
        for (var i = 0; i < 100; i++) {
          request.response.write('#EXTINF:6,\n$i.ts\n');
        }
      } else {
        request.response.headers.contentType = ContentType('video', 'mp2t');
        request.response.add([0x47, 0x40, 0, 0x10, 1, 2, 3, 4]);
      }
      await request.response.close();
    });
    final player = HttpClient(), client = HttpClient();
    addTearDown(() => player.close(force: true));
    final entry = Uri.https('fixture.example', '/live.m3u8');
    final relay = (await HttpOverrides.runZoned(
      () => const LocalHls().live('direct', Line(entry), rankVariants: true),
      createHttpClient: (_) => _LocalMedia(client, upstream.port, entry.host),
    ))!;
    addTearDown(relay.close);
    final observed = <int>[];
    (relay as ObservableLocalPlaylist).setObservedSegmentObserver((s) => observed.add(s.sequence));
    final response = await (await player.getUrl(relay.entry)).close();
    final rows = const LineSplitter().convert(await utf8.decoder.bind(response).join());
    final target = rows.where((s) => s.endsWith('.ts')).elementAt(97);
    final media = await (await player.getUrl(relay.entry.resolve(target))).close();
    await media.drain<void>();
    expect(observed, [197]);
    expect(calls, ['/live.m3u8', '/97.ts']);
  });

  test('mpv opens one preferred rendition with its audio and subtitle groups', () async {
    final entry = Uri.https('fixture.example', '/master.m3u8');
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final calls = <String>[];
    upstream.listen((request) async {
      calls.add(request.uri.path);
      request.response.write(request.uri.path == '/master.m3u8'
          ? '#EXTM3U\n#EXT-X-VERSION:3\n'
            '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="EN",URI="audio.m3u8"\n'
            '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="EN",URI="cc.m3u8"\n'
            '#EXT-X-STREAM-INF:RESOLUTION=640x360,BANDWIDTH=900000,AUDIO="a",SUBTITLES="s"\n'
            'low.m3u8\n'
            '#EXT-X-STREAM-INF:RESOLUTION=1920x1080,BANDWIDTH=5000000,AUDIO="a",SUBTITLES="s"\n'
            'high.m3u8\n'
          : '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\npart.ts\n');
      await request.response.close();
    });
    final player = HttpClient(), client = HttpClient();
    addTearDown(() => player.close(force: true));
    final relay = (await HttpOverrides.runZoned(
      () => const LocalHls().live('direct', Line(entry), rankVariants: true),
      createHttpClient: (_) => _LocalMedia(client, upstream.port, entry.host),
    ))!;
    addTearDown(relay.close);
    (relay as DirectLivePlaylist).rankVariants((labels) {
      expect(labels, ['1080p', '360p']);
      return labels.indexOf('360p');
    });
    final response = await (await player.getUrl(relay.entry)).close();
    final body = await utf8.decoder.bind(response).join();
    expect(body, contains('TYPE=SUBTITLES'));
    expect(body, contains('TYPE=AUDIO'));
    expect(body, contains('640x360'));
    expect(body, isNot(contains('1920x1080')));
    expect(body, isNot(contains(entry.host)));
    final selected = const LineSplitter().convert(body).singleWhere((s) => s.endsWith('.m3u8'));
    final child = await (await player.getUrl(relay.entry.resolve(selected))).close();
    expect(child.statusCode, 200);
    await child.drain<void>();
    expect(calls, ['/master.m3u8', '/low.m3u8']);
  });

  test('direct speech follows only player requests on the selected HTTPS origin', () async {
    const hls = LocalHls();
    final entry = Uri.https('fixture.example', '/stream.m3u8');
    expect(await hls.live('direct', Line(entry)), isNull);
    expect(await hls.live('iptv', Line(entry)), isNull);
    for (final line in [
      Line(entry.replace(scheme: 'http')),
      Line(entry.replace(port: 8443)),
      Line(entry.replace(userInfo: 'guest')),
      Line(entry, audioOnly: true),
      Line(entry, headers: const {'Cookie': 'test'}),
    ]) {
      expect(await hls.live('direct', line, speech: true), isNull);
    }

    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final requests = <String>[];
    var external = false;
    upstream.listen((request) async {
      requests.add(request.uri.path);
      final segment = external ? 'https://cdn.fixture.example/one.ts' : 'one.ts';
      request.response.write(request.uri.path.endsWith('.ts')
          ? 'media'
          : '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\n$segment\n#EXTINF:4,\ntwo.ts\n');
      await request.response.close();
    });
    final player = HttpClient();
    addTearDown(() => player.close(force: true));
    for (final site in ['direct', 'iptv']) {
      requests.clear();
      external = false;
      final client = HttpClient();
      final relay = (await HttpOverrides.runZoned(
        () => hls.live(site, Line(entry), speech: true),
        createHttpClient: (_) => _LocalMedia(client, upstream.port, entry.host),
      ))!;
      addTearDown(relay.close);
      expect(relay, isA<ObservableLocalPlaylist>());
      final response = await (await player.getUrl(relay.entry)).close();
      expect(response.statusCode, 200);
      final body = await utf8.decoder.bind(response).join();
      expect(body, isNot(contains(entry.host)));
      final alias = const LineSplitter().convert(body).firstWhere((s) => s.endsWith('.ts'));
      final media = await (await player.getUrl(relay.entry.resolve(alias))).close();
      expect(await utf8.decoder.bind(media).join(), 'media');
      external = true;
      final blocked = await (await player.getUrl(relay.entry)).close();
      await blocked.drain<void>();
      expect(blocked.statusCode, greaterThanOrEqualTo(400));
      expect(requests, ['/stream.m3u8', '/one.ts', '/stream.m3u8']);
    }
  });

  test('TwitCasting scopes guest cookies to one playlist and honors deletion', () async {
    final root = Uri.parse(
      'https://media.twitcasting.tv/tc.livehls/v1/streams/123/hls/1.0/media.m3u8',
    );
    final session = TwitCastingSession.open('twitcasting', root)!;
    expect(session.allows(root.resolve('init')), isTrue);
    expect(session.allows(root.resolve('../../../124/hls/1.0/init')), isFalse);
    expect(session.allows(root.replace(host: 'other.twitcasting.tv')), isFalse);
    expect(session.allows(root.replace(scheme: 'http')), isFalse);
    expect(session.allows(root.resolve('part%2F..%2Finit')), isFalse);
    expect(TwitCastingSession.open('twitcasting', root.replace(host: 'nottwitcasting.tv')), isNull);

    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final calls = <String?>[];
    final prefetched = Completer<void>();
    var advance = false;
    upstream.listen((request) async {
      calls.add(request.headers.value('cookie'));
      if (request.uri.path.endsWith('.m3u8')) {
        final age = calls.length == 1 ? 600 : 0;
        request.response.headers
          ..add('Set-Cookie', 'guest=fixture; Path=/tc.livehls/; Max-Age=$age; HttpOnly')
          ..add('Set-Cookie', 'foreign=no; Domain=other.twitcasting.tv; Path=/')
          ..add('Set-Cookie', 'outside=no; Path=/other/')
          ..add('Set-Cookie', 'expired=no; Path=/; Max-Age=0');
        final start = advance ? 3 : 1;
        request.response.write(
          '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:$start\n'
          '#EXT-X-MAP:URI="init"\n',
        );
        for (var i = start; i <= 3; i++) {
          request.response.write('#EXTINF:4,\npart$i\n');
        }
      } else {
        if (request.uri.path.endsWith('part2')) prefetched.complete();
        request.response.write('payload');
      }
      await request.response.close();
    });
    final player = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => player.close(force: true));
    Future<LocalPlaylist> open() async {
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      final relay = (await HttpOverrides.runZoned(
        () => const LocalHls().live('twitcasting', Line(root, label: 'hls')),
        createHttpClient: (_) => _LocalMedia(client, upstream.port, root.host),
      ))!;
      addTearDown(relay.close);
      return relay;
    }

    Future<String> fetch(Uri uri) async {
      final response = await (await player.getUrl(uri)).close();
      expect(response.statusCode, 200);
      expect(response.headers['set-cookie'], isNull);
      return utf8.decoder.bind(response).join();
    }

    final entry = (await open()).entry;
    final playlist = await fetch(entry);
    expect(playlist, isNot(contains('fixture')));
    final init = RegExp(r'URI="([^"]+\.mp4)"').firstMatch(playlist)![1]!;
    final segments = const LineSplitter().convert(playlist)
        .where((line) => line.endsWith('.m4s')).toList();
    expect(segments, hasLength(3));
    await fetch(entry.resolve(init));
    await fetch((await open()).entry);
    expect(calls, [null, 'guest=fixture', null]);

    await fetch(entry.resolve(segments.first));
    await prefetched.future.timeout(const Duration(seconds: 2));
    await fetch(entry.resolve(segments[1]));
    await fetch(entry.resolve(segments.last));
    advance = true;
    final refreshed = await fetch(entry);
    expect(refreshed, contains('#EXT-X-MEDIA-SEQUENCE:2\n'));
    expect(refreshed, contains(segments[1]));
    await fetch(entry.resolve(init));
    expect(calls, [
      null, 'guest=fixture', null, 'guest=fixture', 'guest=fixture',
      'guest=fixture', 'guest=fixture', null,
    ]);
  });

  test('paired playback opens both lists once and refreshes on demand', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final counts = <String, int>{};
    final bothRequested = Completer<void>();
    upstream.listen((request) async {
      final leaf = request.uri.pathSegments.last;
      final turn = counts.update(leaf, (n) => n + 1, ifAbsent: () => 1);
      if (counts.length == 2 && !bothRequested.isCompleted) bothRequested.complete();
      request.response.write(
        '#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:$turn\n'
        '#EXT-X-MAP:URI="init/"\n#EXTINF:2,\nsegment/$turn/\n',
      );
      await request.response.close();
    });
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    final player = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => player.close(force: true));
    final root = Uri.parse('https://fixture.ttvnw.net/master.m3u8');
    final pair = HlsPair(
      audio: root.resolve('a.m3u8'),
      video: root.resolve('v.m3u8'),
      name: 'audio',
      bandwidth: 100000,
    );
    final relay = (await HttpOverrides.runZoned(
      () => const LocalHls().live('twitch', Line(root, hlsPair: pair, label: 'hls')),
      createHttpClient: (_) => _LocalMedia(client, upstream.port),
    ))!;
    addTearDown(relay.close);
    Future<String> get(String name) async {
      final req = await player.getUrl(relay.entry.resolve(name));
      final res = await req.close();
      expect(res.statusCode, 200);
      return utf8.decoder.bind(res).join();
    }
    await get('master.m3u8');
    expect(counts, isEmpty);
    await get('audio.m3u8');
    await bothRequested.future.timeout(const Duration(seconds: 2));
    final first = await get('video.m3u8');
    expect(first, contains('.mp4"'));
    expect(first, contains('.m4s'));
    expect(first, contains('MEDIA-SEQUENCE:1'));
    expect(counts, {'a.m3u8': 1, 'v.m3u8': 1});
    expect(await get('video.m3u8'), contains('MEDIA-SEQUENCE:2'));
    expect(counts, {'a.m3u8': 1, 'v.m3u8': 2});
  });

  test('Steam paired streams remain inside the selected broadcast', () {
    const base = 'https://cdn.steamcontent.com/broadcast/76561198000000000/72';
    const origin = '?broadcast_origin=edge.steamserver.net';
    const path = 'hls_manifest/0/cdn.steamcontent.com';
    final master = Uri.parse('$base/$path/master.m3u8$origin');
    bool accepts(String link) =>
        HlsPair.permits('steambroadcast', Uri.parse(link), master: master);
    expect(accepts(master.toString()), isTrue);
    expect(accepts('$base/$path/1/stream.m3u8$origin'), isTrue);
    expect(accepts('$base/segment/audio/1/init/$origin'), isTrue);
    expect(accepts('$base/segment/video/1/2/$origin'), isTrue);
    for (final other in [
      base.replaceFirst('/72', '/73'),
      base.replaceFirst('800000000', '800000001'),
      base.replaceFirst('cdn.', 'other.'),
      base.replaceFirst('steamcontent.com', 'steamcontent.com.invalid'),
      base.replaceFirst('https:', 'http:'),
    ]) {
      expect(accepts('$other/segment/audio/1/2/$origin'), isFalse);
    }
    expect(accepts('$base/segment/video/1/2/'), isFalse);
    expect(accepts('$base/segment/video/1/2/${origin}.invalid'), isFalse);
    expect(accepts('$base/segment/video/1/%2F/$origin'), isFalse);
    expect(accepts('$base/other/video/1/2/$origin'), isFalse);
  });

  for (final format in ['fmp4', 'mpegts']) {
    test(
      'paired $format keeps the encoder delay and final short AAC segment',
      () async {
        final dir = await Directory.systemTemp.createTemp('astra-pair-');
        addTearDown(() => dir.delete(recursive: true));
        // B frames and AAC priming yield independent start times. Eight
        // seconds leaves a final, single-frame audio segment after the video.
        final encode = await Process.run('ffmpeg', [
          '-nostdin',
          '-v',
          'error',
          '-f',
          'lavfi',
          '-i',
          'color=size=160x90:rate=25:duration=8',
          '-f',
          'lavfi',
          '-i',
          'sine=sample_rate=48000:duration=8',
          '-map',
          '0:v',
          '-map',
          '1:a',
          '-c:v',
          'libx264',
          '-threads',
          '1',
          '-g',
          '50',
          '-bf',
          '2',
          '-c:a',
          'aac',
          '-f',
          'hls',
          '-hls_playlist_type',
          'vod',
          '-hls_time',
          '2',
          '-hls_segment_type',
          format,
          '-var_stream_map',
          'v:0 a:0',
          '%v.m3u8',
        ], workingDirectory: dir.path);
        expect(encode.exitCode, 0, reason: encode.stderr.toString());
        if (format == 'fmp4') {
          // Steam supplies only stsd's local index 1. Keep the audio
          // reference intact, and omit dinf from the video input.
          final text = await File.fromUri(dir.uri.resolve('0.m3u8')).readAsString();
          final path = RegExp('#EXT-X-MAP:URI="([^"]+)"').firstMatch(text)![1]!;
          final init = File.fromUri(dir.uri.resolve(path));
          final bytes = await init.readAsBytes();
          final index = latin1.decode(bytes).indexOf('dinf');
          expect(index, greaterThan(0));
          bytes.setRange(index, index + 4, ascii.encode('free'));
          await init.writeAsBytes(bytes);
        }

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((request) async {
          final file = File.fromUri(
            dir.uri.resolve(request.uri.pathSegments.single),
          );
          final data = await file.readAsBytes();
          request.response.contentLength = data.length;
          request.response.add(data);
          await request.response.close();
        });
        final client = HttpClient()..findProxy = (_) => 'DIRECT';
        addTearDown(() => client.close(force: true));
        final source = Uri.parse('https://fixture.ttvnw.net/');
        final pair = HlsPair(
          video: source.resolve('0.m3u8'),
          audio: source.resolve('1.m3u8'),
          bandwidth: 100000,
          name: 'fixture',
        );
        final take = await HttpOverrides.runZoned(() async {
          final job = DiskArchive(dir).begin(
            Room(RoomId('twitch', 'sample'), name: 'Sample', title: 'Local'),
            Line(pair.video, hlsPair: pair),
            limit: 0,
            gifts: false,
          );
          final file = await job.result;
          expect((job as CaptureOutcome).failure, isNull);
          expect(file.incomplete, isFalse);
          return file;
        }, createHttpClient: (_) => _LocalMedia(client, server.port));

        final movie = await dir
            .list(recursive: true)
            .singleWhere((f) => f.uri.pathSegments.last == take.id);
        final probe = await Process.run('ffprobe', [
          '-v',
          'error',
          '-count_packets',
          '-show_entries',
          'stream=codec_type,start_time,nb_read_packets',
          '-of',
          'json',
          movie.path,
        ]);
        expect(probe.exitCode, 0, reason: probe.stderr.toString());
        final tracks = jsonDecode(probe.stdout as String)['streams'] as List;
        final video = tracks.singleWhere((s) => s['codec_type'] == 'video');
        final audio = tracks.singleWhere((s) => s['codec_type'] == 'audio');
        expect(video['nb_read_packets'], '200');
        expect(audio['nb_read_packets'], '376');
        expect(
          double.parse(video['start_time']) - double.parse(audio['start_time']),
          closeTo(1024 / 48000, 0.001),
        );
      },
      skip: Platform.environment['PURELIVE_TEST_FFMPEG'] != '1',
    );
  }
}
