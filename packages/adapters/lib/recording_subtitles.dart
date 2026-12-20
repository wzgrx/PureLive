import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:astra_contracts/astra_contracts.dart';

import 'recordings.dart' show recordingMovieDurationUs;

/// Permit issued by the host's `MediaResourceArbiter` for recording subtitle post-processing.
///
/// Decoupled from `astra_application` so `astra_adapters` depends only on `astra_contracts`,
/// while `apps/client` bridges `MediaResourceArbiter` directly.
abstract interface class SubtitleResourcePermit {
  bool get isActive;
  void release();
}

/// Host resource gate enforcing `playback > recording > subtitle post-processing` (R8).
abstract interface class SubtitleResourceGate {
  bool get hasActiveRecording;

  /// Requests a post-processing permit. Returns `null` if a live recording is currently
  /// active. When a new live recording starts while this permit is held, [onPreempt]
  /// is invoked synchronously so the task yields immediately without blocking recording.
  SubtitleResourcePermit? acquirePostProcess({
    required String jobId,
    required void Function(String reason) onPreempt,
  });
}

/// One normalized bilingual/monolingual subtitle cue bound to `RecordTimeUs`.
final class RecordingSubtitleCue {
  const RecordingSubtitleCue({
    required this.startUs,
    required this.endUs,
    required this.sourceText,
    this.translatedText = '',
  });

  final RecordTimeUs startUs;
  final RecordTimeUs endUs;
  final String sourceText;
  final String translatedText;

  Json toJson() => {
    'startUs': startUs.us,
    'endUs': endUs.us,
    'sourceText': sourceText,
    if (translatedText.isNotEmpty) 'translatedText': translatedText,
  };

  static RecordingSubtitleCue? fromJson(Object? raw) {
    if (raw is! Json) return null;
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

/// Durable checkpoint envelope binding checkpoint progress & completed cue content
/// to exact recording identity, media revision, engine, language pair, config
/// fingerprint, and owning attempt (P1-27, P1-28, P1-30).
final class RecordingSubtitleCheckpointEnvelope {
  const RecordingSubtitleCheckpointEnvelope({
    required this.checkpoint,
    required this.mediaSizeBytes,
    required this.mediaModifiedMs,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.variants,
    this.ownerJobId = '',
    this.readyForExport = false,
    this.usedFastMode = false,
    this.completedCues = const [],
  });

  final RecordingSubtitleCheckpoint checkpoint;
  final int mediaSizeBytes;
  final int mediaModifiedMs;
  final String sourceLanguage;
  final String targetLanguage;
  final List<String> variants;
  final String ownerJobId;
  // Audio processing finished. A retry can commit the remaining files without
  // re-opening the speech provider or seeking beyond the final audio frame.
  final bool readyForExport;
  final bool usedFastMode;
  final List<RecordingSubtitleCue> completedCues;

  String get mediaRevision => '$mediaSizeBytes:$mediaModifiedMs';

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
    if (recordingId.isEmpty || checkpoint.recordingId != recordingId) {
      return false;
    }
    // Strict exact engine matching — empty engine identifiers never bypass check (P1-28).
    final normEngine = engineId.trim().toLowerCase();
    final storedEngine = checkpoint.engineId.trim().toLowerCase();
    if (normEngine.isEmpty ||
        storedEngine.isEmpty ||
        storedEngine != normEngine) {
      return false;
    }
    if (this.mediaSizeBytes != mediaSizeBytes ||
        this.mediaModifiedMs != mediaModifiedMs) {
      return false;
    }
    final expectedMediaRevision = '$mediaSizeBytes:$mediaModifiedMs';
    if (checkpoint.mediaRevision.isNotEmpty &&
        checkpoint.mediaRevision != expectedMediaRevision) {
      return false;
    }
    if (this.sourceLanguage.trim().toLowerCase() !=
            sourceLanguage.trim().toLowerCase() ||
        checkpoint.sourceLanguage.trim().toLowerCase() !=
            sourceLanguage.trim().toLowerCase()) {
      return false;
    }
    if (this.targetLanguage.trim().toLowerCase() !=
            targetLanguage.trim().toLowerCase() ||
        checkpoint.targetLanguage.trim().toLowerCase() !=
            targetLanguage.trim().toLowerCase()) {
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
    if (checkpoint.configFingerprint.isNotEmpty &&
        checkpoint.configFingerprint != expectedFingerprint) {
      return false;
    }
    // Reject any progress/cue count discrepancy (P1-27, P1-28).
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

  Json toJson() => {
    'version': 2,
    // Keep the canonical cue list only once. Accept the earlier duplicated
    // representation on read, but never resume from a conflicting inner copy.
    'checkpoint': (checkpoint.toJson()..remove('completedCues')),
    if (readyForExport) 'readyForExport': true,
    if (usedFastMode) 'usedFastMode': true,
    'mediaSizeBytes': mediaSizeBytes,
    'mediaModifiedMs': mediaModifiedMs,
    'sourceLanguage': sourceLanguage,
    'targetLanguage': targetLanguage,
    'variants': variants,
    if (ownerJobId.isNotEmpty) 'ownerJobId': ownerJobId,
    'completedCues': [for (final cue in completedCues) cue.toJson()],
  };

  /// Strictly parses a checkpoint envelope. Rejects (`null`) if ANY stored cue is
  /// malformed or if `completedCues.length != checkpoint.completedCueCount` (P1-27, P1-28).
  static RecordingSubtitleCheckpointEnvelope? fromJson(Object? raw) {
    if (raw is! Json) return null;
    if (raw['version'] != 2) return null;
    final metadata = raw['checkpoint'];
    final rawCues = raw['completedCues'];
    if (metadata is! Json || rawCues is! List) return null;
    final inner = metadata['completedCues'];
    if (inner != null) {
      if (inner is! List || inner.length != rawCues.length) return null;
      for (var i = 0; i < inner.length; i++) {
        final a = RecordingSubtitleCue.fromJson(inner[i]);
        final b = RecordingSubtitleCue.fromJson(rawCues[i]);
        if (a == null || b == null || a.startUs.us != b.startUs.us ||
            a.endUs.us != b.endUs.us || a.sourceText != b.sourceText ||
            a.translatedText != b.translatedText) return null;
      }
    }
    final cp = RecordingSubtitleCheckpoint.fromJson({...metadata, 'completedCues': rawCues});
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

    final cues = <RecordingSubtitleCue>[];
    for (final item in rawCues) {
      final cue = RecordingSubtitleCue.fromJson(item);
      // Reject corrupted cue entries instead of silently dropping them (P1-28).
      if (cue == null) return null;
      cues.add(cue);
    }
    if (cues.length != cp.completedCueCount) return null;
    if (raw['readyForExport'] == true && (cues.isEmpty ||
        cp.configFingerprint.isEmpty || cp.mediaRevision.isEmpty ||
        cp.completedUpToUs.us != cues.fold<int>(0, (end, c) =>
            c.endUs.us > end ? c.endUs.us : end))) return null;

    final ownerJobId = raw['ownerJobId'] is String
        ? raw['ownerJobId'] as String
        : '';

    return RecordingSubtitleCheckpointEnvelope(
      checkpoint: cp,
      mediaSizeBytes: size,
      mediaModifiedMs: modified,
      sourceLanguage: srcLang,
      targetLanguage: tgtLang,
      variants: variants,
      ownerJobId: ownerJobId,
      readyForExport: raw['readyForExport'] == true,
      usedFastMode: raw['usedFastMode'] == true,
      completedCues: List.unmodifiable(cues),
    );
  }
}

/// Result of the 6 mandatory fast-mode checks (UI Spec §5.2, P1-29, P1-50).
final class FastModeValidationResult {
  const FastModeValidationResult({
    required this.eligible,
    this.fallbackReason = '',
    this.cues = const [],
  });

  final bool eligible;
  final String fallbackReason;
  final List<RecordingSubtitleCue> cues;
}

/// Evaluates all 6 mandatory fast-mode checks before reusing live recording caption logs.
/// Requires positive `recordingId`, `attemptId`, and `targetLanguage` matches (P1-29).
final class RecordingSubtitleFastModeValidator {
  const RecordingSubtitleFastModeValidator();

  static const int _durationToleranceUs = 2000000; // 2 seconds
  static const int _segmentGapToleranceUs = 50000; // 50 ms seam tolerance

  Future<FastModeValidationResult> validate({
    required String recordingId,
    required RecordingTimelineSnapshot? timeline,
    required File? captionLogFile,
    required String requestedSourceLanguage,
    required Set<SubtitleExportVariant> requestedVariants,
    String requestedTargetLanguage = '',
    bool Function()? isInterrupted,
    int? expectedDurationUs,
  }) async {
    // Check 1: recordingId & attemptId positively match final recording identity
    if (timeline == null ||
        timeline.recordingId.isEmpty ||
        timeline.attemptId.isEmpty ||
        timeline.recordingId != recordingId) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'recording_id_mismatch',
      );
    }

    // Check 2: immutable timeline snapshot with recognized version
    if (!timeline.isImmutable || timeline.version != 1) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'invalid_timeline_snapshot',
      );
    }

