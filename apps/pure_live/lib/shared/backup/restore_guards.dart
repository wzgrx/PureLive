import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/app/iptv_library.dart';
import 'package:pure_live/features/multiview/logic/multiview_session.dart';
import 'package:pure_live/features/search/search_history.dart';
import 'package:pure_live/shared/backup/backup_data.dart';
import 'package:pure_live/shared/backup/backup_iptv.dart';
import 'package:pure_live/shared/backup/sync_parts.dart';

/// Thrown when selected local data changed between previewing
/// and committing a restore, preventing a stale preview from silently reviving
/// or clobbering concurrent edits.
final class RestoreStaleException implements Exception {
  /// Creates the exception.
  const new();

  @override
  String toString() => 'RestoreStaleException: local data changed since preview';
}

/// Settings that control this device's live-alert scope.
const Set<Setting<Object>> liveAlertSettingKeys = {
  Settings.liveAlertEnabled,
  Settings.liveAlertTagIds,
  Settings.liveAlertRoomKeys,
};

/// Whether this device already has an explicit live-alert choice or scope.
bool hasLocalLiveAlerts(LiveStore store) =>
    store.settings.isSet(Settings.liveAlertEnabled) ||
    store.settings.get(Settings.liveAlertTagIds).isNotEmpty ||
    store.settings.get(Settings.liveAlertRoomKeys).isNotEmpty;

/// Full exports carry both search and IPTV sections, even without a session.
bool clearsAbsentMultiview(Map<String, Object?> file) =>
    file.containsKey(multiviewSection) || file.containsKey(searchSection) && file.containsKey(iptvLibrarySection);

/// Reuse sync ownership, including the split between list preferences and
/// follow dates. Only the digests leave this function.
Future<String> computeRestoreFingerprint(LiveStore store) async {
  final state = await BackupService(store).exportAll(includeSensitiveData: true);
  final extras = [
    await store.meta.get(SearchHistory.key),
    await store.meta.get(multiviewSessionKey),
    if (await store.meta.get(StoreIptvLibrary.schemaKey) != null)
      await exportIptvLibrary(StoreIptvLibrary(store))
    else
      const {'playlists': <Object?>[], 'guides': <Object?>[]},
    for (final key in liveAlertSettingKeys) store.settings.isSet(key),
  ];
  String digest(SyncPart part) {
    final values = [
      pickSyncParts(state, {part}),
      if (part == SyncPart.settings) extras,
    ];
    return sha256.convert(utf8.encode(jsonEncode(values))).toString();
  }

  return jsonEncode({for (final part in SyncPart.values) part.name: digest(part)});
}

/// Reject edits to selected parts before any restore writes.
Future<void> verifyRestoreFingerprint(LiveStore store, String? expectedFingerprint, {Set<SyncPart>? parts}) async {
  if (expectedFingerprint == null) return;
  final current = await computeRestoreFingerprint(store);
  if (current == expectedFingerprint) return;
  try {
    final expected = jsonDecode(expectedFingerprint);
    if (expected is Map && (parts != null || expected.length == SyncPart.values.length)) {
      final hashes = jsonDecode(current) as Map<String, Object?>;
      if ((parts ?? SyncPart.values).every((part) => expected[part.name] == hashes[part.name])) return;
    }
  } on FormatException {
    // A plain fingerprint can only match by full equality above.
  }
  throw const RestoreStaleException();
}

