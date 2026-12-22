import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra/playback_pcm.dart';
import 'package:astra/recording_pcm.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_adapters/playlist_relay.dart';
import 'package:flutter_test/flutter_test.dart';

class _Relay implements ObservableLocalPlaylist {
  @override
  bool get fragmentedFlv => false;
  HlsObservedSegmentObserver? tap;
  @override
  void setObservedSegmentObserver(HlsObservedSegmentObserver? observer) =>
      tap = observer;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DirectRelay extends _Relay implements DirectLivePlaylist {
  @override
  int observedBytes = 0;
}

class _ArchiveRelay extends _Relay implements ArchivePlaylist {
  @override
  Duration get length => const Duration(seconds: 1);
}

void main() {
  testWidgets('only a progressing direct segment gets one extra startup interval', (tester) async {
    for (final progressing in [false, true]) {
      final relay = _DirectRelay();
      final source = PlaybackPcm.forInput(
        relay: relay, localFile: null, position: () => Duration.zero,
      )!;
      final events = <AudioSourceEnded>[];
      var finished = false;
      source.open(const AudioRequest(epoch: TranslationEpoch())).listen(
        (event) { if (event is AudioSourceEnded) events.add(event); },
        onDone: () => finished = true,
      );
      await tester.pump();
      if (progressing) relay.observedBytes++;
      await tester.pump(const Duration(seconds: 15));
      if (progressing) {
        expect(events, isEmpty);
        expect(relay.tap, isNotNull);
        relay.observedBytes++;
        await tester.pump(const Duration(seconds: 15));
      }
      expect(events.single.reason, 'live_audio_timeout');
      expect(relay.tap, isNull);
      expect(finished, isTrue);
      await source.close();
    }
  }, skip: !PlaybackPcm.supported, timeout: const Timeout(Duration(seconds: 10)));

  test('native recording conversion preserves phase across packet boundaries', () {
    final samples = Int16List(4410 * 2);
    for (var i = 0; i < samples.length; i += 2) {
      samples[i] = 1200;
      samples[i + 1] = -400;
    }
    final bytes = samples.buffer.asUint8List();
    for (final rate in [16000, 24000]) {
      final reader = RecordingMonoConverter(offsetUs: 0, rate: rate);
      final out = BytesBuilder();
      for (var i = 0; i < 4410; i += 147) {
        out.add(reader.convert(i * 1000000 ~/ 44100, 44100, 2,
            Uint8List.sublistView(bytes, i * 4, (i + 147) * 4)));
      }
      final normalized = Int16List.sublistView(out.takeBytes());
      expect(normalized.length, rate ~/ 10);
      expect(normalized, everyElement(400));
    }
  });

  test('a recording seek discards preroll and rejects corrupt PCM', () {
    final reader = RecordingMonoConverter(offsetUs: 50000, rate: 16000);
    expect(reader.convert(0, 48000, 2, Uint8List(4800 * 4)), hasLength(1600));
    expect(() => reader.convert(100000, 48000, 2, Uint8List(3)), throwsFormatException);
    expect(() => reader.convert(4000000, 48000, 2, Uint8List(4)), throwsFormatException);
  });

  test('translation never opens a network address as a local media file', () {
    for (final source in [
      'https://example.org/video.mp4',
      'file://remote/video.mp4',
      'file:///list.m3u8',
    ]) {
      expect(
        PlaybackPcm.forInput(
          relay: null,
          localFile: Uri.parse(source),
          position: () => Duration.zero,
        ),
        isNull,
      );
    }
  });
  test('a retired replay binding never attaches an audio observer', () async {
    final relay = _ArchiveRelay();
    final source = PlaybackPcm.forInput(
      relay: relay, localFile: null, position: () => null,
    )!;
    addTearDown(source.close);
    final result = await source.open(const AudioRequest(epoch: TranslationEpoch())).single;
    expect(result, isA<AudioSourceEnded>());
    expect((result as AudioSourceEnded).reason, 'playback_transition');
    expect(relay.tap, isNull);
  }, skip: !(Platform.isWindows || Platform.isLinux || Platform.isMacOS || Platform.isIOS));

  test(
    'passive playback tap decodes existing TS bytes and unhooks on cancel',
    () async {
      final relay = _Relay();
      final result = await Process.run('ffmpeg', [
        '-loglevel',
        'error',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=1',
        '-c:a',
        'aac',
        '-f',
        'mpegts',
        'pipe:1',
      ], stdoutEncoding: null);
      expect(result.exitCode, 0);
      final source = PlaybackPcm.forInput(
        relay: relay,
        localFile: null,
        position: () => const Duration(seconds: 12),
      )!;
      addTearDown(source.close);
      expect(relay.tap, isNull);
      final events = source.open(const AudioRequest(epoch: TranslationEpoch()));
      final first = events
          .where((e) => e is AudioFrameEvent)
          .cast<AudioFrameEvent>()
          .first;
      relay.tap!(
        HlsObservedSegment(
          uri: Uri.parse('https://example.invalid/cached.ts'),
          bytes: Uint8List.fromList(result.stdout as List<int>),
          sequence: 4,
          durationUs: 1000000,
          mediaStartUs: 0,
          discontinuity: false,
        ),
      );
      final frame = (await first.timeout(const Duration(seconds: 10))).frame;
      expect(frame.format, AudioFormat.pcm16kMono);
      expect(frame.mediaStartUs.us, 12000000);
      expect(frame.data.any((b) => b != 0), isTrue);
      await source.close();
      expect(relay.tap, isNull);

      // Replay uses the same payload but a stationary decoder must put
      // backpressure on recognition, even while FFmpeg can read ahead.
      final archive = _ArchiveRelay();
      var position = Duration.zero;
      final replay = PlaybackPcm.forInput(
        relay: archive, localFile: null, position: () => position,
      )!;
      addTearDown(replay.close);
      final started = Completer<void>(), advanced = Completer<void>();
      var latest = -1;
      final subscription = replay.open(const AudioRequest(epoch: TranslationEpoch())).listen((e) {
        if (e is AudioFrameEvent) fail('audio escaped the old seek epoch');
      });
      // The player fetches during a drag. Retiring the old consumer must
      // leave the new observer alive, even if another drag supersedes it.
      replay.prepareArchiveSeek(const Duration(milliseconds: 240));
      final stale = archive.tap!;
      await subscription.cancel();
      replay.prepareArchiveSeek(Duration.zero);
      final fresh = archive.tap!;
      stale(HlsObservedSegment(
        uri: Uri.parse('https://example.invalid/expired.ts'),
        bytes: Uint8List(188), sequence: 0, durationUs: 1000000,
        mediaStartUs: 0, discontinuity: false,
      ));
      fresh(HlsObservedSegment(
        uri: Uri.parse('https://example.invalid/replay.ts'),
        bytes: Uint8List.fromList(result.stdout as List<int>),
        sequence: 0, durationUs: 1000000, mediaStartUs: 0, discontinuity: false,
      ));
      expect(latest, -1);
      final resumed = replay.open(const AudioRequest(
        epoch: TranslationEpoch(seekEpoch: 2),
      )).listen((event) {
        if (event is! AudioFrameEvent) return;
        expect(event.frame.epoch.seekEpoch, 2);
        latest = event.frame.mediaStartUs.us;
        if (!started.isCompleted) started.complete();
        if (latest >= 800000 && !advanced.isCompleted) advanced.complete();
      });
      addTearDown(resumed.cancel);
      expect(archive.tap, same(fresh));
      await started.future.timeout(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(latest, lessThan(680000));
      position = const Duration(milliseconds: 480);
      await advanced.future.timeout(const Duration(seconds: 5));
    },
    skip: Platform.environment['PURELIVE_TEST_FFMPEG'] != '1',
  );
}
