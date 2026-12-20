part of '../astra_contracts.dart';

/// Audio wire/PCM encoding negotiated between `AudioSource` and `SpeechProvider`.
enum AudioEncoding { pcmS16le, pcmF32, aac, opus }

/// Granularity of timestamps produced by a speech provider.
enum TimestampSupport { none, segment, word }

/// Physical/logical backend producing audio frames for translation.
enum AudioSourceKind {
  playerPcm,
  flvAudioTap,
  hlsSegment,
  localMedia,
  unavailable,
}

/// Immutable audio sample format descriptor.
final class AudioFormat {
  const AudioFormat({
    required this.encoding,
    required this.sampleRate,
    required this.channels,
  });

  static const pcm16kMono = AudioFormat(
    encoding: AudioEncoding.pcmS16le,
    sampleRate: 16000,
    channels: 1,
  );

  static const pcm24kMono = AudioFormat(
    encoding: AudioEncoding.pcmS16le,
    sampleRate: 24000,
    channels: 1,
  );

  final AudioEncoding encoding;
  final int sampleRate;
  final int channels;

  int get bytesPerSample => switch (encoding) {
    AudioEncoding.pcmS16le => 2,
    AudioEncoding.pcmF32 => 4,
    AudioEncoding.aac || AudioEncoding.opus => 0,
  };

  int get bytesPerSecond => bytesPerSample * sampleRate * channels;

  @override
  bool operator ==(Object other) =>
      other is AudioFormat &&
      other.encoding == encoding &&
      other.sampleRate == sampleRate &&
      other.channels == channels;

  @override
  int get hashCode => Object.hash(encoding, sampleRate, channels);

  @override
  String toString() =>
      'AudioFormat(${encoding.name}, ${sampleRate}Hz, ${channels}ch)';
}

/// Capabilities and valid media time window declared by an [AudioSource].
final class AudioSourceCapabilities {
  const AudioSourceCapabilities({
    required this.kind,
    this.supportedFormats = const [AudioFormat.pcm16kMono],
    this.hasReliableMediaPts = true,
    this.requiresZeroExtraUpstream = true,
    this.supportsTimeshift = false,
    this.supportsSeparatedDashAudio = false,
    this.minMediaStartUs,
    this.maxMediaEndUs,
  });

  static const unavailable = AudioSourceCapabilities(
    kind: AudioSourceKind.unavailable,
    supportedFormats: [],
    hasReliableMediaPts: false,
    requiresZeroExtraUpstream: true,
  );

  final AudioSourceKind kind;
  final List<AudioFormat> supportedFormats;
  final bool hasReliableMediaPts;
  final bool requiresZeroExtraUpstream;
  final bool supportsTimeshift;
  final bool supportsSeparatedDashAudio;
  final MediaTimeUs? minMediaStartUs;
  final MediaTimeUs? maxMediaEndUs;

  bool get isAvailable => kind != AudioSourceKind.unavailable;
  bool supportsFormat(AudioFormat format) => supportedFormats.contains(format);
}

/// Request passed when opening an [AudioSource].
final class AudioRequest {
  const AudioRequest({
    required this.epoch,
    this.preferredFormat = AudioFormat.pcm16kMono,
    this.frameDurationMs = 20,
    this.roomId = '',
    this.streamUrl,
  });

  final TranslationEpoch epoch;
  final AudioFormat preferredFormat;
  final int frameDurationMs;
  final String roomId;
  final Uri? streamUrl;
}

/// Timestamped audio chunk binding PCM/encoded payload to epoch, sequence, and media PTS.
/// Eliminates raw-PCM PTS loss over loopback sockets.
final class TimedAudioFrame {
  const TimedAudioFrame({
    required this.epoch,
    required this.sequence,
    required this.mediaStartUs,
    required this.durationUs,
    required this.format,
    required this.data,
    this.discontinuity = false,
    this.sampleIndex = 0,
    this.anchor,
  });

