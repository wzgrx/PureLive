import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';

/// Result of normalizing a live/rolling subtitle cue.
final class NormalizedSubtitleDelta {
  const NormalizedSubtitleDelta({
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

  final String utteranceId;
  final String fullText;
  final String deltaText;
  final bool isFinal;
  final bool isNewUtterance;
  final int sourceRevision;
  final int translationRevision;
  final int previewRevisionCount;
  final bool shouldTriggerPreviewTranslation;
  final MediaTimeUs startUs;
  final MediaTimeUs? endUs;
}

/// Normalizes embedded/VOD/YouTube roll-up subtitles into deduplicated semantic utterances.
///
/// Guarantees:
/// - Bounded per-track sliding window (never global dedup, so broadcasters may repeat phrases later).
/// - Interim-to-final transitions with identical text are NEVER dropped (P1-39).
/// - Tracks monotonic `sourceRevision`, `translationRevision`, and `previewRevisionCount <= 2`.
final class SubtitleNormalizer {
  SubtitleNormalizer({
    this.recentWindowSize = 24,
    this.minOverlapChars = 2,
    this.mergeGapUs = 2500000,
    this.minPreviewGrowthChars = 4,
  });

  final int recentWindowSize;
  final int minOverlapChars;
  final int mergeGapUs;
  final int minPreviewGrowthChars;

  final Map<String, _TrackState> _tracks = {};
  int _utteranceCounter = 0;

  void reset([String? trackId]) {
    if (trackId == null) {
      _tracks.clear();
    } else {
      _tracks.remove(trackId);
    }
  }

  /// Processes a raw [SubtitleCueEvent] and returns a normalized update, or `null`
  /// if the cue carries no new semantic text or finality transition.
  NormalizedSubtitleDelta? normalize(SubtitleCueEvent event) {
    final cleaned = _normalizeWhitespace(event.text);
    if (cleaned.isEmpty) return null;

    final track = _tracks.putIfAbsent(event.trackId, () => _TrackState());

    // Exact duplicate of the immediately preceding cue on this track:
    // ONLY skip if finality did NOT transition from interim -> final (P1-39)!
    if (track.lastRaw == cleaned &&
        track.lastStartUs != null &&
        (event.startUs.us - track.lastStartUs!.us).abs() < mergeGapUs) {
      if (!event.isFinal || track.lastWasFinal) {
        return null;
      }
      // Valid interim -> final transition with identical text!
      final id = track.activeUtteranceId ?? _nextUtteranceId(event.trackId);
      track.activeUtteranceId = id;
      track.lastWasFinal = true;
      track.sourceRevision++;
      track.translationRevision++;
      final full = track.accumulatedText.isNotEmpty
          ? track.accumulatedText
          : cleaned;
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

    // Non-rollup VOD or final discrete cue: check bounded recent dedup by (start, text, finality).
    if (!event.isRollup) {
      final sig = '${event.startUs.us}:$cleaned:${event.isFinal ? 'f' : 'p'}';
      if (track.recentSignatures.contains(sig)) return null;
      _recordSignature(track, sig);
      final id = _nextUtteranceId(event.trackId);
      track.startNewUtterance(
        id: id,
        raw: cleaned,
        startUs: event.startUs,
        isFinal: event.isFinal,
      );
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

    // Roll-up caption handling (e.g. YouTube live auto-captions).
    final prev = track.lastRaw;
    final withinWindow =
        track.lastStartUs != null &&
        !track.lastWasFinal &&
        (event.startUs.us - track.lastStartUs!.us).abs() <= mergeGapUs;

    if (prev.isNotEmpty && withinWindow) {
      // Case 1: Pure append ("今天我们" -> "今天我们准备")
      if (cleaned.startsWith(prev)) {
        final delta = cleaned.substring(prev.length).trimLeft();
        if (delta.isEmpty && !event.isFinal) return null;
        track.lastRaw = cleaned;
        track.lastStartUs = event.startUs;
        track.lastWasFinal = event.isFinal;
        if (delta.isNotEmpty) {
          track.accumulatedText = _appendDelta(track.accumulatedText, delta);
        }
        track.sourceRevision++;
        final triggerPreview = _consumePreviewBudgetIfEligible(
          track,
          isFinal: event.isFinal,
        );
        if (event.isFinal) {
          track.translationRevision++;
        }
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

      // Case 2: Suffix-prefix rolling overlap ("今天我们准备去东京" -> "准备去东京旅行")
      final overlap = _suffixPrefixOverlap(prev, cleaned);
      if (overlap >= minOverlapChars) {
        final delta = cleaned.substring(overlap).trimLeft();
        track.lastRaw = cleaned;
        track.lastStartUs = event.startUs;
        if (delta.isEmpty && !event.isFinal) {
          // Pure scroll-up subset of already emitted interim text.
          return null;
        }
        track.lastWasFinal = event.isFinal;
        if (delta.isNotEmpty) {
          track.accumulatedText = _appendDelta(track.accumulatedText, delta);
        }
        track.sourceRevision++;
        final triggerPreview = _consumePreviewBudgetIfEligible(
          track,
          isFinal: event.isFinal,
        );
        if (event.isFinal) {
          track.translationRevision++;
        }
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

      // Case 3: Previous text already contains cleaned as a trailing scroll window.
      if (prev.endsWith(cleaned)) {
        track.lastRaw = cleaned;
        track.lastStartUs = event.startUs;
        if (!event.isFinal) return null;
        track.lastWasFinal = true;
        track.sourceRevision++;
        track.translationRevision++;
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

    // Case 4: Fresh utterance after pause, finalization, or non-overlapping segment.
    final id = _nextUtteranceId(event.trackId);
    track.startNewUtterance(
      id: id,
      raw: cleaned,
      startUs: event.startUs,
      isFinal: event.isFinal,
    );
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

  bool _consumePreviewBudgetIfEligible(
    _TrackState track, {
    required bool isFinal,
  }) {
    if (isFinal) return false;
    if (!track.emittedInitialPreview) {
      track.emittedInitialPreview = true;
      track.previewRevisionCount = 0;
      track.lastPreviewLen = track.accumulatedText.length;
      track.translationRevision++;
      return true;
    }
    if (track.previewRevisionCount < CaptionIdentity.maxPreviewRevisions &&
        track.accumulatedText.length - track.lastPreviewLen >=
            minPreviewGrowthChars) {
      track.previewRevisionCount++;
      track.lastPreviewLen = track.accumulatedText.length;
      track.translationRevision++;
      return true;
    }
    return false;
  }

  String _nextUtteranceId(String trackId) =>
      'sub:$trackId:${++_utteranceCounter}';

  void _recordSignature(_TrackState track, String sig) {
    track.recentSignatures.add(sig);
    track.signatureQueue.add(sig);
    while (track.signatureQueue.length > recentWindowSize) {
      final oldest = track.signatureQueue.removeAt(0);
      track.recentSignatures.remove(oldest);
    }
  }

  static String _normalizeWhitespace(String input) =>
      input.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _appendDelta(String base, String delta) {
    if (base.isEmpty) return delta;
    final needsSpace =
        _isAsciiWordChar(base.codeUnitAt(base.length - 1)) &&
        _isAsciiWordChar(delta.codeUnitAt(0));
    return needsSpace ? '$base $delta' : '$base$delta';
  }

  static bool _isAsciiWordChar(int code) =>
      (code >= 48 && code <= 57) ||
      (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122);

  static int _suffixPrefixOverlap(String previous, String current) {
    final maxLen = previous.length < current.length
        ? previous.length
        : current.length;
    for (var len = maxLen; len >= 1; len--) {
      if (previous.endsWith(current.substring(0, len))) {
        return len;
      }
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

/// Decision produced by [HypothesisStabilizer] for one speech event.
final class StabilizedHypothesis {
  const StabilizedHypothesis({
    required this.identity,
    required this.phase,
    required this.sourceText,
    required this.stablePrefix,
    required this.unstableTail,
    required this.shouldTriggerPreviewTranslation,
    required this.shouldTriggerFinalTranslation,
    required this.usedNativeFinal,
  });

  final CaptionIdentity identity;
  final CaptionPhase phase;
  final String sourceText;
  final String stablePrefix;
  final String unstableTail;
  final bool shouldTriggerPreviewTranslation;
  final bool shouldTriggerFinalTranslation;
  final bool usedNativeFinal;
}

/// Separates Provider native `final` events from local `LocalAgreement-n` stabilization.
///
/// Guarantees:
/// - Enforces tri-state caption lifecycle (`draft -> stabilized -> committed`).
/// - Strict preview revision cap (`<= 2` revisions after first stabilized preview).
/// - Evicts working state upon finalization and keeps a bounded LRU of completed
///   utterance IDs so duplicate `SpeechFinal` events are ignored idempotently (P1-42).
final class HypothesisStabilizer {
  HypothesisStabilizer({
    this.agreementN = 2,
    this.minPreviewGrowthChars = 4,
    this.minPreviewIntervalUs = 600000,
    this.maxCommittedHistory = 256,
    this.maxActiveUtterances = 64,
  }) : assert(agreementN >= 2);

  final int agreementN;
  final int minPreviewGrowthChars;
  final int minPreviewIntervalUs;
  final int maxCommittedHistory;
  final int maxActiveUtterances;

  final LinkedHashMap<String, _UtteranceState> _states = LinkedHashMap();
  final LinkedHashSet<String> _committedIds = LinkedHashSet();

  int get activeStateCount => _states.length;
  int get committedIdCount => _committedIds.length;

  void reset() {
    _states.clear();
    _committedIds.clear();
  }

  void dropUtterance(String utteranceId) => _states.remove(utteranceId);

  /// Processes an interim [SpeechPartial] using `LocalAgreement-n`.
  StabilizedHypothesis? onPartial({
    required TranslationEpoch epoch,
    required SpeechPartial event,
    required MonotonicTimeUs nowMonotonicUs,
    required MediaTimeUs fallbackMediaStartUs,
    bool previewAllowed = true,
  }) {
    final cleaned = event.text.trim();
    if (cleaned.isEmpty) return null;
    if (_committedIds.contains(event.utteranceId)) return null;

    final state = _states.putIfAbsent(
      event.utteranceId,
      () => _UtteranceState(
        utteranceId: event.utteranceId,
        epoch: epoch,
        mediaStartUs: event.startUs ?? fallbackMediaStartUs,
      ),
    );
    _trimActiveStates();

    state.sourceRevision = event.revision > state.sourceRevision
        ? event.revision
        : state.sourceRevision + 1;
    state.history.add(cleaned);
    if (state.history.length > agreementN) {
      state.history.removeAt(0);
    }

    String confirmed = state.stablePrefix;
    if (state.history.length >= agreementN) {
      final lcp = _longestCommonPrefix(state.history);
      final trimmedLcp = _trimToCleanBoundary(lcp, cleaned);
      if (trimmedLcp.length > confirmed.length) {
        confirmed = trimmedLcp;
        state.stablePrefix = confirmed;
      }
    }

    final unstableTail = cleaned.startsWith(confirmed)
        ? cleaned.substring(confirmed.length).trimLeft()
        : cleaned;

    // Not yet stabilized -> stays in `draft` (translatedText MUST remain null).
    if (confirmed.isEmpty || !previewAllowed) {
      final identity = CaptionIdentity(
        epoch: epoch,
        utteranceId: event.utteranceId,
        sourceRevision: state.sourceRevision,
        translationRevision: state.translationRevision,
        previewRevisionCount: state.previewRevisionCount,
        mediaStartUs: state.mediaStartUs,
        mediaEndUs: event.endUs,
      );
      return StabilizedHypothesis(
        identity: identity,
        phase: confirmed.isEmpty ? CaptionPhase.draft : CaptionPhase.stabilized,
        sourceText: cleaned,
        stablePrefix: confirmed,
        unstableTail: unstableTail,
        shouldTriggerPreviewTranslation: false,
        shouldTriggerFinalTranslation: false,
        usedNativeFinal: false,
      );
    }

    // Decide whether to trigger initial stabilized preview (count=0) or subsequent revision (max 2).
    var triggerPreview = false;
    if (!state.hasEmittedInitialPreview) {
      triggerPreview = true;
      state.hasEmittedInitialPreview = true;
      state.previewRevisionCount =
          0; // First stabilized preview counts as 0 revisions!
      state.lastPreviewPrefixLength = confirmed.length;
      state.lastPreviewMonotonicUs = nowMonotonicUs;
      state.translationRevision++;
    } else if (state.previewRevisionCount <
        CaptionIdentity.maxPreviewRevisions) {
      final growth = confirmed.length - state.lastPreviewPrefixLength;
      final elapsed =
          nowMonotonicUs.us - (state.lastPreviewMonotonicUs?.us ?? 0);
      if (growth >= minPreviewGrowthChars && elapsed >= minPreviewIntervalUs) {
        triggerPreview = true;
        state.previewRevisionCount++;
        state.lastPreviewPrefixLength = confirmed.length;
        state.lastPreviewMonotonicUs = nowMonotonicUs;
        state.translationRevision++;
      }
    }

    final identity = CaptionIdentity(
      epoch: epoch,
      utteranceId: event.utteranceId,
      sourceRevision: state.sourceRevision,
      translationRevision: state.translationRevision,
      previewRevisionCount: state.previewRevisionCount,
      mediaStartUs: state.mediaStartUs,
      mediaEndUs: event.endUs,
    );

    return StabilizedHypothesis(
      identity: identity,
      phase: CaptionPhase.stabilized,
      sourceText: cleaned,
      stablePrefix: confirmed,
      unstableTail: unstableTail,
      shouldTriggerPreviewTranslation: triggerPreview,
      shouldTriggerFinalTranslation: false,
      usedNativeFinal: false,
    );
  }

  /// Processes a [SpeechFinal]. When [SpeechFinal.isNativeFinal] is `true`, commits
  /// immediately without waiting for `LocalAgreement-n`. Duplicate finals for the same
  /// `utteranceId` return `null` so they are never billed again (P1-42).
  StabilizedHypothesis? onFinal({
    required TranslationEpoch epoch,
    required SpeechFinal event,
    required MediaTimeUs fallbackMediaStartUs,
    bool anchored = false,
  }) {
    final cleaned = event.text.trim();
    if (cleaned.isEmpty) return null;
    if (_committedIds.contains(event.utteranceId)) return null;

    final state = _states.remove(event.utteranceId);
    _recordCommittedId(event.utteranceId);

    final sourceRevision = (state?.sourceRevision ?? 0) + 1;
    final translationRevision = (state?.translationRevision ?? 0) + 1;
    final previewCount = state?.previewRevisionCount ?? 0;
    final startUs =
        event.startUs ?? state?.mediaStartUs ?? fallbackMediaStartUs;

    final identity = CaptionIdentity(
      epoch: epoch,
      utteranceId: event.utteranceId,
      sourceRevision: sourceRevision,
      translationRevision: translationRevision,
      previewRevisionCount: previewCount,
      mediaStartUs: startUs,
      mediaEndUs: event.endUs,
      hasMediaTiming: anchored && event.startUs != null && event.endUs != null,
    );

    return StabilizedHypothesis(
      identity: identity,
      phase: CaptionPhase.committed,
      sourceText: cleaned,
      stablePrefix: cleaned,
      unstableTail: '',
      shouldTriggerPreviewTranslation: false,
      shouldTriggerFinalTranslation: true,
      usedNativeFinal: event.isNativeFinal,
    );
  }

  void _recordCommittedId(String id) {
    _committedIds.remove(id);
    _committedIds.add(id);
    while (_committedIds.length > maxCommittedHistory) {
      _committedIds.remove(_committedIds.first);
    }
  }

  void _trimActiveStates() {
    while (_states.length > maxActiveUtterances) {
      _states.remove(_states.keys.first);
    }
  }

  static String _longestCommonPrefix(List<String> items) {
    if (items.isEmpty) return '';
    var prefix = items.first;
    for (var i = 1; i < items.length; i++) {
      final other = items[i];
      var len = 0;
      final limit = prefix.length < other.length ? prefix.length : other.length;
      while (len < limit && prefix.codeUnitAt(len) == other.codeUnitAt(len)) {
        len++;
      }
      prefix = prefix.substring(0, len);
      if (prefix.isEmpty) return '';
    }
    return prefix;
  }

  /// Avoids splitting an ASCII Latin word mid-token while allowing CJK character boundaries.
  static String _trimToCleanBoundary(String lcp, String full) {
    if (lcp.isEmpty || lcp.length == full.length) return lcp.trimRight();
    final lastCode = lcp.codeUnitAt(lcp.length - 1);
    final nextCode = full.codeUnitAt(lcp.length);
    if (_isLatinLetter(lastCode) && _isLatinLetter(nextCode)) {
      final lastSpace = lcp.lastIndexOf(' ');
      return lastSpace <= 0 ? '' : lcp.substring(0, lastSpace).trimRight();
    }
    return lcp.trimRight();
  }

  static bool _isLatinLetter(int c) =>
      (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
}

final class _UtteranceState {
  _UtteranceState({
    required this.utteranceId,
    required this.epoch,
    required this.mediaStartUs,
  });

  final String utteranceId;
  final TranslationEpoch epoch;
  final MediaTimeUs mediaStartUs;
  final List<String> history = [];
  String stablePrefix = '';
  int sourceRevision = 0;
  int translationRevision = 0;
  int previewRevisionCount = 0;
  bool hasEmittedInitialPreview = false;
  int lastPreviewPrefixLength = 0;
  MonotonicTimeUs? lastPreviewMonotonicUs;
}

/// Resolves scoped glossary entries with strict `room > streamer > global` precedence,
/// language-pair binding, full-width normalization, and longest-match priority.
abstract final class GlossaryResolver {
  static Map<String, String> resolve({
    required List<GlossaryEntry> entries,
    required String sourceLanguage,
    required String targetLanguage,
    String roomKey = '',
    String streamerKey = '',
  }) {
    final normSource = _normLang(sourceLanguage);
    final normTarget = _normLang(targetLanguage);
    final matched = <GlossaryEntry>[];

    for (final entry in entries) {
      if (_normLang(entry.targetLanguage) != normTarget) continue;
      final entrySource = _normLang(entry.sourceLanguage);
      if (normSource != 'auto' &&
          entrySource != 'auto' &&
          entrySource != normSource) {
        continue;
      }
      final scopeMatches = switch (entry.scope) {
        GlossaryScope.global => true,
        GlossaryScope.streamer =>
          streamerKey.isNotEmpty && entry.streamerKey == streamerKey,
        GlossaryScope.room => roomKey.isNotEmpty && entry.roomKey == roomKey,
      };
      if (scopeMatches) matched.add(entry);
    }

    matched.sort((a, b) {
      final scopeCmp = _scopeRank(b.scope).compareTo(_scopeRank(a.scope));
      if (scopeCmp != 0) return scopeCmp;
      return b.sourceTerm.length.compareTo(a.sourceTerm.length);
    });

    final out = <String, String>{};
    final seenNormalized = <String>{};
    for (final entry in matched) {
      final normTerm = normalizeTerm(
        entry.sourceTerm,
        caseSensitive: entry.caseSensitive,
      );
      if (normTerm.isEmpty) continue;
      if (seenNormalized.add(normTerm)) {
        out[entry.sourceTerm] = entry.targetTerm;
      }
    }
    return out;
  }

  /// Computes a deterministic fingerprint of a resolved glossary map for cache keying.
  static String fingerprint(Map<String, String> resolvedGlossary) {
    if (resolvedGlossary.isEmpty) return 'empty';
    final keys = resolvedGlossary.keys.toList()..sort();
    final buf = StringBuffer();
    for (final k in keys) {
      buf
        ..write(k)
        ..write('=')
        ..write(resolvedGlossary[k])
        ..write(';');
    }
    return buf.toString();
  }

  /// Merges imported entries into [existing] according to [policy].
  static List<GlossaryEntry> mergeImport({
    required List<GlossaryEntry> existing,
    required List<GlossaryEntry> incoming,
    required GlossaryImportConflictPolicy policy,
  }) {
    String conflictKey(GlossaryEntry e) =>
        '${e.scope.name}|${e.roomKey}|${e.streamerKey}|'
        '${_normLang(e.sourceLanguage)}>${_normLang(e.targetLanguage)}|'
        '${normalizeTerm(e.sourceTerm, caseSensitive: e.caseSensitive)}';

    final byKey = <String, GlossaryEntry>{
      for (final e in existing) conflictKey(e): e,
    };

    for (final item in incoming) {
      final k = conflictKey(item);
      if (!byKey.containsKey(k)) {
        byKey[k] = item;
      } else {
        switch (policy) {
          case GlossaryImportConflictPolicy.overwrite:
            byKey[k] = item;
          case GlossaryImportConflictPolicy.keepExisting:
          case GlossaryImportConflictPolicy.skip:
            break;
        }
      }
    }
    return List.unmodifiable(byKey.values);
  }

  /// Normalizes full-width ASCII characters to half-width and collapses whitespace.
  static String normalizeTerm(String input, {bool caseSensitive = false}) {
    final buf = StringBuffer();
    for (final rune in input.trim().runes) {
      if (rune == 0x3000) {
        buf.writeCharCode(0x20);
      } else if (rune >= 0xFF01 && rune <= 0xFF5E) {
        buf.writeCharCode(rune - 0xFEE0);
      } else {
        buf.writeCharCode(rune);
      }
    }
    final collapsed = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    return caseSensitive ? collapsed : collapsed.toLowerCase();
  }

  static String _normLang(String lang) => lang.trim().toLowerCase();

  static int _scopeRank(GlossaryScope scope) => switch (scope) {
    GlossaryScope.global => 0,
    GlossaryScope.streamer => 1,
    GlossaryScope.room => 2,
  };
}
