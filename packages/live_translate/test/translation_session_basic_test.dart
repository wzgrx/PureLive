import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  group('TranslationSessionController Core Guarantees', () {
    test('default OFF performs strictly zero audio, speech, and chat work', () async {
      final text = FakeTextTranslator();
      final speech = FakeSpeechProvider();
      final audio = FakeAudioSource();
      final controller = TranslationSessionController();

      await controller.configureEndpoints(textTranslator: text, speechProvider: speech, audioSource: audio);
      await controller.enterRoom(roomKey: 'bilibili:1001');
      await controller.handleChatMessage(
        const TranslatableChatMessage(kind: TranslatableChatKind.superChat, plainText: 'SuperChat test'),
        'sc_0',
      );

      expect(controller.snapshot.state, TranslationRuntimeState.off);
      expect(speech.openCount, 0);
      expect(audio.openCount, 0);
      expect(text.requests, isEmpty);
      expect(controller.activeSpeechAudioConsumerCount, 0);
      await controller.dispose();
    });

    test('MultiView enforces <=1 lease, preserves on focus move, revokes old immediately & debounces new', () async {
      final resolver = MultiViewLeaseResolver(acquireDebounce: const Duration(milliseconds: 50));
      final cells = {
        'c1': (roomId: 'r1', inputGeneration: 1),
        'c2': (roomId: 'r2', inputGeneration: 1),
        'c3': (roomId: 'r3', inputGeneration: 1),
      };

      final l1 = resolver.update(
        MultiViewLeaseInput(cells: cells, focusedCellId: 'c1', soundCellId: 'c1'),
        immediate: true,
      );
      expect(l1?.cellId, 'c1');
      expect(resolver.activeSpeechLeaseCount, 1);

      final l1Kept = resolver.update(MultiViewLeaseInput(cells: cells, focusedCellId: 'c2', soundCellId: 'c1'));
      expect(l1Kept?.leaseGeneration, l1?.leaseGeneration);

      // Switching sound revokes old lease immediately and debounces new lease.
      expect(resolver.update(MultiViewLeaseInput(cells: cells, focusedCellId: 'c2', soundCellId: 'c2')), isNull);
      expect(resolver.activeSpeechLeaseCount, 0);

      // Rapid c2 -> c3 restarts debounce.
      expect(resolver.update(MultiViewLeaseInput(cells: cells, focusedCellId: 'c3', soundCellId: 'c3')), isNull);
      expect(resolver.hasPendingHandoff, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(resolver.activeLease?.cellId, 'c3');
      expect(resolver.activeSpeechLeaseCount, 1);

      // allMuted revokes immediately.
      resolver.update(MultiViewLeaseInput(cells: cells, focusedCellId: 'c3', soundCellId: 'c3', allMuted: true));
      expect(resolver.activeSpeechLeaseCount, 0);
      resolver.dispose();
    });

    test(
      'PureLive AI blocks <6GB RAM, enforces 400/500MB, RTF>0.7 30s, thermal immediate, never switches to cloud',
      () async {
        const gib = 1024 * 1024 * 1024;
        const mib = 1024 * 1024;

        final lowRam = TranslationSessionController(
          initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline),
          deviceProfile: const DeviceTranslationProfile(
            buildFlavor: TranslationBuildFlavor.pureLiveAi,
            totalRamBytes: 4 * gib,
          ),
        );
        await lowRam.enterRoom(roomKey: 'r_low');
        expect(lowRam.snapshot.state, TranslationRuntimeState.unavailable);
        expect(lowRam.snapshot.reason, TranslationStateReason.hardwareUnsupported);
        expect(lowRam.snapshot.activeMode, TranslationMode.localOffline);
        await lowRam.dispose();

        var nowUs = 1000000;
        final ai = TranslationSessionController(
          initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline),
          deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
          monotonicClockUs: () => nowUs,
        );
        expect(ai.sharedOfflineThreadBudget, 2);

        await ai.reportOfflineTelemetry(rtf: 0.85);
        expect(ai.snapshot.previewDisabledByGuardrail, isFalse);

        nowUs += 31 * 1000000;
        await ai.reportOfflineTelemetry(rtf: 0.85);
        expect(ai.snapshot.previewDisabledByGuardrail, isTrue);
        expect(ai.snapshot.activeMode, TranslationMode.localOffline);

        await ai.reportOfflineTelemetry(estimatedAiMemoryBytes: 520 * mib);
        expect(ai.snapshot.localMtDisabledByGuardrail, isTrue);
        expect(ai.snapshot.activeMode, TranslationMode.localOffline);

        await ai.reportOfflineTelemetry(
          estimatedAiMemoryBytes: 200 * mib,
          rtf: 0.2,
          thermalSeverity: ThermalSeverity.nominal,
        );
        expect(await ai.recheckOfflineGuardrails(), isTrue);
        expect(ai.snapshot.previewDisabledByGuardrail, isFalse);

        await ai.reportOfflineTelemetry(thermalSeverity: ThermalSeverity.serious);
        expect(ai.snapshot.previewDisabledByGuardrail, isTrue);
        await ai.dispose();
      },
    );

    test('budget cap circuit-breaks further paid requests and room switch clears old state', () async {
      final text = FakeTextTranslator(costPerRequestCents: 60);
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, sessionBudgetCents: 100),
      );
      await controller.configureEndpoints(textTranslator: text);
      await controller.enterRoom(roomKey: 'r1');

      await controller.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'First line',
          startUs: const MediaTimeUs(1000000),
          epoch: controller.timeline.epoch,
        ),
      );
      await controller.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Second line',
          startUs: const MediaTimeUs(2000000),
          epoch: controller.timeline.epoch,
        ),
      );
      expect(controller.snapshot.reason, TranslationStateReason.budgetExhausted);

      await controller.enterRoom(roomKey: 'r2');
      expect(controller.activeCaption, isNull);
      expect(controller.transcriptStore.countFor('r1'), 0);
      await controller.dispose();
    });

    test(
      'new draft utterance never borrows previous translation and 3 consecutive failures report failed state',
      () async {
        final text = FakeTextTranslator();
        final speech = FakeSpeechProvider();
        final audio = FakeAudioSource();
        final controller = TranslationSessionController(
          initialPreferences: const TranslationPreferences(enabled: true),
        );
        await controller.configureEndpoints(textTranslator: text, speechProvider: speech, audioSource: audio);
        await controller.enterRoom(roomKey: 'r_speech');
        expect(speech.openCount, 1);

        audio.controller.add(
          AudioFrameEvent(
            TimedAudioFrame(
              epoch: controller.timeline.epoch,
              sequence: 1,
              mediaStartUs: const MediaTimeUs(1000000),
              durationUs: 300000,
              format: AudioFormat.pcm16kMono,
              data: makeSpeechPcm16(4800, 9000),
            ),
          ),
        );
        await Future<void>.delayed(Duration.zero);

        speech.lastSession!.controller.add(const SpeechFinal(utteranceId: 'u1', text: 'First sentence'));
        await Future<void>.delayed(Duration.zero);
        expect(controller.activeCaption?.translatedText, '[zh] First sentence');

        audio.controller.add(
          AudioFrameEvent(
            TimedAudioFrame(
              epoch: controller.timeline.epoch,
              sequence: 2,
              mediaStartUs: const MediaTimeUs(2000000),
              durationUs: 300000,
              format: AudioFormat.pcm16kMono,
              data: makeSpeechPcm16(4800, 9000),
            ),
          ),
        );
        await Future<void>.delayed(Duration.zero);

        speech.lastSession!.controller.add(const SpeechPartial(utteranceId: 'u2', revision: 1, text: 'Second'));
        await Future<void>.delayed(Duration.zero);
        expect(controller.activeCaption?.identity.utteranceId, 's1:u2');
        expect(controller.activeCaption?.phase, CaptionPhase.draft);
        expect(controller.activeCaption?.translatedText, isNull);

        text.fail = true;
        for (var i = 1; i <= 3; i++) {
          await controller.handleSubtitleCue(
            SubtitleCueEvent(
              trackId: 't1',
              text: 'Fail cue $i',
              startUs: MediaTimeUs((i + 3) * 1000000),
              epoch: controller.timeline.epoch,
            ),
          );
        }
        expect(controller.activeCaption?.translationStatus, CaptionTranslationStatus.failed);
        expect(controller.snapshot.state, TranslationRuntimeState.failed);
        await controller.dispose();
      },
    );

    test(
      'switching to localOffline invalidates cloud endpoints and recording preemption cancels delayed open',
      () async {
        final cloudText = FakeTextTranslator();
        final modeCtrl = TranslationSessionController(
          initialPreferences: const TranslationPreferences(enabled: true),
          deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
        );
        await modeCtrl.configureEndpoints(textTranslator: cloudText);
        await modeCtrl.enterRoom(roomKey: 'r_mode');
        await modeCtrl.updatePreferences(modeCtrl.preferences.copyWith(mode: TranslationMode.localOffline));
        expect(modeCtrl.snapshot.capabilities.supportsTextTranslation, isFalse);

        await modeCtrl.handleSubtitleCue(
          SubtitleCueEvent(
            trackId: 't1',
            text: 'Should not hit cloud',
            startUs: const MediaTimeUs(1000000),
            epoch: modeCtrl.timeline.epoch,
          ),
        );
        expect(cloudText.requests, isEmpty);
        await modeCtrl.dispose();

        // Delayed open cancelled on recording preemption, then resumed on recording finish.
        final openGate = Completer<void>();
        final speech = FakeSpeechProvider(openCompleter: openGate);
        final audio = FakeAudioSource();
        final arbiter = MediaResourceArbiter();
        final recCtrl = TranslationSessionController(
          initialPreferences: const TranslationPreferences(enabled: true),
          resourceArbiter: arbiter,
        );
        await recCtrl.configureEndpoints(speechProvider: speech, audioSource: audio);

        final enterFuture = recCtrl.enterRoom(roomKey: 'r_delay');
        await Future<void>.delayed(Duration.zero);
        expect(speech.openCount, 1);

        arbiter.registerRecordingStarted('rec_live');
        openGate.complete();
        await enterFuture;
        expect(speech.lastSession?.cancelled, isTrue);
        expect(audio.openCount, 0);
        expect(recCtrl.activeSpeechAudioConsumerCount, 0);

        arbiter.registerRecordingFinished('rec_live');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(speech.openCount, 2);
        expect(recCtrl.activeSpeechAudioConsumerCount, 1);
        await recCtrl.dispose();
      },
    );

    test('incompatible audio formats block speech startup and OFF cancels queued chat synchronously', () async {
      final speech = FakeSpeechProvider();
      final aacOnlySource = FakeAudioSource(
        supportedFormats: const [AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2)],
      );
      final fmtCtrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
      await fmtCtrl.configureEndpoints(speechProvider: speech, audioSource: aacOnlySource);
      await fmtCtrl.enterRoom(roomKey: 'r_fmt');
      expect(fmtCtrl.snapshot.capabilities.supportsSpeech, isFalse);
      expect(speech.openCount, 0);
      await fmtCtrl.dispose();

      final text = FakeTextTranslator();
      final offCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, translateVisibleChat: true),
      );
      await offCtrl.configureEndpoints(textTranslator: text);
      await offCtrl.enterRoom(roomKey: 'r_off');
      await offCtrl.handleChatMessage(
        const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'Hello world chat!'),
        'msg_1',
      );
      expect(offCtrl.messageBatcher.pendingCount, 1);

      await offCtrl.updatePreferences(offCtrl.preferences.copyWith(enabled: false));
      expect(offCtrl.messageBatcher.pendingCount, 0);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(text.requests, isEmpty);
      await offCtrl.dispose();
    });
  });
}
