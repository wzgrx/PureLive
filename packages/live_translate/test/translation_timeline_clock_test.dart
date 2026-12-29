import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  const source = SourceTimeUs(0);
  const now = MonotonicTimeUs(100);
  const later = MonotonicTimeUs(200);
  const position = MediaTimeUs(5000);

  test('player ticks advance the generation and source anchors preserve the clock', () {
    final t = TranslationTimeline()
      ..updatePlaybackPosition(mediaTimeUs: position, monotonicTimeUs: now, playbackRate: 2)
      ..establishSourceAnchor(sourceTimeUs: source, mediaTimeUs: const MediaTimeUs(0), monotonicTimeUs: later);
    expect((t.hasPlaybackClock, t.playbackClockGeneration, t.playbackRate), (true, 1, 2));
    expect(t.currentMediaUs(later), 5200);
    expect(t.effectivePresentationMediaUs(later, speechOffsetMs: 1), 6200);
    expect(t.effectivePresentationMediaUs(later, speechOffsetMs: -1), 4200);
  });

  test('lifecycle changes synchronously invalidate fresh ticks and pause freezes media', () {
    final t = TranslationTimeline();
    for (final change in [t.onSourceChanged, t.onAudioTrackChanged, t.onRoomChanged, () => t.onSeek(position, now)]) {
      t.updatePlaybackPosition(mediaTimeUs: position, monotonicTimeUs: now);
      final generation = t.playbackClockGeneration;
      change();
      expect((t.hasPlaybackClock, t.playbackClockGeneration), (false, generation + 1));
    }
    t
      ..updatePlaybackPosition(mediaTimeUs: position, monotonicTimeUs: now)
      ..setPaused(paused: true, monotonicTimeUs: later);
    expect(t.currentMediaUs(const MonotonicTimeUs(300)), 5100);
    t.setPaused(paused: false, monotonicTimeUs: later);
    expect(t.hasPlaybackClock, isFalse);
  });

  test('frame and anchor events only update the session source mapping', () async {
    final audio = FakeAudioSource();
    final session = TranslationSessionController(
      initialPreferences: const TranslationPreferences(enabled: true),
      monotonicClockUs: () => now.us,
    );
    addTearDown(session.dispose);
    final speech = FakeSpeechProvider();
    await session.configureEndpoints(textTranslator: FakeTextTranslator(), speechProvider: speech, audioSource: audio);
    await session.enterRoom(roomKey: 'clock');
    final t = session.timeline;
    session.updatePlaybackClock(mediaTimeUs: position, playbackRate: 2, isLiveEdge: false);
    TimelineAnchor anchor(int us) =>
        TimelineAnchor(epoch: t.epoch, sourceTimeUs: source, mediaTimeUs: MediaTimeUs(us), monotonicTimeUs: later);
    final frame = TimedAudioFrame(
      epoch: t.epoch,
      sequence: 1,
      mediaStartUs: position,
      durationUs: 20000,
      format: AudioFormat.pcm16kMono,
      data: makeSpeechPcm16(320, 9000),
      anchor: anchor(9000),
    );
    audio.controller.add(AudioFrameEvent(frame));
    await Future<void>.delayed(Duration.zero);
    expect((t.anchor?.mediaTimeUs, t.currentMediaUs(later)), (9000, 5200));
    audio.controller.add(AudioAnchorEvent(anchor(10000)));
    await Future<void>.delayed(Duration.zero);
    expect((t.anchor?.mediaTimeUs, t.currentMediaUs(later), t.isLiveEdge), (10000, 5200, false));
    session.invalidatePlaybackClock();
    expect((t.hasPlaybackClock, t.lastPlaybackClockMonotonicUs, t.anchor?.mediaTimeUs), (false, null, 10000));
  });
}
