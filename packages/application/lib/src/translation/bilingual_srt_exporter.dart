import 'dart:async';
import 'dart:math' as math;

import 'package:astra_contracts/astra_contracts.dart';

import 'media_resource_arbiter.dart';

/// One subtitle cue destined for SRT export in `RecordTimeUs` (or reliable `MediaTimeUs`).
final class SrtCue {
  const SrtCue({
    required this.startUs,
    required this.endUs,
    required this.sourceText,
    this.translatedText = '',
    this.segmentIndex = 0,
    this.committed = true,
  });

  final int startUs;
  final int endUs;
  final String sourceText;
  final String translatedText;
  final int segmentIndex;
  final bool committed;
}

/// Result of validating the 6 mandatory fast-mode preconditions (§5.2).
final class FastModeValidationResult {
  const FastModeValidationResult({
    required this.valid,
    this.fallbackReason = '',
  });

  final bool valid;
  final String fallbackReason;
}

/// Platform-agnostic atomic file sink implemented by `packages/adapters`.
abstract interface class AtomicSrtSink {
  Future<void> writePartial(String partialPath, String content);
  Future<void> commitAtomic(String partialPath, String finalPath);
  Future<void> deleteIfExists(String path);
}

/// Optional sink extension that performs final permit recheck and rename inside
/// one yield-free synchronous boundary (P0-6).
abstract interface class GuardedAtomicSrtSink implements AtomicSrtSink {
  /// Returns `true` if committed, `false` if [isPermitted] returned `false` right before rename.
  bool commitAtomicIfPermitted(
    String partialPath,
    String finalPath,
    bool Function() isPermitted,
  );
}

/// Pure Dart bilingual `.srt` formatter, strict 6-check fast-mode validator, SegmentClock mapper,
/// and resource-arbiter-aware atomic `.partial` multi-file export coordinator (R8 / P0-6 / P1-31).
final class BilingualSrtExporter {
  BilingualSrtExporter({MediaResourceArbiter? arbiter}) : _arbiter = arbiter;

  final MediaResourceArbiter? _arbiter;

  /// Process-wide path lock map & unique attempt nonce generator (P1-31).
  static final Map<String, Future<void>> _globalPathLocks = {};
  static int _globalAttemptSeq = 0;
  static final math.Random _nonceRng = math.Random.secure();

  static String _nextUniqueNonce() {
    final seq = ++_globalAttemptSeq;
    final rand = _nonceRng.nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return 'a${seq}_$rand';
  }

  static String _normalizeLockKey(String basePath) =>
      basePath.replaceAll('\\', '/').trim();

  /// Formats an integer microsecond timestamp into standard SRT `HH:MM:SS,mmm`.
  static String formatTimestampUs(int us) {
    final safeUs = us < 0 ? 0 : us;
    final totalMs = safeUs ~/ 1000;
    final ms = totalMs % 1000;
    final totalSec = totalMs ~/ 1000;
    final sec = totalSec % 60;
    final totalMin = totalSec ~/ 60;
    final min = totalMin % 60;
    final hours = totalMin ~/ 60;
    String pad2(int n) => n.toString().padLeft(2, '0');
    String pad3(int n) => n.toString().padLeft(3, '0');
    return '${pad2(hours)}:${pad2(min)}:${pad2(sec)},${pad3(ms)}';
  }

