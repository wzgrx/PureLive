import 'dart:convert';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

/// A full backup as 3.x v3.2.11 wrote it (`exportAllSettings`, sections).
Map<String, Object?> v3Backup({bool sensitive = false}) => {
  'backupVersion': 3,
  'sensitiveDataIncluded': sensitive,
  'app': {
    'enableDenseFavorites': false,
    'refreshRateMode': 'performance',
    'savedMenuIds': ['popular', 'bogus'],
  },
  'theme': {'themeMode': 'Dark', 'languageName': 'English'},
  'player': {'preferResolution': '超清', 'rememberPipPosition': false},
  'danmaku': {'danmakuSpeed': 130.0, 'pipDanmakuNoEmojiMode': true},
  'page': {
    'showGotoButton': false,
    'pageSizeOptions': [10, 20],
  },
  'windowSize': {
    'windowsPip': {'displayId': 'd1', 'windowsPipWidth': 320.0},
  },
  'favorite': {
    'shieldList': ['剧透'],
    'blockedDanmakuUsers': <String>[],
    'hotAreasList': ['douyu', 'bilibili'],
    'preferPlatform': 'douyu',
    'favoriteRooms': [v3Room('douyu', '5526219', nick: 'D'), v3Room('douyu', 'null')],
    'favoriteAreas': <Object?>[],
  },
  'history': {
    'historyRooms': [v3Room('huya', '1', lastWatchedAt: 10)],
    'historyLimit': 50,
  },
  'tags': {
    'tags': [
      {'id': 't1', 'name': 'A', 'description': '', 'order': 0},
    ],
    'roomTagsMap': {
      'douyu:5526219': ['t1'],
    },
  },
  if (sensitive) 'cookie': {'douyuCookie': 'dy_auth=1', 'bilibiliCookie': '', 'bilibiliUid': 7},
  if (sensitive)
    'webdav': {
      'currentWebDavConfig': '',
      'webDavConfigs': [
        {'name': 'nas', 'address': 'https://nas/dav', 'username': 'u', 'password': 'pw'},
      ],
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

  test('restores a 3.x full backup', () async {
    await backup.restoreAll(v3Backup(sensitive: true));
    final s = store.settings;
    expect(s.get(Settings.enableDenseFavorites), isFalse);
    expect(s.get(Settings.refreshRateMode), 'performance');
    expect(s.get(Settings.savedMenuIds), ['popular']);
    expect(s.get(Settings.themeMode), 'Dark');
    expect(s.get(Settings.language), 'English');
    expect(s.get(Settings.preferResolution), '超清');
    expect(s.get(Settings.rememberPipPosition), isFalse);
    expect(s.get(Settings.pipDanmakuNoEmojiMode), isTrue);
    expect(s.get(Settings.pageShowGotoButton), isFalse);
    expect(s.get(Settings.pageSizeOptions), '10,20');
    expect(s.get(Settings.windowsPipDisplayId), 'd1');
    expect(s.get(Settings.hotAreasList), ['douyu', 'bilibili']);
    expect(s.get(Settings.preferPlatform), 'douyu');
    expect([for (final r in await store.follows.all()) r.roomId], ['5526219']);
    expect([for (final r in await store.history.all()) r.lastWatchedAt], [10]);
    expect(await store.tags.tagsOf(LiveRoom(platform: 'douyu', roomId: '5526219')), ['t1']);
    expect(await store.blockLists.list(BlockKind.keyword), ['剧透']);
    expect(store.secrets.cookieFor('douyu'), 'dy_auth=1');
    expect(store.secrets.cookieFor('bilibili'), isNull);
    expect((await store.webdav.all()).single.password, 'pw');
  });

  test('sections the file does not have stay as they are (3.x reset them)', () async {
    await store.settings.set(Settings.enableProxy, true);
    await store.follows.add(LiveRoom(platform: 'bilibili', roomId: '1'));
    await backup.restoreAll({
      'backupVersion': 3,
      'danmaku': {'hideDanmaku': true},
    });
    expect(store.settings.get(Settings.hideDanmaku), isTrue);
    expect(store.settings.get(Settings.enableProxy), isTrue);
    expect(await store.follows.count(), 1);
  });

  test('a file from a newer app is refused before anything changes', () async {
    await store.follows.add(LiveRoom(platform: 'bilibili', roomId: '1'));
    final newer = v3Backup()..['backupVersion'] = BackupService.version + 1;
    await expectLater(backup.restoreAll(newer), throwsFormatException);
    await expectLater(backup.restoreFollows(newer), throwsFormatException);
    expect(await store.follows.count(), 1, reason: 'nothing was replaced');
    expect(store.settings.get(Settings.themeMode), 'System');
  });

  test('a malformed file writes nothing', () async {
    await store.follows.add(LiveRoom(platform: 'bilibili', roomId: '1'));
    final broken = v3Backup()..['history'] = 'not a section';
    await expectLater(backup.restoreAll(broken), throwsFormatException);
    await expectLater(backup.restoreAll({'backupVersion': 'x'}), throwsFormatException);
    await expectLater(backup.restoreAll({'something': 1}), throwsFormatException);
    expect(await store.follows.count(), 1);
    expect(store.settings.get(Settings.themeMode), 'System');
  });

  test('v4 export round-trips and keeps 3.x layout; accounts only when asked', () async {
    await backup.restoreAll(v3Backup(sensitive: true));
    await store.settings.set(Settings.preferredVideoCodec, 'auto');
    final flags = [Settings.webdavAutoBackupEnabled, Settings.webdavAutoBackupIncludeAccounts];
    final counts = [Settings.webdavAutoBackupHours, Settings.webdavAutoBackupKeep];
    final local = <Setting<Object>, Object>{for (final key in flags) key: true, for (final key in counts) key: 3};
    await store.settings.setAll(local);
    final plain = await backup.exportAll();
    expect((plain['backup']! as Map).keys, unorderedEquals(['webdavAutoBackupScope', 'webdavAutoBackupFolder']));
    expect(plain['backupVersion'], 4);
    expect(plain.containsKey('cookie'), isFalse);
    expect(plain.containsKey('webdav'), isFalse);
    expect(((plain['favorite']! as Map)['favoriteRooms']! as List).single, containsPair('roomId', '5526219'));
    expect((plain['danmaku']! as Map)['pipDanmakuNoEmojiMode'], isTrue);
    expect((plain['page']! as Map)['pageSizeOptions'], [10, 20]);

    final other = await memoryStore();
    final full = jsonDecode(jsonEncode(await backup.exportAll(includeSensitiveData: true))) as Map<String, Object?>;
    await other.settings.setAll(local);
    full['backup'] = {for (final key in local.keys) key.backupKey: key.defaultValue};
    await BackupService(other).restoreAll(full);
    expect({for (final key in local.keys) key: other.settings.get(key)}, local);
    expect(other.settings.get(Settings.preferredVideoCodec), 'auto');
    expect(other.settings.get(Settings.themeMode), 'Dark');
    expect(other.secrets.cookieFor('douyu'), 'dy_auth=1');
    expect(await other.tags.tagsOf(LiveRoom(platform: 'douyu', roomId: '5526219')), ['t1']);
    await other.close();
  });

  test('local interaction (U.2k): parked 3.x values adopted under their own keys, carried by backups', () async {
    await store.meta.keepLegacyValues({
      'localInteraction.coins': 900,
      'localInteraction.userName': '阿明',
      'localInteraction.history': ['增加本地体验币 +500'],
      'localInteraction.danmakuFontSize': 99.0,
      'localInteraction.danmakuPlacement': 'sideways',
    });
    expect(await LegacyMigration.adoptLegacyValues(store), 4, reason: 'an unknown placement is dropped');
    expect(store.settings.get(Settings.localInteractionCoins), 900);
    expect(store.settings.get(Settings.localInteractionUserName), '阿明');
    expect(store.settings.get(Settings.localInteractionHistory), ['增加本地体验币 +500']);
    expect(store.settings.get(Settings.localDanmakuFontSize), 32, reason: 'clamped to 3.x range');
    expect(store.settings.get(Settings.localDanmakuPlacement), 'scroll');
    expect(store.settings.get(Settings.localInteractionEnabled), isTrue, reason: '3.x default');
    expect(await store.meta.legacyKeys(), isEmpty);
    final file = await backup.exportAll();
    expect((file['localInteraction']! as Map)['localInteraction.coins'], 900);
  });

  test('recorder settings: adopted once from parked 3.x values, carried by backups except the folder', () async {
    await store.meta.keepLegacyValues({
      'segmentTime': 600,
      'maxTaskCount': 99,
      'default_quality': '超清',
      'recordSavePath': '/old/records',
      'recorder_tasks': '[]',
    });
    await store.settings.set(Settings.recordEnablePolling, true);
    await store.meta.keepLegacyValues({'enable_polling': false});
    expect(await LegacyMigration.adoptLegacyValues(store), 4);
    expect(store.settings.get(Settings.recordSegmentTime), 600);
    expect(store.settings.get(Settings.recordMaxTaskCount), 10);
    expect(store.settings.get(Settings.recordDefaultQuality), '超清');
    expect(store.settings.get(Settings.recordEnablePolling), isTrue, reason: 'a stored value wins');
    expect(await store.meta.legacyKeys(), ['recorder_tasks'], reason: 'adopted keys leave legacy_values');
    expect(await LegacyMigration.adoptLegacyValues(store), 0);

    final file = await backup.exportAll();
    final recorder = file['recorder']! as Map;
    expect(recorder['segmentTime'], 600);
    expect(recorder.containsKey('recordSavePath'), isFalse, reason: 'a path of this device (like backupDirectory)');
    final other = await memoryStore();
    await BackupService(other).restoreAll(jsonDecode(jsonEncode(file)) as Map<String, Object?>);
    expect(other.settings.get(Settings.recordSegmentTime), 600);
    expect(other.settings.get(Settings.recordEnablePolling), isTrue);
    expect(other.settings.get(Settings.recordSavePath), '');
    await other.close();
  });

  test('follows-only files keep real follow dates without exporting preferences (3.x backup_roundtrip_test)', () async {
    final room = LiveRoom(platform: 'douyu', roomId: '1');
    await store.follows.add(room);
    await store.settings.set(Settings.hideDanmaku, true);
    await store.roomListPreferences.setOrder(RoomListSurface.favorites, RoomListOrder.nameAscending);
    await store.secrets.setCookie('douyu', 'fixture-cookie');
    final dates = await store.roomListPreferences.followedAt();
    final preferences = (await store.roomListPreferences.read()).toJson();
    expect(dates[room.identityKey], isPositive);
    final file = await backup.exportFollows();
    expect(file['backupScope'], 'favorites');
    expect(
      file.keys,
      unorderedEquals(['backupVersion', 'backupScope', 'favorite', RoomListPreferencesStore.backupSection]),
    );
    expect(file[RoomListPreferencesStore.backupSection], {'version': 1, 'followAddedAt': dates});
    final legacy = LegacySnapshot.fromBackup(file);
    expect(legacy.follows!.map((room) => room.identityKey), [room.identityKey]);
    expect(legacy.settings, isEmpty, reason: 'the legacy parser ignores the optional metadata section');
    expect(legacy.secrets, isNull);
    await expectLater(backup.restoreAll(file), throwsFormatException);

    await store.follows.replaceAll([]);
    await backup.restoreFollows(file);
    expect(await store.follows.count(), 1);
    expect(await store.roomListPreferences.followedAt(), dates);
    expect((await store.roomListPreferences.read()).toJson(), preferences);
    expect(store.settings.get(Settings.hideDanmaku), isTrue);
    expect(store.secrets.cookieFor('douyu'), 'fixture-cookie');
    await backup.restoreFollows({
      'backupVersion': 3,
      'favorite': {
        'favoriteRooms': [v3Room('douyu', '1')],
      },
    });
    expect(
      await store.roomListPreferences.followedAt(),
      dates,
      reason: 'old files preserve known dates for retained rooms',
    );
    expect((await store.roomListPreferences.read()).toJson(), preferences);
    await backup.restoreFollows({
      'favoriteRooms': [jsonEncode(v3Room('huya', '9'))],
    });
    expect([for (final r in await store.follows.all()) r.roomId], ['9']);
    expect(await store.roomListPreferences.followedAt(), isEmpty, reason: 'legacy imports never invent follow dates');
    expect((await store.roomListPreferences.read()).toJson(), preferences);
  });

  test('flat backups without a version (oldest 3.x)', () async {
    await backup.restoreAll({
      'danmakuSpeed': 90.0,
      'favoriteRooms': [v3Room('bilibili', '3')],
      'custom_tags_data': {
        'tags': [
          {'id': 'x', 'name': 'X', 'order': 0},
        ],
        'roomTagsMap': {
          '3': ['x'],
        },
      },
    });
    expect(store.settings.get(Settings.danmakuSpeed), 90);
    expect(await store.tags.tagsOf(LiveRoom(platform: 'bilibili', roomId: '3')), ['x']);
  });

  test('one restore at a time', () async {
    final first = backup.restoreAll(v3Backup());
    await expectLater(backup.restoreAll(v3Backup()), throwsStateError);
    await first;
  });

  test('files are written through .part and replace the old one', () async {
    final dir = await Directory.systemTemp.createTemp('live_store_backup_');
    final file = File(p.join(dir.path, 'purelive_backup.txt'));
    await BackupService.writeFile(file, {'backupVersion': 4});
    await BackupService.writeFile(file, {'backupVersion': 4, 'app': <String, Object?>{}});
    expect(await BackupService.readFile(file), containsPair('app', <String, Object?>{}));
    expect(dir.listSync().map((e) => p.basename(e.path)), ['purelive_backup.txt']);
    await dir.delete(recursive: true);
  });

  test('a written file is gzipped and much smaller than its JSON', () async {
    final dir = await Directory.systemTemp.createTemp('live_store_gzip_');
    final file = File(p.join(dir.path, 'purelive_backup.json.gz'));
    final data = {
      'backupVersion': 4,
      ...v3Backup(),
      'history': {
        'historyRooms': [
          for (var i = 0; i < 200; i++) {'platform': 'bilibili', 'roomId': 'room$i', 'title': 'x'},
        ],
      },
    };
    await BackupService.writeFile(file, data);
    final bytes = file.readAsBytesSync();
    expect(bytes.take(2), [0x1f, 0x8b], reason: 'the gzip header (J03.1)');
    final plain = const JsonEncoder.withIndent('  ').convert(data).length;
    expect(bytes.length, lessThan(plain ~/ 4), reason: 'a backup is a tenth or less of its JSON');
    expect(await BackupService.readFile(file), contains('backupVersion'));
    await dir.delete(recursive: true);
  });

  test('a 3.x plain .txt file still reads', () async {
    final dir = await Directory.systemTemp.createTemp('live_store_plain_');
    final file = File(p.join(dir.path, 'purelive_2026-01-01T00_00_00.txt'));
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(v3Backup()));
    expect(await BackupService.readFile(file), containsPair('backupVersion', 3));
    await dir.delete(recursive: true);
  });

  test('a name swap remaps each incoming tag once and preserves existing assignments', () async {
    const local = [StoreTag(id: 'a', name: 'Alpha'), StoreTag(id: 'b', name: 'Beta', description: 'Local')];
    await store.tags.replaceAll(local, const {
      'douyu:1': ['a'],
    });
    final ids = await store.tags.mergeAll(
      const [StoreTag(id: 'a', name: ' BETA '), StoreTag(id: 'b', name: 'alpha'), StoreTag(id: 'alias', name: 'Beta')],
      const {
        'douyu:1': ['a', 'alias', 'b'],
        'douyu:2': ['b', 'a'],
      },
    );
    expect(ids, {'a': 'b', 'b': 'a', 'alias': 'b'});
    expect(await store.tags.all(), local);
    expect(await store.tags.assignments(), {
      'douyu:1': ['a', 'b'],
      'douyu:2': ['a', 'b'],
    });

    const prefs = RoomListPreferencesSnapshot(
      specialTagId: ' a ',
      primary: RoomSwitchPreference(tagIds: ['a', 'alias', 'b'], specialFirst: true),
      secondary: RoomSwitchPreference(tagIds: ['b', 'a'], keywords: ['news']),
    );
    await store.roomListPreferences.restore({'version': 1, 'preferences': prefs.toJson()}, merge: true, tagIdMap: ids);
    final restored = await store.roomListPreferences.read();
    expect(restored.specialTagId, 'b');
    expect(restored.primary.tagIds, ['b', 'a']);
    expect(restored.primary.specialFirst, isTrue);
    expect(restored.secondary.tagIds, ['a', 'b']);
    expect(restored.secondary.keywords, ['news']);
  });

  test('collisions reserve later source IDs and do not follow chains on repeat imports', () async {
    final fixed = DateTime.utc(2026, 12);
    final reserved = fixed.microsecondsSinceEpoch.toString();
    final tags = TagStore(store.database, now: () => fixed);
    await tags.replaceAll(const [StoreTag(id: 'a', name: 'Alpha')], const {});
    final incoming = [
      const StoreTag(id: 'a', name: 'Beta'),
      const StoreTag(id: 'x', name: 'ALPHA'),
      StoreTag(id: reserved, name: 'Gamma'),
    ];
    const links = {
      'douyu:1': ['x', 'a', 'x'],
    };
    final ids = await tags.mergeAll(incoming, links);
    final beta = ids['a']!;
    expect(beta, isNot('a'));
    expect(beta, isNot(reserved));
    expect(ids, {'a': beta, 'x': 'a', reserved: reserved});
    expect(await tags.mergeAll(incoming, links), ids);
    expect(await tags.all(), hasLength(3));
    expect(await tags.assignments(), {
      'douyu:1': ['a', beta],
    });
  });

  test('only assignments without a tag list resolve directly to local IDs', () async {
    await store.tags.replaceAll(const [StoreTag(id: 'a', name: 'Alpha')], const {});
    const links = {
      'douyu:1': ['a', 'unknown'],
    };
    await store.tags.mergeAll(const [], links);
    expect(await store.tags.assignments(), isEmpty);
    await store.tags.mergeAll(null, links);
    expect(await store.tags.assignments(), {
      'douyu:1': ['a'],
    });
  });

  test('ambiguous or nameless source tags cannot redirect references to local IDs', () async {
    const local = [StoreTag(id: 'a', name: 'Alpha')];
    await store.tags.replaceAll(local, const {});
    for (final incoming in const [
      [StoreTag(id: 'a', name: 'Beta'), StoreTag(id: 'a', name: 'Gamma')],
      [StoreTag(id: 'a', name: ' ')],
    ]) {
      await expectLater(store.tags.mergeAll(incoming, const {}), throwsFormatException);
      expect(await store.tags.all(), local);
    }
  });
}
