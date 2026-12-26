import 'package:live_translate/src/contracts/translation_time.dart';

/// Recording subtitle export lifecycle including in-flight preemption & checkpoints.
enum RecordingSubtitlePhase {
  /// No subtitle export job has started.
  idle,

  /// Waiting for an active recording to finish before post-processing.
  queued,

  /// Actively transcribing, translating, or writing `.srt` outputs.
  running,

  /// Immediately yielded because a live recording started.
  preempted,

  /// Paused by user with checkpoint preserved.
  paused,

  /// Resuming from a validated saved checkpoint.
  resuming,

  /// All requested `.srt` variants committed atomically.
  completed,

  /// Some variants succeeded while others failed; succeeded files remain intact.
  partialCompleted,

  /// Export failed; source media remains strictly intact.
  failed,

  /// Cancelled by user.
  cancelled,
}

/// Output SRT variants for recording post-processing.
enum SubtitleExportVariant {
  /// Bilingual `.bilingual.srt`.
  bilingual,

  /// Target language only `.<lang>.srt`.
  targetOnly,

  /// Original language only `.original.srt`.
  sourceOnly,
}

/// One segment entry inside an immutable [RecordingTimelineSnapshot].
final class RecordingSegmentSlice {
  /// Creates a segment slice descriptor.
  const new({required this.segmentIndex, required this.startUs, required this.durationUs, this.included = true});

  /// Zero-based segment index in the recording.
  final int segmentIndex;

  /// Start timestamp of this segment on the final recording timeline.
  final RecordTimeUs startUs;

  /// Duration of this segment in microseconds.
  final int durationUs;

  /// Whether this segment was included in the final merged media file.
  final bool included;
}

/// Immutable recording timeline snapshot used for strict 6-check fast-mode validation.
final class RecordingTimelineSnapshot {
  /// Creates a timeline snapshot.
  const new({
    required this.recordingId,
    required this.attemptId,
    required this.version,
    required this._segments,
    this.finalDurationUs,
    this.isImmutable = true,
    this.hasValidRemuxMapping = true,
    this.sourceLanguage = 'auto',
    this.targetLanguage = '',
  });

