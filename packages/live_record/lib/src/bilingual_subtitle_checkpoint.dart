import 'dart:convert';
import 'dart:io';

import 'package:live_translate/live_translate.dart';

/// Permit issued by the host resource gate for recording subtitle post-processing.
abstract interface class SubtitleResourcePermit {
  /// Whether this permit is still valid and has not been preempted.
  bool get isActive;

  /// Releases this permit idempotently.
  void release();
}

/// Host resource gate enforcing `playback > recording > subtitle post-processing`.
abstract interface class SubtitleResourceGate {
  /// Whether a live recording is currently active.
  bool get hasActiveRecording;

  /// Requests a post-processing permit, returning `null` if recording is active.
  ///
  /// When a live recording starts while held, [onPreempt] fires synchronously.
  SubtitleResourcePermit? acquirePostProcess({required String jobId, required void Function(String reason) onPreempt});
}

/// [SubtitleResourceGate] bridge backed directly by [MediaResourceArbiter].
final class ArbiterSubtitleResourceGate implements SubtitleResourceGate {
  /// Wraps [arbiter].
  const new(this.arbiter);

  /// Shared playback/recording/translation resource arbiter.
  final MediaResourceArbiter arbiter;

  @override
  bool get hasActiveRecording => arbiter.hasActiveRecording;

  @override
  SubtitleResourcePermit? acquirePostProcess({required String jobId, required void Function(String reason) onPreempt}) {
    final permit = arbiter.acquire(
      kind: MediaResourceKind.recordingSubtitlePostProcess,
      ownerId: jobId,
      onPreempt: onPreempt,
    );
    return permit == null ? null : _ArbiterPermitAdapter(arbiter, permit);
  }
}

final class _ArbiterPermitAdapter implements SubtitleResourcePermit {
  new(this._arbiter, this._inner);

  final MediaResourceArbiter _arbiter;
  final MediaResourcePermit _inner;

  @override
  bool get isActive => _inner.isActive;

  @override
  void release() => _arbiter.release(_inner);
}

/// One normalized bilingual or monolingual subtitle cue bound to [RecordTimeUs].
final class RecordingSubtitleCue {
  /// Creates an immutable recording subtitle cue.
  const new({required this.startUs, required this.endUs, required this.sourceText, this.translatedText = ''});

  /// Cue start timestamp in recording microseconds.
  final RecordTimeUs startUs;

  /// Cue end timestamp in recording microseconds.
  final RecordTimeUs endUs;

  /// Original source language text.
  final String sourceText;

  /// Translated target language text (empty when unavailable).
  final String translatedText;

  /// Serializes this cue to JSON.
  TranslationJson toJson() => {
    'startUs': startUs.us,
    'endUs': endUs.us,
    'sourceText': sourceText,
    if (translatedText.isNotEmpty) 'translatedText': translatedText,
  };

  /// Parses a cue from JSON, returning `null` if malformed or empty.
  static RecordingSubtitleCue? fromJson(Object? raw) {
    if (raw is! TranslationJson) return null;
    final start = raw['startUs'];
    final end = raw['endUs'];
    final source = raw['sourceText'];
    final translated = raw['translatedText'];
    if (start is! int ||
        end is! int ||
        start < 0 ||
        end <= start ||
        source is! String ||
        (translated != null && translated is! String)) {
      return null;
    }
    final cleanSource = source.trim();
    final cleanTranslated = translated is String ? translated.trim() : '';
    if (cleanSource.isEmpty && cleanTranslated.isEmpty) return null;
    return RecordingSubtitleCue(
      startUs: RecordTimeUs(start),
      endUs: RecordTimeUs(end),
      sourceText: cleanSource,
      translatedText: cleanTranslated,
    );
  }
}

/// Durable checkpoint envelope binding progress and completed cues to exact
/// recording identity, media revision, engine, language pair, config fingerprint,
/// and owning job attempt.
final class RecordingSubtitleCheckpointEnvelope {
  /// Creates a validated checkpoint envelope.
  const new({
    required this.checkpoint,
    required this.mediaSizeBytes,
    required this.mediaModifiedMs,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.variants,
    this.ownerJobId = '',
    this.completedCues = const [],
  });

