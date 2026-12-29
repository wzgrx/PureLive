import 'dart:async';
import 'dart:convert';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  test('portable caption and chat fields round-trip, excluding the local font', () {
    const defaults = TranslationPreferences();
    final prefs = defaults.copyWith(
      landscapeDisplayMode: TranslationDisplayMode.targetOnly,
      chatDisplayMode: TranslationDisplayMode.sourceOnly,
      danmakuDisplayMode: TranslationDisplayMode.bilingual,
      chatTargetOnTop: true,
      targetTextColor: 0xFF112233,
      sourceTextColor: 0xFF334455,
      scrimColor: 0xAA665544,
      strokeColor: 0xFFAABBCC,
      strokeWidth: 3.5,
      glowEnabled: true,
      glowColor: 0xFF010203,
      glowRadius: 20,
      fontFamily: 'custom',
      fontWeightIndex: 2,
      captionMaxLines: 4,
      captionHoldSeconds: 0,
      captionHorizontalAlign: 'right',
      captionCornerRadius: 15,
    );
    final portable = prefs.toPortableJson();
    expect(TranslationSyncIsolation.portableKeys, containsAll(portable.keys));
    const pathKey = 'translationCustomFontPath';
    expect(TranslationSyncIsolation.blockedKeys, contains(pathKey));
    final raw = {...portable, pathKey: 'private.ttf'};
    expect(TranslationSyncIsolation.sanitizeForExport(raw, includeSensitiveBackup: true), portable);
    expect(TranslationSyncIsolation.sanitizeForImport(raw), portable);
    final restored = TranslationPreferences.fromPortableJson(jsonDecode(jsonEncode(raw)) as TranslationJson);
    expect(restored.toPortableJson(), portable);
    expect(restored.copyWith(clearLandscapeDisplayMode: true).landscapeDisplayMode, isNull);
    expect(defaults.toPortableJson()['translationLandscapeDisplayMode'], 'follow');
    expect(TranslationPreferences.fromPortableJson(defaults.toPortableJson()).landscapeDisplayMode, isNull);
    expect(defaults.captionHoldSeconds, 6);
    expect(defaults.danmakuDisplayMode, TranslationDisplayMode.sourceOnly);
    expect(defaults.toPortableJson().containsKey('translationLandscapeCaptionTargetOnTop'), isFalse);
    expect(defaults.toPortableJson().containsKey('translationDanmakuTargetOnTop'), isFalse);
    expect(defaults.effectiveLandscapeCaptionTargetOnTop, isTrue);
    expect(defaults.effectiveDanmakuTargetOnTop, isFalse);

    final withZones = prefs.copyWith(landscapeCaptionTargetOnTop: false, danmakuTargetOnTop: false);
    final zoneJson = withZones.toPortableJson();
    expect(zoneJson['translationLandscapeCaptionTargetOnTop'], isFalse);
    expect(zoneJson['translationDanmakuTargetOnTop'], isFalse);
    expect(TranslationSyncIsolation.portableKeys, containsAll(zoneJson.keys));
    final zoneRestored = TranslationPreferences.fromPortableJson(jsonDecode(jsonEncode(zoneJson)) as TranslationJson);
    expect(zoneRestored.landscapeCaptionTargetOnTop, isFalse);
    expect(zoneRestored.danmakuTargetOnTop, isFalse);
    expect(zoneRestored.copyWith(clearLandscapeCaptionTargetOnTop: true).landscapeCaptionTargetOnTop, isNull);
    expect(zoneRestored.copyWith(clearDanmakuTargetOnTop: true).danmakuTargetOnTop, isNull);
    final badTypes = TranslationPreferences.fromPortableJson({
      'translationLandscapeCaptionTargetOnTop': 'yes',
      'translationDanmakuTargetOnTop': 123,
    });
    expect(badTypes.landscapeCaptionTargetOnTop, isNull);
    expect(badTypes.danmakuTargetOnTop, isNull);
  });

  test('MessageBatcher settles dropped/overflow/untranslated IDs cleanly without 27s lock', () async {
    final store = MessageTranslationStore();
    addTearDown(store.dispose);
    final settled = <(List<String>, String)>[];
    final batcher = MessageBatcher(
      store: store,
      maxPendingChat: 2,
      batchWindow: const Duration(milliseconds: 500),
      onItemsSettledWithoutTranslation: (ids, reason) => settled.add((ids, reason)),
    );
    addTearDown(batcher.dispose);

    final fake = FakeTextTranslator();
    const epoch = TranslationEpoch(sessionGeneration: 1);
    const auth = TranslationAuthorization(
      effectiveCaption: true,
      effectiveSuperChat: true,
      effectiveVisibleChat: true,
      effectiveSpeech: false,
    );
    for (var i = 1; i <= 3; i++) {
      await batcher.enqueue(
        message: TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'hello world $i'),
        presentationId: 'p$i',
        roomKey: 'r1',
        epoch: epoch,
        authorization: auth,
        translator: fake,
        targetLanguage: 'zh-CN',
      );
    }
    expect(settled.any((e) => e.$1.contains('p1') && e.$2 == 'overflow'), isTrue);
  });

  test('lightweight native chat executor bypasses heavy offline LLM permit contention', () async {
    final budget = OfflineExecutionBudget();
    final hold1 = budget.acquirePermit('asr')!;
    final hold2 = budget.acquirePermit('hymt')!;
    final lightweightMt = FakeTextTranslator(
      mode: TranslationMode.localOffline,
      capabilitiesOverride: const TextCapabilities(usesLightweightNativeChatExecutor: true),
    );
    final ctrl = TranslationSessionController(
      initialPreferences: const TranslationPreferences(
        enabled: true,
        mode: TranslationMode.localOffline,
        translateVisibleChat: true,
      ),
      deviceProfile: const DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi),
      offlineExecutionBudget: budget,
    );
    addTearDown(() async {
      hold1.release();
      hold2.release();
      await ctrl.dispose();
    });
    await ctrl.configureEndpoints(textTranslator: lightweightMt);
    await ctrl.enterRoom(roomKey: 'xqc_burst');

    await ctrl.handleChatMessage(
      const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'insane play chat'),
      'chat-fast-1',
    );
    await ctrl.messageBatcher.flush();
    expect(ctrl.messageStore.lookup('xqc_burst', 'chat-fast-1')?.translatedText, '[zh] insane play chat');
  });

  test('copy and sync normalize invalid caption settings consistently', () {
    const invalid = TranslationPreferences(
      strokeWidth: 9,
      glowRadius: -3,
      fontWeightIndex: 4,
      captionMaxLines: 1,
      captionHoldSeconds: 99,
      captionCornerRadius: -1,
      fontFamily: 'device.ttf',
      captionHorizontalAlign: 'top',
      sourceTextColor: -1,
    );
    final normalized = invalid.copyWith();
    expect(normalized.strokeWidth, 6);
    expect(normalized.glowRadius, 0);
    expect(normalized.fontWeightIndex, 2);
    expect(normalized.captionMaxLines, 2);
    expect(normalized.captionHoldSeconds, 15);
    expect(normalized.captionCornerRadius, 0);
    expect(normalized.fontFamily, '');
    expect(normalized.captionHorizontalAlign, 'center');
    expect(normalized.sourceTextColor, 0);
    expect(
      TranslationPreferences.fromPortableJson(invalid.toPortableJson()).toPortableJson(),
      normalized.toPortableJson(),
    );
  });

  test('speech cleanup preserves mixed case, acronyms, contractions and sentence boundaries', () {
    const clean = AsrTextPostProcessor.cleanSpeechText;
    expect(
      clean("I'M FROM THE THE USA. I'LL USE THE GPU! I'VE SAID I'D PLAY"),
      "I'm from the USA. I'll use the GPU! I've said I'd play",
    );
    expect(clean('  iPhone   and OpenAI  '), 'iPhone and OpenAI');
    expect(clean('i i'), 'I');
    expect(clean('the the'), 'the');
    expect(clean('CHECK HP AND MP ON EU LAN'), 'Check HP and MP on EU LAN');
    expect(clean('ABC'), 'ABC');
    expect(clean('ABCDEFGh'), 'Abcdefgh');
    expect(clean('ABCDEFgh'), 'ABCDEFgh');
    expect(clean('你好 WORLD'), '你好 World');
  });

  test('speech cleanup keeps short emphasis and collapses stutter loops', () {
    const clean = AsrTextPostProcessor.cleanSpeechText;
    for (final phrase in ['wait wait', 'no no no', 'go go go', 'stop stop']) {
      expect(clean(phrase, isFinal: true), phrase);
    }
    expect(clean('wait wait wait wait!'), 'wait!');
    expect(clean("don't don't don't don't go"), "don't go");
    expect(clean('it it is is ready'), 'it is ready');
  });

  test('partials and finals suppress standalone fillers only', () {
    for (final grunt in ['uh', 'UM', 'Ah.', 'eh', 'hmm', 'er', 'uhh', 'umm']) {
      expect(AsrTextPostProcessor.cleanSpeechText(grunt), isEmpty);
      expect(AsrTextPostProcessor.cleanSpeechText(grunt, isFinal: true), isEmpty);
    }
    expect(AsrTextPostProcessor.cleanSpeechText('um here'), 'um here');
  });

  test('chat cleanup removes emote runs without deleting real words', () {
    expect(AsrTextPostProcessor.cleanChatForTranslation(' [笑][笑] hello   world Kappa Kappa '), 'hello world');
    expect(AsrTextPostProcessor.cleanChatForTranslation('🔥🔥 go go :hey::hey:'), 'go go');
    expect(AsrTextPostProcessor.cleanChatForTranslation('{:d_123:} 개웃기네 {:emote_ok:}'), '개웃기네');
  });

  test('pure-music micro-hallucinations are dropped on final, CJK BPE spaces collapse without hurting Korean', () {
    for (final noise in ['The.', 'A.', 'An.', 'hm.', 'mm♪', 'la♫']) {
      expect(AsrTextPostProcessor.cleanSpeechText(noise, isFinal: true), isEmpty, reason: noise);
    }
    for (final reply in ['あ', 'え', 'ん.', 'う.', 'ス.', 'あ。', 'oh!', 'ha', 'I', 'I.']) {
      expect(AsrTextPostProcessor.cleanSpeechText(reply, isFinal: true), reply);
    }
    expect(AsrTextPostProcessor.cleanSpeechText('The'), 'The');
    // SenseVoice CJK/Kana inter-char BPE spaces collapse, while Korean word spacing stays intact.
    expect(AsrTextPostProcessor.cleanSpeechText('今 天 天 气 很 好', isFinal: true), '今天天气很好');
    expect(AsrTextPostProcessor.cleanSpeechText('あ り が と う', isFinal: true), 'ありがとう');
    expect(AsrTextPostProcessor.cleanSpeechText('평소에 입으세요', isFinal: true), '평소에 입으세요');
  });

  test('new live-observed JA and KO slang terms match cleanly', () {
    expect(
      GlossaryTermProtector.matchExact(
        cleanedText: 'ㄹㅇ',
        userGlossary: const {},
        sourceLanguage: 'ko',
        targetLanguage: 'zh-CN',
      ),
      '确实是真的',
    );
    final ja = GlossaryTermProtector.protect(
      text: 'グラボが神すぎるあかん',
      userGlossary: const {},
      sourceLanguage: 'ja',
      targetLanguage: 'zh-CN',
    );
    expect(ja.tokens.values, containsAll(['显卡', '太神了', '不行了']));
    final ko = GlossaryTermProtector.protect(
      text: '개웃기네 진짜 오바다',
      userGlossary: const {},
      sourceLanguage: 'ko',
      targetLanguage: 'zh-CN',
    );
    expect(ko.tokens.values, containsAll(['笑死我了', '太夸张了']));
  });

  test('HyMtPromptBuilder never walks backward past long utterances to inject stale questions', () {
    final prompt = HyMtPromptBuilder.buildPrompt(
      sourceText: 'Nice shot.',
      targetLanguage: 'zh-CN',
      recentSentences: [
        const CommittedSentence(utteranceId: 'u1', sourceText: 'Old question?', translatedText: '老问题？'),
        CommittedSentence(utteranceId: 'u2', sourceText: 'A' * 90, translatedText: '长句'),
      ],
    );
    expect(prompt, isNot(contains('Old question?')));

    final questionPrev = HyMtPromptBuilder.buildPrompt(
      sourceText: 'Okay.',
      targetLanguage: 'zh-CN',
      recentSentences: const [CommittedSentence(utteranceId: 'u3', sourceText: 'これどうするの？', translatedText: '这怎么办？')],
    );
    expect(questionPrev, isNot(contains('これどうするの？')));
  });

  test('syncCanonicalRoomKey migrates messageStore and transcriptStore without dropping captions', () async {
    final ctrl = TranslationSessionController(
      initialPreferences: const TranslationPreferences(enabled: true, translateVisibleChat: true),
    );
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(textTranslator: FakeTextTranslator());
    await ctrl.enterRoom(roomKey: 'youtube:video123');
    await ctrl.handleChatMessage(
      const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'hello youtube'),
      'chat-1',
    );
    await ctrl.messageBatcher.flush();
    expect(ctrl.messageStore.lookup('youtube:video123', 'chat-1')?.translatedText, '[zh] hello youtube');

    ctrl.syncCanonicalRoomKey(roomKey: 'youtube:UCchannel999', streamerName: 'Al Jazeera');
    expect(ctrl.messageStore.lookup('youtube:UCchannel999', 'chat-1')?.translatedText, '[zh] hello youtube');
    expect(ctrl.messageStore.lookup('youtube:UCchannel999', 'chat-1')?.sourceText, 'hello youtube');
  });

  test('speech pipeline teardown clears uncommitted draft caption immediately', () async {
    final speech = FakeSpeechProvider();
    final audio = FakeAudioSource();
    final ctrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(speechProvider: speech, audioSource: audio);
    await ctrl.enterRoom(roomKey: 'speech-draft');
    audio.controller.add(
      AudioFrameEvent(
        TimedAudioFrame(
          epoch: ctrl.timeline.epoch,
          sequence: 1,
          mediaStartUs: const MediaTimeUs(1000000),
          durationUs: 300000,
          format: AudioFormat.pcm16kMono,
          data: makeSpeechPcm16(4800, 9000),
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    speech.lastSession!.controller.add(const SpeechPartial(utteranceId: '1', revision: 1, text: 'I'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeCaption?.sourceText, 'I');
    expect(ctrl.activeCaption?.phase, isNot(CaptionPhase.committed));

    await ctrl.onPlaybackPaused(paused: true);
    expect(ctrl.activeCaption, isNull);
  });

  test('speech fillers leave the last real caption intact and a new partial replaces it', () async {
    final speech = FakeSpeechProvider();
    final audio = FakeAudioSource();
    final ctrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(speechProvider: speech, audioSource: audio);
    await ctrl.enterRoom(roomKey: 'speech');
    Future<void> feed(int sequence) async {
      audio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: ctrl.timeline.epoch,
            sequence: sequence,
            mediaStartUs: MediaTimeUs(sequence * 1000000),
            durationUs: 300000,
            format: AudioFormat.pcm16kMono,
            data: makeSpeechPcm16(4800, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }

    final events = speech.lastSession!.controller;
    await feed(1);
    events.add(const SpeechFinal(utteranceId: '1', text: 'THE THE GPU IS READY'));
    await Future<void>.delayed(Duration.zero);
    final caption = ctrl.activeCaption;
    expect(caption?.sourceText, 'The GPU is ready');
    await feed(2);
    events
      ..add(const SpeechPartial(utteranceId: '2', revision: 1, text: 'UM'))
      ..add(const SpeechFinal(utteranceId: '2', text: 'uh'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeCaption, same(caption));
    await feed(3);
    events.add(const SpeechPartial(utteranceId: '3', revision: 1, text: 'NEXT LINE'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeCaption?.sourceText, 'Next line');
  });

  test('committed captions expire, stale timers and drafts cannot clear newer text, zero holds', () async {
    final holds = <({Timer timer, void Function() fire})>[];
    await runZoned(
      () async {
        final ctrl = TranslationSessionController(
          initialPreferences: const TranslationPreferences(
            enabled: true,
            displayMode: TranslationDisplayMode.sourceOnly,
          ),
        );
        addTearDown(ctrl.dispose);
        await ctrl.configureEndpoints(textTranslator: FakeTextTranslator());
        await ctrl.enterRoom(roomKey: 'room');
        Future<void> cue(int n, {bool isFinal = true}) => ctrl.handleSubtitleCue(
          SubtitleCueEvent(
            trackId: 't',
            text: 'Sentence $n',
            startUs: MediaTimeUs(n * 2000000),
            epoch: ctrl.timeline.epoch,
            isFinal: isFinal,
          ),
        );
        await cue(1);
        final first = holds.where((hold) => hold.timer.isActive).single;
        await cue(2);
        expect(first.timer.isActive, isFalse);
        first.fire();
        expect(ctrl.activeCaption?.sourceText, 'Sentence 2');
        holds.last.fire();
        expect(ctrl.activeCaption, isNull);
        expect(ctrl.transcriptStore.countFor('room'), 2);
        await cue(3);
        final third = holds.last;
        await cue(4, isFinal: false);
        expect(third.timer.isActive, isFalse);
        expect(ctrl.activeCaption?.phase, isNot(CaptionPhase.committed));
        await cue(5);
        await ctrl.enterRoom(roomKey: 'next');
        expect(holds.last.timer.isActive, isFalse);
        final count = holds.length;
        await ctrl.updatePreferences(ctrl.preferences.copyWith(captionHoldSeconds: 0));
        await cue(6);
        expect(holds, hasLength(count));
        expect(ctrl.activeCaption?.sourceText, 'Sentence 6');
        await ctrl.updatePreferences(ctrl.preferences.copyWith(enabled: false));
        expect(ctrl.activeCaption, isNull);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createTimer(zone, duration, callback);
          if (duration == const Duration(seconds: 6)) holds.add((timer: timer, fire: callback));
          return timer;
        },
      ),
    );
  });
}
