import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_store/src/database.dart';
import 'package:meta/meta.dart';

/// A user's note, independent of platform titles and follow membership.
@immutable
final class RoomNote {
  /// Creates a note over a durable room reference.
  const new({required this.room, required this.text, required this.updatedAt});

  /// Strict backup parsing, before any database changes.
  factory fromJson(Map<String, Object?> json) {
    final room = _readReference(json['room']);
    final text = json['text'];
    final at = json['at'];
    if (room == null ||
        text is! String ||
        text.trim().isEmpty ||
        text.runes.length > RoomToolsStore.maxNoteLength ||
        at is! int ||
        at <= 0 ||
        at >= 4102444800000) {
      throw const FormatException('Invalid room note');
    }
    return RoomNote(room: room, text: text, updatedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true));
  }

  /// Platform identity and short display text, never resolved media data.
  final LiveRoom room;

  /// The user's own text.
  final String text;

  /// Last local edit in UTC.
  final DateTime updatedAt;

  /// Stable room key.
  String get key => room.identityKey;

  /// Safe additive backup representation.
  Map<String, Object?> toJson() => {'room': _referenceJson(room), 'text': text, 'at': updatedAt.millisecondsSinceEpoch};
}

/// A symmetric group of identities the user associated explicitly.
@immutable
final class RoomAssociationGroup {
  /// Creates a group; the store validates membership and size atomically.
  const new({required this.id, required this.rooms});

  /// Strictly parses a complete group.
  factory fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final raw = json['rooms'];
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,96}$').hasMatch(id) ||
        raw is! List ||
        raw.length < 2 ||
        raw.length > RoomToolsStore.maxGroupSize) {
      throw const FormatException('Invalid room association group');
    }
    final rooms = <LiveRoom>[];
    final seen = <String>{};
    for (final value in raw) {
      final room = _readReference(value);
      if (room == null || !seen.add(room.identityKey)) throw const FormatException('Invalid association member');
      rooms.add(room);
    }
    return RoomAssociationGroup(id: id, rooms: List.unmodifiable(rooms));
  }

  /// Stable local group id.
  final String id;

  /// Member identities in user insertion order.
  final List<LiveRoom> rooms;

  /// Safe additive backup representation.
  Map<String, Object?> toJson() => {
    'id': id,
    'rooms': [for (final room in rooms) _referenceJson(room)],
  };
}

/// A semantic highlight palette, accompanied by a visible marker in the UI.
enum UserMarkStyle {
  /// The current theme accent.
  accent,

  /// A warm highlight.
  warm,

  /// A cool highlight.
  cool,

  /// A rose highlight.
  rose,
}

/// A marked chat sender scoped by platform and stable sender id, never nickname.
@immutable
final class MarkedChatUser {
  /// Creates a mark; [name] is display text only.
  const new({required this.platform, required this.userId, this.name = '', this.style = UserMarkStyle.accent});

  /// Strict parsing with a conservative style fallback for a future palette.
  factory fromJson(Map<String, Object?> json) {
    final platform = json['platform'];
    final id = json['userId'];
    final name = json['name'];
    if (platform is! String || id is! String || name is! String || name.runes.length > 120) {
      throw const FormatException('Invalid marked user');
    }
    final key = RoomToolsStore.markKey(platform, id);
    if (key == null) throw const FormatException('Invalid marked user identity');
    return MarkedChatUser(
      platform: platform.trim().toLowerCase(),
      userId: RoomToolsStore.canonicalUserId(platform, id),
      name: name,
      style: UserMarkStyle.values.asNameMap()[json['style']] ?? UserMarkStyle.accent,
    );
  }

  /// Platform id.
  final String platform;

  /// Stable sender id supplied by the platform.
  final String userId;

  /// Optional display name or user note.
  final String name;

  /// Semantic highlight style.
  final UserMarkStyle style;

  /// Stable scoped key.
  String get key => '$platform:$userId';

  /// Safe additive backup representation.
  Map<String, Object?> toJson() => {'platform': platform, 'userId': userId, 'name': name, 'style': style.name};
}

