import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_store/src/database.dart';
import 'package:live_store/src/rooms.dart';
import 'package:live_store/src/tags.dart';

/// Local projections shared by ordinary and TV list shells.
enum RoomListSurface {
  /// Followed rooms, including the TV shell.
  favorites,

  /// Local watch history, including the TV shell.
  history,

  /// Currently loaded popular rooms.
  popular,

  /// Currently loaded rooms in one category.
  category,

  /// Currently loaded ordinary video entries.
  video,

  /// Currently loaded search results; legacy preserves the source order.
  search,
}

/// Explicit presentation order; legacy never rewrites the stored list.
enum RoomListOrder {
  /// Keep existing projection and grouping.
  legacy,

  /// Existing closed local observation time, longest first.
  watchedTime,

  /// Platform identity.
  platform,

  /// Actual new follow timestamp, latest first.
  followedAt,

  /// Case-insensitive anchor name, ascending.
  nameAscending,

  /// Case-insensitive anchor name, descending.
  nameDescending,

  /// The current stable tag ordering.
  tags,

  /// The explicitly arranged follow-store order.
  manual,
}

/// Independent preference for one automatic-switch level, never a filter.
final class RoomSwitchPreference {
  /// Creates a preference; empty fields preserve the source's original order.
  const new({this.keywords = const [], this.tagIds = const [], this.specialFirst = false});

  /// Reads local data forgivingly, or refuses malformed backup data.
  factory fromJson(Object? value, {bool strict = false}) {
    if (value == null) return const RoomSwitchPreference();
    if (value is! Map) {
      if (strict) throw const FormatException('Invalid room preference');
      return const RoomSwitchPreference();
    }
    final special = value['specialFirst'];
    if (strict &&
        (value.containsKey('specialFirst') && special is! bool ||
            value.containsKey('keywords') && value['keywords'] is! List ||
            value.containsKey('tagIds') && value['tagIds'] is! List)) {
      throw const FormatException('Invalid switch preference fields');
    }
    return RoomSwitchPreference(
      keywords: _strings(value['keywords'], limit: 20, length: 100, strict: strict),
      tagIds: _strings(value['tagIds'], limit: 100, length: 256, strict: strict),
      specialFirst: special == true,
    );
  }

  /// Literal, case-insensitive alternatives over anchor name and room title.
  final List<String> keywords;

  /// Stable tag identities, never display names.
  final List<String> tagIds;

  /// Prefer the explicitly associated special-follow tag.
  final bool specialFirst;

  /// Whether ranking preserves the existing source strategy exactly.
  bool get isEmpty => keywords.isEmpty && tagIds.isEmpty && !specialFirst;

  /// Portable validated fields.
  Map<String, Object?> toJson() => {'keywords': keywords, 'tagIds': tagIds, 'specialFirst': specialFirst};

  /// Returns a copy with [tagIds] rewritten through [idMap], preserving order
  /// and deduplicating IDs that merge onto the same tag.
  RoomSwitchPreference remapTagIds(Map<String, String> idMap) {
    if (idMap.isEmpty || tagIds.isEmpty) return this;
    final remapped = <String>{for (final id in tagIds) idMap[id] ?? id};
    return RoomSwitchPreference(keywords: keywords, tagIds: List.unmodifiable(remapped), specialFirst: specialFirst);
  }

  /// Stable priority score. Non-matching candidates remain eligible.
  int score(LiveRoom room, {required Set<String> tags, String? specialTagId}) {
    final text = '${room.nick}\n${room.title}'.toLowerCase();
    return (specialFirst && specialTagId != null && tags.contains(specialTagId) ? 4 : 0) +
        (tagIds.any(tags.contains) ? 2 : 0) +
        (keywords.any((word) => text.contains(word.toLowerCase())) ? 1 : 0);
  }
}

List<String> _strings(Object? value, {required int limit, required int length, required bool strict}) {
  if (value == null) return const [];
  if (value is! List || value.length > limit) {
    if (strict) throw const FormatException('Invalid room preference list');
    return const [];
  }
  final result = <String>{};
  for (final item in value) {
    if (item is! String || item.trim().isEmpty || item.length > length) {
      if (strict) throw const FormatException('Invalid room preference item');
      continue;
    }
    result.add(item.trim());
  }
  return List.unmodifiable(result);
}

