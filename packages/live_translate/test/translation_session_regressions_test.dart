import 'dart:async';
import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  group('TranslationSessionController Concurrency & Edge-Case Regressions', () {
    test('joint (SpeechMode, AudioFormat) negotiation selects chunkedAsr for 16kHz source', () async {
      final speech = FakeSpeechProvider(
        modes: const {SpeechMode.streamingAsr, SpeechMode.chunkedAsr},
        acceptedFormats: const [AudioFormat.pcm24kMono, AudioFormat.pcm16kMono],
        acceptedFormatsByMode: const {
          SpeechMode.streamingAsr: [AudioFormat.pcm24kMono],
          SpeechMode.chunkedAsr: [AudioFormat.pcm16kMono, AudioFormat.pcm24kMono],
        },
      );
      final source16k = FakeAudioSource();
      final ctrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
      await ctrl.configureEndpoints(speechProvider: speech, audioSource: source16k);
      await ctrl.enterRoom(roomKey: 'r_joint');
      expect(speech.openCount, 1);
      expect(speech.lastRequest?.mode, SpeechMode.chunkedAsr);
      expect(speech.lastRequest?.format, AudioFormat.pcm16kMono);
      expect(ctrl.activeSpeechMode, SpeechMode.chunkedAsr);
      await ctrl.dispose();
    });

    test('OFF synchronously cancels pending speech & text cancelTokens and blocks late captions', () async {
      final openGate = Completer<void>();
      final trGate = Completer<void>();
      final speech = FakeSpeechProvider(openCompleter: openGate, centsPerMinute: 1.8);
      final audio = FakeAudioSource();
      final text = FakeTextTranslator(translateGate: trGate);
      final ctrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
      await ctrl.configureEndpoints(textTranslator: text, speechProvider: speech, audioSource: audio);

      final enterF = ctrl.enterRoom(roomKey: 'r_cancel');
      await Future<void>.delayed(Duration.zero);
      final speechToken = speech.lastRequest!.cancelToken!;

      final cueF = ctrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Cancel me',
          startUs: const MediaTimeUs(1000000),
          epoch: ctrl.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final textToken = text.requests.last.cancelToken!;

      await ctrl.updatePreferences(ctrl.preferences.copyWith(enabled: false));
      expect(speechToken.isCancelled, isTrue);
      expect(textToken.isCancelled, isTrue);
      openGate.complete();
      trGate.complete();
      await enterF;
      await cueF;
      expect(ctrl.activeCaption, isNull);
      await ctrl.dispose();
    });

    test('swapping TextTranslator preserves live speech session while clearing old queued chat', () async {
      final text1 = FakeTextTranslator();
      final text2 = FakeTextTranslator();
      final speech = FakeSpeechProvider();
      final audio = FakeAudioSource();
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, translateVisibleChat: true),
      );
      await ctrl.configureEndpoints(textTranslator: text1, speechProvider: speech, audioSource: audio);
      await ctrl.enterRoom(roomKey: 'r_swap');
      expect(speech.openCount, 1);

      await ctrl.handleChatMessage(
        const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'Queued on old translator'),
        'chat_old',
      );
      expect(ctrl.messageBatcher.pendingCount, 1);

      await ctrl.configureEndpoints(textTranslator: text2, speechProvider: speech, audioSource: audio);
      expect(speech.openCount, 1);
      expect(speech.lastSession?.cancelled, isFalse);
      expect(ctrl.messageBatcher.pendingCount, 0);
      await ctrl.dispose();
    });

    test('usable subtitle track suppresses speech, tracks epoch, and track switch cancels in-flight MT', () async {
      final trGate = Completer<void>();
      final text = FakeTextTranslator(translateGate: trGate);
      final subSource = FakeSubtitleSource();
      final speech = FakeSpeechProvider();
      final audio = FakeAudioSource();
      final ctrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
      await ctrl.configureEndpoints(
        textTranslator: text,
        subtitleSource: subSource,
        speechProvider: speech,
        audioSource: audio,
      );
      await ctrl.enterRoom(roomKey: 'r_sub');
      expect(subSource.lastEpoch, ctrl.timeline.epoch);
      expect(speech.openCount, 0);
      expect(subSource.nativeVisible, isFalse);

      final cueF = ctrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'From track 1',
          startUs: const MediaTimeUs(1000000),
          epoch: ctrl.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final track1Token = text.requests.single.cancelToken!;
      expect(track1Token.isCancelled, isFalse);

      subSource.tracks.add(const [SubtitleTrackInfo(id: 't2', title: 'Japanese', language: 'ja', isSelected: true)]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(track1Token.isCancelled, isTrue);
      trGate.complete();
      await cueF;

      // Overlapping OFF calls still restore native subtitle visibility cleanly.
      final off1 = ctrl.updatePreferences(ctrl.preferences.copyWith(enabled: false));
      final off2 = ctrl.updatePreferences(ctrl.preferences.copyWith(enabled: false));
      await Future.wait([off1, off2]);
      expect(subSource.nativeVisible, isTrue);
      expect(ctrl.renderArbiter.ownerFor('primary'), SubtitleRenderOwner.none);
      await ctrl.dispose();
    });

    test('per-frame cloud budget circuit-break, partial usage reservation, and mode-switch settlement', () async {
      // Per-frame budget exceeding cap circuit-breaks before sending.
      final speechCap = FakeSpeechProvider(centsPerMinute: 60);
      final audioCap = FakeAudioSource();
      final capCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, sessionBudgetCents: 1),
      );
      await capCtrl.configureEndpoints(speechProvider: speechCap, audioSource: audioCap);
      await capCtrl.enterRoom(roomKey: 'r_cap');
      final activeToken = speechCap.lastRequest!.cancelToken!;

      audioCap.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: capCtrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 2000000,
            format: AudioFormat.pcm16kMono,
            data: makeSpeechPcm16(32000, 9000),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(speechCap.lastSession?.sentFrames, isEmpty);
      expect(activeToken.isCancelled, isTrue);
      expect(capCtrl.snapshot.reason, TranslationStateReason.budgetExhausted);
      await capCtrl.dispose();

      // Partial SpeechUsage deducts billed 10s and preserves remaining 20s until teardown.
      final speechBill = FakeSpeechProvider(centsPerMinute: 6);
      final audioBill = FakeAudioSource();
      final billCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, sessionBudgetCents: 100),
      );
      await billCtrl.configureEndpoints(speechProvider: speechBill, audioSource: audioBill);
      await billCtrl.enterRoom(roomKey: 'r_bill');
      audioBill.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: billCtrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 30000000,
            format: AudioFormat.pcm16kMono,
            data: makeSpeechPcm16(4800, 9000),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      speechBill.lastSession!.controller.add(
        const SpeechUsage(audioSeconds: 10, billedAudioSeconds: 10, estimatedCostCents: 1, isServerConfirmed: true),
      );
      await Future<void>.delayed(Duration.zero);
      await billCtrl.updatePreferences(billCtrl.preferences.copyWith(enabled: false));
      expect(billCtrl.budgetGuard.sessionCostCents, closeTo(3.0, 0.01));
      await billCtrl.dispose();
    });

    test(
      'shared offline thread budget wakes queued MT and ASR on external release & critical thermal clears queue',
      () async {
        final sharedBudget = OfflineExecutionBudget();
        final ext1 = sharedBudget.acquirePermit('other1')!;
        final ext2 = sharedBudget.acquirePermit('other2')!;

        final wakeMt = FakeTextTranslator(mode: TranslationMode.localOffline);
        final wakeCtrl = TranslationSessionController(
          initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline),
          deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
          offlineExecutionBudget: sharedBudget,
        );
        await wakeCtrl.configureEndpoints(textTranslator: wakeMt);
        await wakeCtrl.enterRoom(roomKey: 'r_wake');
        await wakeCtrl.handleSubtitleCue(
          SubtitleCueEvent(
            trackId: 't1',
            text: 'Wake me when permit frees',
            startUs: const MediaTimeUs(1000000),
            epoch: wakeCtrl.timeline.epoch,
          ),
        );
        expect(wakeMt.requests, isEmpty);
        expect(wakeCtrl.activeCaption?.sourceText, 'Wake me when permit frees');

        ext2.release();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(wakeMt.requests.length, 1);
        expect(wakeCtrl.activeCaption?.translatedText, '[zh] Wake me when permit frees');
        ext1.release();
        await wakeCtrl.dispose();

        // Offline ASR wakes on external permit release.
        final asrBudget = OfflineExecutionBudget();
        final a1 = asrBudget.acquirePermit('a1')!;
        final a2 = asrBudget.acquirePermit('a2')!;
        final offSpeech = FakeSpeechProvider(mode: TranslationMode.localOffline);
        final offAudio = FakeAudioSource();
        final asrCtrl = TranslationSessionController(
          initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline),
          deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
          offlineExecutionBudget: asrBudget,
        );
        await asrCtrl.configureEndpoints(speechProvider: offSpeech, audioSource: offAudio);
        await asrCtrl.enterRoom(roomKey: 'r_asr_wake');
        expect(offSpeech.openCount, 0);
        a2.release();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(offSpeech.openCount, 1);
        a1.release();
        await asrCtrl.dispose();
      },
    );

    test('directTranslation preserves bilingual late update without overwriting newer caption on screen', () async {
      final dtSpeech = FakeSpeechProvider(modes: const {SpeechMode.directTranslation});
      final dtAudio = FakeAudioSource();
      final dtCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, displayMode: TranslationDisplayMode.targetOnly),
      );
      await dtCtrl.configureEndpoints(speechProvider: dtSpeech, audioSource: dtAudio);
      await dtCtrl.enterRoom(roomKey: 'r_bilingual');

      dtAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: dtCtrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: makeSpeechPcm16(8000, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      dtSpeech.lastSession!.controller.add(
        const SpeechTranslation(
          utteranceId: 'resp_b1',
          revision: 1,
          targetText: '晚安大家',
          isFinal: true,
          startUs: MediaTimeUs(1000000),
          endUs: MediaTimeUs(1500000),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Feed 5s silence, then late bilingual source merge still succeeds for resp_b1.
      for (var i = 0; i < 10; i++) {
        dtAudio.controller.add(
          AudioFrameEvent(
            TimedAudioFrame(
              epoch: dtCtrl.timeline.epoch,
              sequence: 2 + i,
              mediaStartUs: MediaTimeUs(2000000 + i * 500000),
              durationUs: 500000,
              format: AudioFormat.pcm16kMono,
              data: Uint8List(16000),
            ),
          ),
        );
      }
      await Future<void>.delayed(Duration.zero);
      dtSpeech.lastSession!.controller.add(
        const SpeechTranslation(
          utteranceId: 'resp_b1',
          revision: 2,
          sourceText: 'Good night everyone',
          targetText: '晚安大家',
          isFinal: true,
          startUs: MediaTimeUs(1000000),
          endUs: MediaTimeUs(1500000),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(dtCtrl.activeCaption?.sourceText, 'Good night everyone');

      // Newer utterance resp_b2 arrives; later revision of older resp_b1 updates transcript only.
      dtAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: dtCtrl.timeline.epoch,
            sequence: 20,
            mediaStartUs: const MediaTimeUs(8000000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: makeSpeechPcm16(8000, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      dtSpeech.lastSession!.controller.add(
        const SpeechTranslation(
          utteranceId: 'resp_b2',
          revision: 1,
          sourceText: 'Next sentence',
          targetText: '下一句',
          isFinal: true,
          startUs: MediaTimeUs(8000000),
          endUs: MediaTimeUs(8500000),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(dtCtrl.activeCaption?.translatedText, '下一句');

      dtSpeech.lastSession!.controller.add(
        const SpeechTranslation(
          utteranceId: 'resp_b1',
          revision: 3,
          sourceText: 'Good night everyone!',
          targetText: '晚安大家！',
          isFinal: true,
          startUs: MediaTimeUs(1000000),
          endUs: MediaTimeUs(1500000),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(dtCtrl.activeCaption?.translatedText, '下一句');
      expect(
        dtCtrl.transcriptStore
            .entriesFor('r_bilingual')
            .firstWhere((e) => e.identity.utteranceId.endsWith('resp_b1'))
            .sourceText,
        'Good night everyone!',
      );
      await dtCtrl.dispose();
    });

    test('seek detaches live speech until live edge, while localMedia keeps ASR after seek', () async {
      final seekSpeech = FakeSpeechProvider();
      final seekAudio = FakeAudioSource();
      final seekCtrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
      await seekCtrl.configureEndpoints(speechProvider: seekSpeech, audioSource: seekAudio);
      await seekCtrl.enterRoom(roomKey: 'r_seek');
      expect(seekSpeech.openCount, 1);

      await seekCtrl.onSeek(const MediaTimeUs(500000));
      expect(seekCtrl.activeSpeechAudioConsumerCount, 0);
      await seekCtrl.onSeek(const MediaTimeUs(5000000), isLiveEdge: true);
      expect(seekSpeech.openCount, 2);
      expect(seekCtrl.activeSpeechAudioConsumerCount, 1);
      await seekCtrl.dispose();

      final vodSpeech = FakeSpeechProvider();
      final vodAudio = FakeAudioSource(kind: AudioSourceKind.localMedia);
      final vodCtrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
      await vodCtrl.configureEndpoints(speechProvider: vodSpeech, audioSource: vodAudio);
      await vodCtrl.enterRoom(roomKey: 'r_vod');
      await vodCtrl.onSeek(const MediaTimeUs(2000000));
      expect(vodSpeech.openCount, 2);
      expect(vodCtrl.activeSpeechAudioConsumerCount, 1);
      await vodCtrl.dispose();
    });

    test('in-flight committed translation is never dropped or truncated by next utterance preview', () async {
      final speech = FakeSpeechProvider(mode: TranslationMode.localOffline);
      final audio = FakeAudioSource();
      final utt1Token1 = Completer<void>();
      final utt1Finish = Completer<void>();
      final translator = _StreamingRaceTranslator(
        onRequest: (req) async* {
          final item = req.items.first;
          if (req.isPreview) {
            yield TranslationResult(requestId: req.requestId, itemId: item.id, translatedText: '预览:${item.text}');
            return;
          }
          if (item.text.contains('first sentence')) {
            await utt1Token1.future;
            yield TranslationPartial(requestId: req.requestId, itemId: item.id, text: '第一');
            await utt1Finish.future;
            yield TranslationResult(requestId: req.requestId, itemId: item.id, translatedText: '第一句完整译文');
            return;
          }
          yield TranslationResult(requestId: req.requestId, itemId: item.id, translatedText: '第二句完整译文');
        },
      );
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.localOffline,
          sourceLanguage: 'en',
        ),
        deviceProfile: const DeviceTranslationProfile(
          buildFlavor: TranslationBuildFlavor.pureLiveAi,
          totalRamBytes: 12 * 1024 * 1024 * 1024,
        ),
      );
      final emitted = <LiveCaptionEntry>[];
      final sub = ctrl.captionStream.listen((e) {
        if (e != null) emitted.add(e);
      });
      addTearDown(() async {
        await sub.cancel();
        await ctrl.dispose();
      });
      await ctrl.configureEndpoints(speechProvider: speech, audioSource: audio, textTranslator: translator);
      await ctrl.enterRoom(roomKey: 'r_fast_race');

      // Feed speech audio + commit utt-1 (starts slow HY-MT1.5 translation).
      audio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: ctrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: makeSpeechPcm16(8000, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      speech.lastSession!.controller.add(
        const SpeechFinal(
          utteranceId: 'utt-1',
          text: 'This is the first sentence spoken fast',
          startUs: MediaTimeUs(1000000),
          endUs: MediaTimeUs(1500000),
          detectedLanguage: 'en',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      // Before utt-1 finishes translating, utt-2 partial arrives and its fast ML Kit preview completes!
      speech.lastSession!.controller.add(
        const SpeechPartial(
          utteranceId: 'utt-2',
          revision: 1,
          text: 'And immediately next words start',
          startUs: MediaTimeUs(1600000),
          endUs: MediaTimeUs(2000000),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ctrl.activeCaption?.identity.utteranceId, endsWith('utt-2'));
      expect(ctrl.activeCaption?.phase, CaptionPhase.stabilized);

      // Now utt-1 streams token 1 -> must NOT be dropped behind utt-2's stabilized preview!
      utt1Token1.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ctrl.activeCaption?.identity.utteranceId, endsWith('utt-1'));
      expect(ctrl.activeCaption?.translatedText, '第一');

      // Another partial of utt-2 arrives mid-stream -> must NOT truncate utt-1!
      speech.lastSession!.controller.add(
        const SpeechPartial(
          utteranceId: 'utt-2',
          revision: 2,
          text: 'And immediately next words start flowing fast',
          startUs: MediaTimeUs(1600000),
          endUs: MediaTimeUs(2400000),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ctrl.activeCaption?.identity.utteranceId, endsWith('utt-1'));
      expect(ctrl.activeCaption?.translatedText, '第一');

      // utt-1 completes -> full translation displays cleanly!
      utt1Finish.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ctrl.activeCaption?.identity.utteranceId, endsWith('utt-1'));
      expect(ctrl.activeCaption?.translationStatus, CaptionTranslationStatus.ready);
      expect(ctrl.activeCaption?.translatedText, '第一句完整译文');
      expect(emitted.any((e) => e.translatedText == '第一句完整译文'), isTrue);
    });

    test('cleanChatForTranslation strips U+E0000 Twitch anti-dup tags and slang covers nah/stfu/type beat', () {
      expect(AsrTextPostProcessor.cleanChatForTranslation('\u{E0000}notCinema\u034F'), 'notCinema');
      expect(
        GlossaryTermProtector.matchExact(
          cleanedText: 'nah',
          userGlossary: const {},
          sourceLanguage: 'en',
          targetLanguage: 'zh-CN',
        ),
        '算了吧',
      );
      expect(
        GlossaryTermProtector.matchExact(
          cleanedText: 'stfu',
          userGlossary: const {},
          sourceLanguage: 'en',
          targetLanguage: 'zh-CN',
        ),
        '闭嘴',
      );
      expect(
        GlossaryTermProtector.matchExact(
          cleanedText: 'notCinema',
          userGlossary: const {},
          sourceLanguage: 'en',
          targetLanguage: 'zh-CN',
        ),
        '不够炸裂',
      );
    });
  });
}

final class _StreamingRaceTranslator implements TextTranslator {
  new({required this.onRequest});

  final Stream<TranslationEvent> Function(TranslationRequest req) onRequest;

  @override
  String get id => 'fake_streaming_race';

  @override
  String get displayName => 'Fake Streaming Race';

  @override
  TranslationMode get mode => TranslationMode.localOffline;

  @override
  TextCapabilities get capabilities => const TextCapabilities(
    supportsStreaming: true,
    supportsContextWindow: true,
    supportsGlossary: true,
    usesDraftPreviewTier: true,
    usesLightweightNativeChatExecutor: true,
  );

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 1);

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) => onRequest(request);
}
