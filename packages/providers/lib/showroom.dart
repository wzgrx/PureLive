part of 'astra_providers.dart';

final class _ShowroomIndex {
  final names=<String,String>{};
  final byGenre=<String,List<HostMatch>>{};
  final complete=<RoomId,HostMatch>{};
  final aliases=<String,String>{};
  final age=Stopwatch()..start();
}

typedef _ShowroomGift=({String name,int? points,Uri? image});

class Showroom extends _RegionalSite {
  Showroom(Transport web):super(web,'showroom','SHOWROOM','www.showroom-live.com');

  _ShowroomIndex? _index;
  Future<_ShowroomIndex>? _loading;
  int _catalogGeneration=-1;
  static final _digits=RegExp(r'^[1-9]\d{0,18}$');
  static final _alias=RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
  static const _pages={'api','room','event','ranking','search','login','register','mypage',
    'premium_live','r','onlive','campaign','about','lottery'};

  static bool _validName(String name)=>_alias.hasMatch(name) && !_pages.contains(name.toLowerCase());
  static bool _trusted(String host)=>_atHost(host,'showroom-live.com') || _atHost(host,'showroom-txlive.com');
  static Uri? _asset(Object? value)=>_RegionalSite.https(value,_trusted);

  @override
  bool valid(String value)=>_validName(value) || RegExp(r'^key\.\d{1,128}$').hasMatch(value);

  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || !_atHost(uri.host,'showroom-live.com')) return null;
    final path=uri.pathSegments.where((s)=>s.isNotEmpty).toList();
    if (path.length==2 && path[0]=='room' && path[1]=='profile') {
      final id=uri.queryParameters['room_id']??'';
      return _digits.hasMatch(id)?id:null;
    }
    final name=switch(path) {
      ['r',final key] || [final key]=>key,
      _=>'',
    };
    if (!_validName(name)) return null;
    // /r/123 and /room/profile?room_id=123 need not belong to the same host.
    return RegExp(r'^\d+$').hasMatch(name)?'key.'+name:name;
  }

  Future<String> _numberFor(String reference) async {
    if (_digits.hasMatch(reference)) return reference;
    if (!valid(reference)) throw const Failure(Problem.malformed,'SHOWROOM 房间链接无效');
    final key=reference.startsWith('key.')?reference.substring(4):reference;
    final reply=await data(home,'/api/room/status',{'room_url_key':key});
    final number=_str(reply['room_id']);
    if (!_digits.hasMatch(number)) throw const Failure(Problem.unavailable,'房间地址已失效');
    return number;
  }

  static DateTime? _started(Object? seconds) {
    final n=_RegionalSite.natural(seconds);
    return n!=null && n>=946684800 && n<=4102444800?DateTime.fromMillisecondsSinceEpoch(n*1000):null;
  }

  static ListingNotice? _limit(Json entry) {
    final premium=_RegionalSite.natural(entry['premium_room_type']);
    return premium!=null && premium>0?ListingNotice.restricted:null;
  }

  HostMatch _profile(RoomId reference,String number,Json row,{required bool live,
      ListingNotice? notice,String genre='',String genreName='',bool detail=false}) {
    final name=_firstLabel([row['main_name'],row['room_name'],number]);
    final image=_asset(row['image_square'])??_asset(row['image']);
    final about=_RegionalSite.bio(row['description']);
    final room=Room(reference,name:name,userId:number,
      title:_firstLabel([row['telop'],row['liver_theme_title'],name]),
      cover:_asset(row['image'])??image,avatar:image,
      group:_firstLabel([row['genre_name'],genreName]),
      areaId:_RegionalSite.natural(row['genre_id'])?.toString()??genre,
      started:live?_started(row[detail?'current_live_started_at':'started_at']):null,
      status:live?Broadcast.live:Broadcast.offline,listingNotice:live?notice:null,
      broadcastId:live?_occurrenceNumber(row['live_id']):'',
      facts:LiveRoomFacts(channel:number,followers:Room.count(row['follower_num']),
        totalViewers:live?Room.count(row['view_num']):null,
        introduction:about));
    return HostMatch(room,followers:Room.count(row['follower_num']),description:about);
  }

  Future<_ShowroomIndex> _fetchIndex() async {
    final reply=await data(home,'/api/live/onlives');
    final groups=reply['onlives'];
    if (groups is! List || groups.length>128) throw const Failure(Problem.malformed,'SHOWROOM 分区数据异常');
    final index=_ShowroomIndex();
    var rows=0;
    for (final group in groups.whereType<Json>()) {
      final code=_RegionalSite.natural(group['genre_id'])?.toString();
      final name=_str(group['genre_name']);
      final data=group['lives'];
      if (code==null || name.isEmpty || index.names.containsKey(code) || data is! List || data.length>5000) continue;
      index.names[code]=name;
      final items=<RoomId,HostMatch>{};
      for (final v in data.whereType<Json>()) {
        if (v['room_id']==null && v['cell_type']!=null) continue;
        rows++;
        final number=_str(v['room_id']);
        if (!_digits.hasMatch(number) || _str(v['main_name']).isEmpty) continue;
        final key=RoomId(id,number);
        if (items.containsKey(key)) continue;
        final entry=_profile(key,number,v,live:true,genre:code,genreName:name,notice:_limit(v));
        items[key]=entry;
        index.complete.putIfAbsent(key,()=>entry);
        final alias=_str(v['room_url_key']);
        if (_validName(alias)) index.aliases[number]=alias.toLowerCase();
      }
      index.byGenre[code]=items.values.toList(growable:false);
    }
    if (index.names.isEmpty || rows>0 && index.complete.isEmpty) {
      throw const Failure(Problem.malformed,'SHOWROOM 列表暂时无法读取');
    }
    return index;
  }

  Future<_ShowroomIndex> _snapshot({bool fresh=false}) async {
    final generation=_profileVersion;
    if (_catalogGeneration!=generation) {
      _index=null;
      _loading=null;
      _catalogGeneration=generation;
    }
    final current=_index;
    if (current!=null && current.age.elapsed<Duration(seconds:fresh?3:60)) return current;
    final request=_loading??=_fetchIndex();
    try {
      final value=await request;
      if (generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换，请刷新');
      return _index=value;
    } finally {
      if (identical(_loading,request)) _loading=null;
    }
  }

  @override
  Future<Map<String,String>> categories() async=>Map.unmodifiable((await _snapshot()).names);

  @override
  Future<List<Room>> directory(int page)=>_rooms(null,page);
  @override
  Future<List<Room>> area(String area,int page)=>_rooms(area,page);

  Future<List<Room>> _rooms(String? area,int page) async {
    if (page<1) return [];
    final snapshot=await _snapshot(fresh:page==1);
    final items=area==null?snapshot.byGenre['0']??snapshot.complete.values.toList():snapshot.byGenre[area];
    if (items==null) throw const Failure(Problem.unavailable,'该分区已变更，请刷新分区列表');
    return [for(final hit in _RegionalSite.slice(items,page)) hit.room];
  }

  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    final term=query.trim().toLowerCase();
    if (term.isEmpty || page<1) return [];
    final direct=recognize(query);
    if (direct!=null) return page==1?[HostMatch(direct)]:[];
    final snapshot=await _snapshot(fresh:page==1);
    final matches=snapshot.complete.values.where((hit) {
      final room=hit.room;
      return room.id.value==term || snapshot.aliases[room.id.value]==term ||
          [room.name,room.title,room.group].any((s)=>s.toLowerCase().contains(term));
    }).toList();
    return _RegionalSite.slice(matches,page);
  }

  // Catalog requests are shared by playback and recording in the same room.
  // Missing metadata never delays the chat socket or drops a gift.
  final _giftTables=<String,({DateTime until,Map<String,_ShowroomGift> entries})>{};
  final _giftRequests=<String,Future<Map<String,_ShowroomGift>>>{};

  Future<Map<String,_ShowroomGift>> _gifts(String number) {
    final cache=_giftTables[number];
    if (cache!=null && cache.until.isAfter(DateTime.now())) return Future.value(cache.entries);
    return _giftRequests[number]??=_loadGifts(number).whenComplete(()=>_giftRequests.remove(number));
  }

  Future<Map<String,_ShowroomGift>> _loadGifts(String number) async {
    final result=<String,_ShowroomGift>{};
    try {
      final catalog=await data(home,'/api/live/gift_list',{'room_id':number}).timeout(const Duration(seconds:5));
      for (final group in [catalog['normal'],catalog['enquete']]) {
        for (final row in _rows(group).take(2048)) {
          final code=_str(row['gift_id']);
          if (!_digits.hasMatch(code)) continue;
          final title=_RegionalSite.bio(row['gift_name']);
          final points=_RegionalSite.natural(row['point']);
          result[code]=(name:title.length<=100?title:'',
            points:row['free']==true || points==null || points>1000000000?null:points,
            image:_asset(row['image']));
        }
      }
    } catch (_) {
      // Use the generic local gift description until metadata is available.
    }
    _giftTables.remove(number);
    if (_giftTables.length>=24) _giftTables.remove(_giftTables.keys.first);
    final entries=Map<String,_ShowroomGift>.unmodifiable(result);
    _giftTables[number]=(until:DateTime.now().add(Duration(minutes:result.isEmpty?5:30)),entries:entries);
    return entries;
  }

  Future<Json> _liveState(String number) async {
    final state=await data(home,'/api/live/live_info',{'room_id':number});
    if (_str(state['room_id'])!=number || !const {'0','1','2'}.contains(_str(state['live_status']))) {
      throw const Failure(Problem.malformed,'SHOWROOM 场次信息与房号不匹配');
    }
    return state;
  }

  @override
  Future<Room> status(Room room) async {
    final number=await _numberFor(room.id.value);
    checkOwner(room,number);
    final replies=await Future.wait([
      data(home,'/api/room/profile',{'room_id':number}),_liveState(number),
    ]);
    final profile=replies.first,live=replies.last;
    if (_str(profile['room_id'])!=number || _firstLabel([profile['main_name'],profile['room_name']]).isEmpty) {
      throw const Failure(Problem.malformed,'SHOWROOM 房间资料与房号不匹配');
    }
    final active=_str(live['live_status'])=='2';
    final current=_occurrenceNumber(live['live_id']),listed=_occurrenceNumber(profile['live_id']);
    if (active && current.isNotEmpty && listed.isNotEmpty && current!=listed) {
      throw const Failure(Problem.unavailable,'直播场次已变化，请刷新房间');
    }
    return _profile(room.id,number,{...profile,if (current.isNotEmpty) 'live_id':current},
        detail:true,live:active,notice:_limit(live)).room;
  }

  @override
  Future<StreamInfo> _resolveStreams(Room room,String level,String route) async {
    final current=await status(room);
    if (current.status!=Broadcast.live) throw const Failure(Problem.offline,'主播未开播');
    if (current.listingNotice!=null) throw const Failure(Problem.login,'该场次需在平台确认观看条件');
    final reply=await data(home,'/api/live/streaming_url',{'room_id':current.chatRoom.value,'abr_available':'1'});
    final rows=reply['streaming_url_list'];
    if (rows is! List || rows.length>64) throw const Failure(Problem.malformed,'SHOWROOM 画质列表异常');
    final options=<(int,Line)>[];
    final seen=<Uri>{};
    for (final v in rows.whereType<Json>()) {
      final kind=_str(v['type']);
      if (kind!='hls' && kind!='hls_all') continue;
      final url=_asset(v['url']);
      final q=_RegionalSite.natural(v['quality']);
      final route=_RegionalSite.natural(v['id']);
      if (url==null || q==null || route==null || !seen.add(url)) continue;
      final adaptive=kind=='hls_all';
      final name=adaptive?'自动':q>=1000?'原画':q>=200?'中画质':'低画质';
      options.add((adaptive?-1:q,Line(url,headers:headers,label:'hls',formatId:'hls',
        quality:name,qualityId:'$kind:$route:$q',routeId:'showroom.$route')));
    }
    if (options.isEmpty) throw const Failure(Problem.unavailable,'本场暂未返回可播放的公开线路');
    options.sort((a,b) {
      final order=b.$1.compareTo(a.$1);
      return order!=0?order:a.$2.qualityId!.compareTo(b.$2.qualityId!);
    });
    return _choose(current,[for(final entry in options) entry.$2],level,route);
  }
}
