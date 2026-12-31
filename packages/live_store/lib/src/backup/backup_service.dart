import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:live_core/live_core.dart';
import 'package:live_store/src/block_lists.dart';
import 'package:live_store/src/legacy/legacy_snapshot.dart';
import 'package:live_store/src/live_store.dart';
import 'package:live_store/src/local_events.dart';
import 'package:live_store/src/room_list_preferences.dart';
import 'package:live_store/src/room_live_open.dart';
import 'package:live_store/src/room_schedule.dart';
import 'package:live_store/src/room_tools.dart';
import 'package:live_store/src/saved_room_queue.dart';
import 'package:live_store/src/secrets.dart';
import 'package:live_store/src/settings/setting.dart';
import 'package:live_store/src/settings/settings.dart';
import 'package:live_store/src/translation_store.dart';
import 'package:live_store/src/webdav.dart';
import 'package:live_translate/live_translate.dart';

/// Backups in 3.x's file layout (backup_controller.dart at v3.2.11), so
/// files move both ways between 3.x and v4.
///
/// - Written with `backupVersion: 4` and 3.x's sections; 3.x reads any
///   version above 3 as "latest compatible" and ignores the keys it does
///   not know (v4's new settings, `startedAt`, the local interaction's
///   history in `localEvents`, D08.1).
/// - Read: the flat format without a version, versions 2..4, and the
///   follows-only file (`backupScope: favorites`).
/// - Accounts (`cookie`, `webdav` with passwords) only when asked, as in
///   3.x; the remembered sign-ins (V01.2) travel in `cookie` as
///   `<site>Accounts`.
final class BackupService {
  /// Creates the service for `store`.
  new(this._store);

  final LiveStore _store;
  bool _restoring = false;

  /// The version written.
  static const int version = 4;

  /// Everything as 3.x's full backup; [includeSensitiveData] adds cookies
  /// and WebDAV passwords (3.x `exportAllSettings`). [includeSettings] false
  /// writes the app's data only, without any preference: the file's
  /// `settingsIncluded` says which one it is.
  Future<Map<String, Object?>> exportAll({bool includeSensitiveData = false, bool includeSettings = true}) async {
    final sections = <String, Map<String, Object?>>{};
    if (includeSettings) {
      for (final setting in Settings.all) {
        if (setting.scope != SettingScope.synced) continue;
        final value = _store.settings.get(setting);
        sections.putIfAbsent(setting.section, () => {})[setting.backupKey] = setting == Settings.pageSizeOptions
            ? [for (final part in (value as String).split(',')) ?int.tryParse(part.trim())]
            : setting.encode(value);
      }
    }
    sections.putIfAbsent('favorite', () => {}).addAll({
      'shieldList': await _store.blockLists.list(BlockKind.keyword),
      'blockedDanmakuUsers': await _store.blockLists.list(BlockKind.user),
      'favoriteRooms': [for (final room in await _store.follows.all()) room.toJson()],
      'favoriteAreas': [for (final area in await _store.followAreas.all()) area.toJson()],
    });
    sections.putIfAbsent('history', () => {})['historyRooms'] = [
      for (final room in await _store.history.all()) room.toJson(),
    ];
    final tags = await _store.tags.all();
    sections['tags'] = {
      'tags': [for (var i = 0; i < tags.length; i++) tags[i].toJson(i)],
      'roomTagsMap': await _store.tags.assignments(),
    };
    // D08.1: the local interaction's history, when there is any (3.x
    // ignores the section; a file without it leaves the history as it is).
    final events = await _store.localEvents.all();
    if (events.isNotEmpty) {
      sections[LocalEventStore.backupSection] = {
        'events': [for (final event in events) event.toJson()],
      };
    }
    sections[RoomToolsStore.notesSection] = {
      'version': 1,
      'items': [for (final note in await _store.roomTools.notes()) note.toJson()],
    };
    sections[RoomToolsStore.associationsSection] = {
      'version': 1,
      'items': [for (final group in await _store.roomTools.associations()) group.toJson()],
    };
    sections[RoomToolsStore.usersSection] = {
      'version': 1,
      'items': [for (final user in await _store.roomTools.markedUsers()) user.toJson()],
    };
    sections[SavedRoomQueueStore.backupSection] = await _store.savedRoomQueue.exportBackup();
    sections[RoomScheduleStore.backupSection] = await _store.roomSchedules.exportBackup();
    sections[RoomLiveOpenStore.backupSection] = await _store.roomLiveOpen.exportBackup();
    sections[RoomListPreferencesStore.backupSection] = await _store.roomListPreferences.exportBackup(
      includePreferences: includeSettings,
    );
    if (includeSettings && await _store.translation.hasStoredPreferences()) {
      sections[TranslationStore.backupSection] = await _store.translation.exportPortableBackup();
    }
    if (includeSensitiveData) {
      final current = await _store.webdav.current();
      sections['webdav'] = {
        'currentWebDavConfig': current == null ? '' : jsonEncode(current.toJson()),
        'webDavConfigs': [for (final config in await _store.webdav.all()) config.toJson()],
      };
      final secrets = _store.secrets;
      sections['cookie'] = {
        for (final site in secrets.cookieSites) '${site}Cookie': secrets.cookieFor(site),
        'douyuLtp0': secrets.read(SecretRefs.douyuLtp0) ?? '',
        'douyuDid': secrets.read(SecretRefs.douyuDid) ?? '',
        'bilibiliUid': _store.settings.get(Settings.bilibiliUid),
        'douyuCookieSavedAt': _store.settings.get(Settings.douyuCookieSavedAt),
        // The remembered sign-ins (V01.2) go where the cookies go; 3.x
        // ignores the key.
        for (final site in _store.accounts.sites)
          '$site${LegacySnapshot.accountsSuffix}': [for (final account in _store.accounts.of(site)) account.toJson()],
      };
    }
    return {
      'backupVersion': version,
      'sensitiveDataIncluded': includeSensitiveData,
      // 3.x ignores the key; a file without the `settings` sections is read
      // as "settings unchanged" by the restore.
      'settingsIncluded': includeSettings,
      ...sections,
    };
  }

