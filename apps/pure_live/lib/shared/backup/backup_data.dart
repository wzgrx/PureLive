import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_iptv/live_iptv.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/iptv_library.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/multiview/logic/multiview_session.dart';
import 'package:pure_live/features/search/search_history.dart';
import 'package:pure_live/shared/backup/backup_iptv.dart';
import 'package:pure_live/shared/backup/restore_guards.dart';
import 'package:pure_live/shared/backup/restore_merge.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';

export 'package:pure_live/shared/backup/restore_guards.dart'
    show RestoreStaleException, computeRestoreFingerprint, pruneLiveAlertsForCurrentFollows;

/// The one backup service of the pages (local files and WebDAV share it, so
/// its "one restore at a time" lock covers both).
final Provider<BackupService> backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(ref.watch(storeProvider)),
);

/// What a backup holds or a restore applies.
enum BackupScope {
  /// Everything (3.x "create backup" / "recover backup").
  all,

  /// Followed rooms and areas only (3.x "favorites only").
  follows,
}

/// What a new full backup carries (J03.1's three choices, as Obtainium's
/// export asks "apps" or "apps and settings"): the app's data only, that
/// plus the preferences, or that plus the sensitive entries.
enum BackupContents {
  /// The app's data only: follows, history, groups, block lists, search
  /// words, the IPTV playlists and the multi-view arrangement. No setting
  /// travels, so a restore leaves every preference as it is.
  data('backup_contents_data', 'backup_contents_data_desc'),

  /// The app's data and every preference, without the account cookies, the
  /// WebDAV passwords and the remembered sign-ins.
  settings('backup_contents_settings', 'backup_contents_settings_desc'),

  /// The app's data, the preferences and the sensitive entries (the
  /// default of 3.x's own backups when asked).
  sensitive('backup_contents_sensitive', 'backup_contents_sensitive_desc');

  new(this.labelKey, this.descriptionKey);

  /// Translation key of the choice's name.
  final String labelKey;

  /// Translation key of the line under it.
  final String descriptionKey;

  /// Whether the preferences travel.
  bool get includesSettings => this != BackupContents.data;

  /// Whether the cookies, the passwords and the sign-ins travel.
  bool get includesSensitiveData => this == BackupContents.sensitive;
}

/// The [BackupContents] of the stored name ([Settings.backupContents]), or
/// [BackupContents.settings] for a value this build does not know (or none
/// saved yet) — Obtainium's dropdown starts at "apps and settings without
/// secrets" the same way.
BackupContents storedBackupContents(String? name) =>
    BackupContents.values.where((contents) => contents.name == name).firstOrNull ?? BackupContents.settings;

/// The [BackupContents] a file states about itself: its `settingsIncluded`
/// and `sensitiveDataIncluded` keys (a 3.x file has neither and carried
/// settings without accounts).
BackupContents contentsOf(Map<String, Object?> json) {
  final sensitive = json['sensitiveDataIncluded'] == true;
  if (sensitive) return BackupContents.sensitive;
  return json['settingsIncluded'] == false ? BackupContents.data : BackupContents.settings;
}

/// The backup section the pages add for the search words (new in v4, see
/// docs/J-设置和数据/J03-备份恢复/J03.1-备份与WebDAV/record.md): `{"search": {"history": [...]}}`. 3.x and
/// `BackupService` ignore sections they do not know.
const String searchSection = 'search';

/// The backup section of the multi-view's last arrangement (new in v4,
/// F.5a): `{"multiview": {"session": {...}}}`, written when there is one.
const String multiviewSection = 'multiview';

