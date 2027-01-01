import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_iptv/live_iptv.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/app/iptv_library.dart';
import 'package:pure_live/features/multiview/logic/multiview_session.dart';
import 'package:pure_live/features/search/search_history.dart';
import 'package:pure_live/shared/backup/backup_data.dart';
import 'package:pure_live/shared/backup/backup_iptv.dart';
import 'package:pure_live/shared/backup/restore_guards.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';

/// Unions the selected lists and imports single values, preserving local
/// live-alert choices. The selected parts and their metadata are filtered
/// before parsing, including for callers that bypass the preview.
Future<void> mergeBackup(
  BackupService service,
  LiveStore store,
  Map<String, Object?> json,
  BackupScope scope, {
  IptvLibrary? iptv,
  Set<SyncPart>? parts,
  String? expectedFingerprint,
}) async {
  final selected = restoreSelection(scope, parts);
  if (selected != null && selected.isEmpty) return;
  bool on(SyncPart part) => selected == null || selected.contains(part);

  final readTags = !on(SyncPart.tags) && (on(SyncPart.settings) || on(SyncPart.roomLiveOpen));
  final sourceTags = readTags ? sourceTagDefinitions(json) : null;
  await service.runExclusive(() async {
    BackupService.checkVersion(json);
    final (:data, :skippedLinks) = await resolveRestoreData(store, json, selected);
    final snapshot = LegacySnapshot.fromBackup(
      data,
      recognizesAppData: (file) => skippedLinks || hasAppBackupData(file),
    );
    final listMetadata = RoomListPreferencesStore.inBackup(data);
    final notes = on(SyncPart.roomNotes) ? RoomToolsStore.notesInBackup(data) : null;
    final associations = on(SyncPart.roomAssociations) ? RoomToolsStore.associationsInBackup(data) : null;
    final markedUsers = on(SyncPart.markedUsers) ? RoomToolsStore.usersInBackup(data) : null;
    final queue = on(SyncPart.savedQueue) ? SavedRoomQueueStore.inBackup(data) : null;
    final schedules = on(SyncPart.roomSchedules) ? RoomScheduleStore.inBackup(data) : null;
    final liveOpen = on(SyncPart.roomLiveOpen) ? RoomLiveOpenStore.inBackup(data) : null;
    final translation = on(SyncPart.settings) ? TranslationStore.inBackup(data) : null;
    final events = on(SyncPart.localEvents) ? LocalEventStore.inBackup(data) : null;
    final searchWords = on(SyncPart.settings) ? searchWordsIn(data) : null;
    final iptvBackup = on(SyncPart.settings) ? iptvBackupIn(data) : null;
    final multiview = on(SyncPart.settings) ? multiviewSessionIn(data) : null;

    await verifyRestoreFingerprint(store, expectedFingerprint, parts: selected);
    // Only incoming IDs are mapped, exactly once, including in swaps.
    var tagIdMap = const <String, String>{};
    if (readTags) {
      tagIdMap = await localTagIds(store, sourceTags);
    } else if (on(SyncPart.tags) && (snapshot.tags != null || snapshot.roomTags != null)) {
      tagIdMap = await store.tags.mergeAll(snapshot.tags, snapshot.roomTags ?? const {});
    }
    String? resolveTag(String id) => tagIdMap[id.trim()] ?? (on(SyncPart.tags) ? id.trim() : null);

    List<LiveRoom> mappedRooms(List<LiveRoom> rooms) => [
      for (final room in rooms)
        if (room.tagIds.isEmpty)
          room
        else
          room.copyWith(
            tagIds: on(SyncPart.tags) ? {for (final id in room.tagIds) tagIdMap[id.trim()] ?? id}.toList() : const [],
          ),
    ];

    if (snapshot.follows case final rooms? when on(SyncPart.follows)) await _unionFollows(store, mappedRooms(rooms));
    if (snapshot.followAreas case final areas? when on(SyncPart.areas)) await _unionAreas(store, areas);
    if (queue != null) await store.savedRoomQueue.mergeAll(queue);
    if (schedules != null) await store.roomSchedules.mergeAll(schedules);
    if (notes != null) await store.roomTools.mergeNotes(notes);
    if (associations != null) await store.roomTools.mergeAssociations(associations);
    if (markedUsers != null) await store.roomTools.mergeMarkedUsers(markedUsers);

    // Cookie metadata such as bilibiliUid travels with accounts.
    await _mergeSettings(store, {
      for (final entry in snapshot.settings.entries)
        if (on(entry.key.section == 'cookie' ? SyncPart.accounts : SyncPart.settings)) entry.key: entry.value,
    }, resolveTag: resolveTag);
    if (snapshot.history case final rooms? when on(SyncPart.history)) await _unionHistory(store, mappedRooms(rooms));
    if (listMetadata != null) {
      if (readTags && listMetadata['preferences'] != null) {
        final prefs = RoomListPreferencesSnapshot.fromJson(listMetadata['preferences'], strict: true);
        Map<String, Object?> filtered(RoomSwitchPreference level) => {
          ...level.toJson(),
          'tagIds': {for (final id in level.tagIds) ?resolveTag(id)}.toList(),
        };
        listMetadata['preferences'] = {
          ...prefs.toJson(),
          'specialTagId': tagIdMap[prefs.specialTagId?.trim()],
          'primary': filtered(prefs.primary),
          'secondary': filtered(prefs.secondary),
        };
      }
      await store.roomListPreferences.restore(listMetadata, merge: true, tagIdMap: readTags ? const {} : tagIdMap);
    }
    if (liveOpen != null) await _mergeLiveOpen(store, liveOpen, resolveTag);
    if (snapshot.blockedKeywords case final values? when on(SyncPart.keywords)) {
      await _unionWords(store, BlockKind.keyword, values);
    }
    if (snapshot.blockedUsers case final values? when on(SyncPart.users)) {
      await _unionWords(store, BlockKind.user, values);
    }
    if (snapshot.webdav case final configs? when on(SyncPart.webdav)) await _unionWebDav(store, configs);
    if (on(SyncPart.accounts)) {
      if (snapshot.secrets case final secrets?) await store.secrets.writeAll(secrets);
      for (final MapEntry(key: site, value: accounts) in (snapshot.savedAccounts ?? const {}).entries) {
        await store.accounts.merge(site, accounts);
      }
    }
    if (events != null) await _unionLocalEvents(store, events);
    if (searchWords != null) await _unionSearchWords(store, searchWords);
    if (iptvBackup != null) await _unionIptv(iptv ?? StoreIptvLibrary(store), iptvBackup);
    if (multiview != null) await writeMultiviewSession(store.meta, multiview);
    if (translation != null) await store.translation.restorePortableBackup(translation);
  });
}

