import 'dart:async';
import 'dart:convert';

import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/engine/slang_glossary_catalog.dart';
import 'package:live_translate/src/providers/cloud_model_profile.dart';
import 'package:live_translate/src/providers/translation_http.dart';

export 'cloud_model_profile.dart';

part 'openai_compatible_protocol.dart';

/// Built-in presets for OpenAI-compatible chat completion endpoints, including
/// cloud LLM providers and local `llama-server` / Ollama instances.
enum OpenAiProviderPreset {
  /// OpenAI API (`gpt-4o-mini`).
  openai(
    id: 'openai',
    displayName: 'OpenAI',
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-4o-mini',
    requiresApiKey: true,
    mode: TranslationMode.cloudByok,
  ),

  /// DeepSeek API (`deepseek-flash`).
  deepseek(
    id: 'deepseek',
    displayName: 'DeepSeek',
    defaultBaseUrl: 'https://api.deepseek.com/v1',
    defaultModel: 'deepseek-flash',
    requiresApiKey: true,
    mode: TranslationMode.cloudByok,
  ),

  /// OpenCode Go API with DeepSeek V4.1 Flash 1214 (`deepseek-v4.1-flash`).
  opencodeGo(
    id: 'opencode_go',
    displayName: 'OpenCode Go (DeepSeek 1214)',
    defaultBaseUrl: 'https://opencode.ai/zen/go/v1',
    defaultModel: 'deepseek-v4.1-flash',
    requiresApiKey: true,
    mode: TranslationMode.cloudByok,
  ),

  /// OpenCode Go Fast route with DeepSeek V4.1 Flash 1214 Fast (`deepseek-v4.1-flash-fast`).
  opencodeGoFast(
    id: 'opencode_go_fast',
    displayName: 'OpenCode Go 极速 (DeepSeek 1214 Fast)',
    defaultBaseUrl: 'https://opencode.ai/zen/go/v1',
    defaultModel: 'deepseek-v4.1-flash-fast',
    requiresApiKey: true,
    mode: TranslationMode.cloudByok,
  ),

  /// Alibaba DashScope Qwen OpenAI-compatible API (`qwen-plus` / `qwen-mt*`).
  qwen(
    id: 'qwen',
    displayName: '通义千问 (DashScope)',
    defaultBaseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen-plus',
    requiresApiKey: true,
    mode: TranslationMode.cloudByok,
  ),

  /// Google Gemini OpenAI-compatible endpoint (`gemini-2.5-flash`).
  gemini(
    id: 'gemini_openai',
    displayName: 'Gemini (OpenAI 兼容)',
    defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    defaultModel: 'gemini-2.5-flash',
    requiresApiKey: true,
    mode: TranslationMode.cloudByok,
  ),

  /// Local `llama-server` OpenAI-compatible endpoint (`http://127.0.0.1:8080/v1`).
  llamaServer(
    id: 'llama_server',
    displayName: '本机 llama-server',
    defaultBaseUrl: 'http://127.0.0.1:8080/v1',
    defaultModel: 'local-model',
    requiresApiKey: false,
    mode: TranslationMode.companion,
  ),

  /// Local Ollama OpenAI-compatible endpoint (`http://127.0.0.1:11434/v1`).
  ollama(
    id: 'ollama',
    displayName: '本机 Ollama',
    defaultBaseUrl: 'http://127.0.0.1:11434/v1',
    defaultModel: 'qwen2.5:7b',
    requiresApiKey: false,
    mode: TranslationMode.companion,
  );

  new({
    required this.id,
    required this.displayName,
    required this.defaultBaseUrl,
    required this.defaultModel,
    required this.requiresApiKey,
    required this.mode,
  });

  /// Canonical provider identifier.
  final String id;

  /// Human-readable display name.
  final String displayName;

  /// Default base API URL.
  final String defaultBaseUrl;

  /// Default chat/translation model name.
  final String defaultModel;

