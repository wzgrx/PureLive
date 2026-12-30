import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_sync_isolation.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/providers/translation_http.dart';

part 'companion_speech_session.dart';

/// Parsed response from Companion `GET /v1/health`.
final class CompanionHealthStatus {
  /// Creates a health status response.
  const new({
    required this.ok,
    required this.latencyMs,
    this.version = '',
    this.accelerator = 'cpu',
    this.requiresPairing = false,
  });

  /// Whether Companion reported healthy/ready status affirmatively.
  final bool ok;

  /// Measured latency in milliseconds.
  final int latencyMs;

  /// Companion server version string.
  final String version;

  /// Reported compute accelerator (`cpu`, `cuda`, `metal`, etc.).
  final String accelerator;

  /// Whether pairing token authentication is required.
  final bool requiresPairing;
}

/// Parsed response from Companion `GET /v1/capabilities`.
final class CompanionCapabilitiesPayload {
  /// Creates a Companion capabilities payload.
  const new({required this.speech, required this.text, this.serverVersion = '', this.accelerator = 'cpu'});

  /// Negotiated speech capabilities.
  final SpeechCapabilities speech;

  /// Negotiated text capabilities.
  final TextCapabilities text;

  /// Companion server version string.
  final String serverVersion;

  /// Reported compute accelerator.
  final String accelerator;
}

/// PureLive Translate Companion client implementing:
/// - `GET /v1/health`
/// - `GET /v1/capabilities`
/// - `GET /v1/models`
/// - `POST /v1/translate`
/// - `WS /v1/speech`
final class CompanionTranslationClient implements SpeechProvider {
  /// Creates a Companion translation client.
  new({
    Uri? baseUri,
    this.id = 'companion',
    this.displayName = '局域网翻译主机 (Companion)',
    this.pairingToken = '',
    this.tlsFingerprint = '',
    this.allowInsecureLanHttp = false,
    this.connectTimeout = const Duration(seconds: 10),
    TranslationHttpClient? httpClient,
    this._sockets,
  }) : baseUri = baseUri ?? Uri.parse('http://127.0.0.1:18765'),
       _http = httpClient ?? IoTranslationHttpClient(expectedTlsFingerprint: tlsFingerprint);

  @override
  final String id;

  @override
  final String displayName;

  @override
  TranslationMode get mode => TranslationMode.companion;

  /// Base HTTP/HTTPS URI of the Companion host.
  final Uri baseUri;

  /// Local pairing token (mandatory for non-loopback LAN hosts).
  final String pairingToken;

  /// Optional pinned peer TLS certificate SHA-256 hex digest.
  final String tlsFingerprint;

  /// Explicit opt-in permitting non-TLS HTTP over LAN (defaults to false).
  final bool allowInsecureLanHttp;

  /// WebSocket dial timeout.
  final Duration connectTimeout;
  final TranslationHttpClient _http;
  final TranslationSocketDialer? _sockets;

  SpeechCapabilities _speechCapabilities = const SpeechCapabilities(
    modes: {SpeechMode.streamingAsr, SpeechMode.chunkedAsr},
    acceptedFormats: [AudioFormat.pcm16kMono],
    supportsInterim: true,
    supportsNativeFinal: true,
    silencePolicy: SilenceHandlingPolicy.sendExplicitEndOfSpeech,
    providesNoSpeechProb: true,
    providesAvgLogProb: true,
  );

  TextCapabilities _textCapabilities = const TextCapabilities(supportsContextWindow: true, supportsGlossary: true);

  @override
  SpeechCapabilities get capabilities => _speechCapabilities;

  /// Latest text translation capabilities advertised by Companion.
  TextCapabilities get textCapabilities => _textCapabilities;

  /// Returns a [TextTranslator] view backed by this Companion client.
  TextTranslator asTextTranslator() => _CompanionTextAdapter(this);

  /// Returns this client as a [SpeechProvider].
  SpeechProvider asSpeechProvider() => this;

