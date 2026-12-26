import 'package:live_translate/src/contracts/subtitle_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Result of normalizing a live or rolling subtitle cue.
final class NormalizedSubtitleDelta {
  /// Creates a normalized subtitle update delta.
  const new({
    required this.utteranceId,
    required this.fullText,
    required this.deltaText,
    required this.isFinal,
    required this.isNewUtterance,
    required this.sourceRevision,
    required this.translationRevision,
    required this.previewRevisionCount,
    required this.shouldTriggerPreviewTranslation,
    required this.startUs,
    this.endUs,
  });

  /// Stable utterance ID for progressive revisions of the same sentence.
  final String utteranceId;

  /// Accumulated normalized source text of the utterance.
  final String fullText;

  /// Incremental text appended by this cue.
  final String deltaText;

  /// Whether this cue finalized the utterance.
  final bool isFinal;

  /// Whether this cue opened a brand-new utterance.
  final bool isNewUtterance;

  /// Monotonic source revision counter.
  final int sourceRevision;

  /// Monotonic translation revision counter.
  final int translationRevision;

  /// Preview revision count consumed so far (`0..2`).
  final int previewRevisionCount;

  /// Whether downstream preview translation should be triggered.
  final bool shouldTriggerPreviewTranslation;

  /// Normalized utterance start media timestamp.
  final MediaTimeUs startUs;

  /// Optional normalized utterance end media timestamp.
  final MediaTimeUs? endUs;
}

/// Normalizes embedded, VOD, and YouTube roll-up subtitles into deduplicated
/// semantic utterances with bounded per-track sliding dedup windows.
final class SubtitleNormalizer {
  /// Creates a subtitle normalizer.
  new({
    this.recentWindowSize = 24,
    this.minOverlapChars = 2,
    this.mergeGapUs = 2500000,
    this.minPreviewGrowthChars = 4,
  });

  /// Bounded per-track sliding dedup window size.
  final int recentWindowSize;

  /// Minimum suffix-prefix overlap length to merge rolling captions.
  final int minOverlapChars;

  /// Maximum gap between roll-up cues belonging to the same utterance (us).
  final int mergeGapUs;

  /// Minimum accumulated character growth before consuming another preview revision.
  final int minPreviewGrowthChars;

  final Map<String, _TrackState> _tracks = {};
  int _utteranceCounter = 0;

  /// Resets tracking state for [trackId], or for all tracks when null.
  void reset([String? trackId]) {
    if (trackId == null) {
      _tracks.clear();
    } else {
      _tracks.remove(trackId);
    }
  }

