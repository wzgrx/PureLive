part of 'astra_adapters.dart';

final class TransferPlan {
  const TransferPlan._(
    this.signature,
    this.favorites,
    this.history,
    this.settings,
    this.untouched,
    this.notes,
    this.groups,
    this.tags,
    this.visits,
  );
  final String signature;
  final List<Room> favorites, history;
  final Json settings;
  final List<String> untouched;
  final List<(Room, String, int)> notes;
  final List<List<Room>> groups;
  final Map<String, List<String>> tags;
  final List<(String, int)> visits;
}

extension Transfer on RoomStore {
  // No cookies, secrets, request headers, arbitrary file names or authenticated URLs.
  static const _publicKeys = {
    'language',
    'preferredVideoCodec',
    'videoFitIndex',
    'page_size_options_raw',
    'showElapsed',
    'scrollHost',
    'useDark',
    'tvMode',
    'autoRecover',
    'hardware',
    'mirror',
    'detailedLines',
    'localOverlay',
    'savedAreas',
    'areaSource',
    'showChatGifts',
    'danmakuShowGifts',
    'chatGiftsAboveTier',
    'giftValueInYuan',
    'overlaySpeed',
    'overlaySize',
    'defaultSource',
    'wallFill',
    'wallVertical',
    'wallLabels',
    'mixAudio',
    'recordChat',
    'recordGifts',
    'remuxMP4',
  };
  static Json _preferences(Json settings) {
    final result = <String, Object?>{};
    final lang = settings['language'] ?? settings['languageName'];
    if (lang is String && lang.isNotEmpty) result['language'] = lang;
    final old = settings['preferH264']?.toString().toLowerCase();
    final codec = settings['preferredVideoCodec'];
    if (codec is String && codec.isNotEmpty) {
      result['preferredVideoCodec'] = codec;
    } else if (old == 'true' || old == 'false') {
      result['preferredVideoCodec'] = old == 'true' ? 'h264' : 'auto';
    }
    if (settings.containsKey('videoFitIndex')) {
      final value = int.tryParse(settings['videoFitIndex'].toString());
      result['videoFitIndex'] = value != null && value >= 0 && value < 6
          ? value
          : 0;
    }
    final page =
        settings['page_size_options_raw'] ?? settings['pageSizeOptions'];
    if (page != null) {
      final values = (page is List ? page : page.toString().split(','))
          .map((e) => int.tryParse(e.toString().trim()))
          .whereType<int>()
          .where((i) => i > 0)
          .toSet();
      if (values.isNotEmpty) result['page_size_options_raw'] = values.join(',');
    }
    for (final k in _publicKeys.difference({
      'language',
      'preferredVideoCodec',
      'videoFitIndex',
      'page_size_options_raw',
      'defaultSource',
      'overlaySize',
      'overlaySpeed',
    })) {
      if (settings[k] is bool) result[k] = settings[k];
    }
    final areaSource = settings['areaSource'];
    if (areaSource is String && RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(areaSource)) {
      result['areaSource'] = areaSource;
    }
    final areas = settings['savedAreas'];
    if (areas is List) {
      final entries = <Json>[];
      for (final row in areas.whereType<Json>().take(2048)) {
        final site = row['source'], code = row['code'], name = row['name'];
        if (site is String && RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(site) &&
            code is String && RegExp(r'^[\w,.-]{1,96}$').hasMatch(code) &&
            name is String && name.trim().isNotEmpty && name.length <= 150) {
          entries.add({'source':site,'code':code,'name':name});
        }
      }
      if (entries.isNotEmpty || areas.isEmpty) result['savedAreas'] = entries;
    }
    if (settings['defaultSource'] is String)
      result['defaultSource'] = settings['defaultSource'];
    for (final key in ['overlaySize', 'overlaySpeed'])
      if (settings[key] is num) result[key] = settings[key];
    return result;
  }

  TransferPlan previewBytes(Uint8List input) {
    if (input.length > 33554432) throw const FormatException('备份文件过大');
    return previewBackup(
      utf8.decode(WebTransport.unpack(input, limit: 33554432)),
    );
  }

  static Room _reference(Json data) {
    final r = Room.read(data);
    if (r.id.key.length > 512 ||
        r.id.value.contains('://') ||
        r.id.value.contains('?'))
      throw const FormatException('房间标识格式无效');
    // Playback URLs, local paths, headers and image URLs are not imported.
    return Room(
      r.id,
      name: r.name,
      title: r.title,
      group: r.group,
      status: r.status,
      userId: r.userId,
      started: r.started,
    );
  }

