// F.5a item 5: full backups carry the IPTV playlists and the multi-view's
// last arrangement besides the search words; 3.x's files leave them alone.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_iptv/live_iptv.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/iptv_library.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/features/multiview/logic/multiview_session.dart';
import 'package:pure_live/shared/backup/backup_data.dart';
import 'package:pure_live/shared/backup/backup_iptv.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';

import '../support.dart';

final DateTime _at = DateTime(2026, 10, 1, 20);

IptvPlaylist _playlist(String id, {String name = '', String source = 'https://lists.example/tv.m3u'}) => IptvPlaylist(
  id: id,
  name: name.isEmpty ? 'List $id' : name,
  format: IptvPlaylistFormat.m3u,
  source: source,
  lastRefresh: _at,
  createdAt: _at,
);

IptvChannel _channel(String id, String playlist, {bool favorite = false}) => IptvChannel(
  id: id,
  playlistId: playlist,
  entry: IptvEntry(
    name: 'Channel $id',
    streamUrl: 'https://streams.example/$id.m3u8',
    tvgId: 'tvg-$id',
    groupTitle: 'News',
    channelNumber: 7,
    catchupMode: 'append',
    catchupDays: 3,
    httpHeaders: const {'Referer': 'https://lists.example/'},
  ),
  favorite: favorite,
  sortOrder: 2,
);

const EpgSource _guide = EpgSource(id: 'g1', name: 'Guide', source: 'https://epg.example/t.xml.gz');