  void _validateConnectionPolicy({bool pairing = false}) {
    if (isLoopbackUri(baseUri)) return;
    if (!pairing && pairingToken.trim().isEmpty) {
      throw const TranslationError(TranslationErrorKind.authentication, '局域网翻译主机必须配置配对令牌 (pairingToken)');
    }
    if (!allowInsecureLanHttp && baseUri.scheme.toLowerCase() != 'https') {
      throw const TranslationError(TranslationErrorKind.permission, '局域网访问必须启用 HTTPS/WSS 加密传输');
    }
  }

  Map<String, String> _headers() => {
    'Accept': 'application/json',
    if (pairingToken.trim().isNotEmpty) 'Authorization': 'Bearer ${pairingToken.trim()}',
  };

  /// Exchanges a one-time pairing code without sending an existing bearer token.
  Future<({String token, String tlsFingerprint})> exchangePairingCode({
    required String pairingCode,
    TranslationCancelToken? cancelToken,
  }) async {
    _validateConnectionPolicy(pairing: true);
    final response = await _http.postJson(
      joinApiPath(baseUri, '/v1/pair'),
      {'code': pairingCode.trim()},
      cancelToken: cancelToken,
      timeout: connectTimeout,
    );
    if (!response.isSuccess) throw mapHttpError(response);
    try {
      final data = jsonDecode(response.body);
      if (data is TranslationJson) {
        final token = data['token'];
        if (token is String && token.trim().isNotEmpty) {
          return (token: token.trim(), tlsFingerprint: safeJsonString(data['tls_fingerprint'])?.trim() ?? '');
        }
      }
      throw const TranslationError(TranslationErrorKind.authentication, 'Companion 未返回配对令牌');
    } on FormatException {
      throw const TranslationError(TranslationErrorKind.protocol, 'Companion 配对响应格式无效');
    }
  }

  /// Probes `GET /v1/health`.
  Future<CompanionHealthStatus> fetchHealth({TranslationCancelToken? cancelToken}) async {
    _validateConnectionPolicy();
    final resp = await _http.get(
      joinApiPath(baseUri, '/v1/health'),
      headers: _headers(),
      cancelToken: cancelToken,
      timeout: const Duration(seconds: 8),
    );
    if (!resp.isSuccess) throw mapHttpError(resp);
    final decoded = jsonDecode(resp.body);
    if (decoded is! TranslationJson) {
      throw const TranslationError(TranslationErrorKind.protocol, 'Companion /v1/health 响应格式无效');
    }
    final okField = decoded['ok'];
    final statusStr = safeJsonString(decoded['status'])?.toLowerCase();
    final isHealthy = okField != false && (okField == true || statusStr == 'ok' || statusStr == 'healthy');
    return CompanionHealthStatus(
      ok: isHealthy,
      latencyMs: resp.latencyMs,
      version: safeJsonString(decoded['version']) ?? '',
      accelerator: safeJsonString(decoded['accelerator']) ?? 'cpu',
      requiresPairing: decoded['requires_pairing'] == true,
    );
  }