  static bool _portable(Room room) =>
      !{'direct', 'file', 'iptv'}.contains(room.id.source) &&
      !room.id.value.contains('://') &&
      !room.id.value.contains('?') &&
      room.id.key.length <= 512;
  static Json _ref(Room r) => {
    'platform': r.id.source,
    'roomId': r.id.value,
    'nick': r.name,
    'title': r.title,
    if (r.userId.isNotEmpty) 'userId': r.userId,
  };
  TransferPlan previewBackup(String raw) {
    final obj = jsonDecode(raw);
    if (obj is! Json) throw const FormatException('备份格式错误');
    final v = obj['backupVersion'];
    if (v != null && (v is! int || v > 4 || v < 1))
      throw const FormatException('备份版本不支持');
    List<Room> section(String name, String key) {
      final nested = obj[name];
      if (nested != null && nested is! Json)
        throw FormatException('备份分组错误 $name');
      final items = (nested as Json?)?[key] ?? obj[key];
      if (items == null) return [];
      if (items is! List || items.length > 100000)
        throw const FormatException('列表无效');
      final result = <RoomId, Room>{};
      for (final data in items) {
        if (data is! Json) throw const FormatException('房间数据无效');
        final room = _reference(data);
        if (!_portable(room)) continue;
        result.putIfAbsent(room.id, () => room);
      }
      return List.unmodifiable(result.values);
    }

    final only = obj['backupScope'] == 'favorites';
    final favorites = section('favorite', 'favoriteRooms');
    final history = only ? <Room>[] : section('history', 'historyRooms');
    final settings = only || obj['settingsIncluded'] == false
        ? <String, Object?>{}
        : _preferences({
            ...obj,
            for (final e in obj.values.whereType<Json>()) ...e,
          });
    final notes = <(Room, String, int)>[];
    final groups = <List<Room>>[];
    final labels = <String, List<String>>{};
    final journal = <(String, int)>[];
    if (!only) {
      List<Json> items(String key) {
        if (obj[key] == null) return [];
        final section = obj[key];
        if (section is! Json ||
            section['items'] is! List ||
            section['version'] != 1)
          throw FormatException('无效分组 ' + key);
        final rows = section['items'] as List;
        if (rows.length > 100000 || rows.any((v) => v is! Json))
          throw const FormatException('分组内容无效');
        return rows.cast<Json>();
      }

      for (final entry in items('roomNotes')) {
        final payload = entry['room'];
        final text = entry['text'], time = entry['at'];
        if (payload is! Json ||
            text is! String ||
            text.runes.length > 2048 ||
            time is! int)
          throw const FormatException('房间备注无效');
        final r = _reference(payload);
        if (_portable(r) && text.trim().isNotEmpty) notes.add((r, text, time));
      }
      final linked = <RoomId>{};
      for (final entry in items('roomAssociations')) {
        final raw = entry['rooms'];
        if (raw is! List || raw.length > 1500)
          throw const FormatException('关联分组无效');
        final pack = <Room>[];
        for (final v in raw) {
          if (v is! Json) throw const FormatException('关联房间格式无效');
          final r = _reference(v);
          if (!_portable(r)) continue;
          if (!linked.add(r.id)) throw const FormatException('房间重复关联');
          pack.add(r);
        }
        if (pack.length > 1) groups.add(pack);
      }
      final tags = obj['tags'];
      if (tags is Json) {
        final list = tags['tags'] ?? [];
        final map = tags['roomTagsMap'] ?? <String, Object?>{};
        if (list is! List || map is! Json)
          throw const FormatException('标签结构无效');
        final names = <String, String>{
          for (final v in list.whereType<Json>())
            if (v['name'] is String && v['id'] != null)
              v['id'].toString(): v['name'] as String,
        };
        for (final e in map.entries) {
          final values = e.value;
          if (values is! List || e.key.length > 512 || !e.key.contains(':'))
            throw const FormatException('标签映射无效');
          final tags = values
              .map((v) => names[v.toString()])
              .whereType<String>()
              .where((v) => v.isNotEmpty && v.length <= 80)
              .toSet();
          if (tags.isNotEmpty) labels[e.key] = tags.toList();
        }
      }
      for (final v in items('astraVisits')) {
        final key = v['key'], at = v['at'];
        if (key is! String ||
            key.length > 512 ||
            at is! int ||
            at <= 0 ||
            at > 8640000000000000)
          throw const FormatException('观看记录时间错误');
        journal.add((key, at));
      }
    }
    if (favorites.isEmpty &&
        history.isEmpty &&
        settings.isEmpty &&
        notes.isEmpty &&
        groups.isEmpty &&
        labels.isEmpty &&
        journal.isEmpty)
      throw const FormatException('没有可合并的房间或设置');
    return TransferPlan._(
      sha256.convert(utf8.encode(raw)).toString(),
      favorites,
      history,
      Map.unmodifiable(settings),
      const [],
      notes,
      groups,
      labels,
      journal,
    );
  }

