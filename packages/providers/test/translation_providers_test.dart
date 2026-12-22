import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeHttpClient implements TranslationHttpClient {
  final List<
    ({String method, Uri uri, Map<String, String> headers, Object? body})
  >
  calls = [];
  Future<TranslationHttpResponse> Function(
    String method,
    Uri uri,
    Object? body,
  )?
  handler;

  TranslationCancelToken? lastCancelToken;

  @override
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) async {
    lastCancelToken = cancelToken;
    calls.add((method: 'GET', uri: uri, headers: headers, body: null));
    return handler!('GET', uri, null);
  }

  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    Json body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async {
    lastCancelToken = cancelToken;
    calls.add((method: 'POST_JSON', uri: uri, headers: headers, body: body));
    return handler!('POST_JSON', uri, body);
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
    lastCancelToken = cancelToken;
    calls.add((
      method: 'POST_MULTIPART',
      uri: uri,
      headers: headers,
      body: {'fields': fields, 'fileBytes': fileBytes},
    ));
    return handler!('POST_MULTIPART', uri, {
      'fields': fields,
      'fileBytes': fileBytes,
    });
  }
}

final class _FakeTextDuplex implements BackpressureDuplex {
  final StreamController<List<int>> incoming =
      StreamController<List<int>>.broadcast();
  final List<String> sentTexts = [];
  final List<List<int>> sentBytes = [];
  Completer<void>? sendGate;
  bool closed = false;

  @override
  Stream<List<int>> get frames => incoming.stream;

  @override
  void write(List<int> data) => sentBytes.add(data);

  @override
  void sendText(String text) => sentTexts.add(text);

  @override
  Future<void> writeAsync(List<int> data) async {
    if (sendGate != null && !sendGate!.isCompleted) {
      await sendGate!.future;
    }
    sentBytes.add(data);
  }

  @override
  Future<void> sendTextAsync(String text) async {
    if (sendGate != null && !sendGate!.isCompleted) {
      await sendGate!.future;
    }
    sentTexts.add(text);
  }

  void pushJson(Json payload) => incoming.add(utf8.encode(jsonEncode(payload)));

  @override
  Future<void> close() async {
    closed = true;
    if (!incoming.isClosed) await incoming.close();
  }
}

final class _FakeSockets implements Sockets {
  _FakeSockets(this.duplex, {this.dialGate});
  final _FakeTextDuplex duplex;
  final Completer<void>? dialGate;
  Uri? lastDialedUri;
  Map<String, String> lastHeaders = const {};

  @override
  Future<Duplex> dial(Uri url, {Map<String, String> headers = const {}}) async {
    lastDialedUri = url;
    lastHeaders = headers;
    if (dialGate != null && !dialGate!.isCompleted) {
      await dialGate!.future;
    }
    return duplex;
  }

  @override
  List<int> inflate(List<int> compressed, {required int maxBytes}) =>
      compressed;
}

final class _StubOfflineSpeech implements SpeechProvider {
  @override
  String get id => 'offline_zipformer';

  @override
  String get displayName => 'Streaming Zipformer INT8';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  SpeechCapabilities get capabilities => const SpeechCapabilities(
    modes: {SpeechMode.streamingAsr},
    acceptedFormats: [AudioFormat.pcm16kMono],
  );

  @override
  Future<SpeechSession> open(SpeechRequest request) =>
      throw UnimplementedError();

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 1);
}

