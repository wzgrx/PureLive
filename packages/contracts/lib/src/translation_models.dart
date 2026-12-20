part of '../astra_contracts.dart';

/// Local-only accounting. One unit is a millionth of a cent. Changes are
/// atomic across hosts using the same profile. A zero delta reads only.
/// A ceiling applies to positive reservations, never a usage settlement.
abstract interface class TranslationDailyLedger {
  ({int total, bool applied}) adjustTranslationUsage(
    int day,
    int delta, {
    int exclusiveLimit = 0,
  });
}

/// Explicit settings entry. A disabled player never loads the journal
/// merely to draw a room or ask whether translation is enabled.
abstract interface class TranslationUsageAccess {
  void refreshTranslationUsage();
}

/// Four strictly isolated integer-microsecond time domains.
/// Never mix wall-clock time with media scheduling or recording clocks.
extension type const SourceTimeUs(int us) implements int {}

extension type const MediaTimeUs(int us) implements int {}

extension type const MonotonicTimeUs(int us) implements int {}

extension type const RecordTimeUs(int us) implements int {}

/// Single shared process-wide monotonic clock shared by contracts, media, and application
/// so all timeline anchors and consumers use one common Stopwatch origin (P1-24).
abstract final class TranslationClock {
  static final Stopwatch _stopwatch = Stopwatch()..start();

  static int nowUs() => _stopwatch.elapsedMicroseconds;

  static MonotonicTimeUs nowMonotonic() =>
      MonotonicTimeUs(_stopwatch.elapsedMicroseconds);
}

/// Multi-dimensional generation fence layered atop `PlaybackSession.inputGeneration`.
/// Any seek, audio track switch, provider switch, or room/source change increments
/// the corresponding epoch so stale async transcripts/translations are dropped with 0 pollution.
final class TranslationEpoch {
  const TranslationEpoch({
    this.sessionGeneration = 0,
    this.sourceGeneration = 0,
    this.seekEpoch = 0,
    this.audioTrackEpoch = 0,
    this.providerEpoch = 0,
  });

  final int sessionGeneration;
  final int sourceGeneration;
  final int seekEpoch;
  final int audioTrackEpoch;
  final int providerEpoch;

  TranslationEpoch nextSession() => TranslationEpoch(
    sessionGeneration: sessionGeneration + 1,
    sourceGeneration: 0,
    seekEpoch: 0,
    audioTrackEpoch: 0,
    providerEpoch: providerEpoch,
  );

  TranslationEpoch nextSource() => TranslationEpoch(
    sessionGeneration: sessionGeneration,
    sourceGeneration: sourceGeneration + 1,
    seekEpoch: 0,
    audioTrackEpoch: 0,
    providerEpoch: providerEpoch,
  );

  TranslationEpoch nextSeek() => TranslationEpoch(
    sessionGeneration: sessionGeneration,
    sourceGeneration: sourceGeneration,
    seekEpoch: seekEpoch + 1,
    audioTrackEpoch: audioTrackEpoch,
    providerEpoch: providerEpoch,
  );

  TranslationEpoch nextAudioTrack() => TranslationEpoch(
    sessionGeneration: sessionGeneration,
    sourceGeneration: sourceGeneration,
    seekEpoch: seekEpoch,
    audioTrackEpoch: audioTrackEpoch + 1,
    providerEpoch: providerEpoch,
  );

  TranslationEpoch nextProvider() => TranslationEpoch(
    sessionGeneration: sessionGeneration,
    sourceGeneration: sourceGeneration,
    seekEpoch: seekEpoch,
    audioTrackEpoch: audioTrackEpoch,
    providerEpoch: providerEpoch + 1,
  );

  bool matches(TranslationEpoch other) => this == other;

  /// A seek may revisit text finalized before it. A different room session,
  /// stream origin or audio track must never supply text at the same PTS.
  /// This weaker comparison is only for reading already committed history.
  bool sharesPlaybackClock(TranslationEpoch other) =>
      sessionGeneration == other.sessionGeneration &&
      sourceGeneration == other.sourceGeneration &&
      audioTrackEpoch == other.audioTrackEpoch;

