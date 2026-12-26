import 'package:live_translate/src/contracts/recording_models.dart';

/// One subtitle cue destined for SRT export in `RecordTimeUs` (or reliable `MediaTimeUs`).
final class SrtCue {
  /// Creates an SRT cue entry.
  const new({
    required this.startUs,
    required this.endUs,
    required this.sourceText,
    this.translatedText = '',
    this.segmentIndex = 0,
    this.committed = true,
  });

  /// Cue start timestamp in microseconds.
  final int startUs;

  /// Cue end timestamp in microseconds.
  final int endUs;

  /// Original language line.
  final String sourceText;

  /// Translated target language line.
  final String translatedText;

  /// Recording segment index when originating from segmented capture.
  final int segmentIndex;

  /// Whether this cue was finalized.
  final bool committed;
}

/// Result of validating the 6 mandatory fast-mode preconditions for recording SRT export.
final class FastModeValidationResult {
  /// Creates a fast-mode validation decision.
  const new({required this.valid, this.fallbackReason = ''});

  /// Whether fast-mode log reuse passed all 6 checks.
  final bool valid;

  /// Human-readable reason fast mode fell back to audio post-processing.
  final String fallbackReason;
}

/// Platform-agnostic atomic `.partial -> .srt` file sink.
abstract interface class AtomicSrtSink {
  /// Writes UTF-8 SRT [content] into temporary [partialPath].
  Future<void> writePartial(String partialPath, String content);

  /// Atomically renames [partialPath] onto [finalPath].
  Future<void> commitAtomic(String partialPath, String finalPath);

  /// Deletes [path] if it exists.
  Future<void> deleteIfExists(String path);
}

/// Optional sink performing final permit recheck and rename inside one yield-free sync step.
abstract interface class GuardedAtomicSrtSink implements AtomicSrtSink {
  /// Returns `true` if committed, or `false` if [isPermitted] returned false right before rename.
  bool commitAtomicIfPermitted(String partialPath, String finalPath, bool Function() isPermitted);
}

/// Pure formatting, sanitization, segment mapping, and fast-mode validation helpers for SRT export.
abstract final class SrtFormatHelpers {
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