  /// Inner checkpoint progress descriptor.
  final RecordingSubtitleCheckpoint checkpoint;

  /// Recorded media file size in bytes when checkpointed.
  final int mediaSizeBytes;

  /// Recorded media file mtime in milliseconds since epoch.
  final int mediaModifiedMs;

  /// Requested source language.
  final String sourceLanguage;

  /// Requested target language.
  final String targetLanguage;

  /// Sorted variant names requested for this export.
  final List<String> variants;

  /// Owning job identifier preventing cross-attempt deletion.
  final String ownerJobId;

  /// Snapshot of all completed cues up to [RecordingSubtitleCheckpoint.completedUpToUs].
  final List<RecordingSubtitleCue> completedCues;

  /// Stable media file revision identifier.
  String get mediaRevision => '$mediaSizeBytes:$mediaModifiedMs';

  /// Computes a canonical configuration fingerprint for checkpoint reuse checks.
  static String computeConfigFingerprint({
    required String sourceLanguage,
    required String targetLanguage,
    required String engineId,
    required Iterable<String> sortedVariants,
    required bool targetOnTop,
  }) =>
      '${sourceLanguage.trim().toLowerCase()}|'
      '${targetLanguage.trim().toLowerCase()}|'
      '${engineId.trim().toLowerCase()}|'
      '${sortedVariants.join(',')}|'
      '${targetOnTop ? 'top' : 'bottom'}';

  /// Returns whether this checkpoint safely matches the requested export configuration.
  bool matches({
    required String recordingId,
    required int mediaSizeBytes,
    required int mediaModifiedMs,
    required String sourceLanguage,
    required String targetLanguage,
    required String engineId,
    required Set<SubtitleExportVariant> variants,
    bool targetOnTop = true,
    int? expectedDurationUs,
  }) {
    if (recordingId.isEmpty || checkpoint.recordingId != recordingId) return false;
    final normEngine = engineId.trim().toLowerCase();
    final storedEngine = checkpoint.engineId.trim().toLowerCase();
    if (normEngine.isEmpty || storedEngine.isEmpty || storedEngine != normEngine) return false;
    if (this.mediaSizeBytes != mediaSizeBytes || this.mediaModifiedMs != mediaModifiedMs) return false;
    final expectedMediaRevision = '$mediaSizeBytes:$mediaModifiedMs';
    if (checkpoint.mediaRevision.isNotEmpty && checkpoint.mediaRevision != expectedMediaRevision) return false;
    if (this.sourceLanguage.trim().toLowerCase() != sourceLanguage.trim().toLowerCase() ||
        checkpoint.sourceLanguage.trim().toLowerCase() != sourceLanguage.trim().toLowerCase()) {
      return false;
    }
    if (this.targetLanguage.trim().toLowerCase() != targetLanguage.trim().toLowerCase() ||
        checkpoint.targetLanguage.trim().toLowerCase() != targetLanguage.trim().toLowerCase()) {
      return false;
    }
    final requestedNames = variants.map((v) => v.name).toList()..sort();
    final storedNames = List<String>.of(this.variants)..sort();
    if (requestedNames.length != storedNames.length) return false;
    for (var i = 0; i < requestedNames.length; i++) {
      if (requestedNames[i] != storedNames[i]) return false;
    }
    final expectedFingerprint = computeConfigFingerprint(
      sourceLanguage: sourceLanguage,
      targetLanguage: targetLanguage,
      engineId: engineId,
      sortedVariants: requestedNames,
      targetOnTop: targetOnTop,
    );
    if (checkpoint.configFingerprint.isNotEmpty && checkpoint.configFingerprint != expectedFingerprint) {
      return false;
    }
    if (checkpoint.completedUpToUs.us < 0 ||
        checkpoint.completedCueCount < 0 ||
        completedCues.length != checkpoint.completedCueCount) {
      return false;
    }
    if (expectedDurationUs != null &&
        expectedDurationUs > 0 &&
        checkpoint.completedUpToUs.us > expectedDurationUs + 2000000) {
      return false;
    }
    return true;
  }