  @override
  bool operator ==(Object other) =>
      other is TranslationEpoch &&
      other.sessionGeneration == sessionGeneration &&
      other.sourceGeneration == sourceGeneration &&
      other.seekEpoch == seekEpoch &&
      other.audioTrackEpoch == audioTrackEpoch &&
      other.providerEpoch == providerEpoch;

  @override
  int get hashCode => Object.hash(
    sessionGeneration,
    sourceGeneration,
    seekEpoch,
    audioTrackEpoch,
    providerEpoch,
  );

  @override
  String toString() =>
      'TranslationEpoch(s:$sessionGeneration,src:$sourceGeneration,'
      'seek:$seekEpoch,aud:$audioTrackEpoch,prov:$providerEpoch)';
}

/// Immutable integer-microsecond mapping anchor bridging SourceTime, MediaTime, and MonotonicTime.
final class TimelineAnchor {
  const TimelineAnchor({
    required this.epoch,
    required this.sourceTimeUs,
    required this.mediaTimeUs,
    required this.monotonicTimeUs,
    this.playbackRate = 1.0,
    this.isLiveEdge = true,
  });

  final TranslationEpoch epoch;
  final SourceTimeUs sourceTimeUs;
  final MediaTimeUs mediaTimeUs;
  final MonotonicTimeUs monotonicTimeUs;
  final double playbackRate;
  final bool isLiveEdge;

  /// Maps a source PTS (`SourceTimeUs`) into normalized `MediaTimeUs`.
  MediaTimeUs mapSourceToMedia(SourceTimeUs sourceUs) =>
      MediaTimeUs(mediaTimeUs.us + (sourceUs.us - sourceTimeUs.us));

  /// Estimates current `MediaTimeUs` from monotonic elapsed time while playing.
  MediaTimeUs estimateMediaAt(
    MonotonicTimeUs nowMonotonicUs, {
    bool paused = false,
  }) {
    if (paused || playbackRate <= 0) return mediaTimeUs;
    final elapsedUs = nowMonotonicUs.us - monotonicTimeUs.us;
    if (elapsedUs <= 0) return mediaTimeUs;
    return MediaTimeUs(mediaTimeUs.us + (elapsedUs * playbackRate).round());
  }
}

/// Metadata describing an embedded, live, or external subtitle track.
final class SubtitleTrackInfo {
  const SubtitleTrackInfo({
    required this.id,
    this.language = '',
    this.title = '',
    this.codec = '',
    this.isExternal = false,
    this.isImageBased = false,
    this.isSelected = false,
    this.uri,
  });

  final String id;
  final String language;
  final String title;
  final String codec;
  final bool isExternal;
  final bool isImageBased;
  final bool isSelected;
  final Uri? uri;

  SubtitleTrackInfo copyWith({bool? isSelected}) => SubtitleTrackInfo(
    id: id,
    language: language,
    title: title,
    codec: codec,
    isExternal: isExternal,
    isImageBased: isImageBased,
    isSelected: isSelected ?? this.isSelected,
    uri: uri,
  );

  @override
  bool operator ==(Object other) =>
      other is SubtitleTrackInfo &&
      other.id == id &&
      other.language == language &&
      other.title == title &&
      other.codec == codec &&
      other.isExternal == isExternal &&
      other.isImageBased == isImageBased &&
      other.isSelected == isSelected &&
      other.uri == uri;

  @override
  int get hashCode => Object.hash(
    id,
    language,
    title,
    codec,
    isExternal,
    isImageBased,
    isSelected,
    uri,
  );
}

/// Raw subtitle cue emitted by libmpv (`sub-text`/`sub-start`/`sub-end`), VOD, or external SRT/VTT/ASS.
final class SubtitleCueEvent {
  const SubtitleCueEvent({
    required this.trackId,
    required this.text,
    required this.startUs,
    this.endUs,
    this.epoch = const TranslationEpoch(),
    this.isRollup = false,
    this.hasMediaTiming = false,
    this.isFinal = true,
    this.isFromVod = false,
    this.clearsScreen = false,
    this.language = '',
  });

  final String trackId;
  final String text;
  final MediaTimeUs startUs;
  final MediaTimeUs? endUs;
  final TranslationEpoch epoch;
  /// True only when both boundaries come from the track itself.
  final bool hasMediaTiming;
  final bool isRollup;
  final bool isFinal;
  final bool isFromVod;
  /// An explicit cue boundary, not a sentence to submit for translation.
  final bool clearsScreen;
  final String language;
}

