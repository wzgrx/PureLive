part of 'astra_providers.dart';

typedef _AfterLive=({int viewers,int liveId});
typedef _ChzzkPage=({List<Room> rooms,_AfterLive? next});

/// The provider uses inclusive boundaries, not page numbers. Keep the history
/// under the exact directory so returning to a tab never uses another area's
/// viewer count. Replacing a feed also isolates replies from an older refresh.
final class _ChzzkFeed {
  _ChzzkFeed(this.load);
  final Future<_ChzzkPage> Function(_AfterLive?) load;
  final pages=<List<Room>>[];
  final _shown=<RoomId>{};
  final _attempted=<_AfterLive>{};
  _AfterLive? _after;
  Future<void>? _pending;
  bool _finished=false;
  final age=Stopwatch()..start();

  Future<void> _more() async {
    // Filtered entries and a repeated boundary must not terminate browsing.
    for (var hop=0;hop<4;hop++) {
      final batch=await load(_after);
      final items=[for (final room in batch.rooms) if (_shown.add(room.id)) room];
      final cursor=batch.next;
      if (cursor==null || !_attempted.add(cursor) || _attempted.length>=20) {
        _finished=true;
      } else {
        _after=cursor;
      }
      if (items.isNotEmpty) pages.add(List.unmodifiable(items));
      if (items.isNotEmpty || _finished) return;
    }
    _finished=true;
  }

  Future<List<Room>> page(int index) async {
    while (index>pages.length && !_finished) {
      final pending=_pending??=_more();
      try {
        await pending;
      } finally {
        if (identical(_pending,pending)) _pending=null;
      }
    }
    return index<=pages.length?pages[index-1]:[];
  }
}

class Chzzk extends _RegionalSite implements PagedRoomDirectory {
  Chzzk(Transport web):super(web,'chzzk','CHZZK','chzzk.naver.com');
  static const api='api.chzzk.naver.com';
  static const _types={'GAME':'游戏','ENTERTAINMENT':'娱乐','SPORTS':'体育','ETC':'其他'};
  final _feeds=<String,_ChzzkFeed>{};
  int _directoryVersion=-1;

