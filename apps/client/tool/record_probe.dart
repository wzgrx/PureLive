import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/recordings.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_providers/astra_providers.dart';

Future<void> main(List<String> args) async {
  final directory = await Directory.systemTemp.createTemp('astra-record-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final store = RoomStore.open(':memory:');
  final archive = DiskArchive(directory);
  final r = Recorder(Catalog([const DirectSource()]), store, archive, {});
  try {
    final input = await File(args.single).readAsBytes();
    int rounds = 0;
    server.listen((req) async {
      if (req.uri.path == '/live.m3u8') {
        final finalList = rounds++ > 0;
        req.response.write(
          '#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXT-X-MEDIA-SEQUENCE:4\n#EXTINF:1,\nclip.ts\n' +
              (finalList ? '#EXT-X-ENDLIST\n' : ''),
        );
      } else {
        req.response.add(input);
      }
      await req.response.close();
    });
    final room = DirectSource.media(
      Uri.http('127.0.0.1:' + server.port.toString(), '/live.m3u8'),
    );
    r.automatic(room, true);
    await r.changes
        .firstWhere((_) => r.files.isNotEmpty)
        .timeout(const Duration(seconds: 16));
    r.automatic(room, false);
    if (r.tasks.single.automatic || r.files.single.size != input.length)
      throw StateError('task state/segment repeated');
    final item = r.files.first;
    final failure = await r.convert(item);
    if (failure != null) throw StateError(failure);
    final target = r.files.singleWhere((e) => e.id.endsWith('.mp4'));
    final probe = await Process.run('ffprobe', [
      '-v',
      'error',
      '-show_entries',
      'stream=codec_name,width,height',
      '-of',
      'compact',
      archive.open(target).link!.toFilePath(),
    ]);
    if (probe.exitCode != 0 ||
        !probe.stdout.toString().contains('h264') ||
        !probe.stdout.toString().contains('aac'))
      throw StateError('invalid mp4');
    final after = Recorder(Catalog([]), store, archive, {})..restore();
    if (after.tasks.single.automatic) throw StateError('auto restored');
    await after.dispose();
    print(
      'Automatic capture off, task retained. HLS bytes ' +
          input.length.toString() +
          ', MP4 ' +
          target.size.toString() +
          ' bytes.',
    );
    print(probe.stdout);
  } finally {
    await r.dispose();
    await server.close(force: true);
    store.close();
    await directory.delete(recursive: true);
  }
}
