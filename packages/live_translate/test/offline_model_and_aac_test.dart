import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

Uint8List _buildAdtsFrame({int sampleRateIndex = 3, int channels = 2, int payloadBytes = 16}) {
  final frameLen = 7 + payloadBytes;
  final out = Uint8List(frameLen)
    ..[0] = 0xFF
    ..[1] = 0xF1
    ..[2] = (1 << 6) | ((sampleRateIndex & 0x0F) << 2) | ((channels >> 2) & 0x01)
    ..[3] = ((channels & 0x03) << 6) | ((frameLen >> 11) & 0x03)
    ..[4] = (frameLen >> 3) & 0xFF
    ..[5] = ((frameLen & 0x07) << 5) | 0x1F
    ..[6] = 0xFC;
  for (var i = 7; i < frameLen; i++) {
    out[i] = (i * 13) & 0xFF;
  }
  return out;
}

final class _FakeSameLangAndMissingTranslator implements TextTranslator {
  new({this.modeToReturn = 'same'});

  String modeToReturn;
  int calls = 0;

  @override
  String get id => 'fake_offline_tx';

  @override
  String get displayName => 'Fake Offline TX';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  TextCapabilities get capabilities => const TextCapabilities();

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 1);

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    calls++;
    for (final item in request.items) {
      if (modeToReturn == 'same') {
        yield TranslationResult(
          requestId: request.requestId,
          itemId: item.id,
          translatedText: item.text,
          detectedSourceLanguage: 'zh',
          isSameLanguage: true,
        );
      } else if (modeToReturn == 'missing') {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(TranslationErrorKind.modelUnavailable, '缺少离线语言包：ja'),
        );
      } else {
        yield TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: '译:${item.text}');
      }
    }
  }
}