  /// Validates cues for monotonic non-negative ordering and at least 1 ms serialized duration (P2-12).
  static List<SrtCue> sanitizeAndOrderCues(List<SrtCue> raw) {
    final valid = <SrtCue>[];
    for (final cue in raw) {
      final startMs = (cue.startUs < 0 ? 0 : cue.startUs) ~/ 1000;
      var endMs = (cue.endUs < 0 ? 0 : cue.endUs) ~/ 1000;
      if (endMs <= startMs) {
        endMs = startMs + 100;
      }
      if (cue.sourceText.trim().isEmpty && cue.translatedText.trim().isEmpty) {
        continue;
      }
      valid.add(
        SrtCue(
          startUs: startMs * 1000,
          endUs: endMs * 1000,
          sourceText: cue.sourceText.trim(),
          translatedText: cue.translatedText.trim(),
          segmentIndex: cue.segmentIndex,
          committed: cue.committed,
        ),
      );
    }
    valid.sort((a, b) => a.startUs.compareTo(b.startUs));

    final normalized = <SrtCue>[];
    for (var i = 0; i < valid.length; i++) {
      final current = valid[i];
      var startMs = current.startUs ~/ 1000;
      var endMs = current.endUs ~/ 1000;
      if (i > 0) {
        final prevStartMs = normalized.last.startUs ~/ 1000;
        if (startMs < prevStartMs) startMs = prevStartMs;
      }
      if (i + 1 < valid.length) {
        final nextStartMs = valid[i + 1].startUs ~/ 1000;
        if (endMs > nextStartMs && nextStartMs > startMs) {
          endMs = nextStartMs;
        }
      }
      if (endMs <= startMs) {
        endMs = startMs + 1;
      }
      normalized.add(
        SrtCue(
          startUs: startMs * 1000,
          endUs: endMs * 1000,
          sourceText: current.sourceText,
          translatedText: current.translatedText,
          segmentIndex: current.segmentIndex,
          committed: current.committed,
        ),
      );
    }
    return normalized;
  }

  /// Renders SRT content for the requested [variant].
  static ({String content, int cueCount}) formatSrt(
    List<SrtCue> cues,
    SubtitleExportVariant variant, {
    bool targetOnTop = true,
  }) {
    final ordered = sanitizeAndOrderCues(cues);
    final buf = StringBuffer();
    var index = 0;
    for (final cue in ordered) {
      final String body;
      switch (variant) {
        case SubtitleExportVariant.bilingual:
          if (cue.translatedText.isNotEmpty && cue.sourceText.isNotEmpty) {
            body = targetOnTop
                ? '${cue.translatedText}\n${cue.sourceText}'
                : '${cue.sourceText}\n${cue.translatedText}';
          } else {
            body = cue.translatedText.isNotEmpty
                ? cue.translatedText
                : cue.sourceText;
          }
        case SubtitleExportVariant.targetOnly:
          body = cue.translatedText;
        case SubtitleExportVariant.sourceOnly:
          body = cue.sourceText;
      }
      if (body.trim().isEmpty) continue;
      index++;
      buf.writeln(index);
      buf.writeln(
        '${formatTimestampUs(cue.startUs)} --> ${formatTimestampUs(cue.endUs)}',
      );
      buf.writeln(body);
      buf.writeln();
    }
    return (content: buf.toString(), cueCount: index);
  }

  static SrtCue? mapSegmentCueToFinalTimeline({
    required RecordingTimelineSnapshot timeline,
    required int segmentIndex,
    required int segmentLocalStartUs,
    required int segmentLocalEndUs,
    required String sourceText,
    String translatedText = '',
  }) {
    RecordingSegmentSlice? slice;
    for (final s in timeline.segments) {
      if (s.segmentIndex == segmentIndex && s.included) {
        slice = s;
        break;
      }
    }
    if (slice == null) return null;
    final clampedStart = segmentLocalStartUs.clamp(0, slice.durationUs);
    final clampedEnd = segmentLocalEndUs.clamp(clampedStart, slice.durationUs);
    if (clampedEnd <= clampedStart) return null;
    return SrtCue(
      startUs: slice.startUs.us + clampedStart,
      endUs: slice.startUs.us + clampedEnd,
      sourceText: sourceText,
      translatedText: translatedText,
      segmentIndex: segmentIndex,
    );
  }