/// One revisioned draft; ordinary sort changes merge independently.
final class RoomListPreferencesSnapshot {
  /// Creates the default, side-effect-free projection configuration.
  const new({
    this.revision = 0,
    this.orders = const {},
    this.primary = const RoomSwitchPreference(),
    this.secondary = const RoomSwitchPreference(),
    this.specialTagId,
    this.hideEmptyFavoritePlatforms = false,
  });

  /// Validates known enums and field types before destructive restore.
  factory fromJson(Object? value, {bool strict = false}) {
    if (value is! Map) {
      if (strict) throw const FormatException('Invalid list preferences');
      return const RoomListPreferencesSnapshot();
    }
    final revision = value['revision'];
    final role = value['specialTagId'];
    final rawOrders = value['orders'];
    final hideEmpty = value['hideEmptyFavoritePlatforms'];
    if (strict &&
        (value.containsKey('revision') && (revision is! int || revision < 0) ||
            role != null && (role is! String || role.isEmpty || role.length > 256) ||
            value.containsKey('orders') && rawOrders is! Map ||
            value.containsKey('primary') && value['primary'] is! Map ||
            value.containsKey('secondary') && value['secondary'] is! Map)) {
      throw const FormatException('Invalid list preference fields');
    }
    if (strict && value.containsKey('hideEmptyFavoritePlatforms') && hideEmpty is! bool) {
      throw const FormatException('Invalid empty-platform preference');
    }
    final orders = <RoomListSurface, RoomListOrder>{};
    if (rawOrders is Map) {
      for (final entry in rawOrders.entries) {
        final surface = RoomListSurface.values.asNameMap()[entry.key];
        final order = RoomListOrder.values.asNameMap()[entry.value];
        if (surface == null || order == null) {
          if (strict) throw const FormatException('Unknown list order');
          continue;
        }
        orders[surface] = order;
      }
    }
    return RoomListPreferencesSnapshot(
      revision: revision is int && revision >= 0 ? revision : 0,
      orders: Map.unmodifiable(orders),
      primary: RoomSwitchPreference.fromJson(value['primary'], strict: strict),
      secondary: RoomSwitchPreference.fromJson(value['secondary'], strict: strict),
      specialTagId: role is String && role.isNotEmpty && role.length <= 256 ? role : null,
      hideEmptyFavoritePlatforms: hideEmpty == true,
    );
  }

  /// Compare-and-swap token for editing both switch levels.
  final int revision;

  /// Per-surface order shared with its TV shell.
  final Map<RoomListSurface, RoomListOrder> orders;

  /// Primary followed-room preference.
  final RoomSwitchPreference primary;

  /// Independent fallback preference.
  final RoomSwitchPreference secondary;

  /// Explicit role binding, including a deleted/unavailable tag identity.
  final String? specialTagId;

  /// Optional presentation-only hiding; default keeps every existing tab.
  final bool hideEmptyFavoritePlatforms;

  /// Default never changes existing grouping/order.
  RoomListOrder orderFor(RoomListSurface surface) => orders[surface] ?? RoomListOrder.legacy;

  /// Portable configuration, with a local revision token.
  Map<String, Object?> toJson() => {
    'revision': revision,
    'orders': {for (final entry in orders.entries) entry.key.name: entry.value.name},
    'primary': primary.toJson(),
    'secondary': secondary.toJson(),
    'specialTagId': specialTagId,
    'hideEmptyFavoritePlatforms': hideEmptyFavoritePlatforms,
  };

  /// Returns a copy with [specialTagId], [primary], and [secondary] tag IDs
  /// rewritten through [idMap].
  RoomListPreferencesSnapshot remapTagIds(Map<String, String> idMap) {
    if (idMap.isEmpty) return this;
    final special = specialTagId;
    return RoomListPreferencesSnapshot(
      revision: revision,
      orders: orders,
      primary: primary.remapTagIds(idMap),
      secondary: secondary.remapTagIds(idMap),
      specialTagId: special == null ? null : idMap[special.trim()] ?? special,
      hideEmptyFavoritePlatforms: hideEmptyFavoritePlatforms,
    );
  }
}

/// Preferences and added-at provenance use compatible metadata, not a schema bump.
final class RoomListPreferencesStore {
  /// Creates a side-effect-free store.
  new(this._db);

  final StoreDatabase _db;

  /// Portable optional section ignored by older clients.
  static const backupSection = 'roomListPreferences';

  static const _key = 'roomList.preferences.v1';
  static const Set<String> _tables = {StoreTables.meta};