  final TranslationEpoch epoch;
  final int sequence;
  final MediaTimeUs mediaStartUs;
  final int durationUs;
  final AudioFormat format;
  final Uint8List data;
  final bool discontinuity;
  final int sampleIndex;
  final TimelineAnchor? anchor;

  Duration get mediaStart => Duration(microseconds: mediaStartUs.us);
  Duration get duration => Duration(microseconds: durationUs);
}

/// Events emitted by an [AudioSource] stream.
sealed class AudioEvent {
  const AudioEvent();
}

final class AudioFrameEvent extends AudioEvent {
  const AudioFrameEvent(this.frame);
  final TimedAudioFrame frame;
}

/// Emitted when bounded queue drops oldest complete units or upstream discontinuities occur.
final class AudioGap extends AudioEvent {
  const AudioGap({
    required this.epoch,
    required this.missedFromUs,
    required this.missedToUs,
    this.droppedFrames = 0,
    this.reason = '',
  });

  final TranslationEpoch epoch;
  final MediaTimeUs missedFromUs;
  final MediaTimeUs missedToUs;
  final int droppedFrames;
  final String reason;
}

final class AudioAnchorEvent extends AudioEvent {
  const AudioAnchorEvent(this.anchor);
  final TimelineAnchor anchor;
}

final class AudioSourceEnded extends AudioEvent {
  const AudioSourceEnded({
    required this.epoch,
    this.reason = '',
    this.unexpected = false,
  });

  final TranslationEpoch epoch;
  final String reason;
  final bool unexpected;
}

/// Unified audio capture contract implemented by media backends
/// (`PlayerPcmSource`, `FlvAudioTagTap`, `HlsAudioSubscriber`, `LocalMediaAudioSource`).
abstract interface class AudioSource {
  AudioSourceCapabilities get capabilities;
  Stream<AudioEvent> open(AudioRequest request);
  Future<void> close();
}

/// Operating mode of a [SpeechProvider].
enum SpeechMode { streamingAsr, chunkedAsr, directTranslation }

/// How silence frames are handled according to provider protocol requirements.
enum SilenceHandlingPolicy {
  /// Drop pure silence chunks before upload (e.g. chunked Whisper API).
  dropSilenceChunks,

  /// Keep minimal silence context so streaming/E2E models can finalize utterances.
  preserveSilenceContext,

  /// Send explicit end-of-speech / commit control event on silence boundaries.
  sendExplicitEndOfSpeech,
}

/// Cooperative cancellation token propagated from session/batch controllers
/// into pending HTTP and WebSocket transport operations (P0-3).
final class TranslationCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      try {
        listener();
      } catch (_) {}
    }
  }
}

/// Per-mode capability overrides so fallback from streaming/direct to chunked ASR
/// never inherits continuous-audio or direct-translation promises (P1-10).
final class SpeechModeCapabilities {
  const SpeechModeCapabilities({
    this.emitsSourceText,
    this.emitsTranslatedText,
    this.supportsInterim,
    this.supportsNativeFinal,
    this.requiresContinuousAudio,
    this.silencePolicy,
  });

  final bool? emitsSourceText;
  final bool? emitsTranslatedText;
  final bool? supportsInterim;
  final bool? supportsNativeFinal;
  final bool? requiresContinuousAudio;
  final SilenceHandlingPolicy? silencePolicy;
}

/// Capabilities declared by a concrete [SpeechProvider] + model combination.
final class SpeechCapabilities {
  const SpeechCapabilities({
    required this.modes,
    required this.acceptedFormats,
    this.acceptedFormatsByMode = const {},
    this.modeOverrides = const {},
    this.timestamps = TimestampSupport.segment,
    this.emitsSourceText = true,
    this.emitsTranslatedText = false,
    this.supportsInterim = false,
    this.supportsNativeFinal = false,
    this.supportsResume = false,
    this.requiresContinuousAudio = false,
    this.supportsClientEndpointing = true,
    this.silencePolicy = SilenceHandlingPolicy.dropSilenceChunks,
    this.providesNoSpeechProb = false,
    this.providesAvgLogProb = false,
    this.maxSessionDuration,
    this.maxRealtimeFactor = 2.0,
  });

