import 'package:live_translate/src/contracts/subtitle_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:meta/meta.dart';

/// Unified runtime state of the translation subsystem.
enum TranslationRuntimeState {
  /// Master switch is off; strictly zero overhead.
  off,

  /// Initializing providers or subtitle bridges.
  preparing,

  /// Actively translating or tracking subtitles.
  active,

  /// Displaying committed historical transcript during timeshift/seek.
  historical,

  /// Temporarily suspended (backgrounded, screen locked, paused, or cast).
  suspended,

  /// Partially active under guardrails, preemption, speed limit, or budget cap.
  degraded,

  /// Requested input/engine combination is unavailable on current hardware/stream.
  unavailable,

  /// Unrecoverable or repeated transport/auth/model failure.
  failed,
}

/// Structured reason explaining why a session entered its current runtime state.
enum TranslationStateReason {
  /// Normal operation with no restriction.
  none,

  /// Disabled by user master switch.
  userDisabled,

  /// Playback is paused by user.
  userPaused,

  /// App moved to background.
  backgrounded,

  /// Device screen is locked.
  screenLocked,

  /// Preempted by an active recording session.
  recordPreempted,

  /// Degraded by thermal throttling or sustained RTF overload.
  thermalOrRtf,

  /// Degraded by offline AI memory limit.
  memoryLimit,

  /// Session or daily cloud budget limit reached.
  budgetExhausted,

  /// Playback speed exceeded speech provider realtime factor limit.
  speedExceeded,

  /// No compatible synchronized audio source available.
  noAudioSource,

  /// Standalone window or DLNA cast without synchronized audio tap.
  standaloneOrCastNoAudio,

  /// Hardware does not meet offline PureLive AI admission criteria.
  hardwareUnsupported,

  /// Provider authentication failed.
  authFailed,

  /// Network or transport error occurred.
  networkError,

  /// Offline model failed to load or verify.
  modelLoadFailed,

  /// MultiView mixed audio mode has no pinned speech cell.
  mixAudioUnassigned,

  /// All MultiView cells are muted without an explicit speech cell.
  allMuted,

  /// Device telemetry or hardware video decoding is still being probed.
  hwDecodeProbing,

  /// Software video decoding pauses local speech while subtitles and text remain available.
  softwareVideoDecode,
}

/// Device thermal state reported by the host platform.
enum ThermalSeverity {
  /// Normal operating temperature.
  nominal,

  /// Slightly elevated temperature.
  fair,

  /// Serious thermal throttling; disables preview translation immediately.
  serious,

  /// Critical thermal throttling; disables local MT immediately.
  critical,
}

/// Capability matrix negotiated from active input source, mode, and providers.
final class TranslationCapabilities {
  /// Creates a negotiated capability snapshot.
  const new({
    this.supportsCaptionOverlay = true,
    this.supportsTextTranslation = false,
    this.supportsSpeech = false,
    this.supportsSourceText = false,
    this.supportsTranslatedText = false,
    this.supportsExistingSubtitles = true,
    this.supportsRecordingSrt = false,
    this.supportsNativeFinal = false,
    this.supportsGlossary = false,
    this.supportsContextWindow = false,
    this.maxInputRealtimeFactor = 2.0,
    this.unavailableReason = '',
  });

  /// Fully disabled capabilities used when translation is OFF.
  static const disabled = TranslationCapabilities(supportsCaptionOverlay: false, supportsExistingSubtitles: false);

  /// Whether the live caption overlay may render.
  final bool supportsCaptionOverlay;

  /// Whether text translation (captions, SuperChat, chat) is available.
  final bool supportsTextTranslation;

  /// Whether speech recognition or direct speech translation is available.
  final bool supportsSpeech;

  /// Whether source text can be produced by subtitles or speech.
  final bool supportsSourceText;

  /// Whether translated text can be produced.
  final bool supportsTranslatedText;

  /// Whether existing embedded/VOD subtitle tracks can be read.
  final bool supportsExistingSubtitles;

  /// Whether recording `.srt` post-processing is supported.
  final bool supportsRecordingSrt;

