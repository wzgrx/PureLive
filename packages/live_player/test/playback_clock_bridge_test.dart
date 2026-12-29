import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';

class _ClockEngine extends Fake implements PlayerEngine, PlaybackClockOriginSource, PlaybackRate {
  final eventsController = StreamController<EngineEvent>.broadcast(sync: true);
  final pending = Completer<double?>();
  int reads = 0;
  @override
  Future<double?> readDemuxerStartTimeSeconds() => reads++ == 0 ? Future.syncValue(12.5) : pending.future;
  @override
  Future<void> setRate(double rate) async {}
  @override
  Stream<EngineEvent> get events => eventsController.stream;
  @override
  bool get reportsFrames => false;
  @override
  Future<void> open(EngineMedia media) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() => eventsController.close();
}

void main() {
  test('live ticks bypass state and clock reads and rates belong to one open', () async {
    final engine = _ClockEngine();
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(session.dispose);
    const sources = [LineSource(LivePlayLine('https://example.test/live.flv'))];
    Future<void> open({required bool vod}) {
      final plan = PlaybackPlan(sources: sources, onDemand: vod);
      return session.open(PlaybackRequest(site: SiteIds.bilibili, plan: plan));
    }

    await open(vod: false);
    final ticks = session.livePositionChanges.toList();
    const tick = Duration(seconds: 1);
    engine.eventsController.add(const EnginePosition(tick));
    expect(session.livePosition, tick);
    expect(session.state.position, Duration.zero);
    expect(await session.readDemuxerStartTimeSeconds(), 12.5);
    final stale = session.readDemuxerStartTimeSeconds();
    await open(vod: true);
    engine.pending.complete(30);
    expect(await stale, isNull);
    await session.setRate(1.5);
    expect(session.playbackRate, 1.5);
    await open(vod: false);
    expect(session.playbackRate, 1.0);
    await session.dispose();
    expect(await ticks, [tick]);
    expect(await session.readDemuxerStartTimeSeconds(), isNull);
  });
}