/// Single-owner arbitration preventing native/Flutter subtitle double-rendering (R4).
enum SubtitleRenderOwner {
  nativePlayer,
  flutterSubtitleView,
  translationOverlay,
  externalWindow,
  none,
}

/// Active render ownership lease for one player instance and track.
final class SubtitleRenderLease {
  const SubtitleRenderLease({
    required this.playerId,
    required this.trackId,
    required this.owner,
    this.previousTrackId,
    this.previousNativeVisible = true,
    this.acquiredAtUs = const MonotonicTimeUs(0),
  });

  final String playerId;
  final String trackId;
  final SubtitleRenderOwner owner;
  final String? previousTrackId;
  final bool previousNativeVisible;
  final MonotonicTimeUs acquiredAtUs;
}

/// Media-layer subtitle bridge contract implemented by `packages/media`.
/// Taking over overlay rendering MUST keep text reading active and only suppress duplicate visual drawing.
abstract interface class SubtitleTrackSource {
  Future<List<SubtitleTrackInfo>> listSubtitleTracks();
  Future<bool> selectSubtitleTrack(String? trackId);
  Future<bool> setNativeSubtitleVisible(bool visible);
  void updateSubtitleEpoch(TranslationEpoch epoch);
  Stream<SubtitleCueEvent> get subtitleCues;
  Stream<List<SubtitleTrackInfo>> get subtitleTracks;
}

/// During asynchronous caption discovery, an empty snapshot is provisional.
/// Emit a subtitleTracks event when this flag changes, even for an empty list.
abstract interface class SubtitleTrackDiscovery implements SubtitleTrackSource {
  bool get subtitleDiscoveryPending;
}

/// Optional combined contract when a `Decoder` directly exposes subtitle tracks.
abstract interface class SubtitleDecoderBridge
    implements Decoder, SubtitleTrackSource {}

/// Tri-state progressive caption lifecycle (`draft -> stabilized -> committed`).
enum CaptionPhase { draft, stabilized, committed }

/// Per-utterance translation sub-state.
enum CaptionTranslationStatus { empty, preview, pending, ready, failed }

/// Identity and revision-budget contract for a single caption utterance.
/// Enforces max 2 preview revisions after the initial stabilized preview (`0 -> 1 -> 2`),
/// and forbids borrowing a previous utterance's translation for a new `utteranceId`.
final class CaptionIdentity {
  const CaptionIdentity({
    required this.epoch,
    required this.utteranceId,
    this.sourceRevision = 0,
    this.translationRevision = 0,
    this.previewRevisionCount = 0,
    required this.mediaStartUs,
    this.mediaEndUs,
    this.hasMediaTiming = false,
  });

  static const int maxPreviewRevisions = 2;

  final TranslationEpoch epoch;
  final String utteranceId;
  final int sourceRevision;
  final int translationRevision;

  /// First stabilized preview = `0`; subsequent preview updates may reach at most `2`.
  /// Final committed translation is independent of this preview budget.
  final int previewRevisionCount;
  final MediaTimeUs mediaStartUs;
  final MediaTimeUs? mediaEndUs;

  /// Both boundaries came from media time, never from an arrival timestamp.
  final bool hasMediaTiming;

  bool get canRevisePreview => previewRevisionCount < maxPreviewRevisions;

  CaptionIdentity copyWith({
    TranslationEpoch? epoch,
    String? utteranceId,
    int? sourceRevision,
    int? translationRevision,
    int? previewRevisionCount,
    MediaTimeUs? mediaStartUs,
    MediaTimeUs? mediaEndUs,
    bool clearMediaEnd = false,
    bool? hasMediaTiming,
  }) => CaptionIdentity(
    epoch: epoch ?? this.epoch,
    utteranceId: utteranceId ?? this.utteranceId,
    sourceRevision: sourceRevision ?? this.sourceRevision,
    translationRevision: translationRevision ?? this.translationRevision,
    previewRevisionCount: previewRevisionCount ?? this.previewRevisionCount,
    mediaStartUs: mediaStartUs ?? this.mediaStartUs,
    mediaEndUs: clearMediaEnd ? null : (mediaEndUs ?? this.mediaEndUs),
    hasMediaTiming: !clearMediaEnd && (hasMediaTiming ?? this.hasMediaTiming),
  );

