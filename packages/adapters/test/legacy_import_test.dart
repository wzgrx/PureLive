import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test(
    'import sees committed WAL rows and leaves a closed database alone',
    () async {
      final root = await Directory.systemTemp.createTemp('astra 旧库 #');
      addTearDown(() => root.delete(recursive: true));
      final file = File.fromUri(root.uri.resolve('pure_live.db'));
      final store = RoomStore.open(':memory:');
      addTearDown(store.close);

      final writer = sqlite3.open(file.path);
      try {
        writer.execute('''
        PRAGMA user_version=4;
        PRAGMA journal_mode=WAL;
        PRAGMA wal_autocheckpoint=0;
        CREATE TABLE follows (identity TEXT, position INTEGER, room TEXT);
        CREATE TABLE history (identity TEXT, seq INTEGER, room TEXT);
        CREATE TABLE settings (key TEXT, value TEXT);
        PRAGMA wal_checkpoint(TRUNCATE);
        INSERT INTO follows VALUES ('douyu:24', 0,
          '{"platform":"douyu","roomId":"24","nick":"主播","title":"直播间"}');
      ''');
        expect(File('${file.path}-wal').lengthSync(), greaterThan(0));
        await expectLater(
          store.readClosedLegacy(file),
          throwsA(isA<FormatException>()),
        );
        final live = await store.readLegacy(file);
        expect(live.favorites.single.id.key, 'douyu:24');
      } finally {
        writer.close();
      }

      final before = await file.readAsBytes();
      final closed = await store.readLegacy(file);
      expect(closed.favorites.single.id.key, 'douyu:24');
      expect(await file.readAsBytes(), before);
      expect(root.listSync().map((item) => item.path), [file.path]);
    },
  );
}