    // Check 3: SegmentClock contiguously covers [0, finalDurationUs] with no unmapped gaps
    final included = <RecordingSegmentSlice>[];
    var previousIndex = -1;
    for (final segment in timeline.segments) {
      if (segment.segmentIndex <= previousIndex ||
          (segment.included && (segment.durationUs <= 0 || segment.startUs.us < 0))) {
        return const FastModeValidationResult(
          eligible: false, fallbackReason: 'invalid_timeline_snapshot',
        );
      }
      previousIndex = segment.segmentIndex;
      if (segment.included) included.add(segment);
    }
    if (included.isEmpty) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'segment_clock_empty',
      );
    }
    if (included.first.startUs.us > _segmentGapToleranceUs) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'segment_clock_missing_start',
      );
    }
    var lastEndUs = included.first.startUs.us;
    for (final seg in included) {
      if (seg.startUs.us < lastEndUs - _segmentGapToleranceUs) {
        return const FastModeValidationResult(
          eligible: false,
          fallbackReason: 'segment_clock_non_monotonic',
        );
      }
      if (seg.startUs.us - lastEndUs > _segmentGapToleranceUs) {
        return const FastModeValidationResult(
          eligible: false,
          fallbackReason: 'segment_clock_discontinuous_gap',
        );
      }
      lastEndUs = seg.startUs.us + seg.durationUs;
    }
    final declaredDuration = timeline.finalDurationUs;
    if (expectedDurationUs != null && declaredDuration != null &&
        (expectedDurationUs - declaredDuration).abs() > _durationToleranceUs) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'segment_clock_coverage_mismatch',
      );
    }
    final targetDurationUs = expectedDurationUs ?? declaredDuration;
    if (targetDurationUs == null || targetDurationUs <= 0) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'missing_final_duration',
      );
    }
    if ((lastEndUs - targetDurationUs).abs() > _durationToleranceUs) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'segment_clock_coverage_mismatch',
      );
    }

    // Check 4: remux/discontinuity/gap mapping valid
    if (!timeline.hasValidRemuxMapping) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'invalid_remux_mapping',
      );
    }

    final needsTranslation =
        requestedVariants.contains(SubtitleExportVariant.bilingual) ||
        requestedVariants.contains(SubtitleExportVariant.targetOnly);
    final reqTargetNorm = requestedTargetLanguage.trim().toLowerCase();
    final snapTargetNorm = timeline.targetLanguage.trim().toLowerCase();
    if (needsTranslation) {
      if (reqTargetNorm.isEmpty ||
          snapTargetNorm.isEmpty ||
          snapTargetNorm != reqTargetNorm) {
        return const FastModeValidationResult(
          eligible: false,
          fallbackReason: 'timeline_target_language_mismatch',
        );
      }
    }

    // Check 5: captions-v1.jsonl exists with >= 1 explicitly committed cue positively
    // matching recordingId, attemptId, targetLanguage (for translated variants), and bounds (P1-29).
    if (captionLogFile == null || !await captionLogFile.exists()) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'caption_log_missing',
      );
    }
    final cues = <RecordingSubtitleCue>[];
    var lastStartMs = -1;
    try {
      final before = await captionLogFile.stat();
      final rawLines = captionLogFile.openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in rawLines) {
        if (isInterrupted?.call() == true) {
          return const FastModeValidationResult(
            eligible: false, fallbackReason: 'caption_log_interrupted',
          );
        }
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final decoded = jsonDecode(trimmed);
        if (decoded is! Json) {
          return const FastModeValidationResult(
            eligible: false,
            fallbackReason: 'caption_log_corrupted',
          );
        }
        if (decoded['committed'] != true) continue;

        final entryRecId = decoded['recordingId'];
        if (entryRecId is! String ||
            entryRecId.isEmpty ||
            entryRecId != timeline.recordingId) {
          return const FastModeValidationResult(
            eligible: false,
            fallbackReason: 'caption_log_recording_id_mismatch',
          );
        }
        final entryAttemptId = decoded['attemptId'];
        if (entryAttemptId is! String ||
            entryAttemptId.isEmpty ||
            entryAttemptId != timeline.attemptId) {
          return const FastModeValidationResult(
            eligible: false,
            fallbackReason: 'caption_log_attempt_id_mismatch',
          );
        }
        if (needsTranslation) {
          final entryTargetLang = decoded['targetLanguage'];
          if (entryTargetLang is! String ||
              entryTargetLang.trim().isEmpty ||
              entryTargetLang.trim().toLowerCase() != reqTargetNorm) {
            return const FastModeValidationResult(
              eligible: false,
              fallbackReason: 'target_language_mismatch',
            );
          }
        }
        final cue = RecordingSubtitleCue.fromJson(decoded);
        if (cue == null) {
          return const FastModeValidationResult(
            eligible: false,
            fallbackReason: 'caption_log_malformed_committed_cue',
          );
        }
        final startMs = cue.startUs.us ~/ 1000;
        final endMs = cue.endUs.us ~/ 1000;
        if (endMs <= startMs) {
          return const FastModeValidationResult(
            eligible: false,
            fallbackReason: 'caption_cue_duration_below_1ms',
          );
        }
        if (startMs < lastStartMs) {
          return const FastModeValidationResult(
            eligible: false,
            fallbackReason: 'caption_log_non_monotonic_cues',
          );
        }
        if (cue.endUs.us > targetDurationUs + _durationToleranceUs) {
          return const FastModeValidationResult(
            eligible: false,
            fallbackReason: 'caption_cue_out_of_recording_bounds',
          );
        }
        lastStartMs = startMs;
        cues.add(cue);
      }
      final after = await captionLogFile.stat();
      if (after.type != FileSystemEntityType.file || after.size != before.size ||
          after.modified != before.modified) {
        return const FastModeValidationResult(
          eligible: false, fallbackReason: 'caption_log_changed',
        );
      }
    } catch (_) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'caption_log_corrupted',
      );
    }
    if (cues.isEmpty) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'caption_log_no_committed_cues',
      );
    }

    // Check 6: source language and COMPLETE requested variant coverage match.
    final reqLang = requestedSourceLanguage.trim().toLowerCase();
    final snapLang = timeline.sourceLanguage.trim().toLowerCase();
    if (reqLang.isNotEmpty &&
        reqLang != 'auto' &&
        reqLang != snapLang) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'source_language_mismatch',
      );
    }
    if (needsTranslation && cues.any((c) => c.translatedText.isEmpty)) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'incomplete_translated_text_for_variant',
      );
    }
    final needsSource =
        requestedVariants.contains(SubtitleExportVariant.bilingual) ||
        requestedVariants.contains(SubtitleExportVariant.sourceOnly);
    if (needsSource && cues.any((c) => c.sourceText.isEmpty)) {
      return const FastModeValidationResult(
        eligible: false,
        fallbackReason: 'incomplete_source_text_for_variant',
      );
    }

    return FastModeValidationResult(
      eligible: true,
      cues: List.unmodifiable(cues),
    );
  }
}

