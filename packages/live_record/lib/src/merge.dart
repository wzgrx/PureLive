import 'dart:async';
import 'dart:io';

import 'package:live_record/src/ffmpeg.dart';
import 'package:live_record/src/segments.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

/// Why joining failed.
enum MergeFailure {
  /// The directory is gone.
  directoryMissing,

  /// No segment of the attempt.
  noSegments,

  /// The clock-v1 journal is missing, partial or foreign.
  segmentClock,

  /// FFmpeg failed, timed out or produced nothing.
  ffmpeg,

  /// Cancelled.
  cancelled,

  /// Every segment of the attempt is empty: nothing was recorded.
  empty,
}

/// The outcome of joining one attempt.
@immutable
final class MergeResult {
  /// A joined attempt.
  const new done(String this.outputPath) : failure = null;

  /// A failed join; the segments stay.
  const new failed(MergeFailure this.failure) : outputPath = null;

  /// The MP4 file.
  final String? outputPath;

  /// Why it failed.
  final MergeFailure? failure;

  /// Whether the MP4 was committed.
  bool get ok => outputPath != null;
}

/// Joins an attempt's segments into `<prefix>.mp4` (3.x
/// `VideoProcessorService.convertToMp4`).
///
/// The journal (or, for 3.x's legacy segments, the names) gives the concat
/// manifest; FFmpeg copies into `<prefix>.mp4.partial` with `-xerror`; only
/// a clean exit with a non-empty file and no damage in the log renames it,
/// then the segments and journal are deleted. A damaged attempt is refused
/// up front so its source survives.
///
/// Empty (or vanished) segments at the end of an attempt are skipped with
/// their journal rows: FFmpeg cut off before writing into the next segment
/// leaves them (H01.5). An empty segment before a non-empty one still fails
/// the journal check; an attempt of only empty segments is
/// [MergeFailure.empty].
final class RecordMerger {
  /// Creates a merger running [runner].
  const new(this.runner);

  /// FFmpeg.
  final FfmpegRunner runner;

  /// Joins attempt [filePrefix] in [directory]. [recordedSeconds] scales the
  /// timeout; [allowLegacy] admits 3.x schema-1 segments (crash recovery);
  /// [damaged] (the capture reported damaged packets) still joins but keeps
  /// the segments next to the MP4 (H01.6; 3.x refused the join and the user
  /// got nothing); [openTail] (recovery after the process was killed) takes
  /// the unfinished last segment without its journal row, and when FFmpeg
  /// refuses it, joins the finished ones and leaves it; [cancelled] is
  /// checked between steps.
  /// [onProgress] gets the join's progress from FFmpeg's statistics
  /// ([mergeProgress]): rising only, at most 0.99 while FFmpeg runs, and 1
  /// once the MP4 is committed. The skipped empty tail is deleted with the
  /// joined segments.
  Future<MergeResult> merge({
    required String directory,
    required String filePrefix,
    int recordedSeconds = 0,
    bool allowLegacy = false,
    bool damaged = false,
    bool deleteSources = true,
    bool openTail = false,
    bool Function()? cancelled,
    void Function(double progress)? onProgress,
  }) async {
    Future<MergeResult> run({required bool open, bool leaveLast = false}) => _merge(
      directory: directory,
      filePrefix: filePrefix,
      recordedSeconds: recordedSeconds,
      allowLegacy: allowLegacy,
      damaged: damaged,
      deleteSources: deleteSources,
      openTail: open,
      cancelled: cancelled,
      onProgress: onProgress,
      leaveLast: leaveLast,
    );
    final result = await run(open: openTail);
    if (!openTail || result.failure != MergeFailure.ffmpeg || (cancelled?.call() ?? false)) return result;
    // The segment cut off by the kill can end in half a packet FFmpeg
    // refuses: join the finished ones and leave that file next to the MP4.
    return await run(open: false, leaveLast: true);
  }

