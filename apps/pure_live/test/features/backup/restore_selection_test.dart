import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_iptv/live_iptv.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/features/multiview/logic/multiview_session.dart';
import 'package:pure_live/features/search/search_history.dart';
import 'package:pure_live/shared/backup/backup_data.dart';
import 'package:pure_live/shared/backup/backup_iptv.dart';
import 'package:pure_live/shared/backup/restore_merge.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';

import '../../support.dart';

LiveRoom _room(String id) => LiveRoom(platform: 'douyu', roomId: id);
Future<List<String>> _followIds(LiveStore store) async => [for (final room in await store.follows.all()) room.roomId];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LiveStore store;
  late BackupService service;
  setUp(() async {
    store = await LiveStore.memory(cipher: FakeCipher());
    service = BackupService(store);
  });
  tearDown(() => store.close());

  test('legacy and partial replacements keep app data, full exports can clear a missing session', () async {
    final library = MemoryIptvLibrary();
    const playlist = IptvPlaylist(id: 'p', name: 'TV', format: IptvPlaylistFormat.m3u, source: 'tv.m3u');
    await library.savePlaylist(playlist, const [], expected: null);
    await store.meta.set(SearchHistory.key, '["local"]');
    await store.meta.set(multiviewSessionKey, '{}');
    Future<void> replace(Map<String, Object?> file) =>
        restoreBackup(service, store, file, BackupScope.all, mode: RestoreMode.replace, iptv: library);
    for (final version in [3, 4]) {
      await replace({
        'backupVersion': version,
        'refresh': {'liveAlertEnabled': false},
      });
      expect(await storedSearchWords(store), ['local']);
      expect(await store.meta.get(multiviewSessionKey), '{}');
      expect(await library.playlist('p'), isNotNull);
    }
    await replace({
      'backupVersion': 4,
      searchSection: {'history': <String>[]},
    });
    expect(await store.meta.get(multiviewSessionKey), '{}');
    expect(await storedSearchWords(store), isEmpty);
    await replace({
      'backupVersion': 4,
      searchSection: {'history': <String>[]},
      iptvLibrarySection: {'playlists': <Object?>[], 'guides': <Object?>[]},
    });
    expect(await store.meta.get(multiviewSessionKey), isNull);
  });

  test('unchecked tags resolve by name only, or existing ID without definitions', () async {
    const local = [StoreTag(id: 'x', name: 'Local'), StoreTag(id: 'y', name: 'Same')];
    await store.tags.replaceAll(local, const {});
    const ids = ['x', 'remote', 'unknown'];
    final file = <String, Object?>{
      'backupVersion': 4,
      'tags': {
        'tags': [
          {'id': 'x', 'name': 'Foreign'},
          {'id': 'remote', 'name': ' SAME '},
        ],
      },
      'refresh': {'liveAlertTagIds': ids},
      'app': {
        'roomLiveOpenPolicy': {'priorityTag': 'x'},
      },
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'preferences': const RoomListPreferencesSnapshot(
          specialTagId: 'x',
          primary: RoomSwitchPreference(tagIds: ids),
          secondary: RoomSwitchPreference(tagIds: ids),
        ).toJson(),
      },
      RoomLiveOpenStore.backupSection: {
        'version': 1,
        'items': [for (final id in ids) RoomLiveOpenRule.tag(id: id, tag: ' $id ').toJson()],
      },
    };
    Future<void> merge() =>
        mergeBackup(service, store, file, BackupScope.all, parts: {SyncPart.settings, SyncPart.roomLiveOpen});
    await merge();
    expect(await store.tags.all(), local);
    expect(store.settings.get(Settings.liveAlertTagIds), ['y']);
    expect(store.settings.get(Settings.roomLiveOpenPolicy)['priorityTag'], '');
    expect((await store.roomLiveOpen.all()).single.tagId, 'y');
    final prefs = await store.roomListPreferences.read();
    expect(prefs.specialTagId, isNull);
    expect(prefs.primary.tagIds, ['y']);
    expect(prefs.secondary.tagIds, ['y']);
    file.remove('tags');
    await merge();
    expect((await store.roomListPreferences.read()).primary.tagIds, ['x']);
    expect(store.settings.get(Settings.liveAlertTagIds), ['y', 'x']);
  });

  test('bare links require a unique local room and unresolved replacement preserves assignments', () async {
    await store.tags.replaceAll(const [StoreTag(id: 'x', name: 'Group')], const {});
    await store.follows.add(_room('1'));
    await store.history.replaceAll([_room('1'), _room('2')]);
    await store.follows.add(LiveRoom(platform: 'huya', roomId: '2'));
    Map<String, Object?> file(String id) => {
      'custom_tags_data': {
        'roomTagsMap': {
          id: ['x'],
        },
      },
    };
    expect((await previewRestore(store, file('1'), BackupScope.all)).changesIn(RestoreMode.merge), isTrue);
    for (final mode in RestoreMode.values) {
      await store.tags.setTagsOf(_room('1'), []);
      await restoreBackup(service, store, file('1'), BackupScope.all, parts: {SyncPart.tags}, mode: mode);
      expect(await store.tags.tagsOf(_room('1')), ['x']);
    }
    await restoreBackup(service, store, file('2'), BackupScope.all, parts: {SyncPart.tags}, mode: RestoreMode.replace);
    expect(await store.tags.assignments(), {
      'douyu:1': ['x'],
    });
  });

  test('fingerprints scope concurrent edits to selected parts and favorites-only restores', () async {
    final file = await service.exportAll();
    final fingerprint = (await previewRestore(store, file, BackupScope.all)).fingerprint!;
    final hashes = jsonDecode(fingerprint) as Map<String, Object?>;
    expect(hashes.keys, SyncPart.values.map((part) => part.name));
    await store.blockLists.replaceAll(BlockKind.keyword, ['local']);
    await store.meta.set(SearchHistory.key, '["new"]');
    for (final mode in RestoreMode.values) {
      for (final part in [SyncPart.keywords, SyncPart.settings]) {
        await expectLater(
          restoreBackup(
            service,
            store,
            file,
            BackupScope.all,
            parts: {part},
            mode: mode,
            expectedFingerprint: fingerprint,
          ),
          throwsA(isA<RestoreStaleException>()),
        );
      }
      await restoreBackup(service, store, file, BackupScope.follows, mode: mode, expectedFingerprint: fingerprint);
    }
    expect(await store.blockLists.list(BlockKind.keyword), ['local']);
  });

  test('merge remaps colliding tag IDs across tags, preferences, live-open, and alerts', () async {
    await store.follows.add(_room('1'));
    await store.tags.replaceAll(
      const [StoreTag(id: 't1', name: 'LocalGroup')],
      const {
        'douyu:1': ['t1'],
      },
    );
    await store.settings.setAll({
      Settings.liveAlertEnabled: true,
      Settings.liveAlertRoomKeys: ['douyu:1'],
      Settings.liveAlertTagIds: ['t1'],
    });

    final incoming = <String, Object?>{
      'backupVersion': 4,
      'favorite': {
        'favoriteRooms': [_room('2').toJson()],
        'favoriteAreas': <Object?>[],
      },
      'tags': {
        'tags': [
          {'id': 't1', 'name': 'RemoteGroup', 'description': '', 'order': 0},
        ],
        'roomTagsMap': {
          'douyu:2': ['t1'],
        },
      },
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'preferences': const RoomListPreferencesSnapshot(
          specialTagId: 't1',
          primary: RoomSwitchPreference(tagIds: ['t1'], specialFirst: true),
          secondary: RoomSwitchPreference(tagIds: ['t1']),
        ).toJson(),
      },
      RoomLiveOpenStore.backupSection: {
        'version': 1,
        'items': [const RoomLiveOpenRule.tag(id: 'rule-1', tag: 't1').toJson()],
      },
      'app': {
        'roomLiveOpenPolicy': {'order': 'forward', 'keyword': '', 'priorityTag': 't1', 'holdSeconds': 30},
      },
      'refresh': {
        'liveAlertEnabled': false,
        'liveAlertRoomKeys': ['douyu:2'],
        'liveAlertTagIds': ['t1'],
      },
    };

    final preview = await previewRestore(store, incoming, BackupScope.all);
    expect(preview.preservesLiveAlertsOnMerge, isTrue);
    expect(preview.liveAlertImpact, (removed: 0, pauses: false));
    expect(preview.fingerprint, isNotNull);

    await restoreBackup(service, store, incoming, BackupScope.all, expectedFingerprint: preview.fingerprint);
    final remoteTag = (await store.tags.all()).singleWhere((t) => t.name == 'RemoteGroup');
    expect(remoteTag.id, isNot('t1'));
    expect(await store.tags.tagsOf(_room('1')), ['t1']);
    expect(await store.tags.tagsOf(_room('2')), [remoteTag.id]);
    final prefs = await store.roomListPreferences.read();
    expect(prefs.specialTagId, remoteTag.id);
    expect(prefs.primary.tagIds, [remoteTag.id]);
    expect(prefs.secondary.tagIds, [remoteTag.id]);
    final rule = (await store.roomLiveOpen.all()).single;
    expect((rule.tagId, rule.enabled), (remoteTag.id, false));
    expect(RoomLiveOpenPolicy.fromJson(store.settings.get(Settings.roomLiveOpenPolicy)).priorityTag, remoteTag.id);
    expect(store.settings.get(Settings.liveAlertEnabled), isTrue);
    expect(store.settings.get(Settings.liveAlertRoomKeys), ['douyu:1', 'douyu:2']);
    expect(store.settings.get(Settings.liveAlertTagIds), ['t1', remoteTag.id]);

    // Replacing just follows must never prune or pause the local alert settings.
    await store.settings.setAll({
      Settings.liveAlertEnabled: true,
      Settings.liveAlertTagIds: const <String>[],
      Settings.liveAlertRoomKeys: ['douyu:1'],
    });
    final replacePreview = await previewRestore(store, incoming, BackupScope.all);
    expect(replacePreview.liveAlertImpactFor({SyncPart.follows}), (removed: 0, pauses: false));
    await restoreBackup(
      service,
      store,
      incoming,
      BackupScope.all,
      parts: {SyncPart.follows},
      mode: RestoreMode.replace,
    );
    expect(store.settings.get(Settings.liveAlertRoomKeys), ['douyu:1']);
    expect(store.settings.get(Settings.liveAlertEnabled), isTrue);
  });

  test('translation merge respects SyncPart.settings, isolates secrets, and rejects stale previews', () async {
    await store.follows.add(_room('1'));
    await store.translation.save(const TranslationPreferences(targetLanguage: 'en'));
    await store.translation.secrets.writeApiKey('openai', 'sk-local-keep-123456');

    final incoming = <String, Object?>{
      'backupVersion': 4,
      'favorite': {
        'favoriteRooms': [_room('2').toJson()],
      },
      TranslationStore.backupSection: {
        'translationEnabled': true,
        'translationTargetLanguage': 'ja',
        'translationApiKey': 'sk-hostile-999999',
      },
    };

    await restoreBackup(service, store, incoming, BackupScope.all, parts: {SyncPart.follows});
    expect(await _followIds(store), ['1', '2']);
    expect((await store.translation.load()).targetLanguage, 'en');

    final stale = await previewRestore(store, incoming, BackupScope.all);
    await store.follows.add(_room('3'));
    await expectLater(
      restoreBackup(service, store, incoming, BackupScope.all, expectedFingerprint: stale.fingerprint),
      throwsA(isA<RestoreStaleException>()),
    );
    expect((await store.translation.load()).targetLanguage, 'en');

    await restoreBackup(service, store, incoming, BackupScope.all, parts: {SyncPart.settings});
    final merged = await store.translation.load();
    expect((merged.enabled, merged.targetLanguage), (true, 'ja'));
    expect(await store.translation.secrets.readApiKey('openai'), 'sk-local-keep-123456');
  });

  test('swaps, aliases and duplicate alerts map once without importing unselected rooms', () async {
    await store.tags.replaceAll(const [StoreTag(id: '1', name: 'First'), StoreTag(id: '2', name: 'Second')], const {});
    await store.follows.add(_room('7'));
    final before = await store.roomListPreferences.followedAt();
    final data = <String, Object?>{
      'backupVersion': 4,
      'favorite': {
        'favoriteRooms': [_room('3').toJson()],
      },
      'tags': {
        'tags': [
          const StoreTag(id: '1', name: 'SECOND').toJson(0),
          const StoreTag(id: '2', name: 'first').toJson(1),
          const StoreTag(id: '3', name: 'Second').toJson(2),
        ],
        'roomTagsMap': {
          '3': ['1', '3', '2'],
        },
      },
      'app': {
        'roomLiveOpenPolicy': {'priorityTag': '2'},
      },
      'refresh': {
        'liveAlertTagIds': ['1', '2', '3', '1'],
        'liveAlertRoomKeys': ['douyu:3', 'douyu:3'],
      },
      RoomLiveOpenStore.backupSection: {
        'version': 1,
        'items': [
          for (final id in ['1', '2', '3']) RoomLiveOpenRule.tag(id: 'rule-$id', tag: id).toJson(),
        ],
      },
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'followAddedAt': {'douyu:7': 123},
        'preferences': const RoomListPreferencesSnapshot(
          specialTagId: '1',
          primary: RoomSwitchPreference(tagIds: ['1', '3', '2']),
          secondary: RoomSwitchPreference(tagIds: ['2', '3', '1']),
        ).toJson(),
      },
    };
    for (var pass = 0; pass < 2; pass++) {
      await mergeBackup(
        service,
        store,
        data,
        BackupScope.all,
        parts: {SyncPart.tags, SyncPart.settings, SyncPart.roomLiveOpen},
      );
      expect(await _followIds(store), ['7']);
      expect(await store.roomListPreferences.followedAt(), before);
      expect(await store.tags.tagsOf(_room('3')), ['2', '1']);
      expect(store.settings.get(Settings.liveAlertTagIds), ['2', '1']);
      expect(store.settings.get(Settings.liveAlertRoomKeys), ['douyu:3']);
      expect(store.settings.get(Settings.roomLiveOpenPolicy)['priorityTag'], '1');
      final prefs = await store.roomListPreferences.read();
      expect(prefs.specialTagId, '2');
      expect(prefs.primary.tagIds, ['2', '1']);
      expect(prefs.secondary.tagIds, ['1', '2']);
      final rules = await store.roomLiveOpen.all();
      expect(rules.map((rule) => rule.tagId), ['2', '1']);
      expect(rules.every((rule) => !rule.enabled), isTrue);
    }
  });

  test('assignment-only preview detects a new link and never clears the tag definitions', () async {
    const local = [StoreTag(id: 'x', name: 'First')];
    await store.tags.replaceAll(local, const {});
    final file = <String, Object?>{
      'backupVersion': 4,
      'tags': {
        'roomTagsMap': {
          'douyu:2': ['x'],
        },
      },
    };
    final preview = await previewRestore(store, file, BackupScope.all);
    expect(preview.changesIn(RestoreMode.merge), isTrue);
    expect(preview.changesIn(RestoreMode.replace), isTrue);
    await restoreBackup(service, store, file, BackupScope.all, parts: {SyncPart.tags}, mode: RestoreMode.replace);
    expect(await store.tags.all(), local);
    expect(await store.tags.tagsOf(_room('2')), ['x']);
    final repeated = await previewRestore(store, file, BackupScope.all);
    expect(repeated.changesIn(RestoreMode.merge), isFalse);
  });

  test('replacing follow dates alone preserves membership and updates only known follows', () async {
    await store.follows.add(_room('1'));
    final file = <String, Object?>{
      'backupVersion': 4,
      RoomListPreferencesStore.backupSection: {
        'version': 1,
        'followAddedAt': {'douyu:1': 123, 'douyu:2': 456},
      },
    };
    final preview = await previewRestore(store, file, BackupScope.all);
    expect(preview.changesIn(RestoreMode.replace), isTrue);
    expect(preview.changesIn(RestoreMode.merge), isFalse);
    await restoreBackup(service, store, file, BackupScope.all, parts: {SyncPart.follows}, mode: RestoreMode.replace);
    expect(await _followIds(store), ['1']);
    expect(await store.roomListPreferences.followedAt(), {'douyu:1': 123});
  });

  for (final mode in RestoreMode.values) {
    test('${mode.name} respects single-part selections, including root translation fields', () async {
      await store.follows.add(_room('1').copyWith(tagIds: ['local']));
      await store.tags.replaceAll(
        const [StoreTag(id: 'local', name: 'Local')],
        const {
          'douyu:1': ['local'],
        },
      );
      await store.roomListPreferences.bindSpecialTag('local');
      final original = (await store.roomListPreferences.read()).toJson();
      await store.translation.save(const TranslationPreferences(targetLanguage: 'en'));
      await store.settings.set(Settings.watchJournalEnabled, true);
      await store.settings.set(Settings.liveAlertTagIds, ['local']);
      final file = <String, Object?>{
        'backupVersion': 4,
        'favorite': {
          'favoriteRooms': [
            _room('1').copyWith(tagIds: ['remote']).toJson(),
            _room('2').copyWith(tagIds: ['remote']).toJson(),
          ],
        },
        'translationTargetLanguage': 'ja',
      };
      expect(restorePartsIn(file), [SyncPart.settings, SyncPart.follows]);
      await restoreBackup(service, store, file, BackupScope.all, parts: {SyncPart.follows}, mode: mode);
      expect((await store.follows.all()).map((r) => r.tagIds), [
        ['local'],
        <String>[],
      ]);
      expect((await store.translation.load()).targetLanguage, 'en');
      expect(await store.tags.tagsOf(_room('1')), ['local']);
      final dates = await store.roomListPreferences.followedAt();
      final data = {
        ...file,
        'favorite': {
          'favoriteRooms': [_room('3').toJson()],
          'shieldList': ['noise'],
          'blockedDanmakuUsers': ['blocked'],
        },
        'history': {
          'historyRooms': [_room('4').toJson()],
        },
        'tags': {
          'tags': [const StoreTag(id: 'remote', name: 'Remote').toJson(0)],
          'roomTagsMap': {
            '3': ['remote'],
          },
        },
        'cookie': {'bilibiliUid': 7, 'bilibiliCookie': 'fixture'},
        'backup': {'backupContents': 'sensitive'},
        RoomLiveOpenStore.backupSection: {
          'version': 1,
          'items': [const RoomLiveOpenRule.tag(id: 'rule', tag: 'remote').toJson()],
        },
        RoomListPreferencesStore.backupSection: {
          'version': 1,
          'preferences': {'specialTagId': 'remote'},
          'followAddedAt': {'douyu:1': 123},
        },
      };
      Future<void> apply(Set<SyncPart> parts) =>
          restoreBackup(service, store, data, BackupScope.all, parts: parts, mode: mode);
      final before = await service.exportAll(includeSensitiveData: true);
      await apply({});
      expect(await service.exportAll(includeSensitiveData: true), before);
      await apply({SyncPart.tags});
      expect(await store.tags.tagsOf(_room('3')), ['remote']);
      expect(store.settings.get(Settings.liveAlertTagIds), ['local']);
      expect((await store.roomListPreferences.read()).toJson(), original);
      expect(await store.roomLiveOpen.all(), isEmpty);
      await apply({SyncPart.accounts});
      expect(store.secrets.cookieFor('bilibili'), 'fixture');
      expect(store.settings.get(Settings.bilibiliUid), 7);
      expect((await store.translation.load()).targetLanguage, 'en');
      await apply({SyncPart.settings});
      expect(store.settings.get(Settings.watchJournalEnabled), isTrue);
      expect(store.settings.get(Settings.backupContents), 'settings');
      expect(store.settings.get(Settings.bilibiliUid), 7);
      expect((await store.translation.load()).targetLanguage, 'ja');
      expect((await store.roomListPreferences.read()).specialTagId, 'remote');
      expect(await store.roomListPreferences.followedAt(), dates);
      expect(await _followIds(store), ['1', '2']);
      expect(await store.history.all(), isEmpty);
      expect(await store.blockLists.list(BlockKind.keyword), isEmpty);
      expect(await store.blockLists.list(BlockKind.user), isEmpty);
      expect(await store.roomLiveOpen.all(), isEmpty);
    });

    test('${mode.name} filters explicit flat selections and scopes stale checks before writes', () async {
      final file = <String, Object?>{
        'favoriteRooms': [_room('2').toJson()],
        'historyRooms': [_room('3').toJson()],
        'shieldList': ['spam'],
        'hideDanmaku': true,
        'bilibiliUid': 7,
        'bilibiliCookie': 'fixture',
        'custom_tags_data': {
          'tags': [const StoreTag(id: 'remote', name: 'Remote').toJson(0)],
        },
      };
      await restoreBackup(service, store, file, BackupScope.all, parts: {SyncPart.keywords}, mode: mode);
      expect(await store.blockLists.list(BlockKind.keyword), ['spam']);
      expect(await store.history.all(), isEmpty);
      expect(await store.tags.all(), isEmpty);
      expect(store.settings.get(Settings.hideDanmaku), isFalse);
      expect(store.settings.get(Settings.bilibiliUid), 0);
      expect(store.secrets.cookieFor('bilibili'), isNull);
      for (final scope in BackupScope.values) {
        final preview = await previewRestore(store, file, scope);
        await store.follows.add(_room(scope.name));
        final before = await service.exportAll();
        await expectLater(
          restoreBackup(service, store, file, scope, mode: mode, expectedFingerprint: preview.fingerprint),
          throwsA(isA<RestoreStaleException>()),
        );
        expect(await service.exportAll(), before);
      }
    });
  }

  test('unresolved tag-only alerts never widen to all follows, and search-only replace keeps multiview', () async {
    await store.follows.add(_room('1'));
    final tagAlertOnly = <String, Object?>{
      'backupVersion': 4,
      'favorite': {
        'favoriteRooms': [_room('1').toJson()],
      },
      'tags': {
        'tags': [const StoreTag(id: 'foreign', name: 'ForeignOnly').toJson(0)],
      },
      'refresh': {
        'liveAlertEnabled': true,
        'liveAlertRoomKeys': const <String>[],
        'liveAlertTagIds': ['foreign'],
      },
    };
    await mergeBackup(service, store, tagAlertOnly, BackupScope.all, parts: {SyncPart.settings});
    expect(store.settings.get(Settings.liveAlertEnabled), isFalse);
    expect(store.settings.get(Settings.liveAlertTagIds), isEmpty);

    final preview = await previewRestore(store, tagAlertOnly, BackupScope.all);
    expect(preview.liveAlertImpactFor({SyncPart.follows, SyncPart.settings}).pauses, isTrue);
    await restoreBackup(
      service,
      store,
      tagAlertOnly,
      BackupScope.all,
      parts: {SyncPart.follows, SyncPart.settings},
      mode: RestoreMode.replace,
    );
    expect(store.settings.get(Settings.liveAlertEnabled), isFalse);
    expect(store.settings.get(Settings.liveAlertTagIds), isEmpty);

    await writeMultiviewSession(store.meta, {
      'layout': 'quad',
      'rooms': [_room('1').toJson()],
    });
    final searchOnly = <String, Object?>{
      'backupVersion': 4,
      'settingsIncluded': false,
      searchSection: {
        'history': ['lol'],
      },
    };
    expect((await previewRestore(store, searchOnly, BackupScope.all)).kept, contains(RestorePartKind.multiview));
    await restoreBackup(
      service,
      store,
      searchOnly,
      BackupScope.all,
      parts: {SyncPart.settings},
      mode: RestoreMode.replace,
    );
    expect(await readMultiviewSession(store.meta), isNotNull);

    final fullWithoutMultiview = <String, Object?>{
      ...searchOnly,
      iptvLibrarySection: {'playlists': <Object?>[], 'guides': <Object?>[]},
    };
    final fullPreview = await previewRestore(store, fullWithoutMultiview, BackupScope.all);
    expect(fullPreview.kept, isNot(contains(RestorePartKind.multiview)));
    expect(fullPreview.changesIn(RestoreMode.replace, selected: {SyncPart.settings}), isTrue);

    // Ambiguous bare roomTagsMap with tag definitions skips destructive assignment clearing on replace.
    await store.follows.replaceAll([_room('77'), LiveRoom(platform: 'huya', roomId: '77')]);
    await store.tags.replaceAll(
      const [StoreTag(id: 'keep', name: 'Keep')],
      const {
        'douyu:77': ['keep'],
      },
    );
    await restoreBackup(
      service,
      store,
      {
        'backupVersion': 4,
        'tags': {
          'tags': [const StoreTag(id: 'new', name: 'New').toJson(0)],
          'roomTagsMap': {
            '77': ['new'],
          },
        },
      },
      BackupScope.all,
      parts: {SyncPart.tags},
      mode: RestoreMode.replace,
    );
    expect(await store.tags.tagsOf(_room('77')), ['keep']);
  });
}
