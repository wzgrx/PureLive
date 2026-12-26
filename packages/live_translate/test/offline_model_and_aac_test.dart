import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

void main() {
  group('OfflineModelPackManager & AAC ADTS Whisper pipeline', () {
    test('downloads, verifies SHA-256, tracks disk usage, rejects mismatch, and deletes packs', () async {
      final dir = await Directory.systemTemp.createTemp('purelive_offline_pack_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final payload = Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
      final goodSha = sha256.convert(payload).toString();
      server.listen((req) async {
        req.response
          ..statusCode = 200
          ..contentLength = payload.length
          ..add(payload);
        await req.response.close();
      });

      final mgr = OfflineModelPackManager(dir);
      const spec = OfflineModelCatalog.sileroVad;
      final before = await mgr.scanAll();
      expect(before[spec.modelId]!.state, OfflinePackInstallState.notInstalled);

      // SHA-256 mismatch must fail cleanly and leave no corrupt target file.
      await expectLater(
        () =>
            mgr.download(spec, overrideUri: Uri.parse('http://127.0.0.1:${server.port}/m'), expectedSha256: 'deadbeef'),
        throwsA(isA<FormatException>()),
      );
      expect(mgr.fileFor(spec.modelId).existsSync(), isFalse);

      // Valid download commits atomically and tracks disk bytes.
      final res = await mgr.download(
        spec,
        overrideUri: Uri.parse('http://127.0.0.1:${server.port}/m'),
        expectedSha256: goodSha,
      );
      expect(res.status.state, OfflinePackInstallState.installed);
      expect(res.sha256Hex, goodSha);
      expect(await mgr.totalDiskBytes(), payload.length);

      await mgr.delete(spec.modelId);
      expect(await mgr.totalDiskBytes(), 0);
    });

    test(
      'OpenAiCompatibleSpeechProvider uploads AAC ADTS frames from FLV/HLS relay to /audio/transcriptions',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var sawAacUpload = false;
        server.listen((req) async {
          final bodyText = await const Utf8Decoder(allowMalformed: true).bind(req).join();
          if (req.uri.path.endsWith('/audio/transcriptions') &&
              bodyText.contains('chunk.aac') &&
              bodyText.contains('audio/aac')) {
            sawAacUpload = true;
          }
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'language': 'ja',
                'segments': [
                  {'start': 0.0, 'end': 1.0, 'text': 'こんにちは'},
                ],
              }),
            );
          await req.response.close();
        });

        final http = IoTranslationHttpClient();
        addTearDown(http.close);
        final provider = OpenAiCompatibleSpeechProvider(
          baseUri: Uri.parse('http://127.0.0.1:${server.port}/v1'),
          apiKey: 'test-key',
          chunkFlushDuration: const Duration(milliseconds: 500),
          httpClient: http,
        );
        const aacFmt = AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2);
        expect(provider.capabilities.acceptedFormats, contains(aacFmt));

        final session = await provider.open(
          const SpeechRequest(
            epoch: TranslationEpoch(),
            mode: SpeechMode.chunkedAsr,
            format: aacFmt,
            sourceLanguage: 'ja',
          ),
        );
        final finals = <SpeechFinal>[];
        final sub = session.events.listen((e) {
          if (e is SpeechFinal) finals.add(e);
        });

        await session.send(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: 1,
            format: aacFmt,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 600000,
            data: Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80, 0x02, 0x1F, 0xFC, 0x01, 0x02]),
          ),
        );
        await session.finishInput();
        await session.cancel();
        await sub.cancel();

        expect(sawAacUpload, isTrue);
        expect(finals, hasLength(1));
        expect(finals.first.text, 'こんにちは');
      },
    );
  });
}
