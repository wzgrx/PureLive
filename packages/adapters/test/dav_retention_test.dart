import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

class _TestBox implements SecretBoxStore {
  @override
  Future<Uint8List> seal(String purpose, String value) async => utf8.encode(value);
  @override
  Future<String> open(String purpose, Uint8List bytes) async => utf8.decode(bytes);
}

void main() {
  test('scheduled DAV backups reconcile a lost PUT and prune only verified copies', () async {
    final root = await Directory.systemTemp.createTemp('astra-dav-');
    addTearDown(() => root.delete(recursive: true));
    final path = root.uri.resolve('app.db').toFilePath();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final files = <String, Uint8List>{};
    final tags = <String, String>{};
    final deletes = <(String, String?)>[];
    var puts = 0;
    server.listen((request) async {
      final response = request.response;
      final name = request.uri.pathSegments.last;
      final body = await request.fold(BytesBuilder(), (bytes, chunk) => bytes..add(chunk));
      switch (request.method) {
        case 'MKCOL':
          response.statusCode = 405;
        case 'PUT':
          files[name] = body.takeBytes();
          tags[name] = 'revision-${++puts}';
          if (puts == 1) {
            // The server committed the write, but the reply never arrived.
            (await response.detachSocket(writeHeaders: false)).destroy();
            return;
          }
          if (puts == 2) files[name]![0] ^= 1; // Same length, different bytes.
          response.statusCode = 201; // Missing PUT ETag.
        case 'PROPFIND':
          response.statusCode = 207;
          response.write('<d:multistatus xmlns:d="DAV:">');
          for (final entry in files.entries) {
            // WsgiDAV returns unquoted tokens in XML, quoted tags over HTTP.
            response.write('<d:response><d:href>/cloud/${entry.key}</d:href>'
                '<d:propstat><d:prop><d:getetag>${tags[entry.key]}</d:getetag>'
                '<d:getcontentlength>${entry.value.length}</d:getcontentlength>'
                '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>');
          }
          response.write('</d:multistatus>');
        case 'GET':
          response.headers.set('ETag', '"${tags[name]}"');
          response.add(files[name]!);
        case 'DELETE':
          deletes.add((name, request.headers.value('If-Match')));
          response.statusCode = 204;
        default:
          response.statusCode = 400;
      }
      await response.close();
    });

    final endpoint = DavEndpoint.create('local', 'http://127.0.0.1:${server.port}/');
    final store = RoomStore.open(path);
    addTearDown(store.close);
    final profiles = DavProfiles(store, SealedStore(store, _TestBox()));
    await profiles.save(endpoint, const DavLogin('', ''));
    store.favorite(Room(RoomId('douyu', '55'), name: 'A', title: ''), true);
    final backups = DavBackups(profiles);
    addTearDown(backups.dispose);
    backups.change(directory: 'cloud', enable: true, hours: 2, keep: 1, follows: false);
    backups.foreground(true, (_) {});
    await backups.check();
    expect(backups.last(endpoint), isNull);
    expect(backups.retryAt(endpoint), isNotNull);
    final first = files.keys.single;

    // Make only the scheduler clock due. Retain the actual upload receipts.
    final db = sqlite3.open(path);
    addTearDown(db.close);
    Future<void> due() async {
      db.execute("UPDATE preferences SET data='1' WHERE name LIKE 'dav.backup.%.last' "
          "OR name LIKE 'dav.backup.%.attempt'");
      await backups.check();
    }

    await due();
    expect(puts, 1);
    expect(backups.last(endpoint), isNotNull);
    await due();
    expect(puts, 2);
    expect(deletes, isEmpty, reason: 'The newest copy differs from the upload');
    await due();
    expect(puts, 3);
    expect(deletes, [(first, '"revision-1"')]);
  });
}
