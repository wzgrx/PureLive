part of 'astra_adapters.dart';

/// Only a user-selected local file reaches this reader. Do not open a Hive
/// instance, discover other installations, compact the log or write a lock.
enum ClassicImport { settings, partialSettings, television }

final class _ClassicBox {
  _ClassicBox._();
  static const _bytesLimit=32*1024*1024;
  static const _collections={
    'favoriteRooms','historyRooms','favoriteAreas','shieldList','blockedDanmakuUsers',
    'user_custom_tags_v5','room_to_tags_mapping_v1','recorder_tasks',
  };
  static const _counters={
    'siteCatalogMigration','audienceMetricMigration','danmakuInteractionMigration','enableHighRefreshRate',
  };

  static final _polynomial=List<int>.generate(256,(octet) {
    var rest=octet;
    for (var bit=0;bit!=8;bit++) {
      rest=(rest>>>1)^((rest&1)==0?0:0xedb88320);
    }
    return rest;
  },growable:false);

  static int _feed(int sum,Uint8List bytes,int end) {
    for (var i=0;i<end;i++) {
      sum=_polynomial[(sum^bytes[i])&255]^(sum>>>8);
    }
    return sum;
  }

  static TransferPlan load(File source,bool migrated) {
    final modified=source.lastModifiedSync();
    final input=source.openSync(mode:FileMode.read);
    final kept=<String,Uint8List>{};
    var total=0,frames=0;
    var partial=false;
    try {
      final size=input.lengthSync();
      if (size>512*1024*1024) throw const Failure(Problem.malformed,'所选文件超过大小限制');
      var position=0;
      while (position<size) {
        if (++frames>500000) { partial=true; break; }
        final header=input.readSync(4);
        if (header.length!=4) { partial=true; break; }
        final length=ByteData.sublistView(header).getUint32(0,Endian.little);
        if (length<10 || length>size-position || length>_bytesLimit) {
          partial=true;
          break;
        }
        final record=input.readSync(length-4);
        final stop=length-8;
        if (record.length!=length-4 ||
            (_feed(_feed(0xffffffff,header,4),record,stop)^0xffffffff) !=
                ByteData.sublistView(record).getUint32(stop,Endian.little)) {
          partial=true;
          break;
        }
        position+=length;
        // Integer keys cannot name a preference. Unknown fields, login
        // data and device settings never reach the value decoder.
        if (record[0]==0 && stop>=5) continue;
        if (record[0]!=1 || record[1]+2>stop) { partial=true; break; }
        final start=record[1]+2;
        final String key;
        try {
          key=utf8.decode(record.sublist(2,start));
        } on FormatException {
          partial=true;
          break;
        }
        if (!_collections.contains(key) && !_counters.contains(key) &&
            !PortablePreferences.supportedKeys.contains(key)) continue;
        // A key-only frame deletes the previous value. Delay decoding
        // until the end to avoid reviving a superseded or corrupt entry.
        total-=kept.remove(key)?.length??0;
        if (start==stop) continue;
        total+=stop-start;
        if (total>_bytesLimit) throw const Failure(Problem.malformed,'所选文件超过大小限制');
        kept[key]=record.sublist(start,stop);
      }
      if (input.lengthSync()!=size || source.lastModifiedSync()!=modified) {
        throw const Failure(Problem.cancelled,'文件位置已变更，请重新选择');
      }
    } finally {
      input.closeSync();
    }
    final rows=<String,Object?>{};
    final budget=_ClassicBudget();
    for (final entry in kept.entries) {
      try {
        final cell=_ClassicCell(entry.value,budget);
        final value=cell.read();
        if (cell.offset!=entry.value.length) throw const FormatException();
        if (value!=null) rows[entry.key]=value;
      } on FormatException {
        partial=true;
      }
    }
    // A current frame can be present but unreadable. A superseded switch
    // must not silently become the user's new choice. A real tombstone was
    // already removed from kept above.
    if (kept.containsKey('preferredVideoCodec')) rows.remove('preferH264');
    if (kept.containsKey('refreshRateMode')) rows.remove('enableHighRefreshRate');
    if (rows.isEmpty) throw const FormatException('备份格式错误');
    return _ClassicProfile.fromBox(rows,migrated,partial);
  }
}

