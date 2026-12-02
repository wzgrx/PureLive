import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';

import 'support/fake_engine.dart';

class _RateEngine implements PlayerEngine, PlaybackRate {
  final inner = FakeEngine();
  double rate = 1;
  Future<void> Function(double)? beforeRate;
  final openedAtRates = <double>[];
  @override
  bool get reportsFrames => inner.reportsFrames;
  @override
  Stream<EngineEvent> get events => inner.events;
  @override
  Future<void> open(EngineMedia media) async {
    openedAtRates.add(rate);
    await inner.open(media);
  }

  @override
  Future<void> setRate(double value) async {
    await beforeRate?.call(value);
    rate = value;
  }

  @override
  Future<void> play() => inner.play();
  @override
  Future<void> pause() => inner.pause();
  @override
  Future<void> stop() => inner.stop();
  @override
  Future<void> seek(Duration at) => inner.seek(at);
  @override
  Future<void> setVolume(double volume) => inner.setVolume(volume);
  @override
  Future<void> setAudioOnly({required bool enabled}) => inner.setAudioOnly(enabled: enabled);
  @override
  Future<void> dispose() => inner.dispose();
}

PlaybackRequest request({required bool vod}) => PlaybackRequest(
  site: 'xiaohongshu',
  plan: PlaybackPlan(
    sources: [
      LineSource(
        LivePlayLine(
          'https://example.test/${vod ? 'recording.mp4' : 'live.flv'}',
          format: vod ? StreamFormat.other : StreamFormat.flv,
        ),
      ),
    ],
    onDemand: vod,
  ),
);
void main() {
  test('a reused native-rate engine enters live at normal speed after slow or fast VOD', () async {
    final engine = _RateEngine();
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(session.dispose);
    for (final rate in [.25, 4.0]) {
      await session.open(request(vod: true));
      expect(await session.setRate(rate), isTrue);
      await session.open(request(vod: false));
      expect(
        engine.openedAtRates.last,
        1.0,
        reason: 'the preceding VOD rate must not make a live source slow-motion or accelerated',
      );
      expect(await session.setRate(2), isFalse);
    }
  });
  test('pausing during a queued rate reset prevents the later native live open', () async {
    final engine = _RateEngine();
    final entered = Completer<void>();
    final release = Completer<void>();
    engine.beforeRate = (rate) async {
      entered.complete();
      await release.future;
    };
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await session.dispose();
    });
    final opening = session.open(request(vod: false));
    await entered.future;
    await session.pause();
    release.complete();
    await opening;
    expect(engine.inner.opens, isEmpty);
    expect(session.state.status, PlaybackStatus.paused);
  });
  test('opening another VOD leaves its existing rate for the archive owner to restore', () async {
    final engine = _RateEngine();
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(session.dispose);
    await session.open(request(vod: true));
    await session.setRate(1.75);
    await session.open(request(vod: true));
    expect(engine.openedAtRates.last, 1.75);
  });
}
