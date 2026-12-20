import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';

import 'translation_http.dart';

/// Wire protocol dialect for streaming WebSocket speech sessions (P1-58 / P1-32).
enum RealtimeSpeechProtocol {
  /// Official OpenAI Realtime GA transcription/translation protocol (24kHz PCM16,
  /// `session.update` with `session.type = 'transcription' | 'realtime'` and nested `audio.input`).
  openaiRealtime,

  /// Generic custom-compatible WebSocket ASR / translation server.
  customCompatible,
}

/// OpenAI-compatible SpeechProvider supporting BOTH:
/// 1. Chunked ASR via `POST /v1/audio/transcriptions` (Whisper-compatible multipart WAV;
///    selects `json` for `gpt-4o-*transcribe` and `verbose_json` for `whisper-*`, P1-60)
/// 2. Streaming WebSocket ASR / direct speech translation (`openaiRealtime` 24kHz or `customCompatible`, P1-58)
///
/// Guarantees:
/// - **P0-4**: Rejects frames whose [AudioFormat] does not match the negotiated session format;
///   NEVER wraps compressed bytes in a PCM WAV header.
/// - **P1-2**: `cancel()` never hangs on unlistened single-subscription `StreamController`.
/// - **P1-14**: Emits duration-based `SpeechUsage` estimates in streaming mode & parses server usage.
/// - **P1-57**: Bounded WS connect timeout, full error mapping, and cleanup on init failure.
/// - **P1-59**: Rejects unsupported `SpeechMode` explicitly (never silently downgrades to chunked Whisper).
/// - **P1-62 / P2-9**: Safe JSON type checks & bounded partial state eviction.
final class OpenAiCompatibleSpeechProvider
    implements CostEstimatingSpeechProvider {
  OpenAiCompatibleSpeechProvider({
    this.id = 'openai_speech',
    this.displayName = 'OpenAI 兼容语音识别',
    Uri? baseUri,
    Uri? realtimeWsUri,
    this.realtimeProtocol = RealtimeSpeechProtocol.openaiRealtime,
    this.model = 'whisper-1',
    this.apiKey = '',
    this.mode = TranslationMode.cloudByok,
    this.requiresApiKey = true,
    this.chunkFlushDuration = const Duration(seconds: 4),
    this.connectTimeout = const Duration(seconds: 10),
    this.centsPerMinute = 0.6,
    this.extraHeaders = const {},
    SpeechCapabilities? capabilities,
    TranslationHttpClient? httpClient,
    Sockets? sockets,
  }) : _baseUri = baseUri ?? Uri.parse('https://api.openai.com/v1'),
       _realtimeWsUri = realtimeWsUri,
       _http = httpClient ?? IoTranslationHttpClient(),
       _sockets = sockets,
       _capabilities =
           capabilities ??
           SpeechCapabilities(
             modes: {
               SpeechMode.chunkedAsr,
               if (realtimeWsUri != null) SpeechMode.streamingAsr,
               if (realtimeWsUri != null) SpeechMode.directTranslation,
             },
             acceptedFormats: [
               // P0-4 / P1-58: Official OpenAI Realtime requires 24 kHz PCM16; chunked Whisper accepts 16/24 kHz.
               if (realtimeWsUri != null &&
                   realtimeProtocol == RealtimeSpeechProtocol.openaiRealtime)
                 AudioFormat.pcm24kMono,
               AudioFormat.pcm16kMono,
               if (realtimeWsUri != null &&
                   realtimeProtocol != RealtimeSpeechProtocol.openaiRealtime)
                 AudioFormat.pcm24kMono,
             ],
             acceptedFormatsByMode: {
               SpeechMode.chunkedAsr: const [
                 AudioFormat.pcm16kMono,
                 AudioFormat.pcm24kMono,
               ],
               if (realtimeWsUri != null &&
                   realtimeProtocol ==
                       RealtimeSpeechProtocol.openaiRealtime) ...const {
                 SpeechMode.streamingAsr: [AudioFormat.pcm24kMono],
                 SpeechMode.directTranslation: [AudioFormat.pcm24kMono],
               } else if (realtimeWsUri != null) ...const {
                 SpeechMode.streamingAsr: [
                   AudioFormat.pcm16kMono,
                   AudioFormat.pcm24kMono,
                 ],
                 SpeechMode.directTranslation: [
                   AudioFormat.pcm16kMono,
                   AudioFormat.pcm24kMono,
                 ],
               },
             },
             // P1-10: Mode-specific output & silence capabilities so chunked fallback
             // never inherits streaming continuous-audio or direct-translation flags!
             modeOverrides: {
               SpeechMode.chunkedAsr: const SpeechModeCapabilities(
                 emitsSourceText: true,
                 emitsTranslatedText: false,
                 supportsInterim: false,
                 supportsNativeFinal: true,
                 requiresContinuousAudio: false,
                 silencePolicy: SilenceHandlingPolicy.dropSilenceChunks,
               ),
               if (realtimeWsUri != null) ...const {
                 SpeechMode.streamingAsr: SpeechModeCapabilities(
                   emitsSourceText: true,
                   emitsTranslatedText: false,
                   supportsInterim: true,
                   supportsNativeFinal: true,
                   requiresContinuousAudio: true,
                   silencePolicy: SilenceHandlingPolicy.preserveSilenceContext,
                 ),
                 SpeechMode.directTranslation: SpeechModeCapabilities(
                   emitsSourceText: true,
                   emitsTranslatedText: true,
                   supportsInterim: true,
                   supportsNativeFinal: true,
                   requiresContinuousAudio: true,
                   silencePolicy: SilenceHandlingPolicy.preserveSilenceContext,
                 ),
               },
             },
             timestamps: _usesSimpleJsonFormat(model)
                 ? TimestampSupport.none
                 : TimestampSupport.segment,
             emitsSourceText: true,
             emitsTranslatedText: realtimeWsUri != null,
             supportsInterim: realtimeWsUri != null,
             supportsNativeFinal: realtimeWsUri != null,
             requiresContinuousAudio: realtimeWsUri != null,
             supportsClientEndpointing: true,
             silencePolicy: realtimeWsUri != null
                 ? SilenceHandlingPolicy.preserveSilenceContext
                 : SilenceHandlingPolicy.dropSilenceChunks,
             providesNoSpeechProb: !_usesSimpleJsonFormat(model),
             providesAvgLogProb: !_usesSimpleJsonFormat(model),
           ) {
    // P0-1: Network-backed speech providers must NEVER declare themselves localOffline!
    if (mode == TranslationMode.localOffline) {
      throw ArgumentError.value(
        mode,
        'mode',
        'Network OpenAiCompatibleSpeechProvider cannot declare TranslationMode.localOffline',
      );
    }
  }

  @override
  final String id;

  @override
  final String displayName;

  @override
  final TranslationMode mode;

  final Uri _baseUri;
  final Uri? _realtimeWsUri;
  final RealtimeSpeechProtocol realtimeProtocol;
  final String model;
  final String apiKey;
  final bool requiresApiKey;
  final Duration chunkFlushDuration;
  final Duration connectTimeout;
  final double centsPerMinute;
  final Map<String, String> extraHeaders;
  final SpeechCapabilities _capabilities;
  final TranslationHttpClient _http;
  final Sockets? _sockets;

  @override
  SpeechCapabilities get capabilities => _capabilities;

  @override
  double get estimatedCentsPerMinute => centsPerMinute;

  /// P1-60: `gpt-4o-transcribe` and `gpt-4o-mini-transcribe` require `json` rather than `verbose_json`.
  static bool _usesSimpleJsonFormat(String modelName) {
    final lower = modelName.trim().toLowerCase();
    return lower.contains('gpt-4o') && lower.contains('transcribe');
  }

  Map<String, String> _headers() => {
    'Accept': 'application/json',
    if (apiKey.trim().isNotEmpty) 'Authorization': 'Bearer ${apiKey.trim()}',
    ...extraHeaders,
  };

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    if (request.cancelToken?.isCancelled == true) {
      throw const TranslationError(TranslationErrorKind.cancelled, '语音会话启动已取消');
    }
    if (requiresApiKey && apiKey.trim().isEmpty) {
      throw const TranslationError(
        TranslationErrorKind.authentication,
        '未配置语音服务 API Key',
      );
    }

    // P1-59: Explicitly reject unsupported SpeechMode instead of silent downgrade!
    if (!_capabilities.modes.contains(request.mode)) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        '当前语音服务不支持模式 ${request.mode.name}',
      );
    }

    // P0-4: Enforce PCM16LE and per-mode accepted format (e.g., 24 kHz mono for official OpenAI Realtime).
    if (request.format.encoding != AudioEncoding.pcmS16le) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        '语音服务仅接受 PCM16LE 音频格式，拒绝 ${request.format.encoding.name}',
      );
    }
    final allowedFormats = _capabilities.formatsForMode(request.mode);
    if (!allowedFormats.contains(request.format)) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        '模式 ${request.mode.name} 不支持音频格式 ${request.format}',
      );
    }
    if (realtimeProtocol == RealtimeSpeechProtocol.openaiRealtime &&
        (request.mode == SpeechMode.streamingAsr ||
            request.mode == SpeechMode.directTranslation) &&
        request.format != AudioFormat.pcm24kMono) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        'OpenAI Realtime 官方流式协议仅接受 24kHz 单声道 PCM16，拒绝 ${request.format}',
      );
    }

    if (request.mode == SpeechMode.streamingAsr ||
        request.mode == SpeechMode.directTranslation) {
      final wsUri = _realtimeWsUri;
      if (wsUri == null) {
        throw const TranslationError(
          TranslationErrorKind.unsupportedFormat,
          '未配置流式 WebSocket 端点，无法启用流式语音模式',
        );
      }
      return _openStreamingSession(request, wsUri);
    }

    return _ChunkedWhisperSession(
      provider: this,
      request: request,
      flushDurationUs: chunkFlushDuration.inMicroseconds,
    );
  }

  Future<SpeechSession> _openStreamingSession(
    SpeechRequest request,
    Uri wsUri,
  ) async {
    final cancelToken = request.cancelToken;
    if (cancelToken != null && cancelToken.isCancelled) {
      throw const TranslationError(
        TranslationErrorKind.cancelled,
        '流式语音会话启动已取消',
      );
    }
    Duplex? duplex;
    void onCancelled() {
      unawaited(duplex?.close().catchError((Object _) {}));
    }

    cancelToken?.addListener(onCancelled);
    try {
      // P1-32: OpenAI Realtime GA no longer sends the retired `OpenAI-Beta: realtime=v1` header!
      final headers = <String, String>{..._headers()};
      duplex = _sockets != null
          ? await _sockets.dial(wsUri, headers: headers).timeout(connectTimeout)
          : await _SpeechWebSocketDuplex.connect(
              wsUri,
              headers: headers,
              timeout: connectTimeout,
              cancelToken: cancelToken,
            );

      // P0-3: Recheck cancellation AFTER connection establishment, BEFORE transmitting session.update!
      if (cancelToken != null && cancelToken.isCancelled) {
        unawaited(duplex.close().catchError((Object _) {}));
        throw const TranslationError(
          TranslationErrorKind.cancelled,
          '流式语音会话启动已取消',
        );
      }

      final session = _StreamingSpeechWsSession(
        duplex: duplex,
        provider: this,
        request: request,
        protocol: realtimeProtocol,
        model: request.model.isNotEmpty ? request.model : model,
      );
      await session.sendSessionInitAsync();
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
        '流式语音 WebSocket 连接超时',
        retryable: true,
      );
    } catch (e) {
      cancelToken?.removeListener(onCancelled);
      unawaited(duplex?.close().catchError((Object _) {}));
      throw TranslationError(
        TranslationErrorKind.network,
        '流式语音 WebSocket 启动失败: ${TranslationSyncIsolation.redactDiagnostic(e.toString())}',
        retryable: true,
      );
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
      final resp = await _http.get(
        joinApiPath(_baseUri, '/models'),
        headers: _headers(),
        timeout: const Duration(seconds: 10),
      );
      if (!resp.isSuccess) {
        final err = mapHttpError(resp);
        final authed =
            err.kind != TranslationErrorKind.authentication &&
            err.kind != TranslationErrorKind.permission;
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
        supportsNativeFinal: capabilities.supportsNativeFinal,
        message:
            '语音服务鉴权通过 · 延迟 ${resp.latencyMs} ms'
            '${capabilities.supportsNativeFinal ? ' · 支持原生 final' : ''}',
      );
    } on TranslationError catch (e) {
      return ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        message: e.message,
        errorKind: e.kind,
      );
    }
  }
}

