import 'package:live_store/live_store.dart';
import 'package:pure_live/shared/backup/backup_data.dart';

/// A part of the data device sync can send or take on its own
/// (docs/J-设置和数据/J05-设备同步/J05.1-同步前勾选内容): the parts of
/// [BackupService]'s file, which is what device sync carries.
enum SyncPart {
  /// Every setting (playback, danmaku, look, home, …).
  settings('remote_sync_part_settings'),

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

  /// WebDAV servers (only with "同步账号 Cookie").
  webdav('backup_part_webdav'),

  /// Platform sign-ins (only with "同步账号 Cookie").
  accounts('remote_sync_part_accounts'),

  /// Independent room notes.
  roomNotes('backup_part_room_notes'),

  /// Explicit room association groups.
  roomAssociations('backup_part_room_associations'),

  /// Platform-scoped marked senders.
  markedUsers('backup_part_marked_users'),

  /// Ordered candidate rooms.
  savedQueue('backup_part_saved_queue'),

  /// Room appointments restored paused.
  roomSchedules('backup_part_room_schedules'),

  /// Open-on-live rules restored paused.
  roomLiveOpen('backup_part_room_live_open'),

  /// The local interaction history remains optional and last in the selector.
  localEvents('backup_part_local_events');

  new(this.labelKey);

  /// Translation key of the name.
  final String labelKey;

  /// Whether its box starts unticked (D08.1 c4: the local history is this
  /// device's own unless asked for).
  bool get optIn => this == localEvents;

  /// The restore preview's [RestorePartKind] of this part; null for the
  /// parts that have no line of their own (settings are not a preview part,
  /// accounts are counted on the preview itself).
  RestorePartKind? get kind => switch (this) {
    settings || accounts => null,
    follows => RestorePartKind.follows,
    areas => RestorePartKind.areas,
    history => RestorePartKind.history,
    tags => RestorePartKind.tags,
    keywords => RestorePartKind.keywords,
    users => RestorePartKind.users,
    webdav => RestorePartKind.webdav,
    localEvents => RestorePartKind.localEvents,
    roomNotes => RestorePartKind.roomNotes,
    roomAssociations => RestorePartKind.roomAssociations,
    markedUsers => RestorePartKind.markedUsers,
    savedQueue => RestorePartKind.savedQueue,
    roomSchedules => RestorePartKind.roomSchedules,
    roomLiveOpen => RestorePartKind.roomLiveOpen,
  };

  /// The sync part of a restore preview's [kind]; null for the parts device
  /// sync does not carry (search words, IPTV playlists, multi-view).
  static SyncPart? of(RestorePartKind kind) => switch (kind) {
    RestorePartKind.follows => follows,
    RestorePartKind.areas => areas,
    RestorePartKind.history => history,
    RestorePartKind.tags => tags,
    RestorePartKind.keywords => keywords,
    RestorePartKind.users => users,
    RestorePartKind.webdav => webdav,
    RestorePartKind.localEvents => localEvents,
    RestorePartKind.roomNotes => roomNotes,
    RestorePartKind.roomAssociations => roomAssociations,
    RestorePartKind.markedUsers => markedUsers,
    RestorePartKind.savedQueue => savedQueue,
    RestorePartKind.roomSchedules => roomSchedules,
    RestorePartKind.roomLiveOpen => roomLiveOpen,
    RestorePartKind.search || RestorePartKind.iptv || RestorePartKind.multiview => null,
  };
}

/// Keys of a backup that describe the file rather than hold data; a pick
/// keeps them.
const Set<String> _fileKeys = {'backupVersion', 'sensitiveDataIncluded', 'backupScope', 'settingsIncluded'};

