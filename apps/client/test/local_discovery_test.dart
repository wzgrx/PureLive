import 'dart:async';
import 'dart:io';

import 'package:astra/local_discovery.dart';
import 'package:astra_adapters/local_exchange.dart';
import 'package:bonsoir/bonsoir.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Directory implements LocalDirectory {
  final events = StreamController<List<LocalPeer>>();

  @override
  Stream<List<LocalPeer>> browse(LocalService service, {String? ignoreId}) => events.stream;

  @override
  void Function() publish(LocalService service, {
    required String id, required String name,
    required InternetAddress address, required int port,
  }) => throw StateError('A lookup must never open a receiver');
}

void main() {
  test('A TXT address cannot redirect a resolved media receiver', () {
    const remote = BonsoirService.ignoreNorms(
      name: 'TV', type: '_purelive-remote._tcp.local.', port: 8123,
      attributes: {'id': 'tv', 'ip': '10.0.0.99'},
      hostAddresses: ['::1', '10.0.0.8'],
    );
    final found = BonjourDirectory.advertisedPeer(LocalService.remote, remote);
    expect(found?.origin.toString(), 'http://10.0.0.8:8123');
    expect(BonjourDirectory.advertisedPeer(LocalService.exchange, remote), isNull);
    expect(BonjourDirectory.advertisedPeer(LocalService.remote, remote, ignoreId: 'tv'), isNull);
    expect(BonjourDirectory.advertisedPeer(
      LocalService.remote, remote.copyWith(hostAddresses: const []),
    ), isNull);
  });

  test('Companion prefers the local SRV hostname and uses HTTPS', () {
    const companion = BonsoirService.ignoreNorms(
      name: 'Studio', type: '_purelive-tr._tcp', port: 9420,
      hostname: 'Studio.local.', hostAddresses: ['192.168.0.2'],
    );
    final found = BonjourDirectory.advertisedPeer(LocalService.companion, companion);
    expect(found?.origin.toString(), 'https://studio.local:9420');
    expect(BonjourDirectory.advertisedPeer(LocalService.companion,
      companion.copyWith(hostname: 'example.org', hostAddresses: const ['192.0.2.1']),
    ), isNull);
  });

  test('Replacing a pending lookup releases its subscription and drops late peers', () async {
    final lookup = NearbyLookup();
    final first = _Directory(), second = _Directory();
    final pending = lookup.find(first, LocalService.companion);
    final next = lookup.find(second, LocalService.remote);
    expect(await pending, isEmpty);
    expect(first.events.hasListener, isFalse);
    await first.events.close();
    final peer = (name: 'TV', origin: Uri.parse('http://192.168.0.3:8123'));
    second.events.add([peer]);
    await second.events.close();
    expect(await next, [peer]);
    expect(second.events.hasListener, isFalse);
  });
}