/// Atomic per-file `.partial -> .srt` writer (R8 / UI Spec §5.2, P0-6, P2-12).
///
/// Guarantees:
/// - Writes into a unique `.partial` temp file in the **same directory**;
/// - Validates UTF-8 encoding, serialized millisecond bounds (`endMs >= startMs + 1`),
///   monotonic non-decreasing millisecond start times, and cue count;
/// - Performs final `isPermitted()` check and same-directory `renameSync()` inside
///   ONE zero-yield synchronous critical section (P0-6);
/// - Cleans up `.partial` on any error or preemption and NEVER modifies source media.
final class RecordingSrtWriter {
  RecordingSrtWriter({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  String _nonce() => List.generate(
    8,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  /// Computes canonical output path for [variant] in [directory].
  static String outputPathFor({
    required Directory directory,
    required String baseName,
    required SubtitleExportVariant variant,
    String targetLanguage = 'zh-CN',
  }) {
    final safeBase = baseName.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
    final safeLang = targetLanguage.trim().replaceAll(
      RegExp(r'[^A-Za-z0-9_-]'),
      '',
    );
    final suffix = switch (variant) {
      SubtitleExportVariant.bilingual => 'bilingual.srt',
      SubtitleExportVariant.targetOnly =>
        '${safeLang.isEmpty ? 'target' : safeLang}.srt',
      SubtitleExportVariant.sourceOnly => 'original.srt',
    };
    final dirPath = directory.path.endsWith(Platform.pathSeparator)
        ? directory.path
        : '${directory.path}${Platform.pathSeparator}';
    return '$dirPath$safeBase.$suffix';
  }

  /// Formats integer milliseconds into standard SRT timestamp `HH:MM:SS,mmm`.
  static String formatSrtTimestampMs(int totalMs) {
    final safeMs = totalMs < 0 ? 0 : totalMs;
    final ms = safeMs % 1000;
    final totalSec = safeMs ~/ 1000;
    final sec = totalSec % 60;
    final totalMin = totalSec ~/ 60;
    final min = totalMin % 60;
    final hours = totalMin ~/ 60;
    return '${hours.toString().padLeft(2, '0')}:'
        '${min.toString().padLeft(2, '0')}:'
        '${sec.toString().padLeft(2, '0')},'
        '${ms.toString().padLeft(3, '0')}';
  }

  /// Formats integer microseconds into standard SRT timestamp `HH:MM:SS,mmm`.
  static String formatSrtTimestamp(RecordTimeUs timeUs) =>
      formatSrtTimestampMs(timeUs.us < 0 ? 0 : timeUs.us ~/ 1000);

  /// Formats and validates SRT body for [variant]. Enforces serialized millisecond
  /// bounds (`endMs >= startMs + 1`) and monotonic millisecond order (P2-12).
  static ({String content, int writtenCues}) formatAndValidate({
    required List<RecordingSubtitleCue> cues,
    required SubtitleExportVariant variant,
    bool targetOnTop = true,
  }) {
    if (cues.isEmpty) {
      throw const FormatException('没有可写入的字幕条目');
    }
    final buffer = StringBuffer();
    var lastStartMs = -1;
    var index = 0;

    for (final cue in cues) {
      if (cue.startUs.us < 0 || cue.endUs.us <= cue.startUs.us) {
        throw const FormatException('字幕时间范围无效');
      }
      final startMs = cue.startUs.us ~/ 1000;
      final endMs = cue.endUs.us ~/ 1000;
      if (endMs <= startMs) {
        throw const FormatException('字幕序列化毫秒时长不足 1ms');
      }
      if (startMs < lastStartMs) {
        throw const FormatException('字幕时间戳未按单调递增排列');
      }

      final cleanSource = _cleanCueText(cue.sourceText);
      final cleanTarget = _cleanCueText(cue.translatedText);

      final String body;
      switch (variant) {
        case SubtitleExportVariant.bilingual:
          if (cleanTarget.isNotEmpty && cleanSource.isNotEmpty) {
            body = targetOnTop
                ? '$cleanTarget\n$cleanSource'
                : '$cleanSource\n$cleanTarget';
          } else {
            body = cleanTarget.isNotEmpty ? cleanTarget : cleanSource;
          }
        case SubtitleExportVariant.targetOnly:
          body = cleanTarget;
        case SubtitleExportVariant.sourceOnly:
          body = cleanSource;
      }

      if (body.isEmpty) continue;
      lastStartMs = startMs;
      index++;
      buffer
        ..writeln(index)
        ..writeln(
          '${formatSrtTimestampMs(startMs)} --> ${formatSrtTimestampMs(endMs)}',
        )
        ..writeln(body)
        ..writeln();
    }

    if (index == 0) {
      throw FormatException('所选格式 ${variant.name} 无有效字幕内容');
    }
    return (content: buffer.toString(), writtenCues: index);
  }

  static String _cleanCueText(String input) => input
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'\n{2,}'), '\n')
      .trim();

  /// Atomically writes one SRT variant via `<target>.<nonce>.partial -> <target>`.
  ///
  /// Performs the final synchronous [isPermitted] check and `renameSync(targetPath)`
  /// with ZERO intervening `await` so same-isolate recording preemption can NEVER
  /// race the actual filesystem commit (P0-6).
  Future<({RecordingSubtitleFileResult result, bool preemptedBeforeCommit})>
  writeAtomicGuarded({
    bool reuseMatchingOutput = false,
    required Directory directory,
    required String baseName,
    required SubtitleExportVariant variant,
    required List<RecordingSubtitleCue> cues,
    String targetLanguage = 'zh-CN',
    bool targetOnTop = true,
    bool Function()? isPermitted,
    Future<void> Function(File partialFile)? beforeCommitHook,
  }) async {
    final targetPath = outputPathFor(
      directory: directory,
      baseName: baseName,
      variant: variant,
      targetLanguage: targetLanguage,
    );
    final partialPath = '$targetPath.${_nonce()}.partial';
    final partialFile = File(partialPath);

    void cleanupPartialSync() {
      try {
        if (partialFile.existsSync()) {
          partialFile.deleteSync();
        }
      } catch (_) {}
    }

    try {
      if (isPermitted != null && !isPermitted()) {
        return (
          result: RecordingSubtitleFileResult(
            variant: variant,
            outputPath: targetPath,
            partialPath: partialPath,
            cueCount: 0,
            succeeded: false,
            errorMessage: 'recording_preempted_before_write',
          ),
          preemptedBeforeCommit: true,
        );
      }

      final formatted = formatAndValidate(
        cues: cues,
        variant: variant,
        targetOnTop: targetOnTop,
      );
      final encoded = utf8.encode(formatted.content);
      if (utf8.decode(encoded) != formatted.content) {
        throw const FormatException('UTF-8 编码校验失败');
      }

      if (reuseMatchingOutput) {
        final target = File(targetPath);
        if (await FileSystemEntity.type(targetPath, followLinks: false) == FileSystemEntityType.file &&
            await target.length() == encoded.length &&
            await target.readAsString() == formatted.content &&
            (isPermitted == null || isPermitted())) {
          return (
            result: RecordingSubtitleFileResult(
              variant: variant, outputPath: targetPath,
              cueCount: formatted.writtenCues, succeeded: true,
            ),
            preemptedBeforeCommit: false,
          );
        }
      }
      await directory.create(recursive: true);
      final raf = await partialFile.open(mode: FileMode.writeOnly);
      try {
        await raf.writeFrom(encoded);
        await raf.flush();
      } finally {
        await raf.close();
      }

      if (await partialFile.length() != encoded.length) {
        throw const FileSystemException('临时字幕文件大小校验不一致');
      }

      if (beforeCommitHook != null) {
        await beforeCommitHook(partialFile);
      }

      // === Zero-yield synchronous commit boundary (P0-6) ===
      if (isPermitted != null && !isPermitted()) {
        cleanupPartialSync();
        return (
          result: RecordingSubtitleFileResult(
            variant: variant,
            outputPath: targetPath,
            partialPath: partialPath,
            cueCount: 0,
            succeeded: false,
            errorMessage: 'recording_preempted_before_commit',
          ),
          preemptedBeforeCommit: true,
        );
      }
      partialFile.renameSync(targetPath);

      return (
        result: RecordingSubtitleFileResult(
          variant: variant,
          outputPath: targetPath,
          partialPath: partialPath,
          cueCount: formatted.writtenCues,
          succeeded: true,
        ),
        preemptedBeforeCommit: false,
      );
    } catch (error) {
      cleanupPartialSync();
      return (
        result: RecordingSubtitleFileResult(
          variant: variant,
          outputPath: targetPath,
          partialPath: partialPath,
          cueCount: 0,
          succeeded: false,
          errorMessage: error.toString(),
        ),
        preemptedBeforeCommit: false,
      );
    }
  }

  /// Backward-compatible wrapper returning [RecordingSubtitleFileResult].
  Future<RecordingSubtitleFileResult> writeAtomic({
    required Directory directory,
    required String baseName,
    required SubtitleExportVariant variant,
    required List<RecordingSubtitleCue> cues,
    String targetLanguage = 'zh-CN',
    bool targetOnTop = true,
    bool Function()? isPermitted,
    Future<void> Function(File partialFile)? beforeCommitHook,
  }) async {
    final outcome = await writeAtomicGuarded(
      directory: directory,
      baseName: baseName,
      variant: variant,
      cues: cues,
      targetLanguage: targetLanguage,
      targetOnTop: targetOnTop,
      isPermitted: isPermitted,
      beforeCommitHook: beforeCommitHook,
    );
    return outcome.result;
  }
}

/// Callback invoked by [RecordingSubtitleExporter] when fast mode is ineligible and
/// audio-track post-processing must run segment-by-segment.
///
/// The callback MUST pass the current completed cue snapshot via [completedCues]
/// (or inside `checkpoint.completedCues`) whenever calling [onCheckpoint] so
/// resumption never loses earlier subtitle content (P1-27).
typedef RecordingAudioPostProcessor =
    Future<List<RecordingSubtitleCue>> Function({
      required File mediaFile,
      required RecordingSubtitleCheckpoint? resumeFrom,
      required bool Function() isInterrupted,
      required void Function(void Function() cancelSession) registerCancel,
      required Future<void> Function(
        RecordingSubtitleCheckpoint checkpoint,
        double progress, {
        List<RecordingSubtitleCue> completedCues,
      })
      onCheckpoint,
    });

/// Decoupled recording post-processing bilingual `.srt` exporter (R8, P0-6, P1-27..30).
final class RecordingSubtitleExporter {
  RecordingSubtitleExporter({
    RecordingSrtWriter? writer,
    RecordingSubtitleFastModeValidator? fastModeValidator,
    this.resourceGate,
  }) : _writer = writer ?? RecordingSrtWriter(),
       _validator =
           fastModeValidator ?? const RecordingSubtitleFastModeValidator();