/// Sections that are one part each.
const Map<String, SyncPart> _wholeSections = {
  'tags': SyncPart.tags,
  'webdav': SyncPart.webdav,
  'cookie': SyncPart.accounts,
  LocalEventStore.backupSection: SyncPart.localEvents,
  RoomToolsStore.notesSection: SyncPart.roomNotes,
  RoomToolsStore.associationsSection: SyncPart.roomAssociations,
  RoomToolsStore.usersSection: SyncPart.markedUsers,
  SavedRoomQueueStore.backupSection: SyncPart.savedQueue,
  RoomScheduleStore.backupSection: SyncPart.roomSchedules,
  RoomLiveOpenStore.backupSection: SyncPart.roomLiveOpen,
};

/// Lists inside a section that are one part each; the rest of those
/// sections are settings (`hotAreasList`, `historyLimit`, …).
const Map<String, Map<String, SyncPart>> _listsIn = {
  'favorite': {
    'favoriteRooms': SyncPart.follows,
    'favoriteAreas': SyncPart.areas,
    'shieldList': SyncPart.keywords,
    'blockedDanmakuUsers': SyncPart.users,
  },
  'history': {'historyRooms': SyncPart.history},
};

SyncPart _partOf(String section, String key) => _wholeSections[section] ?? _listsIn[section]?[key] ?? SyncPart.settings;

/// Whether the parts of [data] can be picked apart: the sectioned backup
/// (`backupVersion` 2 and up), which 3.x and v4 both send; 3.x's old flat
/// file goes whole.
bool syncPartsSplittable(Map<String, Object?> data) => data['backupVersion'] != null;

/// The parts [data] (a sectioned backup) holds, in [SyncPart] order.
List<SyncPart> syncPartsIn(Map<String, Object?> data) {
  final found = <SyncPart>{};
  for (final MapEntry(key: section, :value) in data.entries) {
    if (_fileKeys.contains(section) || value is! Map) continue;
    if (section == RoomListPreferencesStore.backupSection) {
      if (value.containsKey('preferences')) found.add(SyncPart.settings);
      if (value.containsKey('followAddedAt')) found.add(SyncPart.follows);
      continue;
    }
    if (_wholeSections[section] case final part?) {
      found.add(part);
      continue;
    }
    for (final key in value.keys) {
      found.add(_partOf(section, '$key'));
    }
  }
  return [
    for (final part in SyncPart.values)
      if (found.contains(part)) part,
  ];
}

/// Whether [parts] leave out something [data] holds (null leaves out
/// nothing; neither does a flat file).
bool syncPartsLeaveOut(Map<String, Object?> data, Set<SyncPart>? parts) =>
    parts != null && syncPartsSplittable(data) && !syncPartsIn(data).every(parts.contains);

/// [data] when [parts] leave nothing out of it, [pickSyncParts] otherwise.
Map<String, Object?> onlySyncParts(Map<String, Object?> data, Set<SyncPart>? parts) =>
    syncPartsLeaveOut(data, parts) ? pickSyncParts(data, parts!) : data;

/// [data] (a sectioned backup) with only the [parts] chosen: the other
/// lists and sections are left out, so a v4 restore leaves them as they are
/// (`BackupService.restoreAll` replaces only what the file has). Sections
/// left empty go too. A flat file ([syncPartsSplittable] false) comes back
/// as it is.
Map<String, Object?> pickSyncParts(Map<String, Object?> data, Set<SyncPart> parts) {
  if (!syncPartsSplittable(data)) return data;
  final picked = <String, Object?>{};
  for (final MapEntry(key: section, :value) in data.entries) {
    if (_fileKeys.contains(section)) {
      picked[section] = value;
    } else if (value is! Map) {
      // Not a section (an unknown value): it travels with the settings.
      if (parts.contains(SyncPart.settings)) picked[section] = value;
    } else if (section == RoomListPreferencesStore.backupSection) {
      final kept = <String, Object?>{
        'version': value['version'],
        if (parts.contains(SyncPart.settings) && value.containsKey('preferences')) 'preferences': value['preferences'],
        if (parts.contains(SyncPart.follows) && value.containsKey('followAddedAt'))
          'followAddedAt': value['followAddedAt'],
      };
      if (kept.length > 1) picked[section] = kept;
    } else if (_wholeSections[section] case final part?) {
      if (parts.contains(part)) picked[section] = value;
    } else {
      final kept = {
        for (final MapEntry(:key, value: field) in value.entries)
          if (parts.contains(_partOf(section, '$key'))) '$key': field,
      };
      if (kept.isNotEmpty) picked[section] = kept;
    }
  }
  if (picked.containsKey('sensitiveDataIncluded')) {
    picked['sensitiveDataIncluded'] = picked.containsKey('cookie') || picked.containsKey('webdav');
  }
  return picked;
}