/// How a restore treats the data the device has (J03.1, as Obtainium's
/// import merges and its restore replaces):
///
/// * [merge] (the default) makes the lists a union: what is on the device
///   stays and the file's new entries join it (72 follows + a 61-room file
///   with 1 new room ends at 73), so nothing is deleted. The single values
///   the file carries (a setting, the multi-view arrangement, the sign-ins)
///   overwrite.
/// * [replace] clears the ticked parts first (settings back to their
///   defaults, the lists emptied), then writes the file's: what the file
///   does not hold stays empty, so the device ends up as the backup was.
enum RestoreMode {
  /// Union the lists, overwrite the single values.
  merge('backup_restore_mode_merge', 'backup_restore_mode_merge_desc'),

  /// Clear the ticked parts first, then write the file's.
  replace('backup_restore_mode_replace', 'backup_restore_mode_replace_desc');

  new(this.labelKey, this.descriptionKey);

  /// Translation key of the choice's name.
  final String labelKey;

  /// Translation key of the line under it.
  final String descriptionKey;
}

/// The data of a new backup: [BackupService]'s file (3.x layout, no
/// accounts, as 3.x) and, for a full backup, the search words, the IPTV
/// playlists ([iptvLibrarySection]) and the multi-view's last arrangement.
/// [iptv] is the IPTV library; null reads the app's tables in [store].
/// [contents] picks which of the three kinds of file is written.
Future<Map<String, Object?>> exportBackup(
  BackupService service,
  LiveStore store,
  BackupScope scope, {
  IptvLibrary? iptv,
  BackupContents contents = BackupContents.settings,
}) async {
  if (scope == BackupScope.follows) return await service.exportFollows();
  final data = {
    ...await service.exportAll(
      includeSensitiveData: contents.includesSensitiveData,
      includeSettings: contents.includesSettings,
    ),
  };
  data[searchSection] = {'history': await storedSearchWords(store)};
  data[iptvLibrarySection] = await exportIptvLibrary(iptv ?? StoreIptvLibrary(store));
  if (await readMultiviewSession(store.meta) case final session?) data[multiviewSection] = {'session': session};
  return data;
}

/// Recognizes a selection reduced to the app-owned data sections only.
bool hasAppBackupData(Map<String, Object?> data) {
  final library = data[iptvLibrarySection];
  return searchWordsIn(data) != null ||
      multiviewSessionIn(data) != null ||
      library is Map && (library['playlists'] is List || library['guides'] is List);
}

/// Applies [json] for [scope]; a full restore also writes search words, IPTV
/// playlists and the multi-view arrangement when present. Throws
/// [FormatException] for invalid backups, [RestoreStaleException] on stale
/// [expectedFingerprint], and [StateError] when another restore runs.
Future<void> restoreBackup(
  BackupService service,
  LiveStore store,
  Map<String, Object?> json,
  BackupScope scope, {
  IptvLibrary? iptv,
  Set<SyncPart>? parts,
  RestoreMode mode = RestoreMode.merge,
  String? expectedFingerprint,
}) async {
  if (mode == RestoreMode.merge) {
    await mergeBackup(service, store, json, scope, iptv: iptv, parts: parts, expectedFingerprint: expectedFingerprint);
    return;
  }
  final selected = restoreSelection(scope, parts);
  if (selected != null && selected.isEmpty) return;
  final (:data, :skippedLinks) = await resolveRestoreData(store, json, selected);
  Future<void> verify() => verifyRestoreFingerprint(store, expectedFingerprint, parts: selected);
  if (scope == BackupScope.follows) {
    await service.restoreFollows(data, before: verify);
    return;
  }
  final settings = selected == null || selected.contains(SyncPart.settings);
  // Parse everything the file carries before the first write: a malformed
  // section must not leave the ticked parts cleared.
  final words = settings ? searchWordsIn(data) : null;
  final library = settings ? iptvBackupIn(data) : null;
  final session = settings ? multiviewSessionIn(data) : null;
  // One protected operation: check, clear, write and the app's own parts
  // share the restore lock and the database transaction, so a rejected
  // file, an unsealable cookie or a failed write leaves the device as it
  // was.
  await service.restoreAll(
    data,
    recognizesAppData: (file) => skippedLinks || hasAppBackupData(file),
    preserveRoomTags: skippedLinks || selected != null && !selected.contains(SyncPart.tags),
    clear: () async {
      await verify();
      final clear = skippedLinks ? ((selected ?? SyncPart.values).toSet()..remove(SyncPart.tags)) : selected;
      await clearRestoredParts(store, parts: clear, json: data, iptv: iptv);
    },
    after: () async {
      if (replacesLiveAlertTargets(scope, selected) && !datesOnly(data)) {
        await pruneLiveAlertsForCurrentFollows(store);
      }
      if (!settings) return;
      if (words != null) await store.meta.set(SearchHistory.key, jsonEncode(words));
      if (library != null) await restoreIptvLibrary(iptv ?? StoreIptvLibrary(store), library);
      if (session != null) await writeMultiviewSession(store.meta, session);
    },
  );
}