/// Chunked Whisper-compatible ASR session uploading PCM16LE WAV segments to `/v1/audio/transcriptions`.
final class _ChunkedWhisperSession implements SpeechSession {
  _ChunkedWhisperSession({
    required this.provider,
    required this.request,
    required this.flushDurationUs,
  }) {
    // P0-1: Cascade external request.cancelToken synchronously into in-flight Whisper HTTP upload!
    request.cancelToken?.addListener(_onExternalCancelled);
  }

  final OpenAiCompatibleSpeechProvider provider;
  final SpeechRequest request;
  final int flushDurationUs;

  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>();
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  MediaTimeUs? _chunkStartUs;
  MediaTimeUs? _expectedNextMediaUs;
  int _bufferedDurationUs = 0;
  int _utteranceCounter = 0;
  bool _cancelled = false;
  final TranslationCancelToken _sessionCancelToken = TranslationCancelToken();

  void _onExternalCancelled() {
    _cancelled = true;
    _sessionCancelToken.cancel();
    _buffer.clear();
  }

  @override
  Stream<SpeechEvent> get events => _events.stream;

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_cancelled) return;
    // P0-4: Strict format verification before buffering!
    if (frame.format != request.format ||
        frame.format.encoding != AudioEncoding.pcmS16le) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        'Whisper 分块上传仅接受 ${request.format}，拒绝 ${frame.format}',
      );
    }

    // P1-33: If a media-time gap (>250ms) occurred due to dropped silence, flush prior chunk
    // BEFORE buffering the new utterance so timestamps remain aligned!
    final hasTimeGap =
        _expectedNextMediaUs != null &&
        (frame.mediaStartUs.us - _expectedNextMediaUs!.us).abs() > 250000;
    if ((frame.discontinuity || hasTimeGap) && _buffer.isNotEmpty) {
      await _flushChunk();
    }

    _chunkStartUs ??= frame.mediaStartUs;
    _buffer.add(frame.data);
    _bufferedDurationUs += frame.durationUs;
    _expectedNextMediaUs = MediaTimeUs(
      frame.mediaStartUs.us + frame.durationUs,
    );

    if (_bufferedDurationUs >= flushDurationUs) {
      await _flushChunk();
    }
  }

  @override
  Future<void> finishInput() async {
    if (_cancelled) return;
    if (_buffer.isNotEmpty) {
      await _flushChunk();
    }
  }

  Future<void> _flushChunk() async {
    if (_cancelled || _buffer.isEmpty) return;
    final pcm = _buffer.takeBytes();
    final startUs = _chunkStartUs ?? const MediaTimeUs(0);
    final durationUs = _bufferedDurationUs;
    _chunkStartUs = null;
    _expectedNextMediaUs = null;
    _bufferedDurationUs = 0;

    final wav = encodePcm16LeToWav(
      pcm,
      sampleRate: request.format.sampleRate,
      channels: request.format.channels,
    );

    final activeModel = request.model.isNotEmpty
        ? request.model
        : provider.model;
    final responseFormat =
        OpenAiCompatibleSpeechProvider._usesSimpleJsonFormat(activeModel)
        ? 'json'
        : 'verbose_json';

    final fields = <String, String>{
      'model': activeModel,
      'response_format': responseFormat,
      if (request.sourceLanguage.isNotEmpty && request.sourceLanguage != 'auto')
        'language': request.sourceLanguage.split('-').first,
      if (request.prompt.isNotEmpty) 'prompt': request.prompt,
    };

    try {
      final resp = await provider._http.postMultipart(
        joinApiPath(provider._baseUri, '/audio/transcriptions'),
        fields: fields,
        fileField: 'file',
        filename: 'chunk.wav',
        contentType: 'audio/wav',
        fileBytes: wav,
        headers: provider._headers(),
        cancelToken: _sessionCancelToken,
      );
      if (_cancelled || _events.isClosed) return;

      if (!resp.isSuccess) {
        _events.add(SpeechFailure(mapHttpError(resp)));
        return;
      }

      final audioSeconds = durationUs / 1000000.0;
      _events.add(
        SpeechUsage(
          audioSeconds: audioSeconds,
          billedAudioSeconds: audioSeconds,
          estimatedCostCents: provider.mode == TranslationMode.cloudByok
              ? (audioSeconds / 60.0) * provider.centsPerMinute
              : 0.0,
          isServerConfirmed: false,
        ),
      );

      final decoded = jsonDecode(resp.body);
      if (decoded is! Json) {
        _events.add(
          const SpeechFailure(
            TranslationError(
              TranslationErrorKind.protocol,
              'Whisper 响应体不是有效 JSON 对象',
            ),
          ),
        );
        return;
      }
      final detectedLang = safeJsonString(decoded['language']) ?? '';
      final segments = decoded['segments'];
      if (segments is List && segments.isNotEmpty) {
        for (final seg in segments) {
          if (seg is! Json) continue;
          final text = safeJsonString(seg['text'])?.trim() ?? '';
          if (text.isEmpty) continue;
          final segStartSec = safeJsonDouble(seg['start']) ?? 0.0;
          final segEndSec = safeJsonDouble(seg['end']);
          final safeStartUs = segStartSec >= 0
              ? startUs.us + (segStartSec * 1000000).round()
              : startUs.us;
          final safeEndUs = segEndSec != null && segEndSec >= segStartSec
              ? MediaTimeUs(startUs.us + (segEndSec * 1000000).round())
              : null;
          _events.add(
            SpeechFinal(
              utteranceId: 'w_${++_utteranceCounter}',
              text: text,
              startUs: MediaTimeUs(safeStartUs),
              endUs: safeEndUs,
              isNativeFinal: true,
              noSpeechProb: safeJsonDouble(seg['no_speech_prob']),
              avgLogProb: safeJsonDouble(seg['avg_logprob']),
              compressionRatio: safeJsonDouble(seg['compression_ratio']),
              detectedLanguage: detectedLang,
            ),
          );
        }
      } else {
        final text = safeJsonString(decoded['text'])?.trim() ?? '';
        if (text.isNotEmpty) {
          _events.add(
            SpeechFinal(
              utteranceId: 'w_${++_utteranceCounter}',
              text: text,
              startUs: startUs,
              endUs: MediaTimeUs(startUs.us + durationUs),
              isNativeFinal: true,
              detectedLanguage: detectedLang,
            ),
          );
        }
      }
    } on TranslationError catch (e) {
      if (!_cancelled && !_events.isClosed) {
        _events.add(SpeechFailure(e));
      }
    } on FormatException catch (e) {
      if (!_cancelled && !_events.isClosed) {
        _events.add(
          SpeechFailure(
            TranslationError(
              TranslationErrorKind.protocol,
              'Whisper JSON 解析失败: ${e.message}',
            ),
          ),
        );
      }
    }
  }

  @override
  Future<void> cancel() async {
    request.cancelToken?.removeListener(_onExternalCancelled);
    _cancelled = true;
    _sessionCancelToken.cancel();
    _buffer.clear();
    // P1-2: Never hang awaiting close() on an unlistened StreamController!
    if (!_events.isClosed) {
      unawaited(_events.close());
    }
  }
}

