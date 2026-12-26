import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:pure_live/features/live_play/player/video_frame_export.dart';

import 'live_play_support.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
final Uri _destination = Uri.parse(
  'content://com.android.externalstorage.documents/document/primary%3ADownload%2Fgenerated.png',
);

class _CaptureEngine implements PlayerEngine, VideoFrameCapture {
  final inner = FakeEngine();
  int captures = 0;
  Future<Uint8List?> Function()? answer;
  @override
  Future<Uint8List?> captureVideoFrame() {
    captures++;
    return answer?.call() ?? Future.syncValue(_png);
  }

  @override
  Stream<EngineEvent> get events => inner.events;
  @override
  bool get reportsFrames => false;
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

Future<PlaybackSession> _playing(PlayerEngine engine) async {
  final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
  await session.open(
    PlaybackRequest(
      site: SiteIds.bilibili,
      plan: PlaybackPlan.of(LivePlayUrlResolution.lines(const [LivePlayLine('https://generated.invalid/frame.flv')])),
    ),
  );
  addTearDown(session.dispose);
  return session;
}

void main() {
  test('saves exactly native PNG bytes and preserves the complete content URI without reopening playback', () async {
    final engine = _CaptureEngine();
    final session = await _playing(engine);
    final result = await VideoFrameExportAction().run(
      session: session,
      current: () => true,
      now: DateTime.utc(2026, 12, 4),
      save: (bytes, {required fileName}) async {
        expect(bytes, _png);
        expect(fileName, matches(r'^purelive-frame-[0-9]+\.png$'));
        return _destination;
      },
    );
    expect(result.status, VideoFrameExportStatus.saved);
    expect(result.destination, _destination);
    expect(engine.captures, 1);
    expect(engine.inner.opens, hasLength(1));
    expect(session.state.status, PlaybackStatus.playing);
  });
  for (final fails in [false, true]) {
    test('native save cancel/failure stays distinct and never changes playback, fails=$fails', () async {
      final engine = _CaptureEngine();
      final session = await _playing(engine);
      final result = await VideoFrameExportAction().run(
        session: session,
        current: () => true,
        save: (bytes, {required fileName}) async {
          if (fails) throw StateError('generated save failure');
          return null;
        },
      );
      expect(result.status, fails ? VideoFrameExportStatus.failed : VideoFrameExportStatus.cancelled);
      expect(result.destination, isNull);
      expect(engine.inner.opens, hasLength(1));
      expect(session.state.status, PlaybackStatus.playing);
    });
  }
  test('another menu activation cannot capture or open a second picker while the first save is pending', () async {
    final engine = _CaptureEngine();
    final session = await _playing(engine);
    final action = VideoFrameExportAction();
    final entered = Completer<void>();
    final gate = Completer<Uri?>();
    var saves = 0;
    Future<Uri?> save(Uint8List bytes, {required String fileName}) {
      saves++;
      entered.complete();
      return gate.future;
    }

    final first = action.run(session: session, current: () => true, save: save);
    await entered.future.timeout(const Duration(seconds: 1));
    final second = await action.run(session: session, current: () => true, save: save);
    expect(second.status, VideoFrameExportStatus.busy);
    expect(engine.captures, 1);
    expect(saves, 1);
    gate.complete(_destination);
    expect((await first).status, VideoFrameExportStatus.saved);
  });
  test('a room ownership change during capture never reaches the native save dialog', () async {
    final gate = Completer<Uint8List?>();
    final engine = _CaptureEngine()..answer = () => gate.future;
    final session = await _playing(engine);
    var current = true;
    var saves = 0;
    final result = VideoFrameExportAction().run(
      session: session,
      current: () => current,
      save: (bytes, {required fileName}) async {
        saves++;
        return _destination;
      },
    );
    current = false;
    gate.complete(_png);
    expect((await result).status, VideoFrameExportStatus.cancelled);
    expect(saves, 0);
  });
  test('missing native capability or malformed native pixels never fall back to a UI image', () async {
    for (final engine in <PlayerEngine>[
      FakeEngine(),
      _CaptureEngine()..answer = () => Future.syncValue(Uint8List(40)),
    ]) {
      final session = await _playing(engine);
      var saves = 0;
      final result = await VideoFrameExportAction().run(
        session: session,
        current: () => true,
        save: (bytes, {required fileName}) async {
          saves++;
          return _destination;
        },
      );
      expect(result.status, VideoFrameExportStatus.unavailable);
      expect(saves, 0);
    }
  });
}
