import 'dart:async';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:astra_contracts/astra_contracts.dart';

Future<void> main() async {
  final site = Douyu(WebTransport());
  try {
    final rooms = await site.browse();
    print(
      'rooms ' +
          rooms.length.toString() +
          ' covers ' +
          rooms.where((r) => r.cover != null).length.toString(),
    );
    final found = await site.browse(keyword: 'lol');
    print('search ' + found.length.toString());
    final detail = await site.resolve(rooms.first);
    print(
      'media lines ' +
          detail.lines.length.toString() +
          ' scheme ' +
          detail.lines.first.uri.scheme,
    );
    final joined = Completer<bool>();
    int count = 0;
    final sub = DouyuChat(WebSockets())
        .listen(detail.room.id)
        .listen(
          (msg) {
            if (msg.kind == ChatKind.connected) {
              print('connected');
            } else if (++count >= 4 && !joined.isCompleted) {
              joined.complete(true);
            }
          },
          onError: (Object e) {
            if (!joined.isCompleted) joined.complete(false);
          },
        );
    await joined.future.timeout(
      const Duration(seconds: 18),
      onTimeout: () => false,
    );
    await sub.cancel();
    print('messages ' + count.toString());
  } catch (e) {
    print(e is Failure ? e.description : e.runtimeType);
  }
}
