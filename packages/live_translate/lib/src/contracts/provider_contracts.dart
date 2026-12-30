import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/engine/slang_glossary_catalog.dart';

/// Operating mode of a [SpeechProvider].
enum SpeechMode {
  /// Streaming WebSocket / incremental ASR emitting partials and finals.
  streamingAsr,

  /// Chunked HTTP upload ASR (such as Whisper `/v1/audio/transcriptions`).
  chunkedAsr,

  /// End-to-end speech-to-target-text translation.
  directTranslation,
}

/// How silence frames are handled according to provider protocol requirements.
enum SilenceHandlingPolicy {
  /// Drop pure silence chunks before upload (e.g., chunked Whisper API).
  dropSilenceChunks,

  /// Keep minimal silence context so streaming/E2E models can finalize utterances.
  preserveSilenceContext,

  /// Send explicit end-of-speech / commit control event on silence boundaries.
  sendExplicitEndOfSpeech,
}

/// Cooperative cancellation token propagated from session/batch controllers
/// into pending HTTP and WebSocket transport operations.
final class TranslationCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  /// Whether [cancel] has been invoked.
  bool get isCancelled => _cancelled;

  /// Registers [listener], firing immediately if already cancelled.
  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  /// Unregisters [listener].
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  /// Synchronously marks this token cancelled and notifies all listeners once.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      try {
        listener();
      } on Object {
        // Isolate listener failures during synchronous cancellation.
      }
    }
  }
}

/// Per-mode capability overrides so fallback from streaming/direct to chunked ASR
/// never inherits continuous-audio or direct-translation promises.
final class SpeechModeCapabilities {
  /// Creates optional per-mode capability overrides.
  const new({
    this.emitsSourceText,
    this.emitsTranslatedText,
    this.supportsInterim,
    this.supportsNativeFinal,
    this.requiresContinuousAudio,
    this.silencePolicy,
  });

  /// Override for source text emission.
  final bool? emitsSourceText;

  /// Override for translated text emission.
  final bool? emitsTranslatedText;

  /// Override for interim partial results.
  final bool? supportsInterim;

  /// Override for provider-native finalization.
  final bool? supportsNativeFinal;

  /// Override for continuous audio requirement.
  final bool? requiresContinuousAudio;

  /// Override for silence handling policy.
  final SilenceHandlingPolicy? silencePolicy;
}

/// Capabilities declared by a concrete [SpeechProvider] + model combination.
final class SpeechCapabilities {
  /// Creates speech provider capabilities.
  const new({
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

  /// Supported speech modes.
  final Set<SpeechMode> modes;

  /// Accepted audio formats across modes.
  final List<AudioFormat> acceptedFormats;

  /// Mode-specific accepted audio formats for joint `(SpeechMode, AudioFormat)` negotiation.
  final Map<SpeechMode, List<AudioFormat>> acceptedFormatsByMode;

  /// Optional per-mode output & silence policy overrides.
  final Map<SpeechMode, SpeechModeCapabilities> modeOverrides;

  /// Timestamp granularity returned by this provider.
  final TimestampSupport timestamps;

  /// Whether this provider emits source transcripts.
  final bool emitsSourceText;

  /// Whether this provider emits translated text directly.
  final bool emitsTranslatedText;

  /// Whether incremental partial hypotheses are emitted.
  final bool supportsInterim;

  /// Whether the provider emits native endpoint-confirmed finals.
  final bool supportsNativeFinal;

  /// Whether interrupted sessions can be resumed seamlessly.
  final bool supportsResume;

  /// Whether silence frames must keep streaming continuously.
  final bool requiresContinuousAudio;

  /// Whether client-side VAD endpointing/commit is supported.
  final bool supportsClientEndpointing;

  /// Silence frame forwarding policy.
  final SilenceHandlingPolicy silencePolicy;

  /// Whether model `no_speech_prob` confidence is returned.
  final bool providesNoSpeechProb;

  /// Whether model `avg_logprob` confidence is returned.
  final bool providesAvgLogProb;

  /// Optional single-session maximum duration limit.
  final Duration? maxSessionDuration;

  /// Maximum playback speed factor supported.
  final double? maxRealtimeFactor;

  /// Returns accepted formats specifically for [mode].
  List<AudioFormat> formatsForMode(SpeechMode mode) => acceptedFormatsByMode[mode] ?? acceptedFormats;

  /// Resolves mode-specific capabilities for the negotiated [mode].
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
      emitsTranslatedText: o?.emitsTranslatedText ?? (!isChunked && emitsTranslatedText),
      supportsInterim: o?.supportsInterim ?? (!isChunked && supportsInterim),
      supportsNativeFinal: o?.supportsNativeFinal ?? supportsNativeFinal,
      supportsResume: supportsResume,
      requiresContinuousAudio: o?.requiresContinuousAudio ?? (!isChunked && requiresContinuousAudio),
      supportsClientEndpointing: supportsClientEndpointing,
      silencePolicy: o?.silencePolicy ?? (isChunked ? SilenceHandlingPolicy.dropSilenceChunks : silencePolicy),
      providesNoSpeechProb: providesNoSpeechProb,
      providesAvgLogProb: providesAvgLogProb,
      maxSessionDuration: maxSessionDuration,
      maxRealtimeFactor: maxRealtimeFactor,
    );
  }
}

