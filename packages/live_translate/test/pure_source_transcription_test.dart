import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  final sourceOnly = const TranslationPreferences(enabled: true).toPureSourceOnly();

  test('pure source commits ASR without a text translator or direct translation', () async {
    final speech = FakeSpeechProvider(modes: const {SpeechMode.directTranslation, SpeechMode.streamingAsr});
    final session = TranslationSessionController(initialPreferences: sourceOnly);
    addTearDown(session.dispose);
    await session.configureEndpoints(speechProvider: speech, audioSource: FakeAudioSource());
    await session.enterRoom(roomKey: 'live');
    expect(sourceOnly.isPureSourceTranscription(), isTrue);
    expect(session.snapshot.state, TranslationRuntimeState.active);
    expect(session.activeSpeechMode, SpeechMode.streamingAsr);

    speech.lastSession!.controller.add(const SpeechFinal(utteranceId: '1', text: 'First sentence'));
    await Future<void>.delayed(Duration.zero);
    expect(session.transcriptStore.entriesFor('live').single.sourceText, 'First sentence');
    expect(session.totalTranslatedCount, 0);
  });

  test('pure source never falls back to a direct-only provider', () async {
    final speech = FakeSpeechProvider(modes: const {SpeechMode.directTranslation});
    final session = TranslationSessionController(initialPreferences: sourceOnly);
    addTearDown(session.dispose);
    await session.configureEndpoints(speechProvider: speech, audioSource: FakeAudioSource());
    await session.enterRoom(roomKey: 'live');
    expect(speech.openCount, 0);
  });

  test('portrait skips text translation until bilingual landscape becomes active', () async {
    final prefs = sourceOnly.copyWith(landscapeDisplayMode: TranslationDisplayMode.bilingual);
    final session = TranslationSessionController(initialPreferences: prefs);
    addTearDown(session.dispose);
    final speech = FakeSpeechProvider();
    final text = FakeTextTranslator();
    await session.configureEndpoints(textTranslator: text, speechProvider: speech, audioSource: FakeAudioSource());
    await session.enterRoom(roomKey: 'live');
    expect(session.snapshot.activeDisplayMode, TranslationDisplayMode.bilingual);

    await session.setViewportOrientation(isLandscape: false);
    expect(prefs.isPureSourceTranscription(isLandscape: false), isTrue);
    expect(session.snapshot.activeDisplayMode, TranslationDisplayMode.sourceOnly);
    speech.lastSession!.controller.add(const SpeechFinal(utteranceId: '1', text: 'First sentence'));
    await Future<void>.delayed(Duration.zero);
    expect(session.activeCaption?.sourceText, 'First sentence');
    expect(text.requests, isEmpty);

    await session.setViewportOrientation(isLandscape: true);
    expect(session.snapshot.activeDisplayMode, TranslationDisplayMode.bilingual);
    speech.lastSession!.controller.add(const SpeechFinal(utteranceId: '2', text: 'Second sentence'));
    await Future<void>.delayed(Duration.zero);
    expect(text.requests.single.items.single.text, 'Second sentence');
    expect(session.activeCaption?.translatedText, '[zh] Second sentence');
  });

  test(
    'initialIsLandscapeViewport seeded before startup prevents directTranslation when portrait is targetOnly',
    () async {
      final prefs = sourceOnly.copyWith(displayMode: TranslationDisplayMode.targetOnly);
      final speech = FakeSpeechProvider(modes: const {SpeechMode.directTranslation, SpeechMode.streamingAsr});
      final session = TranslationSessionController(initialPreferences: prefs, initialIsLandscapeViewport: true);
      addTearDown(session.dispose);
      await session.configureEndpoints(speechProvider: speech, audioSource: FakeAudioSource());
      await session.enterRoom(roomKey: 'live');

      expect(session.snapshot.activeDisplayMode, TranslationDisplayMode.sourceOnly);
      expect(session.activeSpeechMode, SpeechMode.streamingAsr);
      speech.lastSession!.controller.add(const SpeechFinal(utteranceId: '1', text: 'Landscape pure source'));
      await Future<void>.delayed(Duration.zero);
      expect(session.activeCaption?.sourceText, 'Landscape pure source');
      expect(session.activeCaption?.translationStatus, CaptionTranslationStatus.empty);
      expect(session.totalTranslatedCount, 0);
    },
  );
}