  final RecordingSrtWriter _writer;
  final RecordingSubtitleFastModeValidator _validator;
  final SubtitleResourceGate? resourceGate;

  /// Process-wide per-target serialization lock preventing concurrent exports
  /// targeting the same `(directory, baseName)` from corrupting checkpoints or
  /// `.srt` outputs (P1-30).
  static final Map<String, Future<void>> _targetLocks =
      <String, Future<void>>{};

  static String _canonicalTargetKey(Directory directory, String baseName) {
    final safeBase = baseName.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
    return '${directory.absolute.path}|$safeBase';
  }

  static Future<T> _withTargetLock<T>(
    String key,
    Future<T> Function() action,
  ) async {
    final previous = _targetLocks[key] ?? Future<void>.value();
    final completer = Completer<void>();
    final chained = previous.whenComplete(() => completer.future);
    _targetLocks[key] = chained;
    try {
      await previous;
      return await action();
    } finally {
      completer.complete();
      if (identical(_targetLocks[key], chained)) {
        _targetLocks.remove(key);
      }
    }
  }

  static File checkpointFileFor(Directory directory, String baseName) {
    final safeBase = baseName.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
    final dirPath = directory.path.endsWith(Platform.pathSeparator)
        ? directory.path
        : '${directory.path}${Platform.pathSeparator}';
    return File('$dirPath$safeBase.sub-checkpoint.json');
  }