/// Clears selected parts before replacement. Legacy files and partial sync
/// packets leave absent app sections alone. Remembered accounts survive sign-out.
Future<void> clearRestoredParts(
  LiveStore store, {
  Set<SyncPart>? parts,
  Map<String, Object?>? json,
  IptvLibrary? iptv,
}) async {
  bool on(SyncPart part) => parts == null || parts.contains(part);
  final file = json;
  if (on(SyncPart.settings)) {
    // IPTV/search data shares this section, but a data-only backup must
    // not reset preferences. Keep device-local keys on this device.
    if (file?['settingsIncluded'] != false) {
      await store.settings.resetAll(preserveLocal: true);
      await store.roomListPreferences.resetPreferences();
    }
    if (file == null || file.containsKey(searchSection) && searchWordsIn(file) == null) {
      await store.meta.set(SearchHistory.key, '[]');
    }
    // Full exports always carry both search and IPTV, even without a session.
    if (file == null || clearsAbsentMultiview(file) && multiviewSessionIn(file) == null) {
      await store.meta.set(multiviewSessionKey, null);
    }
  }
  // A date-only section or assignment-only file has no parent list to clear.
  final tags = file == null ? null : (file['backupVersion'] == null ? file['custom_tags_data'] : file['tags']);
  if (on(SyncPart.follows) && (file == null || !datesOnly(file))) await store.follows.replaceAll(const []);
  if (on(SyncPart.areas)) await store.followAreas.replaceAll(const []);
  if (on(SyncPart.history)) await store.history.replaceAll(const []);
  if (on(SyncPart.tags) && !(tags is Map && tags['tags'] == null && tags['roomTagsMap'] != null)) {
    await store.tags.replaceAll(const [], const {});
  }
  if (on(SyncPart.keywords)) await store.blockLists.replaceAll(BlockKind.keyword, const []);
  if (on(SyncPart.users)) await store.blockLists.replaceAll(BlockKind.user, const []);
  if (on(SyncPart.webdav)) await store.webdav.replaceAll(const []);
  if (on(SyncPart.accounts)) await store.secrets.clearCookies();
  if (on(SyncPart.localEvents)) await store.localEvents.clear();
  if (on(SyncPart.savedQueue) && (file == null || file.containsKey(SavedRoomQueueStore.backupSection))) {
    await store.savedRoomQueue.replaceAll(const []);
  }
  if (on(SyncPart.roomSchedules) && (file == null || file.containsKey(RoomScheduleStore.backupSection))) {
    await store.roomSchedules.replaceAll(const []);
  }
  if (on(SyncPart.roomLiveOpen) && (file == null || file.containsKey(RoomLiveOpenStore.backupSection))) {
    await store.roomLiveOpen.restore(const []);
  }
  // Older backups have no annotation sections and must preserve them.
  if (on(SyncPart.roomNotes) && (file == null || file.containsKey(RoomToolsStore.notesSection))) {
    await store.roomTools.replaceNotes(const []);
  }
  if (on(SyncPart.roomAssociations) && (file == null || file.containsKey(RoomToolsStore.associationsSection))) {
    await store.roomTools.replaceAssociations(const []);
  }
  if (on(SyncPart.markedUsers) && (file == null || file.containsKey(RoomToolsStore.usersSection))) {
    await store.roomTools.replaceMarkedUsers(const []);
  }
  if (on(SyncPart.settings) && (file == null || file.containsKey(iptvLibrarySection) && iptvBackupIn(file) == null)) {
    final library = iptv ?? StoreIptvLibrary(store);
    for (final playlist in await library.playlists()) {
      if (!playlist.isHot) await library.deletePlaylist(playlist);
    }
  }
}