  TransferPlan previewLegacy(File source) {
    final old = sqlite3.open(source.absolute.path, mode: OpenMode.readOnly);
    try {
      old.execute('PRAGMA query_only=ON; PRAGMA trusted_schema=OFF; BEGIN');
      if (old.userVersion < 1 || old.userVersion > 4)
        throw const FormatException('旧库版本不支持');
      if (old.select('PRAGMA quick_check').first.values.first != 'ok')
        throw const FormatException('旧库校验未通过');
      final tables = old
          .select(
            "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
          )
          .map((r) => r['name'] as String)
          .toSet();
      const consumed = {'follows', 'history', 'settings'};
      if (!tables.containsAll(consumed))
        throw const FormatException('缺少历史、关注或设置表');
      List<Object?> rows(String sql) =>
          old.select(sql).map((r) => jsonDecode(r['room'] as String)).toList();
      final handled = {...consumed};
      final extra = <String, Object?>{};
      if (tables.containsAll({'tags', 'room_tags'})) {
        extra['tags'] = {
          'tags': [
            for (final r in old.select(
              'SELECT id,name FROM tags ORDER BY position',
            ))
              {'id': r['id'], 'name': r['name']},
          ],
          'roomTagsMap': _index(
            old.select('SELECT room,tag_id FROM room_tags ORDER BY position'),
            'room',
            'tag_id',
          ),
        };
        handled.addAll(['tags', 'room_tags']);
      }
      if (tables.contains('room_notes')) {
        extra['roomNotes'] = {
          'version': 1,
          'items': [
            for (final r in old.select(
              'SELECT room,note,updated FROM room_notes',
            ))
              {
                'room': jsonDecode(r['room'] as String),
                'text': r['note'],
                'at': r['updated'],
              },
          ],
        };
        handled.add('room_notes');
      }
      if (tables.contains('room_associations')) {
        final links = _index(
          old.select(
            'SELECT group_id,room FROM room_associations ORDER BY position',
          ),
          'group_id',
          'room',
        );
        extra['roomAssociations'] = {
          'version': 1,
          'items': [
            for (final e in links.entries)
              {'id': e.key, 'rooms': e.value.map(jsonDecode).toList()},
          ],
        };
        handled.add('room_associations');
      }
      final plan = previewBackup(
        jsonEncode({
          ...extra,
          'favoriteRooms': rows(
            'SELECT room FROM follows ORDER BY position ASC',
          ),
          'historyRooms': rows('SELECT room FROM history ORDER BY seq DESC'),
          'settings': {
            for (final r in old.select(
              'SELECT key,value FROM settings ORDER BY key',
            ))
              if (_publicKeys.contains(r['key']) ||
                  ['languageName', 'preferH264'].contains(r['key']))
                r['key'] as String: jsonDecode(r['value'] as String),
          },
        }),
      );
      return TransferPlan._(
        plan.signature,
        plan.favorites,
        plan.history,
        plan.settings,
        tables.difference(handled).toList()..sort(),
        plan.notes,
        plan.groups,
        plan.tags,
        plan.visits,
      );
    } finally {
      old.close();
    }
  }

  static Map<String, List<String>> _index(
    ResultSet rows,
    String key,
    String value,
  ) {
    final index = <String, List<String>>{};
    for (final row in rows)
      (index[row[key] as String] ??= []).add(row[value] as String);
    return index;
  }