/// Streaming WebSocket session supporting documented OpenAI Realtime & custom-compatible WS protocols (P1-58).
final class _StreamingSpeechWsSession implements SpeechSession {
  _StreamingSpeechWsSession({
    required this.duplex,
    required this.provider,
    required this.request,
    required this.protocol,
    required this.model,
  }) {
    // P0-2: Retain cancelToken listener for entire session lifetime to abort queued writes & close socket immediately!
    request.cancelToken?.addListener(_onExternalCancelled);
    _sub = duplex.frames.listen(
      _onFrame,
      onError: (Object e) {
        _clearPartialState();
        if (!_events.isClosed) {
          _events.add(
            SpeechFailure(
              e is TranslationError
                  ? e
                  : const TranslationError(
                      TranslationErrorKind.network,
                      '流式语音 WebSocket 连接中断',
                      retryable: true,
                    ),
            ),
          );
        }
      },
      onDone: () {
        _clearPartialState();
        if (!_events.isClosed) unawaited(_events.close());
      },
    );
  }

  static const int _maxTrackedItems = 64;

  final Duplex duplex;
  final OpenAiCompatibleSpeechProvider provider;
  final SpeechRequest request;
  final RealtimeSpeechProtocol protocol;
  final String model;
  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>();
  StreamSubscription<List<int>>? _sub;
  final LinkedHashMap<String, StringBuffer> _deltas = LinkedHashMap();
  final Map<String, int> _revisions = {};
  final LinkedHashMap<String, String> _transcriptByItemId = LinkedHashMap();
  final LinkedHashMap<String, String> _responseToSourceItemId = LinkedHashMap();
  final LinkedHashMap<
    String,
    ({String outputItemId, String targetText, int revision})
  >
  _completedTranslationsBySourceId = LinkedHashMap();
  int _sentAudioUs = 0;
  int _unbilledAudioUs = 0;
  bool _closed = false;

