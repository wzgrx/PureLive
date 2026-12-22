part of 'astra_providers.dart';

class Picarto extends _RegionalSite with _PagedDirectory, _PagedSearch, _PresenterSearch {
  Picarto(Transport web):super(web,'picarto','Picarto','picarto.tv');
  static const _api='ptvintern.picarto.tv';
  static const _reserved={'explore','search','settings','login','signup','register',
    'password','terms','privacy','help','about','videos','communities','subscriptions',
    'following','shop','commissions'};
  static final _name=RegExp(r'^[a-zA-Z0-9_]{1,50}$');
  @override
  bool valid(String value)=>_name.hasMatch(value) && !_reserved.contains(value.toLowerCase());

  @override
  String? pathId(Uri uri) {
    if (uri.userInfo.isNotEmpty || !const {'picarto.tv','www.picarto.tv'}.contains(uri.host)) return null;
    final parts=uri.pathSegments.toList();
    if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
    return parts.singleOrNull;
  }

  @override
  Map<String,String> get headers=>{...super.headers,'Origin':'https://picarto.tv'};

  @override
  Future<Map<String,String>> categories() async {
    final reply=await data(_api,'/api/languages-categories');
    final items=reply['categories'];
    if (items is! List || items.length>200) throw const Failure(Problem.malformed,'Picarto 分区列表异常');
    final categories={'live':'公开直播'};
    for (final item in items.whereType<Json>()) {
      final code=_RegionalSite.natural(item['id']);
      final name=_str(item['label']);
      if (code==null || code==0 || name.isEmpty || name.length>100) continue;
      categories.putIfAbsent(code.toString(),()=>name);
    }
    return categories;
  }

  Room? _host(Json row,{Uri? thumbnail,DateTime? started}) {
    final name=_str(row['name']);
    final number=_RegionalSite.natural(row['id']);
    if (!valid(name) || number==null || number<=0 || row['online'] is! bool) return null;
    final live=row['online']==true;
    final limited=row['private']==true || row['adult']==true;
    final topics=_rows(row['categories']);
    final description=_RegionalSite.bio(_firstLabel([row['bio'],row['description'],
        _rows(row['descriptions']).take(24).map((v)=>_str(v['body'])).join('\n\n')]));
    final title=_str(row['title']);
    final followers=Room.count(row['followers_count']??row['follower_count']??row['followers']);
    return Room(RoomId(id,name),name:name,title:title.isEmpty || title=='My Channel Title'?name:title,
      status:live?Broadcast.live:Broadcast.offline,started:live?started:null,userId:number.toString(),
      cover:limited?null:thumbnail??_webUrl(row['image_thumbnail'])??_webUrl(_map(row['thumbnails'])['web']),
      avatar:_webUrl(row['avatar']),group:topics.map((v)=>_firstLabel([v['name'],v['label']]))
        .where((v)=>v.isNotEmpty).join(' / '),
      areaId:topics.isEmpty?'':_RegionalSite.natural(topics.first['id'])?.toString()??'',
      online:live?Room.count(row['viewers']):null,listingNotice:limited?ListingNotice.restricted:null,
      facts:LiveRoomFacts(channel:name,introduction:description,followers:followers,
        totalViewers:live?Room.count(row['total_views']):null));
  }

  @override
  RoomQuery openDirectory({String? area})=>
      _numberedRooms(this,(page)=>_explore(area??'live',page),limit:200);

