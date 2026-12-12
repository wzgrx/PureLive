import 'dart:async';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';

Future<void> main() async {
  final service = Bilibili(WebTransport());
  final content = await service.browse();
  print('rooms ' + content.length.toString());
  final categories = await service.categories();
  print('categories ' + categories.length.toString());
  final room = content.first;
  final details = await service.resolve(room);
  print('lines ' + details.lines.length.toString());
  final chat = BiliChat(service, WebSockets());
  int messages = 0, names = 0;
  final ready = Completer<bool>();
  final sub = chat
      .listen(details.room.id)
      .listen(
        (e) {
          if (e.kind == ChatKind.connected) {
            print('connected');
          } else {
            messages++;
            if (e.author.isNotEmpty) names++;
            if (messages == 5 && !ready.isCompleted) ready.complete(true);
          }
        },
        onError: (Object e) {
          if (!ready.isCompleted) ready.complete(false);
          print(e is Failure ? e.description : e.runtimeType);
        },
      );
  await ready.future.timeout(
    const Duration(seconds: 24),
    onTimeout: () => false,
  );
  await sub.cancel();
  print('received $messages named $names');
}
