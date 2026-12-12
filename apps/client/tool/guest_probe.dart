import 'dart:async';
import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:astra_contracts/astra_contracts.dart';

Future<void> main(List<String> args) async {
  final http = WebTransport();
  final sites = <Source>[
    Douyin(http),
    Kuaishou(http),
    NeteaseCC(http),
    MissEvan(http),
    Showroom(http),
    Chzzk(http),
    Picarto(http),
  ];
  final queue = sites
      .where((s) => args.isEmpty || args.contains(s.id))
      .iterator;
  Future<void> visit() async {
    while (queue.moveNext()) {
      final site = queue.current;
      var stage = 'directory';
      try {
        final cards = await site.browse();
        if (cards.isEmpty) {
          print([site.id, 'empty']);
          continue;
        }
        stage = 'resolve';
        final room = cards.first;
        final selected = await site.resolve(room);
        var fresh = false;
        try {
          final retry = await site.resolve(room);
          fresh = retry.lines.isNotEmpty;
        } catch (e) {
          print([
            site.id,
            'reopen',
            e.runtimeType,
            e is Failure ? e.description : '',
          ]);
        }
        final line = selected.lines.first;
        stage = 'media';
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 6);
        try {
          final request = await client.getUrl(line.uri);
          line.headers.forEach(request.headers.set);
          final response = await request.close().timeout(
            const Duration(seconds: 10),
          );
          final bytes = await response.first.timeout(
            const Duration(seconds: 10),
          );
          final success =
              response.statusCode == 200 &&
              (bytes.take(3).join(',') == '70,76,86' ||
                  bytes.take(4).join(',') == '35,69,88,84' ||
                  bytes.first == 71);
          print([
            site.id,
            cards.length,
            selected.lines.length,
            selected.lines.map((x) => x.quality).toSet().length,
            line.quality,
            fresh,
            response.statusCode,
            success,
          ]);
        } finally {
          client.close(force: true);
        }
      } catch (e) {
        print([site.id, stage, e.runtimeType, e is Failure ? e.kind : '']);
      }
    }
  }

  await Future.wait([visit(), visit(), visit()])
      .timeout(const Duration(seconds: 90));
}