void main() {
  group('OfflineModelPackManager & AAC ADTS Whisper pipeline', () {
    test('downloads, verifies SHA-256, tracks disk usage, rejects mismatch, and blocks unrunnable packs', () async {
      final dir = await Directory.systemTemp.createTemp('purelive_offline_pack_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close(force: true);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final payload = Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
      final fileDigest = sha256.convert(payload);
      final goodBundleSha = sha256.convert([for (var i = 0; i < 4; i++) ...fileDigest.bytes]).toString();
      server.listen((req) async {
        req.response
          ..statusCode = 200
          ..contentLength = payload.length
          ..add(payload);
        await req.response.close();
      });

      final mgr = OfflineModelPackManager(dir);
      // Production download unconditionally refuses dead unrunnable models with zero bypasses (P0-09, B21).
      await expectLater(() => mgr.download(OfflineModelCatalog.sileroVad), throwsA(isA<UnsupportedError>()));
      await expectLater(
        () => mgr.download(OfflineModelCatalog.sileroVad, overrideUri: Uri.parse('http://127.0.0.1:${server.port}/m')),
        throwsA(isA<UnsupportedError>()),
      );
      await expectLater(() => mgr.download(OfflineModelCatalog.hyMt3_7bQ4Km), throwsA(isA<UnsupportedError>()));

      // Default scanAll scans only runnable ASR models.
      final defaultScan = await mgr.scanAll();
      expect(defaultScan.keys, containsAll(['parakeet-tdt-110m-en-int8', 'paraformer-zh-2024-03-09']));
      expect(defaultScan.containsKey('silero-vad-v5'), isFalse);

      // A bundle checksum mismatch leaves no corrupt files.
      const spec = OfflineModelCatalog.parakeetTdt110mEnInt8;
      final uri = Uri.parse('http://127.0.0.1:${server.port}/parakeet/');
      await expectLater(
        () => mgr.download(spec, overrideUri: uri, expectedSha256: 'deadbeef'),
        throwsA(isA<FormatException>()),
      );
      expect(mgr.resolveZipformerBundle(spec.modelId), isNull);

      // A valid bundle commits atomically and tracks disk bytes.
      final res = await mgr.download(spec, overrideUri: uri, expectedSha256: goodBundleSha);
      expect(res.status.state, OfflinePackInstallState.installed);
      expect(res.sha256Hex, goodBundleSha);
      expect(mgr.resolveZipformerBundle(spec.modelId), isNotNull);
      expect(await mgr.totalDiskBytes(), payload.length * 4);

      await mgr.delete(spec.modelId);
      expect(await mgr.totalDiskBytes(), 0);
    });

    test('Peel resolves five flat files and TinyASR verifies gzip and raw content before activation', () async {
      final dir = await Directory.systemTemp.createTemp('asr-download-');
      addTearDown(() => dir.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final mgr = OfflineModelPackManager(dir);
      final uri = Uri.parse('http://127.0.0.1:${server.port}/models-root/');
      final payload = Uint8List.fromList(utf8.encode('model fixture'));
      final fileDigest = sha256.convert(payload);
      String fingerprint(int count) => sha256.convert([for (var i = 0; i < count; i++) ...fileDigest.bytes]).toString();
      final paths = <String>[];
      List<int> body = payload;
      server.listen((req) async {
        paths.add(req.uri.path);
        req.response.add(body);
        await req.response.close();
      });
      for (final peel in TinyAsrModelCatalog.peelModels) {
        paths.clear();
        await mgr.download(peel, overrideUri: uri, expectedSha256: fingerprint(5));
        final prefix = peel == OfflineModelCatalog.peelListen1_46mbEnInt8 ? '46mb' : '71mb';
        expect(paths, [
          for (final name in ['encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt'])
            '/models-root/$prefix/$name',
          '/models-root/bpe.vocab',
        ]);
        final resolved = mgr.resolveZipformerBundle(peel.modelId)!;
        expect(resolved.modelType, 'peel_transducer');
        expect(resolved.encoder, endsWith('/${peel.modelId}/encoder.int8.onnx'));
        expect(mgr.resolvePeelBpeVocabPath(peel.modelId), endsWith('/${peel.modelId}/bpe.vocab'));
      }

      final pack = TinyAsrModelCatalog.packForLanguage('ja')!;
      body = gzip.encode(payload);
      await expectLater(mgr.download(pack.manifest, overrideUri: uri), throwsFormatException);
      await expectLater(
        mgr.download(pack.manifest, overrideUri: uri, expectedSha256: fingerprint(4)),
        throwsFormatException,
      );
      await mgr.download(pack.manifest, overrideUri: uri, expectedSha256: fingerprint(1));
      expect(paths.last, '/models-root/models/ja.tzf.gz');
      final path = mgr.resolveTinyAsrModelPath(pack.modelId)!;
      expect(File(path).readAsBytesSync(), payload);
      expect(mgr.resolveZipformerBundle(pack.modelId)!.encoder, path);
      expect(mgr.installedBundleFingerprint(pack.modelId), fingerprint(1));

      const lid = OfflineModelCatalog.tinylidV10;
      await mgr.download(lid, overrideUri: uri, expectedSha256: fingerprint(1));
      expect(mgr.resolveTinyLidModelPath(), endsWith('/tinylid.bin'));
      await mgr.delete(lid.modelId);
      body = gzip.encode(Uint8List(64 * 1024 * 1024 + 1));
      await expectLater(
        mgr.download(lid, overrideUri: uri, expectedSha256: fingerprint(1)),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', '压缩包解压超出安全上限')),
      );
      expect(mgr.resolveTinyLidModelPath(), isNull);
      expect(Directory('${dir.path}/${lid.modelId}.staging').existsSync(), isFalse);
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

    test('HlsSegmentFeed enforces byte/duration caps & HlsAudioSubscriber recovers on 1000->1 reset both live and across stopCapture->open (B03, B12)', () async {
      final feed = HlsSegmentFeed(maxRetainedSegments: 8, maxRetainedBytes: 100, maxRetainedDurationUs: 10 * 1000000);
      // Single segment exceeding maxRetainedBytes is rejected BEFORE breaching memory cap.
      expect(
        feed.publish(
          HlsSegmentRecord(sequence: 9, bytes: Uint8List(150), mediaStartUs: const MediaTimeUs(0), durationUs: 2000000),
        ),
        isFalse,
      );
      // Single segment exceeding maxRetainedDurationUs is ALSO rejected upfront (B12).
      expect(
        feed.publish(
          HlsSegmentRecord(
            sequence: 10,
            bytes: Uint8List(32),
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 15 * 1000000,
          ),
        ),
        isFalse,
      );
      expect(feed.retainedBytes, 0);
      expect(feed.rejectedOversizedCount, 2);

      final adts = _buildAdtsFrame();
      final sub = HlsAudioSubscriber(feed, evictConsumedSegments: true);
      final frames = <TimedAudioFrame>[];
      var streamSub = sub.open(const AudioRequest(epoch: TranslationEpoch())).listen((ev) {
        if (ev is AudioFrameEvent) frames.add(ev.frame);
      });
      addTearDown(() async {
        await streamSub.cancel();
        await sub.close();
        await feed.close();
      });

      // Publish sequence 1000 -> subscriber advances cursor to 1001.
      expect(
        feed.publish(
          HlsSegmentRecord(sequence: 1000, bytes: adts, mediaStartUs: const MediaTimeUs(0), durationUs: 2000000),
        ),
        isTrue,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(frames, hasLength(1));
      expect(sub.nextSequence, 1001);

      // Live lease renewal resets HLS media sequence from 1000 -> 1.
      final genBefore = feed.resetGeneration;
      expect(
        feed.publish(
          HlsSegmentRecord(
            sequence: 1,
            bytes: adts,
            mediaStartUs: const MediaTimeUs(2000000),
            durationUs: 2000000,
            discontinuity: true,
          ),
        ),
        isTrue,
      );
      expect(feed.resetGeneration, greaterThan(genBefore));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Subscriber must IMMEDIATELY resync cursor and emit the post-reset audio frame with discontinuity=true!
      expect(frames, hasLength(2));
      expect(frames.last.discontinuity, isTrue);
      expect(sub.nextSequence, 2);

      // B03: stopCapture -> Feed publishes 500 then rewinds to 1 while stopped -> open with SAME epoch must NOT stall!
      expect(
        feed.publish(
          HlsSegmentRecord(sequence: 500, bytes: adts, mediaStartUs: const MediaTimeUs(4000000), durationUs: 2000000),
        ),
        isTrue,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sub.nextSequence, 501);

      await streamSub.cancel();
      sub.stopCapture();

      // Feed rewinds 500 -> 1 while subscriber is stopped.
      expect(
        feed.publish(
          HlsSegmentRecord(sequence: 1, bytes: adts, mediaStartUs: const MediaTimeUs(6000000), durationUs: 2000000),
        ),
        isTrue,
      );

      // Re-open with the EXACT SAME epoch: must detect resetGeneration drift and emit sequence 1 with discontinuity!
      streamSub = sub.open(const AudioRequest(epoch: TranslationEpoch())).listen((ev) {
        if (ev is AudioFrameEvent) frames.add(ev.frame);
      });
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(frames, hasLength(4));
      expect(frames.last.discontinuity, isTrue);
      expect(sub.nextSequence, 2);
    });

    test(
      'FlvAudioTagTap enforces pre-ASC gate, rejects truncated AOT 5, and preserves valid 4-byte HE-AAC ASC (B07, B09)',
      () async {
        final tap = FlvAudioTagTap();
        final frames = <TimedAudioFrame>[];
        final gaps = <AudioGap>[];
        final sub = tap.open(const AudioRequest(epoch: TranslationEpoch())).listen((ev) {
          if (ev is AudioFrameEvent) frames.add(ev.frame);
          if (ev is AudioGap) gaps.add(ev);
        });
        addTearDown(() async {
          await sub.cancel();
          await tap.close();
        });

        // Raw AAC frames arriving BEFORE AudioSpecificConfig must be dropped cleanly and surface missing_aac_config gap after threshold.
        for (var i = 0; i < 10; i++) {
          expect(
            tap.offerAudioTag(FlvAudioTag(timestampMs: i * 20, payload: Uint8List.fromList([0xAF, 0x01, 0xDE, 0xAD]))),
            isFalse,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(tap.droppedPreAscFrames, 10);
        expect(frames, isEmpty);
        expect(gaps.any((g) => g.reason == 'missing_aac_config'), isTrue);

        // Truncated 2-byte explicit AOT 5 ASC (missing extensionSamplingFrequencyIndex & base AOT) must be REJECTED!
        expect(
          tap.offerAudioTag(FlvAudioTag(timestampMs: 220, payload: Uint8List.fromList([0xAF, 0x00, 0x2B, 0x08]))),
          isFalse,
        );
        expect(tap.hasValidAacConfig, isFalse);

        // Valid 4-byte explicit HE-AAC (AOT=5), base 24000 Hz (idx 6), mono (1), ext 48000 Hz (idx 3), base AOT=2 (AAC-LC):
        // 00101 0110 0001 0011 00010 00 + 00000000 -> 0x2B, 0x09, 0x88, 0x00
        final heAsc = Uint8List.fromList([0x2B, 0x09, 0x88, 0x00]);
        tap
          ..offerAudioTag(FlvAudioTag(timestampMs: 240, payload: Uint8List.fromList([0xAF, 0x00, ...heAsc])))
          ..offerAudioTag(FlvAudioTag(timestampMs: 261, payload: Uint8List.fromList([0xAF, 0x01, 0x11, 0x22, 0x33])));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(tap.hasValidAacConfig, isTrue);
        expect(tap.aacAudioObjectType, 5);
        expect(tap.sampleRate, 24000);
        expect(tap.channels, 1);
        expect(frames, hasLength(1));
        expect(frames.first.isRawAac, isTrue);
        expect(frames.first.audioObjectType, 5);
        expect(frames.first.audioSpecificConfig, heAsc);
      },
    );

    test('Default preferences with zero subtitle/ASR input report unavailable, NEVER active (P0-02)', () async {
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline),
        deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
      );
      addTearDown(ctrl.dispose);

      // Default prefs have translateSuperChat == true and translateVisibleChat == false.
      expect(ctrl.preferences.translateSuperChat, isTrue);
      expect(ctrl.preferences.translateVisibleChat, isFalse);

      await ctrl.enterRoom(roomKey: 'twitch:shroud');
      expect(ctrl.snapshot.state, TranslationRuntimeState.unavailable);
      expect(ctrl.snapshot.reason, TranslationStateReason.modelLoadFailed);
    });

    test('Same-language Chinese passthrough is success (0 errors) and missing pack maps to modelLoadFailed (NEW-P0-03, P0-08)', () async {
      final tx = _FakeSameLangAndMissingTranslator();
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline),
        deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
      );
      addTearDown(ctrl.dispose);

      await ctrl.configureEndpoints(textTranslator: tx);
      await ctrl.enterRoom(roomKey: 'bilibili:100');

      // Feed 5 consecutive same-language Chinese subtitle cues -> must NEVER trigger networkError!
      final subSource = _FakeSubtitleSource();
      await ctrl.configureEndpoints(textTranslator: tx, subtitleSource: subSource);
      for (var i = 0; i < 5; i++) {
        subSource.emitCue('你好世界第$i句', i * 1000000);
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      expect(ctrl.snapshot.state, isNot(TranslationRuntimeState.failed));
      expect(ctrl.snapshot.reason, isNot(TranslationStateReason.networkError));

      // Missing offline language pack must surface modelLoadFailed, NOT networkError.
      tx.modeToReturn = 'missing';
      subSource.emitCue('こんにちは世界', 6000000);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ctrl.snapshot.state, TranslationRuntimeState.failed);
      expect(ctrl.snapshot.reason, TranslationStateReason.modelLoadFailed);
    });

    test(
      'MessageBatcher auto-retries regular & SuperChat permits and auto-expires TTL without manual flush (B20)',
      () async {
        var now = DateTime(2026, 12, 27, 12);
        final store = MessageTranslationStore();
        final tx = _FakeSameLangAndMissingTranslator(modeToReturn: 'translate');
        final batcher = MessageBatcher(
          store: store,
          batchWindow: Duration.zero,
          maxPendingWait: const Duration(milliseconds: 80),
          clock: () => now,
        );
        addTearDown(() async {
          batcher.dispose();
          await store.dispose();
        });

        var allowPermit = false;
        final budget = OfflineExecutionBudget();
        const auth = TranslationAuthorization(
          effectiveCaption: false,
          effectiveSpeech: false,
          effectiveSuperChat: true,
          effectiveVisibleChat: true,
        );

        // 1. Regular chat message denied offline permit -> stays pending, then auto-retries WITHOUT manual flush()!
        await batcher.enqueue(
          message: const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'hello world'),
          presentationId: 'p1',
          roomKey: 'r1',
          epoch: const TranslationEpoch(),
          authorization: auth,
          translator: tx,
          targetLanguage: 'zh-CN',
          acquireOfflinePermit: () => allowPermit ? budget.acquirePermit('chat') : null,
          releaseOfflinePermit: (p) => p.release(),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(batcher.pendingCount, 1);

        allowPermit = true;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(store.lookup('r1', 'p1')?.translatedText, '译:hello world');

        // 2. SuperChat denied offline permit -> auto-retries WITHOUT manual flush()!
        allowPermit = false;
        await batcher.enqueue(
          message: const TranslatableChatMessage(kind: TranslatableChatKind.superChat, plainText: 'super chat hi'),
          presentationId: 'sc1',
          roomKey: 'r1',
          epoch: const TranslationEpoch(),
          authorization: auth,
          translator: tx,
          targetLanguage: 'zh-CN',
          acquireOfflinePermit: () => allowPermit ? budget.acquirePermit('sc') : null,
          releaseOfflinePermit: (p) => p.release(),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(batcher.pendingCount, 1);

        allowPermit = true;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(store.lookup('r1', 'sc1')?.translatedText, '译:super chat hi');

        // 3. Stale waiting item beyond maxPendingWait expires AUTOMATICALLY without any new message or flush()!
        allowPermit = false;
        await batcher.enqueue(
          message: const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'expired msg'),
          presentationId: 'p2',
          roomKey: 'r1',
          epoch: const TranslationEpoch(),
          authorization: auth,
          translator: tx,
          targetLanguage: 'zh-CN',
          acquireOfflinePermit: () => null,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        now = now.add(const Duration(milliseconds: 120));
        await Future<void>.delayed(const Duration(milliseconds: 160));
        expect(batcher.pendingCount, 0);
        expect(batcher.droppedPendingCount, greaterThanOrEqualTo(1));
      },
    );

    test('Windowed RTF ignores zero-work chunks and sustains overload detection accurately (NEW-P1-05)', () async {
      var monoUs = 1000000;
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline),
        deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
        monotonicClockUs: () => monoUs,
      );
      addTearDown(ctrl.dispose);

      // Sustain RTF = 1.5 across > 30s (`OfflineGuardrailSpec.rtfSustainWindow`), interleaved with zero-work chunks.
      await ctrl.reportOfflineTelemetry(inferenceDurationUs: 150000, audioDurationUs: 100000);
      monoUs += 15 * 1000000;
      await ctrl.reportOfflineTelemetry(inferenceDurationUs: 0, audioDurationUs: 0);
      monoUs += 16 * 1000000;
      await ctrl.reportOfflineTelemetry(inferenceDurationUs: 150000, audioDurationUs: 100000);

      expect(ctrl.snapshot.previewDisabledByGuardrail, isTrue);
      expect(ctrl.snapshot.currentRtf, closeTo(1.5, 0.05));
    });

    test('Hy-MT defaults, retirement and desktop hardware requirements stay separate', () {
      const current = OfflineModelCatalog.hyMt3_18bQ4Km;
      expect(OfflineModelCatalog.runnableTextModels, [current]);
      expect(OfflineModelCatalog.pureLiveAiModels.first, current);
      expect(OfflineModelPackManager.retiredLegacyModelIds, containsAll(HyMtModelCatalog.retiredModelIds));
      expect(current.downloadBytes, 1348432160);
      final china = OfflineModelPackManager(Directory.systemTemp);
      final global = OfflineModelPackManager(Directory.systemTemp, useChinaMirror: false);
      const file = 'Hy-MT3-1.8B-Q4_K_M.gguf';
      final chinaUrl = 'https://www.modelscope.cn/models/${current.source}/resolve/master/$file';
      const globalUrl = 'https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF/resolve/main/$file';
      expect(china.downloadUriFor(current).toString(), chinaUrl);
      expect(global.downloadUriFor(current).toString(), globalUrl);
      expect(current.toJson(), isNot(contains('minimumVramBytes')));
      const dense = OfflineModelCatalog.hyMt3_7bQ4Km;
      const moe = OfflineModelCatalog.hyMt3_30bA3bQ4Km;
      const gib = 1024 * 1024 * 1024;
      expect(OfflineModelCatalog.desktopCompanionTextModels, [dense, moe]);
      expect((dense.minimumRamBytes, dense.minimumVramBytes), (16 * gib, 6 * gib));
      expect((moe.minimumRamBytes, moe.minimumVramBytes), (32 * gib, 22 * gib));
      for (final spec in OfflineModelCatalog.desktopCompanionTextModels) {
        expect(spec.toJson()['minimumVramBytes'], spec.minimumVramBytes);
        expect(OfflineModelPackManager.bundleChecksums(spec.modelId), isEmpty);
      }
    });

    test('MT capabilities are independent across all eight clients', () {
      for (final client in OfflineClientFormFactor.values) {
        final expected = switch (client) {
          OfflineClientFormFactor.androidPhone || OfflineClientFormFactor.androidTablet => (true, true, false),
          OfflineClientFormFactor.androidTv => (true, false, false),
          OfflineClientFormFactor.iosPhone || OfflineClientFormFactor.ipad => (false, false, true),
          OfflineClientFormFactor.macos => (false, true, true),
          OfflineClientFormFactor.windows || OfflineClientFormFactor.linux => (false, true, false),
        };
        final actual = (client.supportsMlKit, client.supportsEmbeddedGguf, client.supportsAppleNativeMt);
        expect(actual, expected, reason: client.name);
        expect(client.supportsAndroidNativeMt, client.supportsMlKit);
      }
    });

    test('runnable ASR, MT and punctuation sources have pinned digests and a matching bundle SHA-256', () {
      final digest = matches(RegExp(r'^[a-f0-9]{64}$'));
      const punct = OfflineModelCatalog.punctCtTransformerZhEnInt8;
      for (final spec in OfflineModelCatalog.allRunnableModels) {
        if (OfflineModelCatalog.runnableTextModels.contains(spec)) {
          expect(spec.kind, OfflineModelKind.textTranslation);
          expect(spec.source, startsWith('Tencent-Hunyuan/'));
        } else if (TinyAsrModelCatalog.gzipSpecsById.containsKey(spec.modelId)) {
          expect(spec.source, 'TelegramMessenger/TinyASR');
        } else if (TinyAsrModelCatalog.peelModels.contains(spec)) {
          expect(spec.source, 'BananaPeelLabs/peel-listen-1');
        } else {
          expect(spec.kind, spec == punct ? OfflineModelKind.punctuation : OfflineModelKind.streamingAsr);
          expect(spec.source, contains('sherpa-onnx-'));
        }
        final hashes = OfflineModelPackManager.bundleChecksums(spec.modelId);
        final expectedCount = switch (spec) {
          punct || OfflineModelCatalog.hyMt3_18bQ4Km => 1,
          _ when TinyAsrModelCatalog.gzipSpecsById.containsKey(spec.modelId) => 1,
          _ when TinyAsrModelCatalog.peelModels.contains(spec) => 5,
          OfflineModelCatalog.senseVoiceSmallInt8 ||
          OfflineModelCatalog.paraformerZhGeneralInt8 ||
          OfflineModelCatalog.dolphinSmallCtcInt8 => 2,
          _ => 4,
        };
        expect(hashes, hasLength(expectedCount), reason: spec.modelId);
        expect(hashes, everyElement(digest));
        expect(spec.sha256, digest);
        final bytes = [
          for (final hash in hashes)
            for (var i = 0; i < hash.length; i += 2) int.parse(hash.substring(i, i + 2), radix: 16),
        ];
        expect(spec.sha256, sha256.convert(bytes).toString(), reason: spec.modelId);
      }
    });

    test('retired model cleanup preserves active bundles, Silero ONNX and top-level links', () async {
      final root = await Directory.systemTemp.createTemp('retired-models-');
      addTearDown(() => root.delete(recursive: true));
      final manager = OfflineModelPackManager(root);
      const old = 'paraformer-zh-int8-2025-10-07';
      const zip = 'streaming-zipformer-en-20m';
      const retired = [
        'hy-mt1.5-1.8b-q4km/model.gguf',
        'hy-mt1.5-7b-q4km/model.gguf',
        '$old/model',
        '$zip/encoder',
        '$old.staging/part',
        '$zip.previous/data',
        '$zip.bin',
        '$old.bin.part',
        'silero-vad-v5.bin',
        'silero-vad-v5.bin.part',
      ];
      final kept = [
        for (final model in OfflineModelCatalog.allRunnableModels) '${model.modelId}/.ready',
        'silero_vad_v5.onnx',
        '$old.backup',
      ];
      for (final name in [...retired, ...kept]) {
        final file = File('${root.path}/$name');
        file.parent.createSync(recursive: true);
        file.writeAsStringSync('abc');
      }
      final active = File('${root.path}/${kept.first}').parent.path;
      final link = Link('${root.path}/streaming-zipformer-int8')..createSync(active);
      Link('${root.path}/$old/nested').createSync(active);

      expect(await manager.scanRetiredLegacyBytes(), retired.length * 3);
      expect(await manager.clearRetiredLegacyModels(), retired.length * 3);
      expect(await manager.scanRetiredLegacyBytes(), 0);
      expect(Directory('${root.path}/$old').existsSync(), isFalse);
      expect(File('${root.path}/silero-vad-v5.bin').existsSync(), isFalse);
      expect(link.existsSync(), isTrue);
      for (final name in kept) {
        expect(File('${root.path}/$name').existsSync(), isTrue, reason: name);
      }
    });

    test('ASR and punctuation packs resolve only complete committed files and their own model type', () async {
      final root = await Directory.systemTemp.createTemp('asr-bundles-');
      addTearDown(() => root.delete(recursive: true));
      final manager = OfflineModelPackManager(root, useChinaMirror: false);
      const layouts = <String, (List<String> files, String modelType)>{
        'parakeet-tdt-110m-en-int8': (
          ['encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt'],
          'nemo_transducer',
        ),
        'x-asr-480ms-zh-en-punct-int8': (
          ['encoder.int8.onnx', 'decoder.onnx', 'joiner.int8.onnx', 'tokens.txt'],
          'zipformer2',
        ),
        'paraformer-zh-2024-03-09': (['model.int8.onnx', 'tokens.txt'], 'paraformer'),
        'sensevoice-small-int8-2025': (['model.int8.onnx', 'tokens.txt'], 'sense_voice'),
        'nemotron-streaming-en-0.6b-int8': (
          ['encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt'],
          'online_nemo_transducer',
        ),
        'dolphin-small-ctc-int8-2025': (['model.int8.onnx', 'tokens.txt'], 'dolphin'),
        'parakeet-tdt-0.6b-v3-int8': (
          ['encoder.int8.onnx', 'decoder.int8.onnx', 'joiner.int8.onnx', 'tokens.txt'],
          'nemo_transducer',
        ),
      };
      final models = OfflineModelCatalog.runnableAsrModels.where((m) => layouts.containsKey(m.modelId));
      expect(models.map((m) => m.modelId), layouts.keys);
      for (final spec in models) {
        final (files, modelType) = layouts[spec.modelId]!;
        final dir = await Directory('${root.path}/${spec.modelId}').create();
        expect(manager.downloadUriFor(spec).path, '/${spec.source}/resolve/main/${files.first}');
        for (final file in files) {
          await File('${dir.path}/$file').writeAsString('x');
        }
        expect(manager.resolveZipformerBundle(spec.modelId), isNull);
        await File('${dir.path}/.ready').writeAsString('fixture');
        String path(int i) => '${dir.absolute.path}/${files[i]}';
        expect(manager.resolveZipformerBundle(spec.modelId), (
          encoder: path(0),
          decoder: files.length == 2 ? '' : path(1),
          joiner: files.length == 2 ? '' : path(2),
          tokens: path(files.length - 1),
          modelType: modelType,
        ));
        expect((await manager.scanAll())[spec.modelId]!.downloadedBytes, files.length);
        await File('${dir.path}/${files[1]}').writeAsString('');
        expect(manager.resolveZipformerBundle(spec.modelId), isNull);
      }

      final id = OfflineModelCatalog.punctCtTransformerZhEnInt8.modelId;
      final dir = await Directory('${root.path}/$id').create();
      final model = await File('${dir.path}/model.int8.onnx').writeAsString('x');
      expect(manager.resolvePunctuationModelPath(id), isNull);
      await File('${dir.path}/.ready').writeAsString('fixture');
      expect(manager.resolvePunctuationModelPath(id), model.absolute.path);
    });

    test('OfflineModelCatalog curates mobile and desktop ASR models and RAM tier mapping', () {
      final shared = [
        'x-asr-480ms-zh-en-punct-int8',
        'paraformer-zh-2024-03-09',
        'sensevoice-small-int8-2025',
        'nemotron-streaming-en-0.6b-int8',
        'dolphin-small-ctc-int8-2025',
        ...TinyAsrModelCatalog.peelModels.map((m) => m.modelId),
        ...TinyAsrModelCatalog.tinyAsrPacks.map((p) => p.modelId),
      ];
      expect(OfflineModelCatalog.curatedMobileAsrModels.map((m) => m.modelId), [
        'parakeet-tdt-110m-en-int8',
        ...shared,
      ]);
      expect(OfflineModelCatalog.curatedDesktopAsrModels.map((m) => m.modelId), [
        'parakeet-tdt-0.6b-v3-int8',
        ...shared,
      ]);
      expect(OfflineModelCatalog.xAsr480msZhEnPunctInt8.downloadBytes, 169227953);
      expect(OfflineModelCatalog.senseVoiceSmallInt8.downloadBytes, 239549735);
      expect(OfflineModelCatalog.parakeetTdt06bV3Int8.downloadBytes, 671607391);
      expect(OfflineModelCatalog.nemotronStreamingEn06bInt8.downloadBytes, 661919397);
      expect(OfflineModelCatalog.parakeetTdt110mEnInt8.downloadBytes, 136490421);

      const gib = 1024 * 1024 * 1024;
      expect(OfflinePerformanceTier.recommendForRamBytes(4 * gib), OfflinePerformanceTier.lowEnd);
      expect(OfflinePerformanceTier.recommendForRamBytes(6 * gib), OfflinePerformanceTier.lowEnd);
      expect(OfflinePerformanceTier.recommendForRamBytes(8 * gib), OfflinePerformanceTier.midRange);
      expect(OfflinePerformanceTier.recommendForRamBytes(12 * gib), OfflinePerformanceTier.flagship);
      expect(OfflinePerformanceTier.recommendForRamBytes(16 * gib), OfflinePerformanceTier.flagship);

      // All 8 client form factors (Android Phone/Tablet/TV, iPhone, iPad, macOS, Windows, Linux) expose 3 tailored tiers.
      expect(OfflineClientFormFactor.values, hasLength(8));
      for (final client in OfflineClientFormFactor.values) {
        expect(client.tiers, hasLength(3), reason: client.name);
        expect(client.tiers.map((t) => t.tier).toList(), OfflinePerformanceTier.values, reason: client.name);
      }
      expect(OfflineClientFormFactor.androidTv.recommendTier(totalRamBytes: 4 * gib), OfflinePerformanceTier.lowEnd);
      expect(OfflineClientFormFactor.macos.recommendTier(totalRamBytes: 16 * gib), OfflinePerformanceTier.midRange);
      expect(
        OfflineClientFormFactor.linux.recommendTier(totalRamBytes: 32 * gib, cpuCores: 16, hasDiscreteGpu: true),
        OfflinePerformanceTier.flagship,
      );

      // Glossary resolver preserves `:Kappa:` tokens & coexisting case-sensitive/insensitive rules.
      final resolved = GlossaryResolver.resolveEntries(
        entries: const [
          GlossaryEntry(
            id: 'k1',
            sourceTerm: ':Kappa:',
            targetTerm: '滑稽',
            sourceLanguage: 'auto',
            targetLanguage: 'zh-CN',
            matchMode: GlossaryMatchMode.contains,
          ),
          GlossaryEntry(
            id: 'a1',
            sourceTerm: 'apple',
            targetTerm: '苹果(小写)',
            sourceLanguage: 'en',
            targetLanguage: 'zh-CN',
            caseSensitive: true,
          ),
          GlossaryEntry(
            id: 'a2',
            sourceTerm: 'Apple',
            targetTerm: '苹果公司',
            sourceLanguage: 'en',
            targetLanguage: 'zh-CN',
          ),
        ],
        sourceLanguage: 'en',
        targetLanguage: 'zh-CN',
      );
      expect(resolved.map((e) => e.id), containsAll(['k1', 'a1', 'a2']));
    });

    test('MpegTsAudioDemuxer reassembles cross-segment split raw ADTS frames including 1-byte carry (B13)', () {
      const demuxer = MpegTsAudioDemuxer();
      final state = MpegTsDemuxState();
      final frame1 = _buildAdtsFrame(payloadBytes: 20);
      final frame2 = _buildAdtsFrame(payloadBytes: 24);
      final combined = Uint8List.fromList([...frame1, ...frame2]);
      // Split right after the first byte (0xFF) of frame2 across segment boundary!
      final splitAt = frame1.length + 1;
      final seg1 = combined.sublist(0, splitAt);
      final seg2 = combined.sublist(splitAt);

      final r1 = demuxer.demuxStateful(seg1, state: state);
      expect(r1.supported, isTrue);
      expect(r1.units, hasLength(1));
      expect(state.adtsRemainder, hasLength(1));

      final r2 = demuxer.demuxStateful(seg2, state: state);
      expect(r2.supported, isTrue);
      expect(r2.units, hasLength(1));
      expect(r2.units.first.data, frame2);
      expect(state.adtsRemainder, isEmpty);
    });

    test('Repeated unsupported HLS fMP4 audio gaps transition runtime to unavailable/noAudioSource (B07)', () async {
      final feed = HlsSegmentFeed();
      final audioSub = HlsAudioSubscriber(feed, evictConsumedSegments: true);
      final speech = _FakeAacSpeechProvider();
      final tx = _FakeSameLangAndMissingTranslator(modeToReturn: 'translate');
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline),
        deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
      );
      addTearDown(() async {
        await ctrl.dispose();
        await audioSub.close();
        await feed.close();
      });

      await ctrl.configureEndpoints(textTranslator: tx, speechProvider: speech, audioSource: audioSub);
      await ctrl.enterRoom(roomKey: 'twitch:fmp4');
      await Future<void>.delayed(const Duration(milliseconds: 25));

      final fmp4 = Uint8List.fromList([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D]);
      for (var seq = 1; seq <= 3; seq++) {
        feed.publish(
          HlsSegmentRecord(sequence: seq, bytes: fmp4, mediaStartUs: MediaTimeUs(seq * 2000000), durationUs: 2000000),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(ctrl.snapshot.state, TranslationRuntimeState.unavailable);
      expect(ctrl.snapshot.reason, TranslationStateReason.noAudioSource);
    });
  });
}

final class _FakeAacSpeechProvider implements SpeechProvider {
  @override
  String get id => 'fake_aac_asr';

  @override
  String get displayName => 'Fake AAC ASR';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  SpeechCapabilities get capabilities => const SpeechCapabilities(
    modes: {SpeechMode.streamingAsr},
    acceptedFormats: [AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2)],
  );

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 1);

  @override
  Future<SpeechSession> open(SpeechRequest request) async => _NoopSpeechSession();
}