  /// Reads only configuration; never creates a tag or enables a feature.
  Future<RoomListPreferencesSnapshot> read() async {
    final rows = await _db.rows('SELECT value FROM meta WHERE key=?', [_key]);
    if (rows.isEmpty) return const RoomListPreferencesSnapshot();
    try {
      return RoomListPreferencesSnapshot.fromJson(jsonDecode(rows.single.read<String>('value')));
    } on FormatException {
      return const RoomListPreferencesSnapshot();
    }
  }

  /// Cross-window configuration updates after actual metadata commits.
  Stream<RoomListPreferencesSnapshot> watch() => _db.watch(_tables, read);

  Future<void> _save(Map<String, Object?> json, int revision) =>
      _db.run('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [
        _key,
        jsonEncode({...json, 'revision': revision + 1}),
      ]);

  /// Changes one presentation order without replacing another window's fields.
  Future<void> setOrder(RoomListSurface surface, RoomListOrder order) => _db.write(_tables, () async {
    final current = await read();
    if (current.orderFor(surface) == order) return;
    await _save({
      ...current.toJson(),
      'orders': {
        for (final entry in current.orders.entries) entry.key.name: entry.value.name,
        surface.name: order.name,
      },
    }, current.revision);
  });

  /// Changes only the reversible zero-count platform display preference.
  Future<void> setHideEmptyFavoritePlatforms(bool value) => _db.write(_tables, () async {
    final current = await read();
    if (current.hideEmptyFavoritePlatforms == value) return;
    await _save({...current.toJson(), 'hideEmptyFavoritePlatforms': value}, current.revision);
  });

  /// Atomically saves two independently editable levels, refusing a stale draft.
  Future<void> saveSwitchPreferences({
    required int expectedRevision,
    required RoomSwitchPreference primary,
    required RoomSwitchPreference secondary,
  }) => _db.write(_tables, () async {
    final current = await read();
    if (current.revision != expectedRevision) throw StateError('Room preference draft changed');
    final checkedPrimary = RoomSwitchPreference.fromJson(primary.toJson(), strict: true);
    final checkedSecondary = RoomSwitchPreference.fromJson(secondary.toJson(), strict: true);
    final knownTags = {for (final tag in await TagStore(_db).all()) tag.id};
    if (![...checkedPrimary.tagIds, ...checkedSecondary.tagIds].every(knownTags.contains) ||
        (checkedPrimary.specialFirst || checkedSecondary.specialFirst) && !knownTags.contains(current.specialTagId)) {
      throw StateError('Preferred tag is unavailable');
    }
    await _save({
      ...current.toJson(),
      'primary': checkedPrimary.toJson(),
      'secondary': checkedSecondary.toJson(),
    }, current.revision);
  });

  /// Binds an existing tag by identity; null explicitly removes the role.
  Future<void> bindSpecialTag(String? id) => _db.write(_tables, () async {
    if (id != null && (await _db.rows('SELECT 1 FROM tags WHERE id=?', [id])).isEmpty) {
      throw StateError('Special-follow tag is unavailable');
    }
    final current = await read();
    if (current.specialTagId == id) return;
    await _save({...current.toJson(), 'specialTagId': id}, current.revision);
  });

  /// Explicit user action only: creates and binds a tag in one transaction.
  Future<StoreTag> createSpecialTag(String name) => _db.write({..._tables, StoreTables.tags}, () async {
    if (name.trim().runes.length > TagStore.maxNameLength) throw const FormatException('Special-follow name too long');
    final current = await read();
    final tag = await TagStore(_db).add(name);
    if (tag == null) throw StateError('Special-follow tag name is unavailable');
    await _save({...current.toJson(), 'specialTagId': tag.id}, current.revision);
    return tag;
  });

  /// Applies an explicit selection against fresh membership in one transaction.
  /// History-only rooms require the caller's separate follow-and-tag consent.
  /// A changed history snapshot or removed tag refuses all writes.
  Future<int> tagSelection(
    List<LiveRoom> selected,
    List<String> tagIds, {
    bool remove = false,
    bool history = false,
    bool followMissing = false,
  }) => _db.write({..._tables, StoreTables.follows, StoreTables.tags, StoreTables.roomTags}, () async {
    final known = {for (final tag in await TagStore(_db).all()) tag.id};
    if (tagIds.isEmpty || !tagIds.every(known.contains)) throw StateError('Selected tags changed');
    final follows = FollowStore(_db);
    final followed = {for (final room in await follows.all()) room.identityKey};
    final historical = <String, LiveRoom>{};
    if (history) {
      for (final row in await _db.rows('SELECT identity,room FROM history')) {
        historical[row.read<String>('identity')] = LiveRoom.fromJson(
          (jsonDecode(row.read<String>('room')) as Map).cast<String, Object?>(),
        );
      }
    }
    final actual = <LiveRoom>[];
    for (final room in uniqueRooms(selected)) {
      final current = history ? historical[room.identityKey] : room;
      if (current == null || history && current.lastWatchedAt != room.lastWatchedAt) {
        throw StateError('Selected history changed');
      }
      if (!followed.contains(room.identityKey)) {
        if (!history || !remove && !followMissing) throw StateError('Explicit follow confirmation required');
        if (!remove) await follows.add(current);
      }
      actual.add(current);
    }
    if (!remove) return await TagStore(_db).changeTagsFor(actual, tagIds);
    var changed = 0;
    for (final room in actual) {
      final before = await TagStore(_db).tagsOf(room);
      if (!before.any(tagIds.contains)) continue;
      for (final id in tagIds) {
        await _db.run('DELETE FROM room_tags WHERE room=? AND tag_id=?', [room.identityKey, id]);
      }
      changed++;
    }
    return changed;
  });

  /// Applies a fresh selected-slot order and its explicit mode atomically.
  Future<void> saveManualOrder(List<String> identities) => _db.write({..._tables, StoreTables.follows}, () async {
    await FollowStore(_db).reorderSubset(identities);
    await setOrder(RoomListSurface.favorites, RoomListOrder.manual);
  });

  /// Actual new follows only. Existing/imported records may remain unknown.
  Future<Map<String, int>> followedAt() async => {
    for (final row in await _db.rows('SELECT key,value FROM meta WHERE substr(key,1,?)=?', [
      FollowStore.addedAtPrefix.length,
      FollowStore.addedAtPrefix,
    ]))
      if (int.tryParse(row.read<String>('value')) case final int value when value > 0)
        row.read<String>('key').substring(FollowStore.addedAtPrefix.length): value,
  };

  /// Metadata backup; observation intervals themselves remain local-only.
  Future<Map<String, Object?>> exportBackup({bool includePreferences = true}) async => {
    'version': 1,
    if (includePreferences) 'preferences': (await read()).toJson(),
    'followAddedAt': await followedAt(),
  };

  /// Checks the optional entire section before restore writes anything.
  static Map<String, Object?>? inBackup(Map<String, Object?> json) {
    if (!json.containsKey(backupSection)) return null;
    final raw = json[backupSection];
    if (raw is! Map || raw['version'] != 1) throw const FormatException('Invalid list preference backup');
    if (raw.containsKey('preferences')) RoomListPreferencesSnapshot.fromJson(raw['preferences'], strict: true);
    if (raw.containsKey('followAddedAt')) {
      final times = raw['followAddedAt'];
      if (times is! Map || times.length > 100000) throw const FormatException('Invalid follow dates');
      for (final entry in times.entries) {
        if (entry.key is! String ||
            (entry.key as String).isEmpty ||
            (entry.key as String).length > 2048 ||
            entry.value is! int ||
            (entry.value as int) <= 0) {
          throw const FormatException('Invalid follow date');
        }
      }
    }
    return Map<String, Object?>.from(raw);
  }

  /// Resets only portable configuration, preserving follow-date provenance.
  Future<void> resetPreferences() => _db.write(_tables, () async {
    final current = await read();
    await _save(const RoomListPreferencesSnapshot().toJson(), current.revision);
  });

  /// Restores provenance only for current follows, never synthetic observations.
  /// When [tagIdMap] is supplied, incoming preference tag references
  /// (`specialTagId`, `primary.tagIds`, `secondary.tagIds`) are remapped first.
  Future<void> restore(
    Map<String, Object?> section, {
    bool merge = false,
    Map<String, String> tagIdMap = const {},
  }) => _db.write(_tables, () async {
    inBackup({backupSection: section});
    if (section.containsKey('preferences')) {
      final incoming = RoomListPreferencesSnapshot.fromJson(section['preferences'], strict: true).remapTagIds(tagIdMap);
      final current = await read();
      await _save(incoming.toJson(), current.revision);
    }
    if (!section.containsKey('followAddedAt')) return;
    final times = section['followAddedAt']! as Map;
    final preserved = merge ? await followedAt() : const <String, int>{};
    final followed = {for (final row in await _db.rows('SELECT identity FROM follows')) row.read<String>('identity')};
    if (!merge) {
      await _db.run('DELETE FROM meta WHERE substr(key,1,?)=?', [
        FollowStore.addedAtPrefix.length,
        FollowStore.addedAtPrefix,
      ]);
    }
    for (final entry in times.entries) {
      if (followed.contains(entry.key) && !preserved.containsKey(entry.key)) {
        await _db.run('INSERT OR REPLACE INTO meta(key,value) VALUES(?,?)', [
          '${FollowStore.addedAtPrefix}${entry.key}',
          '${entry.value}',
        ]);
      }
    }
  });
}