  @override
  bool operator ==(Object other) =>
      other is CaptionIdentity &&
      other.epoch == epoch &&
      other.utteranceId == utteranceId &&
      other.sourceRevision == sourceRevision &&
      other.translationRevision == translationRevision &&
      other.previewRevisionCount == previewRevisionCount &&
      other.mediaStartUs == mediaStartUs &&
      other.mediaEndUs == mediaEndUs &&
      other.hasMediaTiming == hasMediaTiming;

  @override
  int get hashCode => Object.hash(
    epoch,
    utteranceId,
    sourceRevision,
    translationRevision,
    previewRevisionCount,
    mediaStartUs,
    mediaEndUs,
    hasMediaTiming,
  );
}

/// Render-ready caption snapshot emitted to `LiveCaptionOverlay` and Transcript store.
final class LiveCaptionEntry {
  const LiveCaptionEntry({
    required this.identity,
    required this.phase,
    required this.translationStatus,
    required this.sourceText,
    this.stableSourcePrefix = '',
    this.unstableSourceTail = '',
    this.translatedText,
    this.sourceLanguage = '',
    this.targetLanguage = '',
    this.updatedAtMonotonicUs = const MonotonicTimeUs(0),
    this.isFromExistingSubtitle = false,
  });

  static const int defaultFallbackFadeUs = 4500000;

  final CaptionIdentity identity;
  final CaptionPhase phase;
  final CaptionTranslationStatus translationStatus;
  final String sourceText;
  final String stableSourcePrefix;
  final String unstableSourceTail;

  /// Always `null` while [phase] is [CaptionPhase.draft] (never borrow previous sentence).
  final String? translatedText;
  final String sourceLanguage;
  final String targetLanguage;
  final MonotonicTimeUs updatedAtMonotonicUs;
  final bool isFromExistingSubtitle;

  /// Effective display timestamp applying user offset (`+` delays, `-` advances).
  MediaTimeUs effectiveStartUs(int userOffsetMs) =>
      MediaTimeUs(identity.mediaStartUs.us + userOffsetMs * 1000);

  MediaTimeUs? effectiveEndUs(int userOffsetMs) => identity.mediaEndUs == null
      ? null
      : MediaTimeUs(identity.mediaEndUs!.us + userOffsetMs * 1000);

  /// Determines whether this caption should disappear at the given media/monotonic clock.
  /// - Cues with [CaptionIdentity.mediaEndUs] expire strictly by `MediaTimeUs`.
  /// - Live speech captions without `mediaEndUs` fall back to 4.5s monotonic timeout,
  ///   which freezes completely while [paused] is `true` and excludes [pausedDurationUs].
  bool isExpired({
    required MediaTimeUs currentMediaUs,
    required MonotonicTimeUs currentMonotonicUs,
    int userOffsetMs = 0,
    int fallbackTimeoutUs = defaultFallbackFadeUs,
    bool paused = false,
    int pausedDurationUs = 0,
  }) {
    final end = effectiveEndUs(userOffsetMs);
    if (end != null) {
      return currentMediaUs.us >= end.us;
    }
    if (paused) return false;
    final activeElapsedUs =
        (currentMonotonicUs.us - updatedAtMonotonicUs.us) -
        (pausedDurationUs > 0 ? pausedDurationUs : 0);
    return activeElapsedUs >= fallbackTimeoutUs;
  }

  LiveCaptionEntry copyWith({
    CaptionIdentity? identity,
    CaptionPhase? phase,
    CaptionTranslationStatus? translationStatus,
    String? sourceText,
    String? stableSourcePrefix,
    String? unstableSourceTail,
    String? translatedText,
    bool clearTranslatedText = false,
    String? sourceLanguage,
    String? targetLanguage,
    MonotonicTimeUs? updatedAtMonotonicUs,
    bool? isFromExistingSubtitle,
  }) => LiveCaptionEntry(
    identity: identity ?? this.identity,
    phase: phase ?? this.phase,
    translationStatus: translationStatus ?? this.translationStatus,
    sourceText: sourceText ?? this.sourceText,
    stableSourcePrefix: stableSourcePrefix ?? this.stableSourcePrefix,
    unstableSourceTail: unstableSourceTail ?? this.unstableSourceTail,
    translatedText: clearTranslatedText
        ? null
        : (translatedText ?? this.translatedText),
    sourceLanguage: sourceLanguage ?? this.sourceLanguage,
    targetLanguage: targetLanguage ?? this.targetLanguage,
    updatedAtMonotonicUs: updatedAtMonotonicUs ?? this.updatedAtMonotonicUs,
    isFromExistingSubtitle:
        isFromExistingSubtitle ?? this.isFromExistingSubtitle,
  );
}