final class _NoopSpeechSession implements SpeechSession {
  final _events = StreamController<SpeechEvent>.broadcast();

  @override
  Stream<SpeechEvent> get events => _events.stream;

  @override
  Future<void> send(TimedAudioFrame frame) async {}

  @override
  Future<void> finishInput() async {}

  @override
  Future<void> cancel() async {
    if (!_events.isClosed) await _events.close();
  }
}

final class _FakeSubtitleSource implements SubtitleTrackSource {
  final _tracks = StreamController<List<SubtitleTrackInfo>>.broadcast();
  final _cues = StreamController<SubtitleCueEvent>.broadcast();
  TranslationEpoch _epoch = const TranslationEpoch();

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks => _tracks.stream;

  @override
  Stream<SubtitleCueEvent> get subtitleCues => _cues.stream;

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async => const [
    SubtitleTrackInfo(id: 'sub1', language: 'auto', isSelected: true),
  ];

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async => true;

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async => true;

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) => _epoch = epoch;

  void emitCue(String text, int startUs) {
    _cues.add(
      SubtitleCueEvent(
        epoch: _epoch,
        trackId: 'sub1',
        text: text,
        startUs: MediaTimeUs(startUs),
        endUs: MediaTimeUs(startUs + 1500000),
      ),
    );
  }
}
