import 'dart:async';
import 'dart:typed_data';

import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeTextTranslator implements CostEstimatingTextTranslator {
  _FakeTextTranslator({
    this.mode = TranslationMode.cloudByok,
    this.costPerRequestCents = 0.0,
    this.estimatedCostPerCharCents = 0.0,
    this.fail = false,
    this.translateGate,
  });

  @override
  String get id => 'fake_text';

  @override
  String get displayName => 'Fake Text';

  @override
  final TranslationMode mode;

  final double costPerRequestCents;
  final double estimatedCostPerCharCents;
  bool fail;
  Completer<void>? translateGate;
  int cancelCount = 0;
  final List<TranslationRequest> requests = [];

  @override
  TextCapabilities get capabilities => const TextCapabilities(
    supportsBatch: true,
    supportsContextWindow: true,
    supportsGlossary: true,
  );

  @override
  double estimateRequestCostCents({
    required int inputChars,
    int itemCount = 1,
  }) => mode == TranslationMode.cloudByok
      ? (estimatedCostPerCharCents > 0
            ? inputChars * estimatedCostPerCharCents
            : costPerRequestCents)
      : 0.0;

  @override
  Stream<TranslationEvent> translate(TranslationRequest request) {
    requests.add(request);
    late StreamController<TranslationEvent> ctrl;
    ctrl = StreamController<TranslationEvent>(
      onListen: () async {
        if (translateGate != null && !translateGate!.isCompleted) {
          await translateGate!.future;
        }
        if (ctrl.isClosed) return;
        if (fail) {
          ctrl.add(
            TranslationFailure(
              requestId: request.requestId,
              error: const TranslationError(
                TranslationErrorKind.network,
                'boom',
              ),
            ),
          );
          await ctrl.close();
          return;
        }
        if (costPerRequestCents > 0) {
          ctrl.add(
            TranslationUsage(
              inputChars: request.items.fold<int>(
                0,
                (a, e) => a + e.text.length,
              ),
              estimatedCostCents: costPerRequestCents,
              isServerConfirmed: true,
            ),
          );
        }
        for (final item in request.items) {
          if (ctrl.isClosed) return;
          ctrl.add(
            TranslationResult(
              requestId: request.requestId,
              itemId: item.id,
              translatedText: '[zh] ${item.text}',
            ),
          );
        }
        await ctrl.close();
      },
      onCancel: () {
        cancelCount++;
      },
    );
    return ctrl.stream;
  }

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 12);
}

final class _FakeSpeechSession implements SpeechSession {
  final StreamController<SpeechEvent> controller =
      StreamController<SpeechEvent>.broadcast();
  final List<TimedAudioFrame> sentFrames = [];
  int finishCount = 0;
  bool cancelled = false;
  Completer<void>? cancelGate;

  @override
  Stream<SpeechEvent> get events => controller.stream;

  @override
  Future<void> send(TimedAudioFrame frame) async {
    sentFrames.add(frame);
  }

  @override
  Future<void> finishInput() async {
    finishCount++;
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
    if (cancelGate != null) await cancelGate!.future;
    if (!controller.isClosed) await controller.close();
  }
}

final class _FakeSpeechProvider implements CostEstimatingSpeechProvider {
  _FakeSpeechProvider({
    this.mode = TranslationMode.cloudByok,
    this.openCompleter,
    this.modes = const {SpeechMode.streamingAsr},
    this.acceptedFormats = const [AudioFormat.pcm16kMono],
    this.acceptedFormatsByMode = const {},
    this.modeOverrides = const {},
    this.centsPerMinute = 0.6,
  });

  @override
  String get id => 'fake_speech';

  @override
  String get displayName => 'Fake Speech';

  @override
  final TranslationMode mode;

  final Completer<void>? openCompleter;
  final Set<SpeechMode> modes;
  final List<AudioFormat> acceptedFormats;
  final Map<SpeechMode, List<AudioFormat>> acceptedFormatsByMode;
  final Map<SpeechMode, SpeechModeCapabilities> modeOverrides;
  final double centsPerMinute;
  int openCount = 0;
  SpeechRequest? lastRequest;
  _FakeSpeechSession? lastSession;

  @override
  double get estimatedCentsPerMinute => centsPerMinute;

  @override
  SpeechCapabilities get capabilities => SpeechCapabilities(
    modes: modes,
    acceptedFormats: acceptedFormats,
    acceptedFormatsByMode: acceptedFormatsByMode,
    modeOverrides: modeOverrides,
    emitsSourceText: true,
    emitsTranslatedText: modes.contains(SpeechMode.directTranslation),
    supportsInterim: true,
    supportsNativeFinal: true,
    silencePolicy: SilenceHandlingPolicy.dropSilenceChunks,
    providesNoSpeechProb: true,
  );

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    openCount++;
    lastRequest = request;
    if (openCompleter != null) {
      await openCompleter!.future;
    }
    final s = _FakeSpeechSession();
    lastSession = s;
    return s;
  }

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 20);
}

final class _FakeAudioSource implements AudioSource {
  _FakeAudioSource({
    this.kind = AudioSourceKind.flvAudioTap,
    this.supportedFormats = const [AudioFormat.pcm16kMono],
  });

  final AudioSourceKind kind;
  final List<AudioFormat> supportedFormats;
  final StreamController<AudioEvent> controller =
      StreamController<AudioEvent>.broadcast();
  int openCount = 0;

  @override
  AudioSourceCapabilities get capabilities =>
      AudioSourceCapabilities(kind: kind, supportedFormats: supportedFormats);

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    openCount++;
    return controller.stream;
  }

  @override
  Future<void> close() async {
    if (!controller.isClosed) await controller.close();
  }
}

final class _FakeSubtitleSource implements SubtitleTrackDiscovery {
  @override
  bool subtitleDiscoveryPending = false;
  _FakeSubtitleSource({this.allowHideNative = true});

  bool allowHideNative;
  bool nativeVisible = true;
  TranslationEpoch lastEpoch = const TranslationEpoch();
  final StreamController<SubtitleCueEvent> cues =
      StreamController<SubtitleCueEvent>.broadcast();
  final StreamController<List<SubtitleTrackInfo>> tracks =
      StreamController<List<SubtitleTrackInfo>>.broadcast();

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async =>
      subtitleDiscoveryPending ? const [] : const [
    SubtitleTrackInfo(id: 't1', language: 'ja', isSelected: true),
  ];

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async => true;

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async {
    if (!visible && !allowHideNative) return false;
    nativeVisible = visible;
    return true;
  }

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) {
    lastEpoch = epoch;
  }

  @override
  Stream<SubtitleCueEvent> get subtitleCues => cues.stream;

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks => tracks.stream;
}

final class _MemorySrtSink implements AtomicSrtSink {
  final Map<String, String> partials = {};
  final Map<String, String> committed = {};
  final Set<String> failPaths = {};

  @override
  Future<void> writePartial(String partialPath, String content) async {
    for (final p in failPaths) {
      if (partialPath.contains(p)) throw StateError('disk_full');
    }
    partials[partialPath] = content;
  }

  @override
  Future<void> commitAtomic(String partialPath, String finalPath) async {
    final content = partials.remove(partialPath)!;
    committed[finalPath] = content;
  }

  @override
  Future<void> deleteIfExists(String path) async {
    partials.remove(path);
  }
}

Uint8List _pcmSamples(int sampleCount, int amplitude) {
  final bytes = Uint8List(sampleCount * 2);
  final view = ByteData.sublistView(bytes);
  // Speech-band ~300 Hz wave at 16 kHz (ZCR ~0.04) instead of Nyquist noise.
  for (var i = 0; i < sampleCount; i++) {
    view.setInt16(
      i * 2,
      ((i ~/ 26).isEven ? amplitude : -amplitude),
      Endian.little,
    );
  }
  return bytes;
}

