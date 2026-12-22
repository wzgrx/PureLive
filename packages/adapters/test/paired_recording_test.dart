import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:astra_adapters/playlist_relay.dart';
import 'package:astra_adapters/recordings.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

// Keep the production HLS host checks. Only the test transport sees loopback.
class _LocalMedia extends Fake implements HttpClient {
  _LocalMedia(this.client, this.port);
  final HttpClient client;
  final int port;

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    expect(url.host, 'fixture.ttvnw.net');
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