/// Unified runtime state of the translation subsystem.
enum TranslationRuntimeState {
  off,
  preparing,
  active,
  historical,
  suspended,
  degraded,
  unavailable,
  failed,
}

/// Structured reason explaining why a session entered its current runtime state.
enum TranslationStateReason {
  none,
  userDisabled,
  userPaused,
  backgrounded,
  screenLocked,
  recordPreempted,
  thermalOrRtf,
  memoryLimit,
  budgetExhausted,
  speedExceeded,
  noAudioSource,
  standaloneOrCastNoAudio,
  hardwareUnsupported,
  authFailed,
  networkError,
  modelLoadFailed,
  mixAudioUnassigned,
  allMuted,
  providerQuota,
  providerBusy,
  providerUnconfigured,
}

/// Device thermal state reported by platform host.
enum ThermalSeverity { nominal, fair, serious, critical }

/// Capability matrix negotiated from active input source, inference placement, and providers.
final class TranslationCapabilities {
  const TranslationCapabilities({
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

  static const disabled = TranslationCapabilities(
    supportsCaptionOverlay: false,
    supportsTextTranslation: false,
    supportsSpeech: false,
    supportsSourceText: false,
    supportsTranslatedText: false,
    supportsExistingSubtitles: false,
    supportsRecordingSrt: false,
  );

  final bool supportsCaptionOverlay;
  final bool supportsTextTranslation;
  final bool supportsSpeech;
  final bool supportsSourceText;
  final bool supportsTranslatedText;
  final bool supportsExistingSubtitles;
  final bool supportsRecordingSrt;
  final bool supportsNativeFinal;
  final bool supportsGlossary;
  final bool supportsContextWindow;
  final double maxInputRealtimeFactor;
  final String unavailableReason;

  bool get supportsBilingual => supportsSourceText && supportsTranslatedText;

  bool supportsDisplayMode(TranslationDisplayMode mode) => switch (mode) {
    TranslationDisplayMode.bilingual => supportsBilingual,
    TranslationDisplayMode.targetOnly => supportsTranslatedText,
    TranslationDisplayMode.sourceOnly => supportsSourceText,
  };

  TranslationDisplayMode resolveDisplayMode(TranslationDisplayMode requested) {
    if (supportsDisplayMode(requested)) return requested;
    if (supportsTranslatedText) return TranslationDisplayMode.targetOnly;
    if (supportsSourceText) return TranslationDisplayMode.sourceOnly;
    return requested;
  }
}

/// Global authorization formula enforcing R2 (OFF == strictly zero overhead).
final class TranslationAuthorization {
  const TranslationAuthorization({
    required this.effectiveCaption,
    required this.effectiveSuperChat,
    required this.effectiveVisibleChat,
    required this.effectiveSpeech,
  });

  static const none = TranslationAuthorization(
    effectiveCaption: false,
    effectiveSuperChat: false,
    effectiveVisibleChat: false,
    effectiveSpeech: false,
  );

  factory TranslationAuthorization.evaluate({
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
      effectiveSuperChat:
          scPreference && capabilities.supportsTextTranslation && budgetGranted,
      effectiveVisibleChat:
          chatPreference &&
          capabilities.supportsTextTranslation &&
          budgetGranted,
      effectiveSpeech:
          speechRequired &&
          capabilities.supportsSpeech &&
          leaseGranted &&
          resourceGranted &&
          budgetGranted,
    );
  }

  final bool effectiveCaption;
  final bool effectiveSuperChat;
  final bool effectiveVisibleChat;
  final bool effectiveSpeech;

  bool get anyActive =>
      effectiveCaption ||
      effectiveSuperChat ||
      effectiveVisibleChat ||
      effectiveSpeech;
}

/// How the active MultiView speech lease was granted.
enum MultiViewLeaseMode { audioFollower, mixPinned, mutedExplicit }

/// Unique speech translation ownership lease for MultiView (`activeSpeechLeaseCount <= 1`).
final class TranslationLease {
  const TranslationLease({
    required this.cellId,
    required this.roomId,
    required this.inputGeneration,
    this.audioTrackEpoch = 0,
    this.providerEpoch = 0,
    required this.leaseGeneration,
    this.mode = MultiViewLeaseMode.audioFollower,
  });

  final String cellId;
  final String roomId;
  final int inputGeneration;
  final int audioTrackEpoch;
  final int providerEpoch;
  final int leaseGeneration;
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
  int get hashCode => Object.hash(
    cellId,
    roomId,
    inputGeneration,
    audioTrackEpoch,
    providerEpoch,
    leaseGeneration,
    mode,
  );
}

/// Complete observable runtime snapshot for UI banners, drawers, and diagnostics.
final class TranslationRuntimeSnapshot {
  const TranslationRuntimeSnapshot({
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
    this.budgetStorageError = false,
    this.currentRtf = 0.0,
    this.estimatedAiMemoryBytes = 0,
    this.thermalSeverity = ThermalSeverity.nominal,
    this.message = '',
  });

  final TranslationRuntimeState state;
  final TranslationStateReason reason;
  final TranslationEpoch epoch;
  final TranslationMode activeMode;
  final TranslationInputSource activeInputSource;
  final TranslationDisplayMode activeDisplayMode;
  final TranslationCapabilities capabilities;
  final TranslationAuthorization authorization;
  final TranslationLease? activeLease;
  final SubtitleRenderOwner renderOwner;
  final bool previewDisabledByGuardrail;
  final bool localMtDisabledByGuardrail;
  final bool localAsrDisabledByGuardrail;
  final double sessionCostCents;
  final double dailyCostCents;
  /// Some usage was reported by a provider. Currency is still estimated.
  final bool serverUsageAvailable;
  final bool budgetStorageError;
  final double currentRtf;
  final int estimatedAiMemoryBytes;
  final ThermalSeverity thermalSeverity;
  final String message;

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
    bool? budgetStorageError,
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
    previewDisabledByGuardrail:
        previewDisabledByGuardrail ?? this.previewDisabledByGuardrail,
    localMtDisabledByGuardrail:
        localMtDisabledByGuardrail ?? this.localMtDisabledByGuardrail,
    localAsrDisabledByGuardrail:
        localAsrDisabledByGuardrail ?? this.localAsrDisabledByGuardrail,
    sessionCostCents: sessionCostCents ?? this.sessionCostCents,
    dailyCostCents: dailyCostCents ?? this.dailyCostCents,
    serverUsageAvailable: serverUsageAvailable ?? this.serverUsageAvailable,
    budgetStorageError: budgetStorageError ?? this.budgetStorageError,
    currentRtf: currentRtf ?? this.currentRtf,
    estimatedAiMemoryBytes:
        estimatedAiMemoryBytes ?? this.estimatedAiMemoryBytes,
    thermalSeverity: thermalSeverity ?? this.thermalSeverity,
    message: message ?? this.message,
  );
}

/// Read-only sidecar translation attached to a chat / SuperChat item.
/// Original `ChatEvent` instances are NEVER mutated.
final class MessageTranslation {
  const MessageTranslation({
    required this.presentationId,
    required this.roomKey,
    required this.translatedText,
    required this.targetLanguage,
    this.phase = CaptionPhase.committed,
    this.isSuperChat = false,
    this.cacheKey = '',
  });

