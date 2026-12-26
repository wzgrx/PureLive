import 'dart:collection';

import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/subtitle_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Decision produced by [HypothesisStabilizer] for one speech event.
final class StabilizedHypothesis {
  /// Creates a stabilized hypothesis decision.
  const new({
    required this.identity,
    required this.phase,
    required this.sourceText,
    required this.stablePrefix,
    required this.unstableTail,
    required this.shouldTriggerPreviewTranslation,
    required this.shouldTriggerFinalTranslation,
    required this.usedNativeFinal,
  });

  /// Utterance identity and revision counters.
  final CaptionIdentity identity;

  /// Resulting progressive lifecycle phase (`draft`, `stabilized`, or `committed`).
  final CaptionPhase phase;

  /// Complete current source text.
  final String sourceText;

  /// Confirmed stable source prefix.
  final String stablePrefix;

  /// Remaining unconfirmed trailing source text.
  final String unstableTail;

  /// Whether a stabilized preview translation should be dispatched.
  final bool shouldTriggerPreviewTranslation;

  /// Whether a final committed translation should be dispatched.
  final bool shouldTriggerFinalTranslation;

  /// Whether finalization came from a provider-native `final` event.
  final bool usedNativeFinal;
}

/// Separates Provider native `final` events from local `LocalAgreement-n` stabilization.
///
/// Guarantees:
/// - Tri-state caption lifecycle (`draft -> stabilized -> committed`).
/// - Strict preview revision cap (`<= 2` revisions after first stabilized preview).
/// - Evicts working state upon finalization and keeps a bounded LRU of completed
///   utterance IDs so duplicate [SpeechFinal] events are ignored idempotently.
final class HypothesisStabilizer {
  /// Creates a hypothesis stabilizer.
  new({
    this.agreementN = 2,
    this.minPreviewGrowthChars = 4,
    this.minPreviewIntervalUs = 600000,
    this.maxCommittedHistory = 256,
    this.maxActiveUtterances = 64,
  }) : assert(agreementN >= 2, 'agreementN must be at least 2');

  /// Creates a low-latency stabilizer reducing interim preview debounce from
  /// 600 ms to 220 ms for rapid real-time livestream captions.
  factory lowLatency() => HypothesisStabilizer(minPreviewGrowthChars: 2, minPreviewIntervalUs: 220000);

  /// Consecutive partial hypotheses required to confirm a common prefix.
  final int agreementN;

  /// Minimum confirmed prefix growth before triggering another preview revision.
  final int minPreviewGrowthChars;

  /// Minimum monotonic interval between preview translations (microseconds).
  final int minPreviewIntervalUs;

  /// Bounded LRU size of finalized utterance IDs to ignore duplicate finals.
  final int maxCommittedHistory;

  /// Bounded capacity of concurrently tracked in-flight utterances.
  final int maxActiveUtterances;

  final LinkedHashMap<String, _UtteranceState> _states = LinkedHashMap();
  final LinkedHashSet<String> _committedIds = LinkedHashSet();

  /// Number of currently tracked in-flight utterances.
  int get activeStateCount => _states.length;

  /// Number of committed utterance IDs retained in the dedup LRU.
  int get committedIdCount => _committedIds.length;

  /// Clears all active and committed state.
  void reset() {
    _states.clear();
    _committedIds.clear();
  }

  /// Drops active state for [utteranceId].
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

    state.sourceRevision = event.revision > state.sourceRevision ? event.revision : state.sourceRevision + 1;
    state.history.add(cleaned);
    if (state.history.length > agreementN) {
      state.history.removeAt(0);
    }

    var confirmed = state.stablePrefix;
    if (state.history.length >= agreementN) {
      final lcp = _longestCommonPrefix(state.history);
      final trimmedLcp = _trimToCleanBoundary(lcp, cleaned);
      if (trimmedLcp.length > confirmed.length) {
        confirmed = trimmedLcp;
        state.stablePrefix = confirmed;
      }
    }

    final unstableTail = cleaned.startsWith(confirmed) ? cleaned.substring(confirmed.length).trimLeft() : cleaned;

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

    var triggerPreview = false;
    if (!state.hasEmittedInitialPreview) {
      triggerPreview = true;
      state
        ..hasEmittedInitialPreview = true
        ..previewRevisionCount = 0
        ..lastPreviewPrefixLength = confirmed.length
        ..lastPreviewMonotonicUs = nowMonotonicUs
        ..translationRevision += 1;
    } else if (state.previewRevisionCount < CaptionIdentity.maxPreviewRevisions) {
      final growth = confirmed.length - state.lastPreviewPrefixLength;
      final elapsed = nowMonotonicUs.us - (state.lastPreviewMonotonicUs?.us ?? 0);
      if (growth >= minPreviewGrowthChars && elapsed >= minPreviewIntervalUs) {
        triggerPreview = true;
        state
          ..previewRevisionCount += 1
          ..lastPreviewPrefixLength = confirmed.length
          ..lastPreviewMonotonicUs = nowMonotonicUs
          ..translationRevision += 1;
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

  /// Processes a [SpeechFinal], committing immediately and ignoring duplicates idempotently.
  StabilizedHypothesis? onFinal({
    required TranslationEpoch epoch,
    required SpeechFinal event,
    required MediaTimeUs fallbackMediaStartUs,
  }) {
    final cleaned = event.text.trim();
    if (cleaned.isEmpty) return null;
    if (_committedIds.contains(event.utteranceId)) return null;

    final state = _states.remove(event.utteranceId);
    _recordCommittedId(event.utteranceId);

    final sourceRevision = (state?.sourceRevision ?? 0) + 1;
    final translationRevision = (state?.translationRevision ?? 0) + 1;
    final previewCount = state?.previewRevisionCount ?? 0;
    final startUs = event.startUs ?? state?.mediaStartUs ?? fallbackMediaStartUs;

    final identity = CaptionIdentity(
      epoch: epoch,
      utteranceId: event.utteranceId,
      sourceRevision: sourceRevision,
      translationRevision: translationRevision,
      previewRevisionCount: previewCount,
      mediaStartUs: startUs,
      mediaEndUs: event.endUs,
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
    _committedIds
      ..remove(id)
      ..add(id);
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

  static bool _isLatinLetter(int c) => (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
}

final class _UtteranceState {
  new({required this.utteranceId, required this.epoch, required this.mediaStartUs});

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