  @override
  Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  @override
  Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);

  Future<RoomSearchPage> _explore(String area,int page) async {
    final filter=area!='live';
    if (filter && (_RegionalSite.natural(area)??0)<1) throw const Failure(Problem.malformed,'无效的 Picarto 分区');
    final response=await data(_api,'/api/explore',{
      'first':'30','page':page.toString(),'filter_params[adult]':'false',
      'order_by[field]':'viewers','order_by[order]':'DESC','type':'stream',
      if (filter) 'filter_params[languages]':'',
      if (filter) 'filter_params[categories]':area+': true',
    });
    final cells=response['data'];
    final last=_RegionalSite.natural(response['last_page']);
    if (cells is! List || cells.length>30 || _number(response['current_page'])!=page ||
        _number(response['per_page'])!=30 || last==null || last==0 || last<page && cells.isNotEmpty) {
      throw const Failure(Problem.malformed,'Picarto 目录页与请求不符');
    }
    final results=<RoomId,Room>{};
    for (final item in cells.whereType<Json>()) {
      if (item['adult']!=false || item['online']!=true) continue;
      if (filter && !_rows(item['categories']).any((row)=>_str(row['id'])==area)) continue;
      final host=_host(item);
      if (host!=null) results.putIfAbsent(host.id,()=>host);
    }
    // A page can contain only filtered cards while the next page is public.
    return (rooms:results.values.toList(),more:page<last);
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final term=keyword.trim();
    final direct=recognize(term);
    return _numberedRooms(this,(page) async {
      if (term.isEmpty) return _noHits;
      if (direct!=null) return (rooms:[direct],more:false);
      return _publicArtists(term,page);
    },limit:200);
  }

  Future<RoomSearchPage> _publicArtists(String term,int page) async {
    final root=await data(_api,'/api/search',{'type':'searchProfiles','tag_search':'false',
      'first':'30','page':page.toString(),'q':String.fromCharCodes(term.runes.take(100))});
    final rows=_map(root['searchProfiles'])['data'];
    if (rows is! List || rows.length>30) throw const Failure(Problem.malformed,'Picarto 搜索结果格式异常');
    final results=<RoomId,Room>{};
    for (final row in rows.whereType<Json>()) {
      if (row['adult']==true || row['private']==true) continue;
      final artist=_host(row);
      if (artist!=null) results.putIfAbsent(artist.id,()=>artist);
    }
    // searchProfiles.count varies by page. Only an empty raw page is final.
    // Do not turn a hidden or invalid profile into a direct room suggestion.
    if (rows.isEmpty && page==1 && valid(term)) return (rooms:[stub(term)],more:false);
    return (rooms:results.values.toList(),more:rows.isNotEmpty);
  }

  Future<DateTime?> _startFor(String name) async {
    try {
      final reply=await data('api.picarto.tv','/api/v1/channel/name/'+name).timeout(const Duration(seconds:3));
      if (reply['online']==true && _str(reply['name']).toLowerCase()==name.toLowerCase()) {
        return _RegionalSite.civilTime(reply['last_live']);
      }
    } on Failure catch (error) {
      if (error.kind==Problem.cancelled) rethrow;
    } on Exception {
      // Optional stream age must not block a public channel.
    }
    return null;
  }

  Future<({Room room,Uri? master})> _lookup(Room room,{bool play=false}) async {
    checkOwner(room,'');
    final info=await data(_api,'/api/channel/detail/'+room.id.value);
    final channel=_map(info['channel']);
    if (info.containsKey('channel') && info['channel']==null) {
      throw const Failure(Problem.unavailable,'Picarto 频道不存在');
    }
    if (channel['private'] is! bool || channel['online'] is! bool ||
        _str(channel['name']).toLowerCase()!=room.id.value.toLowerCase()) {
      throw const Failure(Problem.malformed,'Picarto 频道信息不匹配');
    }
    final number=_str(channel['id']);
    checkOwner(room,number);
    final streams=_map(info['getMultiStreams'])['streams'];
    final own=streams is List && streams.length<=100?streams.whereType<Json>()
        .where((s)=>_str(s['channelId'])==number).singleOrNull:null;
    Uri? master;
    if (play) {
      if (channel['online']!=true) throw const Failure(Problem.offline,'主播已下播');
      if (channel['private']!=false || channel['adult']==true) {
        throw const Failure(Problem.login,'请在平台确认观看条件');
      }
      final edge=_str(_map(info['getLoadBalancerUrl'])['origin']);
      final stream=_str(own?['stream_name']);
      if (edge.length>63 || !RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(edge) ||
          !RegExp(r'^[A-Za-z0-9_+-]{1,150}$').hasMatch(stream)) {
        throw const Failure(Problem.unavailable,'当前画面尚无独立的公开线路');
      }
      master=Uri.https(edge+'.picarto.tv','/stream/hls/'+stream+'/index.m3u8');
    }
    final profile=_host(channel,thumbnail:_webUrl(own?['thumbnail_image']),
        started:play?await _startFor(room.id.value):null);
    if (profile==null) throw const Failure(Problem.malformed,'Picarto 主播信息缺失');
    return (room:profile,master:master);
  }

  @override
  Future<Room> status(Room room) async=>(await _lookup(room)).room;

  @override
  Future<StreamInfo> _resolveStreams(Room room,String level,String route) async {
    final entry=await _lookup(room,play:true);
    final master=Line(entry.master!,quality:'自动',qualityId:'auto',formatId:'hls',
      routeId:'picarto',headers:headers,label:'hls');
    return _adaptive(entry.room,[master],level,route,trusted:(host)=>_atHost(host,home));
  }
}