  /// Loads the validated checkpoint envelope if present and completely consistent.
  Future<RecordingSubtitleCheckpointEnvelope?> loadCheckpointEnvelope(
    Directory directory,
    String baseName,
  ) async {
    final file = checkpointFileFor(directory, baseName);
    if (!await file.exists()) return null;
    try {
      return RecordingSubtitleCheckpointEnvelope.fromJson(
        jsonDecode(await file.readAsString()),
      );
    } catch (_) {
      return null;
    }
  }

  /// Convenience loader returning the inner [RecordingSubtitleCheckpoint] if valid.
  Future<RecordingSubtitleCheckpoint?> loadCheckpoint(
    Directory directory,
    String baseName,
  ) async => (await loadCheckpointEnvelope(directory, baseName))?.checkpoint;

  /// Atomically persists a validated checkpoint envelope including completed cues.
  /// Propagates I/O failures so committed progress NEVER advances without durable storage (P1-49).
  /// When [isPermitted] is supplied, rechecks permission synchronously inside a zero-yield
  /// critical section immediately before `renameSync`; on denial, removes `.partial`
  /// synchronously and returns `false` without publishing the checkpoint (P0-1).
  Future<bool> saveCheckpointEnvelope(
    Directory directory,
    String baseName,
    RecordingSubtitleCheckpointEnvelope envelope, {
    bool Function()? isPermitted,
    Future<void> Function(File partialFile)? beforeCommitHook,
  }) async {
    if (envelope.checkpoint.completedCueCount !=
        envelope.completedCues.length) {
      throw StateError(
        'Refusing to save inconsistent checkpoint: '
        'completedCueCount=${envelope.checkpoint.completedCueCount}, '
        'completedCues=${envelope.completedCues.length}',
      );
    }
    if (isPermitted != null && !isPermitted()) {
      return false;
    }
    final target = checkpointFileFor(directory, baseName);
    final partial = File('${target.path}.${_writer._nonce()}.partial');
    try {
      await directory.create(recursive: true);
      if (isPermitted != null && !isPermitted()) {
        return false;
      }
      final bytes = utf8.encode(jsonEncode(envelope.toJson()));
      final raf = await partial.open(mode: FileMode.writeOnly);
      try {
        await raf.writeFrom(bytes);
        await raf.flush();
      } finally {
        await raf.close();
      }
      if (await partial.length() != bytes.length) {
        throw const FileSystemException('检查点临时文件大小校验不一致');
      }
      if (beforeCommitHook != null) {
        await beforeCommitHook(partial);
      }
      // === Zero-yield synchronous critical section: permit check + atomic rename (P0-1) ===
      if (isPermitted != null && !isPermitted()) {
        try {
          if (partial.existsSync()) partial.deleteSync();
        } catch (_) {}
        return false;
      }
      partial.renameSync(target.path);
      return true;
    } catch (_) {
      try {
        if (partial.existsSync()) partial.deleteSync();
      } catch (_) {}
      rethrow;
    }
  }

  /// Synchronously removes the checkpoint file ONLY if it belongs to [ownerJobId]
  /// (or has no owner), eliminating async yield races and cross-attempt deletion (P0-6, P1-30).
  void _clearCheckpointIfOwnedSync(
    Directory directory,
    String baseName,
    String ownerJobId,
  ) {
    final file = checkpointFileFor(directory, baseName);
    try {
      if (!file.existsSync()) return;
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is Json && (raw['ownerJobId'] ?? '') == ownerJobId) file.deleteSync();
    } catch (_) {
      // An unreadable or concurrently replaced checkpoint is not ours to remove.
    }
  }