final class _ClassicBudget {
  int fields=600000;
  void count(int n) {
    if (n<0 || n>fields) throw const FormatException();
    fields-=n;
  }
}

/// One bounded value from the built-in 3.x types. The offset is relative
/// to that value alone, so a truncated field cannot consume the next key.
final class _ClassicCell {
  _ClassicCell(this.bytes,this.budget):data=ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData data;
  final _ClassicBudget budget;
  int offset=0;

  int _reserve(int n) {
    if (n<0 || n>bytes.length-offset) throw const FormatException();
    final start=offset;
    offset+=n;
    return start;
  }
  int _byte()=>bytes[_reserve(1)];
  int _length()=>data.getUint32(_reserve(4),Endian.little);
  String _text() {
    final n=_length(),at=_reserve(n);
    return utf8.decode(Uint8List.sublistView(bytes,at,at+n));
  }
  double _real() {
    final n=data.getFloat64(_reserve(8),Endian.little);
    if (!n.isFinite) throw const FormatException();
    return n;
  }
  int _integer() {
    final n=_real();
    if (n.abs()>9007199254740991 || n.truncateToDouble()!=n) throw const FormatException();
    return n.toInt();
  }

  Object? read([int depth=0]) {
    if (depth>28) throw const FormatException();
    final tag=_byte();
    final kind=tag==21?data.getUint16(_reserve(2),Endian.little):tag;
    switch (kind) {
      case 0: return null;
      case 1: return _integer();
      case 2: return _real();
      case 3: return _byte()!=0;
      case 4: return _text();
      case 5:
        final length=_length();
        budget.count(length);
        final at=_reserve(length);
        return bytes.sublist(at,at+length);
      case 16: return _integer();
      case 18:
        final millis=_integer();
        _byte(); // UTC flag. The stored instant is already in milliseconds.
        return millis;
      case 20: return _integer();
      case 11:
        final entries=_length();
        budget.count(entries*2);
        final map=<String,Object?>{};
        for (var i=0;i<entries;i++) {
          final key=read(depth+1);
          if (key is! String && key is! int) throw const FormatException();
          final text=key.toString();
          if (map.containsKey(text)) throw const FormatException();
          map[text]=read(depth+1);
        }
        return map;
      case 6: case 7: case 8: case 9: case 10:
      case 13: case 14: case 15: case 19:
        final count=_length();
        budget.count(count);
        Object? element()=>switch (kind) {
          6 || 13=>_integer(),7 || 14=>_real(),8=>_byte()!=0,9 || 15=>_text(),
          _=>read(depth+1),
        };
        final list=[for(var i=0;i<count;i++) element()];
        return kind>=13?list.toSet().toList(growable:false):list;
      default:
        throw const FormatException();
    }
  }
}

/// Send only public collections and transferable settings through the same
/// validation and review as ordinary backups. Keep the first room key, but
/// let a duplicate supply a missing title or a more recent watch date.
final class _ClassicProfile {
  _ClassicProfile(this.partial);
  bool partial;
  final data=<String,Object?>{};
  final _identities=<String,Set<String>>{};

  static TransferPlan fromBox(Json raw,bool migrated,bool partial) {
    final profile=_ClassicProfile(partial);
    // A dropped history row must not change how intact setting counters
    // are interpreted. Read them before adding collection warnings.
    final settings=profile._settings(raw);
    profile.collections(raw);
    if (settings.isNotEmpty) profile.data['settings']=settings;
    final jobs=raw.containsKey('recorder_tasks')
        ?RecordingImport._readTasks([raw['recorder_tasks']]):RecordingImport.none;
    return Transfer._preview(jsonEncode(profile.data),themeMigrated:migrated,
        allowAttachments:false,recording:jobs,
        classic:profile.partial?ClassicImport.partialSettings:ClassicImport.settings);
  }

  List<Json> _objects(Object? input) {
    Object? rows=input;
    if (rows is String) {
      try { rows=jsonDecode(rows); } on FormatException { partial=true;return const []; }
    }
    if (rows is Map) rows=rows['list'];
    if (rows is! List || rows.length>100000) { partial=true;return const []; }
    final result=<Json>[];
    for (final row in rows) {
      try {
        final value=row is String?jsonDecode(row):row;
        if (value is Json) {
          result.add(value);
        } else {
          partial=true;
        }
      } on FormatException {
        partial=true;
      }
    }
    return result;
  }