/// The multi-view arrangement of a backup, or null when the file has none.
Map<String, Object?>? multiviewSessionIn(Map<String, Object?> json) {
  final section = json[multiviewSection];
  return section is Map ? multiviewSessionOf(section['session'], strictOverlay: true) : null;
}

/// The rooms of an arrangement, by identity (empty cells left out).
List<String> _multiviewRooms(Map<String, Object?>? session) => [
  for (final room in session?['rooms'] as List? ?? const [])
    if (room is Map && room['platform'] is String && room['roomId'] is String)
      '${(room['platform'] as String).trim().toLowerCase()}:${(room['roomId'] as String).trim().toLowerCase()}',
];

/// The search words of a backup, cleaned like the search page keeps them
/// (trimmed, cut, case-insensitively unique, at most [SearchHistory.limit]),
/// or null when the file has none.
List<String>? searchWordsIn(Map<String, Object?> json) {
  final section = json[searchSection];
  if (section is! Map || section['history'] is! List) return null;
  return _cleanWords((section['history']! as List).whereType<String>());
}

List<String> _cleanWords(Iterable<String> words) {
  final seen = <String>{};
  final result = <String>[];
  for (final word in words) {
    var text = word.trim();
    if (text.isEmpty) continue;
    if (text.length > SearchHistory.maxLength) text = text.substring(0, SearchHistory.maxLength);
    if (!seen.add(text.toLowerCase())) continue;
    result.add(text);
    if (result.length == SearchHistory.limit) break;
  }
  return result;
}

/// The search words this device keeps, cleaned (what a backup writes and
/// what a 合并 restore joins).
Future<List<String>> storedSearchWords(LiveStore store) async {
  try {
    final decoded = jsonDecode(await store.meta.get(SearchHistory.key) ?? '[]');
    return decoded is List ? _cleanWords(decoded.whereType<String>()) : const [];
  } on FormatException {
    return const [];
  }
}

/// One part of the data a restore replaces.
enum RestorePartKind {
  /// Followed rooms.
  follows('backup_part_follows'),

  /// Followed areas.
  areas('backup_part_areas'),

  /// Watch history.
  history('backup_part_history'),

  /// Follow groups.
  tags('backup_part_tags'),

  /// Danmaku keyword blocks.
  keywords('backup_part_keywords'),

  /// Danmaku user blocks.
  users('backup_part_users'),

  /// WebDAV servers.
  webdav('backup_part_webdav'),

  /// Search words.
  search('backup_part_search'),

  /// IPTV playlists.
  iptv('backup_part_iptv'),

  /// The rooms of the multi-view's last arrangement.
  multiview('backup_part_multiview'),

  /// The local interaction's history (D08.1).
  localEvents('backup_part_local_events'),

  /// Independent room notes.
  roomNotes('backup_part_room_notes'),

  /// Room association memberships.
  roomAssociations('backup_part_room_associations'),

  /// Platform-scoped marked senders.
  markedUsers('backup_part_marked_users'),

  /// Ordered candidate rooms, without starting rotation.
  savedQueue('backup_part_saved_queue'),

  /// Explicit tasks restored paused for review.
  roomSchedules('backup_part_room_schedules'),