/// Resolve against source lists even when unchecked. Only a unique local
/// identity can fill a missing source room.
Future<({Map<String, Object?> data, bool skippedLinks})> resolveRestoreData(
  LiveStore store,
  Map<String, Object?> json,
  Set<SyncPart>? parts,
) async {
  var data = selectedRestoreData(json, parts);
  // The portable rule parser validates IDs before merge can remap them.
  const rules = RoomLiveOpenStore.backupSection;
  if (data[rules] case {'items': final List<Object?> items}) {
    data = {
      ...data,
      rules: {
        ...(data[rules]! as Map),
        'items': [
          for (final item in items)
            if (item is Map<String, Object?> && item['tagId'] is String)
              {...item, 'tagId': (item['tagId']! as String).trim()}
            else
              item,
        ],
      },
    };
  }
  final sectioned = syncPartsSplittable(json);
  final key = sectioned ? 'tags' : 'custom_tags_data';
  final tags = data[key];
  final rawLinks = tags is Map ? tags['roomTagsMap'] : null;
  if (tags is! Map || rawLinks is! Map || rawLinks.isEmpty) return (data: data, skippedLinks: false);

  final hasBare = rawLinks.keys.any((key) => !'$key'.contains(':'));
  final favorite = sectioned ? json['favorite'] : json;
  final history = sectioned ? json['history'] : json;
  final source = LegacySnapshot.fromBackup({
    if (hasBare && favorite is Map) 'favoriteRooms': favorite['favoriteRooms'],
    if (hasBare && history is Map) 'historyRooms': history['historyRooms'],
    'custom_tags_data': {'roomTagsMap': rawLinks},
  });
  final links = source.roomTags!;
  final known = {
    for (final room in [...?source.follows, ...?source.history]) room.roomId.trim(),
  };
  final missing = {
    for (final id in rawLinks.keys)
      if (!'$id'.contains(':') && !known.contains('$id'.trim())) '$id'.trim(),
  };
  if (missing.isNotEmpty) {
    final matches = <String, Set<String>>{};
    for (final room in [...await store.follows.all(), ...await store.history.all()]) {
      final id = room.roomId.trim();
      if (missing.contains(id)) (matches[id] ??= {}).add(room.identityKey);
    }
    for (final entry in rawLinks.entries) {
      final rooms = matches['${entry.key}'.trim()];
      final ids = entry.value;
      if (rooms == null || rooms.length != 1 || ids is! List) continue;
      final room = rooms.single;
      links[room] = {
        ...?links[room],
        for (final id in ids)
          if ('$id'.trim().isNotEmpty) '$id'.trim(),
      }.toList();
    }
  }
  // An explicit empty map clears assignments. When a non-empty raw map
  // resolves zero room identities, skip destructive tag replacement.
  if (links.isEmpty) {
    return (data: Map.of(data)..remove(key), skippedLinks: true);
  }
  return (
    data: {
      ...data,
      key: {...tags, 'roomTagsMap': links},
    },
    skippedLinks: false,
  );
}

/// Read only tag definitions, without parsing other unselected sections.
List<StoreTag>? sourceTagDefinitions(Map<String, Object?> json) {
  final tags = json[syncPartsSplittable(json) ? 'tags' : 'custom_tags_data'];
  if (tags is! Map || tags['tags'] == null) return null;
  return LegacySnapshot.fromBackup({
    'custom_tags_data': {'tags': tags['tags']},
  }).tags;
}

/// Without source definitions only existing local IDs are meaningful.
Future<Map<String, String>> localTagIds(LiveStore store, List<StoreTag>? sourceTags) async {
  final local = await store.tags.all();
  if (sourceTags == null) return {for (final tag in local) tag.id: tag.id};
  final byName = {for (final tag in local) tag.name.trim().toLowerCase(): tag.id};
  return {
    for (final tag in sourceTags)
      if (tag.id.isNotEmpty) tag.id: ?byName[tag.name.trim().toLowerCase()],
  };
}

/// A date-only selection updates provenance without replacing membership.
bool datesOnly(Map<String, Object?> data) {
  final favorite = data['backupVersion'] == null ? data : data['favorite'];
  final metadata = data[RoomListPreferencesStore.backupSection];
  return metadata is Map &&
      metadata.containsKey('followAddedAt') &&
      !(favorite is Map && favorite['favoriteRooms'] != null);
}

