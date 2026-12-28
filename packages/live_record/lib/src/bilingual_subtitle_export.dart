import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:live_record/src/bilingual_subtitle_checkpoint.dart';
import 'package:live_translate/live_translate.dart';

export 'bilingual_subtitle_checkpoint.dart';

/// Atomic per-file `.partial -> .srt` writer with zero-yield synchronous commit guard.
///
/// Never alters source recordings or existing FFmpeg capture/merge pipelines.
final class RecordingSrtWriter {
  /// Creates an atomic SRT writer.
  new({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  String _nonce() => List.generate(8, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  /// Computes canonical output path for [variant] in [directory].
  static String outputPathFor({
    required Directory directory,
    required String baseName,
    required SubtitleExportVariant variant,
    String targetLanguage = 'zh-CN',
  }) {
    final safeBase = baseName.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
    final safeLang = targetLanguage.trim().replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
    final suffix = switch (variant) {
      SubtitleExportVariant.bilingual => 'bilingual.srt',
      SubtitleExportVariant.targetOnly => '${safeLang.isEmpty ? 'target' : safeLang}.srt',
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

  /// Formats [RecordTimeUs] into standard SRT timestamp `HH:MM:SS,mmm`.
  static String formatSrtTimestamp(RecordTimeUs timeUs) => formatSrtTimestampMs(timeUs.us < 0 ? 0 : timeUs.us ~/ 1000);

  /// Normalizes live stream PTS-based subtitle cues onto the recording's own
  /// `00:00:00` timeline so exported `.srt` files align with the saved MP4
  /// instead of retaining multi-hour upstream broadcast PTS offsets.
  static List<RecordingSubtitleCue> normalizeCuesToRecordingStart(
    List<RecordingSubtitleCue> cues, {
    int? recordingDurationUs,
    int minCueDurationUs = 500000,
  }) {
    if (cues.isEmpty) return const [];
    final sorted = List<RecordingSubtitleCue>.of(cues)..sort((a, b) => a.startUs.us.compareTo(b.startUs.us));
    final durUs = recordingDurationUs != null && recordingDurationUs > 0 ? recordingDurationUs : null;

    var scoped = sorted;
    if (durUs != null) {
      final lastEndUs = sorted.fold<int>(
        0,
        (best, cue) => max(best, max(cue.startUs.us + minCueDurationUs, cue.endUs.us)),
      );
      final firstStartUs = sorted.first.startUs.us;
      if (lastEndUs - firstStartUs > durUs + 15000000) {
        final windowStartUs = lastEndUs - durUs - 2000000;
        final tail = [
          for (final cue in sorted)
            if (cue.endUs.us >= windowStartUs) cue,
        ];
        if (tail.isNotEmpty) scoped = tail;
      }
    }

    final firstStartUs = scoped.first.startUs.us;
    final lastEndUs = scoped.fold<int>(
      0,
      (best, cue) => max(best, max(cue.startUs.us + minCueDurationUs, cue.endUs.us)),
    );
    final needsShift = firstStartUs >= 30000000 || (durUs != null && lastEndUs > durUs + 30000000);
    final baseUs = needsShift ? firstStartUs : 0;

    final out = <RecordingSubtitleCue>[];
    var prevStartUs = 0;
    for (final cue in scoped) {
      final rawStart = max(0, cue.startUs.us - baseUs);
      final startUs = out.isEmpty ? rawStart : max(prevStartUs, rawStart);
      final rawDuration = cue.endUs.us - cue.startUs.us;
      final durationUs = rawDuration >= minCueDurationUs ? rawDuration : max(minCueDurationUs, 2000000);
      final endUs = startUs + durationUs;
      prevStartUs = startUs;
      out.add(
        RecordingSubtitleCue(
          startUs: RecordTimeUs(startUs),
          endUs: RecordTimeUs(endUs),
          sourceText: cue.sourceText,
          translatedText: cue.translatedText,
        ),
      );
    }
    return out;
  }

  /// Formats and validates SRT body for [variant], enforcing `endMs >= startMs + 1`
  /// and monotonic millisecond ordering.
  static ({String content, int writtenCues}) formatAndValidate({
    required List<RecordingSubtitleCue> cues,
    required SubtitleExportVariant variant,
    bool targetOnTop = true,
  }) {
    if (cues.isEmpty) throw const FormatException('没有可写入的字幕条目');
    final buffer = StringBuffer();
    var lastStartMs = -1;
    var index = 0;

    for (final cue in cues) {
      if (cue.startUs.us < 0 || cue.endUs.us <= cue.startUs.us) {
        throw const FormatException('字幕时间范围无效');
      }
      final startMs = cue.startUs.us ~/ 1000;
      final endMs = cue.endUs.us ~/ 1000;
      if (endMs <= startMs) throw const FormatException('字幕序列化毫秒时长不足 1ms');
      if (startMs < lastStartMs) throw const FormatException('字幕时间戳未按单调递增排列');

      final cleanSource = _cleanCueText(cue.sourceText);
      final cleanTarget = _cleanCueText(cue.translatedText);

      final String body;
      switch (variant) {
        case SubtitleExportVariant.bilingual:
          if (cleanTarget.isNotEmpty && cleanSource.isNotEmpty) {
            body = targetOnTop ? '$cleanTarget\n$cleanSource' : '$cleanSource\n$cleanTarget';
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
        ..writeln('${formatSrtTimestampMs(startMs)} --> ${formatSrtTimestampMs(endMs)}')
        ..writeln(body)
        ..writeln();
    }

    if (index == 0) throw FormatException('所选格式 ${variant.name} 无有效字幕内容');
    return (content: buffer.toString(), writtenCues: index);
  }

  static String _cleanCueText(String input) =>
      input.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceAll(RegExp(r'\n{2,}'), '\n').trim();

  /// Atomically writes one SRT variant via `<target>.<nonce>.partial -> <target>`.
  ///
  /// Rechecks [isPermitted] synchronously and invokes `renameSync` with ZERO
  /// intervening `await` so recording preemption cannot race filesystem commit.
  Future<({RecordingSubtitleFileResult result, bool preemptedBeforeCommit})> writeAtomicGuarded({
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
        if (partialFile.existsSync()) partialFile.deleteSync();
      } on Object {
        // Ignore cleanup races.
      }
    }

    try {
      if (isPermitted != null && !isPermitted()) {
        return (
          result: RecordingSubtitleFileResult(
            variant: variant,
            outputPath: targetPath,
            partialPath: partialPath,
            errorMessage: 'recording_preempted_before_write',
          ),
          preemptedBeforeCommit: true,
        );
      }

      final formatted = formatAndValidate(cues: cues, variant: variant, targetOnTop: targetOnTop);
      final encoded = utf8.encode(formatted.content);
      if (utf8.decode(encoded) != formatted.content) {
        throw const FormatException('UTF-8 编码校验失败');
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

      // === Zero-yield synchronous commit boundary ===
      if (isPermitted != null && !isPermitted()) {
        cleanupPartialSync();
        return (
          result: RecordingSubtitleFileResult(
            variant: variant,
            outputPath: targetPath,
            partialPath: partialPath,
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
    } on Object catch (error) {
      cleanupPartialSync();
      return (
        result: RecordingSubtitleFileResult(
          variant: variant,
          outputPath: targetPath,
          partialPath: partialPath,
          errorMessage: error.toString(),
        ),
        preemptedBeforeCommit: false,
      );
    }
  }

  /// Convenience wrapper returning only [RecordingSubtitleFileResult].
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

/// Callback running audio-track subtitle post-processing when fast mode is ineligible.
typedef RecordingAudioPostProcessor = Future<List<RecordingSubtitleCue>> Function({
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

/// Decoupled post-recording bilingual `.srt` exporter with per-target serialization,
/// durable checkpoints, 6-check fast mode, and immediate live-recording preemption yield.
final class RecordingSubtitleExporter {
  /// Creates a decoupled recording subtitle exporter.
  new({RecordingSrtWriter? writer, RecordingSubtitleFastModeValidator? fastModeValidator, this.resourceGate})
    : _writer = writer ?? RecordingSrtWriter(),
      _validator = fastModeValidator ?? const RecordingSubtitleFastModeValidator();

  final RecordingSrtWriter _writer;
  final RecordingSubtitleFastModeValidator _validator;

  /// Optional live-recording preemption gate (`playback > recording > subtitle export`).
  final SubtitleResourceGate? resourceGate;

  static final Map<String, Future<void>> _targetLocks = <String, Future<void>>{};

  static String _canonicalTargetKey(Directory directory, String baseName) {
    final safeBase = baseName.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
    return '${directory.absolute.path}|$safeBase';
  }

  static Future<T> _withTargetLock<T>(String key, Future<T> Function() action) async {
    final previous = _targetLocks[key] ?? Future<void>.syncValue(null);
    final completer = Completer<void>();
    final chained = previous.whenComplete(() => completer.future);
    _targetLocks[key] = chained;
    try {
      await previous;
      return await action();
    } finally {
      completer.complete();
      if (identical(_targetLocks[key], chained)) {
        unawaited(_targetLocks.remove(key));
      }
    }
  }

  /// Resolves the sidecar checkpoint file path for `(directory, baseName)`.
  static File checkpointFileFor(Directory directory, String baseName) {
    final safeBase = baseName.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
    final dirPath = directory.path.endsWith(Platform.pathSeparator)
        ? directory.path
        : '${directory.path}${Platform.pathSeparator}';
    return File('$dirPath$safeBase.sub-checkpoint.json');
  }

  /// Loads a strictly validated checkpoint envelope if present.
  Future<RecordingSubtitleCheckpointEnvelope?> loadCheckpointEnvelope(Directory directory, String baseName) async {
    final file = checkpointFileFor(directory, baseName);
    if (!file.existsSync()) return null;
    try {
      return RecordingSubtitleCheckpointEnvelope.fromJson(jsonDecode(await file.readAsString()));
    } on Object {
      return null;
    }
  }

  /// Atomically persists a validated checkpoint envelope with zero-yield permit guard.
  Future<bool> saveCheckpointEnvelope(
    Directory directory,
    String baseName,
    RecordingSubtitleCheckpointEnvelope envelope, {
    bool Function()? isPermitted,
    Future<void> Function(File partialFile)? beforeCommitHook,
  }) async {
    if (envelope.checkpoint.completedCueCount != envelope.completedCues.length) {
      throw StateError('Inconsistent checkpoint cue snapshot');
    }
    if (isPermitted != null && !isPermitted()) return false;
    final target = checkpointFileFor(directory, baseName);
    final partial = File('${target.path}.${_writer._nonce()}.partial');
    try {
      await directory.create(recursive: true);
      if (isPermitted != null && !isPermitted()) return false;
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
      if (beforeCommitHook != null) await beforeCommitHook(partial);
      if (isPermitted != null && !isPermitted()) {
        if (partial.existsSync()) partial.deleteSync();
        return false;
      }
      partial.renameSync(target.path);
      return true;
    } on Object {
      try {
        if (partial.existsSync()) partial.deleteSync();
      } on Object {
        // Ignore cleanup failure.
      }
      rethrow;
    }
  }

  void _clearCheckpointIfOwnedSync(Directory directory, String baseName, Set<String> ownedJobIds) {
    final file = checkpointFileFor(directory, baseName);
    try {
      if (!file.existsSync()) return;
      final parsed = RecordingSubtitleCheckpointEnvelope.fromJson(jsonDecode(file.readAsStringSync()));
      if (parsed == null || parsed.ownerJobId.isEmpty || ownedJobIds.contains(parsed.ownerJobId)) {
        file.deleteSync();
      }
    } on Object {
      try {
        if (file.existsSync()) file.deleteSync();
      } on Object {
        // Ignore cleanup failure.
      }
    }
  }

  /// Runs a per-target serialized subtitle export job for [recordingId].
  Future<RecordingSubtitleJobState> export({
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
    Future<void> Function(File partialFile, SubtitleExportVariant variant)? beforeCommitHook,
    Future<void> Function(File partialFile)? beforeCheckpointCommitHook,
  }) => _withTargetLock(
    _canonicalTargetKey(directory, baseName),
    () => _exportSerialized(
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
      beforeCommitHook: beforeCommitHook,
      beforeCheckpointCommitHook: beforeCheckpointCommitHook,
    ),
  );

  Future<RecordingSubtitleJobState> _exportSerialized({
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
    Future<void> Function(File partialFile, SubtitleExportVariant variant)? beforeCommitHook,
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

    if (variants.isEmpty) {
      final failed = state.copyWith(phase: RecordingSubtitlePhase.failed, errorMessage: '未选择任何字幕输出格式');
      emit(failed);
      return failed;
    }
    final effectiveEngineId = engineId.trim();
    if (effectiveEngineId.isEmpty) {
      final failed = state.copyWith(phase: RecordingSubtitlePhase.failed, errorMessage: '缺少有效的翻译引擎标识');
      emit(failed);
      return failed;
    }
    if (!mediaFile.existsSync()) {
      final failed = state.copyWith(phase: RecordingSubtitlePhase.failed, errorMessage: '源录播文件不存在或已移动');
      emit(failed);
      return failed;
    }

    final mediaStat = mediaFile.statSync();
    final mediaSizeBytes = mediaStat.size;
    final mediaModifiedMs = mediaStat.modified.millisecondsSinceEpoch;
    final mediaRevision = '$mediaSizeBytes:$mediaModifiedMs';
    final sortedVariantNames = variants.map((v) => v.name).toList()..sort();
    final configFingerprint = RecordingSubtitleCheckpointEnvelope.computeConfigFingerprint(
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

    bool isInterrupted() => preempted || (permit != null && !permit.isActive);

    if (resourceGate != null) {
      permit = resourceGate!.acquirePostProcess(
        jobId: jobId,
        onPreempt: (reason) {
          preempted = true;
          preemptReason = reason;
          try {
            cancelActiveSession?.call();
          } on Object {
            // Ignore cancellation errors.
          }
        },
      );
      if (permit == null) {
        final queued = state.copyWith(phase: RecordingSubtitlePhase.queued, errorMessage: '正在录制，已排队等待录制空闲');
        emit(queued);
        return queued;
      }
    }

    RecordingSubtitleCheckpoint? latestCheckpoint;
    var persistedCompletedCues = <RecordingSubtitleCue>[];
    final ownedCheckpointIds = <String>{jobId};

    Future<void> persistCheckpoint(
      RecordingSubtitleCheckpoint cp,
      double progress, {
      List<RecordingSubtitleCue> completedCues = const [],
    }) async {
      if (isInterrupted()) return;
      final resolvedCues = completedCues.isNotEmpty
          ? List<RecordingSubtitleCue>.of(completedCues)
          : [for (final raw in cp.completedCues) ?RecordingSubtitleCue.fromJson(raw)];
      if (cp.completedCueCount > 0 && resolvedCues.length != cp.completedCueCount) {
        throw StateError('检查点字幕条数与快照不一致');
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
        completedCues: List<TranslationJson>.unmodifiable([for (final cue in resolvedCues) cue.toJson()]),
        savedAtMs: cp.savedAtMs > 0 ? cp.savedAtMs : DateTime.now().millisecondsSinceEpoch,
      );
      final envelope = RecordingSubtitleCheckpointEnvelope(
        checkpoint: boundCheckpoint,
        mediaSizeBytes: mediaSizeBytes,
        mediaModifiedMs: mediaModifiedMs,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        variants: sortedVariantNames,
        ownerJobId: jobId,
        completedCues: List.unmodifiable(resolvedCues),
      );
      final committed = await saveCheckpointEnvelope(
        directory,
        baseName,
        envelope,
        isPermitted: () => !isInterrupted(),
        beforeCommitHook: beforeCheckpointCommitHook,
      );
      if (!committed || isInterrupted()) return;
      latestCheckpoint = boundCheckpoint;
      persistedCompletedCues = List<RecordingSubtitleCue>.of(resolvedCues);
      emit(
        state.copyWith(
          phase: RecordingSubtitlePhase.running,
          progress: progress.clamp(0.0, 0.9),
          processedUs: boundCheckpoint.completedUpToUs,
          checkpoint: boundCheckpoint,
        ),
      );
    }

    RecordingSubtitleJobState buildPreemptedState({List<RecordingSubtitleFileResult> committedResults = const []}) {
      final yielded = state.copyWith(
        phase: RecordingSubtitlePhase.preempted,
        checkpoint: latestCheckpoint,
        fileResults: List.unmodifiable(committedResults),
        errorMessage: preemptReason.isEmpty ? '录制优先，已让渡资源' : preemptReason,
      );
      emit(yielded);
      return yielded;
    }

    void registerCancelGuarded(void Function() cancelSession) {
      cancelActiveSession = cancelSession;
      if (isInterrupted()) {
        try {
          cancelSession();
        } on Object {
          // Ignore cancellation errors.
        }
      }
    }

    try {
      final existingEnvelope = await loadCheckpointEnvelope(directory, baseName);
      if (isInterrupted()) return buildPreemptedState();
      if (existingEnvelope != null &&
          existingEnvelope.matches(
            recordingId: recordingId,
            mediaSizeBytes: mediaSizeBytes,
            mediaModifiedMs: mediaModifiedMs,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            engineId: effectiveEngineId,
            variants: variants,
            targetOnTop: targetOnTop,
            expectedDurationUs: expectedDurationUs,
          )) {
        latestCheckpoint = existingEnvelope.checkpoint;
        if (existingEnvelope.ownerJobId.isNotEmpty) {
          ownedCheckpointIds.add(existingEnvelope.ownerJobId);
        }
        persistedCompletedCues = List<RecordingSubtitleCue>.of(existingEnvelope.completedCues);
        onResumedCuesLoaded?.call(List.unmodifiable(persistedCompletedCues));
      }

      emit(
        state.copyWith(
          phase: latestCheckpoint != null ? RecordingSubtitlePhase.resuming : RecordingSubtitlePhase.running,
          checkpoint: latestCheckpoint,
        ),
      );

      List<RecordingSubtitleCue> cues;
      if (timelineSnapshot != null || captionLogFile != null) {
        final fast = await _validator.validate(
          recordingId: recordingId,
          timeline: timelineSnapshot,
          captionLogFile: captionLogFile,
          requestedSourceLanguage: sourceLanguage,
          requestedTargetLanguage: targetLanguage,
          requestedVariants: variants,
          expectedDurationUs: expectedDurationUs,
        );
        if (isInterrupted()) return buildPreemptedState();
        if (fast.eligible) {
          emit(state.copyWith(phase: RecordingSubtitlePhase.running, usedFastMode: true, progress: 0.7));
          cues = fast.cues;
        } else {
          emit(
            state.copyWith(
              phase: RecordingSubtitlePhase.running,
              usedFastMode: false,
              fastModeFallbackReason: fast.fallbackReason,
            ),
          );
          if (isInterrupted()) return buildPreemptedState();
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
        if (isInterrupted()) return buildPreemptedState();
        final produced = await postProcessor(
          mediaFile: mediaFile,
          resumeFrom: latestCheckpoint,
          isInterrupted: isInterrupted,
          registerCancel: registerCancelGuarded,
          onCheckpoint: persistCheckpoint,
        );
        cues = _mergeResumedAndProducedCues(persistedCompletedCues, produced);
      }

      if (isInterrupted()) return buildPreemptedState();

      final results = <RecordingSubtitleFileResult>[];
      for (final variant in variants.toList(growable: false)) {
        if (isInterrupted()) return buildPreemptedState(committedResults: results);
        final outcome = await _writer.writeAtomicGuarded(
          directory: directory,
          baseName: baseName,
          variant: variant,
          cues: cues,
          targetLanguage: targetLanguage,
          targetOnTop: targetOnTop,
          isPermitted: () => !isInterrupted(),
          beforeCommitHook: beforeCommitHook == null ? null : (partial) => beforeCommitHook(partial, variant),
        );
        if (outcome.preemptedBeforeCommit) return buildPreemptedState(committedResults: results);
        results.add(outcome.result);
      }

      if (isInterrupted()) return buildPreemptedState(committedResults: results);

      final succeededCount = results.where((r) => r.succeeded).length;
      if (succeededCount == results.length) {
        _clearCheckpointIfOwnedSync(directory, baseName, ownedCheckpointIds);
        if (isInterrupted()) return buildPreemptedState(committedResults: results);
        final done = state.copyWith(
          phase: RecordingSubtitlePhase.completed,
          progress: 1,
          fileResults: List.unmodifiable(results),
        );
        emit(done);
        return done;
      }
      if (succeededCount > 0) {
        final partialDone = state.copyWith(
          phase: RecordingSubtitlePhase.partialCompleted,
          progress: succeededCount / results.length,
          fileResults: List.unmodifiable(results),
          errorMessage: '部分字幕文件生成失败，已完成项已保留',
        );
        emit(partialDone);
        return partialDone;
      }
      final failed = state.copyWith(
        phase: RecordingSubtitlePhase.failed,
        fileResults: List.unmodifiable(results),
        errorMessage: results.first.errorMessage,
      );
      emit(failed);
      return failed;
    } on Object catch (error) {
      if (isInterrupted()) return buildPreemptedState();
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

  static List<RecordingSubtitleCue> _mergeResumedAndProducedCues(
    List<RecordingSubtitleCue> resumed,
    List<RecordingSubtitleCue> produced,
  ) {
    if (resumed.isEmpty) return produced;
    if (produced.isEmpty) return resumed;
    final seen = <String>{};
    final merged = <RecordingSubtitleCue>[];
    for (final cue in [...resumed, ...produced]) {
      if (seen.add('${cue.startUs.us}:${cue.endUs.us}:${cue.sourceText}')) {
        merged.add(cue);
      }
    }
    merged.sort((a, b) => a.startUs.us.compareTo(b.startUs.us));
    return merged;
  }
}