/// Stable local sorting after filtering and before pagination. Unknowns stay last.
List<LiveRoom> sortRoomList(
  Iterable<LiveRoom> rooms,
  RoomListOrder order, {
  Map<String, int> followedAt = const {},
  Map<String, Duration> watched = const {},
  List<StoreTag> tags = const [],
  Map<String, List<String>> assignments = const {},
}) {
  final input = rooms.toList();
  if (order == RoomListOrder.legacy || order == RoomListOrder.manual) return input;
  final rank = {for (var i = 0; i < tags.length; i++) tags[i].id: i};
  int? tagRank(LiveRoom room) {
    final values = (assignments[room.identityKey] ?? const []).map((id) => rank[id]).whereType<int>();
    return values.isEmpty ? null : values.reduce((a, b) => a < b ? a : b);
  }

  Object? value(LiveRoom room) => switch (order) {
    RoomListOrder.watchedTime => watched[room.identityKey]?.inMilliseconds,
    RoomListOrder.followedAt => followedAt[room.identityKey],
    RoomListOrder.platform => SiteIds.isSupported(room.platform) ? room.platform.toLowerCase() : null,
    RoomListOrder.nameAscending ||
    RoomListOrder.nameDescending => room.nick.trim().isEmpty ? null : room.nick.trim().toLowerCase(),
    RoomListOrder.tags => tagRank(room),
    RoomListOrder.legacy || RoomListOrder.manual => null,
  };
  final indexed = [for (var i = 0; i < input.length; i++) (room: input[i], index: i, value: value(input[i]))];
  final descending = {
    RoomListOrder.watchedTime,
    RoomListOrder.followedAt,
    RoomListOrder.nameDescending,
  }.contains(order);
  indexed.sort((a, b) {
    final left = a.value;
    final right = b.value;
    if (left == null || right == null) {
      return left == right
          ? a.index.compareTo(b.index)
          : left == null
          ? 1
          : -1;
    }
    final compared = left is int && right is int ? left.compareTo(right) : (left as String).compareTo(right as String);
    return compared == 0
        ? a.index.compareTo(b.index)
        : descending
        ? -compared
        : compared;
  });
  return [for (final item in indexed) item.room];
}