  void _onExternalCancelled() {
    if (_closed) return;
    _closed = true;
    _clearPartialState();
    unawaited(duplex.close().catchError((Object _) {}));
    if (!_events.isClosed) unawaited(_events.close());
  }

  @override
  Stream<SpeechEvent> get events => _events.stream;

  Future<void> _sendJsonAsync(Json payload) async {
    if (_closed || request.cancelToken?.isCancelled == true) return;
    final raw = jsonEncode(payload);
    if (duplex is BackpressureDuplex) {
      await (duplex as BackpressureDuplex).sendTextAsync(raw);
    } else if (duplex is TextDuplex) {
      (duplex as TextDuplex).sendText(raw);
    } else {
      duplex.write(utf8.encode(raw));
    }
  }

  /// Sends OpenAI Realtime GA transcription/translation session configuration (P1-32).
  Future<void> sendSessionInitAsync() async {
    if (protocol == RealtimeSpeechProtocol.openaiRealtime) {
      if (request.mode == SpeechMode.streamingAsr) {
        await _sendJsonAsync({
          'type': 'session.update',
          'session': {
            'type': 'transcription',
            'audio': {
              'input': {
                'format': {
                  'type': 'audio/pcm',
                  'rate': request.format.sampleRate,
                },
                'transcription': {
                  'model': model,
                  if (request.sourceLanguage.isNotEmpty &&
                      request.sourceLanguage != 'auto')
                    'language': request.sourceLanguage.split('-').first,
                  if (request.prompt.isNotEmpty) 'prompt': request.prompt,
                },
                'turn_detection': {
                  'type': 'server_vad',
                  'silence_duration_ms': 550,
                },
              },
            },
          },
        });
      } else {
        // Direct speech translation session (Realtime GA schema)
        await _sendJsonAsync({
          'type': 'session.update',
          'session': {
            'type': 'realtime',
            'output_modalities': ['text'],
            'instructions':
                'Translate all incoming audio accurately into ${request.targetLanguage}. Output ONLY the translation.',
            'audio': {
              'input': {
                'format': {
                  'type': 'audio/pcm',
                  'rate': request.format.sampleRate,
                },
                'transcription': {'model': 'gpt-4o-mini-transcribe'},
                'turn_detection': {
                  'type': 'server_vad',
                  'silence_duration_ms': 550,
                },
              },
            },
          },
        });
      }
      return;
    }

    // Custom-compatible streaming WebSocket protocol
    await _sendJsonAsync({
      'type': 'session.update',
      'session': {
        'model': model,
        'mode': request.mode.name,
        'input_audio_format': request.format.encoding.name,
        'sample_rate': request.format.sampleRate,
        'source_language': request.sourceLanguage,
        'target_language': request.targetLanguage,
      },
    });
  }

