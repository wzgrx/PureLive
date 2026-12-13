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
    this.visits, [
    this.observations = const [],
    this.interactions = const [],
    this.television,
    this.previous,
    this.automation = const RoomAutomation(),
    this.recording=RecordingImport.none,
  ]);
  final String signature;
  final List<Room> favorites, history;
  final Json settings;
  final List<String> untouched;
  final List<(Room, String, int)> notes;
  final List<List<Room>> groups;
  final Map<String, List<String>> tags;
  final List<(String, int)> visits;
  final List<WatchObservation> observations;
  final List<InteractionRecord> interactions;
  final TvTransfer? television;
  final PreviousStore? previous;
  final RoomAutomation automation;
  final RecordingImport recording;

  bool get hasFollows => favorites.isNotEmpty ||
      (settings['savedAreas'] is List && (settings['savedAreas'] as List).isNotEmpty);

  bool get hasOtherData => history.isNotEmpty || notes.isNotEmpty || groups.isNotEmpty ||
      tags.isNotEmpty || visits.isNotEmpty || observations.isNotEmpty || interactions.isNotEmpty ||
      television != null || previous != null || !automation.empty || !recording.empty ||
      settings.keys.any((key)=>key!='savedAreas' && key!='_followDates');

  // A later full import of the very same file must still be possible.
  TransferPlan followsOnly() => TransferPlan._(
    sha256.convert(utf8.encode('follows/'+signature)).toString(), favorites, const [],
    {for (final key in const ['savedAreas','_followDates'])
      if (settings.containsKey(key)) key:settings[key]},
    untouched,const [],const [],const {},const [],
  );
}