  /// Whether the active speech provider emits native `final` events.
  final bool supportsNativeFinal;

  /// Whether glossary terms are accepted by the active text translator.
  final bool supportsGlossary;

  /// Whether sliding sentence context is accepted by the active text translator.
  final bool supportsContextWindow;

  /// Maximum playback speed factor supported for live speech input.
  final double maxInputRealtimeFactor;

  /// Human-readable unavailability reason when capabilities are restricted.
  final String unavailableReason;

  /// Whether both source and translated lines are available for bilingual mode.
  bool get supportsBilingual => supportsSourceText && supportsTranslatedText;

  /// Whether [mode] can be rendered with the active capabilities.
  bool supportsDisplayMode(TranslationDisplayMode mode) => switch (mode) {
    TranslationDisplayMode.bilingual => supportsBilingual,
    TranslationDisplayMode.targetOnly => supportsTranslatedText,
    TranslationDisplayMode.sourceOnly => supportsSourceText,
  };

  /// Resolves [requested] to the closest supported display mode.
  TranslationDisplayMode resolveDisplayMode(TranslationDisplayMode requested) {
    if (supportsDisplayMode(requested)) return requested;
    if (supportsTranslatedText) return TranslationDisplayMode.targetOnly;
    if (supportsSourceText) return TranslationDisplayMode.sourceOnly;
    return requested;
  }
}

/// Global authorization formula enforcing OFF == strictly zero overhead.
final class TranslationAuthorization {
  /// Creates an authorization bitset.
  const new({
    required this.effectiveCaption,
    required this.effectiveSuperChat,
    required this.effectiveVisibleChat,
    required this.effectiveSpeech,
  });

  /// Evaluates authorization from preferences, capabilities, lease, and budget.
  factory evaluate({
    required bool sessionEnabled,
    required bool captionEnabled,
    required bool scPreference,
    required bool chatPreference,
    required bool speechRequired,
    required TranslationCapabilities capabilities,
    required bool leaseGranted,
    required bool resourceGranted,
    required bool budgetGranted,
  }) {
    if (!sessionEnabled) return none;
    return TranslationAuthorization(
      effectiveCaption: captionEnabled && capabilities.supportsCaptionOverlay,
      effectiveSuperChat: scPreference && capabilities.supportsTextTranslation && budgetGranted,
      effectiveVisibleChat: chatPreference && capabilities.supportsTextTranslation && budgetGranted,
      effectiveSpeech:
          speechRequired && capabilities.supportsSpeech && leaseGranted && resourceGranted && budgetGranted,
    );
  }

  /// Everything unauthorized (used when master switch is OFF or suspended).
  static const none = TranslationAuthorization(
    effectiveCaption: false,
    effectiveSuperChat: false,
    effectiveVisibleChat: false,
    effectiveSpeech: false,
  );

  /// Whether the live caption pipeline is authorized.
  final bool effectiveCaption;

  /// Whether SuperChat sidecar translation is authorized.
  final bool effectiveSuperChat;

  /// Whether visible regular chat sidecar translation is authorized.
  final bool effectiveVisibleChat;

  /// Whether speech audio capture and ASR/E2E dispatch is authorized.
  final bool effectiveSpeech;

  /// Whether any translation sub-channel is currently authorized.
  bool get anyActive => effectiveCaption || effectiveSuperChat || effectiveVisibleChat || effectiveSpeech;
}

/// How the active MultiView speech lease was granted.
enum MultiViewLeaseMode {
  /// Follows the single audible cell.
  audioFollower,

  /// Explicitly pinned cell while mixed audio is active.
  mixPinned,

  /// Explicitly chosen cell while all cells are muted.
  mutedExplicit,
}

/// Unique speech translation ownership lease for MultiView (`activeSpeechLeaseCount <= 1`).
@immutable
final class TranslationLease {
  /// Creates an immutable speech lease.
  const new({
    required this.cellId,
    required this.roomId,
    required this.inputGeneration,
    required this.leaseGeneration,
    this.audioTrackEpoch = 0,
    this.providerEpoch = 0,
    this.mode = MultiViewLeaseMode.audioFollower,
  });

