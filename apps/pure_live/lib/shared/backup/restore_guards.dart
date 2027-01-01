import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';

/// Thrown when local follows, tags, or annotations changed between previewing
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

/// Computes a deterministic fingerprint of local follows, tags, room-tag links,
/// notes, and live-alert configuration so a restore can verify that local data
/// has not changed since the preview was captured.
Future<String> computeRestoreFingerprint(LiveStore store) async {
  final state = [
    [for (final room in await store.follows.all()) room.toJson()],
    [
      for (final tag in await store.tags.all()) [tag.id, tag.name, tag.description],
    ],
    await store.tags.assignments(),
    [for (final note in await store.roomTools.notes()) note.toJson()],
    await store.roomListPreferences.exportBackup(),
    await store.roomLiveOpen.exportBackup(),
    store.settings.get(Settings.roomLiveOpenPolicy),
    store.settings.isSet(Settings.liveAlertEnabled),
    for (final setting in liveAlertSettingKeys) store.settings.get(setting),
  ];
  return sha256.convert(utf8.encode(jsonEncode(state))).toString();
}

/// Verifies that [store]'s current fingerprint matches [expectedFingerprint],
/// throwing [RestoreStaleException] if local data changed since preview.
Future<void> verifyRestoreFingerprint(LiveStore store, String? expectedFingerprint) async {
  if (expectedFingerprint != null && await computeRestoreFingerprint(store) != expectedFingerprint) {
    throw const RestoreStaleException();
  }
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
  final chosen = after(Settings.liveAlertTagIds).toSet();
  final hasTag = tags.any((tag) => chosen.contains(tag.id));
  return (removed: removed, pauses: removed > 0 && kept == 0 && !hasTag && after(Settings.liveAlertEnabled));
}

/// Removes invalid room alerts after replacing both follows and settings.
/// Like liveAlertRooms, count only tags that still exist. Losing the last
/// explicit target must never silently turn on alerts for every follow.
Future<({int removed, bool paused})> pruneLiveAlertsForCurrentFollows(LiveStore store) async {
  final current = store.settings.get(Settings.liveAlertRoomKeys);
  if (current.isEmpty) return (removed: 0, paused: false);
  final followed = {for (final room in await store.follows.all()) room.identityKey};
  final kept = current.where(followed.contains).toList();
  final removed = current.length - kept.length;
  if (removed == 0) return (removed: 0, paused: false);
  final chosen = store.settings.get(Settings.liveAlertTagIds).toSet();
  final pause =
      kept.isEmpty &&
      store.settings.get(Settings.liveAlertEnabled) &&
      !(await store.tags.all()).any((tag) => chosen.contains(tag.id));
  await store.settings.setAll({Settings.liveAlertRoomKeys: kept, if (pause) Settings.liveAlertEnabled: false});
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
