import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_translate/live_translate.dart';

final class _FakeSubtitleEngine implements PlayerEngine, EngineSubtitleControl {
  final StreamController<EngineEvent> _events = StreamController.broadcast();
  final StreamController<SubtitleCueEvent> _cues = StreamController.broadcast();
  final StreamController<List<SubtitleTrackInfo>> _tracks = StreamController.broadcast();

  String? selectedTrackId;
  bool nativeVisible = true;
  TranslationEpoch lastEpoch = const TranslationEpoch();

  @override
  Stream<EngineEvent> get events => _events.stream;

  @override
  bool get reportsFrames => false;

  @override
  Future<void> open(EngineMedia media) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setAudioOnly({required bool enabled}) async {}

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async => const [
    SubtitleTrackInfo(id: '1', language: 'ja', title: 'Japanese', codec: 'webvtt', isSelected: true),
    SubtitleTrackInfo(id: '2', language: 'en', title: 'PGS', codec: 'hdmv_pgs_subtitle', isImageBased: true),
  ];

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async {
    selectedTrackId = trackId;
    return true;
  }

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async {
    nativeVisible = visible;
    return true;
  }

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) {
    lastEpoch = epoch;
  }

  @override
  Stream<SubtitleCueEvent> get subtitleCues => _cues.stream;

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks => _tracks.stream;

  void emitCue(SubtitleCueEvent cue) => _cues.add(cue);

  @override
  Future<void> dispose() async {
    await _cues.close();
    await _tracks.close();
    await _events.close();
  }
}

void main() {
  test('PlaybackSession exposes subtitle track bridge, native visibility toggle, and epoch propagation', () async {
    final fakeEngine = _FakeSubtitleEngine();
    final relay = await LoopbackRelay.start();
    final session = PlaybackSession(
      engine: () async => fakeEngine,
      opener: MediaOpener(relay: () async => relay),
    );

    // Before engine creation, session safely returns empty/false defaults.
    expect(session.subtitleTrackSource, isNull);
    expect(await session.listSubtitleTracks(), isEmpty);
    expect(await session.selectSubtitleTrack('1'), isFalse);
    expect(await session.setNativeSubtitleVisible(false), isFalse);

    await session.open(
      PlaybackRequest(
        site: 'youtube',
        plan: PlaybackPlan(sources: const [LineSource(LivePlayLine('https://example.com/live.m3u8'))]),
      ),
    );

    expect(session.subtitleTrackSource, same(fakeEngine));
    final tracks = await session.listSubtitleTracks();
    expect(tracks.length, 2);
    expect(tracks[0].isImageBased, isFalse);
    expect(tracks[1].isImageBased, isTrue);

    expect(await session.selectSubtitleTrack('1'), isTrue);
    expect(fakeEngine.selectedTrackId, '1');

    expect(await session.setNativeSubtitleVisible(false), isTrue);
    expect(fakeEngine.nativeVisible, isFalse);

    const epoch = TranslationEpoch(sessionGeneration: 2, seekEpoch: 1);
    session.updateSubtitleEpoch(epoch);
    expect(fakeEngine.lastEpoch, epoch);

    final received = <SubtitleCueEvent>[];
    final sub = session.subtitleCues.listen(received.add);
    fakeEngine.emitCue(
      const SubtitleCueEvent(trackId: '1', text: 'こんにちは', startUs: MediaTimeUs(1000000), epoch: epoch),
    );
    await Future<void>.delayed(Duration.zero);
    expect(received.single.text, 'こんにちは');
    expect(received.single.epoch, epoch);

    await sub.cancel();
    await session.dispose();
    await relay.close();
  });
}