/// Parameters for opening a [SpeechSession].
final class SpeechRequest {
  /// Creates a speech session request.
  const new({
    required this.epoch,
    required this.mode,
    this.format = AudioFormat.pcm16kMono,
    this.sourceLanguage = 'auto',
    this.effectiveAsrLanguage,
    this.targetLanguage = 'zh-CN',
    this.model = '',
    this.prompt = '',
    this.glossary = const {},
    this.silenceGateLevel = SilenceGateLevel.standard,
    this.maxThreads = OfflineGuardrailSpec.maxSharedThreads,
    this.cancelToken,
  });

  /// Epoch fence for this speech session.
  final TranslationEpoch epoch;

  /// Negotiated speech operating mode.
  final SpeechMode mode;

  /// Negotiated audio format.
  final AudioFormat format;

  /// Source language hint.
  final String sourceLanguage;

  /// Room-specific hint for ASR only.
  final String? effectiveAsrLanguage;

  /// Falls back to the caller's configured source language when no hint was supplied.
  String get resolvedAsrLanguage => effectiveAsrLanguage?.isNotEmpty == true ? effectiveAsrLanguage! : sourceLanguage;

  /// Target language tag (for direct translation).
  final String targetLanguage;

  /// Optional model override.
  final String model;

  /// Optional prompt/vocabulary hint.
  final String prompt;

  /// Resolved glossary entries for prompt biasing.
  final Map<String, String> glossary;

  /// Active silence gate level.
  final SilenceGateLevel silenceGateLevel;

  /// Shared offline execution thread cap (`<= 2`).
  final int maxThreads;

  /// Optional cooperative cancellation token propagated to WS/HTTP handshakes.
  final TranslationCancelToken? cancelToken;
}

/// Structured error categories for translation retry, circuit-breaker, and UX messaging.
enum TranslationErrorKind {
  /// Missing or rejected API key / pairing token / TLS certificate pin.
  authentication,

  /// Forbidden endpoint, model, or insecure LAN protocol violation.
  permission,

  /// Account quota or credits exhausted.
  quotaExceeded,

  /// HTTP 429 rate limited.
  rateLimited,

  /// Transport or socket connectivity error.
  network,

  /// Request or connection timeout.
  timeout,

  /// Remote streaming session expired.
  sessionExpired,

  /// Audio format or speech mode unsupported.
  unsupportedFormat,

  /// Language pair unsupported.
  unsupportedLanguage,

  /// Malformed response payload or protocol mismatch.
  protocol,

  /// Synchronized audio source lost.
  audioSourceLost,

