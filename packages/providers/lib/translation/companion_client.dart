import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:astra_contracts/astra_contracts.dart';

import 'translation_http.dart';

const _modelFailure = TranslationError(
  TranslationErrorKind.modelUnavailable,
  '请检查主机模型和运行环境',
);

TranslationError _translationFailure(TranslationHttpResponse response) {
  if (response.statusCode == 422) {
    return const TranslationError(
      TranslationErrorKind.unsupportedLanguage,
      '请检查主机模型支持的语种和文本长度',
      statusCode: 422,
    );
  }
  if (response.statusCode == 503) {
    try {
      final body = jsonDecode(response.body);
      if (body is Json && body['code'] == 'model_unavailable') {
        return _modelFailure;
      }
    } on FormatException {
      // Older hosts and proxies may send plain text for a transient outage.
    }
  }
  return mapHttpError(response);
}

/// Parsed response from Companion `GET /v1/health`.
final class CompanionHealthStatus {
  const CompanionHealthStatus({
    required this.ok,
    required this.latencyMs,
    this.version = '',
    this.accelerator = 'cpu',
    this.requiresPairing = false,
  });

  final bool ok;
  final int latencyMs;
  final String version;
  final String accelerator;
  final bool requiresPairing;
}

/// Parsed response from Companion `GET /v1/capabilities`.
final class CompanionCapabilitiesPayload {
  const CompanionCapabilitiesPayload({
    required this.speech,
    required this.text,
    this.serverVersion = '',
    this.accelerator = 'cpu',
  });

  final SpeechCapabilities speech;
  final TextCapabilities text;
  final String serverVersion;
  final String accelerator;
}

/// PureLive Translate Companion client strictly implementing:
/// - `GET /v1/health`
/// - `GET /v1/capabilities`
/// - `GET /v1/models`
/// - `POST /v1/translate`
/// - `WS /v1/speech`
///
/// Security & lifecycle guarantees:
/// - **P1-55**: Non-loopback LAN hosts require `pairingToken` and `https`/`wss` (unless
///   [allowInsecureLanHttp] is explicitly enabled), with peer certificate SHA-256 verification.
/// - **P1-56**: Sends `session.end` BEFORE setting `_closed = true`.
/// - **P1-57**: Bounded WS connect timeout, full exception mapping, and cleanup on init error.
/// - **P1-2**: `cancel()` never hangs on an unlistened single-subscription `StreamController`.
/// - **P1-62 / P2-7 / P2-8**: Safe JSON decoding, affirmative health evidence, latest-5 context window.
final class CompanionTranslationClient implements SpeechProvider {
  CompanionTranslationClient({
    Uri? baseUri,
    this.id = 'companion',
    this.displayName = '局域网翻译主机 (Companion)',
    this.pairingToken = '',
    this.tlsFingerprint = '',
    this.allowInsecureLanHttp = false,
    this.connectTimeout = const Duration(seconds: 10),
    TranslationHttpClient? httpClient,
    Sockets? sockets,
  }) : baseUri = baseUri ?? Uri.parse('http://127.0.0.1:18765'),
       _http =
           httpClient ??
           IoTranslationHttpClient(expectedTlsFingerprint: tlsFingerprint),
       _sockets = sockets;

  @override
  final String id;

  @override
  final String displayName;

  @override
  TranslationMode get mode => TranslationMode.companion;

  final Uri baseUri;
  final String pairingToken;
  final String tlsFingerprint;
  final bool allowInsecureLanHttp;
  final Duration connectTimeout;
  final TranslationHttpClient _http;
  final Sockets? _sockets;

  late SpeechCapabilities _speechCapabilities = SpeechCapabilities(
    modes: const {SpeechMode.streamingAsr, SpeechMode.chunkedAsr},
    acceptedFormats: const [AudioFormat.pcm16kMono],
    timestamps: TimestampSupport.segment,
    emitsSourceText: true,
    emitsTranslatedText: false,
    supportsInterim: !_timedProtocol,
    supportsNativeFinal: true,
    supportsResume: false,
    requiresContinuousAudio: false,
    supportsClientEndpointing: true,
    silencePolicy: SilenceHandlingPolicy.sendExplicitEndOfSpeech,
    providesNoSpeechProb: true,
    providesAvgLogProb: true,
  );

