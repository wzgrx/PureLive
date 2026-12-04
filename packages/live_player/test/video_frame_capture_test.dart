import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';

import 'support/fake_engine.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
final _plan = PlaybackPlan.of(
  LivePlayUrlResolution.lines(const [
    LivePlayLine('https://generated.invalid/a.flv'),
    LivePlayLine('https://generated.invalid/b.flv'),
  ]),
);

// Deliberately has no single-flight guard; that contract belongs to Session.
class _CaptureEngine implements PlayerEngine, VideoFrameCapture {
  final inner = FakeEngine();
  final pending = <Completer<Uint8List?>>[];
  @override
  Stream<EngineEvent> get events => inner.events;
  @override
  bool get reportsFrames => false;
  @override
  Future<Uint8List?> captureVideoFrame() {
    final gate = Completer<Uint8List?>();
    pending.add(gate);
    return gate.future;
  }

  @override
  Future<void> open(EngineMedia media) => inner.open(media);
  @override
  Future<void> play() => inner.play();
  @override
  Future<void> pause() => inner.pause();
  @override
  Future<void> stop() => inner.stop();
  @override
  Future<void> seek(Duration at) => inner.seek(at);
  @override
  Future<void> setVolume(double value) => inner.setVolume(value);
  @override
  Future<void> setAudioOnly({required bool enabled}) => inner.setAudioOnly(enabled: enabled);
  @override
  Future<void> dispose() => inner.dispose();
}

void _run(void Function(FakeAsync async, PlaybackSession session, _CaptureEngine engine) body) {
  fakeAsync((async) {
    final engine = _CaptureEngine();
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    unawaited(session.open(PlaybackRequest(site: SiteIds.bilibili, plan: _plan)));
    async.flushMicrotasks();
    expect(session.state.status, PlaybackStatus.playing);
    try {
      body(async, session, engine);
    } finally {
      for (final gate in engine.pending) {
        if (!gate.isCompleted) gate.complete(null);
      }
      unawaited(session.dispose());
      async.flushMicrotasks();
    }
  });
}