  /// Fetches `GET /v1/capabilities` and updates negotiated local capability caches.
  Future<CompanionCapabilitiesPayload> fetchCapabilities({TranslationCancelToken? cancelToken}) async {
    _validateConnectionPolicy();
    final resp = await _http.get(
      joinApiPath(baseUri, '/v1/capabilities'),
      headers: _headers(),
      cancelToken: cancelToken,
      timeout: const Duration(seconds: 8),
    );
    if (!resp.isSuccess) throw mapHttpError(resp);
    final decoded = jsonDecode(resp.body);
    if (decoded is! TranslationJson) {
      throw const TranslationError(TranslationErrorKind.protocol, 'Companion /v1/capabilities 响应格式无效');
    }

    final speechRaw = decoded['speech'];
    final textRaw = decoded['text'];
    final modes = <SpeechMode>{};
    if (speechRaw is TranslationJson && speechRaw['modes'] is List) {
      for (final m in speechRaw['modes']! as List) {
        final name = safeJsonString(m);
        final parsed = name == null ? null : SpeechMode.values.asNameMap()[name];
        if (parsed != null) modes.add(parsed);
      }
    }
    if (modes.isEmpty) modes.add(SpeechMode.streamingAsr);

    final sampleRates = <int>[];
    if (speechRaw is TranslationJson && speechRaw['sample_rates'] is List) {
      for (final rawSr in speechRaw['sample_rates']! as List) {
        final sr = safeJsonInt(rawSr);
        if (sr != null && sr > 0) sampleRates.add(sr);
      }
    }
    final formats = [
      for (final sr in (sampleRates.isEmpty ? const [16000] : sampleRates))
        AudioFormat(encoding: AudioEncoding.pcmS16le, sampleRate: sr, channels: 1),
    ];

    final speechCaps = SpeechCapabilities(
      modes: modes,
      acceptedFormats: formats,
      emitsSourceText: speechRaw is! TranslationJson || speechRaw['emits_source_text'] != false,
      emitsTranslatedText: speechRaw is TranslationJson && speechRaw['emits_translated_text'] == true,
      supportsInterim: speechRaw is! TranslationJson || speechRaw['supports_interim'] != false,
      supportsNativeFinal: speechRaw is! TranslationJson || speechRaw['supports_native_final'] == true,
      requiresContinuousAudio: speechRaw is TranslationJson && speechRaw['requires_continuous_audio'] == true,
      providesNoSpeechProb: speechRaw is TranslationJson && speechRaw['provides_no_speech_prob'] == true,
      providesAvgLogProb: speechRaw is TranslationJson && speechRaw['provides_avg_logprob'] == true,
      silencePolicy: speechRaw is TranslationJson && speechRaw['requires_continuous_audio'] == true
          ? SilenceHandlingPolicy.preserveSilenceContext
          : SilenceHandlingPolicy.sendExplicitEndOfSpeech,
    );

    final textCaps = TextCapabilities(
      supportsBatch: textRaw is! TranslationJson || textRaw['supports_batch'] != false,
      supportsContextWindow: textRaw is! TranslationJson || textRaw['supports_context_window'] != false,
      supportsGlossary: textRaw is! TranslationJson || textRaw['supports_glossary'] != false,
      maxBatchItems: textRaw is TranslationJson ? (safeJsonInt(textRaw['max_batch_items']) ?? 16) : 16,
      maxBatchChars: textRaw is TranslationJson ? (safeJsonInt(textRaw['max_batch_chars']) ?? 2000) : 2000,
    );

    _speechCapabilities = speechCaps;
    _textCapabilities = textCaps;

    return CompanionCapabilitiesPayload(
      speech: speechCaps,
      text: textCaps,
      serverVersion: safeJsonString(decoded['version']) ?? '',
      accelerator: safeJsonString(decoded['accelerator']) ?? 'cpu',
    );
  }

  /// Fetches `GET /v1/models`.
  Future<List<String>> fetchModels({TranslationCancelToken? cancelToken}) async {
    _validateConnectionPolicy();
    final resp = await _http.get(
      joinApiPath(baseUri, '/v1/models'),
      headers: _headers(),
      cancelToken: cancelToken,
      timeout: const Duration(seconds: 8),
    );
    if (!resp.isSuccess) throw mapHttpError(resp);
    final decoded = jsonDecode(resp.body);
    if (decoded is! TranslationJson || decoded['models'] is! List) return const [];
    final out = <String>[];
    for (final item in decoded['models']! as List) {
      if (item is String && item.isNotEmpty) {
        out.add(item);
      } else if (item is TranslationJson) {
        final idStr = safeJsonString(item['id']);
        if (idStr != null && idStr.isNotEmpty) out.add(idStr);
      }
    }
    return List.unmodifiable(out);
  }

