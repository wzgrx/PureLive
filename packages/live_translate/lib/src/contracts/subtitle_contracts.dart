import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:meta/meta.dart';

/// Metadata describing an embedded, live, or external subtitle track.
@immutable
final class SubtitleTrackInfo {
  /// Creates immutable subtitle track metadata.
  const new({
    required this.id,
    this.language = '',
    this.title = '',
    this.codec = '',
    this.isExternal = false,
    this.isImageBased = false,
    this.isSelected = false,
    this.uri,
  });

  /// Engine-unique track identifier.
  final String id;

  /// ISO language tag when advertised by the stream or file.
  final String language;

  /// Human-readable track title.
  final String title;

  /// Subtitle codec name (for example `subrip`, `webvtt`, `ass`, `hdmv_pgs_subtitle`).
  final String codec;

  /// Whether this track was loaded from an external file or URI.
  final bool isExternal;

  /// Whether this track is bitmap/image-based (cannot yield text cues).
  final bool isImageBased;

  /// Whether this track is currently selected by the player.
  final bool isSelected;

  /// Optional external track URI.
  final Uri? uri;

  /// Returns a copy with [isSelected] updated.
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
  int get hashCode => Object.hash(id, language, title, codec, isExternal, isImageBased, isSelected, uri);
}

/// Raw subtitle cue emitted by libmpv, VOD, or external SRT/VTT/ASS sources.
final class SubtitleCueEvent {
  /// Creates an immutable subtitle cue event.
  const new({
    required this.trackId,
    required this.text,
    required this.startUs,
    this.endUs,
    this.epoch = const TranslationEpoch(),
    this.isRollup = false,
    this.isFinal = true,
    this.isFromVod = false,
    this.language = '',
  });

  /// Identifier of the track that produced this cue.
  final String trackId;

  /// Raw cue text.
  final String text;

  /// Cue start timestamp in normalized media microseconds.
  final MediaTimeUs startUs;

  /// Optional cue end timestamp in normalized media microseconds.
  final MediaTimeUs? endUs;

  /// Epoch fence stamped when the cue was emitted.
  final TranslationEpoch epoch;

  /// Whether this cue belongs to a rolling live caption stream (such as YouTube roll-up).
  final bool isRollup;

  /// Whether this cue is finalized.
  final bool isFinal;

  /// Whether this cue came from a VOD or external subtitle file.
  final bool isFromVod;

  /// Optional source language tag.
  final String language;
}

/// Single-owner visual render arbitration preventing native/Flutter double subtitles.
enum SubtitleRenderOwner {
  /// Native player (libmpv/libass) draws subtitles directly.
  nativePlayer,

  /// Flutter subtitle widget owns drawing.
  flutterSubtitleView,

  /// Live translation overlay owns drawing and suppresses native drawing.
  translationOverlay,

  /// An external window owns subtitle rendering.
  externalWindow,

  /// No visual owner currently holds a lease.
  none,
}

/// Active render ownership lease for one player instance and subtitle track.
final class SubtitleRenderLease {
  /// Creates an immutable render lease.
  const new({
    required this.playerId,
    required this.trackId,
    required this.owner,
    this.previousTrackId,
    this.previousNativeVisible = true,
    this.acquiredAtUs = const MonotonicTimeUs(0),
  });

  /// Player instance identifier.
  final String playerId;

  /// Subtitle track identifier covered by this lease.
  final String trackId;

  /// Active visual render owner.
  final SubtitleRenderOwner owner;

  /// Previously selected track ID before takeover, if any.
  final String? previousTrackId;

  /// Whether native subtitle drawing was visible before takeover.
  final bool previousNativeVisible;

  /// Monotonic timestamp when this lease was acquired.
  final MonotonicTimeUs acquiredAtUs;
}

/// Media-layer subtitle bridge contract implemented by players and VOD bridges.
///
/// Suppressing native visibility must keep subtitle text extraction active so
/// translated overlay cues continue arriving without double drawing.
abstract interface class SubtitleTrackSource {
  /// Lists currently available subtitle tracks.
  Future<List<SubtitleTrackInfo>> listSubtitleTracks();

  /// Selects a subtitle track by [trackId], or disables selection when null/`no`.
  Future<bool> selectSubtitleTrack(String? trackId);

  /// Shows or hides native subtitle drawing without stopping text cue reads.
  Future<bool> setNativeSubtitleVisible(bool visible);

  /// Synchronously stamps the active [TranslationEpoch] for emitted cues.
  void updateSubtitleEpoch(TranslationEpoch epoch);

  /// Stream of subtitle cues; implementations should keep zero listeners when idle.
  Stream<SubtitleCueEvent> get subtitleCues;

  /// Stream of subtitle track list updates.
  Stream<List<SubtitleTrackInfo>> get subtitleTracks;
}

/// Tri-state progressive caption lifecycle (`draft -> stabilized -> committed`).
enum CaptionPhase {
  /// Initial unstable speech hypothesis; translated text must remain null.
  draft,

  /// Prefix stabilized via local agreement or interim provider output.
  stabilized,

  /// Final committed utterance eligible for transcript storage and context window.
  committed,
}

/// Per-utterance translation sub-state.
enum CaptionTranslationStatus {
  /// No translation available yet.
  empty,

  /// Preview translation for a stabilized prefix.
  preview,