/// The sections of [data] that hold data (what the packet's `sections`
/// lists, upstream pure_live `9483ccf03`'s meaning).
List<String> syncSectionsOf(Map<String, Object?> data) => [
  for (final key in data.keys)
    if (!_fileKeys.contains(key)) key,
];

/// [data] with only the [sections] a packet lists (and the file keys); all
/// of it when the packet lists none (3.x and older v4 senders, a whole
/// send).
Map<String, Object?> withinSyncSections(Map<String, Object?> data, List<String>? sections) {
  if (sections == null || sections.isEmpty) return data;
  final wanted = sections.toSet();
  return {
    for (final MapEntry(:key, :value) in data.entries)
      if (_fileKeys.contains(key) || wanted.contains(key)) key: value,
  };
}

/// How many entries each part of [data] has (settings, rooms, words,
/// servers, sign-ins), read the way a restore reads them; parts the file
/// does not have are left out.
Map<SyncPart, int> syncPartCounts(Map<String, Object?> data) {
  final snapshot = LegacySnapshot.fromBackup(data);
  final settings =
      snapshot.settings.length +
      ((RoomListPreferencesStore.inBackup(data)?.containsKey('preferences') ?? false) ? 1 : 0);
  return {
    if (settings > 0) SyncPart.settings: settings,
    if (snapshot.follows case final rooms?) SyncPart.follows: rooms.length,
    if (snapshot.followAreas case final areas?) SyncPart.areas: areas.length,
    if (snapshot.history case final rooms?) SyncPart.history: rooms.length,
    if (snapshot.tags != null || snapshot.roomTags != null) SyncPart.tags: snapshot.tags?.length ?? 0,
    if (snapshot.blockedKeywords case final words?) SyncPart.keywords: words.length,
    if (snapshot.blockedUsers case final users?) SyncPart.users: users.length,
    if (snapshot.webdav case final servers?) SyncPart.webdav: servers.length,
    if (snapshot.secrets != null || snapshot.savedAccounts != null) SyncPart.accounts: accountEntriesIn(snapshot),
    if (LocalEventStore.inBackup(data) case final events?) SyncPart.localEvents: events.length,
    if (RoomToolsStore.notesInBackup(data) case final notes?) SyncPart.roomNotes: notes.length,
    if (RoomToolsStore.associationsInBackup(data) case final groups?)
      SyncPart.roomAssociations: groups.fold(0, (sum, group) => sum + group.rooms.length),
    if (RoomToolsStore.usersInBackup(data) case final users?) SyncPart.markedUsers: users.length,
    if (SavedRoomQueueStore.inBackup(data) case final queue?) SyncPart.savedQueue: queue.length,
    if (RoomScheduleStore.inBackup(data) case final schedules?) SyncPart.roomSchedules: schedules.length,
    if (RoomLiveOpenStore.inBackup(data) case final rules?) SyncPart.roomLiveOpen: rules.length,
  };
}

/// Local restore can also read legacy translation fields at the file root.
/// Flat 3.x files have no independently selectable sections.
List<SyncPart> restorePartsIn(Map<String, Object?> data) {
  if (!syncPartsSplittable(data)) return const [];
  final parts = syncPartsIn(data);
  if (!parts.contains(SyncPart.settings) && TranslationStore.inBackup(data) != null) {
    parts.insert(0, SyncPart.settings);
  }
  return parts;
}