/// A file as it comes back from disk: through JSON text.
Map<String, Object?> _roundTrip(Map<String, Object?> json) => jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  setUpAll(loadStrings);

  late AppServices source;
  late AppServices target;
  setUp(() async {
    source = await testServices();
    target = await testServices();
  });
  tearDown(() async {
    await source.close();
    await target.close();
  });

  test(
    'room notes preview detects text changes on the same identity and selected restore preserves other parts',
    () async {
      final a = LiveRoom(platform: 'bilibili', roomId: 'a');
      final b = LiveRoom(platform: 'huya', roomId: 'b');
      await source.store.roomTools.setNote(a, 'Remote');
      await target.store.roomTools.setNote(a, 'Local');
      await target.store.roomTools.associate(a, b);
      await target.store.roomTools.setUserMark(
        const MarkedChatUser(platform: 'bilibili', userId: '123', style: UserMarkStyle.warm),
      );
      final file = await BackupService(source.store).exportAll();
      final onlyNotes = pickSyncParts(file, {SyncPart.roomNotes});
      final preview = await previewRestore(target.store, onlyNotes, BackupScope.all);
      final part = preview.parts.singleWhere((p) => p.kind == RestorePartKind.roomNotes);
      expect(part.updated, 1);
      expect(part.unchangedIn(RestoreMode.merge), isTrue, reason: 'merge preserves existing user text');
      expect(part.unchangedIn(RestoreMode.replace), isFalse);
      await restoreBackup(
        BackupService(target.store),
        target.store,
        file,
        BackupScope.all,
        parts: {SyncPart.roomNotes},
        mode: RestoreMode.replace,
      );
      expect((await target.store.roomTools.notes()).single.text, 'Remote');
      expect(await target.store.roomTools.relatedTo(a), hasLength(1));
      expect((await target.store.roomTools.markedUsers()).single.style, UserMarkStyle.warm);
      await restoreBackup(
        BackupService(target.store),
        target.store,
        {
          'backupVersion': 3,
          'favorite': {'favoriteRooms': <Object?>[]},
        },
        BackupScope.all,
        mode: RestoreMode.replace,
      );
      expect((await target.store.roomTools.notes()).single.text, 'Remote');
      expect(await target.store.roomTools.relatedTo(a), hasLength(1));
    },
  );

  test('association preview detects linking existing identities and the merge preserves all members', () async {
    LiveRoom room(String id) => LiveRoom(platform: 'bilibili', roomId: id);
    await source.store.roomTools.associate(room('a'), room('c'));
    await target.store.roomTools.associate(room('a'), room('b'));
    await target.store.roomTools.associate(room('c'), room('d'));
    final file = pickSyncParts(await BackupService(source.store).exportAll(), {SyncPart.roomAssociations});
    final preview = await previewRestore(target.store, file, BackupScope.all);
    final part = preview.parts.singleWhere((p) => p.kind == RestorePartKind.roomAssociations);
    expect(part.added, 0);
    expect(part.updated, 2);
    expect(part.unchangedIn(RestoreMode.merge), isFalse);
    await restoreBackup(BackupService(target.store), target.store, file, BackupScope.all);
    expect((await target.store.roomTools.relatedTo(room('a'))).map((r) => r.roomId), unorderedEquals(['b', 'c', 'd']));
  });

  Future<IptvLibrary> fill(LiveStore store) async {
    final library = StoreIptvLibrary(store);
    await library.saveGuide(_guide, const [], const [], expected: null);
    await library.savePlaylist(_playlist(IptvPlaylist.hotId, name: 'hot'), [
      _channel('hot-1', IptvPlaylist.hotId),
    ], expected: null);
    await library.savePlaylist(
      _playlist('p1'),
      [_channel('c1', 'p1', favorite: true), _channel('c2', 'p1')],
      expected: null,
      mappings: (
        upserts: [
          EpgMapping(
            channelId: 'c1',
            playlistId: 'p1',
            epgChannelKey: epgChannelKey('g1', 'one'),
            epgSourceId: 'g1',
            origin: 'manual',
            locked: true,
          ),
        ],
        deletes: const [],
      ),
    );
    await writeMultiviewSession(store.meta, {
      'layout': 'quad',
      'smallCellsLowQuality': true,
      'danmaku': false,
      'rooms': [
        LiveRoom(platform: 'douyu', roomId: '1', nick: 'a').toJson(),
        null,
        LiveRoom(platform: 'bilibili', roomId: '2', nick: 'b').toJson(),
      ],
    });
    return library;
  }

  test('V02.101 malformed portable overlay rejects before replacing any existing data', () async {
    await fill(target.store);
    await target.store.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: 'kept')]);
    await target.store.settings.set(Settings.themeMode, 'Dark');
    final beforeSession = await target.store.meta.get(multiviewSessionKey);
    final valid = MultiviewOverlayConfig(enabled: true).toJson();
    for (final invalid in <Map<String, Object?>>[
      {
        'overlay': {'v': 99},
      },
      {'overlay': valid, 'ownedCellCount': 0},
      {'overlay': valid, 'ownedCellCount': 10},
      {'overlay': valid, 'ownedCellCount': '4'},
    ]) {
      final file = _roundTrip(await exportBackup(BackupService(source.store), source.store, BackupScope.all));
      file[multiviewSection] = {
        'session': {'layout': 'quad', 'rooms': <Object?>[], ...invalid},
      };
      await expectLater(
        restoreBackup(BackupService(target.store), target.store, file, BackupScope.all, mode: RestoreMode.replace),
        throwsFormatException,
      );
      expect(target.store.settings.get(Settings.themeMode), 'Dark');
      expect((await target.store.follows.all()).map((room) => room.roomId), ['kept']);
      expect(await target.store.meta.get(multiviewSessionKey), beforeSession);
      expect((await StoreIptvLibrary(target.store).playlists()).map((entry) => entry.id), contains('p1'));
    }
  });

  test('V02.101 portable overlay round-trips while old rooms remain intact', () async {
    await fill(source.store);
    final stored = (await readMultiviewSession(source.store.meta))!;
    final overlay = MultiviewOverlayConfig(enabled: true).toJson();
    await writeMultiviewSession(source.store.meta, {...stored, 'overlay': overlay, 'ownedCellCount': 4});
    final file = _roundTrip(await exportBackup(BackupService(source.store), source.store, BackupScope.all));
    await restoreBackup(BackupService(target.store), target.store, file, BackupScope.all);
    final restored = (await readMultiviewSession(target.store.meta))!;
    expect(restored['overlay'], overlay);
    expect(restored['ownedCellCount'], 4);
    expect(restored['rooms'], stored['rooms']);
  });

  test('V02.101 corrupt local overlay drops only new fields and keeps legacy rooms', () async {
    await fill(target.store);
    final original = (await readMultiviewSession(target.store.meta))!;
    await target.store.meta.set(
      multiviewSessionKey,
      jsonEncode({
        ...original,
        'overlay': {'v': 99},
        'ownedCellCount': 10,
      }),
    );
    final recovered = (await readMultiviewSession(target.store.meta))!;
    expect(recovered['rooms'], original['rooms']);
    expect(recovered['layout'], 'quad');
    expect(recovered.containsKey('overlay'), isFalse);
    expect(recovered.containsKey('ownedCellCount'), isFalse);
  });

  test('data-only replacement applies extra data without resetting preferences', () async {
    await fill(source.store);
    await source.store.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: '2')]);
    await target.store.follows.replaceAll([LiveRoom(platform: 'douyu', roomId: '1')]);
    await target.store.settings.setAll({Settings.themeMode: 'Dark', Settings.preferredVideoCodec: 'h265'});
    final file = _roundTrip(
      await exportBackup(BackupService(source.store), source.store, BackupScope.all, contents: BackupContents.data),
    );
    expect(file['settingsIncluded'], isFalse);
    final parts = syncPartsIn(file).toSet();
    expect(parts, contains(SyncPart.settings), reason: 'the IPTV data is selected');
    await restoreBackup(
      BackupService(target.store),
      target.store,
      onlySyncParts(file, parts),
      BackupScope.all,
      parts: parts,
      mode: RestoreMode.replace,
    );
    expect(target.store.settings.get(Settings.themeMode), 'Dark');
    expect(target.store.settings.get(Settings.preferredVideoCodec), 'h265');
    expect([for (final room in await target.store.follows.all()) room.roomId], ['2']);
    expect([for (final list in await StoreIptvLibrary(target.store).playlists()) list.id], contains('p1'));
  });

  test('settings replacement keeps choices that never travel in backups', () async {
    await source.store.settings.set(Settings.themeMode, 'Light');
    await target.store.settings.setAll({Settings.themeMode: 'Dark', Settings.backupContents: 'sensitive'});
    final file = _roundTrip(await exportBackup(BackupService(source.store), source.store, BackupScope.all));
    final parts = {SyncPart.settings};
    await restoreBackup(
      BackupService(target.store),
      target.store,
      onlySyncParts(file, parts),
      BackupScope.all,
      parts: parts,
      mode: RestoreMode.replace,
    );
    expect(target.store.settings.get(Settings.themeMode), 'Light');
    expect(target.store.settings.get(Settings.backupContents), 'sensitive');
  });

  test('c1, c2: a full backup has the playlists (not the built-in one), the guides and the arrangement', () async {
    final store = source.store;
    await fill(store);
    final file = await exportBackup(BackupService(store), store, BackupScope.all);
    final iptv = file[iptvLibrarySection]! as Map<String, Object?>;
    final playlists = iptv['playlists']! as List<Object?>;
    expect(playlists, hasLength(1), reason: 'the hot playlist is built in');
    final playlist = playlists.single! as Map<String, Object?>;
    expect(playlist['id'], 'p1');
    expect([for (final channel in playlist['channels']! as List<Object?>) (channel! as Map)['id']], ['c1', 'c2']);
    expect((playlist['mappings']! as List<Object?>).single, containsPair('locked', true));
    expect((iptv['guides']! as List<Object?>).single, containsPair('source', 'https://epg.example/t.xml.gz'));
    expect((file[multiviewSection]! as Map)['session'], containsPair('layout', 'quad'));
    // 3.x's own IPTV section (the settings) is still there.
    expect(file['iptv'], isA<Map<String, Object?>>());
    // A follows-only file has neither.
    final follows = await exportBackup(BackupService(store), store, BackupScope.follows);
    expect(follows.keys, isNot(contains(iptvLibrarySection)));
    expect(follows.keys, isNot(contains(multiviewSection)));
  });

  test('c1, c2: 合并 joins the playlists, adds the guide and the arrangement too', () async {
    await fill(source.store);
    final file = _roundTrip(await exportBackup(BackupService(source.store), source.store, BackupScope.all));

    final store = target.store;
    final library = StoreIptvLibrary(store);
    await library.savePlaylist(_playlist(IptvPlaylist.hotId, name: 'hot'), [
      _channel('mine-hot', IptvPlaylist.hotId),
    ], expected: null);
    await library.savePlaylist(_playlist('old'), [_channel('o1', 'old')], expected: null);

    final preview = await previewRestore(store, file, BackupScope.all);
    final iptv = preview.parts.firstWhere((part) => part.kind == RestorePartKind.iptv);
    expect((iptv.current, iptv.incoming, iptv.added, iptv.removed), (1, 1, 1, 1));
    final multiview = preview.parts.firstWhere((part) => part.kind == RestorePartKind.multiview);
    expect((multiview.current, multiview.incoming, multiview.added), (0, 2, 2));

    // 合并 adds the file's playlist and keeps the device's own ('old').
    await restoreBackup(BackupService(store), store, file, BackupScope.all);
    expect([
      for (final playlist in await library.playlists()) playlist.id,
    ], unorderedEquals([IptvPlaylist.hotId, 'p1', 'old']));
    expect((await library.playlist('p1'))!.lastRefresh, _at);
    final channels = await library.channels('p1');
    expect([for (final channel in channels) channel.id], ['c1', 'c2'], reason: 'ids kept: followed channels match');
    final first = channels.first;
    expect((first.favorite, first.sortOrder, first.entry.tvgId, first.entry.channelNumber), (true, 2, 'tvg-c1', 7));
    expect(first.entry.httpHeaders, isNotEmpty);
    expect(first.entry.catchupDays, 3);
    expect((await library.mappings('p1')).single.locked, isTrue);
    expect([for (final channel in await library.channels(IptvPlaylist.hotId)) channel.id], ['mine-hot']);
    expect((await library.guideSources()).single.source, _guide.source);
    final session = await readMultiviewSession(store.meta);
    expect(session!['layout'], 'quad');
    expect((session['rooms']! as List).whereType<Map<String, Object?>>(), hasLength(2));

    // 覆盖 empties the playlists first, so the device's own 'old' goes.
    await restoreBackup(BackupService(store), store, file, BackupScope.all, mode: RestoreMode.replace);
    expect([
      for (final playlist in await library.playlists()) playlist.id,
    ], unorderedEquals([IptvPlaylist.hotId, 'p1']));
  });

  test('a 3.x backup has neither: the playlists and the arrangement stay', () async {
    final store = target.store;
    final library = await fill(store);
    final legacy = {
      'backupVersion': 3,
      'favorite': {'favoriteRooms': <Object?>[], 'favoriteAreas': <Object?>[]},
      'iptv': {'isAutoSyncEnabled': true},
    };
    final preview = await previewRestore(store, legacy, BackupScope.all);
    expect(preview.kept, containsAll([RestorePartKind.iptv, RestorePartKind.multiview]));
    await restoreBackup(BackupService(store), store, legacy, BackupScope.all);
    expect([
      for (final playlist in await library.playlists()) playlist.id,
    ], unorderedEquals([IptvPlaylist.hotId, 'p1']));
    expect((await readMultiviewSession(store.meta))!['layout'], 'quad');
  });

  test('unreadable entries and repeated ids are left out; an arrangement that is not one is ignored', () {
    final backup = iptvBackupIn({
      iptvLibrarySection: {
        'playlists': [
          {'id': '', 'name': 'x', 'format': 'm3u'},
          {'id': 'p', 'name': 'P', 'format': 'zip'},
          {
            'id': 'q',
            'name': 'Q',
            'format': 'txt',
            'channels': [
              {'id': 'c', 'url': ''},
              {'id': 'd', 'url': 'https://x.example/d'},
              'nonsense',
            ],
          },
          // The same id again: the first one counts.
          {'id': 'q', 'name': 'Q2', 'format': 'm3u'},
        ],
        'guides': [
          {'id': 'g', 'name': 'G', 'source': ''},
        ],
      },
    })!;
    expect([for (final entry in backup.playlists) entry.playlist.id], ['q']);
    expect([for (final channel in backup.playlists.single.channels) channel.id], ['d']);
    expect(backup.guides, isEmpty);
    expect(iptvBackupIn({'iptv': <String, Object?>{}}), isNull);
    expect(
      multiviewSessionIn({
        multiviewSection: {
          'session': {'rooms': 'x'},
        },
      }),
      isNull,
    );
    expect(multiviewSessionOf({'layout': 'single', 'extra': 1}), {
      'layout': 'single',
      'smallCellsLowQuality': false,
      'danmaku': false,
      'rooms': <Object?>[],
    });
  });
}