  List<Json> _rooms(Object? value,{required bool history}) {
    final result=<RoomId,Json>{};
    for (final row in _objects(value)) {
      try {
        final room=Transfer._reference(row,history:history);
        final id=room.id;
        if (id.value=='0' || !Transfer._portable(room)) {partial=true;continue;}
        final at=history?Transfer._millis(row['lastWatchedAt']):null;
        if (history && row['lastWatchedAt']!=null && at==null) partial=true;
        final first=!result.containsKey(id);
        final saved=result.putIfAbsent(id,()=>{'platform':id.source,'roomId':id.value});
        final newer=at!=null && at>((saved['lastWatchedAt'] as int?)??0);
        if (history && (first || newer)) {
          // A later duplicate supplies the programme as well as its date.
          // An older row must never put a superseded replay back afterwards.
          if (!first) {
            for (final key in const ['broadcast','title','area','areaId','startedAt',
                'baiduRecordingId','broadcastId','fromArchive','upcoming','scheduledFor']) {
              saved.remove(key);
            }
          }
          saved.addAll(Transfer._historyProgramme(room));
          if (id.source=='replay' && row['fromArchive'] is! bool) saved.remove('fromArchive');
        }
        final older=history && !first && !newer && saved.containsKey('lastWatchedAt');
        if (!older && room.status!=Broadcast.unknown) saved.putIfAbsent('broadcast',()=>room.status.name);
        // 3.x could fill missing display fields with the site name and
        // use a JD show number as its shop. Do not pin later refreshes to it.
        final placeholder=const {
          'jdlive':'JD Live','kugoulive':'Kugou Live','baidulive':'Baidu Live',
        }[id.source];
        for (final field in const ['nick','title','area','areaId','userId','uid','startedAt','publicHandle']) {
          final entry=row[field];
          if (older && const {'area','areaId','startedAt'}.contains(field)) continue;
          if (entry is! String && entry is! int) continue;
          final text=entry.toString().trim();
          if (text.isEmpty || text.length>2048 || text.contains('\u0000') || text.contains('://')) continue;
          if ((field=='nick' || field=='title') && text==placeholder) continue;
          if (id.source=='jdlive' && (field=='userId' || field=='uid') && text==id.value) continue;
          if (saved[field]==null || field=='title' && saved[field]==saved['nick']) saved[field]=text;
        }
        if (newer) saved['lastWatchedAt']=at;
        (_identities[id.value]??=<String>{}).add(id.key);
      } on FormatException {
        partial=true;
      }
    }
    return result.values.toList();
  }

  void collections(Json source) {
    for (final key in const ['favoriteRooms','historyRooms']) {
      if (source[key]==null) continue;
      final rooms=_rooms(source[key],history:key=='historyRooms');
      if (rooms.isNotEmpty) data[key]=rooms;
    }
    if (source['favoriteAreas']!=null) {
      final areas=_objects(source['favoriteAreas']);
      if (areas.isNotEmpty) data['favoriteAreas']=areas;
    }
    for (final key in const ['shieldList','blockedDanmakuUsers']) {
      final values=source[key];
      if (values==null) continue;
      if (values is! List) {partial=true;continue;}
      final words=<String,String>{};
      for (final item in values) {
        if (item is! String && item is! int) {partial=true;continue;}
        final text=item.toString().trim();
        if (text.isEmpty || text.length>500 || text.contains('\u0000')) {partial=true;continue;}
        words.putIfAbsent(text.toLowerCase(),()=>text);
      }
      if (words.isNotEmpty) data[key]=words.values.toList();
    }
    final imported=source['custom_tags_data'];
    final tags=source['user_custom_tags_v5']??(imported is Json?imported['tags']:null);
    final links=source['room_to_tags_mapping_v1']??(imported is Json?imported['roomTagsMap']:null);
    if (tags==null && links==null) return;
    final names=tags==null?<Json>[]:_objects(tags);
    int order(Json row)=>int.tryParse(row['order'].toString())??0;
    final sorted=names.indexed.toList()..sort((a,b) {
      final diff=order(a.$2).compareTo(order(b.$2));
      return diff==0?a.$1.compareTo(b.$1):diff;
    });
    final associations=<String,Set<String>>{};
    if (links!=null && links is! Json) partial=true;
    var count=0;
    if (links is Json) {
      for (final pair in links.entries) {
        final raw=pair.key.trim(),ids=pair.value;
        if (raw.isEmpty || ids is! List || raw.length>512) {partial=true;continue;}
        final key=Transfer._key(raw);
        final rooms=key==null?_identities[raw]:<String>{key};
        if (rooms==null || rooms.isEmpty) {partial=true;continue;}
        count+=rooms.length*ids.length;
        if (count>200000) throw const FormatException('标签映射无效');
        for (final id in ids) {
          if (id is! String && id is! int || id.toString().length>128) {partial=true;continue;}
          final name=id.toString().trim();
          if (name.isEmpty) continue;
          for (final room in rooms) {
            (associations[room]??=<String>{}).add(name);
          }
        }
      }
    }
    data['tags']={
      'tags':[for(final row in sorted) row.$2],
      'roomTagsMap':{for(final entry in associations.entries) entry.key:entry.value.toList()},
    };
  }