  late TextCapabilities _textCapabilities = TextCapabilities(
    supportsStreaming: false,
    supportsBatch: true,
    supportsContextWindow: !_timedProtocol,
    supportsGlossary: true,
    supportsSourceLanguageDetection: true,
    maxBatchItems: 16,
    maxBatchChars: 2000,
    maxContextSentences: 5,
  );

  @override
  SpeechCapabilities get capabilities => _speechCapabilities;

  TextCapabilities get textCapabilities => _textCapabilities;

  TextTranslator asTextTranslator() => _CompanionTextAdapter(this);

  SpeechProvider asSpeechProvider() => this;

  static final _deviceToken = RegExp(r'^plct1_[A-Za-z0-9_-]{43}$');
  static final _claim = RegExp(r'^(?:[0-9]{6}|qr1_[A-Za-z0-9_-]{32})$');
  bool get _timedProtocol => _deviceToken.hasMatch(pairingToken);

  /// Redeem an explicit grant, never a saved token. Error bodies can contain
  /// echoed form values, so they must not become diagnostics or UI text.
  Future<String> exchangePairingCode(String code, {TranslationCancelToken? cancelToken}) async {
    if (!_claim.hasMatch(code) || baseUri.userInfo.isNotEmpty ||
        baseUri.host.isEmpty || baseUri.hasFragment || baseUri.hasQuery ||
        !(baseUri.scheme == 'https' || (baseUri.scheme == 'http' && isLoopbackUri(baseUri)))) {
      throw const TranslationError(TranslationErrorKind.permission, '请核对主机地址和一次性配对码');
    }
    final reply = await _http.postJson(
      joinApiPath(baseUri, '/v1/pair'), {'code': code},
      headers: const {'Accept': 'application/json'},
      timeout: connectTimeout, cancelToken: cancelToken,
    );
    if (cancelToken?.isCancelled == true) {
      throw const TranslationError(TranslationErrorKind.cancelled, '配对已取消');
    }
    if (!reply.isSuccess) {
      throw TranslationError(TranslationErrorKind.authentication,
          reply.statusCode == 404 || reply.statusCode == 405
              ? '主机未开启一次性配对，请检查主机版本'
              : '配对码错误、已用或已过期，请在主机重新生成');
    }
    try {
      final data = jsonDecode(reply.body);
      if (data is Json && data['token_type'] == 'Bearer') {
        final token = data['token'];
        if (token is String && _deviceToken.hasMatch(token)) return token;
      }
    } on FormatException {
      // Never echo a malformed grant or token.
    }
    throw const TranslationError(TranslationErrorKind.protocol, '主机未返回有效的设备凭据');
  }

  /// Enforces LAN pairing and TLS policy before opening any HTTP or WS call (P1-55).
  void _validateConnectionPolicy() {
    if (isLoopbackUri(baseUri)) return;
    if (pairingToken.trim().isEmpty) {
      throw const TranslationError(
        TranslationErrorKind.authentication,
        '局域网翻译主机必须配置配对令牌 (pairingToken)',
      );
    }
    if (!allowInsecureLanHttp && baseUri.scheme.toLowerCase() != 'https') {
      throw const TranslationError(
        TranslationErrorKind.permission,
        '局域网访问必须启用 HTTPS/WSS 加密传输',
      );
    }
  }

  Map<String, String> _headers() => {
    'Accept': 'application/json',
    if (pairingToken.trim().isNotEmpty)
      'Authorization': 'Bearer ${pairingToken.trim()}',
  };