  /// Open-on-live targets restored paused and without runtime receipts.
  roomLiveOpen('backup_part_room_live_open');

  new(this.labelKey);

  /// Translation key of the name.
  final String labelKey;
}

/// How one part changes: counts now and after, entries added and removed.
final class RestorePart {
  /// Creates the change.
  const new({
    required this.kind,
    required this.current,
    required this.incoming,
    this.added = 0,
    this.removed = 0,
    this.updated = 0,
    this.union = true,
    this.updatesWhenMerged = 0,
  });

  /// Compares the [current] entries with the [incoming] ones by [key];
  /// [union] false for a part that is one value (the multi-view
  /// arrangement), which both modes overwrite.
  static RestorePart compare<T>(
    RestorePartKind kind,
    List<T> current,
    List<T> incoming,
    String? Function(T) key, {
    bool union = true,
    bool mergeUpdates = false,
    Object? Function(T)? content,
  }) {
    final now = {for (final item in current) ?key(item)};
    final next = {for (final item in incoming) ?key(item)};
    final previousContent = content == null
        ? const <String, Object?>{}
        : {for (final item in current) ?key(item): content(item)};
    var updated = 0;
    if (content != null) {
      for (final item in incoming) {
        final id = key(item);
        if (id != null && previousContent.containsKey(id) && previousContent[id] != content(item)) updated++;
      }
    }
    return RestorePart(
      kind: kind,
      current: current.length,
      incoming: incoming.length,
      added: next.difference(now).length,
      removed: now.difference(next).length,
      union: union,
      updated: updated,
      updatesWhenMerged: mergeUpdates ? updated : 0,
    );
  }

  /// The part.
  final RestorePartKind kind;

  /// Entries now.
  final int current;

  /// Entries after the restore.
  final int incoming;

  /// Entries the file adds.
  final int added;

  /// Entries the restore removes.
  final int removed;

  /// Existing identities whose user-authored content or links would change.
  final int updated;

  /// A merge can update relations among existing identities, not only add ids.
  final int updatesWhenMerged;

  /// Entries after a 合并 restore: the union, what is here plus what the
  /// file adds (a 覆盖 restore ends at [incoming] instead).
  int get merged => current + added;

  /// Whether the part is a list (a 合并 restore unions it) rather than one
  /// value (the multi-view arrangement, overwritten by both modes).
  final bool union;

  /// Whether the restore leaves the part as it is.
  bool get unchanged => added == 0 && removed == 0 && updated == 0 && current == incoming;

  /// Whether a [mode] restore leaves the part as it is: 合并 only adds, so
  /// a list with nothing new stays; a one-value part is compared like 覆盖.
  bool unchangedIn(RestoreMode mode) =>
      mode == RestoreMode.merge && union ? added == 0 && updatesWhenMerged == 0 : unchanged;
}

/// What a restore would change, shown before it runs (new in v4: 3.x only
/// asked "overwrite?").
final class RestorePreview {
  /// Creates the preview.
  const new({
    required this.scope,
    required this.version,
    required this.followsOnlyFile,
    required this.parts,
    required this.kept,
    this.contents = BackupContents.settings,
    this.settingsInFile = 0,
    this.settingsChanged = 0,
    this.accounts = 0,
    this.skipped = 0,
    this.fingerprint,
    this.liveAlertImpact = (removed: 0, pauses: false),
    this.preservesLiveAlertsOnMerge = false,
    this.liveAlertImpactKeepingTags,
  });

  /// What the restore applies (a follows-only file always restores follows).
  final BackupScope scope;

  /// `backupVersion` of the file; null for 3.x's flat format.
  final int? version;

  /// Whether the file is a follows-only backup.
  final bool followsOnlyFile;

  /// The parts the file has, in display order.
  final List<RestorePart> parts;

  /// The parts the file does not have (they stay as they are).
  final List<RestorePartKind> kept;

  /// What the file says it holds ([contentsOf]).
  final BackupContents contents;