  /// Creates a defensively copied immutable snapshot whose [segments] cannot be mutated.
  factory finalized({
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
    hasValidRemuxMapping: hasValidRemuxMapping,
    sourceLanguage: sourceLanguage,
    targetLanguage: targetLanguage,
  );

  /// Recording identity matching the finalized media file.
  final String recordingId;

  /// Recording attempt identifier.
  final String attemptId;

  /// Snapshot schema version (currently `1`).
  final int version;

  final List<RecordingSegmentSlice> _segments;

  /// Final merged duration in microseconds.
  final int? finalDurationUs;

  /// Whether this snapshot is sealed and immutable.
  final bool isImmutable;

  /// Whether remux/discontinuity timing mapping remained valid across segments.
  final bool hasValidRemuxMapping;

  /// Source language associated with the live recording log.
  final String sourceLanguage;

  /// Target language associated with the live recording log.
  final String targetLanguage;

  /// Unmodifiable list of segment slices.
  List<RecordingSegmentSlice> get segments => List<RecordingSegmentSlice>.unmodifiable(_segments);

  /// Returns an immutable copy of this snapshot.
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
  /// Creates an immutable checkpoint payload.
  const new({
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

  /// Owning recording identifier.
  final String recordingId;

  /// Highest completed recording media timestamp.
  final RecordTimeUs completedUpToUs;

  /// Count of durably saved cues in [completedCues].
  final int completedCueCount;

  /// Last processed segment index.
  final int lastSegmentIndex;

  /// Engine identifier bound to this checkpoint.
  final String engineId;

  /// Source language bound to this checkpoint.
  final String sourceLanguage;

  /// Target language bound to this checkpoint.
  final String targetLanguage;

  /// Media size + mtime revision binding.
  final String mediaRevision;

  /// Fingerprint of language, engine, variants, and line ordering.
  final String configFingerprint;

  /// Serialized completed cue snapshots.
  final List<TranslationJson> completedCues;

  /// Wall-clock save timestamp in milliseconds since epoch.
  final int savedAtMs;

  /// Serializes this checkpoint to JSON.
  TranslationJson toJson() => {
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

  /// Parses a checkpoint from JSON, returning null if invalid.
  static RecordingSubtitleCheckpoint? fromJson(Object? raw) {
    if (raw is! TranslationJson) return null;
    final recId = raw['recordingId'];
    final upTo = raw['completedUpToUs'];
    final count = raw['completedCueCount'];
    if (recId is! String || recId.isEmpty || upTo is! int || count is! int) {
      return null;
    }
    final cuesRaw = raw['completedCues'];
    final cues = <TranslationJson>[];
    if (cuesRaw is List) {
      for (final item in cuesRaw) {
        if (item is TranslationJson) cues.add(Map<String, Object?>.unmodifiable(item));
      }
    }
    return RecordingSubtitleCheckpoint(
      recordingId: recId,
      completedUpToUs: RecordTimeUs(upTo),
      completedCueCount: count,
      lastSegmentIndex: raw['lastSegmentIndex'] is int ? raw['lastSegmentIndex']! as int : 0,
      engineId: raw['engineId'] is String ? raw['engineId']! as String : '',
      sourceLanguage: raw['sourceLanguage'] is String ? raw['sourceLanguage']! as String : 'auto',
      targetLanguage: raw['targetLanguage'] is String ? raw['targetLanguage']! as String : 'zh-CN',
      mediaRevision: raw['mediaRevision'] is String ? raw['mediaRevision']! as String : '',
      configFingerprint: raw['configFingerprint'] is String ? raw['configFingerprint']! as String : '',
      completedCues: List<TranslationJson>.unmodifiable(cues),
      savedAtMs: raw['savedAtMs'] is int ? raw['savedAtMs']! as int : 0,
    );
  }
}

/// Per-file atomic `.partial -> .srt` commit outcome.
final class RecordingSubtitleFileResult {
  /// Creates a per-file export outcome.
  const new({
    required this.variant,
    required this.outputPath,
    this.partialPath = '',
    this.cueCount = 0,
    this.succeeded = false,
    this.errorMessage = '',
  });

  /// Exported subtitle variant.
  final SubtitleExportVariant variant;

  /// Canonical final `.srt` output path.
  final String outputPath;

  /// Temporary `.partial` staging path used during write.
  final String partialPath;

  /// Number of SRT cues written.
  final int cueCount;

  /// Whether atomic commit succeeded.
  final bool succeeded;

  /// Failure reason if [succeeded] is false.
  final String errorMessage;
}

/// Complete state of a decoupled recording subtitle export job.
///
/// Translation errors never fail or mutate the source recording ([sourceMediaIntact] is always true).
final class RecordingSubtitleJobState {
  /// Creates an immutable recording subtitle job snapshot.
  const new({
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

  /// Unique job identifier.
  final String jobId;

  /// Owning recording identifier.
  final String recordingId;

  /// Current export phase.
  final RecordingSubtitlePhase phase;

  /// Normalized progress in `[0.0, 1.0]`.
  final double progress;

  /// Processed media duration in recording microseconds.
  final RecordTimeUs processedUs;

  /// Total media duration in recording microseconds.
  final RecordTimeUs totalUs;

  /// Latest durable checkpoint, if any.
  final RecordingSubtitleCheckpoint? checkpoint;

  /// Whether validated fast-mode log reuse was used.
  final bool usedFastMode;

  /// Reason fast mode fell back to audio post-processing, if applicable.
  final String fastModeFallbackReason;

  /// Per-file commit results.
  final List<RecordingSubtitleFileResult> fileResults;

  /// Optional status or failure message.
  final String errorMessage;

  /// Invariant affirming the source recording file was never modified.
  final bool sourceMediaIntact;

  /// Returns a copy with selected fields replaced while preserving [sourceMediaIntact].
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
    fastModeFallbackReason: fastModeFallbackReason ?? this.fastModeFallbackReason,
    fileResults: fileResults ?? this.fileResults,
    errorMessage: errorMessage ?? this.errorMessage,
  );
}