  /// `GET /v1/health`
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
    if (decoded is! Json) {
      throw const TranslationError(
        TranslationErrorKind.protocol,
        'Companion /v1/health 响应格式无效',
      );
    }
    // P2-7: Require affirmative health evidence (never default missing status to 'ok'!).
    final okField = decoded['ok'];
    final statusStr = safeJsonString(decoded['status'])?.toLowerCase();
    final isHealthy = okField == false
        ? false
        : (okField == true || statusStr == 'ok' || statusStr == 'healthy');
    return CompanionHealthStatus(
      ok: isHealthy,
      latencyMs: resp.latencyMs,
      version: safeJsonString(decoded['version']) ?? '',
      accelerator: safeJsonString(decoded['accelerator']) ?? 'cpu',
      requiresPairing: decoded['requires_pairing'] == true,
    );
  }

  /// `GET /v1/capabilities`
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
    if (decoded is! Json) {
      throw const TranslationError(
        TranslationErrorKind.protocol,
        'Companion /v1/capabilities 响应格式无效',
      );
    }

    final speechRaw = decoded['speech'];
    final textRaw = decoded['text'];
    final modes = <SpeechMode>{};
    if (speechRaw is Json && speechRaw['modes'] is List) {
      for (final m in speechRaw['modes'] as List) {
        final name = safeJsonString(m);
        final parsed = name == null
            ? null
            : SpeechMode.values.asNameMap()[name];
        if (parsed != null) modes.add(parsed);
      }
    }
    if (_timedProtocol &&
        (speechRaw is! Json || textRaw is! Json ||
         !modes.containsAll(const {SpeechMode.streamingAsr, SpeechMode.chunkedAsr}) ||
         speechRaw['emits_source_text'] != true || speechRaw['supports_native_final'] != true ||
         textRaw['language_pairs'] is! List || (textRaw['language_pairs'] as List).isEmpty)) {
      throw const TranslationError(TranslationErrorKind.protocol, '主机缺少必需的转写模式或翻译语言对');
    }
    if (modes.isEmpty) modes.add(SpeechMode.streamingAsr);

    final sampleRates = <int>[];
    if (speechRaw is Json && speechRaw['sample_rates'] is List) {
      for (final rawSr in speechRaw['sample_rates'] as List) {
        final sr = safeJsonInt(rawSr);
        if (sr != null && sr > 0) sampleRates.add(sr);
      }
    }
    if (_timedProtocol && !sampleRates.contains(16000)) {
      throw const TranslationError(TranslationErrorKind.unsupportedFormat, '主机未提供 16 kHz 单声道识别');
    }
    final formats = [
      for (final sr in (sampleRates.isEmpty ? const [16000] : sampleRates))
        AudioFormat(
          encoding: AudioEncoding.pcmS16le,
          sampleRate: sr,
          channels: 1,
        ),
    ];

    final speechCaps = SpeechCapabilities(
      modes: modes,
      acceptedFormats: formats,
      emitsSourceText: speechRaw is Json
          ? speechRaw['emits_source_text'] != false
          : true,
      emitsTranslatedText: speechRaw is Json
          ? speechRaw['emits_translated_text'] == true
          : false,
      supportsInterim: speechRaw is Json
          ? speechRaw['supports_interim'] != false
          : true,
      supportsNativeFinal: speechRaw is Json
          ? speechRaw['supports_native_final'] == true
          : true,
      requiresContinuousAudio: speechRaw is Json
          ? speechRaw['requires_continuous_audio'] == true
          : false,
      providesNoSpeechProb: speechRaw is Json
          ? speechRaw['provides_no_speech_prob'] == true
          : false,
      providesAvgLogProb: speechRaw is Json
          ? speechRaw['provides_avg_logprob'] == true
          : false,
      silencePolicy:
          speechRaw is Json && speechRaw['requires_continuous_audio'] == true
          ? SilenceHandlingPolicy.preserveSilenceContext
          : SilenceHandlingPolicy.sendExplicitEndOfSpeech,
    );

    final textCaps = TextCapabilities(
      supportsBatch: textRaw is Json
          ? textRaw['supports_batch'] != false
          : true,
      supportsContextWindow: textRaw is Json
          ? textRaw['supports_context_window'] != false
          : true,
      supportsGlossary: textRaw is Json
          ? textRaw['supports_glossary'] != false
          : true,
      maxBatchItems: textRaw is Json
          ? (safeJsonInt(textRaw['max_batch_items']) ?? 16)
          : 16,
      maxBatchChars: textRaw is Json
          ? (safeJsonInt(textRaw['max_batch_chars']) ?? 2000)
          : 2000,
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

  /// `GET /v1/models`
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
    if (decoded is! Json || decoded['models'] is! List) {
      return const [];
    }
    final out = <String>[];
    for (final item in decoded['models'] as List) {
      if (item is String && item.isNotEmpty) {
        out.add(item);
      } else if (item is Json) {
        final idStr = safeJsonString(item['id']);
        if (idStr != null && idStr.isNotEmpty) out.add(idStr);
      }
    }
    return List.unmodifiable(out);
  }

  /// `POST /v1/translate`
  Stream<TranslationEvent> translate(TranslationRequest request) async* {
    if (request.items.isEmpty) return;
    if (request.cancelToken?.isCancelled == true) return;
    try {
      _validateConnectionPolicy();
    } on TranslationError catch (e) {
      yield TranslationFailure(requestId: request.requestId, error: e);
      return;
    }

    // P2-8: Select the FINAL 5 committed sentences, not the oldest 5.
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
        if (!_timedProtocol && request.context.roomTitle.isNotEmpty)
          'room_title': request.context.roomTitle,
        if (!_timedProtocol && request.context.streamerName.isNotEmpty)
          'streamer_name': request.context.streamerName,
        if (!_timedProtocol) 'recent': [
          for (final s in tail)
            {'source': s.sourceText, 'target': s.translatedText},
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
      if (request.cancelToken?.isCancelled == true) return;
      if (!resp.isSuccess) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: _translationFailure(resp),
        );
        return;
      }

      final decoded = jsonDecode(resp.body);
      if (decoded is! Json || decoded['translations'] is! List) {
        yield TranslationFailure(
          requestId: request.requestId,
          error: const TranslationError(
            TranslationErrorKind.protocol,
            'Companion /v1/translate 响应格式无效',
          ),
        );
        return;
      }

      for (final row in decoded['translations'] as List) {
        if (row is! Json) continue;
        final itemId = safeJsonString(row['id']) ?? '';
        final text = safeJsonString(row['text'])?.trim() ?? '';
        if (itemId.isEmpty || text.isEmpty) continue;
        yield TranslationResult(
          requestId: request.requestId,
          itemId: itemId,
          translatedText: text,
          detectedSourceLanguage:
              safeJsonString(row['detected_language']) ?? '',
        );
      }
    } on TranslationError catch (e) {
      yield TranslationFailure(requestId: request.requestId, error: e);
    } on FormatException catch (e) {
      yield TranslationFailure(
        requestId: request.requestId,
        error: TranslationError(
          TranslationErrorKind.protocol,
          'Companion JSON 解析失败: ${e.message}',
        ),
      );
    }
  }

  /// `WS /v1/speech`
  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    _validateConnectionPolicy();
    final cancelToken = request.cancelToken;
    if (cancelToken != null && cancelToken.isCancelled) {
      throw const TranslationError(
        TranslationErrorKind.cancelled,
        'Companion 语音会话启动已取消',
      );
    }
    final wsScheme = baseUri.scheme == 'https' ? 'wss' : 'ws';
    final wsUri = joinApiPath(baseUri, '/v1/speech').replace(scheme: wsScheme);

    Duplex? duplex;
    void onCancelled() {
      unawaited(duplex?.close().catchError((Object _) {}));
    }

    cancelToken?.addListener(onCancelled);
    try {
      duplex = _sockets != null
          ? await _sockets
                .dial(wsUri, headers: _headers())
                .timeout(connectTimeout)
          : await _IoWebSocketDuplex.connect(
              wsUri,
              headers: _headers(),
              timeout: connectTimeout,
              live: !request.recording,
              expectedTlsFingerprint: tlsFingerprint,
              cancelToken: cancelToken,
            );

      // P0-3: Recheck cancellation AFTER connection establishment, BEFORE sending session.start!
      if (cancelToken != null && cancelToken.isCancelled) {
        unawaited(duplex.close().catchError((Object _) {}));
        throw const TranslationError(
          TranslationErrorKind.cancelled,
          'Companion 语音会话启动已取消',
        );
      }

      final session = _CompanionSpeechSession(
        duplex,
        expectedFormat: request.format,
        timed: _timedProtocol,
        recording: request.recording,
        cancelToken: cancelToken,
      );
      await session.sendConfigAsync({
        'type': 'session.start',
        if (_timedProtocol) 'recording': request.recording,
        'mode': request.mode.name,
        'sample_rate': request.format.sampleRate,
        'channels': request.format.channels,
        'encoding': request.format.encoding.name,
        'source_language': request.sourceLanguage,
        'target_language': request.targetLanguage,
        if (request.model.isNotEmpty) 'model': request.model,
        if (!_timedProtocol && request.glossary.isNotEmpty) 'glossary': request.glossary,
        'silence_gate': request.silenceGateLevel.name,
      });
      // Handed off to session's own lifetime cancelToken listener; remove open-phase listener.
      cancelToken?.removeListener(onCancelled);
      return session;
    } on TranslationError {
      cancelToken?.removeListener(onCancelled);
      unawaited(duplex?.close().catchError((Object _) {}));
      rethrow;
    } on TimeoutException {
      cancelToken?.removeListener(onCancelled);
      unawaited(duplex?.close().catchError((Object _) {}));
      throw const TranslationError(
        TranslationErrorKind.timeout,
        'Companion WebSocket 连接超时',
        retryable: true,
      );
    } catch (e) {
      cancelToken?.removeListener(onCancelled);
      unawaited(duplex?.close().catchError((Object _) {}));
      throw TranslationError(
        TranslationErrorKind.network,
        'Companion WebSocket 启动失败: ${TranslationSyncIsolation.redactDiagnostic(e.toString())}',
        retryable: true,
      );
    }
  }

  /// Full Companion handshake test (`/v1/health` + `/v1/capabilities` + `/v1/models`).
  @override
  Future<ProviderHealthResult> testConnection() => checkConnection();

  Future<ProviderHealthResult> checkConnection({TranslationCancelToken? cancelToken}) async {
    try {
      final health = await fetchHealth(cancelToken: cancelToken);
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
      final caps = await fetchCapabilities(cancelToken: cancelToken);
      final models = await fetchModels(cancelToken: cancelToken);
      if (_timedProtocol && (!models.any((m) => m.startsWith('asr/')) ||
          !models.any((m) => m.startsWith('mt/')) ||
          !caps.speech.acceptedFormats.contains(AudioFormat.pcm16kMono) ||
          !caps.speech.supportsNativeFinal)) {
        return ProviderHealthResult(
          ok: false, authenticated: true, latencyMs: health.latencyMs,
          message: '主机的语音或翻译模型未就绪', errorKind: TranslationErrorKind.protocol,
        );
      }
      return ProviderHealthResult(
        ok: true,
        authenticated: true,
        latencyMs: health.latencyMs,
        supportsNativeFinal: caps.speech.supportsNativeFinal,
        serverVersion: health.version.isNotEmpty
            ? health.version
            : caps.serverVersion,
        availableModels: models,
        message:
            'Companion 已连接 (${health.accelerator.toUpperCase()}) · 延迟 ${health.latencyMs} ms'
            '${caps.speech.supportsNativeFinal ? ' · 支持原生 final' : ''}',
      );
    } on TranslationError catch (e) {
      return ProviderHealthResult(
        ok: false,
        authenticated:
            e.kind != TranslationErrorKind.authentication &&
            e.kind != TranslationErrorKind.permission,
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
  const _CompanionTextAdapter(this._client);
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
  double estimateRequestCostCents({
    required int inputChars,
    int itemCount = 1,
  }) => 0.0;

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) =>
      _client.translate(request);

  @override
  Future<ProviderHealthResult> testConnection() => _client.testConnection();
}

final class _CompanionSpeechSession implements SpeechSession {
  _CompanionSpeechSession(
    this._duplex, {
    required this.expectedFormat,
    required this.timed,
    required this.recording,
    this.cancelToken,
  }) {
    // P0-2: Retain cancelToken listener for entire session lifetime to abort queued writes & close socket immediately!
    cancelToken?.addListener(_endSession);
    _sub = _duplex.frames.listen(
      _onFrame,
      onError: (Object e) {
        if (!_events.isClosed) {
          _events.add(
            SpeechFailure(
              e is TranslationError
                  ? e
                  : const TranslationError(
                      TranslationErrorKind.network,
                      'Companion WS 连接中断',
                      retryable: true,
                    ),
            ),
          );
        }
      },
      onDone: () {
        if (!_closed && timed && recording && !_completed && !_events.isClosed &&
            cancelToken?.isCancelled != true) {
          _events.add(const SpeechFailure(TranslationError(
            TranslationErrorKind.network, '录播音频未获主机完整确认，请重试', retryable: true,
          )));
        }
        _closed = true;
        cancelToken?.removeListener(_endSession);
        _closeEventsSafely();
        unawaited(_duplex.close().catchError((Object _) {}));
      },
    );
  }

  final Duplex _duplex;
  final AudioFormat expectedFormat;
  final bool timed;
  final bool recording;
  int? _nextUs;
  TranslationEpoch? _lastEpoch;
  bool _afterPause = false;
  int _sent = 0, _ack = 0;
  bool _committing = false, _completed = false;
  Completer<void>? _ackNeeded;

  void _wakeSender() {
    final waiting = _ackNeeded;
    _ackNeeded = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }
  final TranslationCancelToken? cancelToken;
  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>();
  StreamSubscription<List<int>>? _sub;
  bool _closed = false;

  void _endSession() {
    cancelToken?.removeListener(_endSession);
    if (_closed) return;
    _closed = true;
    unawaited(_duplex.close().catchError((Object _) {}));
    _closeEventsSafely();
  }

  @override
  Stream<SpeechEvent> get events => _events.stream;

  void sendConfig(Json payload) {
    if (_closed) return;
    final text = jsonEncode(payload);
    if (_duplex is TextDuplex) {
      _duplex.sendText(text);
    } else {
      _duplex.write(utf8.encode(text));
    }
  }

  Future<void> sendConfigAsync(Json payload) async {
    if (_closed) return;
    final text = jsonEncode(payload);
    if (_duplex is BackpressureDuplex) {
      await _duplex.sendTextAsync(text);
    } else if (_duplex is TextDuplex) {
      _duplex.sendText(text);
    } else {
      _duplex.write(utf8.encode(text));
    }
  }

  void _onFrame(List<int> raw) {
    if (_closed || _events.isClosed) return;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Json) return;
      final type = safeJsonString(decoded['type']) ?? '';
      final uid = safeJsonString(decoded['utterance_id']) ?? 'u0';
      final startRaw = safeJsonInt(decoded['start_us']);
      final endRaw = safeJsonInt(decoded['end_us']);
      final startUs = startRaw != null && startRaw >= 0
          ? MediaTimeUs(startRaw)
          : null;
      final endUs = endRaw != null && endRaw >= 0 ? MediaTimeUs(endRaw) : null;
      final noSpeech = safeJsonDouble(decoded['no_speech_prob']);
      final avgLogProb = safeJsonDouble(decoded['avg_logprob']);
      final compression = safeJsonDouble(decoded['compression_ratio']);

      switch (type) {
        case 'input.ack':
        case 'session.done':
          if (!timed || !recording) return;
          final count = safeJsonInt(decoded['received_bytes']);
          if (count == null || count < _ack || count > _sent ||
              (type == 'session.done' && (!_committing || count != _sent))) {
            _events.add(const SpeechFailure(TranslationError(
              TranslationErrorKind.protocol, '主机确认的录播长度与发送内容不符',
            )));
            _wakeSender();
            return;
          }
          _ack = count;
          _completed = type == 'session.done';
          _wakeSender();
        case 'partial':
          final text = safeJsonString(decoded['text']) ?? '';
          _events.add(
            SpeechPartial(
              utteranceId: uid,
              revision: safeJsonInt(decoded['revision']) ?? 0,
              text: text,
              startUs: startUs,
              endUs: endUs,
              noSpeechProb: noSpeech,
              avgLogProb: avgLogProb,
              compressionRatio: compression,
            ),
          );
        case 'final':
          final text = safeJsonString(decoded['text']) ?? '';
          _events.add(
            SpeechFinal(
              utteranceId: uid,
              text: text,
              startUs: startUs,
              endUs: endUs,
              isNativeFinal: decoded['native_final'] != false,
              noSpeechProb: noSpeech,
              avgLogProb: avgLogProb,
              compressionRatio: compression,
              detectedLanguage: safeJsonString(decoded['language']) ?? '',
            ),
          );
        case 'translation':
          _events.add(
            SpeechTranslation(
              utteranceId: uid,
              revision: safeJsonInt(decoded['revision']) ?? 0,
              sourceText: safeJsonString(decoded['source_text']),
              targetText: safeJsonString(decoded['target_text']) ?? '',
              isFinal: decoded['is_final'] == true,
              startUs: startUs,
              endUs: endUs,
              noSpeechProb: noSpeech,
            ),
          );
        case 'endpoint':
          _events.add(
            SpeechEndpoint(
              utteranceId: uid,
              mediaTimeUs: startUs ?? const MediaTimeUs(0),
            ),
          );
        case 'error':
          final error = switch (decoded['code']) {
            'model_unavailable' => _modelFailure,
            'busy' => const TranslationError(
              TranslationErrorKind.rateLimited, '主机繁忙，请稍后重试', retryable: true,
            ),
            'invalid_input' => const TranslationError(
              TranslationErrorKind.unsupportedFormat, '请检查音频格式和语种',
            ),
            _ => const TranslationError(
              TranslationErrorKind.protocol, 'Companion 推理错误',
            ),
          };
          _events.add(SpeechFailure(error));
          // A terminal error replaces the recording acknowledgement. Do not
          // report the following socket close as a second network failure.
          _endSession();
      }
    } on FormatException {
      _events.add(
        const SpeechFailure(
          TranslationError(
            TranslationErrorKind.protocol,
            'Companion WebSocket 返回了非法 JSON 帧',
          ),
        ),
      );
    }
  }

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_closed || cancelToken?.isCancelled == true) return;
    if (frame.format != expectedFormat || (timed && (expectedFormat != AudioFormat.pcm16kMono ||
        frame.data.isEmpty || frame.data.length.isOdd))) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        'Companion 音频帧格式不匹配: 期望 $expectedFormat，收到 ${frame.format}',
      );
    }
    if (timed) {
      if (_committing) {
        throw const TranslationError(TranslationErrorKind.protocol, '录播输入已经结束');
      }
      // Bound the amount a fast file decoder can submit ahead of inference.
      // ACKs cover consumed PCM bytes, independent of recognition results.
      while (recording && _sent - _ack >= expectedFormat.bytesPerSecond * 3) {
        if (_closed || cancelToken?.isCancelled == true) return;
        final wait = _ackNeeded ??= Completer<void>();
        await wait.future.timeout(const Duration(seconds: 90));
      }
      if (_closed || cancelToken?.isCancelled == true) return;
      final start = frame.mediaStartUs.us;
      if (_nextUs == null || frame.discontinuity || (start - _nextUs!).abs() > (recording ? 2000 : 100000)) {
        // Only a live VAD boundary in the same source may be joined by a
        // backlogged Companion. A seek, gap or new source keeps a hard clock.
        await sendConfigAsync({
          'type': 'input.clock',
          'start_us': start < 0 ? 0 : start,
          if (_afterPause && !frame.discontinuity && _lastEpoch == frame.epoch)
            'after_pause': true,
        });
        if (_closed || cancelToken?.isCancelled == true) return;
      }
      _afterPause = false;
      _lastEpoch = frame.epoch;
      _nextUs = start + frame.durationUs;
      _sent += frame.data.length;
    }
    // P0-2 / P0-4: Recheck cancellation and use awaitable bounded write!
    if (_duplex is BackpressureDuplex) {
      await _duplex.writeAsync(frame.data);
    } else {
      _duplex.write(frame.data);
    }
  }

  @override
  Future<void> finishInput() async {
    if (_closed || cancelToken?.isCancelled == true) return;
    if (_committing) return;
    _committing = timed && recording;
    _afterPause = timed && !recording && _nextUs != null;
    _nextUs = null;
    await sendConfigAsync({'type': 'input.commit'});
  }

  @override
  Future<void> cancel() async {
    cancelToken?.removeListener(_endSession);
    if (_closed) {
      try {
        await _sub?.cancel();
      } catch (_) {}
      _closeEventsSafely();
      return;
    }
    // P1-56: Send `session.end` BEFORE setting `_closed = true`!
    try {
      sendConfig({'type': 'session.end'});
    } catch (_) {}
    _closed = true;
    try {
      await _sub?.cancel();
    } catch (_) {}
    try {
      await _duplex.close();
    } catch (_) {}
    // P1-2: Never hang awaiting close() on an unlistened single-subscription StreamController!
    _closeEventsSafely();
  }

  void _closeEventsSafely() {
    _wakeSender();
    if (!_events.isClosed) {
      unawaited(_events.close());
    }
  }
}