  /// The follows-only file: followed rooms and areas, nothing else (3.x
  /// `exportFavoriteSettings`).
  Future<Map<String, Object?>> exportFollows() async => {
    'backupVersion': version,
    'backupScope': 'favorites',
    'favorite': {
      'favoriteRooms': [for (final room in await _store.follows.all()) room.toJson()],
      'favoriteAreas': [for (final area in await _store.followAreas.all()) area.toJson()],
    },
    RoomListPreferencesStore.backupSection: await _store.roomListPreferences.exportBackup(includePreferences: false),
  };

  /// Throws [FormatException] for a file written by a newer app
  /// (`backupVersion` above [version]): Obtainium refuses a newer
  /// schemaVersion the same way instead of reading it half-way.
  static void checkVersion(Map<String, Object?> json) {
    if (json['backupVersion'] case final int fileVersion when fileVersion > version) {
      throw const FormatException('Backup written by a newer version');
    }
  }

  /// Restores a full backup. The whole file is read and checked first
  /// ([FormatException] before anything is written); then each part the
  /// file has replaces the stored one. Parts the file does not have stay as
  /// they are (3.x reset them to defaults). A follows-only file is refused
  /// here, as in 3.x. One restore at a time ([StateError]).
  /// [recognizesAppData] can recognize a file containing only application
  /// sections that the caller validates and applies in [after].
  /// [preserveRoomTags] also protects legacy IDs embedded in room records
  /// when the user selects rooms but leaves tags unchecked.
  Future<void> restoreAll(
    Map<String, Object?> json, {
    Future<void> Function()? clear,
    Future<void> Function()? after,
    bool Function(Map<String, Object?> data)? recognizesAppData,
    bool preserveRoomTags = false,
  }) => _exclusive(() async {
    checkVersion(json);
    if (json['backupScope'] == 'favorites') {
      throw const FormatException('Favorites-only backup requires favorites restore');
    }
    final snapshot = LegacySnapshot.fromBackup(json, recognizesAppData: recognizesAppData);
    final notes = RoomToolsStore.notesInBackup(json);
    final groups = RoomToolsStore.associationsInBackup(json);
    final users = RoomToolsStore.usersInBackup(json);
    final queue = SavedRoomQueueStore.inBackup(json);
    final schedules = RoomScheduleStore.inBackup(json);
    final liveOpen = RoomLiveOpenStore.inBackup(json);
    final listPreferences = RoomListPreferencesStore.inBackup(json);
    final translation = TranslationStore.inBackup(json);
    await _restoreTransaction(() async {
      if (preserveRoomTags) {
        if (snapshot.follows case final rooms?) snapshot.follows = _keepTags(rooms, await _store.follows.all());
        if (snapshot.history case final rooms?) snapshot.history = _keepTags(rooms, await _store.history.all());
      }
      if (clear != null) await clear();
      await _apply(
        snapshot,
        json,
        roomNotes: notes,
        roomAssociations: groups,
        markedUsers: users,
        savedQueue: queue,
        roomSchedules: schedules,
        liveOpen: liveOpen,
        listPreferences: listPreferences,
        translation: translation,
      );
      if (after != null) await after();
    });
  });

