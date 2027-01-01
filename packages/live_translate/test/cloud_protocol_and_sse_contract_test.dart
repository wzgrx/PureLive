import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

const _request = TranslationRequest(
  requestId: 'r',
  epoch: TranslationEpoch(),
  items: [TranslationItem(id: '1', text: 'Hello')],
  targetLanguage: 'zh',
  context: TranslationContext(
    recentSentences: [CommittedSentence(utteranceId: '0', sourceText: 'Hi', translatedText: '嗨')],
  ),
);

void main() {
  late HttpServer server;
  late Uri uri;
  late IoTranslationHttpClient client;
  late TranslationJson posted;
  late Future<void> Function(HttpResponse) respond;
  late Completer<HttpRequest> upgrade;
  late int requests;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    uri = Uri.parse('http://127.0.0.1:${server.port}/v1');
    client = IoTranslationHttpClient();
    upgrade = Completer<HttpRequest>();
    requests = 0;
    server.listen((request) async {
      requests++;
      if (WebSocketTransformer.isUpgradeRequest(request)) return upgrade.complete(request);
      final response = request.response;
      if (request.method == 'GET') {
        response.statusCode = 404;
        await response.close();
        return;
      }
      posted = jsonDecode(await utf8.decoder.bind(request).join()) as TranslationJson;
      response.headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
      response.bufferOutput = false;
      await respond(response);
    });
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
  });

  OpenAiCompatibleTextTranslator translator(OpenAiProviderPreset preset, [String? model, bool stream = true]) =>
      OpenAiCompatibleTextTranslator.fromPreset(
        preset,
        customBaseUri: uri,
        apiKey: 'test',
        model: model,
        enableStreaming: stream,
        httpClient: client,
      );

  void frames(List<String> chunks, [String tail = '']) {
    respond = (response) async {
      for (final chunk in chunks) {
        response.write('data: {"choices":[{"delta":{"content":"$chunk"}}]}\n\n');
      }
      response.write('${tail}data: [DONE]\n\n');
      await response.close();
    };
  }

  test('pinned SSE rejects plain HTTP before sending a request', () async {
    frames([]);
    final pinned = IoTranslationHttpClient(expectedTlsFingerprint: 'ab' * 32);
    addTearDown(() => pinned.close(force: true));
    await expectLater(
      pinned.postJsonSse(uri, {}).drain<void>(),
      throwsA(isA<TranslationError>().having((e) => e.kind, 'kind', TranslationErrorKind.authentication)),
    );
    expect(requests, 0);
  });

  test('realtime timeout closes the connection even if the upgrade arrives late', () async {
    final provider = OpenAiCompatibleSpeechProvider(
      realtimeWsUri: uri.replace(scheme: 'ws'),
      connectTimeout: const Duration(seconds: 1),
      apiKey: 'test',
      httpClient: client,
    );
    const request = SpeechRequest(
      epoch: TranslationEpoch(),
      mode: SpeechMode.streamingAsr,
      format: AudioFormat.pcm24kMono,
    );
    await expectLater(
      provider.open(request),
      throwsA(isA<TranslationError>().having((e) => e.kind, 'kind', TranslationErrorKind.timeout)),
    );
    expect(upgrade.isCompleted, isTrue);
    try {
      final ws = await WebSocketTransformer.upgrade(await upgrade.future);
      addTearDown(ws.close);
      await ws.drain<void>().timeout(const Duration(seconds: 2));
    } on SocketException {
      // The client already reset the pending connection.
    } on HttpException {
      // The client closed before the server could finish the upgrade.
    }
  });

  test('T-01 split UTF-8, multiline data, comments, mixed endings and EOF', () async {
    respond = (response) async {
      for (final byte in utf8.encode(':comment\r\nevent: text\rdata:  中 \r\ndata: 😀\n\ndata:last')) {
        response.add([byte]);
        await response.flush();
      }
      await response.close();
    };
    final events = await client.postJsonSse(uri, {}).toList();
    expect(events.first.event, 'text');
    expect(events.map((e) => e.data), [' 中 \n😀', 'last']);
  });

  test('T-01 stalled stream terminates on idle timeout, token or consumer cancellation', () async {
    respond = (response) async {
      response.write('data: ready\n\n');
      await response.flush();
    };
    for (final kind in [TranslationErrorKind.timeout, TranslationErrorKind.cancelled, null]) {
      final token = TranslationCancelToken();
      final stream = client.postJsonSse(uri, {}, cancelToken: token, idleTimeout: const Duration(seconds: 1));
      final iterator = StreamIterator(stream);
      expect(await iterator.moveNext(), isTrue);
      if (kind == null) {
        await iterator.cancel().timeout(const Duration(seconds: 2));
      } else {
        if (kind == TranslationErrorKind.cancelled) token.cancel();
        await expectLater(iterator.moveNext(), throwsA(isA<TranslationError>().having((e) => e.kind, 'kind', kind)));
      }
    }
  });

  test('T-02 Qwen MT snapshots, deltas, translation memory and streaming usage', () async {
    for (final model in ['qwen-mt-plus', 'qwen-mt-flash', 'qwen-mt-lite']) {
      frames(['你', if (model.endsWith('plus')) '你好' else '好']);
      for (final stream in [true, false]) {
        final provider = translator(OpenAiProviderPreset.qwen, model, stream);
        expect(provider.capabilities.supportsStreaming, stream);
        final events = await provider.translate(_request).toList();
        expect(events.whereType<TranslationResult>().single.translatedText, '你好');
        expect((posted['translation_options']! as TranslationJson)['tm_list'], [
          {'source': 'Hi', 'target': '嗨'},
        ]);
        if (stream) expect(posted['stream_options'], {'include_usage': true});
      }
    }
  });

  const mtContext = TranslationContext(
    roomTitle: 'Finals',
    recentSentences: [CommittedSentence(utteranceId: '0', sourceText: 'Hi', translatedText: '嗨')],
    glossary: {'안녕': '你好', 'Hello': 'こんにちは'},
    builtInSlangEnabled: false,
  );
  const korean = TranslationRequest(
    requestId: 'ko',
    epoch: TranslationEpoch(),
    items: [TranslationItem(id: '1', text: '안녕')],
    sourceLanguage: 'ko',
    targetLanguage: 'zh-CN',
    context: mtContext,
  );

  test('Hunyuan v1 and explicit plain MT stream only the user instruction and clean subtitles', () async {
    frames(['<think>hidden', '</think>[你好]', '<|extra_0|>']);
    for (final provider in [
      translator(OpenAiProviderPreset.llamaServer, 'tencent/Hunyuan-MT-7B'),
      OpenAiCompatibleTextTranslator.fromPreset(
        OpenAiProviderPreset.openai,
        customBaseUri: uri,
        apiKey: 'test',
        model: 'custom',
        plainTextMtMode: true,
        httpClient: client,
      ),
    ]) {
      expect(provider.capabilities.supportsBatch, isFalse);
      expect(provider.capabilities.maxBatchItems, 1);
      final events = await provider.translate(korean).toList();
      expect(posted['messages'], [
        {'role': 'user', 'content': '把下面的文本翻译成中文，不要额外解释。\n\n안녕'},
      ]);
      expect(posted, isNot(contains('chat_template_kwargs')));
      expect(events.whereType<TranslationPartial>().single.text, '[你好]');
      expect(events.whereType<TranslationResult>().single.translatedText, '[你好]');
    }
  });

  test('Hunyuan v1 sends separate English instructions for each non-Chinese item', () async {
    final messages = <Object?>[];
    respond = (response) async {
      messages.add(posted['messages']);
      response.headers.contentType = ContentType.json;
      response.write('{"choices":[{"message":{"content":"<think>hidden</think>[$requests]"}}]}');
      await response.close();
    };
    const request = TranslationRequest(
      requestId: 'en',
      epoch: TranslationEpoch(),
      items: [
        TranslationItem(id: 'a', text: 'Hello'),
        TranslationItem(id: 'b', text: '<|startoftext|>Bye!'),
      ],
      sourceLanguage: 'en',
      targetLanguage: 'ja',
      context: mtContext,
    );
    final provider = translator(OpenAiProviderPreset.openai, 'tencent/Hunyuan-MT-7B', false);
    final events = await provider.translate(request).toList();
    const instruction = 'Translate the following segment into Japanese, without additional explanation.\n\n';
    expect(messages, [
      for (final text in ['Hello', 'Bye!'])
        [
          {'role': 'user', 'content': '$instruction$text'},
        ],
    ]);
    expect(events.whereType<TranslationResult>().map((e) => (e.itemId, e.translatedText)), [
      ('a', '[1]'),
      ('b', '[2]'),
    ]);
  });

  test('HY-MT1.5 and HY-MT3 accept only matched terms', () async {
    frames(['你好']);
    for (final model in ['HY-MT1.5-7B', 'tencent/hy-mt3-7b']) {
      await translator(OpenAiProviderPreset.openai, model).translate(korean).drain<void>();
      expect(posted['messages'], [
        {'role': 'user', 'content': '参考下面的翻译：\n안녕 翻译成 你好\n将以下文本翻译为中文，注意只需要输出翻译后的结果，不要额外解释：\n\n안녕'},
      ]);
    }
  });

  test('T-03 model-specific thinking, temperature and completion limits', () async {
    frames(['OK']);
    await translator(OpenAiProviderPreset.deepseek).translate(_request).drain<void>();
    expect(posted['model'], 'deepseek-flash');
    expect(posted['thinking'], {'type': 'disabled'});
    for (final entry in {'2.5-flash': 'none', '2.5-pro': 'low', '3-flash': 'minimal', '4-flash': 'low'}.entries) {
      await translator(OpenAiProviderPreset.gemini, 'gemini-${entry.key}').translate(_request).drain<void>();
      expect(posted['reasoning_effort'], entry.value);
    }
    await translator(OpenAiProviderPreset.openai, 'gpt-5-mini').translate(_request).drain<void>();
    expect(posted['max_completion_tokens'], 160);
    expect(posted.containsKey('max_tokens'), isFalse);
    expect(posted.containsKey('temperature'), isFalse);
    expect(posted['stream_options'], {'include_usage': true});
  });

  test('T-03 local presets stay free under cloud placement', () async {
    frames(['OK']);
    for (final preset in [OpenAiProviderPreset.llamaServer, OpenAiProviderPreset.ollama]) {
      final provider = OpenAiCompatibleTextTranslator.fromPreset(
        preset,
        customBaseUri: uri,
        modeOverride: TranslationMode.cloudByok,
        httpClient: client,
      );
      expect(provider.mode, TranslationMode.cloudByok);
      expect(provider.estimateRequestCostCents(inputChars: 100), 0);
      final events = await provider.translate(_request).toList();
      expect(events.whereType<TranslationUsage>().single.estimatedCostCents, 0);
    }
  });

  test('T-04 discounted server usage precedes length failure', () async {
    for (final (preset, cache, cost) in [
      (OpenAiProviderPreset.deepseek, '"prompt_cache_hit_tokens":50', 50 * 29.7 + 42),
      (OpenAiProviderPreset.openai, '"prompt_tokens_details":{"cached_tokens":50}', 50 * 22.5 + 60),
    ]) {
      frames(
        ['OK'],
        'data: {"choices":[{"finish_reason":"length"}]}\n\n'
        'data: {"usage":{"prompt_tokens":100,"completion_tokens":1,$cache}}\n\n',
      );
      final events = await translator(preset).translate(_request).toList();
      expect(events.last, isA<TranslationFailure>());
      final usage = events[events.length - 2] as TranslationUsage;
      expect(usage.estimatedCostCents, closeTo(cost / 1000000, 1e-10));
    }
  });

  test('T-04 retry dates, provider durations and failed completion after missing models route', () async {
    final now = DateTime.utc(2026);
    const delay = Duration(seconds: 62);
    expect(parseRetryAfterHeader({'Retry-After': HttpDate.format(now.add(delay))}, now: now), delay);
    expect(parseRetryAfterHeader({'x-ratelimit-reset-requests': '1m2s'}), delay);
    expect(parseRetryAfterHeader({'x-ratelimit-reset-requests': '500ms'}), const Duration(milliseconds: 500));
    for (final status in [429, 503]) {
      final response = TranslationHttpResponse(statusCode: status, body: '', headers: const {'retry-after': '62'});
      expect(mapHttpError(response).retryAfter, delay);
    }
    respond = (response) async {
      response.statusCode = 503;
      await response.close();
    };
    final result = await translator(OpenAiProviderPreset.openai, 'gpt-5-nano').testConnection();
    expect(result.ok, isFalse);
    expect(posted['max_completion_tokens'], 8);
    for (final valid in [false, true]) {
      respond = (response) async {
        response.write(valid ? '{"choices":[{"message":{"content":"OK"}}]}' : '{"choices":[]}');
        await response.close();
      };
      final health = await translator(OpenAiProviderPreset.qwen, 'qwen-mt-plus').testConnection();
      expect(health.ok, valid);
      expect(posted['max_tokens'], 8);
      expect(posted, contains('translation_options'));
    }
  });
}
