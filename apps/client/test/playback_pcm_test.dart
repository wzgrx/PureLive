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

void main() {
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
    },
    skip: Platform.environment['PURELIVE_TEST_FFMPEG'] != '1',
  );
}