  /// Settings in the file.
  final int settingsInFile;

  /// Settings whose value differs from the current one.
  final int settingsChanged;

  /// Account entries the file writes (cookies, Douyu passport, remembered
  /// sign-ins: [accountEntriesIn]).
  final int accounts;

  /// Entries that could not be read and are left out.
  final int skipped;

  /// Snapshot fingerprint captured during [previewRestore] to detect stale edits.
  final String? fingerprint;

  /// Per-room live-alert pruning impact when replacing follows.
  final ({int removed, bool pauses}) liveAlertImpact;

  /// Impact if the device retains its current tags.
  final ({int removed, bool pauses})? liveAlertImpactKeepingTags;

  /// Pruning shown by both confirmation steps for the current selection.
  ({int removed, bool pauses}) liveAlertImpactFor(Set<SyncPart>? selected) {
    if (!replacesLiveAlertTargets(scope, selected)) return (removed: 0, pauses: false);
    if (selected == null || selected.contains(SyncPart.tags)) return liveAlertImpact;
    return liveAlertImpactKeepingTags ?? liveAlertImpact;
  }

  /// Whether merging settings preserves/unions this device's live-alert scope.
  final bool preservesLiveAlertsOnMerge;

  /// Whether anything in the [selected] parts would change under [mode].
  bool changesIn(RestoreMode mode, {Set<SyncPart>? selected}) {
    bool on(SyncPart part) => selected == null || selected.contains(part);
    final settingsChange =
        on(SyncPart.settings) &&
        (settingsChanged > 0 || parts.any((p) => SyncPart.of(p.kind) == null && !p.unchangedIn(mode)));
    return settingsChange ||
        (on(SyncPart.accounts) && accounts > 0) ||
        parts.any((p) => SyncPart.of(p.kind) != null && on(SyncPart.of(p.kind)!) && !p.unchangedIn(mode));
  }
}

