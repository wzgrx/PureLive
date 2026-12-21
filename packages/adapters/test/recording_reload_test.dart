import 'dart:io';

import 'package:astra_adapters/recordings.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