  /// Processes a raw [SubtitleCueEvent] and returns a normalized update, or null
  /// if the cue carries no new semantic text or finality transition.
  NormalizedSubtitleDelta? normalize(SubtitleCueEvent event) {
    final cleaned = _normalizeWhitespace(event.text);
    if (cleaned.isEmpty) return null;

    final track = _tracks.putIfAbsent(event.trackId, _TrackState.new);

    if (track.lastRaw == cleaned &&
        track.lastStartUs != null &&
        (event.startUs.us - track.lastStartUs!.us).abs() < mergeGapUs) {
      if (!event.isFinal || track.lastWasFinal) {
        return null;
      }
      final id = track.activeUtteranceId ?? _nextUtteranceId(event.trackId);
      track
        ..activeUtteranceId = id
        ..lastWasFinal = true
        ..sourceRevision += 1
        ..translationRevision += 1;
      final full = track.accumulatedText.isNotEmpty ? track.accumulatedText : cleaned;
      _recordSignature(track, '${event.startUs.us}:$full:final');
      return NormalizedSubtitleDelta(
        utteranceId: id,
        fullText: full,
        deltaText: '',
        isFinal: true,
        isNewUtterance: false,
        sourceRevision: track.sourceRevision,
        translationRevision: track.translationRevision,
        previewRevisionCount: track.previewRevisionCount,
        shouldTriggerPreviewTranslation: false,
        startUs: track.utteranceStartUs ?? event.startUs,
        endUs: event.endUs,
      );
    }

    if (!event.isRollup) {
      final sig = '${event.startUs.us}:$cleaned:${event.isFinal ? 'f' : 'p'}';
      if (track.recentSignatures.contains(sig)) return null;
      _recordSignature(track, sig);
      final id = _nextUtteranceId(event.trackId);
      track.startNewUtterance(id: id, raw: cleaned, startUs: event.startUs, isFinal: event.isFinal);
      return NormalizedSubtitleDelta(
        utteranceId: id,
        fullText: cleaned,
        deltaText: cleaned,
        isFinal: event.isFinal,
        isNewUtterance: true,
        sourceRevision: track.sourceRevision,
        translationRevision: track.translationRevision,
        previewRevisionCount: 0,
        shouldTriggerPreviewTranslation: !event.isFinal,
        startUs: event.startUs,
        endUs: event.endUs,
      );
    }

    final prev = track.lastRaw;
    final withinWindow =
        track.lastStartUs != null &&
        !track.lastWasFinal &&
        (event.startUs.us - track.lastStartUs!.us).abs() <= mergeGapUs;

    if (prev.isNotEmpty && withinWindow) {
      if (cleaned.startsWith(prev)) {
        final delta = cleaned.substring(prev.length).trimLeft();
        if (delta.isEmpty && !event.isFinal) return null;
        track
          ..lastRaw = cleaned
          ..lastStartUs = event.startUs
          ..lastWasFinal = event.isFinal;
        if (delta.isNotEmpty) {
          track.accumulatedText = _appendDelta(track.accumulatedText, delta);
        }
        track.sourceRevision++;
        final triggerPreview = _consumePreviewBudgetIfEligible(track, isFinal: event.isFinal);
        if (event.isFinal) track.translationRevision++;
        final id = track.activeUtteranceId ?? _nextUtteranceId(event.trackId);
        track.activeUtteranceId = id;
        return NormalizedSubtitleDelta(
          utteranceId: id,
          fullText: track.accumulatedText,
          deltaText: delta,
          isFinal: event.isFinal,
          isNewUtterance: false,
          sourceRevision: track.sourceRevision,
          translationRevision: track.translationRevision,
          previewRevisionCount: track.previewRevisionCount,
          shouldTriggerPreviewTranslation: triggerPreview,
          startUs: track.utteranceStartUs ?? event.startUs,
          endUs: event.endUs,
        );
      }

      final overlap = _suffixPrefixOverlap(prev, cleaned);
      if (overlap >= minOverlapChars) {
        final delta = cleaned.substring(overlap).trimLeft();
        track
          ..lastRaw = cleaned
          ..lastStartUs = event.startUs;
        if (delta.isEmpty && !event.isFinal) return null;
        track.lastWasFinal = event.isFinal;
        if (delta.isNotEmpty) {
          track.accumulatedText = _appendDelta(track.accumulatedText, delta);
        }
        track.sourceRevision++;
        final triggerPreview = _consumePreviewBudgetIfEligible(track, isFinal: event.isFinal);
        if (event.isFinal) track.translationRevision++;
        final id = track.activeUtteranceId ?? _nextUtteranceId(event.trackId);
        track.activeUtteranceId = id;
        return NormalizedSubtitleDelta(
          utteranceId: id,
          fullText: track.accumulatedText,
          deltaText: delta,
          isFinal: event.isFinal,
          isNewUtterance: false,
          sourceRevision: track.sourceRevision,
          translationRevision: track.translationRevision,
          previewRevisionCount: track.previewRevisionCount,
          shouldTriggerPreviewTranslation: triggerPreview,
          startUs: track.utteranceStartUs ?? event.startUs,
          endUs: event.endUs,
        );
      }

      if (prev.endsWith(cleaned)) {
        track
          ..lastRaw = cleaned
          ..lastStartUs = event.startUs;
        if (!event.isFinal) return null;
        track
          ..lastWasFinal = true
          ..sourceRevision += 1
          ..translationRevision += 1;
        final id = track.activeUtteranceId ?? _nextUtteranceId(event.trackId);
        return NormalizedSubtitleDelta(
          utteranceId: id,
          fullText: track.accumulatedText,
          deltaText: '',
          isFinal: true,
          isNewUtterance: false,
          sourceRevision: track.sourceRevision,
          translationRevision: track.translationRevision,
          previewRevisionCount: track.previewRevisionCount,
          shouldTriggerPreviewTranslation: false,
          startUs: track.utteranceStartUs ?? event.startUs,
          endUs: event.endUs,
        );
      }
    }

    final id = _nextUtteranceId(event.trackId);
    track.startNewUtterance(id: id, raw: cleaned, startUs: event.startUs, isFinal: event.isFinal);
    _recordSignature(track, '${event.startUs.us}:$cleaned');
    return NormalizedSubtitleDelta(
      utteranceId: id,
      fullText: cleaned,
      deltaText: cleaned,
      isFinal: event.isFinal,
      isNewUtterance: true,
      sourceRevision: track.sourceRevision,
      translationRevision: track.translationRevision,
      previewRevisionCount: 0,
      shouldTriggerPreviewTranslation: !event.isFinal,
      startUs: event.startUs,
      endUs: event.endUs,
    );
  }

