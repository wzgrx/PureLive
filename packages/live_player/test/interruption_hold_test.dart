import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';

import 'support/fake_engine.dart';

PlaybackRequest request() => PlaybackRequest(
  site: 'fixture',
  plan: PlaybackPlan.of(LivePlayUrlResolution(urls: const ['https://a.example/live.flv'])),
);
void main() {
  test('hard interruption gates new opens, retries and resumes until actual native stop finishes', () async {
    final engine = FakeEngine();
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(session.dispose);
    await session.open(request());
    final stop = Completer<void>();
    engine.onStop = () => stop.future;
    final hold = session.beginInterruption();
    expect(session.interruptionHeld, isTrue);
    var stopped = false;
    unawaited(hold.barrier.then((_) => stopped = true));
    await pumpEventQueue();
    expect(stopped, isFalse);
    await session.resume();
    await session.retry();
    await session.selectLine(0);
    await session.open(request());
    expect(engine.opens, hasLength(1));
    expect(await session.seekLiveCache(Duration.zero), isFalse);
    stop.complete();
    await hold.barrier;
    expect(session.endInterruption(hold.token), isTrue);
    await session.resume();
    expect(engine.opens, hasLength(1), reason: 'the old plan is discarded; only fresh owner resolution may restart');
    engine.onStop = null;
    await session.open(request());
    expect(engine.opens, hasLength(2));
    expect(session.state.status, PlaybackStatus.playing);
  });
  test('a delayed native open cannot revive after a hard interruption generation fence', () async {
    final engine = FakeEngine();
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(session.dispose);
    final opening = Completer<void>();
    engine.onOpen = (_) => opening.future;
    final started = session.open(request());
    await pumpEventQueue();
    expect(engine.opens, hasLength(1));
    final hold = session.beginInterruption();
    await hold.barrier;
    opening.complete();
    await started;
    engine.playing();
    await pumpEventQueue();
    expect(session.state.status, PlaybackStatus.stopped);
    expect(engine.opens, hasLength(1));
    expect(session.endInterruption(hold.token), isTrue);
  });
  test(
    'a pause during interruption disarms automatic restoration and stale tokens cannot unlock a replacement',
    () async {
      final engine = FakeEngine();
      final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
      addTearDown(session.dispose);
      await session.open(request());
      final first = session.beginInterruption();
      await first.barrier;
      await session.pause();
      expect(session.endInterruption(first.token), isFalse);
      expect(session.interruptionHeld, isFalse);
      final old = session.beginInterruption();
      await old.barrier;
      final current = session.beginInterruption();
      await current.barrier;
      expect(session.endInterruption(old.token), isFalse);
      expect(session.interruptionHeld, isTrue);
      expect(session.endInterruption(current.token), isTrue);
      expect(session.interruptionHeld, isFalse);
    },
  );
}