  void _onFrame(List<int> raw) {
    if (_closed || _events.isClosed) return;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Json) return;
      final type = safeJsonString(decoded['type']) ?? '';
      final itemId =
          safeJsonString(decoded['item_id']) ??
          safeJsonString(decoded['utterance_id']) ??
          'rt_0';

      switch (type) {
        case 'conversation.item.created':
        case 'response.output_item.added':
          // P1-9: Capture explicit per-turn item correlation (`item.id` <-> `previous_item_id`/`source_item_id`)!
          final itemObj = decoded['item'];
          final createdId = itemObj is Json
              ? safeJsonString(itemObj['id'])
              : safeJsonString(decoded['item_id']);
          final linkedSourceId =
              safeJsonString(decoded['previous_item_id']) ??
              safeJsonString(decoded['source_item_id']) ??
              (itemObj is Json
                  ? (safeJsonString(itemObj['previous_item_id']) ??
                        safeJsonString(itemObj['source_item_id']))
                  : null);
          if (createdId != null &&
              linkedSourceId != null &&
              linkedSourceId.isNotEmpty) {
            _responseToSourceItemId[createdId] = linkedSourceId;
            while (_responseToSourceItemId.length > _maxTrackedItems) {
              _responseToSourceItemId.remove(
                _responseToSourceItemId.keys.first,
              );
            }
          }
        case 'conversation.item.input_audio_transcription.delta':
          final delta = safeJsonString(decoded['delta']) ?? '';
          final buf = _touchBuffer(itemId)..write(delta);
          final rev = (_revisions[itemId] ?? 0) + 1;
          _revisions[itemId] = rev;
          _events.add(
            SpeechPartial(
              utteranceId: itemId,
              revision: rev,
              text: buf.toString(),
            ),
          );
        case 'conversation.item.input_audio_transcription.completed':
          final transcript =
              safeJsonString(decoded['transcript'])?.trim() ??
              _deltas.remove(itemId)?.toString().trim() ??
              '';
          _deltas.remove(itemId);
          _revisions.remove(itemId);
          if (transcript.isNotEmpty) {
            if (request.mode == SpeechMode.directTranslation) {
              // P1-8: If translation already arrived before this source transcript completed,
              // emit a bilingual correction updating the same utteranceId with full source+target!
              final pendingOut = _completedTranslationsBySourceId.remove(
                itemId,
              );
              if (pendingOut != null) {
                _responseToSourceItemId.remove(pendingOut.outputItemId);
                _events.add(
                  SpeechTranslation(
                    utteranceId: pendingOut.outputItemId,
                    revision: pendingOut.revision + 1,
                    sourceText: transcript,
                    targetText: pendingOut.targetText,
                    isFinal: true,
                  ),
                );
              } else {
                // P1-9 / P1-33: Index per input itemId so overlapping utterances NEVER overwrite each other!
                _transcriptByItemId[itemId] = transcript;
                while (_transcriptByItemId.length > _maxTrackedItems) {
                  _transcriptByItemId.remove(_transcriptByItemId.keys.first);
                }
              }
            } else {
              _events.add(
                SpeechFinal(
                  utteranceId: itemId,
                  text: transcript,
                  isNativeFinal: true,
                ),
              );
            }
          }
        case 'conversation.item.input_audio_transcription.failed':
          _deltas.remove(itemId);
          _revisions.remove(itemId);
          final errObj = decoded['error'];
          final msg = errObj is Json
              ? safeJsonString(errObj['message']) ?? '实时转写失败'
              : '实时转写失败';
          _events.add(
            SpeechFailure(TranslationError(TranslationErrorKind.protocol, msg)),
          );
        case 'response.output_text.delta':
        case 'response.text.delta':
        case 'translation.delta':
          final delta = safeJsonString(decoded['delta']) ?? '';
          final buf = _touchBuffer(itemId)..write(delta);
          final rev = (_revisions[itemId] ?? 0) + 1;
          _revisions[itemId] = rev;
          final sourceText = _resolveCorrelatedSource(
            decoded,
            itemId,
            consume: false,
          );
          _events.add(
            SpeechTranslation(
              utteranceId: itemId,
              revision: rev,
              sourceText: sourceText,
              targetText: buf.toString(),
              isFinal: false,
            ),
          );
        case 'response.output_text.done':
        case 'response.text.done':
        case 'translation.done':
          final text =
              safeJsonString(decoded['text'])?.trim() ??
              _deltas.remove(itemId)?.toString().trim() ??
              '';
          final rev = (_revisions.remove(itemId) ?? 0) + 1;
          _deltas.remove(itemId);
          final linkedSourceId = _findLinkedSourceId(decoded, itemId);
          final sourceText = _resolveCorrelatedSource(
            decoded,
            itemId,
            consume: true,
          );
          if (text.isNotEmpty) {
            // P1-8: If translation arrived BEFORE the linked input transcript finished,
            // keep a bounded pending record so late input transcription emits a bilingual update!
            if (request.mode == SpeechMode.directTranslation &&
                sourceText == null &&
                linkedSourceId != null) {
              _completedTranslationsBySourceId[linkedSourceId] = (
                outputItemId: itemId,
                targetText: text,
                revision: rev,
              );
              while (_completedTranslationsBySourceId.length >
                  _maxTrackedItems) {
                _completedTranslationsBySourceId.remove(
                  _completedTranslationsBySourceId.keys.first,
                );
              }
            }
            _events.add(
              SpeechTranslation(
                utteranceId: itemId,
                revision: rev,
                sourceText: sourceText,
                targetText: text,
                isFinal: true,
              ),
            );
          }
        case 'response.done':
          final respObj = decoded['response'];
          final usage = respObj is Json ? respObj['usage'] : decoded['usage'];
          if (usage is Json) {
            final inTok = safeJsonInt(usage['input_tokens']) ?? 0;
            final outTok = safeJsonInt(usage['output_tokens']) ?? 0;
            final audioSec = _unbilledAudioUs / 1000000.0;
            _unbilledAudioUs = 0;
            _events.add(
              SpeechUsage(
                audioSeconds: audioSec,
                billedAudioSeconds: audioSec,
                inputTokens: inTok,
                outputTokens: outTok,
                estimatedCostCents: provider.mode == TranslationMode.cloudByok
                    ? (audioSec / 60.0) * provider.centsPerMinute
                    : 0.0,
                isServerConfirmed: true,
              ),
            );
          }
        case 'error':
          _clearPartialState();
          final errObj = decoded['error'];
          final msg = errObj is Json
              ? safeJsonString(errObj['message']) ?? '流式语音协议错误'
              : safeJsonString(decoded['message']) ?? '流式语音协议错误';
          _events.add(
            SpeechFailure(TranslationError(TranslationErrorKind.protocol, msg)),
          );
      }
    } on FormatException {
      _events.add(
        const SpeechFailure(
          TranslationError(
            TranslationErrorKind.protocol,
            '流式语音 WebSocket 返回了非法 JSON 帧',
          ),
        ),
      );
    }
  }

  StringBuffer _touchBuffer(String itemId) {
    final existing = _deltas.remove(itemId);
    final buf = existing ?? StringBuffer();
    _deltas[itemId] = buf;
    // P2-9: Enforce bounded partial state so abandoned items never leak memory.
    while (_deltas.length > _maxTrackedItems) {
      final oldestKey = _deltas.keys.first;
      _deltas.remove(oldestKey);
      _revisions.remove(oldestKey);
    }
    return buf;
  }

  String? _findLinkedSourceId(Json decoded, String itemId) =>
      safeJsonString(decoded['source_item_id']) ??
      safeJsonString(decoded['previous_item_id']) ??
      _responseToSourceItemId[itemId] ??
      (_transcriptByItemId.containsKey(itemId) ? itemId : null);

  /// P1-8 / P1-9: Explicit per-turn source/output correlation ONLY (no cross-utterance fallback).
  /// Preserves `_responseToSourceItemId[itemId]` when the linked source transcript has not arrived yet!
  String? _resolveCorrelatedSource(
    Json decoded,
    String itemId, {
    required bool consume,
  }) {
    final inline = safeJsonString(decoded['source_text'])?.trim();
    if (inline != null && inline.isNotEmpty) {
      if (consume) _responseToSourceItemId.remove(itemId);
      return inline;
    }
    final linkedId = _findLinkedSourceId(decoded, itemId);
    if (linkedId == null) return null;
    final found = consume
        ? _transcriptByItemId.remove(linkedId)
        : _transcriptByItemId[linkedId];
    if (consume && found != null) {
      _responseToSourceItemId.remove(itemId);
    }
    return found;
  }

  void _clearPartialState() {
    _deltas.clear();
    _revisions.clear();
    _transcriptByItemId.clear();
    _responseToSourceItemId.clear();
    _completedTranslationsBySourceId.clear();
  }

  void _emitEstimatedStreamingUsageIfNeeded({bool force = false}) {
    if (_events.isClosed || _unbilledAudioUs <= 0) return;
    // Emit every >= 5 seconds of audio or on explicit commit/cancel (P1-14).
    if (!force && _unbilledAudioUs < 5000000) return;
    final seconds = _unbilledAudioUs / 1000000.0;
    _unbilledAudioUs = 0;
    _events.add(
      SpeechUsage(
        audioSeconds: seconds,
        billedAudioSeconds: seconds,
        estimatedCostCents: provider.mode == TranslationMode.cloudByok
            ? (seconds / 60.0) * provider.centsPerMinute
            : 0.0,
        isServerConfirmed: false,
      ),
    );
  }

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_closed || request.cancelToken?.isCancelled == true) return;
    if (frame.format != request.format ||
        frame.format.encoding != AudioEncoding.pcmS16le) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        '流式语音会话仅接受 ${request.format}，拒绝 ${frame.format}',
      );
    }
    // P0-2 / P0-4: Await bounded transport write so network stalls propagate backpressure!
    await _sendJsonAsync({
      'type': 'input_audio_buffer.append',
      'audio': base64Encode(frame.data),
    });
    _sentAudioUs += frame.durationUs;
    _unbilledAudioUs += frame.durationUs;
    _emitEstimatedStreamingUsageIfNeeded();
  }

  @override
  Future<void> finishInput() async {
    if (_closed || request.cancelToken?.isCancelled == true) return;
    await _sendJsonAsync({'type': 'input_audio_buffer.commit'});
    _emitEstimatedStreamingUsageIfNeeded(force: true);
  }

  @override
  Future<void> cancel() async {
    request.cancelToken?.removeListener(_onExternalCancelled);
    if (_closed) {
      try {
        await _sub?.cancel();
      } catch (_) {}
      if (!_events.isClosed) unawaited(_events.close());
      return;
    }
    _emitEstimatedStreamingUsageIfNeeded(force: true);
    _closed = true;
    _clearPartialState();
    try {
      await _sub?.cancel();
    } catch (_) {}
    try {
      await duplex.close();
    } catch (_) {}
    // P1-2: Never hang awaiting close() on an unlistened StreamController!
    if (!_events.isClosed) {
      unawaited(_events.close());
    }
  }

  int get totalSentAudioUs => _sentAudioUs;
}

