import 'dart:async';
import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  group('SubtitleNormalizer, HypothesisStabilizer & GlossaryResolver', () {
    test('deduplicates YouTube roll-up appends, overlap windows, and interim-to-final promotion', () {
      final norm = SubtitleNormalizer();
      final d1 = norm.normalize(
        const SubtitleCueEvent(
          trackId: 'yt',
          text: '今天我们',
          startUs: MediaTimeUs(1000000),
          isRollup: true,
          isFinal: false,
        ),
      );
      expect(d1?.deltaText, '今天我们');

      final d2 = norm.normalize(
        const SubtitleCueEvent(
          trackId: 'yt',
          text: '今天我们准备去东京',
          startUs: MediaTimeUs(1500000),
          isRollup: true,
          isFinal: false,
        ),
      );
      expect(d2?.deltaText, '准备去东京');
      expect(d2?.utteranceId, d1?.utteranceId);

      // Trailing scroll subset emits nothing.
      expect(
        norm.normalize(
          const SubtitleCueEvent(
            trackId: 'yt',
            text: '准备去东京',
            startUs: MediaTimeUs(1900000),
            isRollup: true,
            isFinal: false,
          ),
        ),
        isNull,
      );

      final d4 = norm.normalize(
        const SubtitleCueEvent(trackId: 'yt', text: '准备去东京旅行', startUs: MediaTimeUs(2300000), isRollup: true),
      );
      expect(d4?.deltaText, '旅行');
      expect(d4?.fullText, '今天我们准备去东京旅行');

      // Identical interim -> final promotion must not be dropped.
      final norm2 = SubtitleNormalizer();
      final interim = norm2.normalize(
        const SubtitleCueEvent(
          trackId: 'yt',
          text: 'こんにちは世界',
          startUs: MediaTimeUs(1000000),
          isRollup: true,
          isFinal: false,
        ),
      );
      expect(interim?.isFinal, isFalse);
      final finalized = norm2.normalize(
        const SubtitleCueEvent(trackId: 'yt', text: 'こんにちは世界', startUs: MediaTimeUs(1400000), isRollup: true),
      );
      expect(finalized?.isFinal, isTrue);
      expect(finalized?.utteranceId, interim?.utteranceId);
    });

    test('HypothesisStabilizer caps preview revisions at 2, uses native final, and deduplicates finals', () {
      final stab = HypothesisStabilizer(minPreviewGrowthChars: 3, minPreviewIntervalUs: 500000);
      const epoch = TranslationEpoch();

      final h1 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(utteranceId: 'u1', revision: 1, text: 'hello world'),
        nowMonotonicUs: const MonotonicTimeUs(1000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h1.phase, CaptionPhase.draft);
      expect(h1.shouldTriggerPreviewTranslation, isFalse);

      final h2 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(utteranceId: 'u1', revision: 2, text: 'hello world today'),
        nowMonotonicUs: const MonotonicTimeUs(1200000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h2.phase, CaptionPhase.stabilized);
      expect(h2.shouldTriggerPreviewTranslation, isTrue);
      expect(h2.identity.previewRevisionCount, 0);

      final h3 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(utteranceId: 'u1', revision: 3, text: 'hello world today we'),
        nowMonotonicUs: const MonotonicTimeUs(2000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h3.shouldTriggerPreviewTranslation, isTrue);
      expect(h3.identity.previewRevisionCount, 1);

      stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(utteranceId: 'u1', revision: 4, text: 'hello world today we play'),
        nowMonotonicUs: const MonotonicTimeUs(3000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      );
      final h5 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(utteranceId: 'u1', revision: 5, text: 'hello world today we play games'),
        nowMonotonicUs: const MonotonicTimeUs(3600000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h5.identity.previewRevisionCount, lessThanOrEqualTo(2));

      stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(utteranceId: 'u1', revision: 6, text: 'hello world today we play games together'),
        nowMonotonicUs: const MonotonicTimeUs(5000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      );
      final h7 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(
          utteranceId: 'u1',
          revision: 7,
          text: 'hello world today we play games together now',
        ),
        nowMonotonicUs: const MonotonicTimeUs(6000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h7.identity.previewRevisionCount, 2);
      expect(h7.shouldTriggerPreviewTranslation, isFalse);

      // Native final commits immediately without prior partials and rejects duplicates.
      final fin = stab.onFinal(
        epoch: epoch,
        event: const SpeechFinal(utteranceId: 'u_native', text: 'Native final sentence.'),
        fallbackMediaStartUs: const MediaTimeUs(7000000),
      )!;
      expect(fin.phase, CaptionPhase.committed);
      expect(fin.usedNativeFinal, isTrue);
      expect(fin.shouldTriggerFinalTranslation, isTrue);

      final dup = stab.onFinal(
        epoch: epoch,
        event: const SpeechFinal(utteranceId: 'u_native', text: 'Native final sentence.'),
        fallbackMediaStartUs: const MediaTimeUs(7000000),
      );
      expect(dup, isNull);
    });

    test('GlossaryResolver enforces room > streamer > global and language-pair isolation', () {
      const entries = [
        GlossaryEntry(id: 'g1', sourceTerm: '草', targetTerm: '全局哈哈', sourceLanguage: 'ja', targetLanguage: 'zh-CN'),
        GlossaryEntry(
          id: 's1',
          sourceTerm: '草',
          targetTerm: '主播爆笑',
          sourceLanguage: 'ja',
          targetLanguage: 'zh-CN',
          scope: GlossaryScope.streamer,
          streamerKey: 'vtuberA',
        ),
        GlossaryEntry(
          id: 'r1',
          sourceTerm: '草',
          targetTerm: '房间特译',
          sourceLanguage: 'ja',
          targetLanguage: 'zh-CN',
          scope: GlossaryScope.room,
          roomKey: 'youtube:123',
        ),
      ];

      final roomResolved = GlossaryResolver.resolve(
        entries: entries,
        sourceLanguage: 'ja',
        targetLanguage: 'zh-CN',
        roomKey: 'youtube:123',
        streamerKey: 'vtuberA',
      );
      expect(roomResolved['草'], '房间特译');

      final enResolved = GlossaryResolver.resolve(
        entries: entries,
        sourceLanguage: 'en',
        targetLanguage: 'zh-CN',
        roomKey: 'youtube:123',
        streamerKey: 'vtuberA',
      );
      expect(enResolved, isEmpty);
    });
  });

  group('TranslationTimeline & Bounded TranscriptStore', () {
    test('maps SourceTime to MediaTime with immutable anchor, rejects stale epochs, freezes on pause', () {
      final tl = TranslationTimeline();
      final e0 = tl.epoch;
      tl
        ..establishAnchor(
          sourceTimeUs: const SourceTimeUs(10000000),
          mediaTimeUs: const MediaTimeUs(2000000),
          monotonicTimeUs: const MonotonicTimeUs(500000),
          playbackRate: 2,
        )
        // Moving playback clock must never corrupt immutable PTS anchor.
        ..updatePlaybackPosition(
          mediaTimeUs: const MediaTimeUs(9000000),
          monotonicTimeUs: const MonotonicTimeUs(4000000),
        );
      expect(tl.mapSourceToMedia(const SourceTimeUs(10500000), e0), const MediaTimeUs(2500000));
      expect(tl.effectiveLeadUs(2000000), 1000000);

      tl.setPaused(paused: true, monotonicTimeUs: const MonotonicTimeUs(4100000));
      final pausedPos = tl.currentMediaUs(const MonotonicTimeUs(4100000));
      expect(tl.currentMediaUs(const MonotonicTimeUs(9000000)), pausedPos);

      tl.onSeek(const MediaTimeUs(500000), const MonotonicTimeUs(9500000));
      expect(tl.isCurrentEpoch(e0), isFalse);
      expect(tl.mapSourceToMedia(const SourceTimeUs(10500000), e0), isNull);
    });

    test('CaptionTranscriptStore enforces bounded FIFO eviction', () {
      final store = CaptionTranscriptStore(maxEntries: 5);
      for (var i = 0; i < 8; i++) {
        store.upsertCommitted(
          'room1',
          LiveCaptionEntry(
            identity: CaptionIdentity(
              epoch: const TranslationEpoch(),
              utteranceId: 'u$i',
              mediaStartUs: MediaTimeUs(i * 1000000),
              mediaEndUs: MediaTimeUs((i + 1) * 1000000),
            ),
            phase: CaptionPhase.committed,
            translationStatus: CaptionTranslationStatus.ready,
            sourceText: 'src $i',
            translatedText: 'tgt $i',
          ),
        );
      }
      expect(store.countFor('room1'), 5);
      expect(store.wasEvicted('room1'), isTrue);
      expect(store.entriesFor('room1').first.identity.utteranceId, 'u3');
    });
  });

  group('SilenceHallucinationGate (4-Layer Defense)', () {
    test('produces 0 false commits over 30 minutes of pure silence and passes legitimate speech', () {
      final gate = SilenceHallucinationGate();
      const caps = SpeechCapabilities(
        modes: {SpeechMode.chunkedAsr},
        acceptedFormats: [AudioFormat.pcm16kMono],
        providesNoSpeechProb: true,
      );
      final silentPcm = Uint8List(640);
      var forwarded = 0;
      var acceptedHallucinations = 0;

      for (var i = 0; i < 9000; i++) {
        final decision = gate.evaluateAudio(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: i,
            mediaStartUs: MediaTimeUs(i * 200000),
            durationUs: 200000,
            format: AudioFormat.pcm16kMono,
            data: silentPcm,
          ),
          capabilities: caps,
        );
        if (decision.action == AudioGateAction.forwardSpeech) forwarded++;
        if (i % 100 == 0 && i > 0) {
          final textCheck = gate.evaluateTranscript(text: '感谢观看', capabilities: caps, noSpeechProb: 0.85);
          if (textCheck.accepted) acceptedHallucinations++;
        }
      }
      expect(forwarded, 0);
      expect(acceptedHallucinations, 0);

      final speechPcm = makeSpeechPcm16(1600, 9000);
      for (var i = 0; i < 5; i++) {
        final d = gate.evaluateAudio(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: 10000 + i,
            mediaStartUs: MediaTimeUs(i * 100000),
            durationUs: 100000,
            format: AudioFormat.pcm16kMono,
            data: speechPcm,
          ),
          capabilities: caps,
        );
        expect(d.action, AudioGateAction.forwardSpeech);
      }
      expect(gate.evaluateTranscript(text: '今天我们来打Boss战！', capabilities: caps, noSpeechProb: 0.05).accepted, isTrue);
    });

    test('compressed AAC tracks speech window so back-to-back long finals are never falsely rejected', () {
      final gate = SilenceHallucinationGate();
      const caps = SpeechCapabilities(
        modes: {SpeechMode.streamingAsr},
        acceptedFormats: [AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2)],
        supportsInterim: true,
        supportsNativeFinal: true,
        requiresContinuousAudio: true,
        silencePolicy: SilenceHandlingPolicy.preserveSilenceContext,
      );
      const fmt = AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2);
      // Feed 2.0s of 21.3ms AAC frames (matching a Twitch HLS segment).
      for (var i = 0; i < 94; i++) {
        gate.evaluateAudio(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: i + 1,
            mediaStartUs: MediaTimeUs(i * 21333),
            durationUs: 21333,
            format: fmt,
            data: Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80]),
          ),
          capabilities: caps,
        );
      }
      expect(
        gate
            .evaluateTranscript(
              text: 'First committed sentence from the streamer.',
              capabilities: caps,
              consumeEvidence: false,
              segmentStartUs: const MediaTimeUs(0),
              segmentEndUs: const MediaTimeUs(1000000),
            )
            .accepted,
        isTrue,
      );
      gate
        ..consumeSpeechEvidence(upToEndUs: const MediaTimeUs(1000000))
        // One fresh 21.3ms AAC frame arrives before a delayed second committed sentence > 32 chars.
        ..evaluateAudio(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: 95,
            mediaStartUs: const MediaTimeUs(2005302),
            durationUs: 21333,
            format: fmt,
            data: Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80]),
          ),
          capabilities: caps,
        );
      final second = gate.evaluateTranscript(
        text: 'Second back-to-back sentence over thirty-two characters long.',
        capabilities: caps,
        consumeEvidence: false,
        segmentStartUs: const MediaTimeUs(1000000),
        segmentEndUs: const MediaTimeUs(2000000),
      );
      expect(second.accepted, isTrue, reason: 'unexpected rejection: ${second.rejectionReason}');
    });
  });

  group('MessageBatcher', () {
    test(
      'does zero work when OFF, prioritizes SC, caches LRU, cancels scrolled-out chat, unblocks on suspend',
      () async {
        final store = MessageTranslationStore();
        final batcher = MessageBatcher(store: store, batchWindow: const Duration(milliseconds: 20));
        final translator = FakeTextTranslator();
        const epoch = TranslationEpoch();

        expect(
          await batcher.enqueue(
            message: const TranslatableChatMessage(kind: TranslatableChatKind.superChat, plainText: 'Hello SC!'),
            presentationId: 'p0',
            roomKey: 'r1',
            epoch: epoch,
            authorization: TranslationAuthorization.none,
            translator: translator,
            targetLanguage: 'zh-CN',
          ),
          isFalse,
        );
        expect(translator.requests, isEmpty);

        expect(MessageBatcher.shouldSkipText('🔥🔥🔥 66666', targetLanguage: 'zh-CN'), isTrue);
        expect(MessageBatcher.shouldSkipText('这是一句中文弹幕', targetLanguage: 'zh-CN'), isTrue);
        expect(MessageBatcher.shouldSkipText('今日は楽しい配信ですね', targetLanguage: 'zh-CN'), isFalse);

        const auth = TranslationAuthorization(
          effectiveCaption: true,
          effectiveSuperChat: true,
          effectiveVisibleChat: true,
          effectiveSpeech: false,
        );
        const scMsg = TranslatableChatMessage(kind: TranslatableChatKind.superChat, plainText: 'Thank you streamer!');
        await batcher.enqueue(
          message: scMsg,
          presentationId: 'sc1',
          roomKey: 'r1',
          epoch: epoch,
          authorization: auth,
          translator: translator,
          targetLanguage: 'zh-CN',
        );
        expect(translator.requests.length, 1);
        expect(store.lookup('r1', 'sc1')?.translatedText, '[zh] Thank you streamer!');
        expect(scMsg.plainText, 'Thank you streamer!');

        // Duplicate text hits LRU cache with 0 extra network requests.
        await batcher.enqueue(
          message: const TranslatableChatMessage(
            kind: TranslatableChatKind.superChat,
            plainText: 'Thank you streamer!',
          ),
          presentationId: 'sc2',
          roomKey: 'r1',
          epoch: epoch,
          authorization: auth,
          translator: translator,
          targetLanguage: 'zh-CN',
        );
        expect(translator.requests.length, 1);
        expect(store.lookup('r1', 'sc2')?.translatedText, '[zh] Thank you streamer!');

        // Regular chat cancelled when scrolled out before flush.
        await batcher.enqueue(
          message: const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'Nice play!'),
          presentationId: 'c1',
          roomKey: 'r1',
          epoch: epoch,
          authorization: auth,
          translator: translator,
          targetLanguage: 'zh-CN',
        );
        expect(batcher.cancelInvisible(const {'other'}), 1);
        await batcher.flush();
        expect(translator.requests.length, 1);

        // suspendAndClear during active batch completes & unblocks future flushes.
        final gate = Completer<void>();
        final slow = FakeTextTranslator(translateGate: gate);
        final singleBatcher = MessageBatcher(
          store: store,
          batchWindow: const Duration(milliseconds: 10),
          maxBatchItems: 1,
        );
        final firstFlush = singleBatcher.enqueue(
          message: const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'First hanging chat'),
          presentationId: 'm1',
          roomKey: 'r1',
          epoch: epoch,
          authorization: auth,
          translator: slow,
          targetLanguage: 'zh-CN',
        );
        await Future<void>.delayed(Duration.zero);
        singleBatcher.suspendAndClear();
        await firstFlush.timeout(const Duration(seconds: 1));
        expect(slow.cancelCount, 1);

        slow.translateGate = null;
        await singleBatcher.enqueue(
          message: const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'Second recovered chat'),
          presentationId: 'm2',
          roomKey: 'r1',
          epoch: epoch,
          authorization: auth,
          translator: slow,
          targetLanguage: 'zh-CN',
        );
        expect(store.lookup('r1', 'm2')?.translatedText, '[zh] Second recovered chat');

        singleBatcher.dispose();
        batcher.dispose();
        await store.dispose();
      },
    );
  });

  group('MediaResourceArbiter, OfflineExecutionBudget, SubtitleRenderArbiter & BilingualSrtExporter', () {
    test(
      'recording preempts translation, offline budget enforces <=2 threads, and render arbiter rolls back',
      () async {
        final arbiter = MediaResourceArbiter();
        var speechPreempted = false;
        var exportPreempted = false;

        expect(
          arbiter.acquire(
            kind: MediaResourceKind.liveSpeechTranslation,
            ownerId: 'room1',
            onPreempt: (_) => speechPreempted = true,
          ),
          isNotNull,
        );
        expect(
          arbiter.acquire(
            kind: MediaResourceKind.recordingSubtitlePostProcess,
            ownerId: 'job1',
            onPreempt: (_) => exportPreempted = true,
          ),
          isNotNull,
        );

        arbiter.registerRecordingStarted('rec1');
        expect(speechPreempted, isTrue);
        expect(exportPreempted, isTrue);
        expect(
          arbiter.acquire(kind: MediaResourceKind.liveSpeechTranslation, ownerId: 'room2', onPreempt: (_) {}),
          isNull,
        );
        arbiter.registerRecordingFinished('rec1');
        expect(
          arbiter.acquire(kind: MediaResourceKind.liveSpeechTranslation, ownerId: 'room2', onPreempt: (_) {}),
          isNotNull,
        );

        final budget = OfflineExecutionBudget();
        expect(budget.acquire('vad'), 1);
        expect(budget.acquire('asr'), 1);
        expect(budget.acquire('mt'), 0);
        budget.release('vad');
        expect(budget.acquire('mt'), 1);

        final renderArbiter = SubtitleRenderArbiter();
        final failing = FakeSubtitleSource(allowHideNative: false);
        expect(await renderArbiter.acquireTranslationOverlay(playerId: 'p1', trackId: 't1', source: failing), isNull);
        expect(failing.nativeVisible, isTrue);

        final working = FakeSubtitleSource();
        final lease = await renderArbiter.acquireTranslationOverlay(playerId: 'p1', trackId: 't1', source: working);
        expect(lease?.owner, SubtitleRenderOwner.translationOverlay);
        expect(working.nativeVisible, isFalse);

        await renderArbiter.release('p1', source: working);
        expect(working.nativeVisible, isTrue);
        expect(renderArbiter.ownerFor('p1'), SubtitleRenderOwner.none);
      },
    );

    test('BilingualSrtExporter validates 6 fast-mode checks, enforces guarded sink, and commits atomically', () async {
      const timeline = RecordingTimelineSnapshot(
        recordingId: 'rec_1',
        attemptId: 'a01',
        version: 1,
        segments: [
          RecordingSegmentSlice(segmentIndex: 0, startUs: RecordTimeUs(0), durationUs: 60000000),
          RecordingSegmentSlice(segmentIndex: 1, startUs: RecordTimeUs(60000000), durationUs: 60000000),
        ],
        finalDurationUs: 120000000,
        sourceLanguage: 'ja',
        targetLanguage: 'zh-CN',
      );

      final mapped = BilingualSrtExporter.mapSegmentCueToFinalTimeline(
        timeline: timeline,
        segmentIndex: 1,
        segmentLocalStartUs: 3500000,
        segmentLocalEndUs: 6000000,
        sourceText: 'おはようございます',
        translatedText: '早上好',
      )!;
      expect(mapped.startUs, 63500000);
      expect(mapped.endUs, 66000000);

      expect(
        BilingualSrtExporter.validateFastMode(
          timeline: timeline,
          loggedCues: [mapped],
          expectedRecordingId: 'rec_1',
          expectedSourceLanguage: 'ja',
          expectedTargetLanguage: 'zh-CN',
          requestedVariants: {SubtitleExportVariant.bilingual},
        ).valid,
        isTrue,
      );
      expect(
        BilingualSrtExporter.validateFastMode(
          timeline: timeline,
          loggedCues: [mapped],
          expectedRecordingId: 'rec_other',
          expectedSourceLanguage: 'ja',
          expectedTargetLanguage: 'zh-CN',
          requestedVariants: {SubtitleExportVariant.bilingual},
        ).valid,
        isFalse,
      );

      final sink = MemorySrtSink();
      final exporter = BilingualSrtExporter();
      final result = await exporter.exportFiles(
        jobId: 'j1',
        recordingId: 'rec_1',
        basePathWithoutExtension: '/rec/stream',
        targetLanguageTag: 'zh-CN',
        cues: [mapped],
        variants: {SubtitleExportVariant.bilingual, SubtitleExportVariant.targetOnly},
        sink: sink,
      );
      expect(result.phase, RecordingSubtitlePhase.completed);
      expect(result.sourceMediaIntact, isTrue);
      expect(sink.partials, isEmpty);
      expect(sink.committed['/rec/stream.bilingual.srt'], contains('00:01:03,500 --> 00:01:06,000'));
      expect(sink.committed['/rec/stream.bilingual.srt'], contains('早上好\nおはようございます'));

      // Partial failure preserves source media and reports partialCompleted.
      sink.failPaths.add('.zh-CN.srt');
      final partialRes = await exporter.exportFiles(
        jobId: 'j2',
        recordingId: 'rec_1',
        basePathWithoutExtension: '/rec/stream2',
        targetLanguageTag: 'zh-CN',
        cues: [mapped],
        variants: {SubtitleExportVariant.bilingual, SubtitleExportVariant.targetOnly},
        sink: sink,
      );
      expect(partialRes.phase, RecordingSubtitlePhase.partialCompleted);
      expect(partialRes.sourceMediaIntact, isTrue);

      // Arbitrated exporter rejects unguarded sink.
      final guardedExporter = BilingualSrtExporter(arbiter: MediaResourceArbiter());
      final unguardedSink = MemorySrtSink();
      final failed = await guardedExporter.exportFiles(
        jobId: 'j_unguarded',
        recordingId: 'rec_1',
        basePathWithoutExtension: '/rec/unguarded',
        targetLanguageTag: 'zh-CN',
        cues: [mapped],
        variants: const {SubtitleExportVariant.bilingual},
        sink: unguardedSink,
      );
      expect(failed.phase, RecordingSubtitlePhase.failed);
      expect(unguardedSink.committed, isEmpty);

      // Minimum cue duration enforced (>= 100ms for sub-ms cues).
      final formatted = BilingualSrtExporter.formatSrt(const [
        SrtCue(startUs: 1000100, endUs: 1000400, sourceText: 'sub-ms'),
      ], SubtitleExportVariant.sourceOnly);
      expect(formatted.content, contains('00:00:01,000 --> 00:00:01,100'));
    });
  });
}
