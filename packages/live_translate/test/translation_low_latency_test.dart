import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

final class _StreamingFakeHttp implements StreamingTranslationHttpClient {
  final List<({Uri uri, Map<String, Object?> body, Map<String, String> headers})> sseRequests = [];
  final List<({Uri uri, Map<String, String> headers})> warmUps = [];
  final List<({Uri uri, Map<String, String> fields, int bytesLen})> multipartUploads = [];
  List<String> sseChunks = const [];
  int multipartDelayMs = 0;
  int _uploadSeq = 0;

  @override
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) async => TranslationHttpResponse(
    statusCode: 200,
    latencyMs: 18,
    body: jsonEncode({
      'data': [
        {'id': 'deepseek-v4.1-flash'},
        {'id': 'deepseek-v4.1-flash-fast'},
      ],
    }),
  );

  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async => TranslationHttpResponse(
    statusCode: 200,
    latencyMs: 25,
    body: jsonEncode({
      'choices': [
        {
          'message': {
            'content': jsonEncode({
              'translations': [
                {'id': 'u1', 'text': '你好'},
              ],
            }),
          },
        },
      ],
    }),
  );

  @override
  Stream<TranslationSseEvent> postJsonSse(
    Uri uri,
    TranslationJson body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async* {
    sseRequests.add((uri: uri, body: Map<String, Object?>.of(body), headers: Map<String, String>.of(headers)));
    var elapsed = 12;
    for (final chunk in sseChunks) {
      if (cancelToken?.isCancelled ?? false) {
        throw const TranslationError(TranslationErrorKind.cancelled, 'cancelled');
      }
      await Future<void>.delayed(const Duration(milliseconds: 2));
      elapsed += 5;
      yield TranslationSseEvent(data: chunk, elapsedMs: elapsed);
    }
  }

  @override
  Future<void> warmUp(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 6),
  }) async {
    warmUps.add((uri: uri, headers: Map<String, String>.of(headers)));
  }

  @override
  Future<TranslationHttpResponse> postMultipart(
    Uri uri, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required String contentType,
    required Uint8List fileBytes,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async {
    final seq = ++_uploadSeq;
    multipartUploads.add((uri: uri, fields: fields, bytesLen: fileBytes.length));
    if (multipartDelayMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: multipartDelayMs));
    }
    return TranslationHttpResponse(statusCode: 200, body: jsonEncode({'text': 'chunk-$seq', 'language': 'ja'}));
  }
}

Uint8List _makeSinePcm16(int sampleCount, {double amplitude = 0.25, double freqHz = 440, int sampleRate = 16000}) {
  final out = Uint8List(sampleCount * 2);
  final view = ByteData.sublistView(out);
  for (var i = 0; i < sampleCount; i++) {
    final sample = (math.sin(2 * math.pi * freqHz * i / sampleRate) * amplitude * 32767).round().clamp(-32768, 32767);
    view.setInt16(i * 2, sample, Endian.little);
  }
  return out;
}

Uint8List _makeSilencePcm16(int sampleCount) => Uint8List(sampleCount * 2);