final class _SpeechWebSocketDuplex implements BackpressureDuplex {
  _SpeechWebSocketDuplex(this._ws, {TranslationCancelToken? cancelToken})
    : _writer = BoundedWebSocketWriter(
        _ws,
        isCancelled: cancelToken == null ? null : () => cancelToken.isCancelled,
      );
  final WebSocket _ws;
  final BoundedWebSocketWriter _writer;

  static Future<_SpeechWebSocketDuplex> connect(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 10),
    TranslationCancelToken? cancelToken,
  }) async {
    try {
      final ws = await WebSocket.connect(
        uri.toString(),
        headers: headers,
      ).timeout(timeout);
      return _SpeechWebSocketDuplex(ws, cancelToken: cancelToken);
    } on TimeoutException {
      throw const TranslationError(
        TranslationErrorKind.timeout,
        '流式语音 WebSocket 连接超时',
        retryable: true,
      );
    } on HandshakeException catch (e) {
      throw TranslationError(
        TranslationErrorKind.authentication,
        '流式语音 TLS 握手失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
      );
    } on WebSocketException catch (e) {
      throw TranslationError(
        TranslationErrorKind.protocol,
        '流式语音 WebSocket 协议错误: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } on SocketException catch (e) {
      throw TranslationError(
        TranslationErrorKind.network,
        '流式语音 WebSocket 连接失败: ${TranslationSyncIsolation.redactDiagnostic(e.message)}',
        retryable: true,
      );
    } catch (e) {
      throw TranslationError(
        TranslationErrorKind.network,
        '流式语音 WebSocket 连接异常: ${TranslationSyncIsolation.redactDiagnostic(e.toString())}',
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
  Future<void> close() {
    _writer.markClosed();
    return _ws.close();
  }
}
