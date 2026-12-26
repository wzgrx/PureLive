import 'dart:async';
import 'dart:math' as math;

import 'package:live_translate/src/contracts/recording_models.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/engine/media_resource_arbiter.dart';
import 'package:live_translate/src/engine/srt_format_helpers.dart';

/// Pure Dart bilingual `.srt` exporter coordinating per-target serialized
/// `.partial -> .srt` atomic commits with resource-arbiter preemption & checkpoints.
final class BilingualSrtExporter {
  /// Creates an exporter optionally guarded by [_arbiter].
  new({this._arbiter});

  final MediaResourceArbiter? _arbiter;

  static final Map<String, Future<void>> _globalPathLocks = {};
  static int _globalAttemptSeq = 0;
  static final math.Random _nonceRng = math.Random.secure();

  static String _nextUniqueNonce() {
    final seq = ++_globalAttemptSeq;
    final rand = _nonceRng.nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return 'a${seq}_$rand';
  }

  static String _normalizeLockKey(String basePath) => basePath.replaceAll(r'\', '/').trim();

  /// Formats integer microseconds into SRT `HH:MM:SS,mmm`.
  static String formatTimestampUs(int us) => SrtFormatHelpers.formatTimestampUs(us);

  /// Orders and sanitizes cues for monotonic non-negative timestamps.
  static List<SrtCue> sanitizeAndOrderCues(List<SrtCue> raw) => SrtFormatHelpers.sanitizeAndOrderCues(raw);

  /// Renders SRT content for [variant].
  static ({String content, int cueCount}) formatSrt(
    List<SrtCue> cues,
    SubtitleExportVariant variant, {
    bool targetOnTop = true,
  }) => SrtFormatHelpers.formatSrt(cues, variant, targetOnTop: targetOnTop);

  /// Maps a segment-local cue onto the merged recording timeline.
  static SrtCue? mapSegmentCueToFinalTimeline({
    required RecordingTimelineSnapshot timeline,
    required int segmentIndex,
    required int segmentLocalStartUs,
    required int segmentLocalEndUs,
    required String sourceText,
    String translatedText = '',
  }) => SrtFormatHelpers.mapSegmentCueToFinalTimeline(
    timeline: timeline,
    segmentIndex: segmentIndex,
    segmentLocalStartUs: segmentLocalStartUs,
    segmentLocalEndUs: segmentLocalEndUs,
    sourceText: sourceText,
    translatedText: translatedText,
  );

  /// Runs all 6 mandatory fast-mode preconditions.
  static FastModeValidationResult validateFastMode({
    required RecordingTimelineSnapshot? timeline,
    required List<SrtCue>? loggedCues,
    required String expectedRecordingId,
    required String expectedSourceLanguage,
    required Set<SubtitleExportVariant> requestedVariants,
    String expectedTargetLanguage = '',
    String? expectedAttemptId,
  }) => SrtFormatHelpers.validateFastMode(
    timeline: timeline,
    loggedCues: loggedCues,
    expectedRecordingId: expectedRecordingId,
    expectedSourceLanguage: expectedSourceLanguage,
    requestedVariants: requestedVariants,
    expectedTargetLanguage: expectedTargetLanguage,
    expectedAttemptId: expectedAttemptId,
  );

  /// Canonical `.srt` output path for [variant].
  static String outputPathForVariant(
    String basePathWithoutExtension,
    SubtitleExportVariant variant, {
    String targetLanguageTag = 'zh-CN',
  }) => switch (variant) {
    SubtitleExportVariant.bilingual => '$basePathWithoutExtension.bilingual.srt',
    SubtitleExportVariant.targetOnly => '$basePathWithoutExtension.$targetLanguageTag.srt',
    SubtitleExportVariant.sourceOnly => '$basePathWithoutExtension.original.srt',
  };

  /// Coordinates multi-file `.partial` atomic commit under a process-wide target path lock.
  Future<RecordingSubtitleJobState> exportFiles({
    required String jobId,
    required String recordingId,
    required String basePathWithoutExtension,
    required String targetLanguageTag,
    required List<SrtCue> cues,
    required Set<SubtitleExportVariant> variants,
    required AtomicSrtSink sink,
    bool targetOnTop = true,
    bool usedFastMode = false,
    String fastModeFallbackReason = '',
    int totalUs = 0,
    String engineId = '',
    void Function(RecordingSubtitleJobState state)? onState,
  }) async {
    if (variants.isEmpty) {
      final failed = RecordingSubtitleJobState(
        jobId: jobId,
        recordingId: recordingId,
        phase: RecordingSubtitlePhase.failed,
        totalUs: RecordTimeUs(totalUs),
        errorMessage: '未选择任何字幕输出格式',
      );
      onState?.call(failed);
      return failed;
    }

    if (_arbiter != null && sink is! GuardedAtomicSrtSink) {
      final failed = RecordingSubtitleJobState(
        jobId: jobId,
        recordingId: recordingId,
        phase: RecordingSubtitlePhase.failed,
        totalUs: RecordTimeUs(totalUs),
        errorMessage: '启用录制资源仲裁时必须使用 GuardedAtomicSrtSink，拒绝无守卫异步提交',
      );
      onState?.call(failed);
      return failed;
    }

    final lockKey = _normalizeLockKey(basePathWithoutExtension);
    final prevLock = _globalPathLocks[lockKey];
    final nextCompleter = Completer<void>();
    _globalPathLocks[lockKey] = nextCompleter.future;
    if (prevLock != null) {
      await prevLock.catchError((Object _) {});
    }

    try {
      return await _exportFilesSerialized(
        jobId: jobId,
        recordingId: recordingId,
        basePathWithoutExtension: basePathWithoutExtension,
        targetLanguageTag: targetLanguageTag,
        cues: cues,
        variants: variants,
        sink: sink,
        targetOnTop: targetOnTop,
        usedFastMode: usedFastMode,
        fastModeFallbackReason: fastModeFallbackReason,
        totalUs: totalUs,
        engineId: engineId,
        onState: onState,
      );
    } finally {
      if (identical(_globalPathLocks[lockKey], nextCompleter.future)) {
        unawaited(_globalPathLocks.remove(lockKey));
      }
      if (!nextCompleter.isCompleted) nextCompleter.complete();
    }
  }

  Future<RecordingSubtitleJobState> _exportFilesSerialized({
    required String jobId,
    required String recordingId,
    required String basePathWithoutExtension,
    required String targetLanguageTag,
    required List<SrtCue> cues,
    required Set<SubtitleExportVariant> variants,
    required AtomicSrtSink sink,
    required bool targetOnTop,
    required bool usedFastMode,
    required String fastModeFallbackReason,
    required int totalUs,
    required String engineId,
    required void Function(RecordingSubtitleJobState state)? onState,
  }) async {
    var preempted = false;
    MediaResourcePermit? permit;
    if (_arbiter != null) {
      permit = _arbiter.acquire(
        kind: MediaResourceKind.recordingSubtitlePostProcess,
        ownerId: jobId,
        onPreempt: (_) => preempted = true,
      );
      if (permit == null) {
        final queued = RecordingSubtitleJobState(
          jobId: jobId,
          recordingId: recordingId,
          phase: RecordingSubtitlePhase.queued,
          totalUs: RecordTimeUs(totalUs),
          usedFastMode: usedFastMode,
          fastModeFallbackReason: fastModeFallbackReason,
        );
        onState?.call(queued);
        return queued;
      }
    }

    try {
      final attemptNonce = _nextUniqueNonce();
      var state = RecordingSubtitleJobState(
        jobId: jobId,
        recordingId: recordingId,
        phase: RecordingSubtitlePhase.running,
        totalUs: RecordTimeUs(totalUs),
        usedFastMode: usedFastMode,
        fastModeFallbackReason: fastModeFallbackReason,
      );
      onState?.call(state);

      final ordered = sanitizeAndOrderCues(cues);
      final results = <RecordingSubtitleFileResult>[];
      final variantList = variants.toList(growable: false);
      bool isPermitted() =>
          !preempted && (permit == null || permit.isActive) && (_arbiter == null || !_arbiter.hasActiveRecording);

      for (var i = 0; i < variantList.length; i++) {
        if (!isPermitted()) {
          state = _buildPreemptedState(
            state: state,
            recordingId: recordingId,
            ordered: ordered,
            engineId: engineId,
            targetLanguageTag: targetLanguageTag,
            results: results,
          );
          onState?.call(state);
          return state;
        }

        final variant = variantList[i];
        final finalPath = outputPathForVariant(basePathWithoutExtension, variant, targetLanguageTag: targetLanguageTag);
        final partialPath = '$finalPath.$jobId.$attemptNonce.partial';
        final rendered = formatSrt(ordered, variant, targetOnTop: targetOnTop);

        try {
          if (rendered.cueCount == 0) {
            throw const FormatException('没有可写入的有效字幕条目');
          }
          await sink.writePartial(partialPath, rendered.content);

          if (sink is GuardedAtomicSrtSink) {
            final committed = sink.commitAtomicIfPermitted(partialPath, finalPath, isPermitted);
            if (!committed) {
              await _safeDelete(sink, partialPath);
              state = _buildPreemptedState(
                state: state,
                recordingId: recordingId,
                ordered: ordered,
                engineId: engineId,
                targetLanguageTag: targetLanguageTag,
                results: results,
              );
              onState?.call(state);
              return state;
            }
          } else {
            await sink.commitAtomic(partialPath, finalPath);
          }

          results.add(
            RecordingSubtitleFileResult(
              variant: variant,
              outputPath: finalPath,
              partialPath: partialPath,
              cueCount: rendered.cueCount,
              succeeded: true,
            ),
          );
        } on Object catch (e) {
          await _safeDelete(sink, partialPath);
          results.add(
            RecordingSubtitleFileResult(
              variant: variant,
              outputPath: finalPath,
              partialPath: partialPath,
              errorMessage: e.toString(),
            ),
          );
        }

        state = state.copyWith(
          progress: (i + 1) / variantList.length,
          processedUs: RecordTimeUs(totalUs),
          fileResults: List.unmodifiable(results),
        );
        onState?.call(state);
      }

      if (!isPermitted()) {
        state = _buildPreemptedState(
          state: state,
          recordingId: recordingId,
          ordered: ordered,
          engineId: engineId,
          targetLanguageTag: targetLanguageTag,
          results: results,
        );
        onState?.call(state);
        return state;
      }

      final successCount = results.where((r) => r.succeeded).length;
      final finalPhase = successCount == variantList.length
          ? RecordingSubtitlePhase.completed
          : successCount > 0
          ? RecordingSubtitlePhase.partialCompleted
          : RecordingSubtitlePhase.failed;
      state = state.copyWith(
        phase: finalPhase,
        progress: finalPhase == RecordingSubtitlePhase.completed ? 1.0 : state.progress,
        fileResults: List.unmodifiable(results),
        errorMessage: finalPhase == RecordingSubtitlePhase.failed
            ? (results.isNotEmpty ? results.first.errorMessage : '导出失败')
            : '',
      );
      onState?.call(state);
      return state;
    } finally {
      _arbiter?.release(permit);
    }
  }

  RecordingSubtitleJobState _buildPreemptedState({
    required RecordingSubtitleJobState state,
    required String recordingId,
    required List<SrtCue> ordered,
    required String engineId,
    required String targetLanguageTag,
    required List<RecordingSubtitleFileResult> results,
  }) {
    final lastEndUs = ordered.isEmpty ? 0 : ordered.last.endUs;
    return state.copyWith(
      phase: RecordingSubtitlePhase.preempted,
      checkpoint: RecordingSubtitleCheckpoint(
        recordingId: recordingId,
        completedUpToUs: RecordTimeUs(lastEndUs),
        completedCueCount: ordered.length,
        engineId: engineId,
        targetLanguage: targetLanguageTag,
        completedCues: [
          for (final c in ordered)
            {'startUs': c.startUs, 'endUs': c.endUs, 'source': c.sourceText, 'target': c.translatedText},
        ],
      ),
      fileResults: List.unmodifiable(results),
    );
  }

  Future<void> _safeDelete(AtomicSrtSink sink, String path) async {
    try {
      await sink.deleteIfExists(path);
    } on Object {
      // Best-effort cleanup of staging file.
    }
  }
}
