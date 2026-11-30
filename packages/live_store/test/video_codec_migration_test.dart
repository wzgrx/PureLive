import 'dart:convert';
import 'dart:io';

import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

Future<void> put(StoreDatabase db, String key, Object? value) =>
    db.run('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [key, jsonEncode(value)]);

Future<Set<String>> keys(StoreDatabase db) async => {
  for (final row in await db.rows('SELECT key FROM settings')) row.read<String>('key'),
};

void main() {
  group('retired preferH264 → preferredVideoCodec', () {
    for (final (legacy, codec) in [(true, 'h264'), (false, 'auto'), ('true', 'h264'), ('false', 'auto')]) {
      test('a stored $legacy becomes $codec', () async {
        final db = StoreDatabase.memory();
        await put(db, SettingsStore.retiredVideoCodecKey, legacy);
        final settings = await SettingsStore.load(db);
        expect(settings.get(Settings.preferredVideoCodec), codec);
        expect(await keys(db), contains(Settings.preferredVideoCodec.key));
        expect(await keys(db), isNot(contains(SettingsStore.retiredVideoCodecKey)));
        final row = (await db.rows('SELECT value FROM settings WHERE key = ?', [
          Settings.preferredVideoCodec.key,
        ])).single;
        expect(jsonDecode(row.read<String>('value')), codec, reason: 'stored as the new choice');
        await db.close();
      });
    }

    test('a malformed newer row is preserved instead of adopting the retired switch', () async {
      final db = StoreDatabase.memory();
      addTearDown(db.close);
      await put(db, SettingsStore.retiredVideoCodecKey, false);
      await db.run('INSERT INTO settings (key, value) VALUES (?, ?)', [
        Settings.preferredVideoCodec.key,
        'not valid JSON',
      ]);
      final settings = await SettingsStore.load(db);
      expect(settings.get(Settings.preferredVideoCodec), 'h264');
      final row = (await db.rows('SELECT value FROM settings WHERE key = ?', [
        Settings.preferredVideoCodec.key,
      ])).single;
      expect(row.read<String>('value'), 'not valid JSON');
    });

    test('an explicit new choice wins over the old switch', () async {
      final db = StoreDatabase.memory();
      await put(db, Settings.preferredVideoCodec.key, 'vp9');
      await put(db, SettingsStore.retiredVideoCodecKey, true);
      final settings = await SettingsStore.load(db);
      expect(settings.get(Settings.preferredVideoCodec), 'vp9');
      await db.close();
    });

    test('a real file upgrade survives a second start', () async {
      final dir = await Directory.systemTemp.createTemp('video_codec_migration_');
      final file = File(p.join(dir.path, 'store.sqlite'));
      var db = StoreDatabase.file(file);
      await put(db, SettingsStore.retiredVideoCodecKey, false);
      await db.close();

      db = StoreDatabase.file(file);
      var settings = await SettingsStore.load(db);
      expect(settings.get(Settings.preferredVideoCodec), 'auto');
      expect(await keys(db), contains(Settings.preferredVideoCodec.key));
      expect(await keys(db), isNot(contains(SettingsStore.retiredVideoCodecKey)));
      await db.close();

      db = StoreDatabase.file(file);
      settings = await SettingsStore.load(db);
      expect(settings.get(Settings.preferredVideoCodec), 'auto');
      expect(await keys(db), isNot(contains(SettingsStore.retiredVideoCodecKey)));
      await db.close();
      await dir.delete(recursive: true);
    });

    test('an old backup keeps the switch meaning; a new key in it wins', () async {
      final store = await memoryStore();
      final backup = BackupService(store);
      await backup.restoreAll({
        'backupVersion': 3,
        'player': {'preferH264': false},
      });
      expect(store.settings.get(Settings.preferredVideoCodec), 'auto');

      await backup.restoreAll({
        'backupVersion': 3,
        'player': {'preferH264': true},
      });
      expect(store.settings.get(Settings.preferredVideoCodec), 'h264');

      await backup.restoreAll({
        'backupVersion': 4,
        'player': {'preferredVideoCodec': 'av1', 'preferH264': true},
      });
      expect(store.settings.get(Settings.preferredVideoCodec), 'av1');
      await store.close();
    });
  });
}