  List<LiveRoom> _keepTags(List<LiveRoom> incoming, List<LiveRoom> local) {
    final tags = {for (final room in local) room.identityKey: room.tagIds};
    return [for (final room in incoming) room.copyWith(tagIds: tags[room.identityKey] ?? const [])];
  }

  /// Sanitizes a WebDAV or LAN sync payload against the 7-category translation isolation policy.
  static Map<String, Object?> sanitizeTranslationTransfer(
    Map<String, Object?> payload, {
    required bool forExport,
    bool includeSensitiveBackup = false,
  }) => TranslationStore.sanitizeExternalTransfer(
    payload,
    forExport: forExport,
    includeSensitiveBackup: includeSensitiveBackup,
  );

  Future<T> _restoreTransaction<T>(Future<T> Function() action) async {
    final translationRevision = _store.translation.writeRevision;
    try {
      return await _store.database.transaction(action);
    } on Object {
      // All restore modes share the rollback boundary and cached state.
      await _store.settings.reload();
      await _store.secrets.reload();
      if (_store.translation.writeRevision != translationRevision) await _store.translation.reload();
      rethrow;
    }
  }

  /// Writes [snapshot] (already validated) and the parts only a file carries.
  Future<void> _apply(
    LegacySnapshot snapshot,
    Map<String, Object?> json, {
    List<LiveRoom>? savedQueue,
    List<RoomOpenSchedule>? roomSchedules,
    List<RoomLiveOpenRule>? liveOpen,
    List<RoomNote>? roomNotes,
    List<RoomAssociationGroup>? roomAssociations,
    List<MarkedChatUser>? markedUsers,
    Map<String, Object?>? listPreferences,
    TranslationJson? translation,
  }) async {
    final store = _store;
    if (savedQueue != null) await store.savedRoomQueue.replaceAll(savedQueue);
    if (roomSchedules != null) await store.roomSchedules.replaceAll(roomSchedules);
    if (liveOpen != null) await store.roomLiveOpen.restore(liveOpen);
    if (roomNotes != null) await store.roomTools.replaceNotes(roomNotes);
    if (roomAssociations != null) await store.roomTools.replaceAssociations(roomAssociations);
    if (markedUsers != null) await store.roomTools.replaceMarkedUsers(markedUsers);
    if (snapshot.settings.isNotEmpty) await store.settings.setAll(snapshot.settings);
    if (snapshot.follows case final rooms?) await store.follows.replaceAll(rooms);
    if (snapshot.followAreas case final areas?) await store.followAreas.replaceAll(areas);
    if (snapshot.history case final rooms?) await store.history.replaceAll(rooms);
    if (snapshot.blockedKeywords case final values?) await store.blockLists.replaceAll(BlockKind.keyword, values);
    if (snapshot.blockedUsers case final values?) await store.blockLists.replaceAll(BlockKind.user, values);
    if (snapshot.tags != null || snapshot.roomTags != null) {
      await store.tags.replaceAll(snapshot.tags ?? await store.tags.all(), snapshot.roomTags ?? const {});
    }
    if (listPreferences != null) await store.roomListPreferences.restore(listPreferences);
    if (translation != null) await store.translation.restorePortableBackup(translation);
    if (snapshot.webdav case final configs?) {
      await store.webdav.replaceAll(
        configs,
        current: snapshot.currentWebDav == null ? null : WebDavConfig(name: snapshot.currentWebDav!, address: ''),
      );
    }
    if (snapshot.secrets case final secrets?) await store.secrets.writeAll(secrets);
    if (LocalEventStore.inBackup(json) case final events?) await store.localEvents.replaceAll(events);
    // Added to the remembered sign-ins, never replacing them: the file's
    // current cookie is the current one, the others stay switchable.
    for (final MapEntry(key: site, value: accounts) in (snapshot.savedAccounts ?? const {}).entries) {
      await store.accounts.merge(site, accounts);
    }
  }