  /// Enforces all 6 mandatory fast-mode validation checks strictly (§5.2 / P1-50).
  static FastModeValidationResult validateFastMode({
    required RecordingTimelineSnapshot? timeline,
    required List<SrtCue>? loggedCues,
    required String expectedRecordingId,
    required String expectedSourceLanguage,
    required Set<SubtitleExportVariant> requestedVariants,
    String expectedTargetLanguage = '',
    String? expectedAttemptId,
  }) {
    if (requestedVariants.isEmpty) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '未选择输出字幕格式',
      );
    }

    if (timeline == null ||
        timeline.recordingId.trim().isEmpty ||
        timeline.recordingId != expectedRecordingId ||
        timeline.attemptId.trim().isEmpty ||
        (expectedAttemptId != null &&
            (expectedAttemptId.trim().isEmpty ||
                timeline.attemptId != expectedAttemptId))) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '录制标识或尝试标识与最终成片不一致，已自动回退为成片音轨后处理',
      );
    }

    if (!timeline.isImmutable || timeline.version != 1) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '录制时间轴快照不可用或版本不兼容，已自动回退为成片音轨后处理',
      );
    }

    final frozen = timeline.frozen();
    final includedSegments =
        frozen.segments.where((s) => s.included && s.durationUs > 0).toList()
          ..sort((a, b) => a.startUs.us.compareTo(b.startUs.us));
    if (includedSegments.isEmpty) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '缺少有效的 SegmentClock 合并分段信息，已自动回退为成片音轨后处理',
      );
    }

    var cursorUs = 0;
    const toleranceUs = 500000;
    for (final seg in includedSegments) {
      if ((seg.startUs.us - cursorUs).abs() > toleranceUs) {
        return const FastModeValidationResult(
          valid: false,
          fallbackReason: 'SegmentClock 分段存在未覆盖间隙，已自动回退为成片音轨后处理',
        );
      }
      cursorUs = seg.startUs.us + seg.durationUs;
    }
    // P1-11: Require explicit positive finalDurationUs matching SegmentClock coverage!
    if (frozen.finalDurationUs == null ||
        frozen.finalDurationUs! <= 0 ||
        (cursorUs - frozen.finalDurationUs!).abs() > toleranceUs * 4) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '缺少或不一致的最终成片时长，已自动回退为成片音轨后处理',
      );
    }

    if (!frozen.hasValidRemuxMapping) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '分段续期或重封装时间映射不完整，已自动回退为成片音轨后处理',
      );
    }

    if (loggedCues == null || loggedCues.isEmpty) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '未找到可用的已定稿录制字幕日志，已自动回退为成片音轨后处理',
      );
    }
    final maxAllowedUs = (frozen.finalDurationUs ?? cursorUs) + toleranceUs * 4;
    for (final c in loggedCues) {
      if (!c.committed) {
        return const FastModeValidationResult(
          valid: false,
          fallbackReason: '录制字幕日志包含未定稿条目，已自动回退为成片音轨后处理',
        );
      }
      if (c.startUs < 0 || c.endUs <= c.startUs || c.endUs > maxAllowedUs) {
        return const FastModeValidationResult(
          valid: false,
          fallbackReason: '录制字幕日志时间区间无效或超出成片范围，已自动回退为成片音轨后处理',
        );
      }
    }

    if (expectedSourceLanguage != 'auto' &&
        frozen.sourceLanguage != 'auto' &&
        frozen.sourceLanguage.toLowerCase() !=
            expectedSourceLanguage.toLowerCase()) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '录制字幕日志源语言与请求不匹配，已自动回退为成片音轨后处理',
      );
    }
    // P1-11: Translated variants require positive, matching targetLanguage metadata!
    final needsTranslation =
        requestedVariants.contains(SubtitleExportVariant.targetOnly) ||
        requestedVariants.contains(SubtitleExportVariant.bilingual);
    if (needsTranslation) {
      if (expectedTargetLanguage.trim().isEmpty ||
          frozen.targetLanguage.trim().isEmpty ||
          frozen.targetLanguage.trim().toLowerCase() !=
              expectedTargetLanguage.trim().toLowerCase()) {
        return const FastModeValidationResult(
          valid: false,
          fallbackReason: '录制字幕日志缺少或目标语言与请求不匹配，已自动回退为成片音轨后处理',
        );
      }
    } else if (expectedTargetLanguage.trim().isNotEmpty &&
        frozen.targetLanguage.trim().isNotEmpty &&
        frozen.targetLanguage.trim().toLowerCase() !=
            expectedTargetLanguage.trim().toLowerCase()) {
      return const FastModeValidationResult(
        valid: false,
        fallbackReason: '录制字幕日志目标语言与请求不匹配，已自动回退为成片音轨后处理',
      );
    }
    if (requestedVariants.contains(SubtitleExportVariant.sourceOnly) ||
        requestedVariants.contains(SubtitleExportVariant.bilingual)) {
      if (loggedCues.any((c) => c.sourceText.trim().isEmpty)) {
        return const FastModeValidationResult(
          valid: false,
          fallbackReason: '录制字幕日志原文轨道不完整，已自动回退为成片音轨后处理',
        );
      }
    }
    if (requestedVariants.contains(SubtitleExportVariant.targetOnly) ||
        requestedVariants.contains(SubtitleExportVariant.bilingual)) {
      if (loggedCues.any((c) => c.translatedText.trim().isEmpty)) {
        return const FastModeValidationResult(
          valid: false,
          fallbackReason: '录制字幕日志译文轨道不完整，已自动回退为成片音轨后处理',
        );
      }
    }
    return const FastModeValidationResult(valid: true);
  }

  /// Coordinates multi-file `.partial` atomic commit under a process-wide target path lock (P1-31).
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
        sourceMediaIntact: true,
      );
      onState?.call(failed);
      return failed;
    }

    // P0-2: Whenever resource arbitration is active, enforce GuardedAtomicSrtSink
    // before writing any partial file to eliminate the async commit preemption race!
    if (_arbiter != null && sink is! GuardedAtomicSrtSink) {
      final failed = RecordingSubtitleJobState(
        jobId: jobId,
        recordingId: recordingId,
        phase: RecordingSubtitlePhase.failed,
        totalUs: RecordTimeUs(totalUs),
        errorMessage: '启用录制资源仲裁时必须使用 GuardedAtomicSrtSink，拒绝无守卫异步提交',
        sourceMediaIntact: true,
      );
      onState?.call(failed);
      return failed;
    }

    // P1-31: Process-wide lock keyed by normalized output base path!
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
        _globalPathLocks.remove(lockKey);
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
          !preempted &&
          (permit == null || permit.isActive) &&
          (_arbiter == null || !_arbiter.hasActiveRecording);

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
        final finalPath = outputPathForVariant(
          basePathWithoutExtension,
          variant,
          targetLanguageTag: targetLanguageTag,
        );
        // P1-31: Process-wide unique nonce prevents cross-instance partial collisions.
        final partialPath = '$finalPath.$jobId.$attemptNonce.partial';
        final rendered = formatSrt(ordered, variant, targetOnTop: targetOnTop);

        try {
          if (rendered.cueCount == 0) {
            throw const FormatException('没有可写入的有效字幕条目');
          }
          await sink.writePartial(partialPath, rendered.content);

          // P0-2 / P0-6: Yield-free synchronous permit recheck + atomic commit when
          // GuardedAtomicSrtSink is used (mandatory whenever resourceArbiter != null).
          if (sink is GuardedAtomicSrtSink) {
            final committed = sink.commitAtomicIfPermitted(
              partialPath,
              finalPath,
              isPermitted,
            );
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
            // Only reachable when resourceArbiter == null (non-arbitrated standalone export).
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
        } catch (e) {
          await _safeDelete(sink, partialPath);
          results.add(
            RecordingSubtitleFileResult(
              variant: variant,
              outputPath: finalPath,
              partialPath: partialPath,
              cueCount: 0,
              succeeded: false,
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
        progress: finalPhase == RecordingSubtitlePhase.completed
            ? 1.0
            : state.progress,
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
            {
              'startUs': c.startUs,
              'endUs': c.endUs,
              'source': c.sourceText,
              'target': c.translatedText,
            },
        ],
      ),
      fileResults: List.unmodifiable(results),
    );
  }

  Future<void> _safeDelete(AtomicSrtSink sink, String path) async {
    try {
      await sink.deleteIfExists(path);
    } catch (_) {}
  }

  static String outputPathForVariant(
    String basePathWithoutExtension,
    SubtitleExportVariant variant, {
    String targetLanguageTag = 'zh-CN',
  }) => switch (variant) {
    SubtitleExportVariant.bilingual =>
      '$basePathWithoutExtension.bilingual.srt',
    SubtitleExportVariant.targetOnly =>
      '$basePathWithoutExtension.$targetLanguageTag.srt',
    SubtitleExportVariant.sourceOnly =>
      '$basePathWithoutExtension.original.srt',
  };
}