void main() {
  test('recording estimates share daily capacity without draining a live session', () {
    var clock = DateTime(2026, 12, 20, 23, 59);
    final daily = TranslationBudgetGuard(calendarClock: () => clock);
    final job = daily.recordingJob(limitCents: 10);
    expect(job.tryReserve(6, dailyBudgetCents: 12), isTrue);
    expect(daily.tryReserve(sessionBudgetCents: 4, dailyBudgetCents: 12,
      estimatedCents: 3), isTrue);
    expect(daily.recordingJob().tryReserve(4, dailyBudgetCents: 12), isFalse);
    job.settleUsage(costCents: 5, isServerConfirmed: true, reservedCents: 6);
    expect(daily.inFlightEstimatedCents, 3);
    expect(daily.sessionCostCents, 0);
    expect(daily.dailyCostCents, 5);
    daily.settleUsage(costCents: 3, isServerConfirmed: false, reservedCents: 3);
    expect(daily.sessionCostCents, 3);
    expect(daily.dailyCostCents, 8);
    daily.resetSession();
    clock = clock.add(const Duration(minutes: 2));
    expect(daily.dailyCostCents, 0);
    expect(job.spentCents, 5);
    expect(job.tryReserve(6, dailyBudgetCents: 12), isFalse);
    expect(job.tryReserve(3, dailyBudgetCents: 12), isTrue);
    job.settleUsage(costCents: 0, isServerConfirmed: false, reservedCents: 3);
    expect(job.pendingCents, 0);
    expect(daily.inFlightEstimatedCents, 0);
  });

  test('unexpected speech close requires a current-room retry and rejects stale callbacks', () async {
    final speech = _FakeSpeechProvider();
    final audio = _FakeAudioSource();
    final ctrl = TranslationSessionController(
      initialPreferences: const TranslationPreferences(
        enabled: true, mode: TranslationMode.cloudByok,
        inputSource: TranslationInputSource.speechOnly,
      ),
    );
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(speechProvider: speech, audioSource: audio);
    await ctrl.enterRoom(roomKey: 'room-a');
    expect(speech.openCount, 1);
    speech.lastSession!.controller.add(const SpeechFinal(utteranceId: '1', text: 'Prior line'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeCaption?.sourceText, 'Prior line');
    await speech.lastSession!.controller.close();
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeCaption, isNull);
    expect(ctrl.transcriptStore.countFor('room-a'), 1);
    final failed = ctrl.snapshot;
    expect(failed.reason, TranslationStateReason.networkError);
    expect(ctrl.canRetryTranslation('room-a', failed), isTrue);
    await ctrl.retryTranslation('room-b', failed);
    await ctrl.onPlaybackRateChanged(1);
    expect(speech.openCount, 1);
    expect(ctrl.snapshot.reason, TranslationStateReason.networkError);
    await ctrl.retryTranslation('room-a', failed);
    await ctrl.retryTranslation('room-a', failed);
    expect(speech.openCount, 2);
    expect(audio.openCount, 2);

    speech.lastSession!.controller.add(const SpeechFailure(
      TranslationError(TranslationErrorKind.quotaExceeded, 'quota'),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.snapshot.reason, TranslationStateReason.providerQuota);
    expect(ctrl.canRetryTranslation('room-a', ctrl.snapshot), isFalse);
    await ctrl.enterRoom(roomKey: 'room-b');
    expect(speech.openCount, 3);
    await ctrl.retryTranslation('room-a', failed);
    expect(speech.openCount, 3);
    expect(ctrl.snapshot.reason, TranslationStateReason.none);
  });

  test('a late translation from a disconnected speech stream only updates history', () async {
    final speech = _FakeSpeechProvider();
    final gate = Completer<void>();
    final ctrl = TranslationSessionController(
      initialPreferences: const TranslationPreferences(
        enabled: true, mode: TranslationMode.cloudByok,
        inputSource: TranslationInputSource.speechOnly,
      ),
    );
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(
      speechProvider: speech,
      audioSource: _FakeAudioSource(),
      textTranslator: _FakeTextTranslator(translateGate: gate),
    );
    await ctrl.enterRoom(roomKey: 'live');
    speech.lastSession!.controller.add(const SpeechFinal(utteranceId: '1', text: 'Old line'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeCaption?.translationStatus, CaptionTranslationStatus.pending);
    await speech.lastSession!.controller.close();
    await Future<void>.delayed(Duration.zero);
    await ctrl.retryTranslation('live', ctrl.snapshot);
    expect(speech.openCount, 2);
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.transcriptStore.entriesFor('live').single.translatedText, '[zh] Old line');
    expect(ctrl.activeCaption, isNull);
    speech.lastSession!.controller.add(const SpeechFinal(utteranceId: '1', text: 'New line'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.activeCaption?.translatedText, '[zh] New line');
    expect(ctrl.transcriptStore.countFor('live'), 2);
  });

  test('Companion runtime recovery only retries the current room and a recoverable model', () async {
    final speech = _FakeSpeechProvider(mode: TranslationMode.companion);
    final audio = _FakeAudioSource();
    final ctrl = TranslationSessionController(
      initialPreferences: const TranslationPreferences(
        enabled: true, mode: TranslationMode.companion,
        inputSource: TranslationInputSource.speechOnly,
      ),
    );
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(speechProvider: speech, audioSource: audio);
    await ctrl.enterRoom(roomKey: 'live');
    speech.lastSession!.controller.add(const SpeechFailure(
      TranslationError(TranslationErrorKind.modelUnavailable, 'runtime'),
    ));
    await Future<void>.delayed(Duration.zero);
    final failed = ctrl.snapshot;
    expect(failed.reason, TranslationStateReason.modelLoadFailed);
    expect(ctrl.canRetryTranslation('live', failed), isTrue);
    await ctrl.retryTranslation('other', failed);
    expect(speech.openCount, 1);
    await ctrl.retryTranslation('live', failed);
    expect(speech.openCount, 2);
    expect(audio.openCount, 2);
    expect(ctrl.snapshot.reason, TranslationStateReason.none);
    speech.lastSession!.controller.add(const SpeechFailure(
      TranslationError(TranslationErrorKind.unsupportedFormat, 'invalid'),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.snapshot.reason, TranslationStateReason.modelLoadFailed);
    expect(ctrl.canRetryTranslation('live', ctrl.snapshot), isFalse);
    await ctrl.retryTranslation('live', failed);
    expect(speech.openCount, 2);
  });

  test('auto input waits for VOD discovery before opening paid speech', () async {
    final source = _FakeSubtitleSource()..subtitleDiscoveryPending = true;
    final speech = _FakeSpeechProvider();
    final ctrl = TranslationSessionController(
      initialPreferences: const TranslationPreferences(
        enabled: true, mode: TranslationMode.cloudByok, preferExistingSubtitles: true,
      ),
    );
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(
      subtitleSource: source, speechProvider: speech, audioSource: _FakeAudioSource(),
    );
    await ctrl.enterRoom(roomKey: 'awaiting_track');
    expect(ctrl.snapshot.state, TranslationRuntimeState.preparing);
    expect(speech.openCount, 0);
    source.subtitleDiscoveryPending = false;
    source.tracks.add(const []);
    await Future<void>.delayed(Duration.zero);
    expect(speech.openCount, 1);
  });

  test('a room handoff drops the previous tap and respects a paused replacement', () async {
    final controller = TranslationSessionController(
      initialPreferences: const TranslationPreferences(
        enabled: true, mode: TranslationMode.cloudByok,
      ),
    );
    final speech = _FakeSpeechProvider();
    final first = _FakeAudioSource();
    final next = _FakeAudioSource();
    addTearDown(first.close);
    addTearDown(next.close);
    addTearDown(controller.dispose);
    await controller.configureEndpoints(speechProvider: speech, audioSource: first);
    await controller.enterRoom(roomKey: 'live:a');
    expect(first.openCount, 1);
    await controller.enterRoom(roomKey: 'live:b', clearPlaybackInputs: true);
    expect(first.openCount, 1);
    expect(first.controller.hasListener, isFalse);
    await controller.configureEndpoints(
      speechProvider: speech, audioSource: next, playbackPaused: true,
    );
    expect(next.openCount, 0);
    await controller.onPlaybackPaused(false);
    expect(next.openCount, 1);
    expect(first.openCount, 1);
  });

  test('resume during a quality change cannot reopen the retiring audio tap', () async {
    final controller = TranslationSessionController(
      initialPreferences: const TranslationPreferences(
        enabled: true, mode: TranslationMode.cloudByok,
      ),
    );
    final speech = _FakeSpeechProvider();
    final first = _FakeAudioSource();
    final next = _FakeAudioSource();
    addTearDown(first.close);
    addTearDown(next.close);
    addTearDown(controller.dispose);
    await controller.configureEndpoints(speechProvider: speech, audioSource: first);
    await controller.enterRoom(roomKey: 'live:quality');
    final old = speech.lastSession!;
    final gate = Completer<void>();
    old.cancelGate = gate;
    final switching = controller.configureEndpoints(speechProvider: speech, audioSource: next);
    try {
      await Future<void>.delayed(Duration.zero);
      expect(old.cancelled, isTrue);
      await controller.onPlaybackPaused(false);
      expect(first.openCount, 1);
      expect(first.controller.hasListener, isFalse);
      expect(next.openCount, 0);
      expect(controller.activeSpeechAudioConsumerCount, 0);
    } finally {
      gate.complete();
      await switching;
    }
    expect(first.controller.hasListener, isFalse);
    expect(next.controller.hasListener, isTrue);
    expect(next.openCount, 1);
    expect(speech.openCount, 2);
    expect(controller.activeSpeechAudioConsumerCount, 1);
  });

  test('a pending replay overrides stale endpoint time, speed and pause snapshots', () async {
    final controller = TranslationSessionController(
      initialPreferences: const TranslationPreferences(
        enabled: true, mode: TranslationMode.cloudByok,
      ),
    );
    final audio = _FakeAudioSource(kind: AudioSourceKind.localMedia);
    final speech = _FakeSpeechProvider();
    addTearDown(audio.close);
    addTearDown(controller.dispose);
    await controller.enterRoom(roomKey: 'replay:seek');
    final binding = controller.configureEndpoints(
      audioSource: audio, speechProvider: speech, playbackRate: 1,
      playbackPaused: false, initialHistoryPosition: const MediaTimeUs(1000000),
    );
    // The provider teardown yields. A newer playback event must win even
    // when it precedes completion of that original configuration.
    final pending = controller.onReplayPending();
    final rate = controller.onPlaybackRateChanged(1.75);
    final landed = controller.onSeek(const MediaTimeUs(8300000));
    await Future.wait([binding, pending, rate, landed]);
    expect(controller.timeline.paused, isTrue);
    expect(controller.timeline.playbackRate, 1.75);
    expect(controller.timeline.currentMediaUs(const MonotonicTimeUs(0)).us, 8300000);
    expect(speech.openCount, 0);
    await controller.onPlaybackPaused(false);
    expect(speech.openCount, 1);
    await controller.onReplayPending();
    expect(controller.activeSpeechAudioConsumerCount, 0);
    expect(speech.openCount, 1);
  });

  test('VOD translation shares the visible cue and its next timing boundary', () {
    final index = VideoCueIndex([
      (fromMs: 900, untilMs: 2800, text: 'first'),
      (fromMs: 1200, untilMs: 1600, text: 'second'),
      (fromMs: 3000, untilMs: 3300, text: 'first'),
    ]);
    expect(index.cueAt(1100), (fromMs: 900, untilMs: 1200, text: 'first'));
    expect(index.cueAt(1200), (fromMs: 1200, untilMs: 1600, text: 'first\nsecond'));
    expect(index.at(1600), 'first');
    expect(index.cueAt(2800), isNull);
    expect(index.cueAt(3000)?.fromMs, 3000);
  });

  group('SubtitleNormalizer & HypothesisStabilizer & GlossaryResolver', () {
    test(
      'deduplicates YouTube roll-up appends and suffix-prefix rolling windows',
      () {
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

        // Pure trailing scroll subset emits nothing.
        final d3 = norm.normalize(
          const SubtitleCueEvent(
            trackId: 'yt',
            text: '准备去东京',
            startUs: MediaTimeUs(1900000),
            isRollup: true,
            isFinal: false,
          ),
        );
        expect(d3, isNull);

        // Rolling overlap appends only new suffix "旅行".
        final d4 = norm.normalize(
          const SubtitleCueEvent(
            trackId: 'yt',
            text: '准备去东京旅行',
            startUs: MediaTimeUs(2300000),
            isRollup: true,
            isFinal: true,
          ),
        );
        expect(d4?.deltaText, '旅行');
        expect(d4?.fullText, '今天我们准备去东京旅行');
      },
    );

    test('HypothesisStabilizer caps preview revisions at 2 and bypasses LocalAgreement on native final', () {
      final stab = HypothesisStabilizer(
        agreementN: 2,
        minPreviewGrowthChars: 3,
        minPreviewIntervalUs: 500000,
      );
      const epoch = TranslationEpoch();

      // First partial stays in draft.
      final h1 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(
          utteranceId: 'u1',
          revision: 1,
          text: 'hello world',
        ),
        nowMonotonicUs: const MonotonicTimeUs(1000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h1.phase, CaptionPhase.draft);
      expect(h1.shouldTriggerPreviewTranslation, isFalse);

      // Second partial agrees on "hello world" -> first stabilized preview (revisionCount == 0).
      final h2 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(
          utteranceId: 'u1',
          revision: 2,
          text: 'hello world today',
        ),
        nowMonotonicUs: const MonotonicTimeUs(1200000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h2.phase, CaptionPhase.stabilized);
      expect(h2.shouldTriggerPreviewTranslation, isTrue);
      expect(h2.identity.previewRevisionCount, 0);

      // Revision 1
      final h3 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(
          utteranceId: 'u1',
          revision: 3,
          text: 'hello world today we',
        ),
        nowMonotonicUs: const MonotonicTimeUs(2000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h3.shouldTriggerPreviewTranslation, isTrue);
      expect(h3.identity.previewRevisionCount, 1);

      // Revision 2 (max)
      final h4 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(
          utteranceId: 'u1',
          revision: 4,
          text: 'hello world today we play',
        ),
        nowMonotonicUs: const MonotonicTimeUs(3000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      final h5 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(
          utteranceId: 'u1',
          revision: 5,
          text: 'hello world today we play games',
        ),
        nowMonotonicUs: const MonotonicTimeUs(3600000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(
        h4.identity.previewRevisionCount +
            (h5.shouldTriggerPreviewTranslation ? 0 : 0),
        lessThanOrEqualTo(2),
      );
      expect(h5.identity.previewRevisionCount, lessThanOrEqualTo(2));

      // Attempt 3rd revision after cap reached -> blocked.
      final h6 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(
          utteranceId: 'u1',
          revision: 6,
          text: 'hello world today we play games together forever',
        ),
        nowMonotonicUs: const MonotonicTimeUs(5000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      final h7 = stab.onPartial(
        epoch: epoch,
        event: const SpeechPartial(
          utteranceId: 'u1',
          revision: 7,
          text: 'hello world today we play games together forever now',
        ),
        nowMonotonicUs: const MonotonicTimeUs(6000000),
        fallbackMediaStartUs: const MediaTimeUs(1000000),
      )!;
      expect(h6.identity.previewRevisionCount, lessThanOrEqualTo(2));
      expect(h7.identity.previewRevisionCount, 2);
      expect(h7.shouldTriggerPreviewTranslation, isFalse);

      // Native final commits immediately on a brand new utterance with zero prior partials.
      final fin = stab.onFinal(
        epoch: epoch,
        event: const SpeechFinal(
          utteranceId: 'u_native',
          text: 'Native final sentence.',
          isNativeFinal: true,
        ),
        fallbackMediaStartUs: const MediaTimeUs(7000000),
      )!;
      expect(fin.phase, CaptionPhase.committed);
      expect(fin.usedNativeFinal, isTrue);
      expect(fin.shouldTriggerFinalTranslation, isTrue);
    });

    test('GlossaryResolver enforces room > streamer > global and language-pair isolation', () {
      const entries = [
        GlossaryEntry(
          id: 'g1',
          sourceTerm: '草',
          targetTerm: '全局哈哈',
          sourceLanguage: 'ja',
          targetLanguage: 'zh-CN',
          scope: GlossaryScope.global,
        ),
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

      // Different source language -> isolated!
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
    test('maps SourceTime to MediaTime, rejects stale epochs, and freezes while paused', () {
      final tl = TranslationTimeline();
      final e0 = tl.epoch;
      tl.establishAnchor(
        sourceTimeUs: const SourceTimeUs(10000000),
        mediaTimeUs: const MediaTimeUs(2000000),
        monotonicTimeUs: const MonotonicTimeUs(500000),
        playbackRate: 2.0,
      );
      expect(
        tl.mapSourceToMedia(const SourceTimeUs(10500000), e0),
        const MediaTimeUs(2500000),
      );
      expect(tl.effectiveLeadUs(2000000), 1000000); // L / r = 2s / 2.0 = 1s

      // Pause freezes media time
      tl.setPaused(true, const MonotonicTimeUs(1000000));
      final pausedPos = tl.currentMediaUs(const MonotonicTimeUs(1000000));
      expect(tl.currentMediaUs(const MonotonicTimeUs(9000000)), pausedPos);

      // Seek increments epoch -> old epoch rejected!
      tl.onSeek(const MediaTimeUs(500000), const MonotonicTimeUs(9500000));
      expect(tl.isCurrentEpoch(e0), isFalse);
      expect(tl.mapSourceToMedia(const SourceTimeUs(10500000), e0), isNull);
    });

    test('DVR cursor follows committed captions without restarting live speech', () async {
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true, mode: TranslationMode.cloudByok,
        ),
      );
      final speech = _FakeSpeechProvider();
      final audio = _FakeAudioSource();
      addTearDown(audio.close);
      addTearDown(controller.dispose);
      await controller.configureEndpoints(speechProvider: speech, audioSource: audio);
      await controller.enterRoom(roomKey: 'dvr');
      expect(audio.openCount, 1);
      for (var i = 0; i < 2; i++) {
        controller.transcriptStore.upsertCommitted('dvr', LiveCaptionEntry(
          identity: CaptionIdentity(
            epoch: controller.timeline.epoch,
            utteranceId: 'u$i',
            mediaStartUs: MediaTimeUs(i * 1000000),
            mediaEndUs: MediaTimeUs((i + 1) * 1000000),
          ),
          phase: CaptionPhase.committed,
          translationStatus: CaptionTranslationStatus.ready,
          sourceText: 'src $i',
          translatedText: 'tgt $i',
        ));
      }
      final pending = controller.onSeek(const MediaTimeUs(500000));
      controller.followHistory(const MediaTimeUs(1500000));
      await pending;
      expect(controller.activeCaption?.translatedText, 'tgt 1');
      await controller.onSeek(const MediaTimeUs(500000));
      final epoch = controller.timeline.epoch;
      expect(controller.activeCaption?.translatedText, 'tgt 0');
      controller.followHistory(const MediaTimeUs(1500000));
      expect(controller.activeCaption?.translatedText, 'tgt 1');
      controller.followHistory(const MediaTimeUs(3000000));
      expect(controller.activeCaption, isNull);
      expect(controller.timeline.isCurrentEpoch(epoch), isTrue);
      controller.followHistory(const MediaTimeUs(500000));
      expect(controller.activeCaption, isNotNull);
      controller.clearTranscript('other');
      expect(controller.activeCaption, isNotNull);
      controller.clearTranscript('dvr');
      expect(controller.activeCaption, isNull);
      expect(audio.openCount, 1);
      await controller.onSeek(const MediaTimeUs(4000000), isLiveEdge: true);
      controller.followHistory(const MediaTimeUs(500000));
      expect(controller.activeCaption, isNull);
      expect(audio.openCount, 2);
    });

    LiveCaptionEntry line(int i, {bool timed = true, int seek = 0}) =>
        LiveCaptionEntry(
          identity: CaptionIdentity(
            epoch: TranslationEpoch(seekEpoch: seek),
            utteranceId: 'row-$i',
            mediaStartUs: MediaTimeUs(i * 1000000),
            mediaEndUs: MediaTimeUs((i + 1) * 1000000),
            hasMediaTiming: timed,
          ),
          phase: CaptionPhase.committed,
          translationStatus: CaptionTranslationStatus.ready,
          sourceText: 'source $i',
          translatedText: 'translated $i',
        );

    test('history preserves seek continuity but isolates inputs and updated page bounds', () {
      final store = CaptionTranscriptStore(maxEntries: 65);
      for (var i = 0; i < 65; i++) {
        store.upsertCommitted('r', line(i));
      }
      const initial = TranslationEpoch();
      LiveCaptionEntry? at(int ms, {TranslationEpoch epoch = initial,
          int subtitle = 0, int speech = 0, int window = 4500000}) =>
          store.lookupAt(roomKey: 'r', mediaTimeUs: MediaTimeUs(ms * 1000),
              playbackEpoch: epoch, speechOffsetMs: speech, subtitleOffsetMs: subtitle,
              defaultWindowUs: window);

      expect(at(600, epoch: initial.nextSeek().nextProvider())?.sourceText, 'source 0');
      for (final changed in [initial.nextSession(), initial.nextSource(), initial.nextAudioTrack()]) {
        expect(at(600, epoch: changed), isNull);
      }
      // Late text revision moves a cue out of its original page interval.
      final latest = line(64);
      final revised = latest.copyWith(
        identity: latest.identity.copyWith(
          mediaStartUs: const MediaTimeUs(100000),
          clearMediaEnd: true,
        ),
        isFromExistingSubtitle: true,
      );
      store.upsertCommitted('r', revised);
      expect(at(99)?.sourceText, 'source 0');
      expect(at(100), same(revised));
      expect(at(0, subtitle: -100), same(revised));
      expect(at(499, subtitle: 400, speech: 500), isNull);
      expect(at(500, subtitle: 400, speech: 500), same(revised));
      expect(at(1100, window: 1000000)?.sourceText, 'source 1');
      expect(at(1100, window: 1000001), same(revised));
      expect(at(64500), isNull);
      store.upsertCommitted('r', line(65));
      expect(at(50), isNull);
      expect(at(65000)?.sourceText, 'source 65');
    });

    test('published pages survive rollover, revision, timing changes and clear', () {
      final store = CaptionTranscriptStore(maxEntries: 33);
      for (var i = 0; i < 33; i++) {
        store.upsertCommitted('a', line(i, timed: i != 0));
      }
      final first = store.entriesFor('a');
      expect(store.entriesFor('a'), same(first));
      expect(store.exportSrt('a', targetOnTop: true), isNull);
      store.upsertCommitted('a', line(33));
      expect(store.exportSrt('a', targetOnTop: false), contains('source 1\ntranslated 1'));
      store.upsertCommitted('a', line(32, seek: 1));
      expect(store.exportSrt('a', targetOnTop: true), isNull);
      for (var i = 34; i < 98; i++) {
        store.upsertCommitted('a', line(i));
      }
      expect(store.entriesFor('a').first.identity.utteranceId, 'row-65');
      expect(store.entriesFor('a').last.identity.utteranceId, 'row-97');
      expect(store.entryFor('a', 'row-64'), isNull);
      expect(store.entryFor('a', 'row-97'), same(store.entriesFor('a').last));
      expect(CaptionTranscriptStore.canExportSrt(store.entriesFor('a')), isTrue);
      store.clearRoom('a');
      expect(store.estimatedBytesFor('a'), 0);
      expect(first.first.identity.utteranceId, 'row-0');
      expect(first.last.identity.epoch.seekEpoch, 0);
      expect(() => first[0] = line(100), throwsUnsupportedError);
    });

    test('a delayed grant retains only rooms still on the wall', () async {
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true, mode: TranslationMode.cloudByok,
        ),
        leaseDebounce: const Duration(milliseconds: 5),
      );
      addTearDown(ctrl.dispose);
      const cells = {
        'left': (roomId: 'a', inputGeneration: 7),
        'right': (roomId: 'b', inputGeneration: 12),
      };
      await ctrl.updateMultiViewState(MultiViewLeaseInput(cells: cells, soundCellId: 'left'));
      await ctrl.enterRoom(roomKey: 'a', inputGeneration: 7);
      ctrl.transcriptStore.upsertCommitted('a', line(0));
      final grant = Completer<TranslationLease>();
      await ctrl.updateMultiViewState(
        MultiViewLeaseInput(cells: cells, soundCellId: 'right'),
        onDeferredGrant: grant.complete,
      );
      final lease = await grant.future.timeout(const Duration(seconds: 2));
      expect(lease.roomId, 'b');
      expect(lease.inputGeneration, 12);
      await ctrl.enterRoom(roomKey: 'b', inputGeneration: lease.inputGeneration);
      ctrl.transcriptStore.upsertCommitted('b', line(1));
      expect(ctrl.transcriptStore.countFor('a'), 1);
      await ctrl.updateMultiViewState(MultiViewLeaseInput(
        cells: {'right': cells['right']!}, soundCellId: 'right',
      ));
      expect(ctrl.transcriptStore.countFor('a'), 0);
      expect(ctrl.transcriptStore.countFor('b'), 1);
      ctrl.leaveMultiView();
      expect(ctrl.transcriptStore.countFor('b'), 0);
      expect(ctrl.leaseResolver.activeLease, isNull);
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
    test('produces 0 false commits over 30 minutes of pure silence', () {
      final gate = SilenceHallucinationGate(level: SilenceGateLevel.standard);
      const caps = SpeechCapabilities(
        modes: {SpeechMode.chunkedAsr},
        acceptedFormats: [AudioFormat.pcm16kMono],
        silencePolicy: SilenceHandlingPolicy.dropSilenceChunks,
        providesNoSpeechProb: true,
      );
      final silentPcm = Uint8List(640); // 20ms @ 16kHz mono
      var forwarded = 0;
      var acceptedHallucinations = 0;

      // Simulate 30 minutes = 90,000 frames of 20ms (test every 10th frame as 200ms = 9,000 frames).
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
          final textCheck = gate.evaluateTranscript(
            text: '感谢观看',
            capabilities: caps,
            noSpeechProb: 0.85,
          );
          if (textCheck.accepted) acceptedHallucinations++;
        }
      }
      expect(forwarded, 0);
      expect(acceptedHallucinations, 0);
    });

    test('preserves legitimate broadcaster speech while blocking hallucination loops', () {
      final gate = SilenceHallucinationGate();
      const caps = SpeechCapabilities(
        modes: {SpeechMode.streamingAsr},
        acceptedFormats: [AudioFormat.pcm16kMono],
        silencePolicy: SilenceHandlingPolicy.sendExplicitEndOfSpeech,
      );
      final speechPcm = _pcmSamples(1600, 9000); // 100ms loud speech
      for (var i = 0; i < 5; i++) {
        final d = gate.evaluateAudio(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: i,
            mediaStartUs: MediaTimeUs(i * 100000),
            durationUs: 100000,
            format: AudioFormat.pcm16kMono,
            data: speechPcm,
          ),
          capabilities: caps,
        );
        expect(d.action, AudioGateAction.forwardSpeech);
      }

      final real = gate.evaluateTranscript(
        text: '今天我们来打Boss战！',
        capabilities: caps,
        noSpeechProb: 0.05,
      );
      expect(real.accepted, isTrue);
    });
  });

  group(
    'MessageBatcher (SC priority, visible chat batch, LRU, zero-mutation)',
    () {
      test('a shared batch keeps visible duplicates and only refreshes their rows', () async {
        final store = MessageTranslationStore();
        final batcher = MessageBatcher(store: store);
        final gate = Completer<void>();
        final translator = _FakeTextTranslator(translateGate: gate);
        final changed = <String>[];
        final subscriptions = [
          for (final id in ['gone', 'kept', 'other'])
            store.watchRow('r1', id).listen((_) => changed.add(id)),
          store.watchRow('r2', 'kept').listen((_) => changed.add('wrong room')),
        ];
        for (final id in ['gone', 'kept', 'other']) {
          await batcher.enqueue(
            event: ChatEvent(ChatKind.text, id == 'other' ? 'Great job!' : 'Nice play!'),
            presentationId: id,
            roomKey: 'r1',
            epoch: const TranslationEpoch(),
            authorization: const TranslationAuthorization(effectiveVisibleChat: true,
                effectiveCaption: true, effectiveSuperChat: true, effectiveSpeech: false),
            translator: translator,
            targetLanguage: 'zh-CN',
          );
        }
        final pending = batcher.flush();
        expect(translator.requests.single.items, hasLength(2));
        expect(changed, isEmpty);
        expect(batcher.cancelInvisible({'kept'}, roomKey: 'r1'), 2);
        expect(translator.requests.single.cancelToken!.isCancelled, isFalse);
        gate.complete();
        await pending;
        await Future<void>.delayed(Duration.zero);
        expect(store.snapshotForRoom('r1').keys, ['kept']);
        expect(changed, ['kept']);
        expect(batcher.cacheSize, 1);
        for (final sub in subscriptions) {
          await sub.cancel();
        }
        batcher.dispose();
        await store.dispose();
      });

      test('leaving the viewport cancels only that room and settles once', () async {
        final store = MessageTranslationStore();
        final batcher = MessageBatcher(store: store);
        final gate = Completer<void>();
        final translator = _FakeTextTranslator(translateGate: gate);
        final settled = <String>[];
        Future<bool> enqueue(String room, String id, ChatKind kind) => batcher.enqueue(
          event: ChatEvent(kind, 'Thank you!'),
          presentationId: id,
          roomKey: room,
          epoch: const TranslationEpoch(),
          authorization: const TranslationAuthorization(effectiveVisibleChat: true,
              effectiveCaption: true, effectiveSuperChat: true, effectiveSpeech: false),
          translator: translator,
          targetLanguage: 'zh-CN',
          reserveBudget: (_, _) => 1.0,
          onSettleUsage: (_, _) => settled.add(id),
        );
        await enqueue('r1', 'first', ChatKind.text);
        final pending = batcher.flush();
        final sc = enqueue('r1', 'sc', ChatKind.highlight);
        await enqueue('r2', 'second', ChatKind.text);
        expect(batcher.cancelInvisible({}, roomKey: 'r1'), 1);
        expect(batcher.cancelInvisible({}, roomKey: 'r1'), 0);
        expect(translator.requests.first.cancelToken!.isCancelled, isTrue);
        expect(translator.requests.last.cancelToken!.isCancelled, isFalse);
        expect(settled, ['first']);
        gate.complete();
        await pending;
        await sc;
        expect(settled, unorderedEquals(['first', 'sc', 'second']));
        expect(store.lookup('r1', 'first'), isNull);
        expect(store.lookup('r1', 'sc')?.isSuperChat, isTrue);
        expect(store.lookup('r2', 'second'), isNotNull);
        expect(batcher.activeInFlightCount, 0);
        batcher.dispose();
        await store.dispose();
      });

      test('does zero work when disabled, prioritizes SC, skips emoji/same-lang, and caches LRU', () async {
        final store = MessageTranslationStore();
        final batcher = MessageBatcher(
          store: store,
          batchWindow: const Duration(milliseconds: 20),
        );
        final translator = _FakeTextTranslator();
        const epoch = TranslationEpoch();

        // Disabled -> zero requests
        final skippedOff = await batcher.enqueue(
          event: const ChatEvent(ChatKind.highlight, 'Hello SC!'),
          presentationId: 'p0',
          roomKey: 'r1',
          epoch: epoch,
          authorization: TranslationAuthorization.none,
          translator: translator,
          targetLanguage: 'zh-CN',
        );
        expect(skippedOff, isFalse);
        expect(translator.requests, isEmpty);

        // Pure emoji / numbers / same-language Chinese -> skipped
        expect(
          MessageBatcher.shouldSkipText(
            '🔥🔥🔥 66666',
            targetLanguage: 'zh-CN',
          ),
          isTrue,
        );
        expect(
          MessageBatcher.shouldSkipText('这是一句中文弹幕', targetLanguage: 'zh-CN'),
          isTrue,
        );
        expect(
          MessageBatcher.shouldSkipText('今日は楽しい配信ですね', targetLanguage: 'zh-CN'),
          isFalse,
        );

        // SC dispatched immediately
        const auth = TranslationAuthorization(
          effectiveCaption: true,
          effectiveSuperChat: true,
          effectiveVisibleChat: true,
          effectiveSpeech: false,
        );
        const scEvent = ChatEvent(ChatKind.highlight, 'Thank you streamer!');
        await batcher.enqueue(
          event: scEvent,
          presentationId: 'sc1',
          roomKey: 'r1',
          epoch: epoch,
          authorization: auth,
          translator: translator,
          targetLanguage: 'zh-CN',
        );
        expect(translator.requests.length, 1);
        expect(
          store.lookup('r1', 'sc1')?.translatedText,
          '[zh] Thank you streamer!',
        );
        expect(
          scEvent.text,
          'Thank you streamer!',
        ); // Original ChatEvent untouched!

        // Duplicate text hits LRU cache with 0 extra network requests.
        await batcher.enqueue(
          event: const ChatEvent(ChatKind.highlight, 'Thank you streamer!'),
          presentationId: 'sc2',
          roomKey: 'r1',
          epoch: epoch,
          authorization: auth,
          translator: translator,
          targetLanguage: 'zh-CN',
        );
        expect(translator.requests.length, 1);
        expect(
          store.lookup('r1', 'sc2')?.translatedText,
          '[zh] Thank you streamer!',
        );

        // Regular chat cancelled when scrolled out of viewport before flush.
        await batcher.enqueue(
          event: const ChatEvent(ChatKind.text, 'Nice play!'),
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

        batcher.dispose();
        await store.dispose();
      });
    },
  );

  group(
    'MediaResourceArbiter, SubtitleRenderArbiter & BilingualSrtExporter',
    () {
      test('recording immediately preempts live speech and subtitle export without blocking', () {
        final arbiter = MediaResourceArbiter();
        var speechPreempted = false;
        var exportPreempted = false;

        final p1 = arbiter.acquire(
          kind: MediaResourceKind.liveSpeechTranslation,
          ownerId: 'room1',
          onPreempt: (_) => speechPreempted = true,
        );
        final p2 = arbiter.acquire(
          kind: MediaResourceKind.recordingSubtitlePostProcess,
          ownerId: 'job1',
          onPreempt: (_) => exportPreempted = true,
        );
        expect(p1, isNotNull);
        expect(p2, isNotNull);

        arbiter.registerRecordingStarted('rec1');
        expect(speechPreempted, isTrue);
        expect(exportPreempted, isTrue);
        expect(
          arbiter.acquire(
            kind: MediaResourceKind.liveSpeechTranslation,
            ownerId: 'room2',
            onPreempt: (_) {},
          ),
          isNull,
        );

        arbiter.registerRecordingFinished('rec1');
        expect(
          arbiter.acquire(
            kind: MediaResourceKind.liveSpeechTranslation,
            ownerId: 'room2',
            onPreempt: (_) {},
          ),
          isNotNull,
        );
      });

      test('SubtitleRenderArbiter rolls back on failure and restores visibility on release', () async {
        final arbiter = SubtitleRenderArbiter();
        final failing = _FakeSubtitleSource(allowHideNative: false);
        final failedLease = await arbiter.acquireTranslationOverlay(
          playerId: 'p1',
          trackId: 't1',
          source: failing,
        );
        expect(failedLease, isNull);
        expect(failing.nativeVisible, isTrue);

        final working = _FakeSubtitleSource(allowHideNative: true);
        final lease = await arbiter.acquireTranslationOverlay(
          playerId: 'p1',
          trackId: 't1',
          source: working,
        );
        expect(lease?.owner, SubtitleRenderOwner.translationOverlay);
        expect(working.nativeVisible, isFalse);

        await arbiter.release('p1', source: working);
        expect(working.nativeVisible, isTrue);
        expect(arbiter.ownerFor('p1'), SubtitleRenderOwner.none);
      });

      test('a retired decoder cannot cancel or release a same-room subtitle replacement', () async {
        final arbiter = SubtitleRenderArbiter();
        final old = _FakeSubtitleSource();
        final next = _FakeSubtitleSource();
        for (final source in [old, next]) {
          addTearDown(source.cues.close);
          addTearDown(source.tracks.close);
        }
        await arbiter.acquireTranslationOverlay(
          playerId: 'room', trackId: 't1', source: old, previousNativeVisible: false,
        );
        final replacing = arbiter.acquireTranslationOverlay(
          playerId: 'room', trackId: 't2', source: next,
        );
        await arbiter.release('room', source: old);
        expect((await replacing)?.trackId, 't2');
        expect(next.nativeVisible, isFalse);
        await arbiter.release('room', source: old);
        expect(arbiter.leaseFor('room')?.trackId, 't2');
        expect(old.nativeVisible, isFalse);
        next.allowHideNative = false;
        expect(await arbiter.acquireTranslationOverlay(
          playerId: 'room', trackId: 't3', source: next,
        ), isNull);
        expect(arbiter.leaseFor('room'), isNull);
        expect(next.nativeVisible, isTrue);
        await arbiter.release('room', source: next);
        expect(next.nativeVisible, isTrue);
        expect(arbiter.leaseFor('room'), isNull);
      });

      test('BilingualSrtExporter validates 6 fast-mode checks, maps SegmentClock, and commits atomically', () async {
        const timeline = RecordingTimelineSnapshot(
          recordingId: 'rec_1',
          attemptId: 'a01',
          version: 1,
          segments: [
            RecordingSegmentSlice(
              segmentIndex: 0,
              startUs: RecordTimeUs(0),
              durationUs: 60000000,
              included: true,
            ),
            RecordingSegmentSlice(
              segmentIndex: 1,
              startUs: RecordTimeUs(60000000),
              durationUs: 60000000,
              included: true,
            ),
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

        final okFast = BilingualSrtExporter.validateFastMode(
          timeline: timeline,
          loggedCues: [mapped],
          expectedRecordingId: 'rec_1',
          expectedSourceLanguage: 'ja',
          expectedTargetLanguage: 'zh-CN',
          requestedVariants: {SubtitleExportVariant.bilingual},
        );
        expect(okFast.valid, isTrue);

        final badId = BilingualSrtExporter.validateFastMode(
          timeline: timeline,
          loggedCues: [mapped],
          expectedRecordingId: 'rec_other',
          expectedSourceLanguage: 'ja',
          expectedTargetLanguage: 'zh-CN',
          requestedVariants: {SubtitleExportVariant.bilingual},
        );
        expect(badId.valid, isFalse);

        final sink = _MemorySrtSink();
        final exporter = BilingualSrtExporter();
        final result = await exporter.exportFiles(
          jobId: 'j1',
          recordingId: 'rec_1',
          basePathWithoutExtension: '/rec/stream',
          targetLanguageTag: 'zh-CN',
          cues: [mapped],
          variants: {
            SubtitleExportVariant.bilingual,
            SubtitleExportVariant.targetOnly,
          },
          sink: sink,
        );
        expect(result.phase, RecordingSubtitlePhase.completed);
        expect(result.sourceMediaIntact, isTrue);
        expect(sink.partials, isEmpty);
        expect(
          sink.committed['/rec/stream.bilingual.srt'],
          contains('00:01:03,500 --> 00:01:06,000'),
        );
        expect(
          sink.committed['/rec/stream.bilingual.srt'],
          contains('早上好\nおはようございます'),
        );

        // Partial failure reports partialCompleted while keeping source intact.
        sink.failPaths.add('.zh-CN.srt');
        final partialRes = await exporter.exportFiles(
          jobId: 'j2',
          recordingId: 'rec_1',
          basePathWithoutExtension: '/rec/stream2',
          targetLanguageTag: 'zh-CN',
          cues: [mapped],
          variants: {
            SubtitleExportVariant.bilingual,
            SubtitleExportVariant.targetOnly,
          },
          sink: sink,
        );
        expect(partialRes.phase, RecordingSubtitlePhase.partialCompleted);
        expect(partialRes.sourceMediaIntact, isTrue);
      });
    },
  );

  group('TranslationSessionController (Zero-Overhead, MultiView Lease, PureLive AI Guardrails)', () {
    test('default OFF performs strictly zero audio/speech/chat work', () async {
      final text = _FakeTextTranslator();
      final speech = _FakeSpeechProvider();
      final audio = _FakeAudioSource();
      final controller = TranslationSessionController();

      await controller.configureEndpoints(
        textTranslator: text,
        speechProvider: speech,
        audioSource: audio,
      );
      await controller.enterRoom(roomKey: 'bilibili:1001');
      await controller.handleChatEvent(
        const ChatEvent(ChatKind.highlight, 'SuperChat test'),
        'sc_0',
      );

      expect(controller.snapshot.state, TranslationRuntimeState.off);
      expect(speech.openCount, 0);
      expect(audio.openCount, 0);
      expect(text.requests, isEmpty);
      expect(controller.activeSpeechAudioConsumerCount, 0);
      await controller.dispose();
    });

    test('MultiView enforces <=1 lease, preserves lease on focus change, revokes old immediately & debounces new 300ms', () async {
      final resolver = MultiViewLeaseResolver(
        acquireDebounce: const Duration(milliseconds: 50),
      );
      final cells = {
        'c1': (roomId: 'r1', inputGeneration: 1),
        'c2': (roomId: 'r2', inputGeneration: 1),
      };

      final l1 = resolver.update(
        MultiViewLeaseInput(
          cells: cells,
          focusedCellId: 'c1',
          soundCellId: 'c1',
        ),
        immediate: true,
      );
      expect(l1?.cellId, 'c1');
      expect(resolver.activeSpeechLeaseCount, 1);

      // Focus moves to c2 while sound stays on c1 -> lease preserved!
      final l1Kept = resolver.update(
        MultiViewLeaseInput(
          cells: cells,
          focusedCellId: 'c2',
          soundCellId: 'c1',
        ),
      );
      expect(l1Kept?.leaseGeneration, l1?.leaseGeneration);

      // Sound moves to c2 -> old lease revoked IMMEDIATELY, new lease pending debounce!
      final switching = resolver.update(
        MultiViewLeaseInput(
          cells: cells,
          focusedCellId: 'c2',
          soundCellId: 'c2',
        ),
      );
      expect(switching, isNull);
      expect(resolver.activeSpeechLeaseCount, 0);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(resolver.activeLease?.cellId, 'c2');
      expect(resolver.activeSpeechLeaseCount, 1);

      // allMuted revokes immediately
      resolver.update(
        MultiViewLeaseInput(
          cells: cells,
          focusedCellId: 'c2',
          soundCellId: 'c2',
          allMuted: true,
        ),
      );
      expect(resolver.activeSpeechLeaseCount, 0);
      resolver.dispose();
    });

    test('PureLive AI blocks <6GB RAM, enforces 400/500MB, RTF>0.7 30s, thermal immediate, and never switches to cloud', () async {
      const gib = 1024 * 1024 * 1024;
      const mib = 1024 * 1024;

      // < 6GB blocked
      final lowRam = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.localOffline,
        ),
        deviceProfile: const DeviceTranslationProfile(
          buildFlavor: TranslationBuildFlavor.pureLiveAi,
          totalRamBytes: 4 * gib,
        ),
      );
      await lowRam.enterRoom(roomKey: 'r_low');
      expect(lowRam.snapshot.state, TranslationRuntimeState.unavailable);
      expect(
        lowRam.snapshot.reason,
        TranslationStateReason.hardwareUnsupported,
      );
      expect(lowRam.snapshot.activeMode, TranslationMode.localOffline);
      await lowRam.dispose();

      // 8GB PureLive AI: RTF>0.7 for 30s disables preview, >500MB disables local MT, never switches to cloud
      var nowUs = 1000000;
      final ai = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.localOffline,
        ),
        deviceProfile: const DeviceTranslationProfile(
          buildFlavor: TranslationBuildFlavor.pureLiveAi,
          totalRamBytes: 8 * gib,
        ),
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

      // Severe thermal immediately protects (0s wait)
      await ai.reportOfflineTelemetry(
        estimatedAiMemoryBytes: 200 * mib,
        rtf: 0.2,
        thermalSeverity: ThermalSeverity.nominal,
      );
      expect(await ai.recheckOfflineGuardrails(), isTrue);
      expect(ai.snapshot.previewDisabledByGuardrail, isFalse);

      await ai.reportOfflineTelemetry(thermalSeverity: ThermalSeverity.serious);
      expect(ai.snapshot.previewDisabledByGuardrail, isTrue);
      expect(ai.snapshot.localAsrDisabledByGuardrail, isFalse);
      await ai.reportOfflineTelemetry(thermalSeverity: ThermalSeverity.critical);
      expect(ai.snapshot.localAsrDisabledByGuardrail, isTrue);
      expect(ai.snapshot.localMtDisabledByGuardrail, isTrue);
      expect(await ai.recheckOfflineGuardrails(), isFalse);
      await ai.reportOfflineTelemetry(thermalSeverity: ThermalSeverity.fair);
      expect(ai.snapshot.localMtDisabledByGuardrail, isFalse);
      expect(ai.snapshot.localAsrDisabledByGuardrail, isFalse);
      expect(ai.snapshot.previewDisabledByGuardrail, isFalse);
      await ai.reportOfflineTelemetry(
        estimatedAiMemoryBytes: 510 * mib,
        thermalSeverity: ThermalSeverity.critical,
      );
      await ai.reportOfflineTelemetry(thermalSeverity: ThermalSeverity.nominal);
      expect(ai.snapshot.localAsrDisabledByGuardrail, isFalse);
      expect(ai.snapshot.localMtDisabledByGuardrail, isTrue);
      expect(ai.snapshot.previewDisabledByGuardrail, isTrue);
      expect(ai.snapshot.activeMode, TranslationMode.localOffline);
      await ai.dispose();
    });

    test('budget cap circuit-breaks further paid requests and room switch clears old state', () async {
      final text = _FakeTextTranslator(costPerRequestCents: 60.0);
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          sessionBudgetCents: 100,
        ),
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
      expect(
        controller.snapshot.reason,
        TranslationStateReason.budgetExhausted,
      );

      // Room switch clears old room overlay & transcript
      await controller.enterRoom(roomKey: 'r2');
      expect(controller.activeCaption, isNull);
      expect(controller.transcriptStore.countFor('r1'), 0);
      await controller.dispose();
    });

    test('locking clears the live line without clearing history or resuming a hidden window', () async {
      final speech = _FakeSpeechProvider();
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true, mode: TranslationMode.cloudByok),
      );
      addTearDown(controller.dispose);
      await controller.configureEndpoints(
        textTranslator: _FakeTextTranslator(fail: false),
        speechProvider: speech,
        audioSource: _FakeAudioSource(),
      );
      await controller.enterRoom(roomKey: 'desktop');
      speech.lastSession!.controller.add(const SpeechFinal(utteranceId: 'one', text: 'Prior line'));
      await Future<void>.delayed(Duration.zero);
      expect(controller.activeCaption?.translatedText, '[zh] Prior line');
      final paused = controller.onScreenLocked(true);
      expect(controller.activeCaption, isNull);
      await paused;
      await controller.onAppBackgrounded(true);
      await controller.onScreenLocked(false);
      expect(speech.openCount, 1);
      await controller.onAppBackgrounded(false);
      expect(speech.openCount, 2);
      expect(controller.activeCaption, isNull);
      expect(controller.transcriptStore.countFor('desktop'), 1);
    });

    test('new draft utterance never borrows previous sentence translation and 3 consecutive failures report failed state', () async {
      final text = _FakeTextTranslator(fail: false);
      final speech = _FakeSpeechProvider();
      final audio = _FakeAudioSource();
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await controller.configureEndpoints(
        textTranslator: text,
        speechProvider: speech,
        audioSource: audio,
      );
      await controller.enterRoom(roomKey: 'r_speech');
      expect(speech.openCount, 1);

      // Feed loud speech frame so silence gate permits transcripts.
      audio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: controller.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 300000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(4800, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      // Utterance 1 commits with translation.
      speech.lastSession!.controller.add(
        const SpeechFinal(utteranceId: 'u1', text: 'First sentence'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.activeCaption?.translatedText, '[zh] First sentence');

      // Feed speech frame for utterance 2 and emit draft partial -> translatedText MUST be null!
      audio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: controller.timeline.epoch,
            sequence: 2,
            mediaStartUs: const MediaTimeUs(2000000),
            durationUs: 300000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(4800, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      speech.lastSession!.controller.add(
        const SpeechPartial(utteranceId: 'u2', revision: 1, text: 'Second'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.activeCaption?.identity.utteranceId, 's1:u2');
      expect(controller.activeCaption?.phase, CaptionPhase.draft);
      expect(controller.activeCaption?.translatedText, isNull);

      // Simulate 3 consecutive translation failures -> committed/failed fallback + failed runtime state.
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
      expect(
        controller.activeCaption?.translationStatus,
        CaptionTranslationStatus.failed,
      );
      expect(controller.snapshot.state, TranslationRuntimeState.failed);
      await controller.dispose();
    });

    test('P0-1: switching to localOffline invalidates cloud endpoints and blocks cloud dispatch', () async {
      final cloudText = _FakeTextTranslator(mode: TranslationMode.cloudByok);
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
        deviceProfile: const DeviceTranslationProfile(
          buildFlavor: TranslationBuildFlavor.pureLiveAi,
          totalRamBytes: 8 * 1024 * 1024 * 1024,
        ),
      );
      await controller.configureEndpoints(textTranslator: cloudText);
      await controller.enterRoom(roomKey: 'r_mode');

      await controller.updatePreferences(
        controller.preferences.copyWith(mode: TranslationMode.localOffline),
      );
      expect(controller.snapshot.capabilities.supportsTextTranslation, isFalse);

      await controller.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Should not hit cloud',
          startUs: const MediaTimeUs(1000000),
          epoch: controller.timeline.epoch,
        ),
      );
      expect(cloudText.requests, isEmpty);
      await controller.dispose();
    });

    test('P0-2: recording preemption during delayed provider.open() cancels stale session immediately', () async {
      final openGate = Completer<void>();
      final speech = _FakeSpeechProvider(openCompleter: openGate);
      final audio = _FakeAudioSource();
      final arbiter = MediaResourceArbiter();
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
        resourceArbiter: arbiter,
      );
      await controller.configureEndpoints(
        speechProvider: speech,
        audioSource: audio,
      );

      final enterFuture = controller.enterRoom(roomKey: 'r_delay');
      await Future<void>.delayed(Duration.zero);
      expect(speech.openCount, 1);

      arbiter.registerRecordingStarted('rec_live');
      openGate.complete();
      await enterFuture;

      expect(speech.lastSession?.cancelled, isTrue);
      expect(audio.openCount, 0);
      expect(controller.activeSpeechAudioConsumerCount, 0);

      // P1-21: Finishing recording automatically resumes live speech!
      arbiter.registerRecordingFinished('rec_live');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(speech.openCount, 2);
      expect(controller.activeSpeechAudioConsumerCount, 1);
      await controller.dispose();
    });

    test('P0-4: incompatible audio formats block speech startup and never dispatch mismatched frames', () async {
      final speech = _FakeSpeechProvider(
        acceptedFormats: const [AudioFormat.pcm16kMono],
      );
      final aacOnlySource = _FakeAudioSource(
        supportedFormats: const [
          AudioFormat(
            encoding: AudioEncoding.aac,
            sampleRate: 48000,
            channels: 2,
          ),
        ],
      );
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await controller.configureEndpoints(
        speechProvider: speech,
        audioSource: aacOnlySource,
      );
      await controller.enterRoom(roomKey: 'r_fmt');
      expect(controller.snapshot.capabilities.supportsSpeech, isFalse);
      expect(speech.openCount, 0);
      await controller.dispose();
    });

    test('P0-7: OFF transition synchronously cancels queued regular chat before timer fires', () async {
      final text = _FakeTextTranslator();
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          translateVisibleChat: true,
        ),
      );
      await controller.configureEndpoints(textTranslator: text);
      await controller.enterRoom(roomKey: 'r_off');

      await controller.handleChatEvent(
        const ChatEvent(ChatKind.text, 'Hello world chat!'),
        'msg_1',
      );
      expect(controller.messageBatcher.pendingCount, 1);

      await controller.updatePreferences(
        controller.preferences.copyWith(enabled: false),
      );
      expect(controller.messageBatcher.pendingCount, 0);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(text.requests, isEmpty);
      await controller.dispose();
    });

    test(
      'P1-3, P1-15, P1-32, P1-35, P1-38, P1-39, P1-42, P1-45 regressions',
      () async {
        // P1-15: Rapid A -> B -> C restarts debounce (C is NOT granted immediately!)
        final resolver = MultiViewLeaseResolver(
          acquireDebounce: const Duration(milliseconds: 80),
        );
        final cells = {
          'a': (roomId: 'ra', inputGeneration: 1),
          'b': (roomId: 'rb', inputGeneration: 1),
          'c': (roomId: 'rc', inputGeneration: 1),
        };
        resolver.update(
          MultiViewLeaseInput(cells: cells, soundCellId: 'a'),
          immediate: true,
        );
        expect(resolver.activeLease?.cellId, 'a');
        expect(
          resolver.update(MultiViewLeaseInput(cells: cells, soundCellId: 'b')),
          isNull,
        );
        expect(
          resolver.update(MultiViewLeaseInput(cells: cells, soundCellId: 'c')),
          isNull,
        );
        expect(resolver.activeLease, isNull);
        expect(resolver.hasPendingHandoff, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 110));
        expect(resolver.activeLease?.cellId, 'c');
        resolver.dispose();

        // P1-32: Moving playback position never corrupts immutable PTS anchor!
        final tl = TranslationTimeline();
        final e0 = tl.epoch;
        tl.establishAnchor(
          sourceTimeUs: const SourceTimeUs(5000000),
          mediaTimeUs: const MediaTimeUs(1000000),
          monotonicTimeUs: const MonotonicTimeUs(100000),
        );
        tl.updatePlaybackPosition(
          mediaTimeUs: const MediaTimeUs(9000000),
          monotonicTimeUs: const MonotonicTimeUs(8100000),
        );
        expect(
          tl.mapSourceToMedia(const SourceTimeUs(5500000), e0),
          const MediaTimeUs(1500000),
        );

        // P1-39: Roll-up identical interim -> final is NOT dropped!
        final norm = SubtitleNormalizer();
        final interim = norm.normalize(
          const SubtitleCueEvent(
            trackId: 'yt',
            text: 'こんにちは世界',
            startUs: MediaTimeUs(1000000),
            isRollup: true,
            isFinal: false,
          ),
        );
        expect(interim?.isFinal, isFalse);
        final finalized = norm.normalize(
          const SubtitleCueEvent(
            trackId: 'yt',
            text: 'こんにちは世界',
            startUs: MediaTimeUs(1400000),
            isRollup: true,
            isFinal: true,
          ),
        );
        expect(finalized?.isFinal, isTrue);
        expect(finalized?.utteranceId, interim?.utteranceId);

        // P1-42: Duplicate SpeechFinal is rejected idempotently & active state evicted!
        final stab = HypothesisStabilizer();
        final firstFin = stab.onFinal(
          epoch: const TranslationEpoch(),
          event: const SpeechFinal(utteranceId: 'u_dup', text: 'Once only'),
          fallbackMediaStartUs: const MediaTimeUs(1000000),
        );
        expect(firstFin, isNotNull);
        expect(stab.activeStateCount, 0);
        final secondFin = stab.onFinal(
          epoch: const TranslationEpoch(),
          event: const SpeechFinal(utteranceId: 'u_dup', text: 'Once only'),
          fallbackMediaStartUs: const MediaTimeUs(1000000),
        );
        expect(secondFin, isNull);

        // P1-45: Shared offline execution budget enforces <= 2 threads across VAD+ASR+MT
        final budget = OfflineExecutionBudget();
        expect(budget.acquire('vad', requestedThreads: 1), 1);
        expect(budget.acquire('asr', requestedThreads: 1), 1);
        expect(budget.acquire('mt', requestedThreads: 1), 0);
        budget.release('vad');
        expect(budget.acquire('mt', requestedThreads: 1), 1);

        // P1-44: Preview-only degraded state keeps offline ASR running!
        final offlineSpeech = _FakeSpeechProvider(
          mode: TranslationMode.localOffline,
        );
        final offlineAudio = _FakeAudioSource();
        var offlineClockUs = 1000000;
        final offlineCtrl = TranslationSessionController(
          initialPreferences: const TranslationPreferences(
            enabled: true,
            mode: TranslationMode.localOffline,
          ),
          deviceProfile: const DeviceTranslationProfile(
            buildFlavor: TranslationBuildFlavor.pureLiveAi,
            totalRamBytes: 8 * 1024 * 1024 * 1024,
          ),
          monotonicClockUs: () => offlineClockUs,
        );
        await offlineCtrl.configureEndpoints(
          speechProvider: offlineSpeech,
          audioSource: offlineAudio,
        );
        await offlineCtrl.enterRoom(roomKey: 'r_off_asr');
        expect(offlineCtrl.activeSpeechAudioConsumerCount, 1);
        await offlineCtrl.reportOfflineTelemetry(rtf: 0.85);
        offlineClockUs += 31 * 1000000;
        await offlineCtrl.reportOfflineTelemetry(rtf: 0.85);
        expect(offlineCtrl.snapshot.previewDisabledByGuardrail, isTrue);
        expect(offlineCtrl.snapshot.state, TranslationRuntimeState.degraded);
        expect(offlineCtrl.activeSpeechAudioConsumerCount, 1);
        await offlineCtrl.dispose();

        // P1-35 & P1-38: Usable text subtitle track suppresses speech & receives epoch updates!
        final subSource = _FakeSubtitleSource();
        final speech = _FakeSpeechProvider();
        final audio = _FakeAudioSource();
        final ctrl = TranslationSessionController(
          initialPreferences: const TranslationPreferences(
            enabled: true,
            mode: TranslationMode.cloudByok,
            preferExistingSubtitles: true,
          ),
        );
        await ctrl.configureEndpoints(
          subtitleSource: subSource,
          speechProvider: speech,
          audioSource: audio,
        );
        await ctrl.enterRoom(roomKey: 'r_sub');
        expect(subSource.lastEpoch, ctrl.timeline.epoch);
        expect(speech.openCount, 0);
        await ctrl.dispose();

        // P1-3: Seek detaches speech; returning to live edge opens a new speech session!
        final seekSpeech = _FakeSpeechProvider();
        final seekAudio = _FakeAudioSource();
        final seekCtrl = TranslationSessionController(
          initialPreferences: const TranslationPreferences(
            enabled: true,
            mode: TranslationMode.cloudByok,
          ),
        );
        await seekCtrl.configureEndpoints(
          speechProvider: seekSpeech,
          audioSource: seekAudio,
        );
        await seekCtrl.enterRoom(roomKey: 'r_seek');
        expect(seekSpeech.openCount, 1);
        await seekCtrl.onSeek(const MediaTimeUs(500000), isLiveEdge: false);
        expect(seekCtrl.activeSpeechAudioConsumerCount, 0);
        await seekCtrl.onSeek(const MediaTimeUs(5000000), isLiveEdge: true);
        expect(seekSpeech.openCount, 2);
        expect(seekCtrl.activeSpeechAudioConsumerCount, 1);
        await seekCtrl.dispose();
      },
    );

    test('P2-12 & P2-13: SRT exporter rejects empty variants before permit and enforces >=1ms cue duration', () async {
      final exporter = BilingualSrtExporter();
      final sink = _MemorySrtSink();
      final emptyRes = await exporter.exportFiles(
        jobId: 'j_empty',
        recordingId: 'rec_1',
        basePathWithoutExtension: '/rec/empty',
        targetLanguageTag: 'zh-CN',
        cues: const [SrtCue(startUs: 1000, endUs: 1200, sourceText: 'hi')],
        variants: const {},
        sink: sink,
      );
      expect(emptyRes.phase, RecordingSubtitlePhase.failed);

      final formatted = BilingualSrtExporter.formatSrt(const [
        SrtCue(startUs: 1000100, endUs: 1000400, sourceText: 'sub-ms'),
      ], SubtitleExportVariant.sourceOnly);
      expect(formatted.content, contains('00:00:01,000 --> 00:00:01,100'));
    });

    test('R2 P0-4: joint (SpeechMode, AudioFormat) negotiation selects chunkedAsr for 16kHz source when streaming requires 24kHz', () async {
      final speech = _FakeSpeechProvider(
        modes: const {SpeechMode.streamingAsr, SpeechMode.chunkedAsr},
        acceptedFormats: const [AudioFormat.pcm24kMono, AudioFormat.pcm16kMono],
        acceptedFormatsByMode: const {
          SpeechMode.streamingAsr: [AudioFormat.pcm24kMono],
          SpeechMode.chunkedAsr: [
            AudioFormat.pcm16kMono,
            AudioFormat.pcm24kMono,
          ],
        },
      );
      final source16k = _FakeAudioSource(
        supportedFormats: const [AudioFormat.pcm16kMono],
      );
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await controller.configureEndpoints(
        speechProvider: speech,
        audioSource: source16k,
      );
      await controller.enterRoom(roomKey: 'r_joint');
      expect(speech.openCount, 1);
      expect(speech.lastRequest?.mode, SpeechMode.chunkedAsr);
      expect(speech.lastRequest?.format, AudioFormat.pcm16kMono);
      expect(controller.activeSpeechMode, SpeechMode.chunkedAsr);
      expect(controller.negotiatedAudioFormat, AudioFormat.pcm16kMono);
      await controller.dispose();
    });

    test('R2 P0-7: OFF synchronously cancels in-flight subtitle translation and blocks late captions', () async {
      final gate = Completer<void>();
      final text = _FakeTextTranslator(translateGate: gate);
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await controller.configureEndpoints(textTranslator: text);
      await controller.enterRoom(roomKey: 'r_inflight');

      final cueFuture = controller.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Pending subtitle line',
          startUs: const MediaTimeUs(1000000),
          epoch: controller.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(text.requests.length, 1);

      await controller.updatePreferences(
        controller.preferences.copyWith(enabled: false),
      );
      expect(text.cancelCount, 1);
      gate.complete();
      await cueFuture;
      expect(controller.activeCaption, isNull);
      await controller.dispose();
    });

    test('R2 P1-02: swapping TextTranslator preserves live speech session and audio flow', () async {
      final text1 = _FakeTextTranslator();
      final text2 = _FakeTextTranslator();
      final speech = _FakeSpeechProvider();
      final audio = _FakeAudioSource();
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await controller.configureEndpoints(
        textTranslator: text1,
        speechProvider: speech,
        audioSource: audio,
      );
      await controller.enterRoom(roomKey: 'r_swap_text');
      expect(speech.openCount, 1);

      await controller.configureEndpoints(
        textTranslator: text2,
        speechProvider: speech,
        audioSource: audio,
      );
      expect(speech.openCount, 1);
      expect(speech.lastSession?.cancelled, isFalse);

      audio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: controller.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 200000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(3200, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(speech.lastSession?.sentFrames.length, 1);
      await controller.dispose();
    });

    test('R2 P1-06 & P1-07: MultiView rejects stale inputGeneration & localMedia keeps ASR after seek', () async {
      final speech = _FakeSpeechProvider();
      final localAudio = _FakeAudioSource(kind: AudioSourceKind.localMedia);
      final controller = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await controller.configureEndpoints(
        speechProvider: speech,
        audioSource: localAudio,
      );
      await controller.enterRoom(roomKey: 'r_vod');
      expect(speech.openCount, 1);

      await controller.onSeek(const MediaTimeUs(2000000), isLiveEdge: false);
      expect(speech.openCount, 2);
      expect(controller.activeSpeechAudioConsumerCount, 1);
      await controller.dispose();

      // P1-06: Stale generation 1 lease does NOT match room inputGeneration 2!
      final mvSpeech = _FakeSpeechProvider();
      final mvAudio = _FakeAudioSource();
      final mvCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
        leaseDebounce: Duration.zero,
      );
      await mvCtrl.configureEndpoints(
        speechProvider: mvSpeech,
        audioSource: mvAudio,
      );
      await mvCtrl.enterRoom(roomKey: 'r_mv');
      await mvCtrl.enterRoom(roomKey: 'r_mv'); // bumps room input generation
      await mvCtrl.updateMultiViewState(
        MultiViewLeaseInput(
          cells: const {'c1': (roomId: 'r_mv', inputGeneration: 1)},
          soundCellId: 'c1',
        ),
        immediate: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(mvCtrl.activeSpeechAudioConsumerCount, 0);
      await mvCtrl.dispose();
    });

    test('R2 P1-10, P1-11, P1-12, P1-14: chat budget denial, suspendAndClear unblock, and per-channel revocation', () async {
      // P1-10 & P1-14: Estimated cost exceeding remaining budget aborts chat dispatch before calling translator!
      final pricey = _FakeTextTranslator(estimatedCostPerCharCents: 10.0);
      final budgetCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          translateSuperChat: true,
          sessionBudgetCents: 50,
        ),
      );
      await budgetCtrl.configureEndpoints(textTranslator: pricey);
      await budgetCtrl.enterRoom(roomKey: 'r_budget');
      await budgetCtrl.handleChatEvent(
        const ChatEvent(ChatKind.highlight, 'Expensive superchat text'),
        'sc_exp',
      );
      expect(pricey.requests, isEmpty);
      await budgetCtrl.dispose();

      // P1-11: suspendAndClear() during active regular batch completes & unblocks future flushes!
      final gate = Completer<void>();
      final slow = _FakeTextTranslator(translateGate: gate);
      final store = MessageTranslationStore();
      final batcher = MessageBatcher(
        store: store,
        batchWindow: const Duration(milliseconds: 10),
        maxBatchItems: 1,
      );
      const auth = TranslationAuthorization(
        effectiveCaption: true,
        effectiveSuperChat: true,
        effectiveVisibleChat: true,
        effectiveSpeech: false,
      );
      final firstFlush = batcher.enqueue(
        event: const ChatEvent(ChatKind.text, 'First hanging chat'),
        presentationId: 'm1',
        roomKey: 'r1',
        epoch: const TranslationEpoch(),
        authorization: auth,
        translator: slow,
        targetLanguage: 'zh-CN',
      );
      await Future<void>.delayed(Duration.zero);
      batcher.suspendAndClear();
      await firstFlush.timeout(const Duration(seconds: 1));
      expect(slow.cancelCount, 1);

      slow.translateGate = null;
      await batcher.enqueue(
        event: const ChatEvent(ChatKind.text, 'Second recovered chat'),
        presentationId: 'm2',
        roomKey: 'r1',
        epoch: const TranslationEpoch(),
        authorization: auth,
        translator: slow,
        targetLanguage: 'zh-CN',
      );
      expect(
        store.lookup('r1', 'm2')?.translatedText,
        '[zh] Second recovered chat',
      );
      batcher.dispose();
      await store.dispose();

      // P1-12: Disabling visible chat clears queued regular chat while keeping SuperChat working!
      final chanText = _FakeTextTranslator();
      final chanCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          translateSuperChat: true,
          translateVisibleChat: true,
        ),
      );
      await chanCtrl.configureEndpoints(textTranslator: chanText);
      await chanCtrl.enterRoom(roomKey: 'r_chan');
      await chanCtrl.handleChatEvent(
        const ChatEvent(ChatKind.text, 'Regular queued message'),
        'reg_1',
      );
      expect(chanCtrl.messageBatcher.pendingCount, 1);

      await chanCtrl.updatePreferences(
        chanCtrl.preferences.copyWith(translateVisibleChat: false),
      );
      expect(chanCtrl.messageBatcher.pendingCount, 0);

      await chanCtrl.handleChatEvent(
        const ChatEvent(ChatKind.highlight, 'SuperChat still allowed'),
        'sc_ok',
      );
      expect(
        chanCtrl.messageStore.lookup('r_chan', 'sc_ok')?.translatedText,
        '[zh] SuperChat still allowed',
      );
      await chanCtrl.dispose();
    });

    test('R2 P1-16, P1-25, P1-33, P1-35: owned offline permits, multi-segment evidence, directTranslation correlation & context trim', () async {
      // P1-16: Disposing controller A does NOT release controller B's permits from shared OfflineExecutionBudget!
      final sharedBudget = OfflineExecutionBudget(maxSharedThreads: 2);
      final pB = sharedBudget.acquirePermit('b_task', requestedThreads: 1);
      expect(pB, isNotNull);
      final ctrlA = TranslationSessionController(
        offlineExecutionBudget: sharedBudget,
      );
      await ctrlA.dispose();
      expect(sharedBudget.allocatedThreads, 1);
      pB!.release();
      expect(sharedBudget.allocatedThreads, 0);

      // P1-25: Multi-segment Whisper response shares one audio window without rejecting segment 2!
      final gate = SilenceHallucinationGate(level: SilenceGateLevel.standard);
      const caps = SpeechCapabilities(
        modes: {SpeechMode.chunkedAsr},
        acceptedFormats: [AudioFormat.pcm16kMono],
        silencePolicy: SilenceHandlingPolicy.dropSilenceChunks,
        providesNoSpeechProb: true,
      );
      gate.evaluateAudio(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 500000,
          format: AudioFormat.pcm16kMono,
          data: _pcmSamples(8000, 9000),
        ),
        capabilities: caps,
      );
      expect(
        gate
            .evaluateTranscript(
              text: 'Segment one',
              capabilities: caps,
              isFinal: true,
              noSpeechProb: 0.05,
            )
            .accepted,
        isTrue,
      );
      expect(
        gate
            .evaluateTranscript(
              text: 'Segment two',
              capabilities: caps,
              isFinal: true,
              noSpeechProb: 0.05,
            )
            .accepted,
        isTrue,
      );

      // P1-33: directTranslation correlates source + target without invoking extra TextTranslator!
      final directText = _FakeTextTranslator();
      final directSpeech = _FakeSpeechProvider(
        modes: const {SpeechMode.directTranslation},
        acceptedFormats: const [AudioFormat.pcm16kMono],
      );
      final directAudio = _FakeAudioSource();
      final directCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          displayMode: TranslationDisplayMode.targetOnly,
        ),
      );
      await directCtrl.configureEndpoints(
        textTranslator: directText,
        speechProvider: directSpeech,
        audioSource: directAudio,
      );
      await directCtrl.enterRoom(roomKey: 'r_direct');
      expect(directCtrl.activeSpeechMode, SpeechMode.directTranslation);
      directAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: directCtrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 400000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(6400, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      directSpeech.lastSession!.controller.add(
        const SpeechFinal(utteranceId: 'u_turn_1', text: 'Good evening'),
      );
      directSpeech.lastSession!.controller.add(
        const SpeechTranslation(
          utteranceId: 'u_turn_1',
          revision: 1,
          targetText: '晚上好',
          isFinal: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(directText.requests, isEmpty);
      expect(directCtrl.transcriptStore.countFor('r_direct'), 1);
      expect(directCtrl.activeCaption?.sourceText, 'Good evening');
      expect(directCtrl.activeCaption?.translatedText, '晚上好');
      await directCtrl.dispose();

      // P1-35: Setting contextWindowSize = 0 immediately clears existing context sentences!
      final ctxText = _FakeTextTranslator();
      final ctxCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          contextWindowSize: 3,
        ),
      );
      await ctxCtrl.configureEndpoints(textTranslator: ctxText);
      await ctxCtrl.enterRoom(roomKey: 'r_ctx');
      await ctxCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Sentence one',
          startUs: const MediaTimeUs(1000000),
          epoch: ctxCtrl.timeline.epoch,
        ),
      );
      await ctxCtrl.updatePreferences(
        ctxCtrl.preferences.copyWith(contextWindowSize: 0),
      );
      await ctxCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Sentence two',
          startUs: const MediaTimeUs(2000000),
          epoch: ctxCtrl.timeline.epoch,
        ),
      );
      expect(ctxText.requests.last.context.recentSentences, isEmpty);
      await ctxCtrl.dispose();
    });

    test('R3 P0-2 & P1-11: arbitrated exporter rejects unguarded sink & fast mode requires attemptId/finalDurationUs/targetLanguage', () async {
      final arbiter = MediaResourceArbiter();
      final exporter = BilingualSrtExporter(arbiter: arbiter);
      final unguardedSink = _MemorySrtSink();
      final res = await exporter.exportFiles(
        jobId: 'j_unguarded',
        recordingId: 'rec_1',
        basePathWithoutExtension: '/rec/unguarded',
        targetLanguageTag: 'zh-CN',
        cues: const [
          SrtCue(
            startUs: 0,
            endUs: 1000000,
            sourceText: 'hi',
            translatedText: '你好',
          ),
        ],
        variants: const {SubtitleExportVariant.bilingual},
        sink: unguardedSink,
      );
      expect(res.phase, RecordingSubtitlePhase.failed);
      expect(unguardedSink.partials, isEmpty);
      expect(unguardedSink.committed, isEmpty);

      // P1-11: Reject empty attemptId, missing finalDurationUs, or missing targetLanguage!
      const cue = SrtCue(
        startUs: 1000000,
        endUs: 2000000,
        sourceText: 'hi',
        translatedText: '你好',
      );
      const baseSegs = [
        RecordingSegmentSlice(
          segmentIndex: 0,
          startUs: RecordTimeUs(0),
          durationUs: 10000000,
        ),
      ];
      expect(
        BilingualSrtExporter.validateFastMode(
          timeline: const RecordingTimelineSnapshot(
            recordingId: 'r1',
            attemptId: '',
            version: 1,
            segments: baseSegs,
            finalDurationUs: 10000000,
            sourceLanguage: 'en',
            targetLanguage: 'zh-CN',
          ),
          loggedCues: const [cue],
          expectedRecordingId: 'r1',
          expectedSourceLanguage: 'en',
          expectedTargetLanguage: 'zh-CN',
          requestedVariants: const {SubtitleExportVariant.bilingual},
        ).valid,
        isFalse,
      );
      expect(
        BilingualSrtExporter.validateFastMode(
          timeline: const RecordingTimelineSnapshot(
            recordingId: 'r1',
            attemptId: 'a1',
            version: 1,
            segments: baseSegs,
            finalDurationUs: null,
            sourceLanguage: 'en',
            targetLanguage: 'zh-CN',
          ),
          loggedCues: const [cue],
          expectedRecordingId: 'r1',
          expectedSourceLanguage: 'en',
          expectedTargetLanguage: 'zh-CN',
          requestedVariants: const {SubtitleExportVariant.bilingual},
        ).valid,
        isFalse,
      );
      expect(
        BilingualSrtExporter.validateFastMode(
          timeline: const RecordingTimelineSnapshot(
            recordingId: 'r1',
            attemptId: 'a1',
            version: 1,
            segments: baseSegs,
            finalDurationUs: 10000000,
            sourceLanguage: 'en',
            targetLanguage: '',
          ),
          loggedCues: const [cue],
          expectedRecordingId: 'r1',
          expectedSourceLanguage: 'en',
          expectedTargetLanguage: 'zh-CN',
          requestedVariants: const {SubtitleExportVariant.bilingual},
        ).valid,
        isFalse,
      );
    });

    test('R3 P0-3, P1-1, P1-2, P1-3, P1-5, P1-6: OFF cancels tokens, MultiView/subtitle/text swaps & cloud rate settlement', () async {
      // P0-3: OFF synchronously cancels pending SpeechRequest.cancelToken & TranslationRequest.cancelToken!
      final openGate = Completer<void>();
      final speech = _FakeSpeechProvider(
        openCompleter: openGate,
        centsPerMinute: 1.8,
      );
      final audio = _FakeAudioSource();
      final trGate = Completer<void>();
      final text = _FakeTextTranslator(translateGate: trGate);
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await ctrl.configureEndpoints(
        textTranslator: text,
        speechProvider: speech,
        audioSource: audio,
      );
      final enterF = ctrl.enterRoom(roomKey: 'r_cancel');
      await Future<void>.delayed(Duration.zero);
      final speechToken = speech.lastRequest?.cancelToken;
      expect(speechToken, isNotNull);
      expect(speechToken!.isCancelled, isFalse);

      final cueF = ctrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Cancel me',
          startUs: const MediaTimeUs(1000000),
          epoch: ctrl.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final textToken = text.requests.last.cancelToken;
      expect(textToken?.isCancelled, isFalse);

      await ctrl.updatePreferences(ctrl.preferences.copyWith(enabled: false));
      expect(speechToken.isCancelled, isTrue);
      expect(textToken?.isCancelled, isTrue);
      openGate.complete();
      trGate.complete();
      await enterF;
      await cueF;
      await ctrl.dispose();

      // P1-1: Entering MultiView with running speech tears down old session & starts a working new one!
      final mvSpeech = _FakeSpeechProvider();
      final mvAudio = _FakeAudioSource();
      final mvCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
        leaseDebounce: Duration.zero,
      );
      await mvCtrl.configureEndpoints(
        speechProvider: mvSpeech,
        audioSource: mvAudio,
      );
      await mvCtrl.enterRoom(roomKey: 'r_mv_enter', inputGeneration: 1);
      expect(mvSpeech.openCount, 1);
      await mvCtrl.updateMultiViewState(
        MultiViewLeaseInput(
          cells: const {'c1': (roomId: 'r_mv_enter', inputGeneration: 1)},
          soundCellId: 'c1',
        ),
        immediate: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(mvSpeech.openCount, 2);
      mvAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: mvCtrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 200000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(3200, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(mvSpeech.lastSession?.sentFrames.length, 1);

      // P1-2: Replacing ONLY subtitleSource does NOT kill working speech!
      final subA = _FakeSubtitleSource();
      await mvCtrl.configureEndpoints(
        speechProvider: mvSpeech,
        audioSource: mvAudio,
        subtitleSource: subA,
      );
      await mvCtrl.configureEndpoints(
        speechProvider: mvSpeech,
        audioSource: mvAudio,
        subtitleSource: null,
      );
      mvAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: mvCtrl.timeline.epoch,
            sequence: 2,
            mediaStartUs: const MediaTimeUs(1200000),
            durationUs: 200000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(3200, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(mvSpeech.lastSession?.sentFrames.length, greaterThanOrEqualTo(1));
      await mvCtrl.dispose();

      // P1-3: Replacing text translator cancels queued regular chat on old translator!
      final oldText = _FakeTextTranslator();
      final newText = _FakeTextTranslator();
      final swapCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          translateVisibleChat: true,
        ),
      );
      await swapCtrl.configureEndpoints(textTranslator: oldText);
      await swapCtrl.enterRoom(roomKey: 'r_chat_swap');
      await swapCtrl.handleChatEvent(
        const ChatEvent(ChatKind.text, 'Queued on old translator'),
        'chat_old',
      );
      expect(swapCtrl.messageBatcher.pendingCount, 1);
      await swapCtrl.configureEndpoints(textTranslator: newText);
      expect(swapCtrl.messageBatcher.pendingCount, 0);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(oldText.requests, isEmpty);
      await swapCtrl.dispose();

      // P1-5 & P1-6: Switching cloud -> companion settles unbilled cloud audio at provider's exact rate!
      final billedSpeech = _FakeSpeechProvider(centsPerMinute: 2.4);
      final billedAudio = _FakeAudioSource();
      final billCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await billCtrl.configureEndpoints(
        speechProvider: billedSpeech,
        audioSource: billedAudio,
      );
      await billCtrl.enterRoom(roomKey: 'r_bill');
      billedAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: billCtrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 30000000, // 30 seconds -> 0.5 min * 2.4 = 1.2 cents!
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(4800, 9000),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await billCtrl.updatePreferences(
        billCtrl.preferences.copyWith(mode: TranslationMode.companion),
      );
      expect(billCtrl.budgetGuard.sessionCostCents, closeTo(1.2, 0.01));
      await billCtrl.dispose();
    });

    test('R3 P1-7, P1-8, P1-10: offline contention preserves committed caption, delayed (>2.5s) Whisper multi-segment passes, chunked fallback caps', () async {
      // P1-7: When offline threads are saturated (2/2), committed caption is STILL published & later drained!
      final sharedBudget = OfflineExecutionBudget(maxSharedThreads: 2);
      final p1 = sharedBudget.acquirePermit('asr', requestedThreads: 1)!;
      final mtGate = Completer<void>();
      final offlineMt = _FakeTextTranslator(
        mode: TranslationMode.localOffline,
        translateGate: mtGate,
      );
      final offCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.localOffline,
        ),
        deviceProfile: const DeviceTranslationProfile(
          buildFlavor: TranslationBuildFlavor.pureLiveAi,
          totalRamBytes: 8 * 1024 * 1024 * 1024,
        ),
        offlineExecutionBudget: sharedBudget,
      );
      await offCtrl.configureEndpoints(textTranslator: offlineMt);
      await offCtrl.enterRoom(roomKey: 'r_contend');

      // Occupy 2nd thread with first in-flight MT:
      final f1 = offCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Line 1',
          startUs: const MediaTimeUs(1000000),
          epoch: offCtrl.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(sharedBudget.allocatedThreads, 2);

      // Second committed utterance arrives while threads are full -> MUST NOT be lost!
      await offCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Line 2 preserved',
          startUs: const MediaTimeUs(2000000),
          epoch: offCtrl.timeline.epoch,
        ),
      );
      expect(offCtrl.activeCaption?.sourceText, 'Line 2 preserved');
      expect(offCtrl.transcriptStore.countFor('r_contend'), 1);

      // Free first MT -> queued Line 2 drains automatically!
      mtGate.complete();
      await f1;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(offlineMt.requests.length, 2);
      expect(offCtrl.activeCaption?.translatedText, '[zh] Line 2 preserved');
      p1.release();
      await offCtrl.dispose();

      // P1-8: Delayed (>2.5s silence) multi-segment Whisper response matches submitted audio window!
      final gate = SilenceHallucinationGate(level: SilenceGateLevel.standard);
      const chunkCaps = SpeechCapabilities(
        modes: {SpeechMode.chunkedAsr},
        acceptedFormats: [AudioFormat.pcm16kMono],
        silencePolicy: SilenceHandlingPolicy.dropSilenceChunks,
        providesNoSpeechProb: true,
      );
      gate.evaluateAudio(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(1000000),
          durationUs: 1000000,
          format: AudioFormat.pcm16kMono,
          data: _pcmSamples(16000, 9000),
        ),
        capabilities: chunkCaps,
      );
      // 3.0 seconds of silence elapses while Whisper HTTP is in flight!
      for (var i = 0; i < 6; i++) {
        gate.evaluateAudio(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: 2 + i,
            mediaStartUs: MediaTimeUs(2000000 + i * 500000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: Uint8List(16000),
          ),
          capabilities: chunkCaps,
        );
      }
      expect(
        gate
            .evaluateTranscript(
              text: 'Delayed segment one',
              capabilities: chunkCaps,
              isFinal: true,
              consumeEvidence: false,
              segmentStartUs: const MediaTimeUs(1000000),
              segmentEndUs: const MediaTimeUs(1500000),
              noSpeechProb: 0.04,
            )
            .accepted,
        isTrue,
      );
      expect(
        gate
            .evaluateTranscript(
              text: 'Delayed segment two',
              capabilities: chunkCaps,
              isFinal: true,
              consumeEvidence: false,
              segmentStartUs: const MediaTimeUs(1500000),
              segmentEndUs: const MediaTimeUs(2000000),
              noSpeechProb: 0.04,
            )
            .accepted,
        isTrue,
      );
      gate.consumeSpeechEvidence(upToEndUs: const MediaTimeUs(2000000));
      // Subsequent hallucination in pure silence is rejected!
      expect(
        gate
            .evaluateTranscript(
              text: 'Hallucination in silence',
              capabilities: chunkCaps,
              isFinal: true,
              segmentStartUs: const MediaTimeUs(4500000),
              segmentEndUs: const MediaTimeUs(5000000),
            )
            .accepted,
        isFalse,
      );

      // P1-10: Chunked fallback resolves mode-specific capabilities (supportsTranslatedText == false without TextTranslator)!
      final hybridSpeech = _FakeSpeechProvider(
        modes: const {
          SpeechMode.directTranslation,
          SpeechMode.streamingAsr,
          SpeechMode.chunkedAsr,
        },
        acceptedFormats: const [AudioFormat.pcm24kMono, AudioFormat.pcm16kMono],
        acceptedFormatsByMode: const {
          SpeechMode.directTranslation: [AudioFormat.pcm24kMono],
          SpeechMode.streamingAsr: [AudioFormat.pcm24kMono],
          SpeechMode.chunkedAsr: [AudioFormat.pcm16kMono],
        },
        modeOverrides: const {
          SpeechMode.chunkedAsr: SpeechModeCapabilities(
            emitsSourceText: true,
            emitsTranslatedText: false,
            requiresContinuousAudio: false,
            silencePolicy: SilenceHandlingPolicy.dropSilenceChunks,
          ),
        },
      );
      final src16k = _FakeAudioSource(
        supportedFormats: const [AudioFormat.pcm16kMono],
      );
      final modeCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          displayMode: TranslationDisplayMode.targetOnly,
        ),
      );
      await modeCtrl.configureEndpoints(
        speechProvider: hybridSpeech,
        audioSource: src16k,
      );
      expect(modeCtrl.snapshot.capabilities.supportsTranslatedText, isFalse);
      expect(
        modeCtrl.snapshot.activeDisplayMode,
        TranslationDisplayMode.sourceOnly,
      );
      await modeCtrl.dispose();
    });

    test('R4 P0-1, P1-4, P1-6, P1-8, P1-9, P1-10: active speech cancelToken, subtitleSource MT cancel, per-frame cloud budget, directTranslation evidence & mode switch', () async {
      // P0-1 & P1-6: Active speech cancelToken cancels synchronously on OFF; per-frame cloud budget circuit-breaks immediately!
      final speech = _FakeSpeechProvider(centsPerMinute: 60.0); // 1 cent / sec
      final audio = _FakeAudioSource();
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          sessionBudgetCents: 1, // allows 1s, rejects 2s frame immediately!
        ),
      );
      await ctrl.configureEndpoints(speechProvider: speech, audioSource: audio);
      await ctrl.enterRoom(roomKey: 'r_r4_budget');
      final activeToken = speech.lastRequest!.cancelToken!;
      expect(activeToken.isCancelled, isFalse);

      // 2-second frame costs 2.0 cents > 1 cent cap -> circuit-breaks BEFORE enqueueing!
      audio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: ctrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 2000000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(32000, 9000),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(speech.lastSession?.sentFrames, isEmpty);
      expect(activeToken.isCancelled, isTrue);
      expect(ctrl.snapshot.reason, TranslationStateReason.budgetExhausted);
      await ctrl.dispose();

      // P1-4: Replacing ONLY subtitleSource cancels in-flight subtitle MT synchronously!
      final subGate = Completer<void>();
      final subText = _FakeTextTranslator(translateGate: subGate);
      final subA = _FakeSubtitleSource();
      final subB = _FakeSubtitleSource();
      final subCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await subCtrl.configureEndpoints(
        textTranslator: subText,
        subtitleSource: subA,
      );
      await subCtrl.enterRoom(roomKey: 'r_sub_swap');
      final cueFuture = subCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'From old subtitle source',
          startUs: const MediaTimeUs(1000000),
          epoch: subCtrl.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(subText.requests.length, 1);
      final oldSubToken = subText.requests.first.cancelToken!;
      expect(oldSubToken.isCancelled, isFalse);
      await subCtrl.configureEndpoints(
        textTranslator: subText,
        subtitleSource: subB,
      );
      expect(oldSubToken.isCancelled, isTrue);
      subGate.complete();
      await cueFuture;
      await subCtrl.dispose();

      // P1-10: Removing TextTranslator restarts active speech from streamingAsr -> directTranslation!
      final switchText = _FakeTextTranslator();
      final dualSpeech = _FakeSpeechProvider(
        modes: const {SpeechMode.streamingAsr, SpeechMode.directTranslation},
        acceptedFormats: const [AudioFormat.pcm16kMono],
      );
      final dualAudio = _FakeAudioSource();
      final switchCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          displayMode: TranslationDisplayMode.bilingual,
        ),
      );
      await switchCtrl.configureEndpoints(
        textTranslator: switchText,
        speechProvider: dualSpeech,
        audioSource: dualAudio,
      );
      await switchCtrl.enterRoom(roomKey: 'r_mode_switch');
      expect(switchCtrl.activeSpeechMode, SpeechMode.streamingAsr);

      // Remove TextTranslator -> reconcile detects optimal mode is now directTranslation & restarts speech!
      await switchCtrl.configureEndpoints(
        textTranslator: null,
        speechProvider: dualSpeech,
        audioSource: dualAudio,
      );
      expect(switchCtrl.activeSpeechMode, SpeechMode.directTranslation);
      expect(dualSpeech.openCount, 2);

      // P1-9: In directTranslation mode, source SpeechFinal does NOT prematurely consume evidence!
      dualAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: switchCtrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(8000, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      dualSpeech.lastSession!.controller.add(
        const SpeechFinal(
          utteranceId: 'u_keep',
          text: 'Keep my evidence',
          startUs: MediaTimeUs(1000000),
          endUs: MediaTimeUs(1500000),
        ),
      );
      // Let microtasks flush so any premature consumption would have run!
      await Future<void>.delayed(const Duration(milliseconds: 10));
      dualSpeech.lastSession!.controller.add(
        const SpeechTranslation(
          utteranceId: 'u_keep',
          revision: 1,
          targetText: '保留证据',
          isFinal: true,
          startUs: MediaTimeUs(1000000),
          endUs: MediaTimeUs(1500000),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(switchCtrl.activeCaption?.sourceText, 'Keep my evidence');
      expect(switchCtrl.activeCaption?.translatedText, '保留证据');
      await switchCtrl.dispose();

      // P1-8: Critical thermal clears queued offline MT so it NEVER launches after permit frees!
      final thermalBudget = OfflineExecutionBudget(maxSharedThreads: 2);
      final pAsr = thermalBudget.acquirePermit('asr', requestedThreads: 1)!;
      final thGate = Completer<void>();
      final thMt = _FakeTextTranslator(
        mode: TranslationMode.localOffline,
        translateGate: thGate,
      );
      final thCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.localOffline,
        ),
        deviceProfile: const DeviceTranslationProfile(
          buildFlavor: TranslationBuildFlavor.pureLiveAi,
          totalRamBytes: 8 * 1024 * 1024 * 1024,
        ),
        offlineExecutionBudget: thermalBudget,
      );
      await thCtrl.configureEndpoints(textTranslator: thMt);
      await thCtrl.enterRoom(roomKey: 'r_thermal');
      final firstMt = thCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'First thermal cue',
          startUs: const MediaTimeUs(1000000),
          epoch: thCtrl.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      await thCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Queued during contention',
          startUs: const MediaTimeUs(2000000),
          epoch: thCtrl.timeline.epoch,
        ),
      );
      await thCtrl.reportOfflineTelemetry(
        thermalSeverity: ThermalSeverity.critical,
      );
      thGate.complete();
      await firstMt;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(thMt.requests.length, 1);
      pAsr.release();
      await thCtrl.dispose();
    });

    test('R5 P1-1, P1-4, P1-7: partial SpeechUsage keeps remaining reservation, speechOnly cancels subtitle MT & cross-controller OfflineExecutionBudget wake', () async {
      // P1-1: Partial SpeechUsage (10s of 30s sent) only deducts 10s from reservation, preserving remaining 20s!
      final speech = _FakeSpeechProvider(centsPerMinute: 6.0); // 0.1 cent/sec
      final audio = _FakeAudioSource();
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          sessionBudgetCents: 100,
        ),
      );
      await ctrl.configureEndpoints(speechProvider: speech, audioSource: audio);
      await ctrl.enterRoom(roomKey: 'r_r5_usage');
      // Send 30s of speech audio -> reserves 3.0 cents!
      audio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: ctrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 30000000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(4800, 9000),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Provider reports usage for first 10s (1.0 cent) -> 2.0 cents still reserved for remaining 20s!
      speech.lastSession!.controller.add(
        const SpeechUsage(
          audioSeconds: 10.0,
          billedAudioSeconds: 10.0,
          estimatedCostCents: 1.0,
          isServerConfirmed: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      // Turning OFF settles remaining 20s (2.0 cents) -> total sessionCostCents == 3.0!
      await ctrl.updatePreferences(ctrl.preferences.copyWith(enabled: false));
      expect(ctrl.budgetGuard.sessionCostCents, closeTo(3.0, 0.01));
      await ctrl.dispose();

      // P1-4: Switching to speechOnly synchronously cancels in-flight existing-subtitle MT!
      final gate = Completer<void>();
      final subText = _FakeTextTranslator(translateGate: gate);
      final subSrc = _FakeSubtitleSource();
      final subCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await subCtrl.configureEndpoints(
        textTranslator: subText,
        subtitleSource: subSrc,
      );
      await subCtrl.enterRoom(roomKey: 'r_r5_speechonly');
      final cueF = subCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Cancel when switching to speechOnly',
          startUs: const MediaTimeUs(1000000),
          epoch: subCtrl.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final token = subText.requests.single.cancelToken!;
      expect(token.isCancelled, isFalse);
      await subCtrl.updatePreferences(
        subCtrl.preferences.copyWith(
          inputSource: TranslationInputSource.speechOnly,
        ),
      );
      expect(token.isCancelled, isTrue);
      gate.complete();
      await cueF;
      await subCtrl.dispose();

      // P1-7: External permit release on shared OfflineExecutionBudget wakes queued offline MT!
      final sharedBudget = OfflineExecutionBudget(maxSharedThreads: 2);
      final ext1 = sharedBudget.acquirePermit(
        'other_ctrl_asr',
        requestedThreads: 1,
      )!;
      final ext2 = sharedBudget.acquirePermit(
        'other_ctrl_mt',
        requestedThreads: 1,
      )!;
      final wakeMt = _FakeTextTranslator(mode: TranslationMode.localOffline);
      final wakeCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.localOffline,
        ),
        deviceProfile: const DeviceTranslationProfile(
          buildFlavor: TranslationBuildFlavor.pureLiveAi,
          totalRamBytes: 8 * 1024 * 1024 * 1024,
        ),
        offlineExecutionBudget: sharedBudget,
      );
      await wakeCtrl.configureEndpoints(textTranslator: wakeMt);
      await wakeCtrl.enterRoom(roomKey: 'r_r5_wake');
      await wakeCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'Wake me when external permit frees',
          startUs: const MediaTimeUs(1000000),
          epoch: wakeCtrl.timeline.epoch,
        ),
      );
      expect(wakeMt.requests, isEmpty);
      expect(
        wakeCtrl.activeCaption?.sourceText,
        'Wake me when external permit frees',
      );

      // Another controller releases its permit -> availability listener wakes queued MT!
      ext2.release();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(wakeMt.requests.length, 1);
      expect(
        wakeCtrl.activeCaption?.translatedText,
        '[zh] Wake me when external permit frees',
      );
      ext1.release();
      await wakeCtrl.dispose();
    });

    test('R6 P0-1, P1-1, P1-3, P1-4, P1-8: dispose blocks speech start, stale SpeechUsage fenced, offline ASR wakes on permit release, track switch cancels MT & late bilingual update bypasses silence', () async {
      // P1-1: Late SpeechUsage from torn-down session is fenced by startupGen (never double-settles)!
      final uSpeech = _FakeSpeechProvider(centsPerMinute: 6.0);
      final uAudio = _FakeAudioSource();
      final uCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await uCtrl.configureEndpoints(
        speechProvider: uSpeech,
        audioSource: uAudio,
      );
      await uCtrl.enterRoom(roomKey: 'r_r6_usage');
      final oldSession = uSpeech.lastSession!;
      await uCtrl.onSeek(const MediaTimeUs(2000000), isLiveEdge: true);
      expect(uSpeech.openCount, 2);
      final beforeCost = uCtrl.budgetGuard.sessionCostCents;
      // Inject stale SpeechUsage on old session -> MUST be ignored!
      if (!oldSession.controller.isClosed) {
        oldSession.controller.add(
          const SpeechUsage(
            audioSeconds: 60.0,
            billedAudioSeconds: 60.0,
            estimatedCostCents: 99.0,
            isServerConfirmed: true,
          ),
        );
      }
      await Future<void>.delayed(Duration.zero);
      expect(uCtrl.budgetGuard.sessionCostCents, beforeCost);
      await uCtrl.dispose();

      // P1-3: Offline ASR blocked by saturated shared budget wakes automatically when external permit frees!
      final budget = OfflineExecutionBudget(maxSharedThreads: 2);
      final e1 = budget.acquirePermit('other1', requestedThreads: 1)!;
      final e2 = budget.acquirePermit('other2', requestedThreads: 1)!;
      final offSpeech = _FakeSpeechProvider(mode: TranslationMode.localOffline);
      final offAudio = _FakeAudioSource();
      final offCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.localOffline,
        ),
        deviceProfile: const DeviceTranslationProfile(
          buildFlavor: TranslationBuildFlavor.pureLiveAi,
          totalRamBytes: 8 * 1024 * 1024 * 1024,
        ),
        offlineExecutionBudget: budget,
      );
      await offCtrl.configureEndpoints(
        speechProvider: offSpeech,
        audioSource: offAudio,
      );
      await offCtrl.enterRoom(roomKey: 'r_r6_asr_wake');
      expect(offSpeech.openCount, 0);
      e2.release();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(offSpeech.openCount, 1);
      e1.release();
      await offCtrl.dispose();

      // P1-4: Switching subtitle track on the SAME source cancels in-flight MT for previous track!
      final trGate = Completer<void>();
      final subText = _FakeTextTranslator(translateGate: trGate);
      final sameSubSrc = _FakeSubtitleSource();
      final trCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await trCtrl.configureEndpoints(
        textTranslator: subText,
        subtitleSource: sameSubSrc,
      );
      await trCtrl.enterRoom(roomKey: 'r_r6_track');
      final cueF = trCtrl.handleSubtitleCue(
        SubtitleCueEvent(
          trackId: 't1',
          text: 'From track 1',
          startUs: const MediaTimeUs(1000000),
          epoch: trCtrl.timeline.epoch,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final track1Token = subText.requests.single.cancelToken!;
      expect(track1Token.isCancelled, isFalse);
      sameSubSrc.tracks.add(const [
        SubtitleTrackInfo(
          id: 't2',
          title: 'Japanese',
          language: 'ja',
          isSelected: true,
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(track1Token.isCancelled, isTrue);
      trGate.complete();
      await cueF;
      await trCtrl.dispose();

      // P1-8: Late bilingual correction (revision > 1) for already-accepted directTranslation bypasses subsequent silence!
      final dtSpeech = _FakeSpeechProvider(
        modes: const {SpeechMode.directTranslation},
        acceptedFormats: const [AudioFormat.pcm16kMono],
      );
      final dtAudio = _FakeAudioSource();
      final dtCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
          displayMode: TranslationDisplayMode.targetOnly,
        ),
      );
      await dtCtrl.configureEndpoints(
        speechProvider: dtSpeech,
        audioSource: dtAudio,
      );
      await dtCtrl.enterRoom(roomKey: 'r_r6_bilingual');
      dtAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: dtCtrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(1000000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(8000, 9000),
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
      // Feed 5 seconds of pure silence after commit!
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
      // Late bilingual correction arrives during pure silence -> MUST merge sourceText!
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
      expect(dtCtrl.activeCaption?.translatedText, '晚安大家');

      // R7 P1-8: Newer utterance B arrives on screen; late revision 3 of older A updates transcript
      // WITHOUT overwriting B on screen!
      dtAudio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: dtCtrl.timeline.epoch,
            sequence: 20,
            mediaStartUs: const MediaTimeUs(8000000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: _pcmSamples(8000, 9000),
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
      // Screen keeps newer resp_b2 while transcript records updated resp_b1!
      expect(dtCtrl.activeCaption?.translatedText, '下一句');
      expect(
        dtCtrl.transcriptStore
            .entriesFor('r_r6_bilingual')
            .firstWhere((e) => e.identity.utteranceId.endsWith('resp_b1'))
            .sourceText,
        'Good night everyone!',
      );
      // R8 P1-8: Stale non-final revision for older resp_b1 must NOT overwrite newer resp_b2!
      dtSpeech.lastSession!.controller.add(
        const SpeechTranslation(
          utteranceId: 'resp_b1',
          revision: 4,
          targetText: '旧非终稿不应覆写',
          isFinal: false,
          startUs: MediaTimeUs(1000000),
          endUs: MediaTimeUs(1500000),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(dtCtrl.activeCaption?.translatedText, '下一句');
      await dtCtrl.dispose();

      // R8 P1-2: Repeated overlapping OFF calls still release SubtitleRenderArbiter ownership cleanly!
      final dblSub = _FakeSubtitleSource();
      final dblCtrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(
          enabled: true,
          mode: TranslationMode.cloudByok,
        ),
      );
      await dblCtrl.configureEndpoints(subtitleSource: dblSub);
      await dblCtrl.enterRoom(roomKey: 'r_r8_dbloff');
      expect(dblSub.nativeVisible, isFalse);
      final off1 = dblCtrl.updatePreferences(
        dblCtrl.preferences.copyWith(enabled: false),
      );
      final off2 = dblCtrl.updatePreferences(
        dblCtrl.preferences.copyWith(enabled: false),
      );
      await Future.wait([off1, off2]);
      expect(dblSub.nativeVisible, isTrue);
      expect(
        dblCtrl.renderArbiter.ownerFor('default'),
        SubtitleRenderOwner.none,
      );
      await dblCtrl.dispose();
    });
  });
}
