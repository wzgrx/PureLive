import 'dart:convert';
import 'dart:io';

import 'package:live_record/live_record.dart';
import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

void main() {
  group('RecordingSubtitleExporter & RecordingSrtWriter', () {
    test(
      'aborts atomic rename on live recording preemption before commit, cleans .partial, keeps committed variants',
      () async {
        final dir = await Directory.systemTemp.createTemp('purelive-srt-p06-');
        addTearDown(() async {
          if (dir.existsSync()) await dir.delete(recursive: true);
        });
        final mediaFile = File('${dir.path}${Platform.pathSeparator}rec006.mp4');
        await mediaFile.writeAsBytes([1, 2, 3, 4, 5, 6]);

        final arbiter = MediaResourceArbiter();
        final exporter = RecordingSubtitleExporter(resourceGate: ArbiterSubtitleResourceGate(arbiter));

        final result = await exporter.export(
          jobId: 'job-p06',
          recordingId: 'rec006',
          directory: dir,
          baseName: 'rec006',
          mediaFile: mediaFile,
          variants: const {SubtitleExportVariant.sourceOnly, SubtitleExportVariant.bilingual},
          beforeCommitHook: (partial, variant) async {
            if (variant == SubtitleExportVariant.bilingual) {
              arbiter.registerRecordingStarted('live-rec-urgent');
            }
          },
          postProcessor:
              ({
                required mediaFile,
                required resumeFrom,
                required isInterrupted,
                required registerCancel,
                required onCheckpoint,
              }) async {
                const cue = RecordingSubtitleCue(
                  startUs: RecordTimeUs(1000000),
                  endUs: RecordTimeUs(3000000),
                  sourceText: 'Hello',
                  translatedText: '你好',
                );
                await onCheckpoint(
                  const RecordingSubtitleCheckpoint(
                    recordingId: 'rec006',
                    completedUpToUs: RecordTimeUs(5000000),
                    completedCueCount: 1,
                  ),
                  0.8,
                  completedCues: const [cue],
                );
                return const [cue];
              },
        );

        expect(result.phase, RecordingSubtitlePhase.preempted);
        expect(result.sourceMediaIntact, isTrue);
        expect(result.fileResults.length, 1);
        expect(result.fileResults.single.variant, SubtitleExportVariant.sourceOnly);
        expect(File(result.fileResults.single.outputPath).existsSync(), isTrue);

        final bilingualPath = RecordingSrtWriter.outputPathFor(
          directory: dir,
          baseName: 'rec006',
          variant: SubtitleExportVariant.bilingual,
        );
        expect(File(bilingualPath).existsSync(), isFalse);
        // Zero stray .partial files left behind!
        final partials = dir.listSync().where((e) => e.path.endsWith('.partial')).toList();
        expect(partials, isEmpty);
        // Checkpoint preserved for resume once recording finishes!
        expect(RecordingSubtitleExporter.checkpointFileFor(dir, 'rec006').existsSync(), isTrue);

        // Resume after live recording finishes -> completes cleanly and clears owned checkpoint!
        arbiter.registerRecordingFinished('live-rec-urgent');
        final resumedCues = <RecordingSubtitleCue>[];
        final resumed = await exporter.export(
          jobId: 'job-p06-resume',
          recordingId: 'rec006',
          directory: dir,
          baseName: 'rec006',
          mediaFile: mediaFile,
          variants: const {SubtitleExportVariant.sourceOnly, SubtitleExportVariant.bilingual},
          onResumedCuesLoaded: resumedCues.addAll,
          postProcessor:
              ({
                required mediaFile,
                required resumeFrom,
                required isInterrupted,
                required registerCancel,
                required onCheckpoint,
              }) async {
                expect(resumeFrom?.completedCueCount, 1);
                return const [
                  RecordingSubtitleCue(
                    startUs: RecordTimeUs(4000000),
                    endUs: RecordTimeUs(6000000),
                    sourceText: 'World',
                    translatedText: '世界',
                  ),
                ];
              },
        );

        expect(resumedCues.length, 1);
        expect(resumed.phase, RecordingSubtitlePhase.completed);
        expect(File(bilingualPath).existsSync(), isTrue);
        final srt = await File(bilingualPath).readAsString();
        expect(srt, contains('你好\nHello'));
        expect(srt, contains('世界\nWorld'));
        expect(RecordingSubtitleExporter.checkpointFileFor(dir, 'rec006').existsSync(), isFalse);
        // Source media untouched!
        expect(await mediaFile.readAsBytes(), [1, 2, 3, 4, 5, 6]);
      },
    );

    test('fast-mode validator passes all 6 checks and falls back cleanly on mismatch', () async {
      final dir = await Directory.systemTemp.createTemp('purelive-srt-fast-');
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final mediaFile = File('${dir.path}${Platform.pathSeparator}fast.mp4');
      await mediaFile.writeAsBytes([9, 8, 7, 6]);
      final logFile = File('${dir.path}${Platform.pathSeparator}captions-v1.jsonl');
      await logFile.writeAsString(
        '${jsonEncode({'committed': true, 'recordingId': 'rec_fast', 'attemptId': 'att_1', 'targetLanguage': 'zh-CN', 'startUs': 1000000, 'endUs': 3000000, 'sourceText': 'Good morning', 'translatedText': '早上好'})}\n',
      );

      const timeline = RecordingTimelineSnapshot(
        recordingId: 'rec_fast',
        attemptId: 'att_1',
        version: 1,
        segments: [RecordingSegmentSlice(segmentIndex: 0, startUs: RecordTimeUs(0), durationUs: 10000000)],
        finalDurationUs: 10000000,
        sourceLanguage: 'en',
        targetLanguage: 'zh-CN',
      );

      var postProcessorCalled = false;
      final exporter = RecordingSubtitleExporter();
      final fastRes = await exporter.export(
        jobId: 'j_fast',
        recordingId: 'rec_fast',
        directory: dir,
        baseName: 'fast',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.bilingual},
        sourceLanguage: 'en',
        timelineSnapshot: timeline,
        captionLogFile: logFile,
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              postProcessorCalled = true;
              return const [];
            },
      );
      expect(fastRes.phase, RecordingSubtitlePhase.completed);
      expect(fastRes.usedFastMode, isTrue);
      expect(postProcessorCalled, isFalse);

      // Language mismatch triggers fallback postProcessor.
      final fallbackRes = await exporter.export(
        jobId: 'j_fallback',
        recordingId: 'rec_fast',
        directory: dir,
        baseName: 'fallback',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.bilingual},
        sourceLanguage: 'en',
        targetLanguage: 'ja',
        timelineSnapshot: timeline,
        captionLogFile: logFile,
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async {
              postProcessorCalled = true;
              return const [
                RecordingSubtitleCue(
                  startUs: RecordTimeUs(1000000),
                  endUs: RecordTimeUs(2000000),
                  sourceText: 'Good morning',
                  translatedText: 'おはよう',
                ),
              ];
            },
      );
      expect(fallbackRes.usedFastMode, isFalse);
      expect(fallbackRes.fastModeFallbackReason, 'timeline_target_language_mismatch');
      expect(postProcessorCalled, isTrue);
      expect(fallbackRes.phase, RecordingSubtitlePhase.completed);
    });
  });
}