  @override
  bool valid(String value)=>RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(value);

  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.host!=home) return null;
    final path=uri.pathSegments.where((s)=>s.isNotEmpty).toList();
    final code=switch(path) {
      ['live',final slug]=>slug,
      [final slug] || [final slug,_]=>slug,
      _=>'',
    };
    return valid(code)?code.toLowerCase():null;
  }

  static bool _edge(String host)=>_atHost(host,'akamaized.net');
  static Uri? _image(Object? raw)=>_RegionalSite.https(_str(raw).replaceAll('{type}','480'),
      (host)=>_edge(host) || _atHost(host,'pstatic.net'));

  Future<Json?> _content(String path,[Map<String,String> query=const {}]) async {
    final response=await data(api,path,query);
    final code=_number(response['code']);
    if (code==429) throw const Failure(Problem.throttled,'CHZZK 请求频繁，请稍后刷新');
    if (code==401 || code==403) throw const Failure(Problem.login,'CHZZK 要求确认观看条件');
    if (code==404) throw const Failure(Problem.unavailable,'CHZZK 频道不存在');
    final content=response['content'];
    if (code!=200 || !response.containsKey('content') || content!=null && content is! Json) {
      throw const Failure(Problem.malformed,'CHZZK 数据格式异常');
    }
    return content as Json?;
  }

  Future<Json> _required(String path,[Map<String,String> query=const {}]) async=>
      await _content(path,query)??(throw const Failure(Problem.unavailable,'平台未返回频道信息'));

  static ListingNotice? _restriction(Json info) {
    if (info['krOnlyViewing']==true || info['blindType']=='ABROAD' || info['adult']==true) {
      return ListingNotice.restricted;
    }
    if (info['paidProduct']!=null || info['paidProductId']!=null || info['watchPartyPaidProductId']!=null) {
      return ListingNotice.paid;
    }
    return null;
  }

  static String? _address(Json row) {
    final type=_str(row['categoryType']);
    final code=_firstLabel([row['categoryId'],row['liveCategory']]);
    if (type.isEmpty || code.isEmpty || type=='directory' || code.contains(',')) return null;
    final area=DirectoryArea('chzzk',code,type);
    return area.valid?area.route:null;
  }

  @override
  Future<Map<String,String>> categories() async {
    final areas={'popular':'热门直播'};
    final pictures=<String,Uri>{};
    var after=<String,String>{};
    final seen=<String>{};
    for (var i=0;i<4;i++) {
      try {
        final result=await _required('/service/v1/categories/live',{'size':'50',...after});
        final values=result['data'];
        if (values is! List || values.length>256) throw const Failure(Problem.malformed,'CHZZK 分区列表异常');
        if (values.isEmpty) break;
        var count=0;
        for (final entry in values.whereType<Json>()) {
          final route=_address(entry);
          if (route==null) continue;
          final type=_str(entry['categoryType']);
          final name=_firstLabel([entry['categoryValue'],entry['categoryId']]);
          areas.putIfAbsent(route,()=>(_types[type]??type)+' · '+name);
          _areaPicture(pictures,route,entry['posterImageUrl']);
          count++;
        }
        if (count==0) throw const Failure(Problem.malformed,'CHZZK 分区标识异常');
        final next=_map(_map(result['page'])['next']);
        after={
          for (final field in next.entries.take(12))
            if (field.key!='size' && RegExp(r'^[a-zA-Z0-9_]{1,64}$').hasMatch(field.key) &&
                (field.value is String || field.value is num) && _str(field.value).isNotEmpty &&
                _str(field.value).length<=512) field.key:_str(field.value),
        };
        if (after.isEmpty || !seen.add(jsonEncode(after))) break;
      } on Failure catch (error) {
        if (i==0 || error.kind==Problem.cancelled || error.kind==Problem.login) rethrow;
        break;
      } on FormatException {
        if (i==0) rethrow;
        break;
      }
    }
    return AreaLabels(areas,pictures);
  }

  HostMatch _host(Json owner,{Json? programme,RoomId? reference,bool? playing}) {
    final idText=_str(owner['channelId']).toLowerCase();
    final live=playing??(programme!=null || owner['openLive']==true);
    final data=programme??const <String,Object?>{};
    final channel=_map(data['channel']);
    final name=_firstLabel([channel['channelName'],owner['channelName'],idText]);
    final details=_RegionalSite.bio(owner['channelDescription']);
    final restricted=live?_restriction(data):null;
    final title=live?_firstLabel([data['liveTitle'],name]):name;
    final instant=live?_RegionalSite.civilTime(data['openDate'],utcHours:9):null;
    final room=Room(reference??RoomId(id,idText),name:name,userId:idText,title:title,
      group:_firstLabel([data['liveCategoryValue'],data['liveCategory']]),areaId:_address(data)??'',
      status:live?Broadcast.live:Broadcast.offline,started:instant,listingNotice:restricted,
      broadcastId:live?_occurrenceNumber(data['liveId']):'',
      cover:restricted==null?_image(data['liveImageUrl'])??_image(data['defaultThumbnailImageUrl']):null,
      avatar:_image(channel['channelImageUrl'])??_image(owner['channelImageUrl']),
      online:live && data['cvExposure']==true?Room.count(data['concurrentUserCount']):null,
      facts:LiveRoomFacts(channel:idText,followers:Room.count(owner['followerCount']),introduction:details));
    return HostMatch(room,description:details,followers:Room.count(owner['followerCount']));
  }

  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    final term=query.trim();
    if (term.isEmpty || page<1 || page>50001) return [];
    final direct=recognize(term);
    if (direct!=null) return page==1?[HostMatch(direct)]:[];
    final items=await _required('/service/v1/search/channels',{
      'keyword':String.fromCharCodes(term.runes.take(100)),'size':'20','offset':((page-1)*20).toString(),
    });
    if (items['data'] is! List) throw const Failure(Problem.malformed,'CHZZK 搜索列表异常');
    final results=<RoomId,HostMatch>{};
    for (final value in _rows(items['data']).take(20)) {
      final channel=_map(value['channel']);
      if (!valid(_str(channel['channelId']))) continue;
      final host=_host(channel);
      results.putIfAbsent(host.room.id,()=>host);
    }
    return results.values.toList();
  }

  @override
  RoomQuery openDirectory({String? area}) {
    final category=DirectoryArea(id,area??'popular');
    if (!category.valid) throw const Failure(Problem.malformed,'CHZZK 分区标识无效');
    return _roomCursor<_AfterLive>(this,(_,after)=>_loadPage(category,after),limit:20);
  }

  @override
  Future<List<Room>> directory(int page)=>area('popular',page);

  @override
  Future<List<Room>> area(String area,int page) async {
    if (page<1 || page>20) return [];
    final category=DirectoryArea(id,area);
    if (!category.valid) throw const Failure(Problem.malformed,'CHZZK 分区标识无效');
    final route=category.route;
    final version=_profileVersion;
    if (_directoryVersion!=version) {
      _directoryVersion=version;
      _feeds.clear();
    }
    final old=_feeds.remove(route);
    final feed=old==null || old.age.elapsed>const Duration(minutes:3) ||
        page==1 && (old.pages.isNotEmpty || old._pending==null)
        ?_ChzzkFeed((after)=>_loadPage(category,after)):old;
    if (_feeds.length>=8) _feeds.remove(_feeds.keys.first);
    _feeds[route]=feed;
    final list=await feed.page(page);
    if (_profileVersion!=version) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    return list;
  }

  static _AfterLive? _cursor(Json row) {
    final number=_RegionalSite.natural(row['liveId']);
    final viewers=_RegionalSite.natural(row['concurrentUserCount']);
    if (number==null || number==0 || viewers==null) return null;
    return (viewers:viewers,liveId:number);
  }

  Future<_ChzzkPage> _loadPage(DirectoryArea category,_AfterLive? after) async {
    final endpoint=category.type=='directory'?'/service/v1/lives':
        '/service/v2/categories/'+category.type+'/'+category.code+'/lives';
    final page=await _required(endpoint,{
      'size':'30',
      if (after!=null) ...{'concurrentUserCount':after.viewers.toString(),'liveId':after.liveId.toString()},
    });
    if (page['data'] is! List) throw const Failure(Problem.malformed,'CHZZK 直播列表异常');
    final cards=<Room>[];
    final entries=_rows(page['data']);
    Json? boundary;
    var count=0;
    for (final row in entries) {
      final channel=_map(row['channel']);
      final liveId=_RegionalSite.natural(row['liveId']);
      if (liveId==null || liveId==0 || !valid(_str(channel['channelId']))) continue;
      if (after?.liveId==liveId && count==0) continue;
      count++;
      if (count>30) break;
      boundary=row;
      if (row['adult']!=true) cards.add(_host(channel,programme:row).room);
    }
    if (entries.isNotEmpty && count==0 && after==null) throw const Failure(Problem.malformed,'CHZZK 未返回有效频道');
    final next=_map(_map(page['page'])['next']);
    final pointer=(count>30 && boundary!=null?_cursor(boundary):null)??_cursor(next);
    return (rooms:cards,next:pointer==after?null:pointer);
  }

  Future<Json?> _liveDetail(String key) async {
    final live=await _content('/service/v3.1/channels/'+key+'/live-detail');
    final channel=live?['channel'];
    if (channel!=null && _str(_map(channel)['channelId']).toLowerCase()!=key) {
      throw const Failure(Problem.malformed,'本场直播与所选频道不符');
    }
    return live;
  }

  Future<({Room room,Json live})> _readChannel(Room room) async {
    checkOwner(room,'');
    final key=room.id.value.toLowerCase();
    final owner=await _required('/service/v1/channels/'+key);
    if (_str(owner['channelId']).toLowerCase()!=key) throw const Failure(Problem.malformed,'频道身份不匹配');
    final live=await _liveDetail(key);
    if (live==null) return (room:_host(owner,reference:room.id,playing:false).room,live:const <String,Object?>{});
    final ongoing=switch(live['status']) {
      'OPEN'=>true,
      'CLOSE' || 'CLOSED'=>false,
      _=>throw const Failure(Problem.malformed,'平台暂未确认开播状态'),
    };
    final result=_host(owner,reference:room.id,playing:ongoing,programme:ongoing?live:null);
    return (room:result.room,live:live);
  }

  @override
  Future<Room> status(Room room) async=>(await _readChannel(room)).room;

  @override
  Future<StreamInfo> _resolveStreams(Room room,String level,String route) async {
    final entry=await _readChannel(room);
    if (entry.room.status==Broadcast.offline) throw const Failure(Problem.offline,'主播已下播');
    if (entry.room.listingNotice!=null) {
      throw Failure(Problem.login,entry.room.listingNotice==ListingNotice.paid?
        '本场需要平台付费观看资格':'该场直播有地区或观看条件限制');
    }
    final raw=entry.live['livePlaybackJson'];
    if (raw==null || raw=='') throw const Failure(Problem.unavailable,'本场暂无公开直播线路');
    if (raw is! String || raw.length>1048576) throw const Failure(Problem.malformed,'CHZZK 媒体信息异常');
    final items=_map(jsonDecode(raw))['media'];
    if (items is! List || items.length>16) throw const Failure(Problem.malformed,'CHZZK 线路数据异常');
    final masters=<String,Line>{};
    for (final item in items.whereType<Json>()) {
      final kind=_str(item['mediaId']);
      if (item['protocol']!='HLS' || !const {'HLS','LLHLS'}.contains(kind)) continue;
      final uri=_RegionalSite.https(item['path'],_edge);
      if (uri==null || masters.values.any((line)=>line.uri==uri)) continue;
      masters.putIfAbsent(kind,()=>Line(uri,headers:headers,label:kind.toLowerCase(),
          validity:_MediaDeadlines.of('chzzk',uri),
          quality:'自动',qualityId:'auto',routeId:kind,formatId:'hls'));
    }
    if (masters.isEmpty) throw const Failure(Problem.unavailable,'本场暂无公开 HLS 线路');
    return _adaptive(entry.room,masters.values.toList(),level,route,trusted:_edge);
  }
}