  /// Restores only the followed rooms and areas the file has; everything
  /// else stays (3.x `restoreFavoriteSettings`). Accepts full and
  /// follows-only files. [before] runs inside the transaction after parsing,
  /// so a stale preview can be rejected before any replacements.
  Future<void> restoreFollows(Map<String, Object?> json, {Future<void> Function()? before}) => _exclusive(() async {
    checkVersion(json);
    final version = json['backupVersion'];
    if (version != null && (version is! int || version < 1)) throw const FormatException('Invalid backup version');
    final favorite = version == null ? json : json['favorite'];
    if (favorite is! Map) throw const FormatException('Invalid backup section: favorite');
    if (!favorite.containsKey('favoriteRooms') && !favorite.containsKey('favoriteAreas')) {
      throw const FormatException('No favorite lists in backup');
    }
    final snapshot = LegacySnapshot.fromBackup({
      'backupVersion': 3,
      'favorite': {
        if (favorite.containsKey('favoriteRooms')) 'favoriteRooms': favorite['favoriteRooms'],
        if (favorite.containsKey('favoriteAreas')) 'favoriteAreas': favorite['favoriteAreas'],
      },
    });
    Map<String, Object?>? listMetadata;
    if (snapshot.follows != null && json.containsKey(RoomListPreferencesStore.backupSection)) {
      final raw = json[RoomListPreferencesStore.backupSection];
      if (raw is! Map) throw const FormatException('Invalid follow metadata');
      // Follows-only restore imports dates, never unrelated sorting/preferences.
      if (raw.containsKey('followAddedAt')) {
        listMetadata = RoomListPreferencesStore.inBackup({
          RoomListPreferencesStore.backupSection: {'version': raw['version'], 'followAddedAt': raw['followAddedAt']},
        });
      }
    }
    await _restoreTransaction(() async {
      if (before != null) await before();
      if (snapshot.follows case final rooms?) {
        await _store.follows.replaceAll(_keepTags(rooms, await _store.follows.all()));
      }
      if (snapshot.followAreas case final areas?) await _store.followAreas.replaceAll(areas);
      if (listMetadata != null) await _store.roomListPreferences.restore(listMetadata);
    });
  });