  final Set<SpeechMode> modes;
  final List<AudioFormat> acceptedFormats;

  /// Optional mode-specific accepted formats for joint `(SpeechMode, AudioFormat)` negotiation (P0-4).
  final Map<SpeechMode, List<AudioFormat>> acceptedFormatsByMode;

  /// Optional per-mode output & silence policy overrides (P1-10).
  final Map<SpeechMode, SpeechModeCapabilities> modeOverrides;
  final TimestampSupport timestamps;
  final bool emitsSourceText;
  final bool emitsTranslatedText;
  final bool supportsInterim;
  final bool supportsNativeFinal;
  final bool supportsResume;
  final bool requiresContinuousAudio;
  final bool supportsClientEndpointing;
  final SilenceHandlingPolicy silencePolicy;
  final bool providesNoSpeechProb;
  final bool providesAvgLogProb;
  final Duration? maxSessionDuration;
  final double? maxRealtimeFactor;

  List<AudioFormat> formatsForMode(SpeechMode mode) =>
      acceptedFormatsByMode[mode] ?? acceptedFormats;

  /// Resolves mode-specific capabilities for the negotiated [SpeechMode] (P1-10).
  SpeechCapabilities forMode(SpeechMode mode) {
    final o = modeOverrides[mode];
    if (o == null && mode != SpeechMode.chunkedAsr) return this;
    final isChunked = mode == SpeechMode.chunkedAsr;
    return SpeechCapabilities(
      modes: {mode},
      acceptedFormats: formatsForMode(mode),
      acceptedFormatsByMode: {mode: formatsForMode(mode)},
      modeOverrides: o == null ? const {} : {mode: o},
      timestamps: timestamps,
      emitsSourceText: o?.emitsSourceText ?? emitsSourceText,
      emitsTranslatedText:
          o?.emitsTranslatedText ?? (isChunked ? false : emitsTranslatedText),
      supportsInterim:
          o?.supportsInterim ?? (isChunked ? false : supportsInterim),
      supportsNativeFinal: o?.supportsNativeFinal ?? supportsNativeFinal,
      supportsResume: supportsResume,
      requiresContinuousAudio:
          o?.requiresContinuousAudio ??
          (isChunked ? false : requiresContinuousAudio),
      supportsClientEndpointing: supportsClientEndpointing,
      silencePolicy:
          o?.silencePolicy ??
          (isChunked ? SilenceHandlingPolicy.dropSilenceChunks : silencePolicy),
      providesNoSpeechProb: providesNoSpeechProb,
      providesAvgLogProb: providesAvgLogProb,
      maxSessionDuration: maxSessionDuration,
      maxRealtimeFactor: maxRealtimeFactor,
    );
  }
}

/// Parameters for opening a [SpeechSession].
final class SpeechRequest {
  const SpeechRequest({
    required this.epoch,
    required this.mode,
    this.format = AudioFormat.pcm16kMono,
    this.sourceLanguage = 'auto',
    this.targetLanguage = 'zh-CN',
    this.model = '',
    this.prompt = '',
    this.glossary = const {},
    this.silenceGateLevel = SilenceGateLevel.standard,
    this.recording = false,
    this.maxThreads = OfflineGuardrailSpec.maxSharedThreads,
    this.cancelToken,
  });

  final TranslationEpoch epoch;
  final SpeechMode mode;
  final AudioFormat format;
  final String sourceLanguage;
  final String targetLanguage;
  final String model;
  final String prompt;
  final Map<String, String> glossary;
  final SilenceGateLevel silenceGateLevel;