  /// Serializes this envelope to JSON.
  TranslationJson toJson() => {
    'version': 2,
    'checkpoint': checkpoint.toJson(),
    'mediaSizeBytes': mediaSizeBytes,
    'mediaModifiedMs': mediaModifiedMs,
    'sourceLanguage': sourceLanguage,
    'targetLanguage': targetLanguage,
    'variants': variants,
    if (ownerJobId.isNotEmpty) 'ownerJobId': ownerJobId,
    'completedCues': [for (final cue in completedCues) cue.toJson()],
  };

  /// Parses a version-2 checkpoint envelope strictly, rejecting any cue corruption.
  static RecordingSubtitleCheckpointEnvelope? fromJson(Object? raw) {
    if (raw is! TranslationJson || raw['version'] != 2) return null;
    final cp = RecordingSubtitleCheckpoint.fromJson(raw['checkpoint']);
    final size = raw['mediaSizeBytes'];
    final modified = raw['mediaModifiedMs'];
    final srcLang = raw['sourceLanguage'];
    final tgtLang = raw['targetLanguage'];
    final rawVariants = raw['variants'];
    if (cp == null ||
        cp.engineId.trim().isEmpty ||
        cp.completedUpToUs.us < 0 ||
        cp.completedCueCount < 0 ||
        size is! int ||
        size < 0 ||
        modified is! int ||
        srcLang is! String ||
        tgtLang is! String ||
        rawVariants is! List) {
      return null;
    }
    final variants = rawVariants.whereType<String>().toList(growable: false);
    if (variants.isEmpty || variants.length != rawVariants.length) return null;

    final rawCues = raw['completedCues'];
    if (rawCues is! List) return null;
    final cues = <RecordingSubtitleCue>[];
    for (final item in rawCues) {
      final cue = RecordingSubtitleCue.fromJson(item);
      if (cue == null) return null;
      cues.add(cue);
    }
    if (cues.length != cp.completedCueCount) return null;

    final ownerJobId = raw['ownerJobId'] is String ? raw['ownerJobId']! as String : '';
    return RecordingSubtitleCheckpointEnvelope(
      checkpoint: cp,
      mediaSizeBytes: size,
      mediaModifiedMs: modified,
      sourceLanguage: srcLang,
      targetLanguage: tgtLang,
      variants: variants,
      ownerJobId: ownerJobId,
      completedCues: List.unmodifiable(cues),
    );
  }
}

/// Result of the 6 mandatory fast-mode reuse checks.
final class FastModeValidationResult {
  /// Creates a validation result.
  const new({required this.eligible, this.fallbackReason = '', this.cues = const []});

  /// Whether live caption logs can be reused directly without audio re-processing.
  final bool eligible;

  /// Machine-readable reason when [eligible] is false.
  final String fallbackReason;

  /// Validated committed cues when [eligible] is true.
  final List<RecordingSubtitleCue> cues;
}

/// Evaluates all 6 mandatory fast-mode checks before reusing live recording caption logs.
final class RecordingSubtitleFastModeValidator {
  /// Creates a fast-mode validator.
  const new();

  static const int _durationToleranceUs = 2000000;
  static const int _segmentGapToleranceUs = 50000;