/// Local user annotations, in independent tables so platform refresh and
/// unfollow actions cannot overwrite them. Each mutation is transactional.
final class RoomToolsStore {
  /// Creates the store over the shared application database.
  new(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final StoreDatabase _db;
  final DateTime Function() _now;
  int _groupSequence = 0;

  /// Maximum Unicode code points in a note.
  static const maxNoteLength = 2048;

  /// Bound on an explicitly linked group.
  static const maxGroupSize = 32;

  /// Bound on each annotation collection, including association members.
  static const maxRecords = 10000;

  /// Additive backup section for independent notes.
  static const notesSection = 'roomNotes';

  /// Additive backup section for symmetric associations.
  static const associationsSection = 'roomAssociations';

  /// Additive backup section for marked senders.
  static const usersSection = 'markedChatUsers';

  /// A trimmed durable identity with bounded display text, or null.
  static LiveRoom? reference(LiveRoom room) {
    final platform = room.platform.trim().toLowerCase();
    final id = room.roomId.trim();
    if (!RegExp(r'^[a-z0-9_-]{1,40}$').hasMatch(platform) ||
        platform == 'unknown' ||
        !RegExp(r'^[A-Za-z0-9_.@:-]{1,128}$').hasMatch(id) ||
        {'0', 'null', 'undefined', 'none', 'nan'}.contains(id.toLowerCase())) {
      return null;
    }
    return LiveRoom(platform: platform, roomId: id, nick: _short(room.nick, 120), title: _short(room.title, 240));
  }

  /// Preserves case for opaque ids; SOOP and Twitch user names ignore it.
  static String canonicalUserId(String platform, String userId) =>
      {'soop', 'twitch'}.contains(platform.trim().toLowerCase()) ? userId.trim().toLowerCase() : userId.trim();

  /// A scoped mark key, null without a usable stable sender identity.
  static String? markKey(String platform, String userId) {
    final site = platform.trim().toLowerCase();
    final id = canonicalUserId(site, userId);
    if (!RegExp(r'^[a-z0-9_-]{1,40}$').hasMatch(site) ||
        site == 'unknown' ||
        {'0', 'null', 'undefined'}.contains(id.toLowerCase()) ||
        id.isEmpty ||
        id.runes.length > 128 ||
        RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(id)) {
      return null;
    }
    return '$site:$id';
  }

  /// Every note, most recently edited first.
  Future<List<RoomNote>> notes() async => [
    for (final row in await _db.rows('SELECT room, note, updated FROM room_notes ORDER BY updated DESC, identity'))
      RoomNote.fromJson({
        'room': jsonDecode(row.read<String>('room')),
        'text': row.read<String>('note'),
        'at': row.read<int>('updated'),
      }),
  ];

  /// The note of [room], regardless of whether it is followed.
  Future<RoomNote?> noteOf(LiveRoom room) async {
    final rows = await _db.rows('SELECT room, note, updated FROM room_notes WHERE identity = ?', [room.identityKey]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    return RoomNote.fromJson({
      'room': jsonDecode(row.read<String>('room')),
      'text': row.read<String>('note'),
      'at': row.read<int>('updated'),
    });
  }

  /// Tracks only independent note edits and external database updates.
  Stream<List<RoomNote>> watchNotes() => _db.watch({StoreTables.roomNotes}, notes);

  /// Tracks one note without a platform request.
  Stream<RoomNote?> watchNote(LiveRoom room) => _db.watch({StoreTables.roomNotes}, () => noteOf(room));

  /// Saves or clears a note. Refusal never truncates the user's text.
  Future<bool> setNote(LiveRoom room, String text) => _db.write({StoreTables.roomNotes}, () async {
    final ref = reference(room);
    final clean = text.trim();
    if (ref == null || clean.runes.length > maxNoteLength) return false;
    if (clean.isEmpty) {
      await _db.run('DELETE FROM room_notes WHERE identity = ?', [ref.identityKey]);
      return true;
    }
    final old = await noteOf(ref);
    if (old == null && (await _db.rows('SELECT COUNT(*) AS n FROM room_notes')).single.read<int>('n') >= maxRecords) {
      return false;
    }
    await _putNote(RoomNote(room: ref, text: clean, updatedAt: _now().toUtc()));
    return true;
  });

  Future<void> _putNote(RoomNote note) => _db.run(
    'INSERT INTO room_notes (identity, room, note, updated) VALUES (?, ?, ?, ?) ON CONFLICT(identity) DO UPDATE SET room = excluded.room, note = excluded.note, updated = excluded.updated',
    [note.key, jsonEncode(_referenceJson(note.room)), note.text, note.updatedAt.millisecondsSinceEpoch],
  );

  /// Every complete group, with members in insertion order.
  Future<List<RoomAssociationGroup>> associations() async {
    final groups = <String, List<LiveRoom>>{};
    for (final row in await _db.rows('SELECT group_id, room FROM room_associations ORDER BY group_id, position')) {
      final room = _readReference(jsonDecode(row.read<String>('room')));
      if (room != null) groups.putIfAbsent(row.read<String>('group_id'), () => []).add(room);
    }
    return [
      for (final entry in groups.entries)
        if (entry.value.length > 1) RoomAssociationGroup(id: entry.key, rooms: List.unmodifiable(entry.value)),
    ];
  }

  /// Tracks association edits without opening a live stream.
  Stream<List<RoomAssociationGroup>> watchAssociations() => _db.watch({StoreTables.roomAssociations}, associations);

  Future<String?> _groupOf(String identity) async {
    final rows = await _db.rows('SELECT group_id FROM room_associations WHERE identity = ?', [identity]);
    return rows.isEmpty ? null : rows.single.read<String>('group_id');
  }

  Future<List<LiveRoom>> _members(String group) async => [
    for (final row in await _db.rows('SELECT room FROM room_associations WHERE group_id = ? ORDER BY position', [
      group,
    ]))
      ?_readReference(jsonDecode(row.read<String>('room'))),
  ];

  /// Other identities in the same explicit association group.
  Future<List<LiveRoom>> relatedTo(LiveRoom room) async {
    final group = await _groupOf(room.identityKey);
    return group == null ? const [] : (await _members(group)).where((other) => !other.hasSameIdentity(room)).toList();
  }

  /// Tracks this room's related identities.
  Stream<List<LiveRoom>> watchRelated(LiveRoom room) =>
      _db.watch({StoreTables.roomAssociations}, () => relatedTo(room));

  Future<String> _newGroupId() async {
    while (true) {
      final id = 'g${_now().microsecondsSinceEpoch}_${_groupSequence++}';
      if ((await _db.rows('SELECT 1 FROM room_associations WHERE group_id = ? LIMIT 1', [id])).isEmpty) return id;
    }
  }

  /// Associates two rooms, merging their groups atomically if needed. False
  /// for an existing association or a union exceeding the bounded group size.
  Future<bool> associate(LiveRoom first, LiveRoom second, {Set<String>? expectedMembers}) =>
      _db.write({StoreTables.roomAssociations}, () async {
        final a = reference(first);
        final b = reference(second);
        if (a == null || b == null || a.hasSameIdentity(b)) return false;
        final left = await _groupOf(a.identityKey);
        final right = await _groupOf(b.identityKey);
        if (left != null && left == right) return false;
        final groupIds = {?left, ?right};
        final merged = <String, LiveRoom>{};
        for (final group in groupIds) {
          for (final room in await _members(group)) {
            merged[room.identityKey] = room;
          }
        }
        merged[a.identityKey] = a;
        merged[b.identityKey] = b;
        if (merged.length > maxGroupSize) return false;
        if (expectedMembers != null &&
            (expectedMembers.length != merged.length || !merged.keys.every(expectedMembers.contains))) {
          return false;
        }
        final count = (await _db.rows('SELECT COUNT(*) AS n FROM room_associations')).single.read<int>('n');
        final added = (left == null ? 1 : 0) + (right == null ? 1 : 0);
        if (count + added > maxRecords) return false;
        final id = left ?? right ?? await _newGroupId();
        for (final group in groupIds) {
          await _db.run('DELETE FROM room_associations WHERE group_id = ?', [group]);
        }
        await _putGroup(RoomAssociationGroup(id: id, rooms: merged.values.toList()));
        return true;
      });

  Future<void> _putGroup(RoomAssociationGroup group) async {
    for (final (position, room) in group.rooms.indexed) {
      await _db.run('INSERT INTO room_associations (identity, group_id, position, room) VALUES (?, ?, ?, ?)', [
        room.identityKey,
        group.id,
        position,
        jsonEncode(_referenceJson(room)),
      ]);
    }
  }

  /// Detaches [other] while keeping the remaining group and all notes/follows.
  Future<bool> dissociate(LiveRoom room, LiveRoom other) => _db.write({StoreTables.roomAssociations}, () async {
    final group = await _groupOf(room.identityKey);
    if (group == null || group != await _groupOf(other.identityKey) || room.hasSameIdentity(other)) return false;
    await _db.run('DELETE FROM room_associations WHERE identity = ?', [other.identityKey]);
    if ((await _members(group)).length < 2) await _db.run('DELETE FROM room_associations WHERE group_id = ?', [group]);
    return true;
  });

  /// Every marked sender, independent of user blocks and room refreshes.
  Future<List<MarkedChatUser>> markedUsers() async => [
    for (final row in await _db.rows(
      'SELECT platform, user_id, name, style FROM marked_chat_users ORDER BY platform, name, user_id',
    ))
      MarkedChatUser.fromJson({
        'platform': row.read<String>('platform'),
        'userId': row.read<String>('user_id'),
        'name': row.read<String>('name'),
        'style': row.read<String>('style'),
      }),
  ];

  /// Tracks marks once for a chat owner rather than querying per message.
  Stream<List<MarkedChatUser>> watchMarkedUsers() => _db.watch({StoreTables.markedChatUsers}, markedUsers);

  /// Creates or edits a stable scoped mark.
  Future<bool> setUserMark(MarkedChatUser user) => _db.write({StoreTables.markedChatUsers}, () async {
    if (markKey(user.platform, user.userId) == null || user.name.runes.length > 120) return false;
    final clean = MarkedChatUser.fromJson(user.toJson());
    final exists = (await _db.rows('SELECT 1 FROM marked_chat_users WHERE platform = ? AND user_id = ?', [
      clean.platform,
      clean.userId,
    ])).isNotEmpty;
    if (!exists &&
        (await _db.rows('SELECT COUNT(*) AS n FROM marked_chat_users')).single.read<int>('n') >= maxRecords) {
      return false;
    }
    await _putUser(clean);
    return true;
  });

  Future<void> _putUser(MarkedChatUser user) => _db.run(
    'INSERT INTO marked_chat_users (platform, user_id, name, style) VALUES (?, ?, ?, ?) ON CONFLICT(platform, user_id) DO UPDATE SET name = excluded.name, style = excluded.style',
    [user.platform, user.userId, user.name, user.style.name],
  );

  /// Removes only this scoped mark, preserving blocks and notes.
  Future<void> removeUserMark(String platform, String userId) => _db.write(
    {StoreTables.markedChatUsers},
    () => _db.run('DELETE FROM marked_chat_users WHERE platform = ? AND user_id = ?', [
      platform.trim().toLowerCase(),
      canonicalUserId(platform, userId),
    ]),
  );

  /// Replaces notes atomically after validating the whole collection.
  Future<void> replaceNotes(List<RoomNote> values) {
    final clean = _unique(values.map((v) => RoomNote.fromJson(v.toJson())), (v) => v.key);
    return _db.write({StoreTables.roomNotes}, () async {
      await _db.run('DELETE FROM room_notes');
      for (final note in clean) {
        await _putNote(note);
      }
    });
  }

  /// Merges new note identities, keeping an existing user's text on conflict.
  Future<void> mergeNotes(List<RoomNote> values) {
    final clean = _unique(values.map((v) => RoomNote.fromJson(v.toJson())), (v) => v.key);
    return _db.write({StoreTables.roomNotes}, () async {
      final keys = {for (final note in await notes()) note.key};
      final incoming = clean.where((v) => !keys.contains(v.key)).toList();
      if (keys.length + incoming.length > maxRecords) throw const FormatException('Too many room notes');
      for (final note in incoming) {
        await _putNote(note);
      }
    });
  }

  /// Replaces all groups atomically; a room can belong to only one group.
  Future<void> replaceAssociations(List<RoomAssociationGroup> values) {
    final clean = _checkedGroups(values);
    return _db.write({StoreTables.roomAssociations}, () async {
      await _db.run('DELETE FROM room_associations');
      for (final group in clean) {
        await _putGroup(group);
      }
    });
  }

  /// Merges explicit groups by their member identities, never by a coincident
  /// id from another device. A refused union rolls back the complete merge.
  Future<void> mergeAssociations(List<RoomAssociationGroup> values) {
    final clean = _checkedGroups(values);
    return _db.write({StoreTables.roomAssociations}, () async {
      for (final group in clean) {
        for (final room in group.rooms.skip(1)) {
          if ((await relatedTo(group.rooms.first)).any(room.hasSameIdentity)) continue;
          if (!await associate(group.rooms.first, room)) {
            throw const FormatException('Association merge exceeds limits');
          }
        }
      }
    });
  }

  /// Replaces marks without touching the block list.
  Future<void> replaceMarkedUsers(List<MarkedChatUser> values) {
    final clean = _unique(values.map((v) => MarkedChatUser.fromJson(v.toJson())), (v) => v.key);
    return _db.write({StoreTables.markedChatUsers}, () async {
      await _db.run('DELETE FROM marked_chat_users');
      for (final user in clean) {
        await _putUser(user);
      }
    });
  }

  /// Adds missing sender identities; local styles and notes win conflicts.
  Future<void> mergeMarkedUsers(List<MarkedChatUser> values) {
    final clean = _unique(values.map((v) => MarkedChatUser.fromJson(v.toJson())), (v) => v.key);
    return _db.write({StoreTables.markedChatUsers}, () async {
      final keys = {for (final user in await markedUsers()) user.key};
      final incoming = clean.where((v) => !keys.contains(v.key)).toList();
      if (keys.length + incoming.length > maxRecords) throw const FormatException('Too many marked users');
      for (final user in incoming) {
        await _putUser(user);
      }
    });
  }

  /// Notes present in an additive backup section; null means preserve local.
  static List<RoomNote>? notesInBackup(Map<String, Object?> json) {
    final rows = _backupRows(json, notesSection);
    return rows == null ? null : _unique(rows.map((v) => RoomNote.fromJson(_map(v))), (v) => v.key);
  }

  /// Associations present in an additive backup section.
  static List<RoomAssociationGroup>? associationsInBackup(Map<String, Object?> json) {
    final rows = _backupRows(json, associationsSection);
    return rows == null ? null : _checkedGroups(rows.map((v) => RoomAssociationGroup.fromJson(_map(v))).toList());
  }

  /// Marked users present in an additive backup section.
  static List<MarkedChatUser>? usersInBackup(Map<String, Object?> json) {
    final rows = _backupRows(json, usersSection);
    return rows == null ? null : _unique(rows.map((v) => MarkedChatUser.fromJson(_map(v))), (v) => v.key);
  }

  static List<T> _unique<T>(Iterable<T> values, String Function(T) keyOf) {
    final result = <T>[];
    final seen = <String>{};
    for (final value in values) {
      if (result.length >= maxRecords || !seen.add(keyOf(value))) {
        throw const FormatException('Invalid annotation collection');
      }
      result.add(value);
    }
    return result;
  }

  static List<RoomAssociationGroup> _checkedGroups(List<RoomAssociationGroup> values) {
    final groups = _unique(values.map((v) => RoomAssociationGroup.fromJson(v.toJson())), (v) => v.id);
    final members = <String>{};
    for (final group in groups) {
      for (final room in group.rooms) {
        if (!members.add(room.identityKey) || members.length > maxRecords) {
          throw const FormatException('Conflicting association groups');
        }
      }
    }
    return groups;
  }

  static List<Object?>? _backupRows(Map<String, Object?> json, String section) {
    if (!json.containsKey(section)) return null;
    final value = json[section];
    if (value is! Map ||
        value['version'] != 1 ||
        value['items'] is! List ||
        (value['items']! as List).length > maxRecords) {
      throw FormatException('Invalid backup section: $section');
    }
    return (value['items']! as List).cast<Object?>();
  }
}

Map<String, Object?> _map(Object? value) {
  if (value is! Map<String, Object?>) throw const FormatException('Invalid annotation object');
  return value;
}

LiveRoom? _readReference(Object? value) {
  if (value is! Map || value['platform'] is! String || value['roomId'] is! String) return null;
  if (value['nick'] != null && value['nick'] is! String || value['title'] != null && value['title'] is! String) {
    return null;
  }
  return RoomToolsStore.reference(
    LiveRoom(
      platform: value['platform']! as String,
      roomId: value['roomId']! as String,
      nick: value['nick'] as String? ?? '',
      title: value['title'] as String? ?? '',
    ),
  );
}

Map<String, Object?> _referenceJson(LiveRoom room) => {
  'platform': room.platform,
  'roomId': room.roomId,
  'nick': _short(room.nick, 120),
  'title': _short(room.title, 240),
};
String _short(String value, int maximum) => String.fromCharCodes(value.trim().runes.take(maximum));