  /// A recording commits once at EOF. Live input can commit many utterances.
  final bool recording;

  /// Enforced thread budget for offline backends (`<= 2` shared across VAD+ASR+MT).
  final int maxThreads;

  /// Optional cooperative cancellation token propagated to WS/HTTP handshakes (P0-3).
  final TranslationCancelToken? cancelToken;
}

/// Structured error categories for translation retry, circuit-breaker, and UX messaging.
enum TranslationErrorKind {
  authentication,
  permission,
  quotaExceeded,
  rateLimited,
  network,
  timeout,
  sessionExpired,
  unsupportedFormat,
  unsupportedLanguage,
  protocol,
  audioSourceLost,
  overloaded,
  modelUnavailable,
  cancelled,
  internal,
}

/// Typed translation error.
final class TranslationError implements Exception {
  const TranslationError(
    this.kind,
    this.message, {
    this.statusCode,
    this.retryAfter,
    this.retryable = false,
  });

  final TranslationErrorKind kind;
  final String message;
  final int? statusCode;
  final Duration? retryAfter;
  final bool retryable;

  @override
  String toString() =>
      'TranslationError(${kind.name}${statusCode != null ? ':$statusCode' : ''}: $message)';
}

/// Unified speech recognition / direct speech translation events.
sealed class SpeechEvent {
  const SpeechEvent();
}

final class SpeechPartial extends SpeechEvent {
  const SpeechPartial({
    required this.utteranceId,
    required this.revision,
    required this.text,
    this.startUs,
    this.endUs,
    this.noSpeechProb,
    this.avgLogProb,
    this.compressionRatio,
  });

  final String utteranceId;
  final int revision;
  final String text;
  final MediaTimeUs? startUs;
  final MediaTimeUs? endUs;
  final double? noSpeechProb;
  final double? avgLogProb;
  final double? compressionRatio;
}

final class SpeechFinal extends SpeechEvent {
  const SpeechFinal({
    required this.utteranceId,
    required this.text,
    this.startUs,
    this.endUs,
    this.isNativeFinal = true,
    this.noSpeechProb,
    this.avgLogProb,
    this.compressionRatio,
    this.detectedLanguage = '',
  });

  final String utteranceId;
  final String text;
  final MediaTimeUs? startUs;
  final MediaTimeUs? endUs;
  final bool isNativeFinal;
  final double? noSpeechProb;
  final double? avgLogProb;
  final double? compressionRatio;
  final String detectedLanguage;
}

final class SpeechTranslation extends SpeechEvent {
  const SpeechTranslation({
    required this.utteranceId,
    required this.revision,
    this.sourceText,
    required this.targetText,
    required this.isFinal,
    this.startUs,
    this.endUs,
    this.noSpeechProb,
  });

  final String utteranceId;
  final int revision;
  final String? sourceText;
  final String targetText;
  final bool isFinal;
  final MediaTimeUs? startUs;
  final MediaTimeUs? endUs;
  final double? noSpeechProb;
}

final class SpeechEndpoint extends SpeechEvent {
  const SpeechEndpoint({required this.utteranceId, required this.mediaTimeUs});

  final String utteranceId;
  final MediaTimeUs mediaTimeUs;
}

final class SpeechUsage extends SpeechEvent {
  const SpeechUsage({
    this.audioSeconds = 0.0,
    this.billedAudioSeconds = 0.0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.audioOutputTokens = 0,
    this.estimatedCostCents = 0.0,
    this.isServerConfirmed = false,
  });

  final double audioSeconds;
  final double billedAudioSeconds;
  final int inputTokens;
  final int outputTokens;
  final int audioOutputTokens;
  final double estimatedCostCents;
  final bool isServerConfirmed;
}

final class SpeechFailure extends SpeechEvent {
  const SpeechFailure(this.error);
  final TranslationError error;
}