  /// Validates [timeline] and [captionLogFile] against all 6 fast-mode preconditions.
  Future<FastModeValidationResult> validate({
    required String recordingId,
    required RecordingTimelineSnapshot? timeline,
    required File? captionLogFile,
    required String requestedSourceLanguage,
    required Set<SubtitleExportVariant> requestedVariants,
    String requestedTargetLanguage = '',
    int? expectedDurationUs,
  }) async {
    if (timeline == null ||
        timeline.recordingId.isEmpty ||
        timeline.attemptId.isEmpty ||
        timeline.recordingId != recordingId) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'recording_id_mismatch');
    }
    if (!timeline.isImmutable || timeline.version != 1) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'invalid_timeline_snapshot');
    }

    final included = timeline.segments.where((s) => s.included && s.durationUs > 0).toList();
    if (included.isEmpty) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'segment_clock_empty');
    }
    if (included.first.startUs.us > _segmentGapToleranceUs) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'segment_clock_missing_start');
    }
    var lastEndUs = included.first.startUs.us;
    for (final seg in included) {
      if (seg.startUs.us < lastEndUs - _segmentGapToleranceUs) {
        return const FastModeValidationResult(eligible: false, fallbackReason: 'segment_clock_non_monotonic');
      }
      if (seg.startUs.us - lastEndUs > _segmentGapToleranceUs) {
        return const FastModeValidationResult(eligible: false, fallbackReason: 'segment_clock_discontinuous_gap');
      }
      lastEndUs = seg.startUs.us + seg.durationUs;
    }
    final targetDurationUs = expectedDurationUs ?? timeline.finalDurationUs;
    if (targetDurationUs == null || targetDurationUs <= 0) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'missing_final_duration');
    }
    if ((lastEndUs - targetDurationUs).abs() > _durationToleranceUs) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'segment_clock_coverage_mismatch');
    }
    if (!timeline.hasValidRemuxMapping) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'invalid_remux_mapping');
    }

    final needsTranslation =
        requestedVariants.contains(SubtitleExportVariant.bilingual) ||
        requestedVariants.contains(SubtitleExportVariant.targetOnly);
    final reqTargetNorm = requestedTargetLanguage.trim().toLowerCase();
    final snapTargetNorm = timeline.targetLanguage.trim().toLowerCase();
    if (needsTranslation && (reqTargetNorm.isEmpty || snapTargetNorm.isEmpty || snapTargetNorm != reqTargetNorm)) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'timeline_target_language_mismatch');
    }

    if (captionLogFile == null || !captionLogFile.existsSync()) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_log_missing');
    }

    final cues = <RecordingSubtitleCue>[];
    var lastStartMs = -1;
    try {
      for (final line in await captionLogFile.readAsLines()) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final decoded = jsonDecode(trimmed);
        if (decoded is! TranslationJson) {
          return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_log_corrupted');
        }
        if (decoded['committed'] != true) continue;
        if (decoded['recordingId'] != timeline.recordingId) {
          return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_log_recording_id_mismatch');
        }
        if (decoded['attemptId'] != timeline.attemptId) {
          return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_log_attempt_id_mismatch');
        }
        if (needsTranslation) {
          final entryTarget = decoded['targetLanguage'];
          if (entryTarget is! String || entryTarget.trim().toLowerCase() != reqTargetNorm) {
            return const FastModeValidationResult(eligible: false, fallbackReason: 'target_language_mismatch');
          }
        }
        final cue = RecordingSubtitleCue.fromJson(decoded);
        if (cue == null) {
          return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_log_malformed_committed_cue');
        }
        final startMs = cue.startUs.us ~/ 1000;
        final endMs = cue.endUs.us ~/ 1000;
        if (endMs <= startMs) {
          return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_cue_duration_below_1ms');
        }
        if (startMs < lastStartMs) {
          return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_log_non_monotonic_cues');
        }
        if (cue.endUs.us > targetDurationUs + _durationToleranceUs) {
          return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_cue_out_of_recording_bounds');
        }
        lastStartMs = startMs;
        cues.add(cue);
      }
    } on Object {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_log_corrupted');
    }
    if (cues.isEmpty) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'caption_log_no_committed_cues');
    }

    final reqLang = requestedSourceLanguage.trim().toLowerCase();
    final snapLang = timeline.sourceLanguage.trim().toLowerCase();
    if (reqLang.isNotEmpty && reqLang != 'auto' && snapLang.isNotEmpty && snapLang != 'auto' && reqLang != snapLang) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'source_language_mismatch');
    }
    if (needsTranslation && cues.any((c) => c.translatedText.isEmpty)) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'incomplete_translated_text_for_variant');
    }
    final needsSource =
        requestedVariants.contains(SubtitleExportVariant.bilingual) ||
        requestedVariants.contains(SubtitleExportVariant.sourceOnly);
    if (needsSource && cues.any((c) => c.sourceText.isEmpty)) {
      return const FastModeValidationResult(eligible: false, fallbackReason: 'incomplete_source_text_for_variant');
    }
    return FastModeValidationResult(eligible: true, cues: List.unmodifiable(cues));
  }
}
