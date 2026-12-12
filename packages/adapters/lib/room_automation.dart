part of 'astra_adapters.dart';

/// Portable room identities. Claims, in-flight revisions, signed media links
/// and live polling observations have no meaning on a second installation.
final class RoomAutomation {
  const RoomAutomation({this.queue = const [],this.plans = const [],this.tagRules = 0});
  final List<Json> queue,plans;
  final int tagRules;
  bool get empty => queue.isEmpty && plans.isEmpty;
  static const _fields = {
    'rooms.saved-queue.v1':'savedRoomQueue',
    'rooms.open-schedules.v1':'roomSchedules',
    'rooms.live-open.rules.v1':'roomLiveOpen',
  };

  static Json sections(Database db) {
    final out = <String,Object?>{};
    for (final e in _fields.entries) {
      final value = db.select('SELECT value FROM meta WHERE key=?',[e.key]).firstOrNull?['value'];
      if (value is! String || value.length > 4194304) continue;
      try {
        final raw = jsonDecode(value);
        final list = raw is Json ? raw['items'] : raw;
        if (list is List && list.length <= 10000) out[e.value] = {'version':1,'items':list};
      } on FormatException { continue; }
    }
    return out;
  }

  static Json? _clean(Object? raw) {
    if (raw is! Json) return null;
    try {
      final r = Room.read(raw);
      if (!Transfer._portable(r) || {'replay','unknown'}.contains(r.id.source) ||
          !RegExp(r'^[A-Za-z0-9_.@:-]{1,128}$').hasMatch(r.id.value) ||
          {'0','null','undefined','nan','none'}.contains(r.id.value.toLowerCase())) return null;
      return {'platform':r.id.source,'roomId':r.id.value,'nick':String.fromCharCodes(r.name.runes.take(100))};
    } on FormatException { return null; }
  }

  static String _id(Json room) => Room.read(room).id.key;
  static String _signature(Json plan) => jsonEncode([plan['kind'],plan['value'],_id(plan['room'] as Json)]);
  static String _token(Json plan) => sha256.convert(utf8.encode(_signature(plan))).toString().substring(0,32);

  static RoomAutomation parse(Json data,List<Room> follows) {
    List<Json> rows(String key) {
      final raw = data[key];
      if (raw == null) return [];
      if (raw is! Json || raw['version'] != 1 || raw['items'] is! List || (raw['items'] as List).length > 10000) {
        throw const FormatException('观看计划或队列格式无效');
      }
      return (raw['items'] as List).whereType<Json>().toList();
    }
    final queue = <String,Json>{};
    final plans = <String,Json>{};
    void add(String kind,int value,Json room) {
      final record = <String,Object?>{'kind':kind,'value':value,'enabled':false,'room':room};
      if (kind != 'live') record['slot'] = _token(record);
      plans[_signature(record)] = record;
      if (plans.length > 10000) throw const FormatException('观看计划过多');
    }
    for (final item in rows('savedRoomQueue')) {
      final room = _clean(item);
      if (room != null) queue[_id(room)] = room;
    }
    for (final item in rows('roomSchedules')) {
      final room = _clean(item);
      if (room == null) continue;
      final minute = item['minute'],at = item['at'];
      if (minute is int && minute >= 0 && minute < 1440 && at == null) add('daily',minute,room);
      if (at is int && at > 0 && at < 4102444800000 && minute == null) add('countdown',at,room);
    }
    int tags = 0;
    final section = data['tags'];
    final byRoom = section is Json ? section['roomTagsMap'] : null;
    final indices = <String,List<Json>>{};
    if (byRoom is Json) {
      for (final r in follows) {
        final values = byRoom[r.id.key],room = _clean(r.toJson());
        if (values is! List || room == null) continue;
        for (final code in values.whereType<String>().take(128)) {
          (indices[code] ??= []).add(room);
        }
      }
    }
    for (final item in rows('roomLiveOpen')) {
      final room = _clean(item['room']);
      if (room != null) {
        add('live',0,room);
      } else if (item['tagId'] is String) {
        tags++;
        for (final r in indices.remove(item['tagId']) ?? const <Json>[]) {
          add('live',0,r);
        }
      }
    }
    return RoomAutomation(queue:queue.values.toList(),plans:plans.values.toList(),tagRules:tags);
  }

  static List<Json> _list(RoomStore store,String key) {
    final value = store.preference(key);
    return value is List ? value.whereType<Json>().toList() : [];
  }
  void merge(RoomStore store) {
    if (queue.isNotEmpty) {
      final existing = _list(store,'savedRoomQueue');
      final keys = existing.map(_id).toSet();
      existing.addAll(queue.where((r) => keys.add(_id(r))));
      if (existing.length > 10000) throw const FormatException('队列已满');
      store.setPreference('savedRoomQueue',existing);
    }
    if (plans.isNotEmpty) {
      final existing = _list(store,'watchAgenda');
      final keys = existing.map(_signature).toSet();
      final slots = existing.map((p) => p['slot']).whereType<String>().toSet();
      for (final p in plans) {
        if (!keys.add(_signature(p))) continue;
        if (p['slot'] case final String slot) {
          if (!slots.add(slot)) continue;
        }
        existing.add(p);
      }
      if (existing.length > 10000) throw const FormatException('观看计划已满');
      store.setPreference('watchAgenda',existing);
    }
  }

  static Json exportSections(RoomStore store) {
    final queue = [for(final r in _list(store,'savedRoomQueue')) ?_clean(r)];
    final daily = <Json>[],live = <Json>[];
    final seen = <String>{};
    for (final row in _list(store,'watchAgenda')) {
      final room = _clean(row['room']);
      if (room == null) continue;
      final id = _token(row);
      if (!seen.add(id)) continue;
      final kind = row['kind'];
      final base = {'id':id,'enabled':false};
      if (kind == 'live') {
        live.add({...base,'room':room,'tagId':null});
      } else {
        daily.add({...base,...room,'at':kind == 'countdown' ? row['value'] : null,
          'minute':kind == 'daily' ? row['value'] : null});
      }
    }
    return {
      'savedRoomQueue':{'version':1,'items':queue},
      'roomSchedules':{'version':1,'items':daily},
      'roomLiveOpen':{'version':1,'items':live},
    };
  }
}
