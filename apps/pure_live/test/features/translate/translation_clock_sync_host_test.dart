import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_playback_clock_bridge.dart';

import '../../support.dart';

class _Room extends Fake implements TranslationRoomBinding;

final class _ClockRoom extends _Room implements TranslationPlaybackClockBinding {
  final ticks = StreamController<Duration>.broadcast(sync: true);
  final reads = <Completer<double?>>[];

  @override
  dynamic noSuchMethod(Invocation call) => switch (call.memberName) {
    #room => LiveRoom(platform: 'twitch', roomId: '42'),
    #translationMediaInputChanges => const Stream<Object?>.empty(),
    #translationMediaInput || #translationSubtitleSource => null,
    #isPlaybackPaused => false,
    _ => super.noSuchMethod(call),
  };
  @override
  Duration? playbackPosition;

  @override
  Stream<Duration> get playbackPositionChanges => ticks.stream;

  @override
  double get playbackRate => 1.5;

  @override
  Future<double?> readDemuxerStartTimeSeconds() {
    final read = Completer<double?>();
    reads.add(read);
    return read.future;
  }

  Future<void> resolve(int index, double? seconds) async {
    reads[index].complete(seconds);
    await reads[index].future;
  }
}

void main() {
  const now = MonotonicTimeUs(0);
  late DateTime wallTime;
  late TranslationSessionController controller;
  late TranslationPlaybackClockBridge bridge;
  late _ClockRoom room;

  setUp(() {
    controller = TranslationSessionController(monotonicClockUs: () => now.us);
    room = _ClockRoom();
    wallTime = DateTime.utc(2026);
    bridge = TranslationPlaybackClockBridge(now: () => wallTime);
    addTearDown(controller.dispose);
    addTearDown(room.ticks.close);
    addTearDown(bridge.dispose);
  });

  test('applies the demuxer origin and player rate to position ticks', () async {
    bridge.attach(room: room, controller: controller);
    await room.resolve(0, -0.007);
    room.ticks.add(Duration.zero);
    expect(controller.hasLivePlaybackClock, isFalse);
    room.ticks.add(const Duration(seconds: 1));
    expect(controller.hasLivePlaybackClock, isTrue);
    expect((room.reads.length, controller.timeline.currentMediaUs(now)), (1, 993_000));
    expect(controller.timeline.playbackRate, 1.5);
  });

  test('a missing origin withholds ticks until a retry succeeds after 100 ms', () async {
    room.playbackPosition = const Duration(seconds: 3);
    bridge.attach(room: room, controller: controller);
    await room.resolve(0, null);
    expect(controller.hasLivePlaybackClock, isFalse);
    wallTime = wallTime.add(const Duration(milliseconds: 99));
    room.ticks.add(const Duration(seconds: 4));
    expect(room.reads, hasLength(1));
    expect(controller.hasLivePlaybackClock, isFalse);
    wallTime = wallTime.add(const Duration(milliseconds: 1));
    room.ticks.add(const Duration(seconds: 5));
    expect(room.reads, hasLength(2));
    expect(controller.hasLivePlaybackClock, isFalse);
    await room.resolve(1, 500);
    expect(controller.hasLivePlaybackClock, isTrue);
    expect(controller.timeline.currentMediaUs(now), 505_000_000);
  });

  test('input change and detach fence outstanding origin reads', () async {
    bridge
      ..attach(room: room, controller: controller)
      ..onInputChanged();
    room.ticks.add(const Duration(seconds: 3));
    await room.resolve(0, 100);
    expect(controller.hasLivePlaybackClock, isFalse);
    room.ticks.add(const Duration(seconds: 4));
    expect(room.reads, hasLength(2));
    bridge.detach();
    await room.resolve(1, 200);
    expect(controller.hasLivePlaybackClock, isFalse);
  });

  test('only a jump beyond 750 ms requires a fresh origin and replays the latest tick', () async {
    room.playbackPosition = const Duration(seconds: 5);
    bridge.attach(room: room, controller: controller);
    await room.resolve(0, 100);
    expect(controller.timeline.currentMediaUs(now), 105_000_000);
    room.ticks.add(const Duration(milliseconds: 4250));
    expect(controller.hasLivePlaybackClock, isTrue);
    room.ticks.add(const Duration(seconds: 3));
    expect(controller.hasLivePlaybackClock, isFalse);
    room.ticks.add(const Duration(seconds: 4));
    expect(controller.hasLivePlaybackClock, isFalse);
    await room.resolve(1, 200);
    expect(controller.timeline.currentMediaUs(now), 204_000_000);
  });

  test('a room without telemetry clears the previous clock', () async {
    bridge.attach(room: room, controller: controller);
    await room.resolve(0, 100);
    room.ticks.add(Duration.zero);
    expect(controller.hasLivePlaybackClock, isTrue);
    bridge.attach(room: _Room(), controller: controller);
    room.ticks.add(const Duration(seconds: 1));
    expect(controller.hasLivePlaybackClock, isFalse);
  });
  test('host syncs playback ticks only while the room is attached', () async {
    final host = TranslationHost(store: await LiveStore.memory(cipher: FakeCipher()), observeLifecycle: false);
    addTearDown(() => (host..dispose()).store.close());
    await host.ready;
    await host.setEnabled(enabled: true);
    await host.attachRoom(room);
    await room.resolve(0, 100);
    room.ticks.add(const Duration(seconds: 5));
    expect(host.isPlaybackClockSynced, isTrue);
    await host.detachRoom(room);
    expect(host.isPlaybackClockSynced, isFalse);
  });
}
