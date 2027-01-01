import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

const _device = DeviceTranslationProfile(buildFlavor: TranslationBuildFlavor.pureLiveAi);
const _offline = TranslationPreferences(
  enabled: true,
  mode: TranslationMode.localOffline,
  translateVisibleChat: true,
  inputSource: TranslationInputSource.speechOnly,
);

final class _SpeechHarness {
  new(TranslationLatencyProfile profile, {TranslationMode mode = TranslationMode.localOffline, TextCapabilities? caps})
    : speech = FakeSpeechProvider(mode: mode),
      translator = FakeTextTranslator(mode: mode, capabilitiesOverride: caps) {
    controller = TranslationSessionController(
      initialPreferences: _offline.copyWith(latencyProfile: profile, mode: mode),
      deviceProfile: _device,
      monotonicClockUs: () => nowMs * 1000,
    );
  }

  final FakeSpeechProvider speech;
  final FakeTextTranslator translator;
  final audio = FakeAudioSource();
  late final TranslationSessionController controller;
  int nowMs = 0;
  int revision = 0;

  Future<void> start() async {
    addTearDown(audio.close);
    addTearDown(controller.dispose);
    await controller.configureEndpoints(textTranslator: translator, speechProvider: speech, audioSource: audio);
    await controller.enterRoom(roomKey: 'live');
  }