void main() {
  test('native encoded PNG remains owned/immutable and capture does not pause or reopen', () {
    _run((async, session, engine) {
      VideoFrame? frame;
      final bytes = Uint8List.fromList(_png);
      unawaited(session.captureVideoFrame().then((value) => frame = value));
      async.flushMicrotasks();
      expect(engine.pending, hasLength(1));
      engine.pending.single.complete(bytes);
      async.flushMicrotasks();
      expect(frame?.width, 1);
      expect(frame?.height, 1);
      expect(frame?.pngBytes, _png);
      bytes[0] = 0;
      expect(frame!.pngBytes[0], 137, reason: 'native response storage cannot mutate a retained frame');
      expect(() => frame!.pngBytes[0] = 0, throwsUnsupportedError);
      expect(engine.inner.opens, hasLength(1));
      expect(engine.inner.calls, isNot(contains('pause')));
    });
  });
  test('UI timeout retains the actual underlying capture slot until completion', () {
    _run((async, session, engine) {
      Object? failure;
      unawaited(
        session
            .captureVideoFrame(timeout: const Duration(seconds: 1))
            .then<void>(
              (_) {},
              onError: (Object error) {
                failure = error;
              },
            ),
      );
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 1))
        ..flushMicrotasks();
      expect(failure, isA<TimeoutException>());
      expect(session.canCaptureVideoFrame, isFalse);
      VideoFrame? second;
      unawaited(session.captureVideoFrame().then((value) => second = value));
      async.flushMicrotasks();
      expect(second, isNull);
      expect(engine.pending, hasLength(1));
      engine.pending.single.complete(_png);
      async.flushMicrotasks();
      expect(session.canCaptureVideoFrame, isTrue);
      unawaited(session.captureVideoFrame());
      async.flushMicrotasks();
      expect(engine.pending, hasLength(2));
      engine.pending.last.complete(_png);
      async.flushMicrotasks();
    });
  });
  test('a new line does not await an old capture and valid late pixels are discarded', () {
    _run((async, session, engine) {
      VideoFrame? frame;
      var replied = false;
      unawaited(
        session.captureVideoFrame().then((value) {
          frame = value;
          replied = true;
        }),
      );
      async.flushMicrotasks();
      var replaced = false;
      unawaited(session.selectLine(1).then((_) => replaced = true));
      async.flushMicrotasks();
      expect(replaced, isTrue);
      expect(engine.inner.opens, hasLength(2));
      expect(engine.pending.single.isCompleted, isFalse);
      engine.pending.single.complete(_png);
      async.flushMicrotasks();
      expect(replied, isTrue);
      expect(frame, isNull);
    });
  });
  test('dispose never waits for capture, and its late valid PNG cannot outlive ownership', () {
    _run((async, session, engine) {
      VideoFrame? frame;
      var replied = false;
      unawaited(
        session.captureVideoFrame().then((value) {
          frame = value;
          replied = true;
        }),
      );
      async.flushMicrotasks();
      var disposed = false;
      unawaited(session.dispose().then((_) => disposed = true));
      async.flushMicrotasks();
      expect(disposed, isTrue);
      expect(engine.pending.single.isCompleted, isFalse);
      engine.pending.single.complete(_png);
      async.flushMicrotasks();
      expect(replied, isTrue);
      expect(frame, isNull);
      expect(session.canCaptureVideoFrame, isFalse);
    });
  });
  test('an interruption or audio-only switch revokes pending pixels without a screenshot fallback', () {
    for (final audioOnly in [false, true]) {
      _run((async, session, engine) {
        VideoFrame? frame;
        var replied = false;
        unawaited(
          session.captureVideoFrame().then((value) {
            frame = value;
            replied = true;
          }),
        );
        async.flushMicrotasks();
        if (audioOnly) {
          unawaited(session.setAudioOnly(enabled: true));
        } else {
          session.beginInterruption();
        }
        async.flushMicrotasks();
        engine.pending.single.complete(_png);
        async.flushMicrotasks();
        expect(replied, isTrue);
        expect(frame, isNull);
        expect(session.canCaptureVideoFrame, isFalse);
      });
    }
  });
  test('unsupported engines and truncated native replies do not fabricate a frame', () {
    fakeAsync((async) {
      final engine = FakeEngine();
      final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
      unawaited(session.open(PlaybackRequest(site: SiteIds.bilibili, plan: _plan)));
      async.flushMicrotasks();
      expect(session.canCaptureVideoFrame, isFalse);
      VideoFrame? result;
      unawaited(session.captureVideoFrame().then((value) => result = value));
      async.flushMicrotasks();
      expect(result, isNull);
      unawaited(session.dispose());
      async.flushMicrotasks();
    });
    expect(VideoFrame.fromPng(Uint8List.sublistView(_png, 0, _png.length - 1)), isNull);
    final huge = Uint8List.fromList(_png);
    ByteData.sublistView(huge).setUint32(16, 0x7fffffff);
    expect(VideoFrame.fromPng(huge), isNull);
  });

  test('capture release never replays a terminal completion notification', () {
    fakeAsync((async) {
      final engine = _CaptureEngine();
      final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
      unawaited(
        session.open(
          PlaybackRequest(
            site: SiteIds.bilibili,
            plan: PlaybackPlan.of(
              LivePlayUrlResolution.lines(const [LivePlayLine('https://generated.invalid/finite.mp4')]),
              onDemand: true,
            ),
          ),
        ),
      );
      async.flushMicrotasks();
      final states = <PlaybackStatus>[];
      final subscription = session.states.listen((state) => states.add(state.status));
      unawaited(session.captureVideoFrame());
      async.flushMicrotasks();
      engine.inner.emit(const EngineCompleted());
      async.flushMicrotasks();
      expect(states.where((state) => state == PlaybackStatus.completed), hasLength(1));
      engine.pending.single.complete(_png);
      async.flushMicrotasks();
      expect(session.state.status, PlaybackStatus.completed);
      expect(session.canCaptureVideoFrame, isFalse);
      expect(
        states.where((state) => state == PlaybackStatus.completed),
        hasLength(1),
        reason: 'capability refresh must not advance an episode or close its journal twice',
      );
      unawaited(subscription.cancel());
      unawaited(session.dispose());
      async.flushMicrotasks();
    });
  });
}
