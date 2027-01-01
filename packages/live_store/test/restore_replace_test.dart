import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

Map<String, Object?> _backup({int version = 3, String theme = 'Light', String room = '2'}) => {
  'backupVersion': version,
  'theme': {'themeMode': theme},
  'favorite': {
    'favoriteRooms': [LiveRoom(platform: 'douyu', roomId: room).toJson()],
  },
};

void main() {
  late LiveStore store;
  late BackupService backup;
  setUp(() async {
    store = await memoryStore();
    backup = BackupService(store);
  });
  tearDown(() => store.close());

  test('merged restore rolls back a late app write failure', () async {
    await store.settings.set(Settings.themeMode, 'Dark');
    await store.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: '1')]);
    await expectLater(
      backup.runExclusive(() async {
        await store.settings.set(Settings.themeMode, 'Light');
        await store.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: '2')]);
        throw StateError('generated late app failure');
      }),
      throwsStateError,
    );
    expect(store.settings.get(Settings.themeMode), 'Dark');
    expect([for (final room in await store.follows.all()) room.roomId], ['1']);
  });

  test('settings-only selections recognize list preferences or portable translation and roll back caches', () async {
    await backup.restoreAll({
      'backupVersion': 4,
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'preferences': {'hideEmptyFavoritePlatforms': true},
      },
    });
    expect((await store.roomListPreferences.read()).hideEmptyFavoritePlatforms, isTrue);
    await backup.restoreAll({
      'backupVersion': 4,
      TranslationStore.backupSection: {'translationTargetLanguage': 'ja'},
    });
    await expectLater(
      backup.restoreAll(
        {
          'backupVersion': 4,
          TranslationStore.backupSection: {'translationTargetLanguage': 'en'},
        },
        after: () async {
          expect((await store.translation.load()).targetLanguage, 'en');
          throw StateError('late failure');
        },
      ),
      throwsStateError,
    );
    expect((await store.translation.load()).targetLanguage, 'ja');
    expect((await store.translation.reload()).targetLanguage, 'ja');
  });

  test('only a recognized app section permits an app-only restore', () async {
    final data = {
      'backupVersion': 4,
      'extra': {'items': <String>[]},
    };
    await expectLater(backup.restoreAll(data), throwsFormatException);
    var applied = false;
    await backup.restoreAll(
      data,
      recognizesAppData: (json) {
        final extra = json['extra'];
        return extra is Map && extra['items'] is List;
      },
      after: () async => applied = true,
    );
    expect(applied, isTrue);
  });

  test('backup resets leave cached and database-only local choices intact', () async {
    await store.settings.set(Settings.watchJournalEnabled, true);
    await store.settings.set(Settings.themeMode, 'Light');
    await store.database.run('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [
      Settings.externalPlayerKind.key,
      jsonEncode('vlc'),
    ]);
    await store.settings.resetAll(preserveLocal: true);
    expect(store.settings.isSet(Settings.themeMode), isFalse);
    expect(store.settings.get(Settings.watchJournalEnabled), isTrue);
    await store.settings.reload();
    expect(store.settings.get(Settings.externalPlayerKind), 'vlc');
    expect(store.settings.get(Settings.watchJournalEnabled), isTrue);
    await store.settings.resetAll();
    expect(store.settings.get(Settings.watchJournalEnabled), isFalse);
  });

  test('follows restore checks the preview before writing and ignores unrelated preferences', () async {
    await store.follows.add(LiveRoom(platform: 'douyu', roomId: '1'));
    final file = {
      ..._backup(),
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'preferences': {'hideEmptyFavoritePlatforms': true},
      },
    };
    await expectLater(
      backup.restoreFollows(
        file,
        before: () async {
          expect((await store.follows.all()).single.roomId, '1');
          throw StateError('stale preview');
        },
      ),
      throwsStateError,
    );
    expect((await store.follows.all()).single.roomId, '1');
    await backup.restoreFollows(file);
    expect((await store.follows.all()).single.roomId, '2');
    expect((await store.roomListPreferences.read()).hideEmptyFavoritePlatforms, isFalse);
  });

  test('favorites-only restore rolls back rooms when area writing fails', () async {
    await store.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: '1')]);
    await store.followAreas.replaceAll(const [LiveArea(platform: 'douyu', areaId: 'old', areaName: 'old')]);
    await store.database.run(
      "CREATE TRIGGER generated_area_failure BEFORE INSERT ON follow_areas BEGIN SELECT RAISE(ABORT, 'generated area failure'); END",
    );
    final data = _backup();
    (data['favorite']! as Map<String, Object?>)['favoriteAreas'] = [
      (const LiveArea(platform: 'douyu', areaId: 'new', areaName: 'new')).toJson(),
    ];
    await expectLater(
      backup.restoreFollows(data),
      throwsA(predicate<Object>((error) => error.toString().contains('generated area failure'))),
    );
    expect([for (final room in await store.follows.all()) room.roomId], ['1']);
    expect([for (final area in await store.followAreas.all()) area.areaId], ['old']);
  });

  test('a newer file is refused before anything is cleared', () async {
    await store.settings.set(Settings.themeMode, 'Dark');
    var cleared = false;
    await expectLater(backup.restoreAll(_backup(version: 5), clear: () async => cleared = true), throwsFormatException);
    expect(cleared, isFalse);
    expect(store.settings.get(Settings.themeMode), 'Dark');
  });

  test('a failing clear rolls the database and the settings cache back', () async {
    await store.settings.set(Settings.themeMode, 'Dark');
    await store.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: '1')]);

    await expectLater(
      backup.restoreAll(
        _backup(),
        clear: () async {
          await store.settings.resetAll();
          await store.follows.replaceAll(const []);
          throw StateError('the write after the clear failed');
        },
      ),
      throwsStateError,
    );

    expect(store.settings.get(Settings.themeMode), 'Dark', reason: 'the memory read follows the rollback');
    expect([for (final room in await store.follows.all()) room.roomId], ['1']);
  });

  test('a rejected cookie leaves the cleared parts as they were', () async {
    final bad = await LiveStore.memory(cipher: _FailingCipher());
    addTearDown(bad.close);
    final service = BackupService(bad);
    await bad.settings.set(Settings.themeMode, 'Dark');
    await bad.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: '1')]);

    await expectLater(
      service.restoreAll(
        {
          ..._backup(),
          'cookie': {'douyuCookie': 'dy_auth=1'},
        },
        clear: () async {
          await bad.settings.resetAll();
          await bad.follows.replaceAll(const []);
        },
      ),
      throwsFormatException,
    );
    expect(bad.settings.get(Settings.themeMode), 'Dark');
    expect([for (final room in await bad.follows.all()) room.roomId], ['1']);
    expect(bad.secrets.cookieFor('douyu'), isNull);
  });

  test('one restore at a time, including the clear and the app writes', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final first = backup.restoreAll(
      _backup(room: '1'),
      after: () async {
        entered.complete();
        await release.future;
      },
    );
    await entered.future;
    await expectLater(backup.restoreAll(_backup()), throwsStateError);
    release.complete();
    await first;
    expect([for (final room in await store.follows.all()) room.roomId], ['1']);
  });

  test('a successful replace clears, writes the file and then the app parts', () async {
    await store.settings.set(Settings.themeMode, 'Dark');
    await store.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: '1')]);
    var clearedBeforeWrite = false;
    await backup.restoreAll(
      _backup(),
      clear: () async {
        clearedBeforeWrite = true;
        await store.settings.resetAll();
        await store.follows.replaceAll(const []);
      },
      after: () async {
        expect(clearedBeforeWrite, isTrue);
        await store.settings.set(Settings.themeMode, 'System');
      },
    );
    expect(store.settings.get(Settings.themeMode), 'System');
    expect([for (final room in await store.follows.all()) room.roomId], ['2']);
    expect(await store.follows.all(), hasLength(1), reason: 'the clear happened before the file was written');
  });

  test('a gzip file may not expand past the cap', () async {
    final bytes = gzip.encode(Uint8List(BackupService.maxDecodedBytes + 1));
    expect(() => BackupService.decode(bytes), throwsFormatException);
  });

  test('background decoding accepts old plain JSON and gzip and preserves format failures', () async {
    final data = _backup();
    final raw = utf8.encode(jsonEncode(data));
    expect(await BackupService.decodeAsync(raw), data);
    expect(await BackupService.decodeAsync(gzip.encode(raw)), data);
    await expectLater(BackupService.decodeAsync(utf8.encode('{')), throwsFormatException);
    await expectLater(BackupService.decodeAsync([0x1f, 0x8b, 0]), throwsFormatException);
  });

  test('a normal gzipped backup still decodes', () async {
    final bytes = await BackupService.encode(_backup());
    expect(BackupService.decode(bytes)['backupVersion'], 3);
    expect(jsonEncode(BackupService.decode(gzip.encode(utf8.encode('{"backupVersion":3}')))), contains('3'));
  });
}

/// A cipher whose key is not available for sealing.
final class _FailingCipher implements SecretCipher {
  @override
  Future<Uint8List> seal(String ref, String plain) async => throw const FormatException('lost key');

  @override
  Future<String> open(String ref, Uint8List sealed) async => throw const FormatException('lost key');
}
