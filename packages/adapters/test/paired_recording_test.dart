import 'dart:convert';
import 'dart:io';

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
  void close({bool force = false}) => client.close(force: force);
}

void main() {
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
