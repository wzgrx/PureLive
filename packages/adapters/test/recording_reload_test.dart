import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_adapters/recordings.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a texture lost before the first frame never starts the encoder',
    () async {
      final root = await Directory.systemTemp.createTemp('astra-empty-');
      addTearDown(() => root.delete(recursive: true));
      final clip = await DiskArchive(root).createMirrorClip();
      var started = false;
      await expectLater(
        clip.encodeDesktop(
          width: 160,
          height: 90,
          active: () => true,
          onStarted: () => started = true,
          readFrame: () async => throw StateError('no texture'),
        ),
        throwsStateError,
      );
      expect(started, isFalse);
      expect(await clip.pending.exists(), isFalse);
      expect(await clip.interrupt(), isFalse);
    },
  );

  test(
    'desktop keeps static live time and new pixels but omits an unconfirmed frozen tail',
    () async {
      final root = await Directory.systemTemp.createTemp('astra-presence-');
      addTearDown(() => root.delete(recursive: true));
      final archive = DiskArchive(root);
      final clip = await archive.createMirrorClip();
      final clock = Stopwatch();
      var frame = 0;
      var lastChange = Duration.zero;
      final end = await clip.encodeDesktop(
        width: 160,
        height: 90,
        active: () => frame < 28,
        onStarted: clock.start,
        // A short interruption, then the same still image is confirmed again.
        // The video can also advance while the control channel is missing.
        peerPulse: () => frame <= 3
            ? Duration.zero
            : frame >= 8 && frame <= 10 ? const Duration(seconds: 1) : null,
        readFrame: () async {
          frame++;
          if (frame == 13) lastChange = clock.elapsed;
          final pixels = Uint8List(160 * 90 * 4);
          return pixels..fillRange(0, pixels.length, frame < 13 ? 40 : 210);
        },
      );
      expect(end, MirrorCaptureEnd.stopped);
      await clip.finish(keep: true);
      final movie = archive.open((await archive.list()).single).link!.toFilePath();
      final decoded = await Process.run('ffmpeg', [
        '-v', 'error', '-xerror', '-i', movie, '-vf', 'scale=1:1',
        '-pix_fmt', 'gray', '-f', 'rawvideo', 'pipe:1',
      ], stdoutEncoding: null);
      expect(decoded.exitCode, 0);
      final samples = decoded.stdout as List<int>;
      expect(samples.first, lessThan(80));
      expect(samples.last, greaterThan(160));
      // Wall-clock encoding fills the recovered interval, not the last
      // fifteen identical samples after both signals disappear.
      expect(samples.length / 12, closeTo(lastChange.inMilliseconds / 1000, 0.5));
    },
    skip: Platform.environment['PURELIVE_TEST_FFMPEG'] != '1',
  );

  test(
    'manual stop preserves a still screen before the second peer pulse',
    () async {
      final root = await Directory.systemTemp.createTemp('astra-still-');
      addTearDown(() => root.delete(recursive: true));
      final archive = DiskArchive(root);
      final clip = await archive.createMirrorClip();
      var frames = 0;
      await clip.encodeDesktop(
        width: 160,
        height: 90,
        active: () => frames < 14,
        onStarted: () {},
        peerPulse: () => Duration.zero,
        readFrame: () async {
          frames++;
          return Uint8List(160 * 90 * 4);
        },
      );
      await clip.finish(keep: true);
      final saved = (await archive.list()).single;
      final duration = await Process.run('ffprobe', [
        '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0',
        archive.open(saved).link!.toFilePath(),
      ]);
      expect(duration.exitCode, 0);
      expect(double.parse(duration.stdout as String), greaterThan(0.7));
    },
    skip: Platform.environment['PURELIVE_TEST_FFMPEG'] != '1',
  );

  for (final stopping in [false, true]) {
    test(
      'desktop flushes buffered frames when the texture disappears (stop=$stopping)',
      () async {
        final root = await Directory.systemTemp.createTemp('astra-texture-');
        addTearDown(() => root.delete(recursive: true));
        final clip = await DiskArchive(root).createMirrorClip();
        var active = true;
        var frames = 0;
        final end = await clip.encodeDesktop(
          width: 160,
          height: 90,
          active: () => active,
          onStarted: () {},
          readFrame: () async {
            if (frames == 6) {
              active = !stopping;
              throw StateError('texture detached');
            }
            final pixels = Uint8List(160 * 90 * 4);
            return pixels..fillRange(0, pixels.length, 40 + frames++ * 20);
          },
        );
        expect(
          end,
          stopping ? MirrorCaptureEnd.stopped : MirrorCaptureEnd.sourceLost,
        );
        await clip.finish(keep: true);
        final archive = DiskArchive(root);
        final saved = (await archive.list()).single;
        expect(saved.incomplete, isFalse);
        final probe = await Process.run('ffprobe', [
          '-v',
          'error',
          '-count_frames',
          '-show_entries',
          'stream=codec_name,nb_read_frames',
          '-of',
          'json',
          archive.open(saved).link!.toFilePath(),
        ]);
        expect(probe.exitCode, 0, reason: probe.stderr.toString());
        expect(probe.stderr, isEmpty);
        final track =
            (jsonDecode(probe.stdout as String)['streams'] as List).single;
        expect(track['codec_name'], 'h264');
        // Wall-clock timestamps can duplicate frames on a slow host.
        expect(
          int.parse(track['nb_read_frames'] as String),
          greaterThanOrEqualTo(frames),
        );
      },
      skip: Platform.environment['PURELIVE_TEST_FFMPEG'] != '1',
    );
  }

  test(
    'desktop interruption recovers only committed frames and keeps the source',
    () async {
      final root = await Directory.systemTemp.createTemp('astra-prefix-');
      addTearDown(() => root.delete(recursive: true));
      final archive = DiskArchive(root);
      final clip = await archive.createMirrorClip();
      var frames = 0;
      await clip.encodeDesktop(
        width: 160,
        height: 90,
        active: () => frames < 8,
        onStarted: () {},
        readFrame: () async {
          final pixels = Uint8List(160 * 90 * 4);
          return pixels..fillRange(0, pixels.length, 40 + frames++ * 12);
        },
      );
      expect(await archive.list(), isEmpty);
      expect(await clip.interrupt(), isTrue);
      final confirmed = await clip.pending.length();
      await clip.pending.writeAsBytes([9, 0, 1], mode: FileMode.append);
      final original = await clip.pending.readAsBytes();
      final reopened = DiskArchive(root);
      final partial = (await reopened.list()).single;
      expect(partial.incomplete, isTrue);
      expect(partial.pendingRemux, isFalse);
      expect(partial.recoveryBytes, confirmed);
      final restored = await reopened.remux(partial);
      expect(restored.recovered, isTrue);
      expect(await clip.pending.readAsBytes(), original);
      final movie = reopened.open(restored).link!.toFilePath();
      final decoded = await Process.run('ffmpeg', [
        '-v', 'error', '-xerror', '-i', movie, '-f', 'null', '-',
      ]);
      expect(decoded.exitCode, 0, reason: decoded.stderr.toString());
      final scanned = await DiskArchive(root).list();
      expect(scanned.singleWhere((f) => f.incomplete).recoveryBytes, 0);
      expect(scanned.singleWhere((f) => !f.incomplete).recovered, isTrue);
    },
    skip: Platform.environment['PURELIVE_TEST_FFMPEG'] != '1',
  );

  test(
    'a blocked mirror movie keeps both files and retries after restart',
    () async {
      final root = await Directory.systemTemp.createTemp('astra-mirror-');
      addTearDown(() => root.delete(recursive: true));
      final archive = DiskArchive(root);
      final clip = await archive.createMirrorClip();
      List<int> box(String name, List<int> data) => [
        0,
        0,
        0,
        8 + data.length,
        ...name.codeUnits,
        ...data,
      ];
      final handler = box('hdlr', [...List.filled(8, 0), ...'vide'.codeUnits]);
      final movie = [
        ...box('ftyp', 'isom0000'.codeUnits),
        ...box('moov', box('trak', box('mdia', handler))),
        ...box('mdat', [1, 2, 3]),
      ];
      await clip.pending.writeAsBytes(movie);
      expect(await archive.list(), isEmpty);
      final target = File.fromUri(
        clip.pending.parent.uri.resolve('${clip.id}.mp4'),
      );
      await target.writeAsString('existing');
      await expectLater(clip.finish(keep: true), throwsA(isA<Failure>()));
      expect(await clip.interrupt(), isTrue);
      final reopened = DiskArchive(root);
      expect((await reopened.list()).where((f) => f.incomplete), hasLength(1));
      expect(await target.readAsString(), 'existing');
      await target.rename('${target.path}.other');
      expect((await reopened.list()).single.incomplete, isFalse);
      expect(await target.readAsBytes(), movie);
    },
  );

  test(
    'unsealed mirror data stays incomplete, an empty start leaves no tag',
    () async {
      final root = await Directory.systemTemp.createTemp('astra-interrupted-');
      addTearDown(() => root.delete(recursive: true));
      final archive = DiskArchive(root);
      final empty = await archive.createMirrorClip();
      await empty.pending.create();
      expect(await empty.interrupt(), isFalse);
      expect(await empty.pending.parent.list().toList(), isEmpty);

      final clip = await archive.createMirrorClip();
      await clip.pending.writeAsBytes([0, 0, 0, 8]);
      // Another process opens the archive without a successful encoder close.
      expect((await DiskArchive(root).list()).single.incomplete, isTrue);
      await expectLater(clip.finish(keep: true), throwsA(isA<Failure>()));
      await clip.finish(keep: false);
      expect((await archive.list()).single.incomplete, isTrue);
      expect(await clip.pending.readAsBytes(), [0, 0, 0, 8]);
    },
  );

  for (final failed in [false, true]) {
    test('short live window polls while reads are pending, ordered commit (failure=$failed)', () async {
      final root = await Directory.systemTemp.createTemp('astra-window-');
      addTearDown(() => root.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final refreshed = Completer<void>();
      final requested = <int>[];
      var polls = 0;
      server.listen((request) async {
        final reply = request.response;
        final path = request.uri.pathSegments.single;
        if (path == 'live.m3u8') {
          final first = ++polls == 1 ? 1 : 2;
          reply.writeln('#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXT-X-MEDIA-SEQUENCE:$first');
          for (int i = first; i < first + 3; i++) {
            reply.writeln('#EXTINF:1,\n$i.ts');
          }
          if (first == 2) {
            reply.writeln('#EXT-X-ENDLIST');
            refreshed.complete();
          }
        } else {
          final n = int.parse(path.split('.').first);
          requested.add(n);
          if (n == 1) await refreshed.future.timeout(const Duration(seconds: 5));
          if (failed && n == 2) {
            reply.statusCode = 404;
          } else {
            reply.add([0x47, 1, 0, 0x10 + n, ...List.filled(184, 0)]);
          }
        }
        await reply.close();
      });
      final archive = DiskArchive(root);
      final job = archive.begin(
        Room(RoomId('direct', 'window'), name: 'Local', title: 'Live'),
        Line(Uri.http('127.0.0.1:'+server.port.toString(), '/live.m3u8')),
        limit: 0, gifts: false,
      );
      addTearDown(job.stop);
      final take = await job.result;
      expect(polls, 2);
      expect(requested.toSet().length, requested.length);
      final data = await File(archive.open(take).link!.toFilePath()).readAsBytes();
      expect([for (int i = 3; i < data.length; i += 188) data[i]],
          failed ? [17] : [17, 18, 19, 20]);
      final outcome = job as CaptureOutcome;
      expect(outcome.unexpectedEnd, failed);
      expect(outcome.failure?.httpStatus, failed ? 404 : null);
    });
  }

  for (final renew in [true, false]) {
    test(
      renew
          ? 'an in-flight 410 can hand off without duplicating the last packet'
          : 'a changed overlapping segment stops the writer after a 503 retry',
      () async {
        final root = await Directory.systemTemp.createTemp('astra-live-');
        addTearDown(() => root.delete(recursive: true));
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final url = Uri.http(
          '127.0.0.1:' + server.port.toString(),
          '/live.m3u8',
        );
        final media = <String>[];
        var polls = 0;
        late final CaptureHandle job;
        server.listen((request) async {
          final reply = request.response;
          final part = request.uri.pathSegments.single;
          if (part == 'live.m3u8') {
            polls++;
            if (renew && polls == 2) {
              (job as RenewableCapture).offerRecording(
                Line(url.replace(query: 'fresh')),
                () => true,
              );
              reply.statusCode = 410;
            } else {
              reply.writeln('#EXTM3U\n#EXT-X-TARGETDURATION:1');
              if (!renew && polls == 1) {
                reply.writeln('#EXT-X-MEDIA-SEQUENCE:29');
                reply.writeln('#EXTINF:1,\nolder.ts\n#EXT-X-DISCONTINUITY');
              } else {
                reply.writeln('#EXT-X-MEDIA-SEQUENCE:30');
                if (!renew) reply.writeln('#EXT-X-DISCONTINUITY-SEQUENCE:1');
              }
              reply.writeln('#EXT-X-PROGRAM-DATE-TIME:2026-01-01T09:00:00Z');
              reply.writeln('#EXTINF:1,\na.ts?v=$polls');
              final done = polls >= (renew ? 4 : 3);
              if (!renew && done) {
                reply.writeln('#EXTINF:1,\nreplaced.ts\n#EXTINF:1,\nc.ts');
              } else if (polls > 1) {
                reply.writeln('#EXTINF:1,\nb.ts');
              }
              if (done) reply.writeln('#EXT-X-ENDLIST');
            }
          } else {
            media.add(part);
            if (!renew && part == 'b.ts' && media.length == 2) {
              reply.statusCode = 503;
            } else {
              // One transport packet per item makes replays observable.
              reply.add([
                0x47,
                0x01,
                0x00,
                part == 'a.ts' ? 0x10 : 0x11,
                ...List.filled(184, 0),
              ]);
            }
          }
          await reply.close();
        });
        // Exercise both a fresh directory and a reused host whose display
        // name differs only by case. Directory URIs include a trailing slash.
        if (renew) {
          await Directory.fromUri(root.uri.resolve('direct/local/'))
              .create(recursive: true);
        }
        final archive = DiskArchive(renew ? Directory.fromUri(root.uri) : root);
        job = archive.begin(
          Room(RoomId('direct', 'fixture'), name: 'Local', title: 'Live'),
          Line(url),
          limit: 0,
          gifts: false,
        );
        addTearDown(job.stop);
        final take = await job.result;
        expect(media, ['a.ts', 'b.ts', if (!renew) 'b.ts']);
        expect(take.size, 376);
        expect(take.incomplete, isFalse);
        expect((await archive.list()).single.id, take.id);
        final reopened = DiskArchive(root);
        final saved = (await reopened.list()).single;
        expect(saved.id, take.id);
        expect(saved.size, take.size);
        expect(reopened.open(saved).link, archive.open(take).link);
        expect((job as CaptureOutcome).unexpectedEnd, !renew);
      },
    );
  }
}
