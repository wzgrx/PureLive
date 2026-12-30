import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';

void main() {
  group('G01.5: playback stats', () {
    test('decode probe reads hwdec only for software decoding', () async {
      for (final (actual, requested, expected) in [
        ('mediacodec', null, HardwareDecodeStatus.zeroCopy),
        ('mediacodec-copy', null, HardwareDecodeStatus.copy),
        ('no', 'auto', HardwareDecodeStatus.fallbackToSoftware),
        ('no', 'no', HardwareDecodeStatus.software),
        ('none', 'auto', HardwareDecodeStatus.fallbackToSoftware),
        ('  ', null, HardwareDecodeStatus.unknown),
      ]) {
        final reads = <String>[];
        final status = await readHardwareDecodeStatus((name) async {
          reads.add(name);
          return name == 'hwdec-current' ? actual : requested!;
        });
        expect(status, expected);
        expect(reads, ['hwdec-current', if (requested != null) 'hwdec']);
      }
    });

    test('decode probe reports unknown on error or timeout', () async {
      final error = await readHardwareDecodeStatus((_) => throw StateError('disposed'));
      expect(error, HardwareDecodeStatus.unknown);
      final timeout = await readHardwareDecodeStatus((_) => Completer<String>().future, timeout: Duration.zero);
      expect(timeout, HardwareDecodeStatus.unknown);
    });

    test('small native builds keep codec names when long descriptions are absent', () async {
      final stats = await readPlaybackStats(
        (name) async => switch (name) {
          'video-format' => 'h264',
          'audio-codec-name' => 'aac',
          _ => '',
        },
      );
      expect(stats.videoCodec, 'h264');
      expect(stats.audioCodec, 'aac');
    });

    test('reads the properties the playback information panel shows', () async {
      final properties = {
        'video-params/w': '2560',
        'video-params/h': '1440',
        'video-format': 'hevc',
        'video-codec': 'hevc (Main) / H.265',
        'metadata/by-key/encoder': 'obs-output module (libobs version 32.2.1)',
        'audio-params/samplerate': '48000',
        'audio-params/channel-count': '2',
        'audio-bitrate': '160000',
        'audio-codec': 'aac (LC)',
        'frame-drop-count': '2',
        'estimated-frame-number': '503',
        'demuxer-cache-duration': '6.40',
        'cache-speed': '375000',
        'mpv-version': 'mpv 0.41.0',
        'ffmpeg-version': '9.0.2',
        'hwdec-current': 'videotoolbox-copy',
        'hwdec': 'videotoolbox-copy',
      };
      final stats = await readPlaybackStats((property) async => properties[property] ?? '');
      expect(stats.width, 2560);
      expect(stats.height, 1440);
      expect(stats.videoFormat, 'hevc');
      expect(stats.videoCodec, 'hevc (Main) / H.265');
      expect(stats.encoder, 'obs-output module (libobs version 32.2.1)');
      expect(stats.sampleRate, 48000);
      expect(stats.channels, 2);
      expect(stats.audioBitrate, 160000);
      expect(stats.audioCodec, 'aac (LC)');
      expect(stats.droppedFrames, 2);
      expect(stats.decodedFrames, 503);
      expect(stats.bufferSeconds, 6.4);
      expect(stats.downloadBytesPerSecond, 375000);
      expect(stats.mpvVersion, 'mpv 0.41.0');
      expect(stats.ffmpegVersion, '9.0.2');
      expect(stats.hardwareDecoder, 'videotoolbox-copy');
      expect(stats.requestedHardwareDecoder, 'videotoolbox-copy');
      expect(stats.hardwareInterop, isNull, reason: 'copy decode does not require GPU interop');
    });

    test('interop accepts a bounded native driver list without replacing actual decoding with its request', () async {
      final stats = await readPlaybackStats(
        (name) async => switch (name) {
          'hwdec-current' => 'no',
          'hwdec' => 'vulkan-copy',
          'hwdec-interop' => ' VAAPI-EGL , drmprime ',
          _ => '',
        },
      );
      expect(stats.hardwareInterop, 'vaapi-egl,drmprime');
      expect(stats.hardwareDecoder, 'no');
      expect(stats.requestedHardwareDecoder, 'vulkan-copy');
    });

    test('interop refuses empty items, controls, paths, URLs and oversized native lists', () async {
      final values = [
        '',
        'a,,b',
        ',a',
        'a,',
        'a,https://example.invalid/private',
        'a,/home/private/driver',
        'a,b\nunsafe',
        'a,b\tunsafe',
        'a,b\u007funsafe',
        List.filled(9, 'a').join(','),
        List.filled(65, 'a').join(),
        List.filled(8, List.filled(64, 'a').join()).join(','),
      ];
      for (final value in values) {
        final stats = await readPlaybackStats((name) async => name == 'hwdec-interop' ? value : '');
        expect(stats.hardwareInterop, isNull);
      }
    });

    test('a missing, blank, malformed or failed property is null', () async {
      final stats = await readPlaybackStats((property) async {
        if (property == 'video-params/w') throw StateError('no native player');
        return switch (property) {
          'video-params/h' => '  ',
          'audio-params/samplerate' => 'not a number',
          'audio-params/channel-count' => '-1',
          'video-format' => '  h264  ',
          _ => '',
        };
      });
      expect(stats.width, isNull);
      expect(stats.height, isNull);
      expect(stats.sampleRate, isNull);
      expect(stats.channels, isNull);
      expect(stats.videoFormat, 'h264', reason: 'a present string is trimmed, not parsed');
      expect(stats.encoder, isNull);
      expect(stats.droppedFrames, isNull);
      expect(stats.decodedFrames, isNull);
      expect(stats.bufferSeconds, isNull);
      expect(stats.downloadBytesPerSecond, isNull);
    });

    test('a property that never answers times out; the rest of the snapshot still arrives', () {
      fakeAsync((async) {
        PlaybackStats? stats;
        unawaited(
          readPlaybackStats((property) async {
            if (property == 'video-params/w') return await Completer<String>().future;
            return property == 'video-format' ? 'h264' : '';
          }, timeout: const Duration(seconds: 1)).then((value) => stats = value),
        );
        async.elapse(const Duration(seconds: 2));
        expect(stats, isNotNull);
        final value = stats!;
        expect(value.width, isNull);
        expect(value.videoFormat, 'h264');
      });
    });

    test('the encoder comes from metadata/by-key first, else the metadata list', () async {
      final direct = await readPlaybackStats((property) async {
        return switch (property) {
          'metadata/by-key/encoder' => 'obs-output module (libobs version 32.2.1)',
          'metadata' => 'encoder=ignored',
          _ => '',
        };
      });
      expect(direct.encoder, 'obs-output module (libobs version 32.2.1)');

      final list = await readPlaybackStats((property) async {
        return switch (property) {
          'metadata' => 'title=Room\nEncoder=obs-output module (libobs version 32.2.1)\n',
          _ => '',
        };
      });
      expect(list.encoder, 'obs-output module (libobs version 32.2.1)');

      final none = await readPlaybackStats((property) async => '');
      expect(none.encoder, isNull);
    });

    test('dropped and decoded frames fall back to the decoder and the frame count', () async {
      final stats = await readPlaybackStats((property) async {
        return switch (property) {
          'frame-drop-count' => '',
          'decoder-frame-drop-count' => '3',
          'estimated-frame-number' => '',
          'estimated-frame-count' => '100',
          _ => '',
        };
      });
      expect(stats.droppedFrames, 3);
      expect(stats.decodedFrames, 100);

      final zero = await readPlaybackStats((property) async {
        return switch (property) {
          'frame-drop-count' => '0',
          'estimated-frame-number' => '0',
          _ => '',
        };
      });
      expect(zero.droppedFrames, 0);
      expect(zero.decodedFrames, 0);
    });

    test('an engine without a native player reports no values instead of throwing', () async {
      final stats = await readPlaybackStats((property) async => throw StateError('disposed'));
      expect(stats.width, isNull);
      expect(stats.encoder, isNull);
      expect(stats.mpvVersion, isNull);
    });

    test('issue300: parses comma-separated hwdec requests, current-vo, gpu-context and fallback status', () async {
      final zeroCopy = await readPlaybackStats(
        (name) async => switch (name) {
          'current-vo' => 'libmpv',
          'gpu-context' => 'wayland',
          'hwdec-current' => 'vaapi',
          'hwdec' => 'vaapi,auto-copy',
          'hwdec-interop' => 'vaapi-egl',
          _ => '',
        },
      );
      expect(zeroCopy.videoOutput, 'libmpv');
      expect(zeroCopy.gpuContext, 'wayland');
      expect(zeroCopy.hardwareDecoder, 'vaapi');
      expect(zeroCopy.requestedHardwareDecoder, 'vaapi,auto-copy');
      expect(zeroCopy.hardwareDecodeStatus, HardwareDecodeStatus.zeroCopy);
      expect(
        zeroCopy.hardwareDiagnosticSummary,
        'vo=libmpv gpu-context=wayland hwdec=vaapi requested=vaapi,auto-copy interop=vaapi-egl',
      );

      final copyBack = await readPlaybackStats(
        (name) async => switch (name) {
          'vo' => 'libmpv',
          'hwdec-current' => 'vaapi-copy',
          'hwdec' => 'vaapi,vaapi-copy',
          _ => '',
        },
      );
      expect(copyBack.videoOutput, 'libmpv', reason: 'falls back to vo when current-vo is empty');
      expect(copyBack.hardwareDecodeStatus, HardwareDecodeStatus.copy);

      final fallback = await readPlaybackStats(
        (name) async => switch (name) {
          'current-vo' => 'gpu-next',
          'gpu-context' => 'waylandvk',
          'hwdec-current' => 'no',
          'hwdec' => 'vaapi,auto-copy',
          _ => '',
        },
      );
      expect(fallback.hardwareDecodeStatus, HardwareDecodeStatus.fallbackToSoftware);
      expect(fallback.hardwareDiagnosticSummary, contains('fallback=software'));

      final explicitSw = await readPlaybackStats(
        (name) async => switch (name) {
          'hwdec-current' => 'no',
          'hwdec' => 'no',
          _ => '',
        },
      );
      expect(explicitSw.hardwareDecodeStatus, HardwareDecodeStatus.software);
      expect(const PlaybackStats().hardwareDecodeStatus, HardwareDecodeStatus.unknown);
      expect(const PlaybackStats().hardwareDiagnosticSummary, isNull);
    });
  });
}