  Future<void> partial(String text, int atMs) async {
    nowMs = atMs;
    speech.lastSession!.controller.add(SpeechPartial(utteranceId: 'line', text: text, revision: ++revision));
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> finish(String text) async {
    speech.lastSession!.controller.add(SpeechFinal(utteranceId: 'line', text: text));
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('portable latency preferences default safely and survive import and export', () {
    for (final raw in <TranslationJson>[
      {},
      {'translationLatencyProfile': 'unknown', 'translationShowLatencyHud': 0},
      {'translationLatencyProfile': <String>[], 'translationShowLatencyHud': 'false'},
    ]) {
      final prefs = TranslationPreferences.fromPortableJson(raw);
      expect(prefs.latencyProfile, TranslationLatencyProfile.ultraLow);
      expect(prefs.showLatencyHud, isTrue);
    }
    for (final profile in TranslationLatencyProfile.values) {
      final prefs = _offline.copyWith(latencyProfile: profile, showLatencyHud: false).copyWith(enabled: false);
      final safe = TranslationSyncIsolation.sanitizeForExport(prefs.toPortableJson());
      expect(safe['translationLatencyProfile'], profile.name);
      expect(safe['translationShowLatencyHud'], isFalse);
      final restored = TranslationPreferences.fromPortableJson(TranslationSyncIsolation.sanitizeForImport(safe));
      expect(restored.latencyProfile, profile);
      expect(restored.showLatencyHud, isFalse);
    }
  });

  test('all nine chat windows follow live mode and profile changes', () async {
    final ctrl = TranslationSessionController();
    addTearDown(ctrl.dispose);
    const windows = {
      TranslationMode.localOffline: [0, 35, 100],
      TranslationMode.companion: [45, 100, 160],
      TranslationMode.cloudByok: [70, 150, 220],
    };
    for (final mode in TranslationMode.values) {
      for (final profile in TranslationLatencyProfile.values) {
        await ctrl.updatePreferences(ctrl.preferences.copyWith(mode: mode, latencyProfile: profile));
        expect(ctrl.messageBatcher.batchWindowResolver!().inMilliseconds, windows[mode]![profile.index]);
      }
    }
  });

  test('EWMA includes zero samples and classifies fast paths independently of the clock', () {
    final stats = TranslationTimingStats();
    final ctrl = TranslationSessionController(timingStats: stats);
    addTearDown(ctrl.dispose);
    expect(ctrl.lastTranslateLatencyMs, isNull);
    expect(ctrl.avgTranslateLatencyMs, isNull);
    ctrl.recordLatencySample(100, fastPath: false);
    expect(ctrl.avgTranslateLatencyMs, 100);
    ctrl.recordLatencySample(0, fastPath: true);
    expect(ctrl.avgTranslateLatencyMs, 80);
    stats.recordLatencySample(0, fastPath: false);
    expect(ctrl.avgTranslateLatencyMs, 64);
    expect(ctrl.lastTranslateLatencyMs, 0);
    expect(ctrl.fastPathHitCount, 1);
    expect(ctrl.totalTranslatedCount, 3);
  });

  group('MessageBatcher', () {
    const auth = TranslationAuthorization(
      effectiveCaption: false,
      effectiveSuperChat: true,
      effectiveVisibleChat: true,
      effectiveSpeech: false,
    );
    late MessageTranslationStore store;
    late MessageBatcher batcher;
    late FakeTextTranslator translator;
    late List<(int, bool)> timings;
    late List<String> lookups;

    setUp(() {
      store = MessageTranslationStore();
      timings = [];
      lookups = [];
      translator = FakeTextTranslator();
      batcher = MessageBatcher(
        store: store,
        batchWindow: const Duration(days: 1),
        batchWindowResolver: () => Duration.zero,
        instantResolver: (text, target) {
          lookups.add('$text/$target');
          return switch (text) {
            '8888' => '鼓掌',
            'www' => '哈哈哈',
            '!cmd' => '',
            _ => null,
          };
        },
        onTranslationTiming: (ms, {required fastPath}) => timings.add((ms, fastPath)),
      );
      addTearDown(store.dispose);
      addTearDown(batcher.dispose);
    });

    Future<bool> enqueue(String text, {String id = 'a', bool authorized = true, bool priority = false}) =>
        batcher.enqueue(
          message: TranslatableChatMessage(
            kind: priority ? TranslatableChatKind.superChat : TranslatableChatKind.text,
            plainText: text,
          ),
          presentationId: id,
          roomKey: 'live',
          epoch: const TranslationEpoch(),
          authorization: authorized ? auth : TranslationAuthorization.none,
          translator: translator,
          targetLanguage: 'zh-CN',
        );

    test('resolves slang synchronously before generic filtering and drops commands without emitting', () async {
      final result = enqueue('8888');
      expect(store.lookup('live', 'a')?.translatedText, '鼓掌');
      expect(timings, [(0, true)]);
      expect(await result, isFalse);
      expect(await enqueue('www', priority: true, id: 'b'), isFalse);
      expect(store.lookup('live', 'b')?.isSuperChat, isTrue);
      expect(await enqueue('!cmd', id: 'skip'), isFalse);
      expect(await enqueue('www', authorized: false, id: 'disabled'), isFalse);
      expect(lookups, ['8888/zh-CN', 'www/zh-CN', '!cmd/zh-CN']);
      expect(store.snapshotForRoom('live').length, 2);
      expect(timings, [(0, true), (0, true)]);
      expect(batcher.pendingCount, 0);
      expect(translator.requests, isEmpty);
    });

    test('same-turn misses coalesce in one microtask, then use the timed sidecar cache', () async {
      final first = enqueue('hello');
      final second = enqueue('world', id: 'b');
      expect(translator.requests, isEmpty);
      await Future<void>.microtask(() {});
      expect(translator.requests.single.items, hasLength(2));
      await Future.wait([first, second]);
      await Future<void>.delayed(Duration.zero);
      expect(store.lookup('live', 'b')?.translatedText, '[zh] world');
      expect(timings.single.$1, isNonNegative);
      expect(timings.single.$2, isFalse);
      final cached = enqueue('hello', id: 'c');
      expect(store.lookup('live', 'c')?.translatedText, '[zh] hello');
      expect(await cached, isFalse);
      expect(timings.last, (0, true));
      expect(translator.requests, hasLength(1));
    });

    test('disable fences queued microtasks and cancelled provider results', () async {
      final queued = enqueue('queued');
      batcher.suspendAndClear();
      await queued;
      expect(translator.requests, isEmpty);
      final gate = translator.translateGate = Completer<void>();
      await enqueue('cancel me');
      await Future<void>.delayed(Duration.zero);
      expect(batcher.activeInFlightCount, 1);
      batcher.suspendAndClear();
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(timings, isEmpty);
      expect(store.snapshotForRoom('live'), isEmpty);
    });
  });

  test('session counts chat and caption paths and keeps offline resolution out of the cloud', () async {
    final translator = FakeTextTranslator(mode: TranslationMode.localOffline);
    final ctrl = TranslationSessionController(
      initialPreferences: _offline.copyWith(inputSource: TranslationInputSource.existingSubtitleOnly),
      deviceProfile: _device,
      instantResolver: (text, target) => text == 'gg' ? '好局' : null,
    );
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(textTranslator: translator, subtitleSource: FakeSubtitleSource());
    await ctrl.enterRoom(roomKey: 'room');
    const chat = TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'gg');
    final hit = ctrl.handleChatMessage(chat, '1');
    expect(ctrl.messageStore.lookup('room', '1')?.translatedText, '好局');
    expect(ctrl.fastPathHitCount, 1);
    await hit;
    await ctrl.handleChatMessage(const TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'wow'), '2');
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.totalTranslatedCount, 2);
    expect(ctrl.fastPathHitCount, 1);

    Future<void> cue(String text, int seconds) => ctrl.handleSubtitleCue(
      SubtitleCueEvent(epoch: ctrl.timeline.epoch, trackId: 't1', text: text, startUs: MediaTimeUs(seconds * 1000000)),
    );
    await cue('gg', 1);
    expect(ctrl.activeCaption?.translatedText, '好局');
    await cue('fresh caption', 5);
    expect(ctrl.activeCaption?.translatedText, '[zh] fresh caption');
    await cue('fresh caption', 15);
    expect(ctrl.lastTranslateLatencyMs, 0);
    expect(ctrl.totalTranslatedCount, 5);
    expect(ctrl.fastPathHitCount, 3);
    expect(translator.requests, hasLength(2));

    await ctrl.updatePreferences(ctrl.preferences.copyWith(mode: TranslationMode.cloudByok));
    final cloud = FakeTextTranslator();
    await ctrl.configureEndpoints(textTranslator: cloud);
    await ctrl.handleChatMessage(chat, '3');
    await ctrl.messageBatcher.flush();
    expect(cloud.requests, hasLength(1));
    expect(ctrl.messageStore.lookup('room', '3')?.translatedText, '[zh] gg');
  });

  for (final (profile, interval) in [
    (TranslationLatencyProfile.ultraLow, 160),
    (TranslationLatencyProfile.balanced, 350),
  ]) {
    test('${profile.name} previews three changed characters and reuses an exact final', () async {
      final h = _SpeechHarness(profile);
      await h.start();
      final ctrl = h.controller;
      await h.partial('hi', 0);
      expect(h.translator.requests, isEmpty);
      await h.partial('hey', 1);
      expect(h.translator.requests.single.isPreview, isTrue);
      expect(ctrl.activeCaption?.translatedText, '[zh] hey');
      expect(ctrl.activeCaption?.stableSourcePrefix, isEmpty);
      expect(ctrl.activeCaption?.translationStatus, CaptionTranslationStatus.preview);
      await h.partial('hey there', interval ~/ 2);
      expect(h.translator.requests, hasLength(1));
      expect(ctrl.activeCaption?.translatedText, '[zh] hey');
      expect(ctrl.activeCaption?.sourceText, 'hey there');
      expect(ctrl.activeCaption?.stableSourcePrefix, 'hey');
      await h.partial('hey there!', interval + 1);
      expect(h.translator.requests.last.items.single.text, 'hey there!');
      expect(ctrl.activeCaption?.translatedText, '[zh] hey there!');
      await h.partial('hey there!!', 2 * interval + 1);
      expect(h.translator.requests, hasLength(2));
      await h.finish('hey there!');
      expect(ctrl.activeCaption?.phase, CaptionPhase.committed);
      expect(ctrl.activeCaption?.translationStatus, CaptionTranslationStatus.ready);
      expect(ctrl.latencyMetrics.previewReuseHits, 1);
      expect(ctrl.lastTranslateLatencyMs, 0);
      expect(ctrl.fastPathHitCount, 1);
      expect(ctrl.totalTranslatedCount, 3);
      expect(h.translator.requests, hasLength(2));
    });
  }

  test('the latest throttled hypothesis translates without another ASR event', () async {
    final h = _SpeechHarness(TranslationLatencyProfile.ultraLow);
    await h.start();
    await h.partial('start', 0);
    final translated = h.controller.captionStream.firstWhere((e) => e?.translatedText == '[zh] start two');
    h.speech.lastSession!.controller
      ..add(const SpeechPartial(utteranceId: 'line', text: 'start one', revision: 2))
      ..add(const SpeechPartial(utteranceId: 'line', text: 'start two', revision: 3));
    await translated;
    expect(h.translator.requests.map((r) => r.items.single.text), ['start', 'start two']);
    expect(h.controller.transcriptStore.entriesFor('live'), isEmpty);
  });

  test('source-only speech and disabled sessions never dispatch speculation', () async {
    final h = _SpeechHarness(TranslationLatencyProfile.ultraLow);
    await h.start();
    final ctrl = h.controller;
    await ctrl.updatePreferences(ctrl.preferences.copyWith(displayMode: TranslationDisplayMode.sourceOnly));
    await h.partial('hello', 0);
    await h.partial('hello world', 200);
    expect(ctrl.activeCaption?.translatedText, isNull);
    expect(h.translator.requests, isEmpty);
    await ctrl.updatePreferences(ctrl.preferences.copyWith(displayMode: TranslationDisplayMode.bilingual));
    await h.partial('hello world today', 300);
    await h.partial('hello world today again', 305);
    await ctrl.updatePreferences(ctrl.preferences.copyWith(enabled: false));
    expect(ctrl.activeCaption, isNull);
    expect(h.translator.requests, hasLength(1));
  });

  test('accurate waits for LocalAgreement and 700 ms of stable prefix growth', () async {
    final h = _SpeechHarness(TranslationLatencyProfile.accurate);
    await h.start();
    await h.partial('hello', 0);
    expect(h.translator.requests, isEmpty);
    await h.partial('hello world', 100);
    expect(h.translator.requests.single.items.single.text, 'hello');
    await h.partial('hello world today', 799);
    expect(h.translator.requests, hasLength(1));
    await h.partial('hello world today again', 800);
    expect(h.translator.requests.last.items.single.text, 'hello world today');
    expect(h.controller.activeCaption?.unstableSourceTail, 'again');
    expect(h.controller.activeCaption?.sourceText, 'hello world today again');
  });

  for (final mode in TranslationMode.values) {
    test('${mode.name} defers regular chat until speech completes but lets SuperChat through', () async {
      final offline = mode == TranslationMode.localOffline;
      final caps = offline ? const TextCapabilities(usesLightweightNativeChatExecutor: true) : null;
      final h = _SpeechHarness(TranslationLatencyProfile.ultraLow, mode: mode, caps: caps);
      await h.start();
      final gate = h.translator.translateGate = Completer<void>();
      if (offline) {
        await h.partial('The match is starting', 0);
      } else {
        await h.finish('The match is starting');
      }
      expect(h.controller.hasActiveSpeechTranslationWork, isTrue);
      h.translator.translateGate = null;

      const chat = TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: 'Regular message');
      const paid = TranslatableChatMessage(kind: TranslatableChatKind.superChat, plainText: 'Paid message');
      await h.controller.handleChatMessage(chat, 'chat');
      await h.controller.messageBatcher.flush();
      await h.controller.handleChatMessage(paid, 'paid');
      expect(h.translator.requests, hasLength(2));
      expect(h.translator.requests.last.isSuperChat, isTrue);
      expect(h.controller.messageBatcher.pendingCount, 1);

      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(h.translator.requests.last.isChat, isTrue);
      expect(h.controller.messageBatcher.pendingCount, 0);
    });
  }

  test('a slow preview preserves newer source text and a final wins over pending speculation', () async {
    final h = _SpeechHarness(TranslationLatencyProfile.ultraLow);
    await h.start();
    final gate = h.translator.translateGate = Completer<void>();
    await h.partial('hello', 0);
    await h.partial('hello world', 50);
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(h.controller.activeCaption?.sourceText, 'hello world');
    expect(h.controller.activeCaption?.translatedText, '[zh] hello');
    final pending = h.translator.translateGate = Completer<void>();
    await h.partial('hello world today', 160);
    await h.finish('hello world today!');
    pending.complete();
    await Future<void>.delayed(Duration.zero);
    expect(h.controller.activeCaption?.phase, CaptionPhase.committed);
    expect(h.controller.activeCaption?.translatedText, '[zh] hello world today!');
    expect(h.controller.transcriptStore.entriesFor('live'), hasLength(1));
  });

  test('profile change reopens offline speech once and thermal limits suppress previews', () async {
    final h = _SpeechHarness(TranslationLatencyProfile.ultraLow);
    await h.start();
    final ctrl = h.controller;
    final initial = h.speech.lastSession!;
    await ctrl.updatePreferences(ctrl.preferences.copyWith(showLatencyHud: false));
    expect(h.speech.lastSession, same(initial));
    await ctrl.updatePreferences(ctrl.preferences.copyWith(latencyProfile: TranslationLatencyProfile.balanced));
    expect(initial.cancelled, isTrue);
    expect(h.speech.openCount, 2);
    await ctrl.reportOfflineTelemetry(thermalSeverity: ThermalSeverity.serious);
    await h.partial('hello', 0);
    await h.partial('hello world', 500);
    expect(h.translator.requests, isEmpty);
    await h.finish('hello world');
    expect(h.translator.requests.single.isPreview, isFalse);
  });
}