  /// Owning MultiView cell identifier.
  final String cellId;

  /// Owning room key.
  final String roomId;

  /// Input generation bound to this lease.
  final int inputGeneration;

  /// Audio track epoch bound to this lease.
  final int audioTrackEpoch;

  /// Provider epoch bound to this lease.
  final int providerEpoch;

  /// Strictly monotonic lease generation counter.
  final int leaseGeneration;

  /// Lease selection mode.
  final MultiViewLeaseMode mode;

  @override
  bool operator ==(Object other) =>
      other is TranslationLease &&
      other.cellId == cellId &&
      other.roomId == roomId &&
      other.inputGeneration == inputGeneration &&
      other.audioTrackEpoch == audioTrackEpoch &&
      other.providerEpoch == providerEpoch &&
      other.leaseGeneration == leaseGeneration &&
      other.mode == mode;

  @override
  int get hashCode =>
      Object.hash(cellId, roomId, inputGeneration, audioTrackEpoch, providerEpoch, leaseGeneration, mode);
}

/// Complete observable runtime snapshot for UI banners, drawers, and diagnostics.
final class TranslationRuntimeSnapshot {
  /// Creates an immutable runtime snapshot.
  const new({
    this.state = TranslationRuntimeState.off,
    this.reason = TranslationStateReason.userDisabled,
    this.epoch = const TranslationEpoch(),
    this.activeMode = TranslationMode.cloudByok,
    this.activeInputSource = TranslationInputSource.autoPreferExisting,
    this.activeDisplayMode = TranslationDisplayMode.bilingual,
    this.capabilities = TranslationCapabilities.disabled,
    this.authorization = TranslationAuthorization.none,
    this.activeLease,
    this.renderOwner = SubtitleRenderOwner.none,
    this.previewDisabledByGuardrail = false,
    this.localMtDisabledByGuardrail = false,
    this.localAsrDisabledByGuardrail = false,
    this.sessionCostCents = 0.0,
    this.dailyCostCents = 0.0,
    this.serverUsageAvailable = false,
    this.currentRtf = 0.0,
    this.estimatedAiMemoryBytes = 0,
    this.thermalSeverity = ThermalSeverity.nominal,
    this.message = '',
  });

  /// Current runtime state.
  final TranslationRuntimeState state;

  /// Structured reason for [state].
  final TranslationStateReason reason;

  /// Active generation fence.
  final TranslationEpoch epoch;

  /// Active inference placement mode.
  final TranslationMode activeMode;

  /// Active input source policy.
  final TranslationInputSource activeInputSource;

  /// Effective display mode resolved against active capabilities.
  final TranslationDisplayMode activeDisplayMode;

  /// Active negotiated capabilities.
  final TranslationCapabilities capabilities;

  /// Active channel authorization flags.
  final TranslationAuthorization authorization;

  /// Active MultiView speech lease, if any.
  final TranslationLease? activeLease;

  /// Current visual subtitle render owner.
  final SubtitleRenderOwner renderOwner;

  /// Whether preview translation is suppressed by offline guardrails.
  final bool previewDisabledByGuardrail;

  /// Whether offline MT is suppressed by guardrails.
  final bool localMtDisabledByGuardrail;

  /// Whether offline ASR is suppressed by guardrails.
  final bool localAsrDisabledByGuardrail;

  /// Accumulated cloud session cost in cents.
  final double sessionCostCents;

  /// Accumulated cloud daily cost in cents.
  final double dailyCostCents;

  /// Whether at least one server-confirmed usage response was received.
  final bool serverUsageAvailable;

  /// Latest observed offline real-time factor.
  final double currentRtf;

  /// Latest estimated offline AI memory footprint in bytes.
  final int estimatedAiMemoryBytes;

  /// Latest reported device thermal severity.
  final ThermalSeverity thermalSeverity;

  /// Optional human-readable status message.
  final String message;

