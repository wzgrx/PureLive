import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:live_translate/src/engine/live_caption_sync_scheduler.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

final class _Timer implements Timer {
  new(this.delay, this.fire);
  final Duration delay;
  final void Function() fire;
  @override
  bool isActive = true;
  @override
  int get tick => 0;
  @override
  void cancel() => isActive = false;
}

void main() {
  late TranslationTimeline timeline;
  late LiveCaptionSyncScheduler sync;
  late _Timer timer;
  final shown = <LiveCaptionEntry>[];
  var now = 0;
  var offset = 0;

  void tick(int us) {
    timeline.updatePlaybackPosition(mediaTimeUs: MediaTimeUs(us), monotonicTimeUs: MonotonicTimeUs(now));
    sync.onPlaybackClockUpdated();
  }

  LiveCaptionEntry cue(String id, int start, {int? end, bool partial = false, int revision = 1}) => LiveCaptionEntry(
    identity: CaptionIdentity(
      epoch: timeline.epoch,
      utteranceId: id,
      mediaStartUs: MediaTimeUs(start),
      mediaEndUs: MediaTimeUs(end ?? start + 1000000),
      translationRevision: revision,
    ),
    phase: partial ? CaptionPhase.stabilized : CaptionPhase.committed,
    translationStatus: partial ? CaptionTranslationStatus.empty : CaptionTranslationStatus.ready,
    sourceText: id,
    translatedText: partial ? null : 'translated',
  );

  setUp(() {
    timeline = TranslationTimeline();
    now = offset = 0;
    shown.clear();
    sync = LiveCaptionSyncScheduler(
      timeline: timeline,
      nowMonotonic: () => MonotonicTimeUs(now),
      speechOffsetMs: () => offset,
      timerFactory: (delay, fire) => timer = _Timer(delay, fire),
      onRelease: shown.add,
    );
    tick(2000000);
  });
  tearDown(() => sync.dispose());

  test('FLV partial waits for PTS minus 120 ms, then upgrades immediately', () {
    sync.enqueue(cue('a', 9420000, partial: true));
    tick(10299999);
    expect(shown, isEmpty);
    tick(10300000);
    expect(shown.single.phase, CaptionPhase.stabilized);
    now += 5000000;
    sync.enqueue(cue('a', 9420000, end: 11420000, partial: true, revision: 2));
    tick(11299999);
    expect(shown, hasLength(1));
    tick(11300000);
    expect(shown, hasLength(2));
    offset = -500;
    sync.enqueue(cue('a', 9420000, end: 11420000));
    expect(shown.last.phase, CaptionPhase.committed);
  });

  test('ready final replaces later partial and watermark rejects late MT', () {
    sync
      ..enqueue(cue('a', 10000000, partial: true))
      ..enqueue(cue('a', 10000000));
    expect(sync.pendingCount, 1);
    tick(10399999);
    expect(shown, isEmpty);
    tick(10400000);
    expect(shown.single.translatedText, 'translated');
    sync.enqueue(cue('b', 11000000));
    tick(11400000);
    sync.enqueue(cue('a', 10000000, revision: 2));
    expect(shown.last.sourceText, 'b');
    expect(sync.pendingCount, 0);
  });

  test('signed offsets and double speed recalculate timer deadlines', () {
    offset = -500;
    sync.enqueue(cue('a', 2000000));
    tick(2500000);
    timeline.setPlaybackRate(2, MonotonicTimeUs(now));
    sync.onOffsetOrRateChanged();
    expect(timer.delay.inMicroseconds, 200000);
    now += 200000;
    timer.fire();
    expect(shown, hasLength(1));
    sync.enqueue(cue('b', 3000000));
    offset = 500;
    sync.onOffsetOrRateChanged();
    expect(shown, hasLength(2));
  });

  test('pause retains finals and requires fresh telemetry after resume', () {
    sync
      ..enqueue(cue('a', 3000000))
      ..setPaused(true);
    expect(timer.isActive, isFalse);
    now += 16000000;
    sync
      ..setPaused(false)
      ..onOffsetOrRateChanged();
    expect(shown, isEmpty);
    tick(3400000);
    expect(shown, hasLength(1));
  });

  test('stale telemetry freezes deadlines and invalidation clears immediately', () {
    sync.enqueue(cue('a', 6000000));
    now += 5000000;
    timer.fire();
    expect(shown, isEmpty);
    tick(6400000);
    expect(shown, hasLength(1));
    sync
      ..enqueue(cue('b', 9000000))
      ..clear();
    expect(sync.pendingCount, 0);
    expect(timer.isActive, isFalse);
  });

  test('clock jumps skip expired speech and the queue stays bounded', () {
    for (var i = 0; i < 130; i++) {
      sync.enqueue(cue('u$i', 3000000 + i * 60000));
    }
    expect(sync.pendingCount, LiveCaptionSyncScheduler.maxPending);
    tick(12000000);
    expect(shown.single.sourceText, 'u129');
  });

  test('anchored captions stay queued when playback trails by 200 seconds', () {
    timeline.establishSourceAnchor(sourceTimeUs: const .new(0), mediaTimeUs: const .new(0), monotonicTimeUs: .new(now));
    sync
      ..enqueue(cue('a', 202000000))
      ..enqueue(cue('b', 203000000));
    expect(sync.pendingCount, 2);
  });

  test('domain adjustment needs two distinct utterances and preserves future spacing', () {
    sync
      ..enqueue(cue('buffer1', 32000000))
      ..enqueue(cue('buffer2', 33000000));
    expect(shown, isEmpty);
    sync
      ..clear()
      ..enqueue(cue('a', 600000000))
      ..enqueue(cue('a', 600000000, revision: 2));
    expect(shown, isEmpty);
    sync.enqueue(cue('sparse', 640000000));
    expect(shown, isEmpty);
    sync
      ..enqueue(cue('b', 601000000))
      ..enqueue(cue('c', 602000000));
    expect(shown.last.sourceText, 'b');
    tick(3000000);
    expect(shown.last.sourceText, 'c');
  });

  test('direct speech merges queued source, stores original PTS and displays on offset change', () async {
    final provider = FakeSpeechProvider(modes: const {SpeechMode.directTranslation});
    final audio = FakeAudioSource();
    final ctrl = TranslationSessionController(
      monotonicClockUs: () => now,
      initialPreferences: const TranslationPreferences(enabled: true, displayMode: TranslationDisplayMode.targetOnly),
    );
    addTearDown(ctrl.dispose);
    await ctrl.configureEndpoints(speechProvider: provider, audioSource: audio);
    await ctrl.enterRoom(roomKey: 'room');
    ctrl.updatePlaybackClock(mediaTimeUs: const MediaTimeUs(2000000));
    expect(ctrl.hasLivePlaybackClock, isTrue);
    Future<void> send(String id) async {
      audio.controller.add(
        AudioFrameEvent(
          TimedAudioFrame(
            epoch: ctrl.timeline.epoch,
            sequence: 1,
            mediaStartUs: const MediaTimeUs(10000000),
            durationUs: 500000,
            format: AudioFormat.pcm16kMono,
            data: makeSpeechPcm16(8000, 9000),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      for (final revision in [1, 2]) {
        provider.lastSession!.controller.add(
          SpeechTranslation(
            utteranceId: id,
            revision: revision,
            sourceText: revision == 1 ? 'Good evening' : null,
            targetText: 'Bonsoir',
            isFinal: revision == 2,
            startUs: const MediaTimeUs(10000000),
            endUs: const MediaTimeUs(10500000),
          ),
        );
        await Future<void>.delayed(Duration.zero);
      }
    }

    ctrl.invalidatePlaybackClock();
    await send('a');
    expect(ctrl.activeCaption, isNull);
    final saved = ctrl.transcriptStore.entriesFor('room').single;
    expect(saved.identity.mediaStartUs.us, 10000000);
    expect(saved.sourceText, 'Good evening');
    expect(ctrl.pendingScheduledCaptionCount, 1);
    ctrl.updatePlaybackClock(mediaTimeUs: const MediaTimeUs(9750000));
    expect(ctrl.activeCaption, isNull);
    await ctrl.updatePreferences(ctrl.preferences.copyWith(speechOffsetMs: 500));
    expect(ctrl.activeCaption, same(saved));
    ctrl.updatePlaybackClock(mediaTimeUs: const MediaTimeUs(2000000));
    await send('b');
    expect(ctrl.pendingScheduledCaptionCount, 1);
    final seek = ctrl.onSeek(const MediaTimeUs(0), isLiveEdge: true);
    expect(ctrl.pendingScheduledCaptionCount, 0);
    await seek;
    ctrl.updatePlaybackClock(mediaTimeUs: const MediaTimeUs(2000000));
    await send('c');
    expect(ctrl.pendingScheduledCaptionCount, 1);
    final change = ctrl.onSourceChanged();
    expect(ctrl.pendingScheduledCaptionCount, 0);
    await change;
  });
}