Future<void> _mergeLiveOpen(
  LiveStore store,
  List<RoomLiveOpenRule> incoming,
  String? Function(String) resolveTag,
) async {
  final current = await store.roomLiveOpen.all();
  final ids = {for (final rule in current) rule.id};
  final tags = {for (final rule in current) ?rule.tagId?.trim()};
  final novel = <RoomLiveOpenRule>[];
  for (final rule in incoming) {
    if (!ids.add(rule.id)) continue;
    final source = rule.tagId?.trim();
    if (source == null) {
      novel.add(rule);
    } else {
      final tag = resolveTag(source);
      if (tag != null && tags.add(tag)) novel.add(RoomLiveOpenRule.tag(id: rule.id, tag: tag, enabled: false));
    }
  }
  if (novel.isNotEmpty) await store.roomLiveOpen.restore(novel, merge: true);
}

/// Applies incoming [settings] during a merge restore while preserving this
/// device's live-alert choice, unioning explicit alert room/tag scopes, and
/// remapping tag IDs through [resolveTag].
Future<void> _mergeSettings(
  LiveStore store,
  Map<Setting<Object>, Object> settings, {
  required String? Function(String) resolveTag,
}) async {
  if (settings.isEmpty) return;
  final merged = Map<Setting<Object>, Object>.of(settings);
  final localHasEnabled = store.settings.isSet(Settings.liveAlertEnabled);
  final localRooms = store.settings.get(Settings.liveAlertRoomKeys);
  final localTags = store.settings.get(Settings.liveAlertTagIds);
  final localHasExplicitTargets = localRooms.isNotEmpty || localTags.isNotEmpty;
  if (localHasEnabled || localHasExplicitTargets) merged.remove(Settings.liveAlertEnabled);
  if (localHasEnabled && !localHasExplicitTargets) {
    // Preserve the explicit local all-rooms scope, including when switched off.
    merged
      ..remove(Settings.liveAlertRoomKeys)
      ..remove(Settings.liveAlertTagIds);
  } else {
    final rawRooms = merged[Settings.liveAlertRoomKeys];
    final rawTags = merged[Settings.liveAlertTagIds];
    final hadRestrictedIncoming = (rawRooms is List && rawRooms.isNotEmpty) || (rawTags is List && rawTags.isNotEmpty);
    if (rawRooms case final List<String> rooms) {
      merged[Settings.liveAlertRoomKeys] = {...localRooms, ...rooms}.toList();
    }
    if (rawTags case final List<String> tags) {
      merged[Settings.liveAlertTagIds] = {...localTags, for (final id in tags) ?resolveTag(id)}.toList();
    }
    final nextRooms = (merged[Settings.liveAlertRoomKeys] as List<String>?) ?? localRooms;
    final nextTags = (merged[Settings.liveAlertTagIds] as List<String>?) ?? localTags;
    if (hadRestrictedIncoming && nextRooms.isEmpty && nextTags.isEmpty) {
      // Never widen an unresolved restricted alert scope into unrestricted all-rooms alerts.
      merged.remove(Settings.liveAlertEnabled);
    }
  }

  if (merged[Settings.roomLiveOpenPolicy] case final Map<String, Object?> policy) {
    if (policy['priorityTag'] case final String tag) {
      merged[Settings.roomLiveOpenPolicy] = {...policy, 'priorityTag': resolveTag(tag) ?? ''};
    }
  }

  if (merged.isNotEmpty) await store.settings.setAll(merged);
}

