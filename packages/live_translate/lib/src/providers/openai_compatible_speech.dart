import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:live_translate/src/audio/zero_bloat_local_vad.dart';
import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_sync_isolation.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/providers/translation_http.dart';

part 'openai_chunked_whisper_session.dart';
part 'openai_realtime_ws_session.dart';

/// Wire protocol dialect for streaming WebSocket speech sessions.
enum RealtimeSpeechProtocol {
  /// Official OpenAI Realtime GA transcription/translation protocol (24kHz PCM16).
  openaiRealtime,

  /// DashScope Qwen3-ASR with base64-encoded 16 kHz PCM16.
  dashscopeQwenRealtime,

  /// Deepgram Nova-3 with raw 16 kHz PCM16.
  deepgramNova3,

  /// Generic custom-compatible WebSocket ASR / translation server.
  customCompatible,
}

String _asrLanguageHint(SpeechRequest request) {
  final language = resolveEffectiveAsrLanguage(configuredSourceLanguage: request.resolvedAsrLanguage);
  return language == 'auto' ? '' : language;
}

/// OpenAI-compatible [SpeechProvider] supporting chunked transcription or chat audio
/// uploads and streaming WebSocket ASR/direct translation.
final class OpenAiCompatibleSpeechProvider implements CostEstimatingSpeechProvider {
  /// Creates an OpenAI-compatible speech provider.
  new({
    this.id = 'openai_speech',
    this.displayName = 'OpenAI 兼容语音识别',
    Uri? baseUri,
    Uri? realtimeWsUri,
    this.wireProtocol = SpeechWireProtocol.multipartTranscriptions,
    this.realtimeProtocol = RealtimeSpeechProtocol.openaiRealtime,
    this.model = 'whisper-1',
    this.apiKey = '',
    this.mode = TranslationMode.cloudByok,
    this.requiresApiKey = true,
    this.chunkFlushDuration = const Duration(seconds: 4),
    this.vadAssistedFlush = false,
    this.minVadFlushDuration = const Duration(milliseconds: 750),
    this.maxConcurrentUploads = 2,
    this.connectTimeout = const Duration(seconds: 10),
    this.centsPerMinute = 0.6,
    this.extraHeaders = const {},
    SpeechCapabilities? capabilities,
    TranslationHttpClient? httpClient,
    this._sockets,
  }) : _baseUri = baseUri ?? Uri.parse('https://api.openai.com/v1'),
       _realtimeWsUri = realtimeWsUri,
       _http = httpClient ?? IoTranslationHttpClient(),
       _capabilities =
           (realtimeWsUri != null &&
                   (realtimeProtocol == RealtimeSpeechProtocol.dashscopeQwenRealtime ||
                       realtimeProtocol == RealtimeSpeechProtocol.deepgramNova3)
               ? const SpeechCapabilities(
                   modes: {SpeechMode.streamingAsr},
                   acceptedFormats: [AudioFormat.pcm16kMono],
                   timestamps: TimestampSupport.none,
                   supportsInterim: true,
                   supportsNativeFinal: true,
                   requiresContinuousAudio: true,
                   silencePolicy: SilenceHandlingPolicy.preserveSilenceContext,
                 )
               : null) ??
           (wireProtocol == SpeechWireProtocol.multipartTranscriptions ? capabilities : null) ??
           SpeechCapabilities(
             modes: {
               SpeechMode.chunkedAsr,
               if (realtimeWsUri != null) SpeechMode.streamingAsr,
               if (realtimeWsUri != null) SpeechMode.directTranslation,
             },
             acceptedFormats: wireProtocol == SpeechWireProtocol.chatInputAudio
                 ? _pcmFormats
                 : [
                     if (realtimeWsUri != null && realtimeProtocol == RealtimeSpeechProtocol.openaiRealtime)
                       AudioFormat.pcm24kMono,
                     AudioFormat.pcm16kMono,
                     if (realtimeWsUri != null && realtimeProtocol != RealtimeSpeechProtocol.openaiRealtime)
                       AudioFormat.pcm24kMono,
                     ..._aacFormats,
                   ],
             acceptedFormatsByMode: {
               SpeechMode.chunkedAsr: wireProtocol == SpeechWireProtocol.chatInputAudio
                   ? _pcmFormats
                   : const [..._pcmFormats, ..._aacFormats],
               if (realtimeWsUri != null && realtimeProtocol == RealtimeSpeechProtocol.openaiRealtime) ...const {
                 SpeechMode.streamingAsr: [AudioFormat.pcm24kMono],
                 SpeechMode.directTranslation: [AudioFormat.pcm24kMono],
               } else if (realtimeWsUri != null) ...const {
                 SpeechMode.streamingAsr: _pcmFormats,
                 SpeechMode.directTranslation: _pcmFormats,
               },
             },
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
             maxSessionDuration: realtimeWsUri != null && realtimeProtocol == RealtimeSpeechProtocol.openaiRealtime
                 ? const Duration(minutes: 55)
                 : null,
             timestamps: _supportsVerboseJson(wireProtocol, model) ? TimestampSupport.segment : TimestampSupport.none,
             emitsTranslatedText: realtimeWsUri != null,
             supportsInterim: realtimeWsUri != null,
             supportsNativeFinal: realtimeWsUri != null,
             requiresContinuousAudio: realtimeWsUri != null,
             silencePolicy: realtimeWsUri != null
                 ? SilenceHandlingPolicy.preserveSilenceContext
                 : SilenceHandlingPolicy.dropSilenceChunks,
             providesNoSpeechProb: _supportsVerboseJson(wireProtocol, model),
             providesAvgLogProb: _supportsVerboseJson(wireProtocol, model),
           ) {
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

  /// Chunked HTTP protocol. Chat audio always uses the built-in PCM-only capabilities.
  final SpeechWireProtocol wireProtocol;

  /// Streaming WebSocket protocol dialect.
  final RealtimeSpeechProtocol realtimeProtocol;

  /// Speech model identifier (`whisper-1`, `gpt-4o-mini-transcribe`, etc.).
  final String model;

  /// Bearer API key.
  final String apiKey;

  /// Whether [apiKey] is mandatory.
  final bool requiresApiKey;

  /// Audio accumulation duration before flushing a chunk.
  final Duration chunkFlushDuration;

  /// When true, uses [ZeroBloatLocalVad.lowLatency] to flush chunks immediately
  /// upon natural speech pauses once [minVadFlushDuration] is accumulated.
  final bool vadAssistedFlush;

  /// Minimum speech duration before VAD end-of-speech triggers an early chunk upload.
  final Duration minVadFlushDuration;

  /// Maximum number of concurrent chunk uploads.
  final int maxConcurrentUploads;

  /// WebSocket dial timeout.
  final Duration connectTimeout;

  /// Estimated audio billing rate in cents per minute.
  final double centsPerMinute;

  /// Optional extra HTTP/WS headers.
  final Map<String, String> extraHeaders;
  final SpeechCapabilities _capabilities;
  final TranslationHttpClient _http;
  final TranslationSocketDialer? _sockets;

  @override
  SpeechCapabilities get capabilities => _capabilities;

  @override
  double get estimatedCentsPerMinute => centsPerMinute;

  static const List<AudioFormat> _pcmFormats = [AudioFormat.pcm16kMono, AudioFormat.pcm24kMono];
  static const List<AudioFormat> _aacFormats = [
    AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2),
    AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 2),
    AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 1),
    AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 1),
  ];

  static bool _supportsVerboseJson(SpeechWireProtocol protocol, String modelName) {
    if (protocol == SpeechWireProtocol.chatInputAudio) return false;
    final lower = modelName.trim().toLowerCase();
    return !lower.contains('transcribe') && !lower.contains('qwen3-asr') && !lower.contains('sensevoice');
  }

  Map<String, String> _headers() => {
    'Accept': 'application/json',
    if (apiKey.trim().isNotEmpty) 'Authorization': 'Bearer ${apiKey.trim()}',
    ...extraHeaders,
  };

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    if (request.cancelToken?.isCancelled ?? false) {
      throw const TranslationError(TranslationErrorKind.cancelled, '语音会话启动已取消');
    }
    if (requiresApiKey && apiKey.trim().isEmpty) {
      throw const TranslationError(TranslationErrorKind.authentication, '未配置语音服务 API Key');
    }
    if (!_capabilities.modes.contains(request.mode)) {
      throw TranslationError(TranslationErrorKind.unsupportedFormat, '当前语音服务不支持模式 ${request.mode.name}');
    }
    final supportsAacChunk =
        wireProtocol == SpeechWireProtocol.multipartTranscriptions &&
        request.mode == SpeechMode.chunkedAsr &&
        request.format.encoding == AudioEncoding.aac;
    if (request.format.encoding != AudioEncoding.pcmS16le && !supportsAacChunk) {
      throw TranslationError(TranslationErrorKind.unsupportedFormat, '当前语音协议不支持 ${request.format.encoding.name} 音频格式');
    }
    final allowedFormats = _capabilities.formatsForMode(request.mode);
    if (!allowedFormats.contains(request.format)) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        '模式 ${request.mode.name} 不支持音频格式 ${request.format}',
      );
    }
    if (realtimeProtocol == RealtimeSpeechProtocol.openaiRealtime &&
        (request.mode == SpeechMode.streamingAsr || request.mode == SpeechMode.directTranslation) &&
        request.format != AudioFormat.pcm24kMono) {
      throw TranslationError(
        TranslationErrorKind.unsupportedFormat,
        'OpenAI Realtime 官方流式协议仅接受 24kHz 单声道 PCM16，拒绝 ${request.format}',
      );
    }

    if (request.mode == SpeechMode.streamingAsr || request.mode == SpeechMode.directTranslation) {
      final wsUri = _realtimeWsUri;
      if (wsUri == null) {
        throw const TranslationError(TranslationErrorKind.unsupportedFormat, '未配置流式 WebSocket 端点，无法启用流式语音模式');
      }
      return await _openStreamingSession(request, wsUri);
    }

    return _ChunkedWhisperSession(
      provider: this,
      request: request,
      flushDurationUs: chunkFlushDuration.inMicroseconds,
      vadAssistedFlush: vadAssistedFlush,
      minVadFlushDurationUs: minVadFlushDuration.inMicroseconds,
      maxConcurrentUploads: maxConcurrentUploads,
    );
  }

  Future<SpeechSession> _openStreamingSession(SpeechRequest request, Uri endpoint) async {
    var wsUri = endpoint;
    final cancelToken = request.cancelToken;
    if (cancelToken != null && cancelToken.isCancelled) {
      throw const TranslationError(TranslationErrorKind.cancelled, '流式语音会话启动已取消');
    }
    TranslationSocketDuplex? duplex;
    void onCancelled() {
      unawaited(duplex?.close().catchError((Object _) {}));
    }

    cancelToken?.addListener(onCancelled);
    try {
      final headers = _headers();
      final activeModel = request.model.isNotEmpty ? request.model : model;
      if (realtimeProtocol == RealtimeSpeechProtocol.openaiRealtime) {
        final query = Map.of(wsUri.queryParametersAll)
          ..remove('intent')
          ..remove('model');
        wsUri = wsUri.replace(
          queryParameters: {
            ...query,
            if (request.mode == SpeechMode.streamingAsr) 'intent': 'transcription' else 'model': activeModel,
          },
        );
      } else if (realtimeProtocol == RealtimeSpeechProtocol.deepgramNova3 && apiKey.trim().isNotEmpty) {
        headers['Authorization'] = 'Token ${apiKey.trim()}';
      }
      duplex = _sockets != null
          ? await _sockets.dial(wsUri, headers: headers).timeout(connectTimeout)
          : await _SpeechWebSocketDuplex.connect(
              wsUri,
              headers: headers,
              timeout: connectTimeout,
              cancelToken: cancelToken,
            );

      if (cancelToken != null && cancelToken.isCancelled) {
        unawaited(duplex.close().catchError((Object _) {}));
        throw const TranslationError(TranslationErrorKind.cancelled, '流式语音会话启动已取消');
      }

      final session = _StreamingSpeechWsSession(
        duplex: duplex,
        provider: this,
        request: request,
        protocol: realtimeProtocol,
        model: activeModel,
      );
      await session.sendSessionInitAsync();
      cancelToken?.removeListener(onCancelled);
      return session;
    } on TranslationError {
      cancelToken?.removeListener(onCancelled);
      unawaited(duplex?.close().catchError((Object _) {}));
      rethrow;
    } on TimeoutException {
      cancelToken?.removeListener(onCancelled);
      unawaited(duplex?.close().catchError((Object _) {}));
      throw const TranslationError(TranslationErrorKind.timeout, '流式语音 WebSocket 连接超时', retryable: true);
    } on Object catch (e) {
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
        supportsNativeFinal: capabilities.supportsNativeFinal,
        message:
            '语音服务鉴权通过 · 延迟 ${resp.latencyMs} ms'
            '${capabilities.supportsNativeFinal ? ' · 支持原生 final' : ''}',
      );
    } on TranslationError catch (e) {
      return ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: e.message, errorKind: e.kind);
    }
  }
}