final class _IoWebSocketDuplex implements BackpressureDuplex {
  _IoWebSocketDuplex(
    this._ws,
    this._client, {
    TranslationCancelToken? cancelToken,
  }) : _writer = BoundedWebSocketWriter(
         _ws,
         isCancelled: cancelToken == null
             ? null
             : () => cancelToken.isCancelled,
       );

  final WebSocket _ws;
  final HttpClient _client;
  final BoundedWebSocketWriter _writer;

  static Future<_IoWebSocketDuplex> connect(
    Uri uri, {
    required bool live,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 10),
    String expectedTlsFingerprint = '',
    TranslationCancelToken? cancelToken,
  }) async {
    final client = createPinnedHttpClient(
      expectedTlsFingerprint: expectedTlsFingerprint,
    );
    try {
      final ws = await WebSocket.connect(
        uri.toString(),
        headers: headers,
        customClient: client,
      ).timeout(timeout);
      // A silent live stream need not produce any captions. Check the return
      // path with WebSocket control frames instead. Live Companion reads while
      // inferring, but recording reads can pause until a batch finishes.
      if (live) ws.pingInterval = const Duration(seconds: 5);
      return _IoWebSocketDuplex(ws, client, cancelToken: cancelToken);
    } on TimeoutException {
      client.close(force: true);
      throw const TranslationError(
        TranslationErrorKind.timeout,
        'WebSocket 连接超时',
        retryable: true,
      );
    } on HandshakeException catch (e) {
      client.close(force: true);
      throw TranslationError(
        TranslationErrorKind.authentication,
        'WebSocket TLS 握手失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
      );
    } on WebSocketException catch (e) {
      client.close(force: true);
      throw TranslationError(
        TranslationErrorKind.protocol,
        'WebSocket 协议错误: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on SocketException catch (e) {
      client.close(force: true);
      throw TranslationError(
        TranslationErrorKind.network,
        'WebSocket 连接失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } catch (e) {
      client.close(force: true);
      throw TranslationError(
        TranslationErrorKind.network,
        'WebSocket 连接异常: ${TranslationSyncIsolation.redactDiagnostic(e.toString())}',
        retryable: true,
      );
    }
  }

  @override
  Stream<List<int>> get frames => _ws.map(
    (event) => event is String ? utf8.encode(event) : (event as List<int>),
  );

  @override
  void write(List<int> data) => _ws.add(data);

  @override
  void sendText(String text) => _ws.add(text);

  @override
  Future<void> writeAsync(List<int> data) =>
      _writer.sendPayload(data, data.length);

  @override
  Future<void> sendTextAsync(String text) =>
      _writer.sendPayload(text, utf8.encode(text).length);

  @override
  Future<void> close() async {
    _writer.markClosed();
    try {
      await _ws.close();
    } finally {
      _client.close(force: true);
    }
  }
}