  /// Service overloaded (5xx or backpressure ceiling).
  overloaded,

  /// Offline model missing or failed to initialize.
  modelUnavailable,

  /// Cooperatively cancelled.
  cancelled,

  /// Unexpected internal failure.
  internal,
}

/// Typed translation error.
final class TranslationError implements Exception {
  /// Creates a typed translation error.
  const new(this.kind, this.message, {this.statusCode, this.retryAfter, this.retryable = false});

  /// Error category.
  final TranslationErrorKind kind;

  /// Redacted human-readable description.
  final String message;

  /// Optional HTTP status code.
  final int? statusCode;

  /// Optional server `Retry-After` delay.
  final Duration? retryAfter;

  /// Whether retrying may succeed.
  final bool retryable;

  @override
  String toString() => 'TranslationError(${kind.name}${statusCode != null ? ':$statusCode' : ''}: $message)';
}

/// Unified speech recognition / direct speech translation events.
sealed class SpeechEvent {
  /// Base constructor for speech events.
  const new();
}

/// Interim incremental hypothesis emitted by a streaming speech session.
final class SpeechPartial extends SpeechEvent {
  /// Creates a partial hypothesis event.
  const new({
    required this.utteranceId,
    required this.revision,
    required this.text,
    this.startUs,
    this.endUs,
    this.noSpeechProb,
    this.avgLogProb,
    this.compressionRatio,
  });

  /// Session-local utterance identifier.
  final String utteranceId;

  /// Monotonic partial revision number.
  final int revision;

  /// Interim source text.
  final String text;

  /// Optional start media timestamp.
  final MediaTimeUs? startUs;

  /// Optional end media timestamp.
  final MediaTimeUs? endUs;

  /// Optional no-speech probability.
  final double? noSpeechProb;

  /// Optional average log-probability confidence.
  final double? avgLogProb;

  /// Optional text compression ratio (repetition indicator).
  final double? compressionRatio;
}

