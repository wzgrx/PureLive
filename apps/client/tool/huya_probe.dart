import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_providers/astra_providers.dart';

Future<void> main() async {
  final provider = Huya(WebTransport());
  final rooms = await provider.browse();
  final results = await provider.browse(keyword: 'lol');
  print(
    'rooms ' + rooms.length.toString() + ' search ' + results.length.toString(),
  );
  final stream = await provider.resolve(rooms.first);
  print('lines ' + stream.lines.length.toString());
  for (final line in stream.lines.take(5)) {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.getUrl(line.uri);
      line.headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 6));
      print(
        line.label +
            ' ' +
            res.statusCode.toString() +
            ' ' +
            res.headers.contentType.toString(),
      );
      if (res.statusCode == 200 && (await res.first).isNotEmpty) break;
    } catch (e) {
      print(e.runtimeType);
    } finally {
      client.close(force: true);
    }
  }

  final chat = HuyaChat(provider, WebSockets());
  int count = 0;
  final done = Completer<bool>();
  final sub = chat
      .listen(stream.room.id)
      .listen(
        (e) {
          if (e.kind == ChatKind.connected)
            print('connected');
          else if (++count >= 3 && !done.isCompleted)
            done.complete(true);
        },
        onError: (Object e) {
          if (!done.isCompleted) done.complete(false);
        },
      );
  await done.future.timeout(
    const Duration(seconds: 16),
    onTimeout: () => false,
  );
  await sub.cancel();
  print('messages ' + count.toString());
}
