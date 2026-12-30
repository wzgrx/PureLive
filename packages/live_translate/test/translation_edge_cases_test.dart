import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  group('Granular Contract & Time-Domain Invariants', () {
    test('TranslationEpoch nextSession resets downstream generations', () {
      const e = TranslationEpoch(sessionGeneration: 1, sourceGeneration: 2, seekEpoch: 3, audioTrackEpoch: 4);
      final next = e.nextSession();
      expect(next.sessionGeneration, 2);
      expect(next.sourceGeneration, 0);
      expect(next.seekEpoch, 0);
      expect(next.audioTrackEpoch, 0);
    });

    test('TranslationEpoch nextSource resets seek and audio track epochs', () {
      const e = TranslationEpoch(sessionGeneration: 2, sourceGeneration: 1, seekEpoch: 5, audioTrackEpoch: 3);
      final next = e.nextSource();
      expect(next.sessionGeneration, 2);
      expect(next.sourceGeneration, 2);
      expect(next.seekEpoch, 0);
      expect(next.audioTrackEpoch, 0);
    });

    test('TranslationEpoch nextSeek keeps session and source generations', () {
      const e = TranslationEpoch(sessionGeneration: 3, sourceGeneration: 4, seekEpoch: 1);
      final next = e.nextSeek();
      expect(next.sessionGeneration, 3);
      expect(next.sourceGeneration, 4);
      expect(next.seekEpoch, 2);
    });

    test('TranslationEpoch nextAudioTrack increments audioTrackEpoch only', () {
      const e = TranslationEpoch(sessionGeneration: 1, audioTrackEpoch: 2);
      expect(e.nextAudioTrack().audioTrackEpoch, 3);
    });

    test('TranslationEpoch nextProvider increments providerEpoch only', () {
      const e = TranslationEpoch(providerEpoch: 4);
      expect(e.nextProvider().providerEpoch, 5);
    });

    test('CaptionAnchor clamps NaN, infinite, and out-of-range coordinates', () {
      expect(const CaptionAnchor(anchorX: -2, anchorY: 5).clamped(), const CaptionAnchor(anchorX: 0));
      expect(const CaptionAnchor(anchorX: double.nan, anchorY: double.infinity).clamped(), const CaptionAnchor());
      expect(CaptionAnchor.fromJson({'x': 'bad', 'y': 0.5}), isNull);
    });

    test('GlossaryEntry rejects invalid scope or missing terms on fromJson', () {
      expect(GlossaryEntry.fromJson({'id': '1', 'sourceTerm': '', 'targetTerm': 'x'}), isNull);
      expect(GlossaryEntry.fromJson({'id': '1', 'sourceTerm': 'a', 'targetTerm': ''}), isNull);
      final ok = GlossaryEntry.fromJson({
        'id': 'g9',
        'sourceTerm': 'GG',
        'targetTerm': '打得好',
        'sourceLanguage': 'en',
        'targetLanguage': 'zh-CN',
        'scope': 'streamer',
        'streamerKey': 's1',
      });
      expect(ok?.scope, GlossaryScope.streamer);
      expect(ok?.streamerKey, 's1');
    });

    test('TranslationSyncIsolation rejects all 5 blocked category key variants', () {
      final dirty = <String, Object?>{
        'translationApiKey': 'sk-1',
        'translationCustomEndpoint': 'https://a.test',
        'translationCompanionTlsFingerprint': 'sha256:abc',
        'translationOfflineModelPath': '/data/m.onnx',
        'translationAsrCache': '/tmp/cache',
        'translationTargetLanguage': 'zh-CN',
      };
      final out = TranslationSyncIsolation.sanitizeForExport(dirty, includeSensitiveBackup: true);
      expect(out, {'translationTargetLanguage': 'zh-CN'});
    });

    test('TranslationSyncIsolation redacts nested Bearer and Basic auth URLs', () {
      final clean = TranslationSyncIsolation.redactDiagnostic('GET https://user:secret@192.168.1.9/v1 Bearer eyJ123');
      expect(clean, isNot(contains('secret')));
      expect(clean, isNot(contains('eyJ123')));
    });

    test('AudioFormat bytesPerSecond matches 16kHz and 24kHz mono PCM16', () {
      expect(AudioFormat.pcm16kMono.bytesPerSecond, 32000);
      expect(AudioFormat.pcm24kMono.bytesPerSecond, 48000);
    });

    test('OfflineModelCatalog exposes exact 6 models and VAD role', () {
      expect(OfflineModelCatalog.pureLiveAiModels.length, 6);
      expect(OfflineModelCatalog.sileroVad.kind, OfflineModelKind.vad);
      expect(OfflineModelCatalog.pureLiveAiModels.any((m) => m.modelId == 'unknown-model'), isFalse);
    });

    test('TranslationBudgetGuard tracks reservations, settlement, and circuit-break threshold', () {
      final guard = TranslationBudgetGuard();
      expect(guard.tryReserve(sessionBudgetCents: 10, dailyBudgetCents: 0, estimatedCents: 6), isTrue);
      expect(guard.tryReserve(sessionBudgetCents: 10, dailyBudgetCents: 0, estimatedCents: 5), isFalse);
      guard.settleUsage(costCents: 4, isServerConfirmed: true, reservedCents: 6);
      expect(guard.sessionCostCents, closeTo(4.0, 0.001));
      expect(guard.tryReserve(sessionBudgetCents: 10, dailyBudgetCents: 0, estimatedCents: 5), isTrue);
      guard.resetSession();
      expect(guard.sessionCostCents, 0);
    });

    test('TranslationBudgetGuard unlimited cap (0) always permits requests', () {
      final guard = TranslationBudgetGuard();
      expect(guard.isWithinBudget(sessionBudgetCents: 0, dailyBudgetCents: 0, upcomingEstimatedCents: 10000), isTrue);
      expect(guard.tryReserve(sessionBudgetCents: 0, dailyBudgetCents: 0, estimatedCents: 10000), isTrue);
    });
  });

  group('Granular Provider, Engine & Audio Coverage', () {
    test('OpenAiProviderPreset exposes DeepSeek, Qwen, OpenAI, Gemini, llama-server, Ollama', () {
      expect(OpenAiProviderPreset.values.length, greaterThanOrEqualTo(6));
      expect(OpenAiProviderPreset.deepseek.defaultModel, 'deepseek-flash');
      expect(OpenAiProviderPreset.qwen.defaultModel, isNotEmpty);
      expect(OpenAiProviderPreset.llamaServer.requiresApiKey, isFalse);
      expect(OpenAiProviderPreset.ollama.requiresApiKey, isFalse);
    });

    test('joinApiPath preserves subpath prefixes without duplicating slashes', () {
      expect(
        joinApiPath(Uri.parse('https://example.com/compatible-mode/v1/'), '/chat/completions').toString(),
        'https://example.com/compatible-mode/v1/chat/completions',
      );
      expect(
        joinApiPath(Uri.parse('http://127.0.0.1:8080/v1'), 'models').toString(),
        'http://127.0.0.1:8080/v1/models',
      );
    });

    test('encodePcm16LeToWav produces valid 44-byte RIFF/WAVE header', () {
      final wav = encodePcm16LeToWav(Uint8List(320), sampleRate: 16000, channels: 1);
      expect(wav.length, 364);
      final view = ByteData.sublistView(wav);
      expect(view.getUint32(4, Endian.little), 356);
      expect(view.getUint16(22, Endian.little), 1);
      expect(view.getUint32(24, Endian.little), 16000);
      expect(view.getUint32(40, Endian.little), 320);
    });

    test('SubtitleNormalizer separates state across independent track IDs', () {
      final norm = SubtitleNormalizer();
      final a = norm.normalize(const SubtitleCueEvent(trackId: 'tA', text: 'Track A', startUs: MediaTimeUs(1000000)));
      final b = norm.normalize(const SubtitleCueEvent(trackId: 'tB', text: 'Track B', startUs: MediaTimeUs(1000000)));
      expect(a?.utteranceId, isNot(b?.utteranceId));
      expect(a?.fullText, 'Track A');
      expect(b?.fullText, 'Track B');
    });

    test('SubtitleCueEmitterFilter deduplicates identical consecutive cues and resets on empty text', () {
      final filter = SubtitleCueEmitterFilter();
      expect(filter.shouldEmit(trackId: 't1', text: 'Hello', startUs: 1000), isTrue);
      expect(filter.shouldEmit(trackId: 't1', text: 'Hello', startUs: 1000), isFalse);
      expect(filter.shouldEmit(trackId: 't1', text: '   ', startUs: 1000), isFalse);
      expect(filter.shouldEmit(trackId: 't1', text: 'Hello', startUs: 1000), isTrue);
    });

    test('VodSubtitleTrackBridge.parseSrtOrVtt parses WebVTT with HTML tags stripped', () {
      const vtt = 'WEBVTT\n\n00:01.000 --> 00:03.500\n<b>Hello</b> <i>World</i>\n\n';
      final cues = VodSubtitleTrackBridge.parseSrtOrVtt(vtt, trackId: 'vtt1', language: 'en');
      expect(cues.length, 1);
      expect(cues.single.text, 'Hello World');
      expect(cues.single.startUs.us, 1000000);
      expect(cues.single.endUs?.us, 3500000);
    });

    test('AudioSourceResolver falls back to Unavailable for DLNA cast and standalone windows', () {
      final flvTap = FlvAudioTagTap();
      final castRes = const AudioSourceResolver().resolve(AudioSourceContext(isDlnaCast: true, flvTap: flvTap));
      expect(castRes.isAvailable, isFalse);
      expect(castRes.unavailableReason, TranslationStateReason.standaloneOrCastNoAudio);

      final winRes = const AudioSourceResolver().resolve(AudioSourceContext(isStandaloneWindow: true, flvTap: flvTap));
      expect(winRes.isAvailable, isFalse);
    });

    test('AudioSourceResolver prioritizes PlayerPcm over FLV and HLS', () {
      final pcm = FakeAudioSource(kind: AudioSourceKind.playerPcm);
      final flvTap = FlvAudioTagTap();
      final res = const AudioSourceResolver().resolve(
        AudioSourceContext(streamLabel: 'flv', playerPcmSource: pcm, flvTap: flvTap),
      );
      expect(res.kind, AudioSourceKind.playerPcm);
    });

    test('AudioSourceResolver selects localMedia for file:// URIs', () {
      final local = FakeAudioSource(kind: AudioSourceKind.localMedia);
      final res = const AudioSourceResolver().resolve(
        AudioSourceContext(streamUri: Uri.file('/tmp/video.mp4'), localMediaSource: local),
      );
      expect(res.kind, AudioSourceKind.localMedia);
    });

    test('BilingualSrtExporter.formatSrt handles sourceOnly, targetOnly, and bilingual ordering', () {
      const cues = [SrtCue(startUs: 1000000, endUs: 2500000, sourceText: 'Hello', translatedText: '你好')];
      expect(BilingualSrtExporter.formatSrt(cues, SubtitleExportVariant.sourceOnly).content, contains('Hello'));
      expect(BilingualSrtExporter.formatSrt(cues, SubtitleExportVariant.sourceOnly).content, isNot(contains('你好')));
      expect(BilingualSrtExporter.formatSrt(cues, SubtitleExportVariant.targetOnly).content, contains('你好'));
      expect(
        BilingualSrtExporter.formatSrt(cues, SubtitleExportVariant.bilingual, targetOnTop: false).content,
        contains('Hello\n你好'),
      );
    });

    test(
      'BilingualSrtExporter.validateFastMode rejects empty attemptId, missing duration, and missing targetLanguage',
      () {
        const cue = SrtCue(startUs: 1000000, endUs: 2000000, sourceText: 'hi', translatedText: '你好');
        const segs = [RecordingSegmentSlice(segmentIndex: 0, startUs: RecordTimeUs(0), durationUs: 10000000)];
        expect(
          BilingualSrtExporter.validateFastMode(
            timeline: const RecordingTimelineSnapshot(
              recordingId: 'r1',
              attemptId: '',
              version: 1,
              segments: segs,
              finalDurationUs: 10000000,
              sourceLanguage: 'en',
              targetLanguage: 'zh-CN',
            ),
            loggedCues: const [cue],
            expectedRecordingId: 'r1',
            expectedSourceLanguage: 'en',
            expectedTargetLanguage: 'zh-CN',
            requestedVariants: const {SubtitleExportVariant.bilingual},
          ).valid,
          isFalse,
        );
        expect(
          BilingualSrtExporter.validateFastMode(
            timeline: const RecordingTimelineSnapshot(
              recordingId: 'r1',
              attemptId: 'a1',
              version: 1,
              segments: segs,
              sourceLanguage: 'en',
              targetLanguage: 'zh-CN',
            ),
            loggedCues: const [cue],
            expectedRecordingId: 'r1',
            expectedSourceLanguage: 'en',
            expectedTargetLanguage: 'zh-CN',
            requestedVariants: const {SubtitleExportVariant.bilingual},
          ).valid,
          isFalse,
        );
        expect(
          BilingualSrtExporter.validateFastMode(
            timeline: const RecordingTimelineSnapshot(
              recordingId: 'r1',
              attemptId: 'a1',
              version: 1,
              segments: segs,
              finalDurationUs: 10000000,
              sourceLanguage: 'en',
            ),
            loggedCues: const [cue],
            expectedRecordingId: 'r1',
            expectedSourceLanguage: 'en',
            expectedTargetLanguage: 'zh-CN',
            requestedVariants: const {SubtitleExportVariant.bilingual},
          ).valid,
          isFalse,
        );
      },
    );

    test('ZeroBloatLocalVad detects pure digital silence as non-speech', () {
      final vad = ZeroBloatLocalVad();
      final res = vad.processFrame(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 20000,
          format: AudioFormat.pcm16kMono,
          data: Uint8List(640),
        ),
      );
      expect(res.isSpeech, isFalse);
      expect(res.dbfs, lessThan(-70));
    });

    test('SilenceHallucinationGate rejects repeated spam phrases', () {
      final gate = SilenceHallucinationGate();
      const caps = SpeechCapabilities(modes: {SpeechMode.streamingAsr}, acceptedFormats: [AudioFormat.pcm16kMono]);
      gate.evaluateAudio(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 400000,
          format: AudioFormat.pcm16kMono,
          data: makeSpeechPcm16(6400, 9000),
        ),
        capabilities: caps,
      );
      expect(gate.evaluateTranscript(text: '哈哈哈哈哈哈哈哈哈哈', capabilities: caps, compressionRatio: 3.1).accepted, isFalse);
    });

    test('MessageBatcher skips pure punctuation, bare URLs, laughter spam, and same-language CJK/JA/KO', () {
      expect(MessageBatcher.shouldSkipText('...!!!???', targetLanguage: 'zh-CN'), isTrue);
      expect(MessageBatcher.shouldSkipText('https://example.com', targetLanguage: 'zh-CN'), isTrue);
      expect(MessageBatcher.shouldSkipText('wwwwwww', targetLanguage: 'zh-CN'), isTrue);
      expect(MessageBatcher.shouldSkipText('こんにちは、元気ですか？', targetLanguage: 'ja'), isTrue);
      expect(MessageBatcher.shouldSkipText('안녕하세요 반갑습니다', targetLanguage: 'ko'), isTrue);
      expect(MessageBatcher.shouldSkipText('Hello everyone!', targetLanguage: 'zh-CN'), isFalse);
    });

    test('MessageTranslationStore enforces per-room LRU eviction', () async {
      final store = MessageTranslationStore(maxEntriesPerRoom: 2)
        ..put(const MessageTranslation(presentationId: 'p1', roomKey: 'r1', translatedText: '一', targetLanguage: 'zh'))
        ..put(const MessageTranslation(presentationId: 'p2', roomKey: 'r1', translatedText: '二', targetLanguage: 'zh'))
        ..put(const MessageTranslation(presentationId: 'p3', roomKey: 'r1', translatedText: '三', targetLanguage: 'zh'));
      expect(store.lookup('r1', 'p1'), isNull);
      expect(store.lookup('r1', 'p2')?.translatedText, '二');
      expect(store.lookup('r1', 'p3')?.translatedText, '三');
      await store.dispose();
    });

    test('FlvAudioTagTap rejects unsupported MP3 and 8-bit PCM codecs', () async {
      final tap = FlvAudioTagTap();
      final events = <AudioEvent>[];
      final sub = tap.open(const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1))).listen(events.add);
      expect(
        tap.offerAudioTag(FlvAudioTag(timestampMs: 100, payload: Uint8List.fromList([0x2F, 0xFF, 0xFB, 0x90, 0x00]))),
        isFalse,
      );
      expect(
        tap.offerAudioTag(FlvAudioTag(timestampMs: 200, payload: Uint8List.fromList([0x3C, 0x80, 0x81, 0x82, 0x83]))),
        isFalse,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(tap.unsupportedCodecCount, 2);
      expect(events.whereType<AudioFrameEvent>(), isEmpty);
      await sub.cancel();
      await tap.close();
    });

    test('FlvAudioTagTap advertises and emits PCM16 when pcmDecoder is configured', () async {
      final tap = FlvAudioTagTap(pcmDecoder: (_, _, _) => Uint8List(640));
      expect(tap.capabilities.supportsFormat(AudioFormat.pcm16kMono), isTrue);
      final events = <AudioEvent>[];
      final sub = tap.open(const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1))).listen(events.add);
      tap
        ..offerAudioTag(FlvAudioTag(timestampMs: 0, payload: Uint8List.fromList([0xAF, 0x00, 0x11, 0x90])))
        ..offerAudioTag(FlvAudioTag(timestampMs: 500, payload: Uint8List.fromList([0xAF, 0x01, 0x21, 0x10])));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final frame = events.whereType<AudioFrameEvent>().single.frame;
      expect(frame.format, AudioFormat.pcm16kMono);
      expect(frame.data.length, 640);
      await sub.cancel();
      await tap.close();
    });

    test('BoundedAudioQueue drops single oversized frame cleanly without blocking', () {
      final queue = BoundedAudioQueue(maxBytes: 128);
      final accepted = queue.tryOffer(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(1000),
          durationUs: 20000,
          format: AudioFormat.pcm16kMono,
          data: Uint8List(256),
        ),
      );
      expect(accepted, isFalse);
      expect(queue.gapCount, 1);
      expect(queue.drainPendingEvents().whereType<AudioGap>().single.reason, 'frame_exceeds_queue_budget');
    });
  });
}
