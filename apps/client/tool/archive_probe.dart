import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:astra_contracts/astra_contracts.dart';

Future<void> main(List<String> args) async {
  final http = WebTransport();
  final vod = ReplayArchive(http);
  await Future.wait([
    for (final source in <Source>[
      Huya(http),
      Douyu(http),
      Bilibili(http),
      Chzzk(http),
    ])
      if (args.isEmpty || args.contains(source.id))
        () async {
          var stage = 'rooms';
          try {
            final rooms = await source.browse();
            stage = 'list';
            for (final room in rooms.take(3)) {
              final items = await vod.archives(room, 1);
              if (items.isEmpty) continue;
              print([source.id, items.length, 'archives']);
              stage = 'media';
              final streams = await vod.resolve(items.first);
              final line = streams.lines.first;
              final client = HttpClient();
              try {
                final request = await client.getUrl(line.uri);
                line.headers.forEach(request.headers.set);
                final response = await request.close().timeout(
                  const Duration(seconds: 10),
                );
                final prefix = await response.first.timeout(
                  const Duration(seconds: 8),
                );
                print([
                  source.id,
                  streams.lines.length,
                  line.quality,
                  response.statusCode,
                  prefix.length > 7
                      ? String.fromCharCodes(prefix.take(4)) == '#EXT' ||
                            String.fromCharCodes(prefix.skip(4).take(4)) ==
                                'ftyp'
                      : false,
                ]);
              } finally {
                client.close(force: true);
              }
              return;
            }
            print([source.id, 'no archives in sample']);
          } catch (e, st) {
            print([
              source.id,
              stage,
              e.runtimeType,
              e is Failure ? e.description : '',
              st.toString().split('\n').first.split('(').first,
            ]);
          }
        }(),
  ]);
}