  /// Validates cues for monotonic non-negative ordering and at least 1 ms serialized duration.
  static List<SrtCue> sanitizeAndOrderCues(List<SrtCue> raw) {
    final valid = <SrtCue>[];
    for (final cue in raw) {
      final startMs = (cue.startUs < 0 ? 0 : cue.startUs) ~/ 1000;
      var endMs = (cue.endUs < 0 ? 0 : cue.endUs) ~/ 1000;
      if (endMs <= startMs) endMs = startMs + 100;
      if (cue.sourceText.trim().isEmpty && cue.translatedText.trim().isEmpty) continue;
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
        if (endMs > nextStartMs && nextStartMs > startMs) endMs = nextStartMs;
      }
      if (endMs <= startMs) endMs = startMs + 1;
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
            body = cue.translatedText.isNotEmpty ? cue.translatedText : cue.sourceText;
          }
        case SubtitleExportVariant.targetOnly:
          body = cue.translatedText;
        case SubtitleExportVariant.sourceOnly:
          body = cue.sourceText;
      }
      if (body.trim().isEmpty) continue;
      index++;
      buf
        ..writeln(index)
        ..writeln('${formatTimestampUs(cue.startUs)} --> ${formatTimestampUs(cue.endUs)}')
        ..writeln(body)
        ..writeln();
    }
    return (content: buf.toString(), cueCount: index);
  }

  /// Maps a segment-local cue onto the final merged recording timeline.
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

  /// Enforces all 6 mandatory fast-mode validation checks strictly.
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
      return const FastModeValidationResult(valid: false, fallbackReason: '未选择输出字幕格式');
    }
    if (timeline == null ||
        timeline.recordingId.trim().isEmpty ||
        timeline.recordingId != expectedRecordingId ||
        timeline.attemptId.trim().isEmpty ||
        (expectedAttemptId != null && (expectedAttemptId.trim().isEmpty || timeline.attemptId != expectedAttemptId))) {
      return const FastModeValidationResult(valid: false, fallbackReason: '录制标识或尝试标识与最终成片不一致，已自动回退为成片音轨后处理');
    }
    if (!timeline.isImmutable || timeline.version != 1) {
      return const FastModeValidationResult(valid: false, fallbackReason: '录制时间轴快照不可用或版本不兼容，已自动回退为成片音轨后处理');
    }

    final frozen = timeline.frozen();
    final includedSegments = frozen.segments.where((s) => s.included && s.durationUs > 0).toList()
      ..sort((a, b) => a.startUs.us.compareTo(b.startUs.us));
    if (includedSegments.isEmpty) {
      return const FastModeValidationResult(valid: false, fallbackReason: '缺少有效的 SegmentClock 合并分段信息，已自动回退为成片音轨后处理');
    }

    var cursorUs = 0;
    const toleranceUs = 500000;
    for (final seg in includedSegments) {
      if ((seg.startUs.us - cursorUs).abs() > toleranceUs) {
        return const FastModeValidationResult(valid: false, fallbackReason: 'SegmentClock 分段存在未覆盖间隙，已自动回退为成片音轨后处理');
      }
      cursorUs = seg.startUs.us + seg.durationUs;
    }
    if (frozen.finalDurationUs == null ||
        frozen.finalDurationUs! <= 0 ||
        (cursorUs - frozen.finalDurationUs!).abs() > toleranceUs * 4) {
      return const FastModeValidationResult(valid: false, fallbackReason: '缺少或不一致的最终成片时长，已自动回退为成片音轨后处理');
    }
    if (!frozen.hasValidRemuxMapping) {
      return const FastModeValidationResult(valid: false, fallbackReason: '分段续期或重封装时间映射不完整，已自动回退为成片音轨后处理');
    }
    if (loggedCues == null || loggedCues.isEmpty) {
      return const FastModeValidationResult(valid: false, fallbackReason: '未找到可用的已定稿录制字幕日志，已自动回退为成片音轨后处理');
    }
    final maxAllowedUs = (frozen.finalDurationUs ?? cursorUs) + toleranceUs * 4;
    for (final c in loggedCues) {
      if (!c.committed) {
        return const FastModeValidationResult(valid: false, fallbackReason: '录制字幕日志包含未定稿条目，已自动回退为成片音轨后处理');
      }
      if (c.startUs < 0 || c.endUs <= c.startUs || c.endUs > maxAllowedUs) {
        return const FastModeValidationResult(valid: false, fallbackReason: '录制字幕日志时间区间无效或超出成片范围，已自动回退为成片音轨后处理');
      }
    }

    if (expectedSourceLanguage != 'auto' &&
        frozen.sourceLanguage != 'auto' &&
        frozen.sourceLanguage.toLowerCase() != expectedSourceLanguage.toLowerCase()) {
      return const FastModeValidationResult(valid: false, fallbackReason: '录制字幕日志源语言与请求不匹配，已自动回退为成片音轨后处理');
    }
    final needsTranslation =
        requestedVariants.contains(SubtitleExportVariant.targetOnly) ||
        requestedVariants.contains(SubtitleExportVariant.bilingual);
    if (needsTranslation) {
      if (expectedTargetLanguage.trim().isEmpty ||
          frozen.targetLanguage.trim().isEmpty ||
          frozen.targetLanguage.trim().toLowerCase() != expectedTargetLanguage.trim().toLowerCase()) {
        return const FastModeValidationResult(valid: false, fallbackReason: '录制字幕日志缺少或目标语言与请求不匹配，已自动回退为成片音轨后处理');
      }
    } else if (expectedTargetLanguage.trim().isNotEmpty &&
        frozen.targetLanguage.trim().isNotEmpty &&
        frozen.targetLanguage.trim().toLowerCase() != expectedTargetLanguage.trim().toLowerCase()) {
      return const FastModeValidationResult(valid: false, fallbackReason: '录制字幕日志目标语言与请求不匹配，已自动回退为成片音轨后处理');
    }
    if ((requestedVariants.contains(SubtitleExportVariant.sourceOnly) ||
            requestedVariants.contains(SubtitleExportVariant.bilingual)) &&
        loggedCues.any((c) => c.sourceText.trim().isEmpty)) {
      return const FastModeValidationResult(valid: false, fallbackReason: '录制字幕日志原文轨道不完整，已自动回退为成片音轨后处理');
    }
    if (needsTranslation && loggedCues.any((c) => c.translatedText.trim().isEmpty)) {
      return const FastModeValidationResult(valid: false, fallbackReason: '录制字幕日志译文轨道不完整，已自动回退为成片音轨后处理');
    }
    return const FastModeValidationResult(valid: true);
  }
}
