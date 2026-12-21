import 'dart:async';
import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

class _LocalUpgrade extends Fake implements HttpClient {
  _LocalUpgrade(this.client, this.port);
  final HttpClient client;
  final int port;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    expect(url.host, 'chat.invalid');
    return client.openUrl(method, Uri.http('127.0.0.1:$port', url.path));
  }

  @override
  void close({bool force = false}) => client.close(force: force);
}

Future<MessageDuplex> _dial(HttpServer server) async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  final socket = await HttpOverrides.runZoned(
    () => WebSockets().dial(Uri.parse('wss://chat.invalid/room')),
    createHttpClient: (_) => _LocalUpgrade(client, server.port),
  );
  return socket as MessageDuplex;
}

void main() {
  test(
    'peer close delivers buffered text and binary frames in order',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final peer = await WebSocketTransformer.upgrade(request);
        peer.add('ready');
        peer.add([7, 8]);
        await peer.close();
      });
      final link = await _dial(server);
      addTearDown(link.close);
      expect(await link.messages.toList(), [
        'ready',
        [7, 8],
      ]);
    },
  );
  test(
    'leaving a chat retires the socket heartbeat even after cancelling input',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final peer = await WebSocketTransformer.upgrade(request);
        peer.listen((_) {}, onDone: peer.close);
        peer.add([1]);
      });

      final heartbeats = <Timer>[];
      final closeTimers = <Timer>[];
      await runZoned(
        () async {
          final link = await _dial(server);
          final first = Completer<List<int>>();
          final sub = link.frames.listen(first.complete);
          expect(await first.future, [1]);
          expect(heartbeats.where((t) => t.isActive), isNotEmpty);
          sub.pause();
          await sub.cancel();
          await Future.wait([link.close(), link.close()]);
          expect(heartbeats.where((t) => t.isActive), isEmpty);
          // The local peer replies to close immediately. A cancelled room must
          // not leave the five-second lost-peer fallback running to completion.
          final deadline = Stopwatch()..start();
          while (closeTimers.any((t) => t.isActive) &&
              deadline.elapsedMilliseconds < 1200) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(closeTimers.where((t) => t.isActive), isEmpty);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, delay, callback) {
            final timer = parent.createTimer(zone, delay, callback);
            if (delay == const Duration(seconds: 35)) heartbeats.add(timer);
            if (delay == const Duration(seconds: 5)) closeTimers.add(timer);
            return timer;
          },
        ),
      );
    },
  );
}