  /// Returns a copy with selected fields replaced.
  TranslationRuntimeSnapshot copyWith({
    TranslationRuntimeState? state,
    TranslationStateReason? reason,
    TranslationEpoch? epoch,
    TranslationMode? activeMode,
    TranslationInputSource? activeInputSource,
    TranslationDisplayMode? activeDisplayMode,
    TranslationCapabilities? capabilities,
    TranslationAuthorization? authorization,
    TranslationLease? activeLease,
    bool clearActiveLease = false,
    SubtitleRenderOwner? renderOwner,
    bool? previewDisabledByGuardrail,
    bool? localMtDisabledByGuardrail,
    bool? localAsrDisabledByGuardrail,
    double? sessionCostCents,
    double? dailyCostCents,
    bool? serverUsageAvailable,
    double? currentRtf,
    int? estimatedAiMemoryBytes,
    ThermalSeverity? thermalSeverity,
    String? message,
  }) => TranslationRuntimeSnapshot(
    state: state ?? this.state,
    reason: reason ?? this.reason,
    epoch: epoch ?? this.epoch,
    activeMode: activeMode ?? this.activeMode,
    activeInputSource: activeInputSource ?? this.activeInputSource,
    activeDisplayMode: activeDisplayMode ?? this.activeDisplayMode,
    capabilities: capabilities ?? this.capabilities,
    authorization: authorization ?? this.authorization,
    activeLease: clearActiveLease ? null : (activeLease ?? this.activeLease),
    renderOwner: renderOwner ?? this.renderOwner,
    previewDisabledByGuardrail: previewDisabledByGuardrail ?? this.previewDisabledByGuardrail,
    localMtDisabledByGuardrail: localMtDisabledByGuardrail ?? this.localMtDisabledByGuardrail,
    localAsrDisabledByGuardrail: localAsrDisabledByGuardrail ?? this.localAsrDisabledByGuardrail,
    sessionCostCents: sessionCostCents ?? this.sessionCostCents,
    dailyCostCents: dailyCostCents ?? this.dailyCostCents,
    serverUsageAvailable: serverUsageAvailable ?? this.serverUsageAvailable,
    currentRtf: currentRtf ?? this.currentRtf,
    estimatedAiMemoryBytes: estimatedAiMemoryBytes ?? this.estimatedAiMemoryBytes,
    thermalSeverity: thermalSeverity ?? this.thermalSeverity,
    message: message ?? this.message,
  );
}

/// Kind of read-only chat message submitted for sidecar translation.
enum TranslatableChatKind {
  /// Regular visible chat message.
  text,

  /// High-priority SuperChat / highlighted message.
  superChat,

  /// Non-translatable message kind (system, gift, notice).
  other,
}

/// Immutable read-only projection of a host chat message for sidecar translation.
///
/// Original host danmaku / SuperChat instances are never mutated.
final class TranslatableChatMessage {
  /// Creates an immutable chat translation input projection.
  const new({required this.kind, required this.plainText, this.senderName = ''});

  /// Classification governing priority and channel authorization.
  final TranslatableChatKind kind;

  /// Plain text stripped of emote markers.
  final String plainText;

  /// Optional sender display name.
  final String senderName;
}

/// Read-only sidecar translation attached to a chat or SuperChat item.
final class MessageTranslation {
  /// Creates an immutable sidecar translation note.
  const new({
    required this.presentationId,
    required this.roomKey,
    required this.translatedText,
    required this.targetLanguage,
    this.sourceText = '',
    this.phase = CaptionPhase.committed,
    this.isSuperChat = false,
    this.cacheKey = '',
  });

  /// Stable UI presentation identifier of the original message.
  final String presentationId;

  /// Room key owning the message.
  final String roomKey;

  /// Translated text to render read-only alongside the original message.
  final String translatedText;

  /// Target language tag.
  final String targetLanguage;

  /// Cleaned source text that produced [translatedText], used to guard against
  /// stale presentation-ID reuse across rapid room switches.
  final String sourceText;

  /// Caption phase (`committed` for chat/SC translations).
  final CaptionPhase phase;

  /// Whether this translation belongs to a SuperChat item.
  final bool isSuperChat;

  /// Deterministic LRU cache key used for this result.
  final String cacheKey;
}