extension Transfer on RoomStore {
  // No cookies, secrets, request headers, arbitrary file names or authenticated URLs.
  static const _publicKeys = {
    'clipLimitMB',
    'language',
    'preferredVideoCodec',
    'videoFitIndex',
    'page_size_options_raw',
    'showElapsed',
    'hideEmptyFavoritePlatforms',
    'scrollHost',
    'useDark',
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
    final result = PortablePreferences.accept(settings);
    for (final k in _publicKeys.difference({
      'clipLimitMB',
      'savedAreas',
      'areaSource',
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
    final saved = settings['savedAreas'];
    if (saved is List) result['savedAreas'] = _areas(saved);
    final size = settings['clipLimitMB'];
    if (size is int && size >= 0 && size <= 65536) result['clipLimitMB'] = size;
    return result;
  }

  static List<Json> _areas(List records) {
    final areas = <String,Json>{};
    for (final row in records.whereType<Json>().take(2048)) {
      final source = row['platform'] ?? row['source'];
      final site = source is String ? source.trim().toLowerCase() : '';
      final code = (row['areaId'] ?? row['code'] ?? '').toString().trim();
      final name = (row['areaName'] ?? row['name'] ?? '').toString().trim();
      final parent = (row['typeName'] ?? '').toString().trim();
      final type = (row['areaType'] ?? '').toString().trim();
      if (!RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(site) ||
          !RegExp(r'^[\w,.-]{1,96}$').hasMatch(code) ||
          name.isEmpty || name.length > 150 ||
          !RegExp(r'^[\w,.-]{0,96}$').hasMatch(type)) continue;
      final namespace = ['missevan','tiktok'].contains(site) ? type.toLowerCase() : '';
      final label = parent.isEmpty || parent.length + name.length > 147 ? name : parent + ' · ' + name;
      areas.putIfAbsent('$site:$namespace:$code', () => {
        'source':site,'code':code,'name':label,if(type.isNotEmpty) 'areaType':type,
      });
    }
    return areas.values.toList();
  }

  static List<String> _rules(List raw) {
    final ordered = <String,String>{};
    for (final item in raw.whereType<String>().take(10000)) {
      final text = item.trim();
      if (text.isEmpty || text.length > 500 || text.contains('\u0000')) continue;
      ordered.putIfAbsent(text.toLowerCase(),() => text);
    }
    return ordered.values.toList();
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
      areaId:r.areaId,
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
    if (r.group.isNotEmpty) 'area':r.group,
    if (r.areaId.isNotEmpty) 'areaId':r.areaId,
    if (r.userId.isNotEmpty) 'userId': r.userId,
  };
  TransferPlan previewBackup(String raw) => _preview(raw);

  TransferPlan _preview(String raw, {bool hasLocalEvents = false}) {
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
    final archive = only ? null : obj['localEvents'];
    final interactions = <InteractionRecord>[];
    if (archive is Json && archive['events'] is List) {
      interactions.addAll(_InteractionStore._read((archive['events'] as List).whereType<Json>()));
    }
    if (!only && interactions.isEmpty && archive == null) {
      final section = obj['localInteraction'];
      if (section is Json) {
        interactions.addAll(_oldLines(section['localInteraction.history'] ?? section['history']));
      }
    }
    final favorites = section('favorite', 'favoriteRooms');
    final history = only ? <Room>[] : section('history', 'historyRooms');
    final settings = only || obj['settingsIncluded'] == false
        ? <String, Object?>{}
        : _preferences({
            ...obj,
            for (final e in obj.values.whereType<Json>()) ...e,
          });
    final version=int.tryParse(obj['backupVersion']?.toString()??'');
    if ((version==null || version<4) && preference('themeColorMigration')!=1 &&
        settings['themeColorSwitch'] is String) {
      final color=(settings['themeColorSwitch'] as String).trim().toUpperCase()
          .replaceFirst(RegExp(r'^(?:#|0X)'), '');
      if (color=='2196F3' || color=='FF2196F3') {
        settings['themeColorSwitch']='FF2E6FE0';
        settings['themeColorMigration']=1;
      }
    }
    final lists=obj['roomListPreferences'];
    if (lists is Json && lists['version']==1) {
      final dates = lists['followAddedAt'];
      if (dates is Json && dates.length<=100000) {
        settings['_followDates'] = <String,Object?>{
          for (final room in favorites)
            if (dates[room.id.key] case final int at when at>0 && at<253402300800000)
              room.id.key:at,
        };
      }
    }
    if (!only && obj['settingsIncluded']!=false && lists is Json && lists['version']==1) {
      final prefs=lists['preferences'];
      if (prefs is Json) {
        final block = obj['tags'];
        final raw = block is Json ? block['tags'] : null;
        final names = <String,String>{
          if (raw is List)
            for (final label in raw.whereType<Json>())
              if (label['id']!=null && label['name'] is String) label['id'].toString():label['name'] as String,
        };
        final decoded = RoomOrdering.decode(prefs,names:names);
        final additions = lists['astraOrders'];
        if (additions is Json) {
          for (final name in RoomOrdering.lists) {
            final ext = RoomOrder.values.where((v)=>v.extra && v.name==additions[name]).firstOrNull;
            if (ext!=null) decoded.orders[name]=ext;
          }
        }
        settings[RoomOrdering.key]=decoded.encode();
        if (lists['astraVideoOrder'] case final String v when const {'source','recent','oldest',
            'longest','shortest','author','authorReverse'}.contains(v)) {
          settings['video.order']=v;
        }
      }
      if (prefs is Json && prefs['hideEmptyFavoritePlatforms'] is bool) {
        settings['hideEmptyFavoritePlatforms']=prefs['hideEmptyFavoritePlatforms'];
      }
    }
    final favorite = obj['favorite'] is Json ? obj['favorite'] as Json : obj;
    final areas = favorite['favoriteAreas'];
    if (areas is List) {
      final cleaned = _areas(areas);
      if (cleaned.isNotEmpty || areas.isEmpty) settings['savedAreas'] = cleaned;
    }
    if (!only) {
      for (final field in ['shieldList','blockedDanmakuUsers']) {
        final raw = favorite[field];
        if (raw is List) settings[field] = _rules(raw);
      }
    }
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

      if (obj['markedChatUsers'] != null) {
        final rows = items('markedChatUsers');
        settings['markedChatUsers'] = [for (final m in SenderMark.clean(rows)) m.data];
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
        final catalog=TagDirectory.read(list);
        if(catalog.isNotEmpty) settings[TagDirectory.key]=TagDirectory.encode(catalog);
        final names = <String, String>{
          for (final v in list.whereType<Json>())
            if (v['name'] is String && v['id'] != null)
              v['id'].toString(): (v['name'] as String).trim(),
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
    final automation = only ? const RoomAutomation() : RoomAutomation.parse(obj);
    if (favorites.isEmpty &&
        automation.empty &&
        history.isEmpty &&
        settings.isEmpty &&
        notes.isEmpty &&
        groups.isEmpty &&
        labels.isEmpty &&
        journal.isEmpty && interactions.isEmpty && !hasLocalEvents)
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
      const [],
      interactions,
      null,
      null,
      automation,
    );
  }

  static List<InteractionRecord> _oldLines(Object? raw) {
    if (raw is! List) return [];
    final rows = raw.whereType<String>().where((v) => v.trim().isNotEmpty && v.length <= 2048).take(2000);
    final now = DateTime.now();
    return [for (final pair in rows.indexed) InteractionRecord(
      'line-' + sha256.convert(utf8.encode(pair.$1.toString() + '/' + pair.$2)).toString(),
      now.subtract(Duration(milliseconds:pair.$1)),InteractionType.legacy,text:pair.$2,
    )];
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
      final extra = <String, Object?>{if (tables.contains('meta')) ...RoomAutomation.sections(old)};
      final localSettings=<String,Object?>{};
      if (tables.contains('meta')) {
        // Local database migration only. Never include room arrangements in
        // shared settings, exported files or device-to-device payloads.
        for(final row in old.select(
            'SELECT key,value FROM meta WHERE key IN (?,?) AND length(value)<=262144 ORDER BY key LIMIT 2',
            [WallMemory.session,WallMemory.television])) {
          final name=row['key'],raw=row['value'];
          if(name is! String || raw is! String) continue;
          try {
            localSettings.addAll(WallMemory.fromNeon(jsonDecode(raw),tv:name==WallMemory.television));
          } on FormatException {
            // A damaged optional wall must not abort favorites migration.
          }
        }
        for(final row in old.select(
            'SELECT key,value FROM meta WHERE key IN (?,?) AND length(value)<=65536 ORDER BY key LIMIT 2',
            [SearchMemory.recentKey,SearchMemory.scopeKey])) {
          final name=row['key'],raw=row['value'];
          if(name is! String || raw is! String) continue;
          try {
            final entries=SearchMemory.clean(jsonDecode(raw),scope:name==SearchMemory.scopeKey);
            if(entries.isNotEmpty) localSettings[name]=entries;
          } on FormatException {
            // A damaged search history does not invalidate the library.
          }
        }
        final saved = old.select('SELECT value FROM meta WHERE key=?',[RoomOrdering.key]);
        final dates = <String,Object?>{};
        const prefix = 'follow.addedAt.v1.';
        for (final pair in old.select('SELECT key,value FROM meta WHERE substr(key,1,?)=? LIMIT 100000',
            [prefix.length,prefix])) {
          final name = pair['key'];
          final time = int.tryParse(pair['value'].toString());
          if (name is String && time != null && time>0) dates[name.substring(prefix.length)]=time;
        }
        Object? rules;
        if (saved.isNotEmpty && saved.first['value'] is String) {
          try { rules = jsonDecode(saved.first['value'] as String); } on FormatException { rules=null; }
        }
        if (rules is Json || dates.isNotEmpty) {
          extra['roomListPreferences']={'version':1,if(rules is Json)'preferences':rules,'followAddedAt':dates};
        }
      }
      if (tables.contains('follow_areas')) {
        extra['favoriteAreas'] = [
          for (final area in old.select('SELECT area FROM follow_areas ORDER BY position,rowid'))
            jsonDecode(area['area'] as String),
        ];
        handled.add('follow_areas');
      }
      if (tables.contains('block_rules')) {
        final blocked = _index(old.select('SELECT kind,value FROM block_rules ORDER BY position,rowid'),'kind','value');
        if (blocked.containsKey('keyword')) extra['shieldList'] = blocked['keyword'];
        if (blocked.containsKey('user')) extra['blockedDanmakuUsers'] = blocked['user'];
        if (blocked.keys.every((v) => ['keyword','user'].contains(v))) handled.add('block_rules');
      }
      if (tables.containsAll({'tags', 'room_tags'})) {
        final description=old.select('PRAGMA table_info(tags)').any((r)=>r['name']=='description');
        extra['tags'] = {
          'tags': [
            for (final r in old.select(
              description?'SELECT id,name,description FROM tags ORDER BY position':
                  'SELECT id,name FROM tags ORDER BY position',
            ))
              {'id':r['id'],'name':r['name'],if(description) 'description':r['description']},
          ],
          'roomTagsMap': _index(
            old.select('SELECT room,tag_id FROM room_tags ORDER BY position'),
            'room',
            'tag_id',
          ),
        };
        handled.addAll(['tags', 'room_tags']);
      }
      if (tables.contains('marked_chat_users')) {
        extra['markedChatUsers'] = {
          'version':1,
          'items':[
            for (final m in old.select('SELECT platform,user_id,name,style FROM marked_chat_users ORDER BY platform,user_id'))
              {'platform':m['platform'],'userId':m['user_id'],'name':m['name'],'style':m['style']},
          ],
        };
        handled.add('marked_chat_users');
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
      final observationRows = <WatchObservation>[];
      if (tables.contains('local_events')) {
        final columns = old.select('PRAGMA table_info(local_events)').map((v) => v['name']).toSet();
        final style = columns.contains('style') ? 'style' : 'NULL AS style';
        final rows = old.select(
          'SELECT id,at,kind,platform,room_id AS roomId,room_name AS roomName,text,'
          'gift_id AS giftId,count,coins,' + style + ' FROM local_events ORDER BY at DESC,id DESC LIMIT 2000');
        extra['localEvents'] = {'events':[for (final r in rows) Map<String,Object?>.from(r)]};
        handled.add('local_events');
      } else {
        final prior = old.select("SELECT value FROM settings WHERE key='localInteraction.history'");
        if (prior.isNotEmpty) {
          final lines = _oldLines(jsonDecode(prior.first['value'] as String));
          extra['localEvents'] = {'events':[for (final line in lines) line.data]};
        }
      }
      if (tables.contains('watch_journal')) {
        final now = DateTime.now();
        final rows = old.select(
          'SELECT at,kind,room_key,platform,label,session,reason FROM watch_journal WHERE at >= ? AND at <= ? ORDER BY at DESC,id DESC LIMIT 10000',
          [now.subtract(const Duration(days:366)).millisecondsSinceEpoch,now.millisecondsSinceEpoch]);
        for (final row in rows) {
          if (!['started','stopped'].contains(row['kind'])) continue;
          final key = row['room_key'], platform = row['platform'], at = row['at'], session = row['session'];
          if (key is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(key) ||
              platform is! String || !RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(platform) ||
              at is! int || session is! String || session.isEmpty || session.length > 200) continue;
          observationRows.add(WatchObservation(at:DateTime.fromMillisecondsSinceEpoch(at),
            stopped:row['kind'] == 'stopped',platform:platform,
            roomHash:key,label:_HistoryStore._display(row['label'] as String),
            session:'old-' + sha256.convert(utf8.encode(session)).toString(),
            reason:row['reason'] as String));
        }
        handled.add('watch_journal');
      }
      final previous = PreviousStore.read(old,tables,handled);
      final recordings=RecordingImport.read(old,tables);
      final television = TvTransfer.read(old,tables,handled);
      final plan = _preview(
        jsonEncode({
          ...extra,
          'backupVersion':4,
          'favoriteRooms': rows(
            'SELECT room FROM follows ORDER BY position ASC',
          ),
          'historyRooms': rows('SELECT room FROM history ORDER BY seq DESC'),
          'settings': {
            for (final r in old.select(
              'SELECT key,value FROM settings ORDER BY key',
            ))
              if (_publicKeys.contains(r['key']) ||
                  PortablePreferences.supportedKeys.contains(r['key']))
                r['key'] as String: jsonDecode(r['value'] as String),
          },
        }),
        hasLocalEvents:localSettings.isNotEmpty || !recordings.empty || observationRows.isNotEmpty || television?.empty == false ||
            previous.endpoints.isNotEmpty || previous.unknown + previous.protectedCount > 0,
      );
      return TransferPlan._(
        plan.signature,
        plan.favorites,
        plan.history,
        {...plan.settings,...localSettings},
        tables.difference(handled).toList()..sort(),
        plan.notes,
        plan.groups,
        plan.tags,
        plan.visits,
        observationRows,
        plan.interactions,
        television,
        previous,
        plan.automation,
        recordings,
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

  bool merge(TransferPlan plan, {bool replaceFollows = false, bool withLocalEvents = false,bool withInteractions = false,bool withTv = false,bool withServers = false,Set<String> recordSources=const {}}) {
    bool applied = false;
    _write(() {
      if (withTv) applied = plan.television?._apply(this) ?? false;
      if(recordSources.isNotEmpty && !plan.recording.empty) {
        applied=plan.recording.merge(this,recordSources)||applied;
      }
      if (plan.previous != null) {
        applied = plan.previous!._apply(this,plan.signature,withServers) || applied;
      }
      if (withLocalEvents && plan.observations.isNotEmpty) {
        final before = _db.select('SELECT total_changes() AS n').first['n'];
        for (final event in plan.observations.reversed) {
          _insertObservation(event);
        }
        applied = applied || before != _db.select('SELECT total_changes() AS n').first['n'];
        _expireObservations();
      }
      if (withInteractions && plan.interactions.isNotEmpty) {
        final before = _db.select('SELECT total_changes() AS n').first['n'];
        _insertInteractions(plan.interactions.reversed);
        applied = applied || before != _db.select('SELECT total_changes() AS n').first['n'];
      }
      // Fill only absent local preferences. A cleared list is intentional.
      for(final key in [SearchMemory.recentKey,SearchMemory.scopeKey,
          WallMemory.session,WallMemory.television,'wallPlan','tvWallPlan','tvWallOverlay']) {
        if(!plan.settings.containsKey(key)) continue;
        final missing=_db.select('SELECT 1 FROM preferences WHERE name=?',[key]).isEmpty;
        if(missing) { setPreference(key,plan.settings[key]); applied=true; }
      }
      final incomingTags=TagDirectory.read(plan.settings[TagDirectory.key]);
      if(incomingTags.isNotEmpty) {
        final previous=TagDirectory.read(preference(TagDirectory.key));
        final firstLength=previous.length;
        for(final entry in incomingTags.entries) {
          previous.putIfAbsent(entry.key,()=>entry.value);
        }
        if(previous.length>10000) throw const FormatException('标签数量超过上限');
        if(firstLength!=previous.length) {
          setPreference(TagDirectory.key,TagDirectory.encode(previous));
          applied=true;
        }
      }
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
      plan.automation.merge(this);
      final dates = plan.settings['_followDates'];
      for (final room in plan.favorites.reversed) {
        final time = dates is Json ? dates[room.id.key] : null;
        _save('follow',room,keep:true,at:time is int ? time : null);
        if (time is int && !replaceFollows) {
          _db.execute("UPDATE library SET at=? WHERE kind='follow' AND identity=? AND at IS NULL",
              [time,room.id.key]);
        }
      }
      for (final room in plan.history.reversed) {
        _save('history', room, keep: true);
      }
      for (final entry in plan.settings.entries) {
        if (entry.key=='_followDates') continue;
        if ((entry.key=='selectedSourceId' || entry.key=='selectedSourceName') &&
            importedGuides.containsKey(preference('selectedSourceId'))) continue;
        if(const {'roomPlaybackPreferences','roomVolumes','roomVolumeGains'}.contains(entry.key) &&
            entry.value is Json) {
          final old=preference(entry.key);
          if(old!=null && old is! Json) continue;
          final merged=<String,Object?>{if(old is Json) ...old};
          for(final pair in (entry.value as Json).entries) {
            final current=merged[pair.key];
            if(current is Json && pair.value is Json && entry.key=='roomPlaybackPreferences') {
              merged[pair.key]={...(pair.value as Json),...current};
            } else if(!merged.containsKey(pair.key) && merged.length<10000) {
              merged[pair.key]=pair.value;
            }
          }
          setPreference(entry.key,merged);
          continue;
        }
        if (entry.key == 'markedChatUsers' && entry.value is List) {
          final old = preference(entry.key);
          final combined = [...(old is List ? old : const []),...(entry.value as List)];
          setPreference(entry.key,[for (final mark in SenderMark.clean(combined)) mark.data]);
          continue;
        }
        if (['savedAreas','shieldList','blockedDanmakuUsers'].contains(entry.key) && entry.value is List) {
          final old = preference(entry.key);
          final merged = [...(old is List ? old : const []),...(entry.value as List)];
          setPreference(entry.key,entry.key == 'savedAreas' ? _areas(merged) : _rules(merged));
          continue;
        }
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
    if(applied) selectionChanged?.call();
    return applied;
  }

  Json _portableDates() {
    final dates = followDates();
    return {for(final room in favorites.where(_portable))
      if(dates[room.id.key] case final at?) room.id.key:at};
  }

  String exportProfile({bool includeSettings=true}) {
    final order = RoomOrdering.read(this);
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
    final directory=TagDirectory.read(preference(TagDirectory.key));
    final all = {...directory.keys,for (final list in labels.values) ...list,
      for(final row in RoomAutomation._list(this,'watchAgenda'))
        if(row['kind']=='tag' && row['tagName'] is String) row['tagName'] as String,
      ...order.primary.labels,...order.secondary.labels,
      if(order.special!='特别关注' || order.primary.special || order.secondary.special) order.special};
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
    final rawSettings = <String,Object?>{};
    for (final row in _db.select('SELECT name AS key,data FROM preferences')) {
      final key = row['key'] as String;
      if (_publicKeys.contains(key) || PortablePreferences.supportedKeys.contains(key)) {
        rawSettings[key] = jsonDecode(row['data'] as String);
      }
    }
    final settings = _preferences(rawSettings);
    final sections = includeSettings ? PortablePreferences.sections(settings) : <String,Json>{};
    final areas = settings.remove('savedAreas');
    return jsonEncode({
      ...sections,
      ...RoomAutomation.exportSections(this),
      'backupVersion': 4,
      'sensitiveDataIncluded': false,
      'settingsIncluded': includeSettings,
      'roomListPreferences': {
        'version':1,
        'followAddedAt':_portableDates(),
        if (includeSettings) ...{
          'preferences':{...order.encode(ids:ids),
            'hideEmptyFavoritePlatforms':preference('hideEmptyFavoritePlatforms')==true},
          'astraOrders':{for(final e in order.orders.entries)
            if (e.value.extra) e.key:e.value.name},
          if (preference('video.order') case final String orderName) 'astraVideoOrder':orderName,
        },
      },
      'favorite': {
        ...?sections['favorite'],
        'favoriteRooms': favorites.where(_portable).map(_ref).toList(),
        if (areas is List) 'favoriteAreas': [
          for (final row in areas.whereType<Json>())
            {'platform':row['source'],'areaId':row['code'],'areaName':row['name'],'areaType':row['areaType'] ?? ''},
        ],
        for (final name in ['shieldList','blockedDanmakuUsers'])
          if (preference(name) case final List rules) name:_rules(rules),
      },
      'history': {...?sections['history'],'historyRooms': history.where(_portable).map(_ref).toList()},
      if (includeSettings) 'settings': settings,
      'tags': {
        'tags': [
          for (final e in ids.entries)
            {'id':e.value,'name':e.key,'description':directory[e.key]??''},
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
      'markedChatUsers': {
        'version':1,
        'items':[for (final item in SenderMark.clean(preference('markedChatUsers'))) item.data],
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
    final raw = preference('savedAreas');
    return jsonEncode({
      'backupVersion': 4,
      'backupScope': 'favorites',
      'roomListPreferences':{'version':1,'followAddedAt':_portableDates()},
      'favorite': {
        'favoriteRooms': favorites.where(_portable).map(_ref).toList(),
        if (raw is List) 'favoriteAreas': [
          for (final row in _areas(raw))
            {'platform':row['source'],'areaId':row['code'],'areaName':row['name'],'areaType':row['areaType'] ?? ''},
        ],
      },
    });
  }
}