/// Active streaming or chunked speech recognition session.
/// Note: callers MUST await [send] only inside the translation worker queue, never on playback paths.
abstract interface class SpeechSession {
  Stream<SpeechEvent> get events;
  Future<void> send(TimedAudioFrame frame);
  Future<void> finishInput();
  Future<void> cancel();
}

/// Speech provider contract covering streaming ASR, chunked ASR, and E2E direct translation.
abstract interface class SpeechProvider {
  String get id;
  String get displayName;
  TranslationMode get mode;
  SpeechCapabilities get capabilities;
  Future<SpeechSession> open(SpeechRequest request);
  Future<ProviderHealthResult> testConnection();
}

/// Optional pricing-aware extension allowing teardown settlement to bill
/// unbilled cloud audio at the provider's configured rate (P1-6).
abstract interface class CostEstimatingSpeechProvider
    implements SpeechProvider {
  double get estimatedCentsPerMinute;
}

/// Capabilities declared by a [TextTranslator].
final class TextCapabilities {
  const TextCapabilities({
    this.supportsStreaming = false,
    this.supportsBatch = true,
    this.supportsContextWindow = false,
    this.supportsGlossary = false,
    this.supportsSourceLanguageDetection = true,
    this.maxBatchItems = 16,
    this.maxBatchChars = 2000,
    this.maxContextSentences = 5,
    this.supportedSourceLanguages = const {'auto'},
    this.supportedTargetLanguages = const {'zh-CN', 'zh-TW', 'en', 'ja', 'ko'},
  });

  final bool supportsStreaming;
  final bool supportsBatch;
  final bool supportsContextWindow;
  final bool supportsGlossary;
  final bool supportsSourceLanguageDetection;
  final int maxBatchItems;
  final int maxBatchChars;
  final int maxContextSentences;
  final Set<String> supportedSourceLanguages;
  final Set<String> supportedTargetLanguages;
}

/// One committed source/target pair kept in the sliding LLM context window.
final class CommittedSentence {
  const CommittedSentence({
    required this.utteranceId,
    required this.sourceText,
    required this.translatedText,
    this.mediaStartUs = const MediaTimeUs(0),
  });

  final String utteranceId;
  final String sourceText;
  final String translatedText;
  final MediaTimeUs mediaStartUs;
}

/// Lightweight sliding context and resolved glossary passed to a [TextTranslator].
/// Cleared immediately on room switch; regular chat messages are never mixed into broadcaster speech context.
final class TranslationContext {
  const TranslationContext({
    this.roomId = '',
    this.roomTitle = '',
    this.category = '',
    this.streamerName = '',
    this.recentSentences = const [],
    this.glossary = const {},
    this.glossaryRevision = 0,
  });

  final String roomId;
  final String roomTitle;
  final String category;
  final String streamerName;
  final List<CommittedSentence> recentSentences;
  final Map<String, String> glossary;
  final int glossaryRevision;
}

/// Structured item with explicit ID for batch translation (never rely on newline alignment).
final class TranslationItem {
  const TranslationItem({required this.id, required this.text});

  final String id;
  final String text;
}

/// Request to a [TextTranslator].
final class TranslationRequest {
  const TranslationRequest({
    required this.requestId,
    required this.epoch,
    required this.items,
    this.sourceLanguage = 'auto',
    required this.targetLanguage,
    this.context = const TranslationContext(),
    this.isPreview = false,
    this.isSuperChat = false,
    this.maxTokens,
    this.maxThreads = OfflineGuardrailSpec.maxSharedThreads,
    this.cancelToken,
  });

  final String requestId;
  final TranslationEpoch epoch;
  final List<TranslationItem> items;
  final String sourceLanguage;
  final String targetLanguage;
  final TranslationContext context;
  final bool isPreview;
  final bool isSuperChat;
  final int? maxTokens;

  /// Enforced thread budget for offline MT backends (`<= 2` shared across VAD+ASR+MT).
  final int maxThreads;