  /// Whether an API key is required for requests.
  final bool requiresApiKey;

  /// Default translation inference placement mode.
  final TranslationMode mode;
}

/// Result of a live single-sentence streaming latency probe.
final class TranslationProbeLatency {
  /// Creates a streaming latency probe snapshot.
  const new({
    required this.ok,
    required this.ttftMs,
    required this.totalMs,
    this.translatedText = '',
    this.usedStreaming = false,
    this.message = '',
  });

  /// Whether the probe succeeded with non-empty translation output.
  final bool ok;

  /// Time to first content token in milliseconds.
  final int ttftMs;

  /// Total round-trip completion time in milliseconds.
  final int totalMs;

  /// Translated sample sentence returned by the model.
  final String translatedText;

  /// Whether incremental SSE streaming emitted partial tokens.
  final bool usedStreaming;

  /// Diagnostic or error message.
  final String message;
}

/// OpenAI-compatible text translator supporting OpenAI, DeepSeek, OpenCode Go
/// (`deepseek-v4.1-flash` / `deepseek-v4.1-flash-fast`), Qwen (chat & dedicated Qwen-MT),
/// Gemini OpenAI-compatible API, local `llama-server`, and Ollama.
final class OpenAiCompatibleTextTranslator implements CostEstimatingTextTranslator {
  /// Creates an OpenAI-compatible text translator.
  new({
    required this.id,
    required this.displayName,
    required this._baseUri,
    required this.model,
    this.apiKey = '',
    this.mode = TranslationMode.cloudByok,
    this.requiresApiKey = true,
    this.allowPlainTextFallback = false,
    this.enableStreaming = true,
    this.disableThinking = true,
    this.extraHeaders = const {},
    double inputTokenCentsPer1M = 15.0,
    double outputTokenCentsPer1M = 60.0,
    this.userAgent = 'PureLive/6.1 (Flutter; Dart)',
    String? sessionId,
    TranslationHttpClient? httpClient,
  }) : _sessionId = (sessionId != null && sessionId.trim().isNotEmpty)
           ? sessionId.trim()
           : 'purelive-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
       _http = httpClient ?? IoTranslationHttpClient() {
    _profile = resolveCloudModelProfile(
      providerId: id,
      host: _baseUri.host,
      model: model,
      disableThinking: disableThinking,
      isLocalLlamaServer: isLocalLlamaServer,
      isLocalOllama: isLocalOllama,
      fallbackInputCentsPer1M: inputTokenCentsPer1M,
      fallbackOutputCentsPer1M: outputTokenCentsPer1M,
    );
    if (mode == TranslationMode.localOffline) {
      throw ArgumentError.value(
        mode,
        'mode',
        'Network OpenAiCompatibleTextTranslator cannot declare TranslationMode.localOffline',
      );
    }
  }

  /// Creates an instance pre-configured from a built-in [OpenAiProviderPreset].
  factory fromPreset(
    OpenAiProviderPreset preset, {
    String? apiKey,
    Uri? customBaseUri,
    TranslationMode? modeOverride,
    String? model,
    bool allowPlainTextFallback = false,
    bool enableStreaming = true,
    bool disableThinking = true,
    String? sessionId,
    TranslationHttpClient? httpClient,
  }) => OpenAiCompatibleTextTranslator(
    id: preset.id,
    displayName: preset.displayName,
    baseUri: customBaseUri ?? Uri.parse(preset.defaultBaseUrl),
    model: model ?? preset.defaultModel,
    apiKey: apiKey ?? '',
    mode: modeOverride ?? preset.mode,
    requiresApiKey: preset.requiresApiKey,
    allowPlainTextFallback: allowPlainTextFallback,
    enableStreaming: enableStreaming,
    disableThinking: disableThinking,
    inputTokenCentsPer1M: preset == OpenAiProviderPreset.opencodeGoFast ? 30.0 : 15.0,
    outputTokenCentsPer1M: preset == OpenAiProviderPreset.opencodeGoFast ? 120.0 : 60.0,
    sessionId: sessionId,
    httpClient: httpClient,
  );