  bool _consumePreviewBudgetIfEligible(_TrackState track, {required bool isFinal}) {
    if (isFinal) return false;
    if (!track.emittedInitialPreview) {
      track
        ..emittedInitialPreview = true
        ..previewRevisionCount = 0
        ..lastPreviewLen = track.accumulatedText.length
        ..translationRevision += 1;
      return true;
    }
    if (track.previewRevisionCount < CaptionIdentity.maxPreviewRevisions &&
        track.accumulatedText.length - track.lastPreviewLen >= minPreviewGrowthChars) {
      track
        ..previewRevisionCount += 1
        ..lastPreviewLen = track.accumulatedText.length
        ..translationRevision += 1;
      return true;
    }
    return false;
  }

  String _nextUtteranceId(String trackId) => 'sub:$trackId:${++_utteranceCounter}';

  void _recordSignature(_TrackState track, String sig) {
    track.recentSignatures.add(sig);
    track.signatureQueue.add(sig);
    while (track.signatureQueue.length > recentWindowSize) {
      final oldest = track.signatureQueue.removeAt(0);
      track.recentSignatures.remove(oldest);
    }
  }

  static String _normalizeWhitespace(String input) => input.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _appendDelta(String base, String delta) {
    if (base.isEmpty) return delta;
    final needsSpace = _isAsciiWordChar(base.codeUnitAt(base.length - 1)) && _isAsciiWordChar(delta.codeUnitAt(0));
    return needsSpace ? '$base $delta' : '$base$delta';
  }

  static bool _isAsciiWordChar(int code) =>
      (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);

  static int _suffixPrefixOverlap(String previous, String current) {
    final maxLen = previous.length < current.length ? previous.length : current.length;
    for (var len = maxLen; len >= 1; len--) {
      if (previous.endsWith(current.substring(0, len))) return len;
    }
    return 0;
  }
}

final class _TrackState {
  String lastRaw = '';
  String accumulatedText = '';
  String? activeUtteranceId;
  MediaTimeUs? lastStartUs;
  MediaTimeUs? utteranceStartUs;
  bool lastWasFinal = false;
  int sourceRevision = 0;
  int translationRevision = 0;
  int previewRevisionCount = 0;
  bool emittedInitialPreview = false;
  int lastPreviewLen = 0;
  final Set<String> recentSignatures = {};
  final List<String> signatureQueue = [];

  void startNewUtterance({
    required String id,
    required String raw,
    required MediaTimeUs startUs,
    required bool isFinal,
  }) {
    activeUtteranceId = id;
    lastRaw = raw;
    accumulatedText = raw;
    lastStartUs = startUs;
    utteranceStartUs = startUs;
    lastWasFinal = isFinal;
    sourceRevision = 1;
    translationRevision = 1;
    previewRevisionCount = 0;
    emittedInitialPreview = !isFinal;
    lastPreviewLen = raw.length;
  }
}
