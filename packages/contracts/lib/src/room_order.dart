part of '../astra_contracts.dart';

enum RoomOrder {
  legacy('默认顺序'), reverse('反向排列'), special('特别关注优先'),
  onlineHigh('在线人数从多到少'),onlineLow('在线人数从少到多'),
  heatHigh('热度从高到低'),heatLow('热度从低到高'),elapsed('开播最久优先'),
  watchedTime('观看时长优先'), platform('直播平台'), followedAt('最近关注优先'),
  nameAscending('主播名升序'), nameDescending('主播名降序'), tags('标签顺序'), manual('手动关注顺序');
  const RoomOrder(this.title);
  final String title;
  bool get extra=>const {RoomOrder.reverse,RoomOrder.special,RoomOrder.onlineHigh,RoomOrder.onlineLow,
      RoomOrder.heatHigh,RoomOrder.heatLow,RoomOrder.elapsed}.contains(this);
}

enum KeywordScope {
  all('全部字段'), title('直播间标题'), host('主播名称');
  const KeywordScope(this.label);
  final String label;
  String text(Room room,{Iterable<String> extra=const []}) => switch(this) {
    KeywordScope.title=>room.playbackTitle.toLowerCase(),
    KeywordScope.host=>room.name.toLowerCase(),
    KeywordScope.all=>[room.playbackTitle,room.name,room.id.key,room.group,...extra].join('\n').toLowerCase(),
  };
}


abstract interface class FollowArrangement {
  void arrange(List<String> expected,List<String> ordered);
}

abstract interface class OrderMetadata {
  Map<String,int> followDates();
  Map<String,int> watchedLengths();
  Map<String,List<String>> roomLabels();
}

final class SwitchRanking {
  const SwitchRanking({this.words=const [],this.labels=const [],this.special=false,this.scope=KeywordScope.all});
  final KeywordScope scope;
  final List<String> words,labels;
  final bool special;
  bool get empty => !special && words.isEmpty && labels.isEmpty;
  static SwitchRanking read(Object? raw,{Map<String,String>? names}) {
    if (raw is! Json) return const SwitchRanking();
    List<String> texts(Object? value,int count,int length) => value is List
        ? value.whereType<String>().map((v)=>v.trim()).where((v)=>v.isNotEmpty &&
            v.length<=length && !v.contains('\u0000')).take(count).toSet().toList()
        : const [];
    final ids = texts(raw['tagIds'],100,256);
    return SwitchRanking(scope:KeywordScope.values.where((v)=>v.name==raw['keywordScope']).firstOrNull??
        KeywordScope.all,words:texts(raw['keywords'],20,100),special:raw['specialFirst']==true,
        labels: [for (final id in ids)
          if (names == null && id.length<=80) id
          else if (names?[id] case final label? when label.length<=80) label]);
  }
  Json encode([Map<String,String>? ids]) => {
    'keywords':words,'specialFirst':special,'keywordScope':scope.name,
    'tagIds': [for (final name in labels)
      if (ids==null) name else if (ids[name] case final key?) key],
  };

  List<Room> prioritize(List<Room> pool,Library store,String important) {
    if (empty || pool.length<2) return pool;
    final tags = special || labels.isNotEmpty || (scope == KeywordScope.all && words.isNotEmpty)
        ? RoomOrdering.labels(store) : const <String,List<String>>{};
    final buckets = List.generate(8,(_)=><Room>[]);
    for (final room in pool) {
      final assigned = tags[room.id.key] ?? const <String>[];
      final text = scope.text(room,extra:assigned);
      final score = (special && assigned.contains(important) ? 4 : 0) +
          (labels.any(assigned.contains) ? 2 : 0) +
          (words.any((w)=>text.contains(w.toLowerCase())) ? 1 : 0);
      buckets[score].add(room);
    }
    return [for (final level in buckets.reversed) ...level];
  }
}