  Future<MergeResult> _merge({
    required String directory,
    required String filePrefix,
    required int recordedSeconds,
    required bool allowLegacy,
    required bool damaged,
    required bool deleteSources,
    required bool openTail,
    required bool Function()? cancelled,
    required void Function(double progress)? onProgress,
    bool leaveLast = false,
  }) async {
    bool isCancelled() => cancelled?.call() ?? false;
    final dir = Directory(directory);
    if (!dir.existsSync()) return const MergeResult.failed(MergeFailure.directoryMissing);
    final candidates = <File>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File || p.extension(entity.path).toLowerCase() != '.ts') continue;
      try {
        // An empty clock-v1 tail is evidence of an unfinished attempt; keep it
        // so the journal check fails instead of silently dropping it.
        if (entity.lengthSync() <= 0 && !entity.path.toLowerCase().endsWith(SegmentClock.segmentSuffix)) continue;
        candidates.add(entity);
      } on FileSystemException {
        // Rotated away during the listing.
      }
    }
    final all = selectAttemptSegments(candidates, filePrefix: filePrefix, allowLegacy: allowLegacy)
      ..sort((left, right) => p.basename(left.path).compareTo(p.basename(right.path)));
    if (all.isEmpty) return const MergeResult.failed(MergeFailure.noSegments);
    int size(File file) {
      try {
        return file.lengthSync();
      } on FileSystemException {
        return 0;
      }
    }

    var kept = all.length;
    while (kept > 0 && size(all[kept - 1]) <= 0) {
      kept--;
    }
    if (kept == 0) return const MergeResult.failed(MergeFailure.empty);
    // The retry without the segment the kill left unfinished keeps that
    // file where it is.
    if (leaveLast) {
      if (kept < 2) return const MergeResult.failed(MergeFailure.ffmpeg);
      kept--;
      all.removeRange(kept, all.length);
    }
    final segments = all.sublist(0, kept);
    final tail = all.sublist(kept);
    final journal = File(p.join(directory, SegmentClock.journalName(filePrefix)));
    final usesClock =
        all.any((file) => file.path.toLowerCase().endsWith(SegmentClock.segmentSuffix)) || journal.existsSync();
    final String manifest;
    if (usesClock) {
      try {
        if (segments.any((file) => file.lengthSync() <= 0)) {
          throw const FormatException('Recording clock empty segment');
        }
        // Killed before FFmpeg wrote the journal at all: one segment, no rows.
        final clock = openTail && !journal.existsSync()
            ? SegmentClock.parse(
                '',
                prefix: filePrefix,
                segments: [for (final file in segments) file.path],
                openTail: true,
              )
            : await SegmentClock.read(
                journal,
                prefix: filePrefix,
                segments: segments,
                ignoredTail: tail,
                openTail: openTail,
              );
        manifest = clock.toConcatManifest();
      } on FileSystemException {
        return const MergeResult.failed(MergeFailure.segmentClock);
      } on FormatException {
        return const MergeResult.failed(MergeFailure.segmentClock);
      }
    } else {
      manifest = legacyConcatManifest([for (final file in segments) p.absolute(file.path)]);
    }
    var inputBytes = 0;
    for (final segment in segments) {
      try {
        inputBytes += segment.lengthSync();
      } on FileSystemException {
        // FFmpeg reports a vanished segment.
      }
    }
    if (isCancelled()) return const MergeResult.failed(MergeFailure.cancelled);
    final list = File(p.join(directory, '.$filePrefix.ffconcat'));
    var output = File(p.join(directory, '$filePrefix.mp4'));
    for (var suffix = 1; output.existsSync() || File('${output.path}.partial').existsSync(); suffix++) {
      output = File(p.join(directory, '$filePrefix-$suffix.mp4'));
    }
    final partial = File('${output.path}.partial');
    FfmpegExecution? execution;
    var executionFinished = false;
    Future<void> stopExecution() async {
      final current = execution;
      if (current == null || executionFinished) return;
      try {
        current.cancel();
      } on Object {
        // Best-effort cancellation before cleaning temporary files.
      }
      try {
        await current.exitCode.timeout(const Duration(seconds: 5), onTimeout: () => -1);
      } on Object {
        // Ignore teardown failures while aborting the join.
      } finally {
        executionFinished = true;
      }
    }

    try {
      await list.writeAsString(manifest, flush: true);
      if (isCancelled()) return const MergeResult.failed(MergeFailure.cancelled);
      execution = await runner.start(FfmpegCommand.merge(manifest: list.path, output: partial.path));
      if (isCancelled()) {
        await stopExecution();
        return const MergeResult.failed(MergeFailure.cancelled);
      }
      final logs = StringBuffer();
      final subscription = execution.logs.listen(logs.writeln);
      var progress = 0.0;
      final statistics = onProgress == null
          ? null
          : execution.statistics.listen((sample) {
              final next = mergeProgress(
                elapsedMilliseconds: sample.time,
                recordedSeconds: recordedSeconds,
                outputBytes: sample.size,
                inputBytes: inputBytes,
              );
              if (next <= progress || isCancelled()) return;
              progress = next;
              onProgress(next);
            });
      final int code;
      try {
        code = await execution.exitCode.timeout(mergeTimeout(inputBytes: inputBytes, recordedSeconds: recordedSeconds));
        executionFinished = true;
      } finally {
        await subscription.cancel();
        await statistics?.cancel();
      }
      if (isCancelled()) return const MergeResult.failed(MergeFailure.cancelled);
      if ((code != 0 && code != ffmpegEndOfFile) ||
          FfmpegMediaIntegrity.hasError(logs.toString()) ||
          !partial.existsSync() ||
          partial.lengthSync() <= 0) {
        return const MergeResult.failed(MergeFailure.ffmpeg);
      }
      await partial.rename(output.path);
      onProgress?.call(1);
      if (deleteSources && !damaged) {
        var removedAll = true;
        for (final segment in all) {
          try {
            if (segment.existsSync()) await segment.delete();
          } on FileSystemException {
            removedAll = false;
          }
        }
        // A locked segment keeps the journal for an exact later recovery.
        if (removedAll && journal.existsSync()) await journal.delete();
      }
      return MergeResult.done(output.path);
    } on TimeoutException {
      await stopExecution();
      return const MergeResult.failed(MergeFailure.ffmpeg);
    } on FileSystemException {
      await stopExecution();
      return const MergeResult.failed(MergeFailure.ffmpeg);
    } on Object {
      await stopExecution();
      rethrow;
    } finally {
      for (final file in [list, partial]) {
        try {
          if (file.existsSync()) await file.delete();
        } on FileSystemException {
          // Never touch the source segments here.
        }
      }
    }
  }

  /// The progress of a join from one FFmpeg statistics sample (3.x
  /// `VideoProcessorService.mergeProgress`): output bytes over the
  /// segments' [inputBytes] (a stream copy writes about as much as it
  /// reads), else media time over [recordedSeconds] when it is plausible
  /// (copy-remux statistics can carry a no-timestamp value); 0 to 0.99, the
  /// commit alone is 1.
  static double mergeProgress({
    required num elapsedMilliseconds,
    required int recordedSeconds,
    required num outputBytes,
    required int inputBytes,
  }) {
    var progress = 0.0;
    if (inputBytes > 0 && outputBytes.isFinite && outputBytes > 0 && outputBytes <= inputBytes * 2) {
      progress = outputBytes / inputBytes;
    } else if (recordedSeconds > 0 &&
        elapsedMilliseconds.isFinite &&
        elapsedMilliseconds > 0 &&
        elapsedMilliseconds <= recordedSeconds * 1000 + 15000) {
      progress = elapsedMilliseconds / (recordedSeconds * 1000);
    }
    return progress.clamp(0.0, 0.99);
  }

  /// Join timeout (3.x `mergeTimeout`): 30 s to an hour, scaled by bytes
  /// (8 MiB/s floor) and duration.
  static Duration mergeTimeout({required int inputBytes, required int recordedSeconds}) {
    final bySize = (inputBytes.clamp(0, 1 << 62) / (8 * 1024 * 1024)).ceil() + 20;
    final byDuration = (recordedSeconds.clamp(0, 86400 * 30) / 20).ceil() + 20;
    return Duration(seconds: [30, bySize, byDuration].reduce((a, b) => a > b ? a : b).clamp(30, 3600));
  }
}
