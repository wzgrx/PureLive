import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

final class _StubOfflineSpeech implements SpeechProvider {
  @override
  String get id => 'offline_zipformer';

  @override
  String get displayName => 'Streaming Zipformer INT8';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  SpeechCapabilities get capabilities =>
      const SpeechCapabilities(modes: {SpeechMode.streamingAsr}, acceptedFormats: [AudioFormat.pcm16kMono]);

  @override
  Future<SpeechSession> open(SpeechRequest request) => throw UnimplementedError();

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 1);
}

void main() {
  group('OpenAiCompatibleTextTranslator', () {
    test('injects 3-5 sentence context + glossary, parses structured JSON, and reports usage', () async {
      final http = FakeHttpClient()
        ..handler = (method, uri, body) async {
          if (method == 'GET' && uri.path.endsWith('/models')) {
            return TranslationHttpResponse(
              statusCode: 200,
              latencyMs: 42,
              body: jsonEncode({
                'data': [
                  {'id': 'gpt-4o-mini'},
                  {'id': 'deepseek-chat'},
                ],
              }),
            );
          }
          return TranslationHttpResponse(
            statusCode: 200,
            latencyMs: 120,
            body: jsonEncode({
              'usage': {'prompt_tokens': 120, 'completion_tokens': 30},
              'choices': [
                {
                  'message': {'content': '```json\n{"translations":[{"id":"u1","text":"大家早上好！"}]}\n```'},
                },
              ],
            }),
          );
        };

      final translator = OpenAiCompatibleTextTranslator.fromPreset(
        OpenAiProviderPreset.deepseek,
        apiKey: 'sk-test-secret-key-9999',
        httpClient: http,
      );

      final health = await translator.testConnection();
      expect(health.ok, isTrue);
      expect(health.authenticated, isTrue);
      expect(health.latencyMs, 42);
      expect(health.availableModels, contains('deepseek-chat'));

      final events = await translator
          .translate(
            const TranslationRequest(
              requestId: 'req1',
              epoch: TranslationEpoch(),
              items: [TranslationItem(id: 'u1', text: '皆さんおはようございます')],
              sourceLanguage: 'ja',
              targetLanguage: 'zh-CN',
              context: TranslationContext(
                streamerName: 'Hoshino',
                roomTitle: '朝活雑談',
                glossary: {'朝活': '早间杂谈'},
                recentSentences: [CommittedSentence(utteranceId: 'u0', sourceText: '配信始まったよ', translatedText: '开播啦')],
              ),
            ),
          )
          .toList();

      final posted = http.calls.last.body! as TranslationJson;
      final sysPrompt = ((posted['messages']! as List<Object?>).first! as TranslationJson)['content']! as String;
      expect(sysPrompt, contains('早间杂谈'));
      expect(sysPrompt, contains('配信始まったよ'));
      expect(sysPrompt, contains('Hoshino'));

      expect(events.whereType<TranslationResult>().single.translatedText, '大家早上好！');
      expect(events.whereType<TranslationUsage>().single.inputTokens, 120);
      expect(events.whereType<TranslationUsage>().single.isServerConfirmed, isTrue);
    });

    test('local llama-server & Ollama presets work without API keys', () async {
      final http = FakeHttpClient()
        ..handler = (method, uri, body) async =>
            TranslationHttpResponse(statusCode: 200, latencyMs: 8, body: jsonEncode({'data': <Object?>[]}));
      final llama = OpenAiCompatibleTextTranslator.fromPreset(OpenAiProviderPreset.llamaServer, httpClient: http);
      final health = await llama.testConnection();
      expect(health.ok, isTrue);
      expect(health.latencyMs, 8);
    });

    test('supports Qwen-MT protocol, rejects malformed JSON, and falls back to conservative usage estimate', () async {
      final http = FakeHttpClient()
        ..handler = (method, uri, body) async {
          final posted = body! as TranslationJson;
          if (posted['model'] == 'qwen-mt-turbo') {
            expect(posted.containsKey('translation_options'), isTrue);
            expect((posted['messages']! as List<Object?>).length, 1);
            return TranslationHttpResponse(
              statusCode: 200,
              body: jsonEncode({
                'choices': [
                  {
                    'message': {'content': '你好世界'},
                  },
                ],
              }),
            );
          }
          return TranslationHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'usage': {'prompt_tokens': 'not-a-number', 'completion_tokens': null},
              'choices': [
                {
                  'message': {'content': '{}'},
                },
              ],
            }),
          );
        };

      final qwenMt = OpenAiCompatibleTextTranslator.fromPreset(
        OpenAiProviderPreset.qwen,
        apiKey: 'sk-qwen-1234567890',
        model: 'qwen-mt-turbo',
        httpClient: http,
      );
      final mtEvents = await qwenMt
          .translate(
            const TranslationRequest(
              requestId: 'q1',
              epoch: TranslationEpoch(),
              items: [TranslationItem(id: 'i1', text: 'Hello world')],
              targetLanguage: 'zh-CN',
            ),
          )
          .toList();
      expect(mtEvents.whereType<TranslationResult>().single.translatedText, '你好世界');
      expect(mtEvents.whereType<TranslationUsage>().single.isServerConfirmed, isFalse);

      final openai = OpenAiCompatibleTextTranslator.fromPreset(
        OpenAiProviderPreset.openai,
        apiKey: 'sk-openai-1234567890',
        httpClient: http,
      );
      final badEvents = await openai
          .translate(
            const TranslationRequest(
              requestId: 'b1',
              epoch: TranslationEpoch(),
              items: [TranslationItem(id: 'i1', text: 'Hello')],
              targetLanguage: 'zh-CN',
            ),
          )
          .toList();
      expect(badEvents.whereType<TranslationResult>(), isEmpty);
      expect(badEvents.whereType<TranslationFailure>().single.error.kind, TranslationErrorKind.protocol);
    });
  });

  group('DeepLTextTranslator', () {
    test('routes :fx keys to api-free.deepl.com, maps ZH-HANS, handles 403, and estimates cost', () async {
      final http = FakeHttpClient()
        ..handler = (method, uri, body) async {
          if (method == 'GET') {
            return const TranslationHttpResponse(
              statusCode: 200,
              latencyMs: 35,
              body: '{"character_count":100,"character_limit":500000}',
            );
          }
          return TranslationHttpResponse(
            statusCode: 200,
            latencyMs: 90,
            body: jsonEncode({
              'translations': [
                {'detected_source_language': 'EN', 'text': '你好世界'},
                {'detected_source_language': 'JA', 'text': '谢谢大家'},
              ],
            }),
          );
        };

      final deepl = DeepLTextTranslator(apiKey: 'abc-deepl-key:fx', httpClient: http);
      expect(deepl.isPro, isFalse);
      expect((await deepl.testConnection()).ok, isTrue);
      expect(http.calls.first.uri.host, 'api-free.deepl.com');

      final events = await deepl
          .translate(
            const TranslationRequest(
              requestId: 'd1',
              epoch: TranslationEpoch(),
              items: [
                TranslationItem(id: '1', text: 'Hello world'),
                TranslationItem(id: '2', text: 'ありがとう'),
              ],
              targetLanguage: 'zh-CN',
            ),
          )
          .toList();

      expect((http.calls.last.body! as TranslationJson)['target_lang'], 'ZH-HANS');
      final results = events.whereType<TranslationResult>().toList();
      expect(results[0].translatedText, '你好世界');
      expect(results[1].translatedText, '谢谢大家');

      final badHttp = FakeHttpClient()
        ..handler = (_, _, _) async => const TranslationHttpResponse(statusCode: 403, body: 'Forbidden');
      final badHealth = await DeepLTextTranslator(apiKey: 'bad:fx', httpClient: badHttp).testConnection();
      expect(badHealth.ok, isFalse);
      expect(badHealth.authenticated, isFalse);

      final deeplPro = DeepLTextTranslator(apiKey: 'pro-key-1234', isPro: true);
      expect(deeplPro.estimateRequestCostCents(inputChars: 2000), closeTo(5.0, 0.001));
      expect(deepl.estimateRequestCostCents(inputChars: 2000), 0.0);
    });
  });

  group('CompanionTranslationClient', () {
    test('completes /v1/health|capabilities|models|translate & WS /v1/speech and enforces LAN policy', () async {
      final http = FakeHttpClient()
        ..handler = (method, uri, body) async {
          if (uri.path.endsWith('/v1/health')) {
            return TranslationHttpResponse(
              statusCode: 200,
              latencyMs: 6,
              body: jsonEncode({'status': 'ok', 'version': '1.0.0', 'accelerator': 'gpu'}),
            );
          }
          if (uri.path.endsWith('/v1/capabilities')) {
            return TranslationHttpResponse(
              statusCode: 200,
              latencyMs: 7,
              body: jsonEncode({
                'version': '1.0.0',
                'speech': {
                  'modes': ['streamingAsr'],
                  'sample_rates': [16000],
                  'supports_native_final': true,
                },
                'text': {'supports_batch': true, 'supports_glossary': true},
              }),
            );
          }
          if (uri.path.endsWith('/v1/models')) {
            return TranslationHttpResponse(
              statusCode: 200,
              latencyMs: 5,
              body: jsonEncode({
                'models': ['streaming-zipformer-int8', 'marian-mt-ja-zh-int8'],
              }),
            );
          }
          if (uri.path.endsWith('/v1/translate')) {
            return TranslationHttpResponse(
              statusCode: 200,
              latencyMs: 18,
              body: jsonEncode({
                'translations': [
                  {'id': 'c1', 'text': '局域网翻译完成', 'detected_language': 'ja'},
                ],
              }),
            );
          }
          return const TranslationHttpResponse(statusCode: 404, body: 'not found');
        };

      final duplex = FakeTextDuplex();
      final sockets = FakeSocketDialer(duplex);
      final client = CompanionTranslationClient(
        baseUri: Uri.parse('http://127.0.0.1:18765'),
        pairingToken: 'pair-token-xyz',
        httpClient: http,
        sockets: sockets,
      );

      final health = await client.testConnection();
      expect(health.ok, isTrue);
      expect(health.supportsNativeFinal, isTrue);
      expect(health.availableModels, contains('streaming-zipformer-int8'));

      final textEvents = await client
          .asTextTranslator()
          .translate(
            const TranslationRequest(
              requestId: 'tr1',
              epoch: TranslationEpoch(),
              items: [TranslationItem(id: 'c1', text: 'テスト')],
              targetLanguage: 'zh-CN',
            ),
          )
          .toList();
      expect(textEvents.whereType<TranslationResult>().single.translatedText, '局域网翻译完成');

      final session = await client.open(const SpeechRequest(epoch: TranslationEpoch(), mode: SpeechMode.streamingAsr));
      expect(sockets.lastDialedUri.toString(), 'ws://127.0.0.1:18765/v1/speech');
      expect(duplex.sentTexts.first, contains('session.start'));

      final received = <SpeechEvent>[];
      final sub = session.events.listen(received.add);
      await session.send(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 20000,
          format: AudioFormat.pcm16kMono,
          data: Uint8List(640),
        ),
      );
      expect(duplex.sentBytes.length, 1);

      duplex.pushJson({'type': 'final', 'utterance_id': 'u1', 'text': 'おはようございます', 'native_final': true});
      await session.finishInput();
      await Future<void>.delayed(Duration.zero);
      expect(received.whereType<SpeechFinal>().single.text, 'おはようございます');
      await sub.cancel();
      await session.cancel();
      expect(duplex.sentTexts.any((t) => t.contains('session.end')), isTrue);

      // LAN security policy: no pairing token or plain HTTP on non-loopback rejected.
      final emptyHttp = FakeHttpClient()
        ..handler = (_, _, _) async => const TranslationHttpResponse(statusCode: 200, body: '{}');
      expect(
        (await CompanionTranslationClient(
          baseUri: Uri.parse('https://192.168.1.50:18765'),
          httpClient: emptyHttp,
        ).testConnection()).errorKind,
        TranslationErrorKind.authentication,
      );
      expect(
        (await CompanionTranslationClient(
          baseUri: Uri.parse('http://192.168.1.50:18765'),
          pairingToken: 'pair-123',
          httpClient: emptyHttp,
        ).testConnection()).errorKind,
        TranslationErrorKind.permission,
      );
      expect(
        (await CompanionTranslationClient(
          baseUri: Uri.parse('http://127.0.0.1:18765'),
          httpClient: emptyHttp,
        ).testConnection()).ok,
        isFalse,
      );
    });
  });

  group('OpenAiCompatibleSpeechProvider & TranslationProviderRegistry', () {
    test(
      'uploads RIFF/WAVE in chunked Whisper mode, handles Realtime GA 24kHz, cancel tokens, and late source merge',
      () async {
        final http = FakeHttpClient()
          ..handler = (method, uri, body) async {
            expect(method, 'POST_MULTIPART');
            final wav = (body! as Map<String, Object?>)['fileBytes']! as Uint8List;
            expect(utf8.decode(wav.sublist(0, 4)), 'RIFF');
            expect(utf8.decode(wav.sublist(8, 12)), 'WAVE');
            return TranslationHttpResponse(
              statusCode: 200,
              latencyMs: 140,
              body: jsonEncode({
                'language': 'ja',
                'segments': [
                  {'start': 0.0, 'end': 1.2, 'text': 'こんにちは', 'no_speech_prob': 0.04},
                ],
              }),
            );
          };

        final speech = OpenAiCompatibleSpeechProvider(
          apiKey: 'sk-whisper-key-1234',
          chunkFlushDuration: const Duration(milliseconds: 500),
          httpClient: http,
        );
        final wSession = await speech.open(const SpeechRequest(epoch: TranslationEpoch(), mode: SpeechMode.chunkedAsr));
        final wEvents = <SpeechEvent>[];
        final wSub = wSession.events.listen(wEvents.add);
        await wSession.send(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: Uint8List(16000),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(wEvents.whereType<SpeechFinal>().single.text, 'こんにちは');
        expect(wEvents.whereType<SpeechUsage>().length, 1);
        await wSub.cancel();
        await wSession.cancel();

        // Realtime GA 24kHz transcription + format guard + late bilingual correlation.
        final duplex = FakeTextDuplex();
        final sockets = FakeSocketDialer(duplex);
        final rtSpeech = OpenAiCompatibleSpeechProvider(
          apiKey: 'sk-realtime-key-1234',
          realtimeWsUri: Uri.parse('wss://api.openai.com/v1/realtime'),
          sockets: sockets,
        );
        await expectLater(
          rtSpeech.open(const SpeechRequest(epoch: TranslationEpoch(), mode: SpeechMode.streamingAsr)),
          throwsA(isA<TranslationError>().having((e) => e.kind, 'kind', TranslationErrorKind.unsupportedFormat)),
        );

        final rtSession = await rtSpeech.open(
          const SpeechRequest(
            epoch: TranslationEpoch(),
            mode: SpeechMode.directTranslation,
            format: AudioFormat.pcm24kMono,
          ),
        );
        expect(sockets.lastHeaders.containsKey('OpenAI-Beta'), isFalse);
        final lateEvents = <SpeechEvent>[];
        final lateSub = rtSession.events.listen(lateEvents.add);
        duplex
          ..pushJson({
            'type': 'response.output_item.added',
            'previous_item_id': 'user_late_1',
            'item': {'id': 'resp_early_1'},
          })
          ..pushJson({'type': 'response.output_text.done', 'item_id': 'resp_early_1', 'text': '晚安大家'})
          ..pushJson({
            'type': 'conversation.item.input_audio_transcription.completed',
            'item_id': 'user_late_1',
            'transcript': 'Good night everyone',
          });
        await Future<void>.delayed(Duration.zero);
        final trs = lateEvents.whereType<SpeechTranslation>().toList();
        expect(trs.length, 2);
        expect(trs[0].sourceText, isNull);
        expect(trs[1].sourceText, 'Good night everyone');
        expect(trs[1].revision, greaterThan(trs[0].revision));
        await lateSub.cancel();
        await rtSession.cancel();

        // Cancelled WS dial transmits 0 init bytes and closes duplex.
        final dialGate = Completer<void>();
        final cancelDuplex = FakeTextDuplex();
        final cancelSpeech = OpenAiCompatibleSpeechProvider(
          apiKey: 'sk-rt-cancel-1234',
          realtimeWsUri: Uri.parse('wss://api.openai.com/v1/realtime'),
          sockets: FakeSocketDialer(cancelDuplex, dialGate: dialGate),
        );
        final token = TranslationCancelToken();
        final openFuture = cancelSpeech.open(
          SpeechRequest(
            epoch: const TranslationEpoch(),
            mode: SpeechMode.streamingAsr,
            format: AudioFormat.pcm24kMono,
            cancelToken: token,
          ),
        );
        token.cancel();
        dialGate.complete();
        await expectLater(
          openFuture,
          throwsA(isA<TranslationError>().having((e) => e.kind, 'kind', TranslationErrorKind.cancelled)),
        );
        expect(cancelDuplex.sentTexts, isEmpty);
        expect(cancelDuplex.closed, isTrue);
      },
    );

    test(
      'TranslationProviderRegistry enforces Standard 0-ONNX isolation and rejects localOffline network providers',
      () {
        expect(
          () => OpenAiCompatibleTextTranslator(
            id: 'bad',
            displayName: 'Bad',
            baseUri: Uri.parse('https://api.openai.com/v1'),
            model: 'gpt-4o-mini',
            mode: TranslationMode.localOffline,
          ),
          throwsArgumentError,
        );
        expect(
          () => OpenAiCompatibleSpeechProvider(apiKey: 'sk-123456', mode: TranslationMode.localOffline),
          throwsArgumentError,
        );

        final stdReg = TranslationProviderRegistry();
        expect(stdReg.supportsLocalOffline, isFalse);
        expect(() => stdReg.registerOfflineBackend(speech: _StubOfflineSpeech()), throwsStateError);
        expect(stdReg.resolveSpeechProvider(mode: TranslationMode.localOffline), isNull);

        final aiReg = TranslationProviderRegistry(buildFlavor: TranslationBuildFlavor.pureLiveAi)
          ..registerOfflineBackend(speech: _StubOfflineSpeech());
        expect(aiReg.resolveSpeechProvider(mode: TranslationMode.localOffline)?.id, 'offline_zipformer');
        expect(
          () => aiReg.registerOfflineBackend(speech: OpenAiCompatibleSpeechProvider(apiKey: 'sk-test-123456')),
          throwsArgumentError,
        );
      },
    );
  });
}