final class RoomOrdering {
  static const key = 'roomList.preferences.v1';
  static const lists = {'favorites','history','popular','category','video','search'};
  RoomOrdering._(this.orders,this.primary,this.secondary,this.special);
  final Map<String,RoomOrder> orders;
  final SwitchRanking primary,secondary;
  final String special;
  RoomOrder order(String list) => orders[list]??RoomOrder.legacy;
  factory RoomOrdering.read(Library store)=>RoomOrdering.decode(store.preference(key));
  factory RoomOrdering.decode(Object? raw,{Map<String,String>? names}) {
    final data = raw is Json ? raw : const <String,Object?>{};
    final orders = data['orders'];
    final result = <String,RoomOrder>{};
    if (orders is Json) {
      for (final list in lists) {
        final chosen = RoomOrder.values.where((v)=>v.name == orders[list]).firstOrNull;
        if (chosen!=null) result[list] = chosen;
      }
    }
    final tag = _tag(data['specialTagId'],names);
    return RoomOrdering._(result,SwitchRanking.read(data['primary'],names:names),
        SwitchRanking.read(data['secondary'],names:names),tag);
  }
  static String _tag(Object? raw,Map<String,String>? names) {
    final label = names==null ? raw : names[raw];
    return label is String && label.trim().isNotEmpty && label.length<=80 ? label.trim() : '特别关注';
  }
  Json encode({Map<String,String>? ids}) => {
    'revision':1,
    'orders':{for(final pair in orders.entries) pair.key:
        ids!=null && pair.value.extra?'legacy':pair.value.name},
    'primary':primary.encode(ids),'secondary':secondary.encode(ids),
    'specialTagId':ids==null?special:ids[special],
  };
  static Map<String,List<String>> labels(Library store) {
    if (store is OrderMetadata) return (store as OrderMetadata).roomLabels();
    if (store is FollowNotes) return (store as FollowNotes).loadFollowNotes().labels;
    return {for (final room in store.favorites) room.id.key:store.tagsFor(room.id)};
  }
  void setOrder(Library store,String list,RoomOrder selected) {
    if (!lists.contains(list)) return;
    orders[list]=selected;
    store.setPreference(key,encode());
  }
  void setPriorities(Library store,SwitchRanking first,SwitchRanking fallback,
      {Map<String,String> created=const {}}) {
    final directory=TagDirectory.read(store.preference(TagDirectory.key));
    for(final entry in created.entries) { directory.putIfAbsent(entry.key,()=>entry.value); }
    if(directory.length>10000) throw const Failure(Problem.unavailable,'标签数量已达上限');
    savePreferenceGroup(store,{
      key:{...encode(),'primary':first.encode(),'secondary':fallback.encode()},
      if(created.isNotEmpty) TagDirectory.key:TagDirectory.encode(directory),
    });
  }

  void setPriority(Library store,bool fallback,SwitchRanking rules) {
    store.setPreference(key,{...encode(),(fallback?'secondary':'primary'):rules.encode()});
  }

  List<Room> sorted(Library store,String list,List<Room> input,{RoomOrder? overrideOrder,
      RoomNotes? followNotes}) {
    final mode=overrideOrder??order(list);
    if (mode==RoomOrder.legacy || input.length<2 || (mode==RoomOrder.manual && list=='favorites')) return input;
    if (mode==RoomOrder.reverse) return input.reversed.toList();
    final db = store is OrderMetadata ? store as OrderMetadata : null;
    final counts = switch (mode) {
      RoomOrder.watchedTime=>db?.watchedLengths(),
      RoomOrder.followedAt=>db?.followDates(),
      RoomOrder.manual=>{for(final item in store.favorites.indexed)item.$2.id.key:item.$1},
      _=>null,
    };
    final tags = mode==RoomOrder.tags || mode==RoomOrder.special
        ? (list=='favorites'?followNotes?.labels:null)??labels(store) : null;
    final descending = const {RoomOrder.watchedTime,RoomOrder.nameDescending,RoomOrder.followedAt,
        RoomOrder.onlineHigh,RoomOrder.heatHigh}.contains(mode);
    Object? value(Room room) {
      final id = room.id.key;
      return switch(mode) {
        RoomOrder.nameAscending || RoomOrder.nameDescending =>
            DisplayOrder.key(room.name),
        RoomOrder.onlineHigh || RoomOrder.onlineLow => room.hasCurrentAudience?room.online:null,
        RoomOrder.heatHigh || RoomOrder.heatLow => room.status==Broadcast.live?room.popularity:null,
        RoomOrder.elapsed => room.status==Broadcast.live?room.started?.millisecondsSinceEpoch:null,
        RoomOrder.platform => room.id.source,
        RoomOrder.special => tags?[id]?.contains(special)==true ? 0 : 1,
        RoomOrder.tags => DisplayOrder.key(tags?[id]?.firstOrNull),
        _ => counts?[id],
      };
    }
    final rows = [for (final row in input.indexed) (row.$1,row.$2,value(row.$2))];
    rows.sort((a,b) {
      final x=a.$3,y=b.$3;
      if (x==null && y!=null) return 1;
      if (y==null && x!=null) return -1;
      final diff = x is int && y is int ? x.compareTo(y) :
          x is String && y is String ? x.compareTo(y) : 0;
      return diff==0?a.$1.compareTo(b.$1):descending?-diff:diff;
    });
    return rows.map((e)=>e.$2).toList(growable:false);
  }
}