/// Works out what restoring [json] for [scope] would change in [store]
/// ([iptv] as in [exportBackup]).
///
/// Reads the file the way [BackupService] does ([LegacySnapshot.fromBackup])
/// and throws the same [FormatException] for a file that is not a backup. A
/// follows-only file asked to restore everything becomes a follows restore
/// (3.x refused it with a bare "restore failed").
Future<RestorePreview> previewRestore(
  LiveStore store,
  Map<String, Object?> json,
  BackupScope scope, {
  IptvLibrary? iptv,
}) async {
  BackupService.checkVersion(json);
  final (:data, :skippedLinks) = await resolveRestoreData(store, json, null);
  final snapshot = LegacySnapshot.fromBackup(data, recognizesAppData: (file) => skippedLinks || hasAppBackupData(file));
  final fingerprint = await computeRestoreFingerprint(store);
  final version = switch (json['backupVersion']) {
    final num value => value.toInt(),
    _ => null,
  };
  final followsOnly = snapshot.favoritesOnly;
  final effective = followsOnly ? BackupScope.follows : scope;
  final parts = <RestorePart>[];
  final kept = <RestorePartKind>[];

  if (snapshot.follows != null || effective == BackupScope.all && datesOnly(json)) {
    parts.add(await previewFollowRestore(store, json, snapshot.follows, effective));
  } else {
    kept.add(RestorePartKind.follows);
  }
  if (snapshot.followAreas case final areas?) {
    parts.add(RestorePart.compare(RestorePartKind.areas, await store.followAreas.all(), areas, (a) => a.identityKey));
  } else {
    kept.add(RestorePartKind.areas);
  }
  if (effective == BackupScope.follows) {
    if (parts.isEmpty) throw const FormatException('No favorite lists in backup');
    return RestorePreview(
      scope: effective,
      version: version,
      followsOnlyFile: followsOnly,
      parts: parts,
      kept: const [],
      contents: contentsOf(json),
      skipped: snapshot.skipped.length,
      fingerprint: fingerprint,
    );
  }

  String lower(String value) => value.toLowerCase();
  if (snapshot.history case final rooms?) {
    parts.add(RestorePart.compare(RestorePartKind.history, await store.history.all(), rooms, (r) => r.identityKey));
  } else {
    kept.add(RestorePartKind.history);
  }
  final localTags = await store.tags.all();
  if (snapshot.tags != null || snapshot.roomTags != null) {
    parts.add(previewTagRestore(localTags, await store.tags.assignments(), snapshot));
  } else {
    kept.add(RestorePartKind.tags);
  }
  if (snapshot.blockedKeywords case final values?) {
    final current = await store.blockLists.list(BlockKind.keyword);
    parts.add(RestorePart.compare(RestorePartKind.keywords, current, values, lower));
  } else {
    kept.add(RestorePartKind.keywords);
  }
  if (snapshot.blockedUsers case final values?) {
    final current = await store.blockLists.list(BlockKind.user);
    parts.add(RestorePart.compare(RestorePartKind.users, current, values, lower));
  } else {
    kept.add(RestorePartKind.users);
  }
  if (snapshot.webdav case final configs?) {
    final current = await store.webdav.all();
    parts.add(RestorePart.compare(RestorePartKind.webdav, current, configs, (c) => c.name));
  } else {
    kept.add(RestorePartKind.webdav);
  }
  if (searchWordsIn(json) case final words?) {
    parts.add(RestorePart.compare(RestorePartKind.search, await storedSearchWords(store), words, lower));
  } else {
    kept.add(RestorePartKind.search);
  }
  if (iptvBackupIn(json) case final library?) {
    final current = [
      for (final playlist in await (iptv ?? StoreIptvLibrary(store)).playlists())
        if (!playlist.isHot) playlist,
    ];
    final incoming = [for (final entry in library.playlists) entry.playlist];
    parts.add(RestorePart.compare(RestorePartKind.iptv, current, incoming, (playlist) => playlist.id));
  } else {
    kept.add(RestorePartKind.iptv);
  }
  if (LocalEventStore.inBackup(json) case final events?) {
    String key(LocalEvent event) =>
        '${event.kind.name}|${event.at.millisecondsSinceEpoch}|${event.text}|${event.giftId}';
    parts.add(RestorePart.compare(RestorePartKind.localEvents, await store.localEvents.all(), events, key));
  } else {
    kept.add(RestorePartKind.localEvents);
  }
  if (SavedRoomQueueStore.inBackup(json) case final queue?) {
    final current = await store.savedRoomQueue.all();
    parts.add(
      RestorePart.compare(
        RestorePartKind.savedQueue,
        current.indexed.toList(),
        queue.indexed.toList(),
        (v) => v.$2.identityKey,
        content: (v) => (v.$1, v.$2.nick),
      ),
    );
  } else {
    kept.add(RestorePartKind.savedQueue);
  }
  if (RoomScheduleStore.inBackup(json) case final schedules?) {
    parts.add(
      RestorePart.compare(
        RestorePartKind.roomSchedules,
        await store.roomSchedules.all(),
        schedules,
        (v) => v.id,
        content: (v) => (v.room.identityKey, v.room.nick, v.onceAt, v.dailyMinute, v.enabled),
      ),
    );
  } else {
    kept.add(RestorePartKind.roomSchedules);
  }
  if (RoomLiveOpenStore.inBackup(data) case final rules?) {
    parts.add(
      RestorePart.compare(
        RestorePartKind.roomLiveOpen,
        await store.roomLiveOpen.all(),
        rules,
        (r) => r.id,
        content: (r) => jsonEncode(r.toJson()),
      ),
    );
  } else {
    kept.add(RestorePartKind.roomLiveOpen);
  }
  if (RoomToolsStore.notesInBackup(json) case final notes?) {
    parts.add(
      RestorePart.compare(
        RestorePartKind.roomNotes,
        await store.roomTools.notes(),
        notes,
        (v) => v.key,
        content: (v) => v.text,
      ),
    );
  } else {
    kept.add(RestorePartKind.roomNotes);
  }
  if (RoomToolsStore.usersInBackup(json) case final users?) {
    parts.add(
      RestorePart.compare(
        RestorePartKind.markedUsers,
        await store.roomTools.markedUsers(),
        users,
        (v) => v.key,
        content: (v) => (v.name, v.style),
      ),
    );
  } else {
    kept.add(RestorePartKind.markedUsers);
  }
  if (RoomToolsStore.associationsInBackup(json) case final groups?) {
    final current = await store.roomTools.associations();
    Map<String, String> membershipOf(List<RoomAssociationGroup> groups) {
      final result = <String, String>{};
      for (final group in groups) {
        final signature = (group.rooms.map((v) => v.identityKey).toList()..sort()).join('\u0000');
        for (final room in group.rooms) {
          result[room.identityKey] = signature;
        }
      }
      return result;
    }

    final currentMembership = membershipOf(current);
    final nextMembership = membershipOf(groups);
    parts.add(
      RestorePart.compare(
        RestorePartKind.roomAssociations,
        [for (final entry in currentMembership.entries) (id: entry.key, members: entry.value)],
        [for (final entry in nextMembership.entries) (id: entry.key, members: entry.value)],
        (v) => v.id,
        mergeUpdates: true,
        content: (v) => v.members,
      ),
    );
  } else {
    kept.add(RestorePartKind.roomAssociations);
  }
  if (multiviewSessionIn(json) case final session?) {
    final current = _multiviewRooms(await readMultiviewSession(store.meta));
    parts.add(
      RestorePart.compare(RestorePartKind.multiview, current, _multiviewRooms(session), (room) => room, union: false),
    );
  } else if (clearsAbsentMultiview(json)) {
    final current = _multiviewRooms(await readMultiviewSession(store.meta));
    parts.add(RestorePart.compare(RestorePartKind.multiview, current, const <String>[], (room) => room));
  } else {
    kept.add(RestorePartKind.multiview);
  }

  final settings = await previewSettings(store, snapshot, json);
  final accounts = accountEntriesIn(snapshot);
  ({int removed, bool pauses}) impact(Iterable<StoreTag> tags) => datesOnly(json)
      ? (removed: 0, pauses: false)
      : previewLiveAlertImpact(store, snapshot, resetSettings: json['settingsIncluded'] != false, tags: tags);
  final incomingTags = snapshot.tags ?? (snapshot.roomTags == null && !skippedLinks ? const <StoreTag>[] : localTags);
  return RestorePreview(
    scope: effective,
    version: version,
    followsOnlyFile: false,
    parts: parts,
    kept: kept,
    contents: contentsOf(json),
    settingsInFile: settings.total,
    settingsChanged: settings.changed,
    accounts: accounts,
    skipped: snapshot.skipped.length,
    fingerprint: fingerprint,
    liveAlertImpact: impact(incomingTags),
    liveAlertImpactKeepingTags: impact(localTags),
    preservesLiveAlertsOnMerge: settings.preservesAlerts,
  );
}

/// The account entries [snapshot] writes: the cookies and Douyu passport
/// values, and the remembered sign-ins (docs/K-账号和登录/K01-账号和登录方式/K01.2-哔哩哔哩多账号) other
/// than the file's current ones, which the cookies count already.
int accountEntriesIn(LegacySnapshot snapshot) {
  final secrets = snapshot.secrets ?? const <String, String>{};
  var count = secrets.values.where((value) => value.isNotEmpty).length;
  for (final MapEntry(key: site, value: accounts) in (snapshot.savedAccounts ?? const {}).entries) {
    final current = secrets[SecretRefs.cookie(site)];
    count += accounts.where((account) => account.cookie != current).length;
  }
  return count;
}