/// Counts invalid room targets using the settings that will actually exist
/// after replace. A data-only file keeps the device's settings.
({int removed, bool pauses}) previewLiveAlertImpact(
  LiveStore store,
  LegacySnapshot snapshot, {
  required bool resetSettings,
  required Iterable<StoreTag> tags,
}) {
  T after<T extends Object>(Setting<T> key) {
    final value = snapshot.settings[key];
    return value == null ? (resetSettings ? key.defaultValue : store.settings.get(key)) : key.read(value);
  }

  final followed = snapshot.follows?.map((room) => room.identityKey).toSet() ?? const <String>{};
  final rooms = after(Settings.liveAlertRoomKeys);
  final kept = rooms.where(followed.contains).length;
  final removed = rooms.length - kept;
  final chosen = after(Settings.liveAlertTagIds);
  final knownTags = {for (final tag in tags) tag.id};
  final keptTags = chosen.where(knownTags.contains).length;
  final removedTags = chosen.length - keptTags;
  final hadExplicit = rooms.isNotEmpty || chosen.isNotEmpty;
  return (
    removed: removed,
    pauses:
        hadExplicit &&
        (removed > 0 || removedTags > 0) &&
        kept == 0 &&
        keptTags == 0 &&
        after(Settings.liveAlertEnabled),
  );
}

/// Removes invalid room and tag alerts after replacing follows and settings.
/// Losing the last explicit room or tag target pauses alerts instead of
/// silently expanding to every follow.
Future<({int removed, bool paused})> pruneLiveAlertsForCurrentFollows(LiveStore store) async {
  final current = store.settings.get(Settings.liveAlertRoomKeys);
  final chosen = store.settings.get(Settings.liveAlertTagIds);
  if (current.isEmpty && chosen.isEmpty) return (removed: 0, paused: false);
  final followed = {for (final room in await store.follows.all()) room.identityKey};
  final kept = current.where(followed.contains).toList();
  final removed = current.length - kept.length;
  final knownTags = {for (final tag in await store.tags.all()) tag.id};
  final keptTags = chosen.where(knownTags.contains).toList();
  final removedTags = chosen.length - keptTags.length;
  if (removed == 0 && removedTags == 0) return (removed: 0, paused: false);
  final pause = kept.isEmpty && keptTags.isEmpty && store.settings.get(Settings.liveAlertEnabled);
  await store.settings.setAll({
    if (removed > 0) Settings.liveAlertRoomKeys: kept,
    if (removedTags > 0) Settings.liveAlertTagIds: keptTags,
    if (pause) Settings.liveAlertEnabled: false,
  });
  return (removed: removed, paused: pause);
}

/// Counts the preferences shown under Settings. Cookie metadata belongs to
/// Accounts. List edit revisions are local and never represent a user edit.
Future<({int total, int changed, bool preservesAlerts})> previewSettings(
  LiveStore store,
  LegacySnapshot snapshot,
  Map<String, Object?> data,
) async {
  var total = 0;
  var changed = 0;
  var alertsDiffer = false;
  for (final MapEntry(key: setting, :value) in snapshot.settings.entries) {
    if (setting.section == 'cookie') continue;
    total++;
    final current = setting.encode(store.settings.get(setting));
    if (jsonEncode(current) != jsonEncode(setting.encode(value))) {
      changed++;
      if (liveAlertSettingKeys.contains(setting)) alertsDiffer = true;
    }
  }
  final metadata = RoomListPreferencesStore.inBackup(data);
  if (metadata?['preferences'] case final raw?) {
    total++;
    final current = (await store.roomListPreferences.read()).toJson()..remove('revision');
    final incoming = RoomListPreferencesSnapshot.fromJson(raw, strict: true).toJson()..remove('revision');
    if (jsonEncode(current) != jsonEncode(incoming)) changed++;
  }
  if (TranslationStore.inBackup(data) case final translation?) {
    total++;
    final current = (await store.translation.load()).toPortableJson();
    final incoming = TranslationPreferences.fromPortableJson(translation).toPortableJson();
    if (jsonEncode(current) != jsonEncode(incoming)) changed++;
  }
  return (total: total, changed: changed, preservesAlerts: alertsDiffer && hasLocalLiveAlerts(store));
}
