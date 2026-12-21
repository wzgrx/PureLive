import 'dart:io';

import 'package:astra_adapters/recordings.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