  final String presentationId;
  final String roomKey;
  final String translatedText;
  final String targetLanguage;
  final CaptionPhase phase;
  final bool isSuperChat;
  final String cacheKey;
}

/// Recording subtitle export lifecycle including in-flight preemption & checkpoints (R8).
enum RecordingSubtitlePhase {
  idle,
  queued,
  running,
  preempted,
  paused,
  resuming,
  completed,
  partialCompleted,
  failed,
  cancelled,
}

/// Output SRT variants for recording post-processing.
enum SubtitleExportVariant { bilingual, targetOnly, sourceOnly }

/// One segment entry inside an immutable `RecordingTimelineSnapshot`.
final class RecordingSegmentSlice {
  const RecordingSegmentSlice({
    required this.segmentIndex,
    required this.startUs,
    required this.durationUs,
    this.included = true,
  });

  final int segmentIndex;
  final RecordTimeUs startUs;
  final int durationUs;
  final bool included;
}

/// Immutable recording timeline snapshot used for fast-mode validation (6 checks).
final class RecordingTimelineSnapshot {
  const RecordingTimelineSnapshot({
    required this.recordingId,
    required this.attemptId,
    required this.version,
    required List<RecordingSegmentSlice> segments,
    this.finalDurationUs,
    this.isImmutable = true,
    this.hasValidRemuxMapping = true,
    this.sourceLanguage = 'auto',
    this.targetLanguage = '',
  }) : _segments = segments;

