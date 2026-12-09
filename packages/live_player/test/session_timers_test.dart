import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_net/live_net.dart';
import 'package:live_player/live_player.dart';

import 'support/fake_engine.dart';

const _lineA = LivePlayLine('https://a.example/live.flv?sign=1', lineId: 'a');
const _lineB = LivePlayLine('https://b.example/live.flv?sign=1', lineId: 'b');
const _networkError = PlayerException(message: 'connection reset', type: PlayerErrorType.network, code: 'transport');

PlaybackPlan _plan(List<LivePlayLine> lines, {bool onDemand = false}) =>
    PlaybackPlan.of(LivePlayUrlResolution.lines(lines), onDemand: onDemand);

void main() {
  group('PlaybackSession timer bank and lifecycle hygiene', () {
    test('budget timer clears on buffering, unexpected pause, and completion without lingering', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
        unawaited(session.open(PlaybackRequest(site: 'douyu', plan: _plan([_lineA]))));
        async.flushMicrotasks();

        expect(session.state.status, PlaybackStatus.playing);
        expect(session.activeTimerNames, {'budget'});
        expect(session.activeTimerCount, 1);

        // Buffering cancels and removes the budget timer while arming buffering.
        engine.emit(const EngineBuffering(buffering: true));
        expect(session.activeTimerNames, {'buffering'});

        // Returning to playing cancels buffering and re-arms budget.
        engine.playing();
        expect(session.activeTimerNames, {'budget'});

        // Unexpected pause cancels budget and arms the pause grace timer.
        engine.emit(const EnginePlaying(playing: false));
        expect(session.activeTimerNames, {'pause'});

        // Playing again cancels pause and re-arms budget.
        engine.playing();
        expect(session.activeTimerNames, {'budget'});

        // Once the budget reset fires, the slot removes itself cleanly.
        async.elapse(session.timings.recoveryBudgetReset);
        expect(session.activeTimerCount, 0);
        expect(session.activeTimerNames, isEmpty);

        unawaited(session.dispose());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
      });
    });

    test('retry timer is cleared by pause, replacement open, and exhausted error', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final session = PlaybackSession(
          engine: () async => engine,
          opener: MediaOpener(),
          timings: const SessionTimings(liveRetryDelays: [Duration(seconds: 2), Duration(seconds: 4)]),
        );
        unawaited(session.open(PlaybackRequest(site: 'douyu', plan: _plan([_lineA]))));
        async.flushMicrotasks();

        Future<void> failOpen(EngineMedia _) async =>
            throw const PlayerException(message: '404', type: PlayerErrorType.source, code: 'source_open');

        engine
          ..onOpen = failOpen
          ..emit(const EngineError(_networkError));
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'retry'});
        expect(session.activeTimerCount, 1);

        // Pausing cancels and clears the retry timer; elapsing triggers no reopen.
        final opensBeforePause = engine.opens.length;
        unawaited(session.pause());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
        async.elapse(const Duration(seconds: 10));
        expect(engine.opens, hasLength(opensBeforePause));

        // Reopening clears any retry timer and transitions to playing cleanly.
        engine.onOpen = null;
        unawaited(session.open(PlaybackRequest(site: 'douyu', plan: _plan([_lineA]))));
        async.flushMicrotasks();
        engine
          ..onOpen = failOpen
          ..emit(const EngineError(_networkError));
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'retry'});

        engine.onOpen = null;
        unawaited(session.open(PlaybackRequest(site: 'douyu', plan: _plan([_lineB]))));
        async.flushMicrotasks();
        expect(session.state.status, PlaybackStatus.playing);
        expect(session.activeTimerNames, {'budget'});

        // Exhausting all retry rounds publishes error and leaves zero active timers.
        engine
          ..onOpen = failOpen
          ..emit(const EngineError(_networkError));
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'retry'});
        async.elapse(const Duration(seconds: 10));
        expect(session.state.status, PlaybackStatus.error);
        expect(session.activeTimerCount, 0);
        expect(session.activeTimerNames, isEmpty);

        unawaited(session.dispose());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
      });
    });

    test('prefetch and probe timers clear on terminal error, offline publish, and pause', () {
      final origin = DateTime.utc(2026, 12, 9, 12);
      fakeAsync((async) {
        final engine = FakeEngine();
        final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
        final leased = LivePlayLine(
          'https://a.example/live.flv?wsTime=1',
          lineId: 'a',
          lease: PlayLease(
            refreshAt: origin.add(const Duration(minutes: 5)),
            expiresAt: origin.add(const Duration(hours: 1)),
          ),
        );

        // Terminal refusal during recovery clears watchdogs and prefetch timer.
        unawaited(
          session.open(
            PlaybackRequest(
              site: 'huya',
              plan: _plan([leased]),
              refresh: () async => throw const StreamUnavailable('huya', 'offline'),
            ),
          ),
        );
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'budget', 'prefetch'});

        engine.emit(const EngineError(_networkError));
        async.flushMicrotasks();
        expect(session.state.status, PlaybackStatus.error);
        expect(session.state.failure, SourceFailureKind.terminal);
        expect(session.activeTimerCount, 0);

        // Offline transition cancels watchdogs/retry and keeps only probe active
        // after offlineGrace publishes the network-lost error.
        unawaited(
          session.open(
            PlaybackRequest(
              site: 'huya',
              plan: _plan([leased]),
              refresh: () async => throw const TransportFailure('huya', TransportReason.connect),
            ),
          ),
        );
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'budget', 'prefetch'});

        engine.emit(const EngineError(_networkError));
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'prefetch', 'probe'});

        async.elapse(session.timings.offlineGrace + session.timings.networkProbe);
        expect(session.state.status, PlaybackStatus.error);
        expect(session.activeTimerNames, {'probe'});

        // Pausing stops offline probing and clears every timer.
        unawaited(session.pause());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);

        unawaited(session.dispose());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
      }, initialTime: origin);
    });

    test('stop arms only idle release, clears all playback timers, and reaches zero after release or reopen', () {
      final origin = DateTime.utc(2026, 12, 9, 12);
      fakeAsync((async) {
        final engine = FakeEngine()..reportsFrames = true;
        final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());

        // Stopping before an engine exists leaves zero timers.
        unawaited(session.stop());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);

        final leased = LivePlayLine(
          'https://a.example/live.flv?wsTime=1',
          lineId: 'a',
          lease: PlayLease(
            refreshAt: origin.add(const Duration(minutes: 5)),
            expiresAt: origin.add(const Duration(hours: 1)),
          ),
        );
        unawaited(
          session.open(PlaybackRequest(site: 'huya', plan: _plan([leased]), refresh: () async => _plan([leased]))),
        );
        async.flushMicrotasks();
        engine
          ..advance()
          ..advance();
        expect(session.activeTimerNames, {'budget', 'frame', 'move', 'prefetch'});
        expect(session.activeTimerCount, 4);

        // Stop cancels all playback/prefetch timers and arms only idle release.
        unawaited(session.stop());
        async.flushMicrotasks();
        expect(session.state.status, PlaybackStatus.stopped);
        expect(session.activeTimerNames, {'idle'});
        expect(session.activeTimerCount, 1);

        // Reopening cancels the idle timer immediately and reuses the engine.
        unawaited(session.open(PlaybackRequest(site: 'huya', plan: _plan([_lineB]))));
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'budget', 'frame'});
        expect(session.activeTimerNames, isNot(contains('idle')));

        // Overlapping stops keep a single idle timer; once it fires, count hits zero.
        unawaited(session.stop());
        unawaited(session.stop());
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'idle'});
        async.elapse(session.timings.idleRelease);
        expect(engine.disposed, isTrue);
        expect(session.activeTimerCount, 0);
        expect(session.activeTimerNames, isEmpty);

        unawaited(session.dispose());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
      }, initialTime: origin);
    });

    test('unexpected pause stage-2 replacement and frame watchdog visibility toggles stay leak-free', () {
      fakeAsync((async) {
        final engine = FakeEngine()..reportsFrames = true;
        final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
        unawaited(session.open(PlaybackRequest(site: 'douyu', plan: _plan([_lineA]))));
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'budget', 'frame'});

        // Hiding presentation cancels frame watchdog; showing re-arms it; audio-only cancels it.
        session.setPresentationVisible(visible: false);
        expect(session.activeTimerNames, {'budget'});
        session.setPresentationVisible(visible: true);
        expect(session.activeTimerNames, {'budget', 'frame'});
        unawaited(session.setAudioOnly(enabled: true));
        async.flushMicrotasks();
        expect(session.activeTimerNames, {'budget'});

        // Unexpected pause runs grace -> play() -> failure stage in the same slot.
        engine
          ..emit(const EnginePlaying(playing: false))
          ..emit(const EnginePlaying(playing: false));
        expect(session.activeTimerNames, {'pause'});
        async.elapse(session.timings.unexpectedPauseGrace);
        expect(engine.calls, contains('play'));
        expect(session.activeTimerNames, {'pause'});

        // User pause cancels stage 2 cleanly and prevents failure timeout.
        unawaited(session.pause());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
        async.elapse(session.timings.unexpectedPauseFailure + const Duration(seconds: 1));
        expect(session.state.status, PlaybackStatus.paused);
        expect(session.activeTimerCount, 0);

        unawaited(session.dispose());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
      });
    });

    test('dispose is idempotent and permanently closes the timer bank', () {
      final origin = DateTime.utc(2026, 12, 9, 12);
      fakeAsync((async) {
        final engine = FakeEngine()..reportsFrames = true;
        final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
        final leased = LivePlayLine(
          'https://a.example/live.flv?wsTime=1',
          lineId: 'a',
          lease: PlayLease(
            refreshAt: origin.add(const Duration(minutes: 5)),
            expiresAt: origin.add(const Duration(hours: 1)),
          ),
        );
        unawaited(
          session.open(PlaybackRequest(site: 'huya', plan: _plan([leased]), refresh: () async => _plan([leased]))),
        );
        async.flushMicrotasks();
        engine
          ..advance()
          ..advance();
        expect(session.activeTimerCount, 4);
        expect(session.activeTimerNames, {'budget', 'frame', 'move', 'prefetch'});

        // Dispose twice: both share the same future and zero out every timer permanently.
        final firstDispose = session.dispose();
        final secondDispose = session.dispose();
        expect(identical(firstDispose, secondDispose), isTrue);
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
        expect(session.activeTimerNames, isEmpty);

        // Elapsing well past all deadlines leaves zero timers and no state regressions.
        async.elapse(const Duration(minutes: 10));
        expect(session.activeTimerCount, 0);
        expect(session.state.status, PlaybackStatus.stopped);
      }, initialTime: origin);
    });

    test('retired engine event subscription is detached before replacement takes over', () {
      fakeAsync((async) {
        final engines = <FakeEngine>[];
        final session = PlaybackSession(
          engine: () async {
            final fresh = FakeEngine()..reportsFrames = true;
            engines.add(fresh);
            return fresh;
          },
          opener: MediaOpener(),
        );
        unawaited(session.open(PlaybackRequest(site: 'douyu', plan: _plan([_lineA]))));
        async.flushMicrotasks();
        expect(engines, hasLength(1));

        // Hold disposal of the retired engine so its event stream stays open.
        final retiredDispose = Completer<void>();
        engines.first.onDispose = () => retiredDispose.future;

        // Without a refresher or alternate line, a frame stall recreates the engine.
        engines.first.emit(
          const EngineError(
            PlayerException(message: 'no frame', type: PlayerErrorType.source, code: 'video_frame_stall_timeout'),
          ),
        );
        async.elapse(session.timings.engineRelease);
        expect(engines, hasLength(2));
        expect(session.engine, same(engines.last));
        expect(session.state.status, PlaybackStatus.playing);

        // Events fired by the still-open retired engine must not affect the new engine.
        engines.first
          ..emit(const EngineBuffering(buffering: true))
          ..emit(const EngineError(_networkError));
        async.flushMicrotasks();
        expect(session.engine, same(engines.last));
        expect(session.state.status, PlaybackStatus.playing);
        expect(session.activeTimerNames, {'budget', 'frame'});

        retiredDispose.complete();
        async.flushMicrotasks();
        unawaited(session.dispose());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
      });
    });

    test('empty plan terminal error leaves zero active timers', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
        unawaited(session.open(PlaybackRequest(site: 'douyu', plan: _plan(const []))));
        async.flushMicrotasks();
        expect(session.state.status, PlaybackStatus.error);
        expect(session.activeTimerCount, 0);
        expect(session.activeTimerNames, isEmpty);

        unawaited(session.dispose());
        async.flushMicrotasks();
        expect(session.activeTimerCount, 0);
      });
    });
  });
}