  /// Translates items via `POST /v1/translate`.
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    if (request.items.isEmpty) return;
    if (request.cancelToken?.isCancelled ?? false) return;
    try {
      _validateConnectionPolicy();
    } on TranslationError catch (e) {
      yield TranslationFailure(requestId: request.requestId, error: e);
      return;
    }

    final recent = request.context.recentSentences;
    final tail = recent.length > 5 ? recent.sublist(recent.length - 5) : recent;

    final body = <String, Object?>{
      'request_id': request.requestId,
      'source_language': request.sourceLanguage,
      'target_language': request.targetLanguage,
      'items': [
        for (final item in request.items) {'id': item.id, 'text': item.text},
      ],
      'context': {
        if (request.context.roomTitle.isNotEmpty) 'room_title': request.context.roomTitle,
        if (request.context.streamerName.isNotEmpty) 'streamer_name': request.context.streamerName,
        'recent': [
          for (final s in tail) {'source': s.sourceText, 'target': s.translatedText},
        ],
        'glossary': request.context.glossary,
      },
    };

    try {
      final resp = await _http.postJson(
        joinApiPath(baseUri, '/v1/translate'),
        body,
        headers: _headers(),
        cancelToken: request.cancelToken,
      );
      if (request.cancelToken?.isCancelled ?? false) return;
      if (!resp.isSuccess) {
        yield TranslationFailure(requestId: request.requestId, error: mapHttpError(resp));
        return;
      }

      final decoded = jsonDecode(resp.body);
      if (decoded is! TranslationJson || decoded['translations'] is! List) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(TranslationErrorKind.protocol, 'Companion /v1/translate 响应格式无效'),
        );
        return;
      }

      for (final row in decoded['translations']! as List) {
        if (row is! TranslationJson) continue;
        final itemId = safeJsonString(row['id']) ?? '';
        final text = safeJsonString(row['text'])?.trim() ?? '';
        if (itemId.isEmpty || text.isEmpty) continue;
        yield TranslationResult(
          requestId: request.requestId,
          itemId: itemId,
          translatedText: text,
          detectedSourceLanguage: safeJsonString(row['detected_language']) ?? '',
        );
      }
    } on TranslationError catch (e) {
      yield TranslationFailure(requestId: request.requestId, error: e);
    } on FormatException catch (e) {
      yield TranslationFailure(
        requestId: request.requestId,
        error: TranslationError(TranslationErrorKind.protocol, 'Companion JSON 解析失败: ${e.message}'),
      );
    }
  }

  /// Opens a streaming speech session over `WS /v1/speech`.
  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    _validateConnectionPolicy();
    final cancelToken = request.cancelToken;
    if (cancelToken != null && cancelToken.isCancelled) {
      throw const TranslationError(TranslationErrorKind.cancelled, 'Companion 语音会话启动已取消');
    }
    if (!_speechCapabilities.modes.contains(request.mode) ||
        !_speechCapabilities.formatsForMode(request.mode).contains(request.format)) {
      throw const TranslationError(TranslationErrorKind.unsupportedFormat, 'Companion 不支持请求的语音模式或音频格式');
    }
    final wsScheme = baseUri.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = joinApiPath(baseUri, '/v1/speech').replace(scheme: wsScheme);

    TranslationSocketDuplex? duplex;
    final cancelled = Completer<TranslationSocketDuplex>();
    void onCancelled() {
      if (!cancelled.isCompleted) {
        cancelled.completeError(const TranslationError(TranslationErrorKind.cancelled, 'Companion 语音会话启动已取消'));
      }
      unawaited(duplex?.close().catchError((Object _) {}));
    }

    var abandoned = false;
    try {
      final dial = _sockets != null
          ? _sockets.dial(wsUri, headers: _headers())
          : _IoWebSocketDuplex.connect(
              wsUri,
              headers: _headers(),
              timeout: connectTimeout,
              expectedTlsFingerprint: tlsFingerprint,
              cancelToken: cancelToken,
            );
      // Injected dialers have no cancellation parameter. Dispose late connections too.
      final pending = Future.any([
        dial.then((socket) {
          if (abandoned) unawaited(socket.close().catchError((Object _) {}));
          return socket;
        }),
        cancelled.future,
      ]);
      cancelToken?.addListener(onCancelled);
      duplex = await pending.timeout(connectTimeout);
      if (cancelToken?.isCancelled ?? false) {
        throw const TranslationError(TranslationErrorKind.cancelled, 'Companion 语音会话启动已取消');
      }

      final session = _CompanionSpeechSession(duplex, expectedFormat: request.format, cancelToken: cancelToken);
      await session.sendConfigAsync({
        'type': 'session.start',
        'mode': request.mode.name,
        'sample_rate': request.format.sampleRate,
        'channels': request.format.channels,
        'encoding': request.format.encoding.name,
        'source_language': request.resolvedAsrLanguage,
        'target_language': request.targetLanguage,
        if (request.model.isNotEmpty) 'model': request.model,
        if (request.glossary.isNotEmpty) 'glossary': request.glossary,
        'silence_gate': request.silenceGateLevel.name,
      });
      return session;
    } on TranslationError {
      unawaited(duplex?.close().catchError((Object _) {}));
      rethrow;
    } on TimeoutException {
      unawaited(duplex?.close().catchError((Object _) {}));
      throw const TranslationError(TranslationErrorKind.timeout, 'Companion WebSocket 连接超时', retryable: true);
    } on Object catch (e) {
      unawaited(duplex?.close().catchError((Object _) {}));
      throw TranslationError(
        TranslationErrorKind.network,
        'Companion WebSocket 启动失败: ${TranslationSyncIsolation.redactDiagnostic(e.toString())}',
        retryable: true,
      );
    } finally {
      abandoned = true;
      cancelToken?.removeListener(onCancelled);
    }
  }

  /// Runs the full Companion handshake (`/v1/health` + `/v1/capabilities` + `/v1/models`).
  @override
  Future<ProviderHealthResult> testConnection() async {
    try {
      final health = await fetchHealth();
      if (!health.ok) {
        return ProviderHealthResult(
          ok: false,
          authenticated: true,
          latencyMs: health.latencyMs,
          serverVersion: health.version,
          message: 'Companion 服务未就绪',
          errorKind: TranslationErrorKind.overloaded,
        );
      }
      final caps = await fetchCapabilities();
      final models = await fetchModels();
      return ProviderHealthResult(
        ok: true,
        authenticated: true,
        latencyMs: health.latencyMs,
        supportsNativeFinal: caps.speech.supportsNativeFinal,
        serverVersion: health.version.isNotEmpty ? health.version : caps.serverVersion,
        availableModels: models,
        message:
            'Companion 已连接 (${health.accelerator.toUpperCase()}) · 延迟 ${health.latencyMs} ms'
            '${caps.speech.supportsNativeFinal ? ' · 支持原生 final' : ''}',
      );
    } on TranslationError catch (e) {
      return ProviderHealthResult(
        ok: false,
        authenticated: e.kind != TranslationErrorKind.authentication && e.kind != TranslationErrorKind.permission,
        latencyMs: 0,
        message: e.message,
        errorKind: e.kind,
      );
    } on FormatException catch (e) {
      return ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        message: 'Companion 握手响应 JSON 无效: ${e.message}',
        errorKind: TranslationErrorKind.protocol,
      );
    }
  }
}

final class _CompanionTextAdapter implements CostEstimatingTextTranslator {
  const new(this._client);
  final CompanionTranslationClient _client;

  @override
  String get id => _client.id;

  @override
  String get displayName => _client.displayName;

  @override
  TranslationMode get mode => _client.mode;

  @override
  TextCapabilities get capabilities => _client.textCapabilities;

  @override
  double estimateRequestCostCents({required int inputChars, int itemCount = 1}) => 0;

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) => _client.translate(request);

  @override
  Future<ProviderHealthResult> testConnection() => _client.testConnection();
}