  /// Final translation request is currently in flight.
  pending,

  /// Final translation succeeded.
  ready,

  /// Final translation failed; UI may promote original source text.
  failed,
}

/// Identity and revision-budget contract for a single caption utterance.
///
/// Enforces at most 2 preview revisions after the initial stabilized preview
/// (`0 -> 1 -> 2`), and forbids borrowing a previous utterance's translation.
@immutable
final class CaptionIdentity {
  /// Creates an immutable caption identity.
  const new({
    required this.epoch,
    required this.utteranceId,
    required this.mediaStartUs,
    this.sourceRevision = 0,
    this.translationRevision = 0,
    this.previewRevisionCount = 0,
    this.mediaEndUs,
  });

  /// Maximum preview revisions allowed after the first stabilized preview.
  static const int maxPreviewRevisions = 2;

  /// Epoch fence of this utterance.
  final TranslationEpoch epoch;

  /// Unique utterance identifier within the active session.
  final String utteranceId;

  /// Monotonic source-text revision counter.
  final int sourceRevision;

  /// Monotonic translation revision counter.
  final int translationRevision;

  /// First stabilized preview is `0`; subsequent preview updates reach at most `2`.
  final int previewRevisionCount;

  /// Normalized start timestamp of this utterance.
  final MediaTimeUs mediaStartUs;

  /// Optional normalized end timestamp of this utterance.
  final MediaTimeUs? mediaEndUs;

  /// Whether this utterance still has preview revision budget remaining.
  bool get canRevisePreview => previewRevisionCount < maxPreviewRevisions;

  /// Returns a copy with selected fields replaced.
  CaptionIdentity copyWith({
    TranslationEpoch? epoch,
    String? utteranceId,
    int? sourceRevision,
    int? translationRevision,
    int? previewRevisionCount,
    MediaTimeUs? mediaStartUs,
    MediaTimeUs? mediaEndUs,
    bool clearMediaEnd = false,
  }) => CaptionIdentity(
    epoch: epoch ?? this.epoch,
    utteranceId: utteranceId ?? this.utteranceId,
    sourceRevision: sourceRevision ?? this.sourceRevision,
    translationRevision: translationRevision ?? this.translationRevision,
    previewRevisionCount: previewRevisionCount ?? this.previewRevisionCount,
    mediaStartUs: mediaStartUs ?? this.mediaStartUs,
    mediaEndUs: clearMediaEnd ? null : (mediaEndUs ?? this.mediaEndUs),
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
      other.mediaEndUs == mediaEndUs;

  @override
  int get hashCode => Object.hash(
    epoch,
    utteranceId,
    sourceRevision,
    translationRevision,
    previewRevisionCount,
    mediaStartUs,
    mediaEndUs,
  );
}

/// Render-ready caption snapshot emitted to the live overlay and transcript store.
final class LiveCaptionEntry {
  /// Creates an immutable live caption snapshot.
  const new({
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

  /// Default live caption fade timeout when no explicit `mediaEndUs` is present.
  static const int defaultFallbackFadeUs = 4500000;

  /// Utterance identity and revision metadata.
  final CaptionIdentity identity;

  /// Progressive lifecycle phase (`draft`, `stabilized`, or `committed`).
  final CaptionPhase phase;

  /// Current translation state for this utterance.
  final CaptionTranslationStatus translationStatus;

  /// Full source text recognized or extracted from subtitles.
  final String sourceText;

  /// Confirmed stable prefix of [sourceText].
  final String stableSourcePrefix;

  /// Unstable trailing hypothesis of [sourceText].
  final String unstableSourceTail;

  /// Translated text; must remain null during [CaptionPhase.draft].
  final String? translatedText;

  /// Detected or configured source language.
  final String sourceLanguage;

  /// Configured target language.
  final String targetLanguage;

  /// Monotonic timestamp of the latest update.
  final MonotonicTimeUs updatedAtMonotonicUs;

  /// Whether this entry came from an existing subtitle track rather than ASR.
  final bool isFromExistingSubtitle;

  /// Effective start timestamp applying [userOffsetMs] (`+` delays, `-` advances).
  MediaTimeUs effectiveStartUs(int userOffsetMs) => MediaTimeUs(identity.mediaStartUs.us + userOffsetMs * 1000);

  /// Effective end timestamp applying [userOffsetMs], or null when open-ended.
  MediaTimeUs? effectiveEndUs(int userOffsetMs) =>
      identity.mediaEndUs == null ? null : MediaTimeUs(identity.mediaEndUs!.us + userOffsetMs * 1000);

  /// Whether this caption should expire at [currentMediaUs] / [currentMonotonicUs].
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
        (currentMonotonicUs.us - updatedAtMonotonicUs.us) - (pausedDurationUs > 0 ? pausedDurationUs : 0);
    return activeElapsedUs >= fallbackTimeoutUs;
  }

  /// Returns a copy with selected fields updated.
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
    translatedText: clearTranslatedText ? null : (translatedText ?? this.translatedText),
    sourceLanguage: sourceLanguage ?? this.sourceLanguage,
    targetLanguage: targetLanguage ?? this.targetLanguage,
    updatedAtMonotonicUs: updatedAtMonotonicUs ?? this.updatedAtMonotonicUs,
    isFromExistingSubtitle: isFromExistingSubtitle ?? this.isFromExistingSubtitle,
  );
}