/// Ranks a finite source snapshot without changing membership or tie ordering.
List<LiveRoom> rankRoomCandidates(
  Iterable<LiveRoom> rooms,
  RoomSwitchPreference preference, {
  Map<String, List<String>> assignments = const {},
  Set<String> knownTags = const {},
  String? specialTagId,
}) {
  final input = rooms.toList();
  if (preference.isEmpty) return input;
  final ranked =
      [
        for (var i = 0; i < input.length; i++)
          (
            room: input[i],
            index: i,
            score: preference.score(
              input[i],
              tags: (assignments[input[i].identityKey] ?? const []).where(knownTags.contains).toSet(),
              specialTagId: specialTagId != null && knownTags.contains(specialTagId) ? specialTagId : null,
            ),
          ),
      ]..sort((a, b) {
        final score = b.score.compareTo(a.score);
        return score == 0 ? a.index.compareTo(b.index) : score;
      });
  return [for (final item in ranked) item.room];
}

/// Stable unknown-last projection for loaded native models such as VideoEntry.
/// It returns the original objects and never changes their source IDs/cursors.
List<T> stableNullableOrder<T, K>(
  Iterable<T> items, {
  required K? Function(T) value,
  required int Function(K, K) compare,
  bool descending = false,
}) {
  final indexed = [for (final (index, item) in items.indexed) (index: index, item: item, value: value(item))]
    ..sort((a, b) {
      final left = a.value;
      final right = b.value;
      if (left == null || right == null) {
        return left == right
            ? a.index.compareTo(b.index)
            : left == null
            ? 1
            : -1;
      }
      final order = compare(left, right);
      return order == 0
          ? a.index.compareTo(b.index)
          : descending
          ? -order
          : order;
    });
  return [for (final item in indexed) item.item];
}