Future<void> _unionFollows(LiveStore store, List<LiveRoom> incoming) async {
  final current = await store.follows.all();
  final known = {for (final room in current) room.identityKey};
  final novel = [
    for (final room in incoming)
      if (!known.contains(room.identityKey)) room,
  ];
  if (novel.isNotEmpty) await store.follows.replaceAll([...current, ...novel]);
}

Future<void> _unionAreas(LiveStore store, List<LiveArea> incoming) async {
  final current = await store.followAreas.all();
  final known = {for (final area in current) ?area.identityKey};
  final novel = [
    for (final area in incoming)
      if (!known.contains(area.identityKey)) area,
  ];
  if (novel.isNotEmpty) await store.followAreas.replaceAll([...current, ...novel]);
}

/// The rooms the device watched stay where they are; the file's new ones
/// join at the end (the store trims to the history limit).
Future<void> _unionHistory(LiveStore store, List<LiveRoom> incoming) async {
  final current = await store.history.all();
  final known = {for (final room in current) room.identityKey};
  final novel = [
    for (final room in incoming)
      if (!known.contains(room.identityKey)) room,
  ];
  if (novel.isNotEmpty) await store.history.replaceAll([...current, ...novel]);
}

Future<void> _unionWords(LiveStore store, BlockKind kind, List<String> incoming) async {
  final current = await store.blockLists.list(kind);
  final known = {for (final word in current) word.toLowerCase()};
  final novel = [
    for (final word in incoming)
      if (known.add(word.toLowerCase())) word,
  ];
  if (novel.isNotEmpty) await store.blockLists.replaceAll(kind, [...current, ...novel]);
}

/// Servers join by name; the current one stays.
Future<void> _unionWebDav(LiveStore store, List<WebDavConfig> incoming) async {
  final current = await store.webdav.all();
  final known = {for (final config in current) config.name};
  final novel = [
    for (final config in incoming)
      if (!known.contains(config.name)) config,
  ];
  if (novel.isEmpty) return;
  await store.webdav.replaceAll([...current, ...novel], current: await store.webdav.current());
}

Future<void> _unionLocalEvents(LiveStore store, List<LocalEvent> incoming) async {
  String key(LocalEvent event) => '${event.kind.name}|${event.at.millisecondsSinceEpoch}|${event.text}|${event.giftId}';
  final current = await store.localEvents.all();
  final known = {for (final event in current) key(event)};
  final novel = [
    for (final event in incoming)
      if (known.add(key(event))) event,
  ];
  if (novel.isNotEmpty) await store.localEvents.replaceAll([...current, ...novel]);
}

Future<void> _unionSearchWords(LiveStore store, List<String> incoming) async {
  final current = await storedSearchWords(store);
  final known = {for (final word in current) word.toLowerCase()};
  final merged = [
    ...current,
    for (final word in incoming)
      if (known.add(word.toLowerCase())) word,
  ];
  if (merged.length == current.length) return;
  await store.meta.set(SearchHistory.key, jsonEncode(merged));
}