  bool merge(TransferPlan plan, {bool replaceFollows = false}) {
    bool applied = false;
    _write(() {
      if (!replaceFollows &&
          _db.select('SELECT 1 FROM imports WHERE hash=?', [
            plan.signature,
          ]).isNotEmpty)
        return;
      if (replaceFollows) {
        if (plan.favorites.isEmpty) throw const FormatException('备份中没有可替换的关注');
        _followKeys = null;
        _db.execute(
          "DELETE FROM library WHERE kind='follow' AND identity NOT LIKE 'direct:%' AND identity NOT LIKE 'iptv:%'",
        );
      }
      for (final room in plan.favorites.reversed) {
        _save('follow', room, keep: true);
      }
      for (final room in plan.history.reversed) {
        _save('history', room, keep: true);
      }
      for (final entry in plan.settings.entries) {
        _db.execute('INSERT OR IGNORE INTO preferences VALUES (?,?)', [
          entry.key,
          jsonEncode(entry.value),
        ]);
      }
      for (final (room, text, at) in plan.notes) {
        _db.execute('INSERT OR IGNORE INTO room_notes VALUES (?,?,?,?)', [
          room.id.key,
          jsonEncode(room.toJson()),
          text,
          at,
        ]);
      }
      for (final pack in plan.groups) {
        if (pack.any(
          (r) => _db.select('SELECT 1 FROM room_groups WHERE identity=?', [
            r.id.key,
          ]).isNotEmpty,
        ))
          continue;
        for (final member in pack.skip(1)) _connectRooms(pack.first, member);
      }
      for (final e in plan.tags.entries) {
        for (final tag in e.value)
          _db.execute('INSERT OR IGNORE INTO room_labels VALUES (?,?)', [
            e.key,
            tag,
          ]);
      }
      for (final (id, at) in plan.visits)
        _db.execute('INSERT OR IGNORE INTO watch_journal VALUES(?,?)', [
          id,
          at,
        ]);
      _db.execute('INSERT OR IGNORE INTO imports VALUES(?,?)', [
        plan.signature,
        DateTime.now().millisecondsSinceEpoch,
      ]);
      applied = true;
    });
    return applied;
  }

  String exportProfile() {
    final labels = _index(
      _db.select('SELECT identity,tag FROM room_labels ORDER BY tag'),
      'identity',
      'tag',
    );
    final groups = _index(
      _db.select('SELECT grp,room FROM room_groups ORDER BY rowid'),
      'grp',
      'room',
    );
    final all = {for (final list in labels.values) ...list};
    final ids = {
      for (final label in all)
        label: sha256.convert(utf8.encode(label)).toString().substring(0, 24),
    };
    Room read(String raw) => Room.read(jsonDecode(raw) as Json);
    final rooms = {
      for (final e in groups.entries)
        e.key: e.value.map(read).where(_portable).map(_ref).toList(),
    };
    bool keyAllowed(String key) =>
        RegExp(r'^[A-Za-z0-9_-]+:[A-Za-z0-9_.@:-]+$').hasMatch(key) &&
        !key.startsWith('direct:') &&
        !key.startsWith('iptv:');
    return jsonEncode({
      'backupVersion': 4,
      'sensitiveDataIncluded': false,
      'settingsIncluded': true,
      'favorite': {
        'favoriteRooms': favorites.where(_portable).map(_ref).toList(),
      },
      'history': {'historyRooms': history.where(_portable).map(_ref).toList()},
      'settings': {
        for (final k in _publicKeys)
          if (preference(k) != null) k: preference(k),
      },
      'tags': {
        'tags': [
          for (final e in ids.entries)
            {'id': e.value, 'name': e.key, 'description': ''},
        ],
        'roomTagsMap': {
          for (final row in labels.entries)
            if (keyAllowed(row.key))
              row.key: [for (final label in row.value) ids[label]],
        },
      },
      'roomNotes': {
        'version': 1,
        'items': [
          for (final row in _db.select('SELECT * FROM room_notes'))
            if (_portable(read(row['room'] as String)))
              {
                'room': _ref(read(row['room'] as String)),
                'text': row['note'],
                'at': row['updated'],
              },
        ],
      },
      'roomAssociations': {
        'version': 1,
        'items': [
          for (final e in rooms.entries)
            if (e.value.length > 1) {'id': e.key, 'rooms': e.value},
        ],
      },
      'astraVisits': {
        'version': 1,
        'items': [
          for (final row in _db.select('SELECT * FROM watch_journal'))
            if (keyAllowed(row['identity'] as String))
              {'key': row['identity'], 'at': row['at']},
        ],
      },
    });
  }

  String exportFavorites() {
    final allowed = favorites.where(_portable);
    return jsonEncode({
      'backupVersion': 4,
      'backupScope': 'favorites',
      'favorite': {
        'favoriteRooms': [
          for (final room in allowed)
            {
              'roomId': room.id.value,
              'platform': room.id.source,
              if (room.userId.isNotEmpty) 'userId': room.userId,
              'title': room.title,
              'nick': room.name,
            },
        ],
      },
    });
  }
}