/// Finalized speech transcription event.
final class SpeechFinal extends SpeechEvent {
  /// Creates a finalized transcript event.
  const new({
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

  /// Session-local utterance identifier.
  final String utteranceId;

  /// Finalized source text.
  final String text;

  /// Optional start media timestamp.
  final MediaTimeUs? startUs;

  /// Optional end media timestamp.
  final MediaTimeUs? endUs;

  /// Whether finalized natively by the speech provider.
  final bool isNativeFinal;

  /// Optional no-speech probability.
  final double? noSpeechProb;

  /// Optional average log-probability confidence.
  final double? avgLogProb;

  /// Optional text compression ratio.
  final double? compressionRatio;

  /// Optional detected source language tag.
  final String detectedLanguage;
}

/// Direct speech-to-target-text translation event.
final class SpeechTranslation extends SpeechEvent {
  /// Creates a direct speech translation event.
  const new({
    required this.utteranceId,
    required this.revision,
    required this.targetText,
    required this.isFinal,
    this.sourceText,
    this.startUs,
    this.endUs,
    this.noSpeechProb,
  });

  /// Session-local utterance identifier.
  final String utteranceId;

  /// Monotonic revision number.
  final int revision;

  /// Optional correlated source text.
  final String? sourceText;

  /// Translated target text.
  final String targetText;

  /// Whether this translation is finalized.
  final bool isFinal;

  /// Optional start media timestamp.
  final MediaTimeUs? startUs;

  /// Optional end media timestamp.
  final MediaTimeUs? endUs;

  /// Optional no-speech probability.
  final double? noSpeechProb;
}

/// Explicit end-of-speech endpoint event from a speech provider.
final class SpeechEndpoint extends SpeechEvent {
  /// Creates an endpoint event.
  const new({required this.utteranceId, required this.mediaTimeUs});

  /// Utterance identifier reaching endpoint.
  final String utteranceId;

  /// Media timestamp of the endpoint.
  final MediaTimeUs mediaTimeUs;
}

/// Usage and cost telemetry emitted by a speech session.
final class SpeechUsage extends SpeechEvent {
  /// Creates a speech usage event.
  const new({
    this.audioSeconds = 0.0,
    this.billedAudioSeconds = 0.0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.audioOutputTokens = 0,
    this.estimatedCostCents = 0.0,
    this.isServerConfirmed = false,
  });

  /// Total audio seconds covered.
  final double audioSeconds;

  /// Billed audio seconds covered.
  final double billedAudioSeconds;

  /// Optional input token count.
  final int inputTokens;

  /// Optional output token count.
  final int outputTokens;

  /// Optional audio output token count.
  final int audioOutputTokens;

  /// Estimated or server-confirmed cost in cents.
  final double estimatedCostCents;

  /// Whether usage numbers came directly from server metadata.
  final bool isServerConfirmed;
}

/// Speech session failure event.
final class SpeechFailure extends SpeechEvent {
  /// Wraps [error].
  const new(this.error);

  /// Typed failure details.
  final TranslationError error;
}

/// Active streaming or chunked speech recognition session.
abstract interface class SpeechSession {
  /// Stream of recognition, translation, usage, and failure events.
  Stream<SpeechEvent> get events;

  /// Sends one timestamped audio frame (awaited only on translation worker queue).
  Future<void> send(TimedAudioFrame frame);

  /// Signals an end-of-utterance or end-of-input commit boundary.
  Future<void> finishInput();

  /// Cancels the session and closes underlying transports without hanging.
  Future<void> cancel();
}

/// Optional extension for speech sessions that support resetting decoder/recognizer state
/// across upstream audio gaps or discontinuities without tearing down the session.
abstract interface class ResettableSpeechSession implements SpeechSession {
  /// Flushes/resets recognizer and decoder state cleanly with bounded confirmation.
  Future<void> reset();
}

/// Optional extension for speech providers that support mid-stream audio format
/// renegotiation (for example 44.1 kHz / 48 kHz mono/stereo AAC with explicit ASC).
abstract interface class DynamicAudioFormatSpeechProvider implements SpeechProvider {
  /// Whether [format] can be handled dynamically by an already-open session.
  bool supportsDynamicAudioFormat(AudioFormat format);
}

/// Speech provider contract covering streaming ASR, chunked ASR, and E2E translation.
abstract interface class SpeechProvider {
  /// Stable provider identifier.
  String get id;

  /// Human-readable display name.
  String get displayName;

  /// Inference placement mode (`cloudByok`, `companion`, `localOffline`).
  TranslationMode get mode;

  /// Supported modes, formats, and silence handling policies.
  SpeechCapabilities get capabilities;

  /// Opens a new speech session for [request].
  Future<SpeechSession> open(SpeechRequest request);

  /// Probes connectivity, authentication, latency, and models.
  Future<ProviderHealthResult> testConnection();
}

/// Pricing-aware speech provider extension for accurate budget reservation and settlement.
abstract interface class CostEstimatingSpeechProvider implements SpeechProvider {
  /// Estimated cost in cents per minute of audio.
  double get estimatedCentsPerMinute;
}

/// Capabilities declared by a [TextTranslator].
final class TextCapabilities {
  /// Creates text translator capabilities.
  const new({
    this.supportsStreaming = false,
    this.supportsBatch = true,
    this.supportsContextWindow = false,
    this.supportsGlossary = false,
    this.supportsSourceLanguageDetection = true,
    this.usesDraftPreviewTier = false,
    this.usesLightweightNativeChatExecutor = false,
    this.maxBatchItems = 16,
    this.maxBatchChars = 2000,
    this.maxContextSentences = 5,
    this.supportedSourceLanguages = const {'auto'},
    this.supportedTargetLanguages = const {'zh-CN', 'zh-TW', 'en', 'ja', 'ko'},
  });

  /// Whether partial streaming translations are supported.
  final bool supportsStreaming;

  /// Whether multi-item batch translation is supported.
  final bool supportsBatch;

  /// Whether recent committed sentence context is supported.
  final bool supportsContextWindow;

  /// Whether glossary terms are supported.
  final bool supportsGlossary;

  /// Whether automatic source language detection is supported.
  final bool supportsSourceLanguageDetection;

  /// When true, previews use a lightweight instant draft model (e.g. ML Kit) while
  /// committed finals upgrade to a higher-quality model (e.g. Hy-MT3-1.8B), so
  /// finals must NOT skip neural refinement just because preview source text matched.
  final bool usesDraftPreviewTier;

  /// When true, regular chat/danmaku and lightweight speech previews execute on a
  /// non-blocking OS-managed native NMT executor (Android ML Kit) rather than the
  /// local C++ LLM isolate, avoiding permit starvation behind Hy-MT3 1.8B speech finals.
  final bool usesLightweightNativeChatExecutor;

  /// Maximum items per single batch request.
  final int maxBatchItems;

  /// Maximum total characters per single batch request.
  final int maxBatchChars;

  /// Maximum context sentences accepted.
  final int maxContextSentences;

  /// Supported source language codes.
  final Set<String> supportedSourceLanguages;

  /// Supported target language codes.
  final Set<String> supportedTargetLanguages;
}

/// One committed source/target pair kept in the sliding LLM context window.
final class CommittedSentence {
  /// Creates a committed context sentence pair.
  const new({
    required this.utteranceId,
    required this.sourceText,
    required this.translatedText,
    this.mediaStartUs = const MediaTimeUs(0),
  });

  /// Utterance identifier.
  final String utteranceId;

  /// Committed source sentence.
  final String sourceText;

  /// Committed target translation.
  final String translatedText;

  /// Media start timestamp used for chronological ordering.
  final MediaTimeUs mediaStartUs;
}

/// Lightweight sliding context and resolved glossary passed to a [TextTranslator].
final class TranslationContext {
  /// Creates a translation context payload.
  const new({
    this.roomId = '',
    this.roomTitle = '',
    this.category = '',
    this.streamerName = '',
    this.recentSentences = const [],
    this.glossary = const {},
    this.glossaryEntries = const [],
    this.glossaryRevision = 0,
    this.builtInSlangEnabled = true,
    this.enabledSlangPacks = SlangPackCategory.defaultEnabledIds,
  });

  /// Room identifier.
  final String roomId;

  /// Optional livestream room title.
  final String roomTitle;

  /// Optional livestream category.
  final String category;

  /// Optional streamer display name.
  final String streamerName;

  /// Recent committed dialogue sentences (`3..5` recommended).
  final List<CommittedSentence> recentSentences;

  /// Resolved glossary map (`source -> target`).
  final Map<String, String> glossary;

  /// Rich resolved [GlossaryEntry] rules preserving `matchMode` (`contains`, `exact`, `regex`, `keepOriginal`).
  final List<GlossaryEntry> glossaryEntries;

  /// Monotonic glossary revision.
  final int glossaryRevision;

  /// Whether curated built-in live-streaming/gaming slang conversion is enabled.
  final bool builtInSlangEnabled;

  /// Active built-in [SlangPackCategory.id] list when [builtInSlangEnabled] is true.
  final List<String> enabledSlangPacks;
}

/// Structured item with explicit ID for batch translation.
final class TranslationItem {
  /// Creates an ID-keyed translation item.
  const new({required this.id, required this.text});

  /// Stable request-local item ID.
  final String id;

  /// Source text to translate.
  final String text;
}

/// Request to a [TextTranslator].
final class TranslationRequest {
  /// Creates a text translation request.
  const new({
    required this.requestId,
    required this.epoch,
    required this.items,
    required this.targetLanguage,
    this.sourceLanguage = 'auto',
    this.context = const TranslationContext(),
    this.isPreview = false,
    this.isSuperChat = false,
    this.isChat = false,
    this.maxTokens,
    this.maxThreads = OfflineGuardrailSpec.maxSharedThreads,
    this.cancelToken,
  });

  /// Unique request identifier.
  final String requestId;

  /// Generation fence for staleness checks.
  final TranslationEpoch epoch;

  /// Items to translate in this batch.
  final List<TranslationItem> items;

  /// Source language hint.
  final String sourceLanguage;

  /// Target language tag.
  final String targetLanguage;

  /// Dialogue context and resolved glossary.
  final TranslationContext context;

  /// Whether this request is a stabilized preview rather than a final commit.
  final bool isPreview;

  /// Whether this request is a high-priority SuperChat translation.
  final bool isSuperChat;

  /// Whether this request is regular live chat / danmaku (routes to fast Tier-1 on two-tier engines).
  final bool isChat;

  /// Optional output token ceiling.
  final int? maxTokens;

  /// Enforced shared thread cap for offline MT (`<= 2`).
  final int maxThreads;

  /// Cooperative cancellation token propagated to pending HTTP calls.
  final TranslationCancelToken? cancelToken;
}

/// Events returned by [TextTranslator.translate].
sealed class TranslationEvent {
  /// Base constructor for text translation events.
  const new();
}

/// Incremental partial translation text event.
final class TranslationPartial extends TranslationEvent {
  /// Creates a partial translation event.
  const new({required this.requestId, required this.itemId, required this.text});

  /// Originating request ID.
  final String requestId;

  /// Item ID within the batch.
  final String itemId;

  /// Partial translated text.
  final String text;
}

/// Final translated text for one batch item.
final class TranslationResult extends TranslationEvent {
  /// Creates a completed translation result event.
  const new({
    required this.requestId,
    required this.itemId,
    required this.translatedText,
    this.detectedSourceLanguage = '',
    this.isSameLanguage = false,
    this.isFallbackTier = false,
  });

  /// Originating request ID.
  final String requestId;

  /// Item ID within the batch.
  final String itemId;

  /// Completed translated text.
  final String translatedText;

  /// Optional detected source language code.
  final String detectedSourceLanguage;

  /// Whether the source text is already in the target language (benign source-only success, never a failure).
  final bool isSameLanguage;

  /// Whether a high-tier translator fell back to a lighter tier (e.g. HY-MT -> ML Kit),
  /// signaling outer caches not to poison higher-tier cache entries with fallback output.
  final bool isFallbackTier;
}

/// Token/character usage and cost telemetry for a text translation call.
final class TranslationUsage extends TranslationEvent {
  /// Creates a text translation usage event.
  const new({
    this.inputChars = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.estimatedCostCents = 0.0,
    this.isServerConfirmed = false,
  });

  /// Input character count (Unicode code points).
  final int inputChars;

  /// Prompt/input token count.
  final int inputTokens;

  /// Completion/output token count.
  final int outputTokens;

  /// Estimated or billed cost in cents.
  final double estimatedCostCents;

  /// Whether usage came from server-confirmed billing fields.
  final bool isServerConfirmed;
}

/// Failure event for a text translation request.
final class TranslationFailure extends TranslationEvent {
  /// Creates a failure event.
  const new({required this.requestId, required this.error});

  /// Originating request ID.
  final String requestId;

  /// Typed error details.
  final TranslationError error;
}

/// Unified text translation contract covering LLM, MT (DeepL), Companion, and offline MT.
abstract interface class TextTranslator {
  /// Stable provider identifier.
  String get id;

  /// Human-readable display name.
  String get displayName;

  /// Inference placement mode.
  TranslationMode get mode;

  /// Supported batch, glossary, and context capabilities.
  TextCapabilities get capabilities;

  /// Translates [request], yielding usage, results, or failures.
  Stream<TranslationEvent> translate(TranslationRequest request);

  /// Probes authentication, latency, and available models.
  Future<ProviderHealthResult> testConnection();
}

/// Pricing-aware text translator extension for pre-dispatch budget reservation.
abstract interface class CostEstimatingTextTranslator implements TextTranslator {
  /// Estimates pre-dispatch request cost in cents.
  double estimateRequestCostCents({required int inputChars, int itemCount = 1});
}

/// Connection test & capability discovery probe result (`testConnection()`).
final class ProviderHealthResult {
  /// Creates a health probe result.
  const new({
    required this.ok,
    required this.authenticated,
    required this.latencyMs,
    this.supportsNativeFinal = false,
    this.serverVersion = '',
    this.availableModels = const [],
    this.message = '',
    this.errorKind,
  });

  /// Whether the service is reachable and healthy.
  final bool ok;

  /// Whether credentials were accepted.
  final bool authenticated;

  /// Round-trip latency in milliseconds.
  final int latencyMs;

  /// Whether streaming speech supports native `final` events.
  final bool supportsNativeFinal;

  /// Optional remote server version string.
  final String serverVersion;

  /// Discovered model identifiers.
  final List<String> availableModels;

  /// Human-readable summary message.
  final String message;

  /// Optional error category when [ok] is false.
  final TranslationErrorKind? errorKind;
}

/// Discovered or configured PureLive Translate Companion host metadata.
final class CompanionHostInfo {
  /// Creates Companion host metadata.
  const new({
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

  /// Host identifier.
  final String id;

  /// Host display name.
  final String name;

  /// Base HTTP/HTTPS URI.
  final Uri baseUri;

  /// Hardware accelerator reported by host (`cpu`, `cuda`, `metal`, etc.).
  final String accelerator;

  /// Last probed latency in milliseconds.
  final int latencyMs;

  /// Whether pairing token is required.
  final bool requiresPairing;

  /// Optional pinned TLS SHA-256 certificate fingerprint.
  final String tlsFingerprint;

  /// Companion server version string.
  final String version;

  /// Available models exposed by this host.
  final List<String> models;
}

/// Platform-local secure credential store contract implemented in `live_store`.
///
/// Stored strictly on this device; permanently excluded from WebDAV & LAN sync.
abstract interface class TranslationSecretStore {
  /// Reads the local API key for [providerId], or null when unset.
  Future<String?> readApiKey(String providerId);

  /// Persists the local API key for [providerId].
  Future<void> writeApiKey(String providerId, String value);

  /// Deletes the local API key for [providerId].
  Future<void> deleteApiKey(String providerId);

  /// Reads the local custom base URL for [providerId], or null when unset.
  Future<String?> readCustomEndpoint(String providerId);

  /// Persists the local custom base URL for [providerId].
  Future<void> writeCustomEndpoint(String providerId, String value);

  /// Deletes the local custom base URL for [providerId].
  Future<void> deleteCustomEndpoint(String providerId);

  /// Reads local Companion host, pairing token, and optional TLS fingerprint.
  Future<({String host, String token, String tlsFingerprint})?> readCompanionCredentials();

  /// Persists local Companion credentials.
  Future<void> writeCompanionCredentials({required String host, required String token, String tlsFingerprint = ''});

  /// Clears local Companion credentials.
  Future<void> clearCompanionCredentials();

  /// Returns a UI-safe masked preview of [secret].
  String maskSecret(String secret);
}

/// Minimal injectable bidirectional WebSocket transport contract for providers and tests.
abstract interface class TranslationSocketDuplex {
  /// Incoming binary or UTF-8-encoded frames.
  Stream<List<int>> get frames;

  /// Enqueues binary bytes to the socket.
  void write(List<int> data);

  /// Closes the underlying socket.
  Future<void> close();
}

/// Optional text-frame extension for [TranslationSocketDuplex].
abstract interface class TranslationTextDuplex implements TranslationSocketDuplex {
  /// Sends a UTF-8 text WebSocket frame.
  void sendText(String text);
}

/// Optional injectable WebSocket dialer for unit tests and custom networking.
abstract interface class TranslationSocketDialer {
  /// Opens a WebSocket connection to [uri] with optional [headers].
  Future<TranslationSocketDuplex> dial(Uri uri, {Map<String, String> headers = const {}});
}