  // Versions refer to the original additions, including holes where a
  // service has retired. A newer box may intentionally hide a platform.
  static const _introduced={
    'acfun':3,'picarto':4,'twitcasting':5,'missevan':6,'inke':7,'kilakila':8,
    'xiaohongshu':12,'niconico':13,'weibo':14,'showroom':15,'chzzk':16,
    'kick':17,'17live':18,'liveme':19,'tiktok':20,'youtube':21,'bigo':22,
    'pandalive':23,'fc2live':31,'steambroadcast':32,'jdlive':33,
    'kugoulive':35,'baidulive':36,'sixroom':37,'looklive':38,
  };

  Json _settings(Json raw) {
    final values=<String,Object?>{
      for (final entry in raw.entries)
        if (PortablePreferences.supportedKeys.contains(entry.key)) entry.key:entry.value,
    };
    // Hive can store the same numbered migration as a double. Treating
    // 38.0 as version zero restores hidden sites, and treating 1.0 as
    // zero switches both danmaku interactions back on.
    final incomplete=partial;
    int version(String key,int current) {
      final value=raw[key];
      if (value==null) return incomplete?current:0;
      final number=value is num && value.isFinite?value.toInt():
          value is String?int.tryParse(value.trim()):null;
      if (number!=null && number>=0) return number;
      // When a counter is damaged, keep the explicit choices rather than
      // treating the source as a complete pre-migration box.
      partial=true;
      return current;
    }
    Iterable<String> names(List values)=>values.whereType<String>()
        .map((v)=>v.trim().toLowerCase()).where((s)=>s.isNotEmpty);
    final known=(preferenceRules['hotAreasList']!.fallback as List).whereType<String>().toSet();
    final oldHome=raw['hotAreasList'];
    final home=<String>{};
    if (oldHome is List) {
      home.addAll(names(oldHome).where(known.contains));
      final catalog=version('siteCatalogMigration',38);
      if (catalog<2) home.addAll(known);
      for (final site in _introduced.entries) {
        if (catalog<site.value && known.contains(site.key)) home.add(site.key);
      }
      values['hotAreasList']=home.toList();
    }
    final preferred=raw['preferPlatform'];
    if (preferred is String) {
      final name=preferred.trim().toLowerCase();
      final supported=known.contains(name)?name:'bilibili';
      values['preferPlatform']=home.isNotEmpty && !home.contains(supported)?home.first:supported;
    }
    final online=raw['realOnlinePlatforms'];
    if (online is List) {
      const additions=['twitch','soop','acfun','picarto','twitcasting'];
      final v=version('audienceMetricMigration',additions.length);
      values['realOnlinePlatforms']={...names(online),
        for (final pair in additions.indexed) if (pair.$1>=v) pair.$2}.toList();
    }
    if (values.isNotEmpty && version('danmakuInteractionMigration',1)<1) {
      values['enableDanmakuTapInteraction']=true;
      values['enableDanmakuLongPressInteraction']=true;
    }
    return values;
  }
}