  @override
  final String id;

  @override
  final String displayName;

  @override
  final TranslationMode mode;

  final Uri _baseUri;
  final String _sessionId;

  /// Configured model identifier.
  final String model;

  /// Optional bearer API key.
  final String apiKey;

  /// Whether requests reject missing [apiKey].
  final bool requiresApiKey;

  /// Whether single-item plain-text fallback is permitted if JSON parsing fails.
  final bool allowPlainTextFallback;

  /// Whether single-item requests use SSE streaming (`stream: true`) for minimal TTFT.
  final bool enableStreaming;

  /// Whether reasoning/thinking tokens are suppressed for real-time translation latency.
  final bool disableThinking;

  /// HTTP `User-Agent` header sent to OpenAI-compatible gateways.
  final String userAgent;

  /// Optional additional HTTP headers.
  final Map<String, String> extraHeaders;

  /// Input token cost estimate in cents per 1M tokens.
  double get inputTokenCentsPer1M => _profile.inputTokenCentsPer1M;

  /// Output token cost estimate in cents per 1M tokens.
  double get outputTokenCentsPer1M => _profile.outputTokenCentsPer1M;
  late final CloudModelProfile _profile;
  final TranslationHttpClient _http;

  /// Whether [model] uses DashScope's dedicated Qwen-MT request schema.
  bool get isQwenMtModel => _profile.isQwenMt;

  /// Whether this translator targets OpenCode Go (`opencode.ai`).
  bool get isOpenCodeGo =>
      id == 'opencode_go' ||
      id == 'opencode_go_fast' ||
      _baseUri.host.toLowerCase() == 'opencode.ai' ||
      _baseUri.host.toLowerCase().endsWith('.opencode.ai');

  /// Whether this translator targets a local `llama-server` / loopback non-Ollama host.
  bool get isLocalLlamaServer => id == 'llama_server' || (!requiresApiKey && isLoopbackUri(_baseUri) && id != 'ollama');

  /// Whether this translator targets a local Ollama instance.
  bool get isLocalOllama => id == 'ollama';

  /// Stable session identifier used for gateway KV-cache routing (`x-opencode-session`).
  String get sessionId => _sessionId;

  /// Best-effort TCP/TLS connection prewarm before the first live utterance arrives.
  Future<void> warmUp() async {
    final http = _http;
    if (http is! StreamingTranslationHttpClient) return;
    await http.warmUp(joinApiPath(_baseUri, '/models'), headers: _buildHeaders());
  }

  /// Probes real single-sentence streaming translation latency (TTFT and total ms).
  Future<TranslationProbeLatency> probeStreamingLatency({
    String sampleText = 'Hello everyone, welcome to the live stream!',
    String targetLanguage = 'zh-CN',
    TranslationCancelToken? cancelToken,
  }) async {
    final sw = Stopwatch()..start();
    int? ttftMs;
    var usedStreaming = false;
    String? finalText;
    String? errorMsg;

    final req = TranslationRequest(
      requestId: 'probe_${DateTime.now().microsecondsSinceEpoch}',
      epoch: const TranslationEpoch(sessionGeneration: 1),
      items: [TranslationItem(id: 'probe', text: sampleText)],
      targetLanguage: targetLanguage,
      maxTokens: 64,
      cancelToken: cancelToken,
    );

    await for (final ev in translate(req)) {
      switch (ev) {
        case TranslationPartial():
          if (ev.text.trim().isNotEmpty) {
            usedStreaming = true;
            ttftMs ??= sw.elapsedMilliseconds;
          }
        case TranslationResult():
          ttftMs ??= sw.elapsedMilliseconds;
          finalText = ev.translatedText.trim();
        case TranslationFailure():
          errorMsg = ev.error.message;
        case TranslationUsage():
          break;
      }
    }
    sw.stop();

    if (finalText != null && finalText.isNotEmpty) {
      return TranslationProbeLatency(
        ok: true,
        ttftMs: ttftMs ?? sw.elapsedMilliseconds,
        totalMs: sw.elapsedMilliseconds,
        translatedText: finalText,
        usedStreaming: usedStreaming,
        message: '首字 ${ttftMs ?? sw.elapsedMilliseconds} ms · 整句 ${sw.elapsedMilliseconds} ms',
      );
    }
    return TranslationProbeLatency(
      ok: false,
      ttftMs: 0,
      totalMs: sw.elapsedMilliseconds,
      usedStreaming: usedStreaming,
      message: errorMsg ?? '未返回有效译文',
    );
  }