  /// Creates a defensively copied immutable snapshot whose [segments] cannot be
  /// mutated by the caller after construction.
  factory RecordingTimelineSnapshot.finalized({
    required String recordingId,
    required String attemptId,
    required int version,
    required Iterable<RecordingSegmentSlice> segments,
    int? finalDurationUs,
    bool hasValidRemuxMapping = true,
    String sourceLanguage = 'auto',
    String targetLanguage = '',
  }) => RecordingTimelineSnapshot(
    recordingId: recordingId,
    attemptId: attemptId,
    version: version,
    segments: List<RecordingSegmentSlice>.unmodifiable(segments),
    finalDurationUs: finalDurationUs,
    isImmutable: true,
    hasValidRemuxMapping: hasValidRemuxMapping,
    sourceLanguage: sourceLanguage,
    targetLanguage: targetLanguage,
  );

  final String recordingId;
  final String attemptId;
  final int version;
  final List<RecordingSegmentSlice> _segments;
  final int? finalDurationUs;
  final bool isImmutable;
  final bool hasValidRemuxMapping;
  final String sourceLanguage;
  final String targetLanguage;

  List<RecordingSegmentSlice> get segments =>
      List<RecordingSegmentSlice>.unmodifiable(_segments);

  RecordingTimelineSnapshot frozen() => RecordingTimelineSnapshot.finalized(
    recordingId: recordingId,
    attemptId: attemptId,
    version: version,
    segments: _segments,
    finalDurationUs: finalDurationUs,
    hasValidRemuxMapping: hasValidRemuxMapping,
    sourceLanguage: sourceLanguage,
    targetLanguage: targetLanguage,
  );
}

/// Segmented checkpoint saved on preemption/pause to avoid duplicate ASR/MT billing.
final class RecordingSubtitleCheckpoint {
  const RecordingSubtitleCheckpoint({
    required this.recordingId,
    required this.completedUpToUs,
    required this.completedCueCount,
    this.lastSegmentIndex = 0,
    this.engineId = '',
    this.sourceLanguage = 'auto',
    this.targetLanguage = 'zh-CN',
    this.mediaRevision = '',
    this.configFingerprint = '',
    this.completedCues = const [],
    this.savedAtMs = 0,
  });

  final String recordingId;
  final RecordTimeUs completedUpToUs;
  final int completedCueCount;
  final int lastSegmentIndex;
  final String engineId;
  final String sourceLanguage;
  final String targetLanguage;
  final String mediaRevision;
  final String configFingerprint;
  final List<Json> completedCues;
  final int savedAtMs;

  Json toJson() => {
    'recordingId': recordingId,
    'completedUpToUs': completedUpToUs.us,
    'completedCueCount': completedCueCount,
    'lastSegmentIndex': lastSegmentIndex,
    'engineId': engineId,
    'sourceLanguage': sourceLanguage,
    'targetLanguage': targetLanguage,
    if (mediaRevision.isNotEmpty) 'mediaRevision': mediaRevision,
    if (configFingerprint.isNotEmpty) 'configFingerprint': configFingerprint,
    if (completedCues.isNotEmpty) 'completedCues': completedCues,
    'savedAtMs': savedAtMs,
  };

