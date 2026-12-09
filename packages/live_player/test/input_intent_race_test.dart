import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';

import 'support/fake_engine.dart';

class _GatedSeekEngine implements PlayerEngine {
  final delegate = FakeEngine();
  final seekEntered = Completer<void>();
  final seekRelease = Completer<void>();

  @override
  bool get reportsFrames => delegate.reportsFrames;
  @override
  Stream<EngineEvent> get events => delegate.events;
  @override
  Future<void> open(EngineMedia media) => delegate.open(media);
  @override
  Future<void> play() => delegate.play();
  @override
  Future<void> pause() => delegate.pause();
  @override
  Future<void> stop() => delegate.stop();
  @override
  Future<void> setVolume(double volume) => delegate.setVolume(volume);
  @override
  Future<void> setAudioOnly({required bool enabled}) => delegate.setAudioOnly(enabled: enabled);
  @override
  Future<void> dispose() => delegate.dispose();
  @override
  Future<void> seek(Duration position) async {
    delegate.calls.add('seek ${position.inSeconds}');
    seekEntered.complete();
    await seekRelease.future;
  }
}

void main() {
  test('an old seek cannot restart or reposition a replacement input that already completed', () async {
    final engine = _GatedSeekEngine();
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(session.dispose);
    PlaybackRequest request(String name) => PlaybackRequest(
      site: 'test',
      plan: PlaybackPlan.of(
        LivePlayUrlResolution.lines([LivePlayLine('https://example.invalid/$name.mp4')]),
        onDemand: true,
      ),
    );
    await session.open(request('first'));
    final seeking = session.seek(const Duration(seconds: 30));
    await engine.seekEntered.future;
    await session.open(request('second'));
    engine.delegate.emit(const EnginePosition(Duration(seconds: 7)));
    engine.delegate.emit(const EngineCompleted());
    expect(session.state.status, PlaybackStatus.completed);
    expect(session.wantsPlayback, isFalse);
    final calls = List<String>.of(engine.delegate.calls);
    engine.seekRelease.complete();
    await seeking;
    expect(session.state.status, PlaybackStatus.completed);
    expect(session.state.position, const Duration(seconds: 7));
    expect(session.wantsPlayback, isFalse);
    expect(engine.delegate.calls, calls, reason: 'the retired seek must not send play to the captured engine');
    expect(engine.delegate.opens, hasLength(2));
  });
}