  /// Runs [action] as the one restore at a time ([StateError] when another
  /// runs). The 4.x merged restore writes the store itself and keeps the
  /// same lock as [restoreAll] this way.
  Future<T> runExclusive<T>(Future<T> Function() action) => _exclusive(() => _restoreTransaction(action));

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_restoring) throw StateError('A settings restore is already running');
    _restoring = true;
    try {
      return await action();
    } finally {
      _restoring = false;
    }
  }

  /// Writes [data] to [file] safely: a `.part` file first, the old file kept
  /// as `.previous` until the new one is in place, an interrupted earlier
  /// replacement recovered first (3.x `_writeBackup`).
  static Future<void> writeFile(File file, Map<String, Object?> data) async {
    final staged = File('${file.path}.part');
    final previous = File('${file.path}.previous');
    await file.parent.create(recursive: true);
    if (previous.existsSync()) {
      if (file.existsSync()) {
        await previous.delete();
      } else {
        await previous.rename(file.path);
      }
    }
    if (staged.existsSync()) await staged.delete();
    try {
      // Encoded and gzipped off the UI isolate, as Obtainium's
      // encodeJsonBytesOffIsolate: a long history is megabytes of JSON and
      // the page would drop frames; gzip takes it down to a tenth or less.
      await staged.writeAsBytes(await encode(data), flush: true);
      final hadPrevious = file.existsSync();
      if (hadPrevious) await file.rename(previous.path);
      try {
        await staged.rename(file.path);
      } on FileSystemException {
        if (hadPrevious && previous.existsSync() && !file.existsSync()) await previous.rename(file.path);
        rethrow;
      }
      if (previous.existsSync()) {
        try {
          await previous.delete();
        } on FileSystemException {
          // The new backup is in place; the next write cleans up.
        }
      }
    } on Object {
      if (staged.existsSync()) await staged.delete();
      rethrow;
    }
  }

  /// Reads a backup file; [FormatException] when it is not a JSON object.
  static Future<Map<String, Object?>> readFile(File file) async => await decodeAsync(await file.readAsBytes());

  /// The bytes of a backup file: the indented JSON, gzipped (J03.1).
  /// Encoded off the UI isolate: a long history is megabytes of JSON and
  /// the restore page would drop frames.
  static Future<Uint8List> encode(Map<String, Object?> data) => Isolate.run(
    () => Uint8List.fromList(gzip.encode(JsonUtf8Encoder('  ').convert(data))),
    debugName: 'backup-encode',
  );

  /// Decodes a local or downloaded backup away from the UI isolate. Format
  /// failures and the gzip expansion limit keep their typed exceptions.
  static Future<Map<String, Object?>> decodeAsync(List<int> bytes) =>
      Isolate.run(() => decode(bytes), debugName: 'backup-decode');

  /// A backup file's bytes as its JSON object. Gzip when the bytes carry
  /// the gzip header (every v4 file); plain UTF-8 JSON otherwise, which is
  /// what 3.x wrote. [FormatException] when it is not a JSON object.
  static Map<String, Object?> decode(List<int> bytes) {
    final text = bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b
        ? utf8.decode(_gunzip(bytes), allowMalformed: true)
        : utf8.decode(bytes, allowMalformed: true);
    final data = jsonDecode(text);
    if (data is! Map<String, Object?>) throw const FormatException('Not a backup file');
    return data;
  }

  /// The most bytes a gzipped backup may expand to here: a tiny file must not
  /// be able to ask the restore page for gigabytes (a decompression bomb).
  static const int maxDecodedBytes = 64 * 1024 * 1024;

  static Uint8List _gunzip(List<int> bytes) {
    final out = BytesBuilder(copy: false);
    final sink = gzip.decoder.startChunkedConversion(_LimitedSink._(out, maxDecodedBytes));
    for (var offset = 0; offset < bytes.length; offset += 16 * 1024) {
      sink.add(bytes.sublist(offset, (offset + 16 * 1024).clamp(0, bytes.length)));
    }
    sink.close();
    return out.takeBytes();
  }
}

/// A sink that refuses more than the configured number of bytes.
final class _LimitedSink implements Sink<List<int>> {
  new _(this._out, this._limit);

  final BytesBuilder _out;
  final int _limit;
  int _total = 0;

  @override
  void add(List<int> data) {
    _total += data.length;
    if (_total > _limit) throw const FormatException('Backup expands too far');
    _out.add(data);
  }

  @override
  void close() {}
}