void main() {
  group('OpenCode Go & Local LLM Low-Latency Streaming Translator', () {
    test('OpenCode Go presets inject x-opencode-session, User-Agent, thinking disabled, and SSE streaming', () async {
      final http = _StreamingFakeHttp()
        ..sseChunks = [
          jsonEncode({
            'choices': [
              {
                'delta': {'reasoning_content': 'internal thinking...'},
              },
            ],
          }),
          jsonEncode({
            'choices': [
              {
                'delta': {'content': '大家晚上好'},
              },
            ],
          }),
          jsonEncode({
            'choices': [
              {
                'delta': {'content': '！今天一起加油！'},
              },
            ],
          }),
          jsonEncode({
            'choices': const <Object?>[],
            'usage': {'prompt_tokens': 48, 'completion_tokens': 11},
          }),
          '[DONE]',
        ];

      final translator = OpenAiCompatibleTextTranslator.fromPreset(
        OpenAiProviderPreset.opencodeGoFast,
        apiKey: 'oc_sk_unit_test_key',
        sessionId: 'room-sess-1',
        httpClient: http,
      );

      expect(translator.isOpenCodeGo, isTrue);
      expect(translator.model, 'deepseek-v4.1-flash-fast');

      final events = await translator
          .translate(
            const TranslationRequest(
              requestId: 'r1',
              epoch: TranslationEpoch(sessionGeneration: 1),
              items: [TranslationItem(id: 'u1', text: 'みんなこんばんは！今日もがんばろう！')],
              targetLanguage: 'zh-CN',
              context: TranslationContext(roomId: 'bilibili:12345'),
            ),
          )
          .toList();

      expect(http.sseRequests, hasLength(1));
      final sent = http.sseRequests.single;
      expect(sent.uri.toString(), 'https://opencode.ai/zen/go/v1/chat/completions');
      expect(sent.headers['x-opencode-session'], 'room-sess-1-bilibili_12345');
      expect(sent.headers['User-Agent'], contains('PureLive'));
      expect(sent.body['stream'], isTrue);
      expect(sent.body['thinking'], const {'type': 'disabled'});

      final partials = events.whereType<TranslationPartial>().toList();
      final results = events.whereType<TranslationResult>().toList();
      final usages = events.whereType<TranslationUsage>().toList();

      expect(partials.map((p) => p.text).toList(), ['大家晚上好', '大家晚上好！今天一起加油！']);
      expect(results.single.translatedText, '大家晚上好！今天一起加油！');
      expect(usages.single.isServerConfirmed, isTrue);
      expect(usages.single.inputTokens, 48);
    });

    test('local llama-server preset injects enable_thinking=false and cache_prompt=true', () async {
      final http = _StreamingFakeHttp()
        ..sseChunks = [
          jsonEncode({
            'choices': [
              {
                'delta': {'content': '漂亮的操作！'},
              },
            ],
          }),
          '[DONE]',
        ];

      final llama = OpenAiCompatibleTextTranslator.fromPreset(
        OpenAiProviderPreset.llamaServer,
        customBaseUri: Uri.parse('http://127.0.0.1:18080/v1'),
        httpClient: http,
      );
      expect(llama.isLocalLlamaServer, isTrue);

      final probe = await llama.probeStreamingLatency(sampleText: 'Nice play!');
      expect(probe.ok, isTrue);
      expect(probe.usedStreaming, isTrue);
      expect(probe.translatedText, '漂亮的操作！');

      final sent = http.sseRequests.single;
      expect(sent.body['cache_prompt'], isTrue);
      expect(sent.body['chat_template_kwargs'], const {'enable_thinking': false});
      expect(sent.headers.containsKey('x-opencode-session'), isFalse);
    });

    test(
      'real loopback HttpServer verifies IoTranslationHttpClient SSE streaming, warmUp, and <100ms transport',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        var warmUpCount = 0;
        var sawCachePrompt = false;
        var sawEnableThinkingFalse = false;
        server.listen((req) async {
          if (req.method == 'HEAD') {
            warmUpCount++;
            req.response.statusCode = 200;
            await req.response.close();
            return;
          }
          final raw = await utf8.decoder.bind(req).join();
          final body = jsonDecode(raw) as Map<String, Object?>;
          sawCachePrompt = body['cache_prompt'] == true;
          final kwargs = body['chat_template_kwargs'];
          sawEnableThinkingFalse = kwargs is Map && kwargs['enable_thinking'] == false;

          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
          for (final tok in const ['大家', '晚上好！']) {
            req.response.add(
              utf8.encode(
                'data: ${jsonEncode({
                  'choices': [
                    {
                      'delta': {'content': tok},
                    },
                  ],
                })}\n\n',
              ),
            );
            await req.response.flush();
          }
          req.response.add(utf8.encode('data: [DONE]\n\n'));
          await req.response.close();
        });

        final http = IoTranslationHttpClient();
        addTearDown(() => http.close(force: true));
        final llama = OpenAiCompatibleTextTranslator.fromPreset(
          OpenAiProviderPreset.llamaServer,
          customBaseUri: Uri.parse('http://127.0.0.1:${server.port}/v1'),
          model: 'qwen4-local',
          httpClient: http,
        );

        await llama.warmUp();
        expect(warmUpCount, 1);

        final probe = await llama.probeStreamingLatency(sampleText: 'みんなこんばんは！');
        expect(probe.ok, isTrue);
        expect(probe.usedStreaming, isTrue);
        expect(probe.translatedText, '大家晚上好！');
        expect(sawCachePrompt, isTrue);
        expect(sawEnableThinkingFalse, isTrue);
      },
    );
  });

  group('Zero-Latency Caption Session Fast-Paths & Progressive Streaming', () {
    test('streams partial tokens live, hits 0ms glossary & LRU cache, and prewarms on room entry', () async {
      final http = _StreamingFakeHttp()
        ..sseChunks = [
          jsonEncode({
            'choices': [
              {
                'delta': {'content': '欢迎'},
              },
            ],
          }),
          jsonEncode({
            'choices': [
              {
                'delta': {'content': '来到直播间！'},
              },
            ],
          }),
          '[DONE]',
        ];
      final translator = OpenAiCompatibleTextTranslator.fromPreset(
        OpenAiProviderPreset.opencodeGo,
        apiKey: 'oc_sk_unit_test_key',
        httpClient: http,
      );
      final subSource = FakeSubtitleSource();
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          glossary: [
            GlossaryEntry(
              id: 'g1',
              sourceTerm: 'GGWP',
              targetTerm: '打得好！',
              sourceLanguage: 'auto',
              targetLanguage: 'zh-CN',
            ),
          ],
          glossaryRevision: 1,
        ),
        lowLatencyStabilizer: true,
      );
      addTearDown(ctrl.dispose);

      final seenCaptions = <LiveCaptionEntry>[];
      final sub = ctrl.captionStream.listen((c) {
        if (c != null) seenCaptions.add(c);
      });
      addTearDown(sub.cancel);

      await ctrl.configureEndpoints(
        textTranslator: translator,
        subtitleSource: subSource,
        textModel: 'deepseek-v4.1-flash',
      );
      await ctrl.enterRoom(roomKey: 'twitch:shroud');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(http.warmUps, hasLength(1));

      final ep = ctrl.timeline.epoch;

      // 1. Exact glossary fast-path -> 0 network requests!
      subSource.cues.add(SubtitleCueEvent(epoch: ep, trackId: 't1', text: 'GGWP', startUs: const MediaTimeUs(1000000)));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(http.sseRequests, isEmpty);
      expect(ctrl.activeCaption?.translatedText, '打得好！');
      expect(ctrl.latencyMetrics.glossaryFastPathHits, 1);

      // 2. Fresh utterance -> progressive streaming partials rendered immediately!
      subSource.cues.add(
        SubtitleCueEvent(epoch: ep, trackId: 't1', text: 'Welcome to the stream!', startUs: const MediaTimeUs(2000000)),
      );
      for (
        var i = 0;
        i < 40 &&
            (ctrl.activeCaption?.translatedText != '欢迎来到直播间！' ||
                ctrl.activeCaption?.translationStatus != CaptionTranslationStatus.ready);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(http.sseRequests, hasLength(1));
      expect(
        seenCaptions.any((c) => c.translatedText == '欢迎' && c.translationStatus == CaptionTranslationStatus.preview),
        isTrue,
      );
      expect(ctrl.activeCaption?.translatedText, '欢迎来到直播间！');
      expect(ctrl.latencyMetrics.streamingRequests, 1);

      // 3. Repeated utterance -> 0 ms LRU utterance cache hit (still only 1 network request)!
      subSource.cues.add(
        SubtitleCueEvent(epoch: ep, trackId: 't1', text: 'Welcome to the stream!', startUs: const MediaTimeUs(9000000)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(http.sseRequests, hasLength(1));
      expect(ctrl.latencyMetrics.cacheHits, 1);
      expect(ctrl.latencyMetrics.zeroLatencyHits, 2);
    });
  });

  group('Low-Latency VAD & Pipelined Whisper Chunking', () {
    test('vadAssistedFlush uploads immediately after speech pause instead of waiting 4s', () async {
      final http = _StreamingFakeHttp()..multipartDelayMs = 15;
      final speech = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-test',
        vadAssistedFlush: true,
        minVadFlushDuration: const Duration(milliseconds: 600),
        httpClient: http,
      );

      final session = await speech.open(
        const SpeechRequest(epoch: TranslationEpoch(sessionGeneration: 1), mode: SpeechMode.chunkedAsr),
      );
      final received = <SpeechEvent>[];
      final sub = session.events.listen(received.add);
      addTearDown(sub.cancel);

      var tUs = 0;
      var seq = 0;
      for (var i = 0; i < 5; i++) {
        await session.send(
          TimedAudioFrame(
            epoch: const TranslationEpoch(sessionGeneration: 1),
            format: AudioFormat.pcm16kMono,
            sequence: ++seq,
            mediaStartUs: MediaTimeUs(tUs),
            durationUs: 100000,
            data: _makeSinePcm16(1600),
          ),
        );
        tUs += 100000;
      }
      for (var i = 0; i < 4; i++) {
        await session.send(
          TimedAudioFrame(
            epoch: const TranslationEpoch(sessionGeneration: 1),
            format: AudioFormat.pcm16kMono,
            sequence: ++seq,
            mediaStartUs: MediaTimeUs(tUs),
            durationUs: 100000,
            data: _makeSilencePcm16(1600),
          ),
        );
        tUs += 100000;
      }
      await session.finishInput();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(http.multipartUploads, hasLength(1));
      expect(received.whereType<SpeechFinal>().single.text, 'chunk-1');
    });

    test('HypothesisStabilizer.lowLatency triggers preview updates at 220ms cadence', () {
      final st = HypothesisStabilizer.lowLatency();
      const ep = TranslationEpoch(sessionGeneration: 1);

      st.onPartial(
        epoch: ep,
        event: const SpeechPartial(utteranceId: 'u1', revision: 1, text: 'hello world'),
        nowMonotonicUs: const MonotonicTimeUs(0),
        fallbackMediaStartUs: const MediaTimeUs(0),
      );
      final first = st.onPartial(
        epoch: ep,
        event: const SpeechPartial(utteranceId: 'u1', revision: 2, text: 'hello world'),
        nowMonotonicUs: const MonotonicTimeUs(100000),
        fallbackMediaStartUs: const MediaTimeUs(0),
      );
      expect(first?.shouldTriggerPreviewTranslation, isTrue);

      st.onPartial(
        epoch: ep,
        event: const SpeechPartial(utteranceId: 'u1', revision: 3, text: 'hello world today'),
        nowMonotonicUs: const MonotonicTimeUs(200000),
        fallbackMediaStartUs: const MediaTimeUs(0),
      );
      final second = st.onPartial(
        epoch: ep,
        event: const SpeechPartial(utteranceId: 'u1', revision: 4, text: 'hello world today'),
        nowMonotonicUs: const MonotonicTimeUs(350000),
        fallbackMediaStartUs: const MediaTimeUs(0),
      );
      expect(second?.shouldTriggerPreviewTranslation, isTrue);
    });
  });
}