/// Projects the file before parsing it for local restore. Always filter an
/// explicit selection, even if all *visible* boxes were checked. Root-level
/// translation fields, for example, can bypass a section-only inventory.
Map<String, Object?> selectedRestoreData(Map<String, Object?> data, Set<SyncPart>? parts) {
  if (parts == null) return data;
  final sectioned = syncPartsSplittable(data);
  final picked = sectioned ? pickSyncParts(data, parts) : _pickFlatRestore(data, parts);

  // Old room assignments can be keyed by room number alone. Resolve those
  // against the source identities before discarding unselected room lists.
  final key = sectioned ? 'tags' : 'custom_tags_data';
  final tags = picked[key];
  if (tags is Map && (!parts.contains(SyncPart.follows) || !parts.contains(SyncPart.history))) {
    final links = tags['roomTagsMap'];
    if (links is Map && links.keys.any((id) => !'$id'.contains(':'))) {
      final favorite = sectioned ? data['favorite'] : data;
      final history = sectioned ? data['history'] : data;
      final source = LegacySnapshot.fromBackup({
        if (favorite is Map) 'favoriteRooms': favorite['favoriteRooms'],
        if (history is Map) 'historyRooms': history['historyRooms'],
        'custom_tags_data': {'roomTagsMap': links},
      });
      picked[key] = {...tags.cast<String, Object?>(), 'roomTagsMap': source.roomTags};
    }
  }
  return picked;
}

// The UI takes flat files whole. Direct callers can still provide a subset,
// so never pass the full flat file through to BackupService.restoreAll.
Map<String, Object?> _pickFlatRestore(Map<String, Object?> data, Set<SyncPart> parts) {
  final accounts = {
    for (final setting in Settings.all)
      if (setting.section == 'cookie') setting.key,
  };
  final accountField = RegExp(r'^[a-z0-9]+(Cookie|Accounts)$');
  SyncPart owner(String key) {
    if (accounts.contains(key) || accountField.hasMatch(key)) {
      return SyncPart.accounts;
    }
    return switch (key) {
      'douyuLtp0' || 'douyuDid' => SyncPart.accounts,
      'webDavConfigs' || 'currentWebDavConfig' => SyncPart.webdav,
      'custom_tags_data' => SyncPart.tags,
      _ => _wholeSections[key] ?? _listsIn['favorite']?[key] ?? _listsIn['history']?[key] ?? SyncPart.settings,
    };
  }

  const metadata = RoomListPreferencesStore.backupSection;
  final selected = <String, Object?>{
    for (final MapEntry(:key, :value) in data.entries)
      if (key != metadata && (_fileKeys.contains(key) || parts.contains(owner(key)))) key: value,
  };
  if (data.containsKey(metadata)) {
    final section = pickSyncParts({'backupVersion': 3, metadata: data[metadata]}, parts);
    if (section.containsKey(metadata)) selected[metadata] = section[metadata];
  }
  return selected;
}

/// Freeze the caller's choice before the first await. A favorites-only
/// restore can never acquire permission to write any other category.
Set<SyncPart>? restoreSelection(BackupScope scope, Set<SyncPart>? parts) {
  if (scope == BackupScope.follows) {
    return {
      if (parts == null || parts.contains(SyncPart.follows)) SyncPart.follows,
      if (parts == null || parts.contains(SyncPart.areas)) SyncPart.areas,
    };
  }
  return parts == null ? null : Set<SyncPart>.unmodifiable(parts);
}

/// Alert pruning affects both categories. Neither alone grants permission.
bool replacesLiveAlertTargets(BackupScope scope, Set<SyncPart>? parts) =>
    scope == BackupScope.all && (parts == null || parts.containsAll({SyncPart.follows, SyncPart.settings}));