  @override
  double estimateRequestCostCents({required int inputChars, int itemCount = 1}) {
    if (mode != TranslationMode.cloudByok || inputChars <= 0) return 0;
    final items = itemCount < 1 ? 1 : itemCount;
    final estInTokens = (inputChars * 0.75).ceil() + 80 * items;
    final estOutTokens = (inputChars * 0.85).ceil();
    return (estInTokens * inputTokenCentsPer1M + estOutTokens * outputTokenCentsPer1M) / 1000000.0;
  }

  @override
  TextCapabilities get capabilities => TextCapabilities(
    supportsStreaming: enableStreaming,
    supportsBatch: !isQwenMtModel,
    supportsContextWindow: true,
    supportsGlossary: true,
    maxBatchItems: isQwenMtModel ? 1 : 16,
  );

  Map<String, String> _buildHeaders({String? roomId}) {
    final sessionHeader = (roomId != null && roomId.trim().isNotEmpty)
        ? '$_sessionId-${roomId.trim().replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_')}'
        : _sessionId;
    return {
      'Accept': 'application/json',
      'User-Agent': userAgent,
      if (apiKey.trim().isNotEmpty) 'Authorization': 'Bearer ${apiKey.trim()}',
      if (isOpenCodeGo) 'x-opencode-session': sessionHeader,
      ...extraHeaders,
    };
  }

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    if (request.items.isEmpty) return;
    if (request.cancelToken?.isCancelled ?? false) return;
    if (requiresApiKey && apiKey.trim().isEmpty) {
      yield TranslationFailure(
        requestId: request.requestId,
        error: const TranslationError(TranslationErrorKind.authentication, '未配置 API Key，请先在设置中填写密钥'),
      );
      return;
    }

    try {
      if (isQwenMtModel) {
        await for (final event in _translateQwenMt(request)) {
          yield event;
        }
        return;
      }

      if (enableStreaming && request.items.length == 1 && _http is StreamingTranslationHttpClient) {
        await for (final event in _translateSingleStreaming(request, _http)) {
          yield event;
        }
        return;
      }

      final payload = _payload(buildMessages(request), maxTokens: request.maxTokens);

      final resp = await _http.postJson(
        joinApiPath(_baseUri, '/chat/completions'),
        payload,
        headers: _buildHeaders(roomId: request.context.roomId),
        cancelToken: request.cancelToken,
      );
      if (request.cancelToken?.isCancelled ?? false) return;
      if (!resp.isSuccess) {
        yield TranslationFailure(requestId: request.requestId, error: mapHttpError(resp));
        return;
      }

      final decoded = jsonDecode(resp.body);
      if (decoded is! TranslationJson) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(TranslationErrorKind.protocol, '翻译响应格式无效'),
        );
        return;
      }

      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty || choices.first is! TranslationJson) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(TranslationErrorKind.protocol, '翻译响应缺少 choices 字段'),
        );
        return;
      }
      final message = (choices.first as TranslationJson)['message'];
      final content = message is TranslationJson ? safeJsonString(message['content']) : null;
      if (content == null || content.trim().isEmpty) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(TranslationErrorKind.protocol, '翻译响应内容为空'),
        );
        return;
      }

      yield _buildUsageEvent(decoded['usage'], request: request, outputText: content);

      final parsed = parseStructuredTranslations(
        content,
        request.items,
        allowPlainTextFallback: allowPlainTextFallback,
      );
      if (parsed == null || parsed.isEmpty) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(TranslationErrorKind.protocol, '结构化翻译响应缺失或格式不符合契约'),
        );
        return;
      }

      var emittedCount = 0;
      for (final item in request.items) {
        final translated = parsed[item.id];
        if (translated != null && translated.isNotEmpty) {
          emittedCount++;
          yield TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: translated);
        }
      }
      if (emittedCount < request.items.length) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: TranslationError(TranslationErrorKind.protocol, '批量翻译响应不完整 ($emittedCount/${request.items.length})'),
        );
      }
    } on TranslationError catch (e) {
      yield TranslationFailure(requestId: request.requestId, error: e);
    } on FormatException catch (e) {
      yield TranslationFailure(
        requestId: request.requestId,
        error: TranslationError(TranslationErrorKind.protocol, 'JSON 解析失败: ${e.message}'),
      );
    }
  }

  Stream<TranslationEvent> _translateSingleStreaming(
    TranslationRequest request,
    StreamingTranslationHttpClient streamingHttp,
  ) async* {
    final item = request.items.first;
    final payload = _payload(buildSingleStreamingMessages(request), stream: true, maxTokens: request.maxTokens ?? 160);
    final frames = streamingHttp.postJsonSse(
      joinApiPath(_baseUri, '/chat/completions'),
      payload,
      headers: _buildHeaders(roomId: request.context.roomId),
      cancelToken: request.cancelToken,
    );
    yield* _consumeSse(request, item, frames);
  }

  /// Builds a cacheable system prompt and a single plain-text translation input.
  static List<TranslationJson> buildSingleStreamingMessages(TranslationRequest request) =>
      _buildMessages(request, single: true);

  Stream<TranslationEvent> _translateQwenMt(TranslationRequest request) async* {
    final uri = joinApiPath(_baseUri, '/chat/completions');
    final streamingHttp = enableStreaming && _http is StreamingTranslationHttpClient ? _http : null;
    final headers = _buildHeaders(roomId: request.context.roomId);
    if (streamingHttp != null) headers['X-DashScope-SSE'] = 'enable';

    for (final item in request.items) {
      if (request.cancelToken?.isCancelled ?? false) return;
      final payload = <String, Object?>{
        'model': model,
        if (streamingHttp != null) ..._streamOptions,
        'messages': [
          {'role': 'user', 'content': item.text},
        ],
        'translation_options': _qwenOptions(request, item),
      };
      if (streamingHttp != null) {
        final frames = streamingHttp.postJsonSse(uri, payload, headers: headers, cancelToken: request.cancelToken);
        yield* _consumeSse(request, item, frames);
        continue;
      }

      final resp = await _http.postJson(uri, payload, headers: headers, cancelToken: request.cancelToken);
      if (request.cancelToken?.isCancelled ?? false) return;
      if (!resp.isSuccess) throw mapHttpError(resp);
      if (resp.headers['content-type']?.toLowerCase().contains('text/event-stream') ?? false) {
        yield* _consumeSse(request, item, _bufferedSse(resp.body));
        continue;
      }

      final decoded = jsonDecode(resp.body);
      if (decoded is! TranslationJson) {
        throw const TranslationError(TranslationErrorKind.protocol, 'Qwen-MT 响应格式无效');
      }
      final choices = decoded['choices'];
      final message = choices is List && choices.isNotEmpty && choices.first is TranslationJson
          ? (choices.first as TranslationJson)['message']
          : null;
      final content = message is TranslationJson ? safeJsonString(message['content'])?.trim() : null;
      if (content == null || content.isEmpty) {
        throw const TranslationError(TranslationErrorKind.protocol, 'Qwen-MT 响应内容为空');
      }
      yield _buildUsageEvent(decoded['usage'], request: request, outputText: content, item: item);
      yield TranslationResult(requestId: request.requestId, itemId: item.id, translatedText: content);
    }
  }

  TranslationUsage _buildUsageEvent(
    Object? rawUsage, {
    required TranslationRequest request,
    required String outputText,
    TranslationItem? item,
  }) {
    final inputChars = item?.text.runes.length ?? request.items.fold<int>(0, (a, e) => a + e.text.runes.length);
    if (rawUsage is TranslationJson) {
      final inTok = safeJsonInt(rawUsage['prompt_tokens']);
      final outTok = safeJsonInt(rawUsage['completion_tokens']);
      if (inTok != null && outTok != null && inTok >= 0 && outTok >= 0) {
        final details = rawUsage['prompt_tokens_details'];
        final hits =
            safeJsonInt(rawUsage['prompt_cache_hit_tokens']) ??
            (details is TranslationJson ? safeJsonInt(details['cached_tokens']) : null);
        final cached = (hits ?? 0).clamp(0, inTok);
        final promptCost = (inTok - cached) * inputTokenCentsPer1M + cached * _profile.cachedInputTokenCentsPer1M;
        final costCents = mode == TranslationMode.cloudByok
            ? (promptCost + outTok * outputTokenCentsPer1M) / 1000000.0
            : 0.0;
        return TranslationUsage(
          inputChars: inputChars,
          inputTokens: inTok,
          outputTokens: outTok,
          estimatedCostCents: costCents,
          isServerConfirmed: true,
        );
      }
    }
    final estInTokens = (inputChars * 0.75).ceil() + 80;
    final estOutTokens = (outputText.runes.length * 0.75).ceil();
    final estCost = mode == TranslationMode.cloudByok
        ? (estInTokens * inputTokenCentsPer1M + estOutTokens * outputTokenCentsPer1M) / 1000000.0
        : 0.0;
    return TranslationUsage(
      inputChars: inputChars,
      inputTokens: estInTokens,
      outputTokens: estOutTokens,
      estimatedCostCents: estCost,
    );
  }

  /// Builds prompt messages with untrusted data isolation, 3–5 sentence context window,
  /// optional room metadata, and resolved glossary terms.
  static List<TranslationJson> buildMessages(TranslationRequest request) => _buildMessages(request, single: false);

  /// Strict structured JSON translation parser.
  static Map<String, String>? parseStructuredTranslations(
    String rawContent,
    List<TranslationItem> items, {
    bool allowPlainTextFallback = false,
  }) {
    var text = rawContent.trim();
    if (text.isEmpty) return null;

    final fenceMatch = RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$', caseSensitive: false).firstMatch(text);
    if (fenceMatch != null) text = fenceMatch.group(1)!.trim();

    final requestedIds = {for (final item in items) item.id};

    try {
      final decoded = jsonDecode(text);
      final out = <String, String>{};
      if (decoded is TranslationJson) {
        final list = decoded['translations'] ?? decoded['items'];
        if (list is List) {
          for (final row in list) {
            if (row is! TranslationJson) continue;
            final id = safeJsonString(row['id']);
            final val =
                (safeJsonString(row['text']) ?? safeJsonString(row['translation']) ?? safeJsonString(row['translated']))
                    ?.trim();
            if (id != null && requestedIds.contains(id) && val != null && val.isNotEmpty) {
              out[id] = val;
            }
          }
          return out.isEmpty ? null : out;
        }
        for (final item in items) {
          final v = safeJsonString(decoded[item.id])?.trim();
          if (v != null && v.isNotEmpty) out[item.id] = v;
        }
        return out.isEmpty ? null : out;
      } else if (decoded is List) {
        for (final row in decoded) {
          if (row is! TranslationJson) continue;
          final id = safeJsonString(row['id']);
          final val =
              (safeJsonString(row['text']) ?? safeJsonString(row['translation']) ?? safeJsonString(row['translated']))
                  ?.trim();
          if (id != null && requestedIds.contains(id) && val != null && val.isNotEmpty) {
            out[id] = val;
          }
        }
        return out.isEmpty ? null : out;
      }
      return null;
    } on FormatException {
      if (allowPlainTextFallback && items.length == 1 && !text.startsWith('{') && !text.startsWith('[')) {
        return {items.first.id: text};
      }
      return null;
    }
  }

  @override
  Future<ProviderHealthResult> testConnection() async {
    if (requiresApiKey && apiKey.trim().isEmpty) {
      return const ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        message: '未配置 API Key',
        errorKind: TranslationErrorKind.authentication,
      );
    }

    try {
      var resp = await _http.get(
        joinApiPath(_baseUri, '/models'),
        headers: _buildHeaders(),
        timeout: const Duration(seconds: 10),
      );
      final models = <String>[];
      try {
        final decoded = jsonDecode(resp.body);
        if (resp.isSuccess && decoded is TranslationJson && decoded['data'] is List) {
          for (final m in (decoded['data']! as List).take(50)) {
            if (m is TranslationJson) {
              final idStr = safeJsonString(m['id']);
              if (idStr != null && idStr.isNotEmpty) models.add(idStr);
            }
          }
        }
      } on FormatException {
        // Local servers may return simplified /models payloads.
      }

      if (resp.statusCode == 404 || resp.statusCode == 405 || (resp.isSuccess && models.isEmpty)) {
        final payload = _payload([
          {'role': 'user', 'content': 'Hello'},
        ], maxTokens: 8);
        if (isQwenMtModel) payload['translation_options'] = {'source_lang': 'English', 'target_lang': 'Chinese'};
        final localCatalog = resp.isSuccess && (isLocalLlamaServer || isLocalOllama);
        resp = await _http.postJson(
          joinApiPath(_baseUri, '/chat/completions'),
          payload,
          headers: _buildHeaders(),
          timeout: const Duration(seconds: 10),
        );
        if (resp.isSuccess) {
          final decoded = jsonDecode(resp.body);
          if (decoded is! TranslationJson || decoded['error'] != null) {
            throw const TranslationError(TranslationErrorKind.protocol, '翻译响应格式无效');
          }
          // Some local servers return their empty model catalog on both routes.
          final data = decoded['data'];
          final catalogOnly = localCatalog && data is List && data.isEmpty;
          if (!catalogOnly) {
            final choices = decoded['choices'];
            final message = choices is List && choices.isNotEmpty && choices.first is TranslationJson
                ? (choices.first as TranslationJson)['message']
                : null;
            final text = message is TranslationJson ? safeJsonString(message['content']) : null;
            if (text == null || text.trim().isEmpty) {
              throw const TranslationError(TranslationErrorKind.protocol, '翻译响应内容为空');
            }
          }
        }
      }
      if (!resp.isSuccess) {
        final err = mapHttpError(resp);
        final authed = err.kind != TranslationErrorKind.authentication && err.kind != TranslationErrorKind.permission;
        return ProviderHealthResult(
          ok: false,
          authenticated: authed,
          latencyMs: resp.latencyMs,
          message: err.message,
          errorKind: err.kind,
        );
      }

      return ProviderHealthResult(
        ok: true,
        authenticated: true,
        latencyMs: resp.latencyMs,
        availableModels: List.unmodifiable(models),
        message: '鉴权通过 · 延迟 ${resp.latencyMs} ms',
      );
    } on FormatException {
      return const ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        errorKind: TranslationErrorKind.protocol,
      );
    } on TranslationError catch (e) {
      return ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: e.message, errorKind: e.kind);
    }
  }
}