/// Distinguish live snapshots from room-only observations and counters which
/// can never take part in a concurrent-viewer ranking.
enum ViewerSource { directory,room,none }

final class AudienceMetrics {
  const AudienceMetrics(this.source,{this.heat=false,this.total=false,this.note=''});
  final ViewerSource source;
  final bool heat,total;
  final String note;

  String description(String key)=>[
    if (source==ViewerSource.directory) '列表可见在线人数',
    if (source==ViewerSource.room) '进入房间后可见在线人数',
    if (heat) key=='bilibili'?'人气':'热度',
    if (total) '累计看过',
    if (note.isNotEmpty) note,
  ].join(' · ');
}

const audienceMetrics=<String,AudienceMetrics>{
  'bilibili':AudienceMetrics(ViewerSource.directory,heat:true,total:true,note:'仅采用独立在线字段'),
  'douyu':AudienceMetrics(ViewerSource.none,heat:true,note:'贵宾单列'),
  'huya':AudienceMetrics(ViewerSource.none,heat:true),
  'douyin':AudienceMetrics(ViewerSource.directory,total:true),
  'kuaishou':AudienceMetrics(ViewerSource.directory),
  'cc':AudienceMetrics(ViewerSource.directory,heat:true,note:'搜索卡片可能缺少人数'),
  'twitch':AudienceMetrics(ViewerSource.directory),
  'soop':AudienceMetrics(ViewerSource.directory),
  'yy':AudienceMetrics(ViewerSource.none,heat:true),
  'acfun':AudienceMetrics(ViewerSource.directory),
  'picarto':AudienceMetrics(ViewerSource.directory,total:true),
  'twitcasting':AudienceMetrics(ViewerSource.directory),
  'missevan':AudienceMetrics(ViewerSource.directory,heat:true,note:'在线听众'),
  'inke':AudienceMetrics(ViewerSource.directory,heat:true),
  'kilakila':AudienceMetrics(ViewerSource.room,total:true),
  'xiaohongshu':AudienceMetrics(ViewerSource.directory,total:true),
  'showroom':AudienceMetrics(ViewerSource.none,total:true),
  'chzzk':AudienceMetrics(ViewerSource.directory,note:'遵循主播公开设置'),
  'kick':AudienceMetrics(ViewerSource.directory),
  'liveme':AudienceMetrics(ViewerSource.directory,heat:true,total:true),
  'tiktok':AudienceMetrics(ViewerSource.directory,total:true,note:'以公开页面标注为准'),
  'youtube':AudienceMetrics(ViewerSource.directory,note:'仅采用直播中标注的人数'),
  'bigo':AudienceMetrics(ViewerSource.directory),
  'pandalive':AudienceMetrics(ViewerSource.directory,total:true),
  'fc2live':AudienceMetrics(ViewerSource.directory,total:true),
  'steambroadcast':AudienceMetrics(ViewerSource.room),
  'jdlive':AudienceMetrics(ViewerSource.room,total:true,note:'以公开页面标注为准'),
  'kugoulive':AudienceMetrics(ViewerSource.directory,heat:true,total:true),
  'baidulive':AudienceMetrics(ViewerSource.directory),
  'sixroom':AudienceMetrics(ViewerSource.none,heat:true),
  'looklive':AudienceMetrics(ViewerSource.directory,heat:true),
  '17live':AudienceMetrics(ViewerSource.directory,total:true),
};

final class AudienceDisplay {
  AudienceDisplay(Library store, {
    this.onlineLabel = '在线', this.heatLabel = '热度', this.popularityLabel = '人气',
  }):
      preferOnline=store.preference('preferRealOnlineCounts')==true,
      selected=(preferenceRules['realOnlinePlatforms']!.normalize(store.preference('realOnlinePlatforms'))
          as List).whereType<String>().toSet();
  final String onlineLabel, heatLabel, popularityLabel;
  final bool preferOnline;
  final Set<String> selected;

  String? caption(Room room,{RoomOrder? order}) {
    if (!room.hasCurrentAudience) return null;
    final count = room.online;
    final label = room.id.source=='bilibili'?popularityLabel:heatLabel;
    final heat = room.popularity;
    final people = order==RoomOrder.onlineLow || order==RoomOrder.onlineHigh;
    final popularity = order==RoomOrder.heatLow || order==RoomOrder.heatHigh;
    if (people) return count==null?null:'$onlineLabel $count';
    if (popularity) return heat==null?null:'$label $heat';
    if (count!=null && (heat==null || preferOnline && selected.contains(room.id.source))) {
      return '$onlineLabel $count';
    }
    return heat==null?null:'$label $heat';
  }
}