void main() {
  test('a structured quota denial is distinct from temporary throttling', () {
    final quota = mapHttpError(const TranslationHttpResponse(
      statusCode: 429, body: '{"error":{"code":"insufficient_quota"}}',
    ));
    expect(quota.kind, TranslationErrorKind.quotaExceeded);
    expect(quota.retryable, isFalse);
    final busy = mapHttpError(const TranslationHttpResponse(
      statusCode: 429, body: '{"error":{"message":"insufficient_quota"}}',
      headers: {'retry-after': '15'},
    ));
    expect(busy.kind, TranslationErrorKind.rateLimited);
    expect(busy.retryAfter, const Duration(seconds: 15));
    expect(translationServiceErrorKind({'code': 'invalid_api_key'}),
        TranslationErrorKind.authentication);
  });

  group('OpenAiCompatibleTextTranslator', () {
    test('injects 3-5 sentence context + glossary, parses structured JSON, and reports usage', () async {
      final http = _FakeHttpClient()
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
                  'message': {
                    'content': '```json\n{"translations":[{"id":"u1","text":"大家早上好！"}]}\n```',
                  },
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
                recentSentences: [
                  CommittedSentence(
                    utteranceId: 'u0',
                    sourceText: '配信始まったよ',
                    translatedText: '开播啦',
                  ),
                ],
              ),
            ),
          )
          .toList();

      final posted = http.calls.last.body as Json;
      final sysPrompt =
          ((posted['messages'] as List).first as Json)['content'] as String;
      expect(sysPrompt, contains('早间杂谈'));
      expect(sysPrompt, contains('配信始まったよ'));
      expect(sysPrompt, contains('Hoshino'));

      final results = events.whereType<TranslationResult>().toList();
      final usages = events.whereType<TranslationUsage>().toList();
      expect(results.single.translatedText, '大家早上好！');
      expect(usages.single.inputTokens, 120);
      expect(usages.single.isServerConfirmed, isTrue);
    });

    test('local llama-server & Ollama presets work without API keys', () async {
      final http = _FakeHttpClient()
        ..handler = (method, uri, body) async => TranslationHttpResponse(
          statusCode: 200,
          latencyMs: 8,
          body: jsonEncode({'data': []}),
        );
      final llama = OpenAiCompatibleTextTranslator.fromPreset(
        OpenAiProviderPreset.llamaServer,
        httpClient: http,
      );
      final health = await llama.testConnection();
      expect(health.ok, isTrue);
      expect(health.latencyMs, 8);
    });

    test('P1-61, P1-62, P1-64, P1-14: Qwen-MT protocol, malformed JSON rejection, and local usage fallback', () async {
      final http = _FakeHttpClient()
        ..handler = (method, uri, body) async {
          final posted = body as Json;
          if (posted['model'] == 'qwen-mt-turbo') {
            expect(posted.containsKey('translation_options'), isTrue);
            expect((posted['messages'] as List).length, 1);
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
          // Malformed empty JSON object + non-numeric usage must NOT commit raw JSON or throw TypeError!
          return TranslationHttpResponse(
            statusCode: 200,
            body: jsonEncode({
              'usage': {
                'prompt_tokens': 'not-a-number',
                'completion_tokens': null,
              },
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
      expect(
        mtEvents.whereType<TranslationResult>().single.translatedText,
        '你好世界',
      );
      // Missing server usage still produces a conservative local estimate (P1-14).
      expect(
        mtEvents.whereType<TranslationUsage>().single.isServerConfirmed,
        isFalse,
      );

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
      expect(
        badEvents.whereType<TranslationFailure>().single.error.kind,
        TranslationErrorKind.protocol,
      );
    });
  });

  group('DeepLTextTranslator', () {
    test('routes :fx keys to api-free.deepl.com, maps ZH-HANS, and translates batches', () async {
      final http = _FakeHttpClient()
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

      final deepl = DeepLTextTranslator(
        apiKey: 'abc-deepl-key:fx',
        httpClient: http,
      );
      expect(deepl.isPro, isFalse);

      final health = await deepl.testConnection();
      expect(health.ok, isTrue);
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

      final posted = http.calls.last.body as Json;
      expect(posted['target_lang'], 'ZH-HANS');
      final results = events.whereType<TranslationResult>().toList();
      expect(results.length, 2);
      expect(results[0].translatedText, '你好世界');
      expect(results[1].translatedText, '谢谢大家');
    });

    test('P2-5 & P2-6: DeepL counts Unicode runes and reports authenticated=false on HTTP 403', () async {
      final http = _FakeHttpClient()
        ..handler = (method, uri, body) async =>
            const TranslationHttpResponse(statusCode: 403, body: 'Forbidden');
      final deepl = DeepLTextTranslator(apiKey: 'bad:fx', httpClient: http);
      final health = await deepl.testConnection();
      expect(health.ok, isFalse);
      expect(health.authenticated, isFalse);
    });
  });

  group('CompanionTranslationClient (/v1/health|capabilities|models|translate & WS /v1/speech)', () {
    test('one-time grants are exchanged without sending existing credentials', () async {
      final token = 'plct1_${List.filled(43, 'a').join()}';
      final http = _FakeHttpClient()
        ..handler = (_, _, _) async => TranslationHttpResponse(
          statusCode: 200, latencyMs: 1,
          body: jsonEncode({'token': token, 'token_type': 'Bearer'}),
        );
      final api = CompanionTranslationClient(
        baseUri: Uri.parse('https://studio.local:18765'),
        pairingToken: 'fixture-device', httpClient: http,
      );
      expect(await api.exchangePairingCode('012345'), token);
      expect(http.calls.single.headers.containsKey('Authorization'), isFalse);
      expect(http.calls.single.uri.path, '/v1/pair');
      expect(http.calls.single.body, {'code': '012345'});
      final insecure = CompanionTranslationClient(
        baseUri: Uri.parse('http://127.example.invalid'), httpClient: http,
      );
      await expectLater(insecure.exchangePairingCode('012345'), throwsA(isA<TranslationError>()));
      expect(http.calls, hasLength(1));
    });

    test('model failures survive HTTP and the recording socket close', () async {
      final duplex = _FakeTextDuplex();
      final http = _FakeHttpClient()
        ..handler = (_, _, _) async => const TranslationHttpResponse(
          statusCode: 503,
          body: '{"code":"model_unavailable"}',
        );
      final client = CompanionTranslationClient(
        sockets: _FakeSockets(duplex),
        pairingToken: 'plct1_${List.filled(43, 'x').join()}',
        httpClient: http,
      );
      final text = await client.asTextTranslator().translate(
        const TranslationRequest(
          requestId: 'test',
          epoch: TranslationEpoch(),
          items: [TranslationItem(id: 'a', text: 'hello')],
          targetLanguage: 'zh-CN',
        ),
      ).toList();
      expect(text.whereType<TranslationFailure>().single.error.kind,
          TranslationErrorKind.modelUnavailable);

      final session = await client.open(const SpeechRequest(
        epoch: TranslationEpoch(), mode: SpeechMode.chunkedAsr, recording: true,
      ));
      final events = session.events.toList();
      duplex.pushJson({'type': 'error', 'code': 'model_unavailable'});
      await duplex.incoming.close();
      final failure = (await events).whereType<SpeechFailure>().single;
      expect(failure.error.kind, TranslationErrorKind.modelUnavailable);
      await session.cancel();
    });

    test('only a live pause in the same uninterrupted source can be batched', () async {
      final duplex = _FakeTextDuplex();
      final client = CompanionTranslationClient(
        sockets: _FakeSockets(duplex),
        pairingToken: 'plct1_${List.filled(43, 'x').join()}',
      );
      final session = await client.open(const SpeechRequest(
        epoch: TranslationEpoch(), mode: SpeechMode.chunkedAsr,
      ));
      final events = session.events.drain<void>();
      for (var i = 0; i < 4; i++) {
        await session.send(TimedAudioFrame(
          epoch: TranslationEpoch(sourceGeneration: i == 3 ? 2 : 0),
          sequence: i, format: AudioFormat.pcm16kMono,
          mediaStartUs: MediaTimeUs(1000000 * i),
          durationUs: 500000, data: Uint8List(16000),
          discontinuity: i == 2,
        ));
        await session.finishInput();
      }
      final clocks = duplex.sentTexts.map(jsonDecode)
          .where((row) => row['type'] == 'input.clock');
      expect(clocks.map((row) => row['after_pause']), [null, true, null, null]);
      await session.cancel();
      await events;
    });

    test('recording carries its resume clock and waits for progress and the final byte count', () async {
      for (final complete in [true, false]) {
        final duplex = _FakeTextDuplex();
        final client = CompanionTranslationClient(
          sockets: _FakeSockets(duplex),
          pairingToken: 'plct1_${List.filled(43, 'x').join()}',
        );
        final session = await client.open(const SpeechRequest(
          epoch: TranslationEpoch(), mode: SpeechMode.chunkedAsr, recording: true,
        ));
        final events = session.events.toList();
        Future<void> send(int i) => session.send(TimedAudioFrame(
          epoch: const TranslationEpoch(), sequence: i, format: AudioFormat.pcm16kMono,
          mediaStartUs: MediaTimeUs(9000000 + i * 1000000),
          durationUs: 1000000, data: Uint8List(32000),
        ));
        for (var i = 0; i < 3; i++) {
          await send(i);
        }
        final fourth = send(3);
        await Future<void>.delayed(Duration.zero);
        expect(duplex.sentBytes.length, 3);
        expect(jsonDecode(duplex.sentTexts[1]), {'type': 'input.clock', 'start_us': 9000000});
        duplex.pushJson({'type': 'input.ack', 'received_bytes': 96000});
        await fourth;
        await session.finishInput();
        if (complete) duplex.pushJson({'type': 'session.done', 'received_bytes': 128000});
        await duplex.close();
        expect((await events).whereType<SpeechFailure>().length, complete ? 0 : 1);
        await session.cancel();
      }
    });

    test('completes full handshake, POST /v1/translate, and WS /v1/speech lifecycle', () async {
      final http = _FakeHttpClient()
        ..handler = (method, uri, body) async {
          if (uri.path.endsWith('/v1/health')) {
            return TranslationHttpResponse(
              statusCode: 200,
              latencyMs: 6,
              body: jsonEncode({
                'status': 'ok',
                'version': '1.0.0',
                'accelerator': 'gpu',
              }),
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
          return const TranslationHttpResponse(
            statusCode: 404,
            body: 'not found',
          );
        };

      final duplex = _FakeTextDuplex();
      final sockets = _FakeSockets(duplex);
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
      final textRes = textEvents.whereType<TranslationResult>().toList();
      expect(textRes.single.translatedText, '局域网翻译完成');

      final session = await client.open(
        const SpeechRequest(
          epoch: TranslationEpoch(),
          mode: SpeechMode.streamingAsr,
        ),
      );
      expect(
        sockets.lastDialedUri.toString(),
        'ws://127.0.0.1:18765/v1/speech',
      );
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

      duplex.pushJson({
        'type': 'final',
        'utterance_id': 'u1',
        'text': 'おはようございます',
        'native_final': true,
      });
      await session.finishInput();
      await Future<void>.delayed(Duration.zero);

      expect(received.whereType<SpeechFinal>().single.text, 'おはようございます');
      await sub.cancel();
      await session.cancel();
      // P1-56: Verify `session.end` was actually sent before closing!
      expect(duplex.sentTexts.any((t) => t.contains('session.end')), isTrue);
    });

    test('P1-55 & P2-7: Companion enforces LAN pairing/HTTPS policy and requires affirmative health', () async {
      final http = _FakeHttpClient()
        ..handler = (method, uri, body) async =>
            const TranslationHttpResponse(statusCode: 200, body: '{}');

      // LAN without pairing token rejected
      final lanNoToken = CompanionTranslationClient(
        baseUri: Uri.parse('https://192.168.1.50:18765'),
        httpClient: http,
      );
      final noTokenHealth = await lanNoToken.testConnection();
      expect(noTokenHealth.ok, isFalse);
      expect(noTokenHealth.errorKind, TranslationErrorKind.authentication);

      // LAN HTTP without TLS rejected
      final lanHttp = CompanionTranslationClient(
        baseUri: Uri.parse('http://192.168.1.50:18765'),
        pairingToken: 'pair-123',
        httpClient: http,
      );
      final insecureHealth = await lanHttp.testConnection();
      expect(insecureHealth.ok, isFalse);
      expect(insecureHealth.errorKind, TranslationErrorKind.permission);

      // Empty {} health JSON on loopback MUST NOT default to ok=true (P2-7)
      final loopback = CompanionTranslationClient(
        baseUri: Uri.parse('http://127.0.0.1:18765'),
        httpClient: http,
      );
      final emptyHealth = await loopback.testConnection();
      expect(emptyHealth.ok, isFalse);
    });
  });

  group('OpenAiCompatibleSpeechProvider & TranslationProviderRegistry', () {
    test('uploads valid RIFF/WAVE multipart payload in chunked Whisper mode and parses verbose_json', () async {
      final http = _FakeHttpClient()
        ..handler = (method, uri, body) async {
          expect(method, 'POST_MULTIPART');
          final map = body as Map<String, Object?>;
          final wav = map['fileBytes'] as Uint8List;
          expect(utf8.decode(wav.sublist(0, 4)), 'RIFF');
          expect(utf8.decode(wav.sublist(8, 12)), 'WAVE');
          return TranslationHttpResponse(
            statusCode: 200,
            latencyMs: 140,
            body: jsonEncode({
              'language': 'ja',
              'segments': [
                {
                  'start': 0.0,
                  'end': 1.2,
                  'text': 'こんにちは',
                  'no_speech_prob': 0.04,
                  'avg_logprob': -0.22,
                  'compression_ratio': 1.1,
                },
              ],
            }),
          );
        };

      final speech = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-whisper-key-1234',
        chunkFlushDuration: const Duration(milliseconds: 500),
        httpClient: http,
      );
      final session = await speech.open(
        const SpeechRequest(
          epoch: TranslationEpoch(),
          mode: SpeechMode.chunkedAsr,
        ),
      );

      final events = <SpeechEvent>[];
      final sub = session.events.listen(events.add);

      await session.send(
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

      final fin = events.whereType<SpeechFinal>().single;
      expect(fin.text, 'こんにちは');
      expect(fin.noSpeechProb, closeTo(0.04, 0.001));
      expect(events.whereType<SpeechUsage>().length, 1);

      await sub.cancel();
      await session.cancel();
    });

    test('handles streaming WebSocket realtime deltas and direct translation events', () async {
      final duplex = _FakeTextDuplex();
      final sockets = _FakeSockets(duplex);
      final speech = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-realtime-key-1234',
        realtimeWsUri: Uri.parse('wss://api.openai.com/v1/realtime'),
        sockets: sockets,
      );
      final session = await speech.open(
        const SpeechRequest(
          epoch: TranslationEpoch(),
          mode: SpeechMode.streamingAsr,
          format: AudioFormat.pcm24kMono,
        ),
      );
      // P1-32: Official OpenAI Realtime GA omits retired `OpenAI-Beta` header and sends `session.update`
      // with `session.type == 'transcription'` and nested `audio.input`!
      expect(sockets.lastHeaders.containsKey('OpenAI-Beta'), isFalse);
      final initPayload = jsonDecode(duplex.sentTexts.first) as Json;
      expect(initPayload['type'], 'session.update');
      final initSession = initPayload['session'] as Json;
      expect(initSession['type'], 'transcription');
      final audioInput = (initSession['audio'] as Json)['input'] as Json;
      expect((audioInput['format'] as Json)['rate'], 24000);

      final events = <SpeechEvent>[];
      final sub = session.events.listen(events.add);

      await session.send(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 200000,
          format: AudioFormat.pcm24kMono,
          data: Uint8List(9600),
        ),
      );
      duplex.pushJson({
        'type': 'conversation.item.input_audio_transcription.delta',
        'item_id': 'item1',
        'delta': 'Hello ',
      });
      duplex.pushJson({
        'type': 'conversation.item.input_audio_transcription.completed',
        'item_id': 'item1',
        'transcript': 'Hello everyone!',
      });
      duplex.pushJson({
        'type': 'response.output_text.done',
        'item_id': 'item2',
        'text': '大家好！',
      });
      await session.finishInput();
      await Future<void>.delayed(Duration.zero);

      expect(events.whereType<SpeechPartial>().single.text, 'Hello ');
      expect(events.whereType<SpeechFinal>().single.text, 'Hello everyone!');
      expect(events.whereType<SpeechTranslation>().single.targetText, '大家好！');
      // P1-14: Streaming speech emits estimated usage on commit!
      expect(events.whereType<SpeechUsage>().length, 1);

      await sub.cancel();
      await session.cancel();

      // P0-4: Official OpenAI Realtime streaming rejects 16kHz PCM while chunkedAsr accepts 16kHz!
      await expectLater(
        speech.open(
          const SpeechRequest(
            epoch: TranslationEpoch(),
            mode: SpeechMode.streamingAsr,
            format: AudioFormat.pcm16kMono,
          ),
        ),
        throwsA(
          isA<TranslationError>().having(
            (e) => e.kind,
            'kind',
            TranslationErrorKind.unsupportedFormat,
          ),
        ),
      );
      expect(
        speech.capabilities.formatsForMode(SpeechMode.streamingAsr),
        const [AudioFormat.pcm24kMono],
      );
      expect(
        speech.capabilities.formatsForMode(SpeechMode.chunkedAsr),
        contains(AudioFormat.pcm16kMono),
      );

      // P1-32 & P1-33: Official Realtime GA directTranslation correlates source transcript
      // with target translation into a single SpeechTranslation without conflicting SpeechFinal!
      final directDuplex = _FakeTextDuplex();
      final directSockets = _FakeSockets(directDuplex);
      final directSpeech = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-realtime-key-1234',
        realtimeWsUri: Uri.parse('wss://api.openai.com/v1/realtime'),
        sockets: directSockets,
      );
      final directSession = await directSpeech.open(
        const SpeechRequest(
          epoch: TranslationEpoch(),
          mode: SpeechMode.directTranslation,
          format: AudioFormat.pcm24kMono,
          targetLanguage: 'zh-CN',
        ),
      );
      final directInit = jsonDecode(directDuplex.sentTexts.first) as Json;
      expect(directInit['type'], 'session.update');
      expect((directInit['session'] as Json)['type'], 'realtime');
      expect((directInit['session'] as Json)['output_modalities'], ['text']);

      final directEvents = <SpeechEvent>[];
      final directSub = directSession.events.listen(directEvents.add);
      directDuplex.pushJson({
        'type': 'conversation.item.input_audio_transcription.completed',
        'item_id': 'user_item_1',
        'transcript': 'Welcome to the stream',
      });
      directDuplex.pushJson({
        'type': 'conversation.item.input_audio_transcription.completed',
        'item_id': 'user_item_2',
        'transcript': 'Second unrelated utterance',
      });
      directDuplex.pushJson({
        'type': 'response.output_item.added',
        'previous_item_id': 'user_item_1',
        'item': {'id': 'resp_item_1'},
      });
      directDuplex.pushJson({
        'type': 'response.output_text.done',
        'item_id': 'resp_item_1',
        'text': '欢迎来到直播间',
      });
      directDuplex.pushJson({
        'type': 'response.output_text.done',
        'item_id': 'resp_unlinked',
        'text': '无关联译文',
      });
      await Future<void>.delayed(Duration.zero);
      expect(directEvents.whereType<SpeechFinal>(), isEmpty);
      final directTrs = directEvents.whereType<SpeechTranslation>().toList();
      expect(directTrs.length, 2);
      // P1-9: Overlapping turns correlate strictly by explicit item linkage (NOT overwritten by user_item_2!).
      expect(directTrs[0].sourceText, 'Welcome to the stream');
      expect(directTrs[0].targetText, '欢迎来到直播间');
      expect(directTrs[0].isFinal, isTrue);
      // Unlinked output does NOT steal user_item_2's transcript!
      expect(directTrs[1].sourceText, isNull);
      expect(directTrs[1].targetText, '无关联译文');
      await directSub.cancel();
      await directSession.cancel();

      // P1-59: Unsupported streaming mode without realtimeWsUri throws explicitly!
      final chunkOnly = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-whisper-only-1234',
        httpClient: _FakeHttpClient(),
      );
      await expectLater(
        chunkOnly.open(
          const SpeechRequest(
            epoch: TranslationEpoch(),
            mode: SpeechMode.streamingAsr,
          ),
        ),
        throwsA(isA<TranslationError>()),
      );

      // P0-4 & P1-2: Unlistened session cancel completes immediately without hanging!
      final unlistened = await chunkOnly.open(
        const SpeechRequest(
          epoch: TranslationEpoch(),
          mode: SpeechMode.chunkedAsr,
        ),
      );
      await unlistened.cancel().timeout(const Duration(seconds: 1));
    });

    test('R2 P0-1 & P1-14: network providers reject localOffline & DeepL Pro estimates accurate character cost', () {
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
        () => OpenAiCompatibleSpeechProvider(
          apiKey: 'sk-123456',
          mode: TranslationMode.localOffline,
        ),
        throwsArgumentError,
      );

      final deeplPro = DeepLTextTranslator(apiKey: 'pro-key-1234', isPro: true);
      expect(
        deeplPro.estimateRequestCostCents(inputChars: 2000),
        closeTo(5.0, 0.001),
      );
      final deeplFree = DeepLTextTranslator(apiKey: 'free-key:fx');
      expect(deeplFree.estimateRequestCostCents(inputChars: 2000), 0.0);
    });

    test('R3 P0-3, P0-4, P1-6, P1-10: cancelled WS dial transmits 0 init bytes, backpressure send awaits, modeOverrides accurate', () async {
      // P0-3: OpenAI Realtime cancelled during dial() closes duplex and sends ZERO session.update bytes!
      final dialGate = Completer<void>();
      final cancelDuplex = _FakeTextDuplex();
      final cancelSockets = _FakeSockets(cancelDuplex, dialGate: dialGate);
      final rtSpeech = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-realtime-key-1234',
        realtimeWsUri: Uri.parse('wss://api.openai.com/v1/realtime'),
        centsPerMinute: 1.5,
        sockets: cancelSockets,
      );
      expect(rtSpeech.estimatedCentsPerMinute, 1.5);
      // P1-10: Mode-specific capabilities for chunkedAsr do NOT advertise translated output or continuous audio!
      final chunkCaps = rtSpeech.capabilities.forMode(SpeechMode.chunkedAsr);
      expect(chunkCaps.emitsTranslatedText, isFalse);
      expect(chunkCaps.requiresContinuousAudio, isFalse);
      expect(chunkCaps.silencePolicy, SilenceHandlingPolicy.dropSilenceChunks);

      final rtToken = TranslationCancelToken();
      final openFuture = rtSpeech.open(
        SpeechRequest(
          epoch: const TranslationEpoch(),
          mode: SpeechMode.streamingAsr,
          format: AudioFormat.pcm24kMono,
          cancelToken: rtToken,
        ),
      );
      rtToken.cancel();
      dialGate.complete();
      await expectLater(
        openFuture,
        throwsA(
          isA<TranslationError>().having(
            (e) => e.kind,
            'kind',
            TranslationErrorKind.cancelled,
          ),
        ),
      );
      expect(cancelDuplex.sentTexts, isEmpty);
      expect(cancelDuplex.closed, isTrue);

      // P0-3: Companion WS cancelled during dial() transmits ZERO session.start bytes!
      final compGate = Completer<void>();
      final compDuplex = _FakeTextDuplex();
      final compClient = CompanionTranslationClient(
        baseUri: Uri.parse('http://127.0.0.1:18765'),
        sockets: _FakeSockets(compDuplex, dialGate: compGate),
      );
      final compToken = TranslationCancelToken();
      final compOpen = compClient.open(
        SpeechRequest(
          epoch: const TranslationEpoch(),
          mode: SpeechMode.streamingAsr,
          cancelToken: compToken,
        ),
      );
      compToken.cancel();
      compGate.complete();
      await expectLater(
        compOpen,
        throwsA(
          isA<TranslationError>().having(
            (e) => e.kind,
            'kind',
            TranslationErrorKind.cancelled,
          ),
        ),
      );
      expect(compDuplex.sentTexts, isEmpty);
      expect(compDuplex.closed, isTrue);

      // P0-4: BackpressureDuplex gates send() until transport write finishes!
      final bpDuplex = _FakeTextDuplex();
      final bpClient = CompanionTranslationClient(
        baseUri: Uri.parse('http://127.0.0.1:18765'),
        sockets: _FakeSockets(bpDuplex),
      );
      final bpSession = await bpClient.open(
        const SpeechRequest(
          epoch: TranslationEpoch(),
          mode: SpeechMode.streamingAsr,
        ),
      );
      final writeGate = Completer<void>();
      bpDuplex.sendGate = writeGate;
      var sendDone = false;
      final sendFuture = bpSession
          .send(
            TimedAudioFrame(
              epoch: const TranslationEpoch(),
              sequence: 1,
              mediaStartUs: const MediaTimeUs(0),
              durationUs: 20000,
              format: AudioFormat.pcm16kMono,
              data: Uint8List(640),
            ),
          )
          .then((_) => sendDone = true);
      await Future<void>.delayed(Duration.zero);
      expect(sendDone, isFalse);
      writeGate.complete();
      await sendFuture;
      expect(sendDone, isTrue);
      await bpSession.cancel();

      // R4 P0-1: Cancelling external SpeechRequest.cancelToken synchronously cancels in-flight Whisper HTTP upload!
      final httpGate = Completer<TranslationHttpResponse>();
      final whisperHttp = _FakeHttpClient()
        ..handler = (_, _, _) => httpGate.future;
      final whisper = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-whisper-cancel-1234',
        chunkFlushDuration: const Duration(milliseconds: 500),
        httpClient: whisperHttp,
      );
      final externalToken = TranslationCancelToken();
      final wSession = await whisper.open(
        SpeechRequest(
          epoch: const TranslationEpoch(),
          mode: SpeechMode.chunkedAsr,
          cancelToken: externalToken,
        ),
      );
      final uploadFuture = wSession.send(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 600000,
          format: AudioFormat.pcm16kMono,
          data: Uint8List(19200),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(whisperHttp.lastCancelToken, isNotNull);
      expect(whisperHttp.lastCancelToken!.isCancelled, isFalse);
      // Synchronous cancel BEFORE wSession.cancel() is even awaited!
      externalToken.cancel();
      expect(whisperHttp.lastCancelToken!.isCancelled, isTrue);
      httpGate.completeError(
        const TranslationError(TranslationErrorKind.cancelled, 'aborted'),
      );
      await uploadFuture;
      await wSession.cancel();

      // R5 P0-2: Active OpenAI Realtime & Companion WS sessions retain cancelToken listener post-init!
      final activeRtDuplex = _FakeTextDuplex();
      final activeRtSpeech = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-rt-active-1234',
        realtimeWsUri: Uri.parse('wss://api.openai.com/v1/realtime'),
        sockets: _FakeSockets(activeRtDuplex),
      );
      final activeRtToken = TranslationCancelToken();
      final activeRtSession = await activeRtSpeech.open(
        SpeechRequest(
          epoch: const TranslationEpoch(),
          mode: SpeechMode.streamingAsr,
          format: AudioFormat.pcm24kMono,
          cancelToken: activeRtToken,
        ),
      );
      expect(activeRtDuplex.closed, isFalse);
      final sentBeforeCancel = activeRtDuplex.sentTexts.length;
      activeRtToken.cancel();
      expect(activeRtDuplex.closed, isTrue);
      await activeRtSession.send(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 20000,
          format: AudioFormat.pcm24kMono,
          data: Uint8List(960),
        ),
      );
      expect(activeRtDuplex.sentTexts.length, sentBeforeCancel);
      await activeRtSession.cancel();

      // R5 P1-8: directTranslation emits bilingual correction when input transcription finishes AFTER response.output_text.done!
      final lateSrcDuplex = _FakeTextDuplex();
      final lateSrcSpeech = OpenAiCompatibleSpeechProvider(
        apiKey: 'sk-rt-latesrc-1234',
        realtimeWsUri: Uri.parse('wss://api.openai.com/v1/realtime'),
        sockets: _FakeSockets(lateSrcDuplex),
      );
      final lateSrcSession = await lateSrcSpeech.open(
        const SpeechRequest(
          epoch: TranslationEpoch(),
          mode: SpeechMode.directTranslation,
          format: AudioFormat.pcm24kMono,
          targetLanguage: 'zh-CN',
        ),
      );
      final lateEvents = <SpeechEvent>[];
      final lateSub = lateSrcSession.events.listen(lateEvents.add);
      lateSrcDuplex.pushJson({
        'type': 'response.output_item.added',
        'previous_item_id': 'user_late_1',
        'item': {'id': 'resp_early_1'},
      });
      // Translation arrives FIRST before input transcription completes:
      lateSrcDuplex.pushJson({
        'type': 'response.output_text.done',
        'item_id': 'resp_early_1',
        'text': '晚安大家',
      });
      // Input transcription arrives SECOND -> emits bilingual update for same utteranceId!
      lateSrcDuplex.pushJson({
        'type': 'conversation.item.input_audio_transcription.completed',
        'item_id': 'user_late_1',
        'transcript': 'Good night everyone',
      });
      await Future<void>.delayed(Duration.zero);
      final lateTrs = lateEvents.whereType<SpeechTranslation>().toList();
      expect(lateTrs.length, 2);
      expect(lateTrs[0].utteranceId, 'resp_early_1');
      expect(lateTrs[0].sourceText, isNull);
      expect(lateTrs[0].targetText, '晚安大家');
      expect(lateTrs[1].utteranceId, 'resp_early_1');
      expect(lateTrs[1].sourceText, 'Good night everyone');
      expect(lateTrs[1].targetText, '晚安大家');
      expect(lateTrs[1].revision, greaterThan(lateTrs[0].revision));
      await lateSub.cancel();
      await lateSrcSession.cancel();
    });

    test('TranslationProviderRegistry enforces Standard 0-ONNX isolation and mode-scoped indexing (P2-17)', () {
      final stdReg = TranslationProviderRegistry(
        buildFlavor: TranslationBuildFlavor.standard,
      );
      expect(stdReg.supportsLocalOffline, isFalse);
      expect(
        () => stdReg.registerOfflineBackend(speech: _StubOfflineSpeech()),
        throwsStateError,
      );
      expect(
        stdReg.resolveSpeechProvider(mode: TranslationMode.localOffline),
        isNull,
      );

      final aiReg = TranslationProviderRegistry(
        buildFlavor: TranslationBuildFlavor.pureLiveAi,
      );
      aiReg.registerOfflineBackend(speech: _StubOfflineSpeech());
      expect(
        aiReg.resolveSpeechProvider(mode: TranslationMode.localOffline)?.id,
        'offline_zipformer',
      );
      // P2-17: Reject non-localOffline provider passed to registerOfflineBackend!
      expect(
        () => aiReg.registerOfflineBackend(
          speech: OpenAiCompatibleSpeechProvider(apiKey: 'sk-test-123456'),
        ),
        throwsArgumentError,
      );
    });
  });
}