  static RecordingSubtitleCheckpoint? fromJson(Object? raw) {
    if (raw is! Json) return null;
    final recId = raw['recordingId'];
    final upTo = raw['completedUpToUs'];
    final count = raw['completedCueCount'];
    if (recId is! String || recId.isEmpty || upTo is! int || count is! int) {
      return null;
    }
    final cuesRaw = raw['completedCues'];
    final cues = <Json>[];
    if (cuesRaw is List) {
      for (final item in cuesRaw) {
        if (item is Json) cues.add(Map<String, Object?>.unmodifiable(item));
      }
    }
    return RecordingSubtitleCheckpoint(
      recordingId: recId,
      completedUpToUs: RecordTimeUs(upTo),
      completedCueCount: count,
      lastSegmentIndex: raw['lastSegmentIndex'] is int
          ? raw['lastSegmentIndex'] as int
          : 0,
      engineId: raw['engineId'] is String ? raw['engineId'] as String : '',
      sourceLanguage: raw['sourceLanguage'] is String
          ? raw['sourceLanguage'] as String
          : 'auto',
      targetLanguage: raw['targetLanguage'] is String
          ? raw['targetLanguage'] as String
          : 'zh-CN',
      mediaRevision: raw['mediaRevision'] is String
          ? raw['mediaRevision'] as String
          : '',
      configFingerprint: raw['configFingerprint'] is String
          ? raw['configFingerprint'] as String
          : '',
      completedCues: List<Json>.unmodifiable(cues),
      savedAtMs: raw['savedAtMs'] is int ? raw['savedAtMs'] as int : 0,
    );
  }
}

/// Per-file atomic `.partial -> .srt` commit outcome.
final class RecordingSubtitleFileResult {
  const RecordingSubtitleFileResult({
    required this.variant,
    required this.outputPath,
    this.partialPath = '',
    this.cueCount = 0,
    this.succeeded = false,
    this.errorMessage = '',
  });

  final SubtitleExportVariant variant;
  final String outputPath;
  final String partialPath;
  final int cueCount;
  final bool succeeded;
  final String errorMessage;
}

/// Complete state of a decoupled recording subtitle export job.
/// Translation errors NEVER fail or mutate the source recording (`sourceMediaIntact == true`).
final class RecordingSubtitleJobState {
  const RecordingSubtitleJobState({
    required this.jobId,
    required this.recordingId,
    this.phase = RecordingSubtitlePhase.idle,
    this.progress = 0.0,
    this.processedUs = const RecordTimeUs(0),
    this.totalUs = const RecordTimeUs(0),
    this.checkpoint,
    this.usedFastMode = false,
    this.fastModeFallbackReason = '',
    this.fileResults = const [],
    this.errorMessage = '',
    this.sourceMediaIntact = true,
  });

  final String jobId;
  final String recordingId;
  final RecordingSubtitlePhase phase;
  final double progress;
  final RecordTimeUs processedUs;
  final RecordTimeUs totalUs;
  final RecordingSubtitleCheckpoint? checkpoint;
  final bool usedFastMode;
  final String fastModeFallbackReason;
  final List<RecordingSubtitleFileResult> fileResults;
  final String errorMessage;
  final bool sourceMediaIntact;

  RecordingSubtitleJobState copyWith({
    RecordingSubtitlePhase? phase,
    double? progress,
    RecordTimeUs? processedUs,
    RecordTimeUs? totalUs,
    RecordingSubtitleCheckpoint? checkpoint,
    bool? usedFastMode,
    String? fastModeFallbackReason,
    List<RecordingSubtitleFileResult>? fileResults,
    String? errorMessage,
  }) => RecordingSubtitleJobState(
    jobId: jobId,
    recordingId: recordingId,
    phase: phase ?? this.phase,
    progress: (progress ?? this.progress).clamp(0.0, 1.0),
    processedUs: processedUs ?? this.processedUs,
    totalUs: totalUs ?? this.totalUs,
    checkpoint: checkpoint ?? this.checkpoint,
    usedFastMode: usedFastMode ?? this.usedFastMode,
    fastModeFallbackReason:
        fastModeFallbackReason ?? this.fastModeFallbackReason,
    fileResults: fileResults ?? this.fileResults,
    errorMessage: errorMessage ?? this.errorMessage,
    sourceMediaIntact: true,
  );
}