  /// Optional cooperative cancellation token propagated to pending HTTP calls (P0-3).
  final TranslationCancelToken? cancelToken;
}

/// Events returned by [TextTranslator.translate].
sealed class TranslationEvent {
  const TranslationEvent();
}

final class TranslationPartial extends TranslationEvent {
  const TranslationPartial({
    required this.requestId,
    required this.itemId,
    required this.text,
  });

  final String requestId;
  final String itemId;
  final String text;
}

final class TranslationResult extends TranslationEvent {
  const TranslationResult({
    required this.requestId,
    required this.itemId,
    required this.translatedText,
    this.detectedSourceLanguage = '',
  });

  final String requestId;
  final String itemId;
  final String translatedText;
  final String detectedSourceLanguage;
}

final class TranslationUsage extends TranslationEvent {
  const TranslationUsage({
    this.inputChars = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.estimatedCostCents = 0.0,
    this.isServerConfirmed = false,
  });

  final int inputChars;
  final int inputTokens;
  final int outputTokens;
  final double estimatedCostCents;
  final bool isServerConfirmed;
}

final class TranslationFailure extends TranslationEvent {
  const TranslationFailure({required this.requestId, required this.error});

  final String requestId;
  final TranslationError error;
}

/// Unified text translation contract covering LLM, MT (DeepL), Companion, and offline MT.
abstract interface class TextTranslator {
  String get id;
  String get displayName;
  TranslationMode get mode;
  TextCapabilities get capabilities;
  Stream<TranslationEvent> translate(TranslationRequest request);
  Future<ProviderHealthResult> testConnection();
}

/// Optional pricing-aware extension allowing the budget guard to reserve realistic
/// pre-dispatch cost per provider (e.g. DeepL Pro vs LLM token pricing, P1-14).
abstract interface class CostEstimatingTextTranslator
    implements TextTranslator {
  double estimateRequestCostCents({required int inputChars, int itemCount = 1});
}

/// Connection test & capability discovery probe result (`testConnection()`).
final class ProviderHealthResult {
  const ProviderHealthResult({
    required this.ok,
    required this.authenticated,
    required this.latencyMs,
    this.supportsNativeFinal = false,
    this.serverVersion = '',
    this.availableModels = const [],
    this.message = '',
    this.errorKind,
  });

  final bool ok;
  final bool authenticated;
  final int latencyMs;
  final bool supportsNativeFinal;
  final String serverVersion;
  final List<String> availableModels;
  final String message;
  final TranslationErrorKind? errorKind;
}

/// Discovered or configured PureLive Translate Companion host metadata.
final class CompanionHostInfo {
  const CompanionHostInfo({
    required this.id,
    required this.name,
    required this.baseUri,
    this.accelerator = 'cpu',
    this.latencyMs = 0,
    this.requiresPairing = true,
    this.tlsFingerprint = '',
    this.version = '',
    this.models = const [],
  });

  final String id;
  final String name;
  final Uri baseUri;
  final String accelerator;
  final int latencyMs;
  final bool requiresPairing;
  final String tlsFingerprint;
  final String version;
  final List<String> models;
}

/// Platform-local secure credential store contract implemented in `packages/adapters`.
/// Stored strictly on this device; permanently excluded from WebDAV & LAN sync.
abstract interface class TranslationSecretStore {
  Future<String?> readApiKey(String providerId);
  Future<void> writeApiKey(String providerId, String value);
  Future<void> deleteApiKey(String providerId);

  Future<String?> readCustomEndpoint(String providerId);
  Future<void> writeCustomEndpoint(String providerId, String value);
  Future<void> deleteCustomEndpoint(String providerId);

  Future<({String host, String token, String tlsFingerprint})?>
  readCompanionCredentials();
  Future<void> writeCompanionCredentials({
    required String host,
    required String token,
    String tlsFingerprint = '',
  });
  Future<void> clearCompanionCredentials();

  String maskSecret(String secret);
}