/// Playlists and guide sources join by id: nothing saved is deleted, the
/// file's new entries are added as they are.
Future<void> _unionIptv(IptvLibrary library, IptvBackup backup) async {
  final playlists = {for (final playlist in await library.playlists()) playlist.id};
  for (final (:playlist, :channels, :mappings) in backup.playlists) {
    if (playlists.contains(playlist.id)) continue;
    final kept = {for (final channel in channels) channel.id};
    await library.savePlaylist(
      playlist,
      channels,
      expected: null,
      mappings: (
        upserts: [
          for (final mapping in mappings)
            if (kept.contains(mapping.channelId)) mapping,
        ],
        deletes: const [],
      ),
    );
  }
  final guides = await library.guideSources();
  for (final guide in backup.guides) {
    final known = guides.any((saved) => saved.id == guide.id || saved.source.trim() == guide.source.trim());
    if (!known) await library.saveGuide(guide, const [], const [], expected: null);
  }
}

/// Compare link changes in the same ID space as each operation. A merge
/// adds memberships by folded tag name, while replace also takes removals,
/// ID changes and assignment order from the file.
RestorePart previewTagRestore(List<StoreTag> local, Map<String, List<String>> links, LegacySnapshot snapshot) {
  final incoming = snapshot.tags ?? local;
  String name(StoreTag tag) => tag.name.trim().toLowerCase();
  final current = {for (final tag in local) name(tag): tag};
  final next = {for (final tag in incoming) name(tag): tag};
  final currentNames = {for (final tag in local) tag.id: name(tag)};
  final nextNames = {for (final tag in incoming) tag.id: name(tag)};
  final incomingLinks = snapshot.roomTags ?? const <String, List<String>>{};
  final positions = {for (final (i, tag) in local.indexed) name(tag): i};
  final merged = <String>{};
  final replaced = <String>{
    for (final (i, tag) in incoming.indexed)
      if (positions[name(tag)] != i || current[name(tag)] != tag) name(tag),
  };
  for (final room in {...links.keys, ...incomingLinks.keys}) {
    final before = links[room] ?? const <String>[];
    final after = incomingLinks[room] ?? const <String>[];
    final beforeNames = {for (final id in before) ?currentNames[id]};
    for (final id in after) {
      final key = nextNames[id];
      if (key != null && current.containsKey(key) && !beforeNames.contains(key)) merged.add(key);
    }
    for (var i = 0; i < before.length || i < after.length; i++) {
      if (i < before.length && i < after.length && before[i] == after[i]) continue;
      if (i < before.length) {
        if (currentNames[before[i]] case final key?) replaced.add(key);
      }
      if (i < after.length) {
        if (nextNames[after[i]] case final key?) replaced.add(key);
      }
    }
  }
  return RestorePart(
    kind: RestorePartKind.tags,
    current: local.length,
    incoming: incoming.length,
    added: next.keys.where((key) => !current.containsKey(key)).length,
    removed: current.keys.where((key) => !next.containsKey(key)).length,
    updated: replaced.where((key) => current.containsKey(key) && next.containsKey(key)).length,
    updatesWhenMerged: merged.length,
  );
}

/// Merge preserves existing rooms and known follow dates. Replace also
/// imports changes to room metadata and can replace dates on their own.
Future<RestorePart> previewFollowRestore(
  LiveStore store,
  Map<String, Object?> data,
  List<LiveRoom>? incoming,
  BackupScope scope,
) async {
  final local = await store.follows.all();
  final previous = {for (final room in local) room.identityKey: room};
  final dates = await store.roomListPreferences.followedAt();
  final metadata = data[RoomListPreferencesStore.backupSection];
  final raw = metadata is Map ? metadata['followAddedAt'] : null;
  final rooms = incoming ?? local;
  var updated = 0;
  var merged = 0;
  for (final room in rooms) {
    final id = room.identityKey;
    final before = previous[id];
    if (before == null) continue;
    final at = raw is Map
        ? raw[id]
        : scope == BackupScope.follows
        ? dates[id]
        : null;
    if (dates[id] == null && at != null) merged++;
    if (dates[id] != at || incoming != null && jsonEncode(before.toJson()) != jsonEncode(room.toJson())) updated++;
  }
  final keys = {for (final room in rooms) room.identityKey};
  return RestorePart(
    kind: RestorePartKind.follows,
    current: local.length,
    incoming: rooms.length,
    added: keys.where((key) => !previous.containsKey(key)).length,
    removed: previous.keys.where((key) => !keys.contains(key)).length,
    updated: updated,
    updatesWhenMerged: merged,
  );
}