  Future<void> clearCheckpoint(Directory directory, String baseName) async {
    final file = checkpointFileFor(directory, baseName);
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Runs a decoupled, per-target serialized subtitle export job for [recordingId].
  Future<RecordingSubtitleJobState> export({
    bool Function()? isCancelled,
    bool preferFastLogReuse = false,
    bool logOnly = false,
    required String jobId,
    required String recordingId,
    required Directory directory,
    required String baseName,
    required File mediaFile,
    required Set<SubtitleExportVariant> variants,
    required RecordingAudioPostProcessor postProcessor,
    String sourceLanguage = 'auto',
    String targetLanguage = 'zh-CN',
    String engineId = 'default',
    bool targetOnTop = true,
    RecordingTimelineSnapshot? timelineSnapshot,
    File? captionLogFile,
    int? expectedDurationUs,
    void Function(RecordingSubtitleJobState state)? onState,
    void Function(List<RecordingSubtitleCue> resumedCues)? onResumedCuesLoaded,
    Future<void> Function(
      RecordingSubtitleCheckpoint checkpoint,
      List<RecordingSubtitleCue> completedCues,
      double progress,
    )?
    onCheckpointWithCues,
    Future<void> Function(File partialFile, SubtitleExportVariant variant)?
    beforeCommitHook,
    Future<void> Function(File partialFile)? beforeCheckpointCommitHook,
  }) => _withTargetLock(
    _canonicalTargetKey(directory, baseName),
    () => _exportSerialized(
      isCancelled: isCancelled,
      preferFastLogReuse: preferFastLogReuse || logOnly,
      logOnly: logOnly,
      jobId: jobId,
      recordingId: recordingId,
      directory: directory,
      baseName: baseName,
      mediaFile: mediaFile,
      variants: variants,
      postProcessor: postProcessor,
      sourceLanguage: sourceLanguage,
      targetLanguage: targetLanguage,
      engineId: engineId,
      targetOnTop: targetOnTop,
      timelineSnapshot: timelineSnapshot,
      captionLogFile: captionLogFile,
      expectedDurationUs: expectedDurationUs,
      onState: onState,
      onResumedCuesLoaded: onResumedCuesLoaded,
      onCheckpointWithCues: onCheckpointWithCues,
      beforeCommitHook: beforeCommitHook,
      beforeCheckpointCommitHook: beforeCheckpointCommitHook,
    ),
  );

  Future<RecordingSubtitleJobState> _exportSerialized({
    required bool Function()? isCancelled,
    required bool preferFastLogReuse,
    required bool logOnly,
    required String jobId,
    required String recordingId,
    required Directory directory,
    required String baseName,
    required File mediaFile,
    required Set<SubtitleExportVariant> variants,
    required RecordingAudioPostProcessor postProcessor,
    required String sourceLanguage,
    required String targetLanguage,
    required String engineId,
    required bool targetOnTop,
    RecordingTimelineSnapshot? timelineSnapshot,
    File? captionLogFile,
    int? expectedDurationUs,
    void Function(RecordingSubtitleJobState state)? onState,
    void Function(List<RecordingSubtitleCue> resumedCues)? onResumedCuesLoaded,
    Future<void> Function(
      RecordingSubtitleCheckpoint checkpoint,
      List<RecordingSubtitleCue> completedCues,
      double progress,
    )?
    onCheckpointWithCues,
    Future<void> Function(File partialFile, SubtitleExportVariant variant)?
    beforeCommitHook,
    Future<void> Function(File partialFile)? beforeCheckpointCommitHook,
  }) async {
    var state = RecordingSubtitleJobState(
      jobId: jobId,
      recordingId: recordingId,
      phase: RecordingSubtitlePhase.queued,
      totalUs: RecordTimeUs(expectedDurationUs ?? 0),
    );
    void emit(RecordingSubtitleJobState next) {
      state = next;
      onState?.call(next);
    }

    if (isCancelled?.call() == true) {
      return state.copyWith(phase: RecordingSubtitlePhase.cancelled);
    }
    if (variants.isEmpty) {
      final failed = state.copyWith(
        phase: RecordingSubtitlePhase.failed,
        errorMessage: '未选择任何字幕输出格式',
      );
      emit(failed);
      return failed;
    }

    final effectiveEngineId = engineId.trim();
    if (effectiveEngineId.isEmpty) {
      final failed = state.copyWith(
        phase: RecordingSubtitlePhase.failed,
        errorMessage: '缺少有效的翻译引擎标识',
      );
      emit(failed);
      return failed;
    }

    if (!await mediaFile.exists()) {
      final failed = state.copyWith(
        phase: RecordingSubtitlePhase.failed,
        errorMessage: '源录播文件不存在或已移动',
      );
      emit(failed);
      return failed;
    }

    final mediaStat = await mediaFile.stat();
    final measuredUs = await recordingMovieDurationUs(mediaFile, cancelled: isCancelled);
    final durationUs = measuredUs ?? expectedDurationUs;
    if (durationUs != null && durationUs > 0) {
      state = state.copyWith(totalUs: RecordTimeUs(durationUs));
    }
    final mediaSizeBytes = mediaStat.size;
    final mediaModifiedMs = mediaStat.modified.millisecondsSinceEpoch;
    final mediaRevision = '$mediaSizeBytes:$mediaModifiedMs';
    final sortedVariantNames = variants.map((v) => v.name).toList()..sort();
    final configFingerprint =
        RecordingSubtitleCheckpointEnvelope.computeConfigFingerprint(
          sourceLanguage: sourceLanguage,
          targetLanguage: targetLanguage,
          engineId: effectiveEngineId,
          sortedVariants: sortedVariantNames,
          targetOnTop: targetOnTop,
        );

    var preempted = false;
    var preemptReason = '';
    void Function()? cancelActiveSession;
    SubtitleResourcePermit? permit;

    var mediaChanged = false;
    bool isInterrupted() => preempted || mediaChanged ||
        (isCancelled?.call() ?? false) || (permit != null && !permit.isActive);

    bool canCommit() {
      if (isInterrupted()) return false;
      final current = mediaFile.statSync();
      mediaChanged = current.type != FileSystemEntityType.file ||
          current.size != mediaSizeBytes || current.modified != mediaStat.modified;
      return !mediaChanged;
    }

    if (isInterrupted()) return state.copyWith(phase: RecordingSubtitlePhase.cancelled);
    if (mediaStat.type != FileSystemEntityType.file || mediaSizeBytes <= 0) {
      final failed = state.copyWith(
        phase: RecordingSubtitlePhase.failed, errorMessage: '录播成片为空或不可用',
      );
      emit(failed);
      return failed;
    }

    if (resourceGate != null) {
      permit = resourceGate!.acquirePostProcess(
        jobId: jobId,
        onPreempt: (reason) {
          preempted = true;
          preemptReason = reason;
          try {
            cancelActiveSession?.call();
          } catch (_) {}
        },
      );
      if (permit == null) {
        final queued = state.copyWith(
          phase: RecordingSubtitlePhase.queued,
          errorMessage: '正在录制，已排队等待录制空闲',
        );
        emit(queued);
        return queued;
      }
    }

    RecordingSubtitleCheckpoint? latestCheckpoint;
    var persistedCompletedCues = <RecordingSubtitleCue>[];

    List<RecordingSubtitleCue> resolveCheckpointCues(
      RecordingSubtitleCheckpoint cp,
      List<RecordingSubtitleCue> explicitCues,
    ) {
      if (explicitCues.isNotEmpty) {
        return List<RecordingSubtitleCue>.of(explicitCues);
      }
      if (cp.completedCues.isNotEmpty) {
        final parsed = <RecordingSubtitleCue>[];
        for (final rawCue in cp.completedCues) {
          final cue = RecordingSubtitleCue.fromJson(rawCue);
          if (cue == null) {
            throw const FormatException('检查点包含无效字幕条目');
          }
          parsed.add(cue);
        }
        return parsed;
      }
      if (cp.completedCueCount == 0) {
        return const [];
      }
      if (persistedCompletedCues.length == cp.completedCueCount) {
        return List<RecordingSubtitleCue>.of(persistedCompletedCues);
      }
      throw StateError(
        '检查点进度 (completedCueCount=${cp.completedCueCount}) 必须携带完整的已完成字幕快照 (P1-27)',
      );
    }

    Future<void> persistCheckpoint(
      RecordingSubtitleCheckpoint cp,
      double progress, {
      List<RecordingSubtitleCue> completedCues = const [],
      bool readyForExport = false,
    }) async {
      if (isInterrupted()) return;
      final resolvedCues = resolveCheckpointCues(cp, completedCues);
      if (durationUs != null && durationUs > 0 && cp.completedUpToUs.us > durationUs + 2000000) {
        throw const FormatException('字幕时间超出了录播成片的时长，已停止导出');
      }
      if (cp.completedCueCount > 0 &&
          resolvedCues.length != cp.completedCueCount) {
        throw StateError(
          '检查点字幕条数与快照不一致: count=${cp.completedCueCount}, cues=${resolvedCues.length}',
        );
      }
      final boundCheckpoint = RecordingSubtitleCheckpoint(
        recordingId: recordingId,
        completedUpToUs: cp.completedUpToUs,
        completedCueCount: resolvedCues.length,
        lastSegmentIndex: cp.lastSegmentIndex,
        engineId: effectiveEngineId,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        mediaRevision: mediaRevision,
        configFingerprint: configFingerprint,
        completedCues: List<Json>.unmodifiable([
          for (final cue in resolvedCues) cue.toJson(),
        ]),
        savedAtMs: cp.savedAtMs > 0
            ? cp.savedAtMs
            : DateTime.now().millisecondsSinceEpoch,
      );
      final envelope = RecordingSubtitleCheckpointEnvelope(
        checkpoint: boundCheckpoint,
        mediaSizeBytes: mediaSizeBytes,
        mediaModifiedMs: mediaModifiedMs,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        variants: sortedVariantNames,
        ownerJobId: jobId,
        readyForExport: readyForExport,
        usedFastMode: state.usedFastMode,
        completedCues: List.unmodifiable(resolvedCues),
      );
      // Guard atomic renameSync against preemption; never publish running progress if interrupted (P0-1 / P1-49).
      final committed = await saveCheckpointEnvelope(
        directory,
        baseName,
        envelope,
        isPermitted: canCommit,
        beforeCommitHook: beforeCheckpointCommitHook,
      );
      if (!committed || isInterrupted()) {
        return;
      }
      latestCheckpoint = boundCheckpoint;
      persistedCompletedCues = List<RecordingSubtitleCue>.of(resolvedCues);
      if (!readyForExport && onCheckpointWithCues != null) {
        await onCheckpointWithCues(
          boundCheckpoint,
          List.unmodifiable(resolvedCues),
          progress,
        );
      }
      if (isInterrupted()) return;
      emit(
        state.copyWith(
          phase: RecordingSubtitlePhase.running,
          progress: durationUs != null && durationUs > 0
              ? (boundCheckpoint.completedUpToUs.us / durationUs).clamp(0.0, 0.99)
              : progress.clamp(0.0, 0.9),
          processedUs: boundCheckpoint.completedUpToUs,
          checkpoint: boundCheckpoint,
        ),
      );
    }

    RecordingSubtitleJobState interruptedState({
      List<RecordingSubtitleFileResult> committedResults = const [],
    }) {
      final cancelled = isCancelled?.call() ?? false;
      final yielded = state.copyWith(
        phase: cancelled ? RecordingSubtitlePhase.cancelled
            : mediaChanged ? RecordingSubtitlePhase.failed : RecordingSubtitlePhase.preempted,
        checkpoint: latestCheckpoint,
        fileResults: List.unmodifiable(committedResults),
        errorMessage: cancelled ? '任务已取消'
            : mediaChanged ? '录播文件已更换或移除，请重新选择成片'
            : preemptReason.isEmpty ? '录制优先，已让渡资源' : preemptReason,
      );
      emit(yielded);
      return yielded;
    }

    void registerCancelGuarded(void Function() cancelSession) {
      cancelActiveSession = cancelSession;
      if (isInterrupted()) {
        try {
          cancelSession();
        } catch (_) {}
      }
    }

    try {
      final existingEnvelope = await loadCheckpointEnvelope(
        directory,
        baseName,
      );
      if (isInterrupted()) return interruptedState();

      var ready = false;
      var checkpointOwner = jobId;
      if (existingEnvelope != null &&
          (!logOnly || existingEnvelope.usedFastMode) &&
          existingEnvelope.matches(
            recordingId: recordingId,
            mediaSizeBytes: mediaSizeBytes,
            mediaModifiedMs: mediaModifiedMs,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            engineId: effectiveEngineId,
            variants: variants,
            targetOnTop: targetOnTop,
            expectedDurationUs: durationUs,
          )) {
        latestCheckpoint = existingEnvelope.checkpoint;
        ready = existingEnvelope.readyForExport;
        if (ready) checkpointOwner = existingEnvelope.ownerJobId;
        persistedCompletedCues = List<RecordingSubtitleCue>.of(
          existingEnvelope.completedCues,
        );
        onResumedCuesLoaded?.call(List.unmodifiable(persistedCompletedCues));
      }

      emit(
        state.copyWith(
          phase: latestCheckpoint != null
              ? RecordingSubtitlePhase.resuming
              : RecordingSubtitlePhase.running,
          checkpoint: latestCheckpoint,
          processedUs: latestCheckpoint?.completedUpToUs,
          usedFastMode: ready && existingEnvelope!.usedFastMode,
        ),
      );

      List<RecordingSubtitleCue> cues;
      if (isInterrupted()) return interruptedState();
      if (ready) {
        cues = persistedCompletedCues;
      } else if (preferFastLogReuse || timelineSnapshot != null || captionLogFile != null) {
        final fast = await _validator.validate(
          recordingId: recordingId,
          timeline: timelineSnapshot,
          captionLogFile: captionLogFile,
          requestedSourceLanguage: sourceLanguage,
          isInterrupted: isInterrupted,
          requestedTargetLanguage: targetLanguage,
          requestedVariants: variants,
          expectedDurationUs: durationUs,
        );
        if (isInterrupted()) return interruptedState();

        if (fast.eligible) {
          emit(
            state.copyWith(
              phase: RecordingSubtitlePhase.running,
              usedFastMode: true,
              progress: 0.7,
            ),
          );
          cues = fast.cues;
        } else if (logOnly) {
          final failed = state.copyWith(
            phase: RecordingSubtitlePhase.failed,
            fastModeFallbackReason: 'local_log_only',
            errorMessage: '原文日志缺失或与成片不匹配。未启动语音识别，可重新配置字幕任务。',
          );
          emit(failed);
          return failed;
        } else {
          emit(
            state.copyWith(
              phase: RecordingSubtitlePhase.running,
              usedFastMode: false,
              fastModeFallbackReason: fast.fallbackReason,
            ),
          );
          if (isInterrupted()) return interruptedState();
          final produced = await postProcessor(
            mediaFile: mediaFile,
            resumeFrom: latestCheckpoint,
            isInterrupted: isInterrupted,
            registerCancel: registerCancelGuarded,
            onCheckpoint: persistCheckpoint,
          );
          cues = _mergeResumedAndProducedCues(persistedCompletedCues, produced);
        }
      } else {
        if (isInterrupted()) return interruptedState();
        final produced = await postProcessor(
          mediaFile: mediaFile,
          resumeFrom: latestCheckpoint,
          isInterrupted: isInterrupted,
          registerCancel: registerCancelGuarded,
          onCheckpoint: persistCheckpoint,
        );
        cues = _mergeResumedAndProducedCues(persistedCompletedCues, produced);
      }

      if (isInterrupted()) {
        return interruptedState();
      }

      // Commit the final cue set before any output file. A partial export or
      // interruption here is a file retry, not another paid transcription.
      if (!ready && cues.isNotEmpty) {
        var end = 0;
        for (final cue in cues) {
          if (cue.endUs.us > end) end = cue.endUs.us;
        }
        await persistCheckpoint(
          RecordingSubtitleCheckpoint(
            recordingId: recordingId,
            completedUpToUs: RecordTimeUs(end),
            completedCueCount: cues.length,
            lastSegmentIndex: latestCheckpoint?.lastSegmentIndex ?? 0,
          ),
          0.9,
          completedCues: cues,
          readyForExport: true,
        );
        if (isInterrupted()) return interruptedState();
      }

      // Per-file independent atomic .partial -> .srt commit with zero-yield renameSync (P0-6).
      final orderedVariants = variants.toList(growable: false);
      final results = <RecordingSubtitleFileResult>[];
      for (final variant in orderedVariants) {
        if (isInterrupted()) {
          return interruptedState(committedResults: results);
        }
        final outcome = await _writer.writeAtomicGuarded(
          reuseMatchingOutput: ready,
          directory: directory,
          baseName: baseName,
          variant: variant,
          cues: cues,
          targetLanguage: targetLanguage,
          targetOnTop: targetOnTop,
          isPermitted: canCommit,
          beforeCommitHook: beforeCommitHook == null
              ? null
              : (partial) => beforeCommitHook(partial, variant),
        );
        if (outcome.preemptedBeforeCommit) {
          return interruptedState(committedResults: results);
        }
        results.add(outcome.result);
      }

      // === Zero-yield terminal boundary: recheck permit, clean owned checkpoint sync, emit terminal state (P0-6, P1-30) ===
      if (isInterrupted()) {
        return interruptedState(committedResults: results);
      }

      final succeededCount = results.where((r) => r.succeeded).length;
      if (succeededCount == results.length) {
        if (!canCommit()) return interruptedState(committedResults: results);
        _clearCheckpointIfOwnedSync(directory, baseName, checkpointOwner);
        if (isInterrupted()) {
          return interruptedState(committedResults: results);
        }
        final done = state.copyWith(
          phase: RecordingSubtitlePhase.completed,
          progress: 1.0,
          fileResults: List.unmodifiable(results),
        );
        emit(done);
        return done;
      } else if (succeededCount > 0) {
        final partialDone = state.copyWith(
          phase: RecordingSubtitlePhase.partialCompleted,
          progress: succeededCount / results.length,
          fileResults: List.unmodifiable(results),
          errorMessage: '部分字幕文件生成失败，已完成项已保留',
        );
        emit(partialDone);
        return partialDone;
      } else {
        final failed = state.copyWith(
          phase: RecordingSubtitlePhase.failed,
          fileResults: List.unmodifiable(results),
          errorMessage: results.first.errorMessage,
        );
        emit(failed);
        return failed;
      }
    } catch (error) {
      if (isInterrupted()) {
        return interruptedState();
      }
      final failed = state.copyWith(
        phase: RecordingSubtitlePhase.failed,
        checkpoint: latestCheckpoint,
        errorMessage: error.toString(),
      );
      emit(failed);
      return failed;
    } finally {
      permit?.release();
    }
  }

  /// Merges persisted checkpoint cues with newly produced cues without duplicating
  /// overlapping time ranges.
  static List<RecordingSubtitleCue> _mergeResumedAndProducedCues(
    List<RecordingSubtitleCue> resumed,
    List<RecordingSubtitleCue> produced,
  ) {
    if (resumed.isEmpty) return produced;
    if (produced.isEmpty) return resumed;
    final seen = <String>{};
    final merged = <RecordingSubtitleCue>[];
    for (final cue in [...resumed, ...produced]) {
      final key = '${cue.startUs.us}:${cue.endUs.us}:${cue.sourceText}';
      if (seen.add(key)) merged.add(cue);
    }
    merged.sort((a, b) => a.startUs.us.compareTo(b.startUs.us));
    return merged;
  }
}
