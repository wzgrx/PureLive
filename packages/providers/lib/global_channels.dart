part of 'astra_providers.dart';

class Kick extends _DirectorySite with _PagedDirectory,_PagedSearch
    implements AreaSource,PagedHostSearch,SharedRoomSource,VariantSource {
  @override Set<Capability> get capabilities=>{...super.capabilities,Capability.chat,Capability.categories};
  Kick(Transport http):super(http,'kick','Kick','kick.com');
  static const _reserved={'about','auth','browse','categories','category','clips','community-guidelines',
    'dashboard','dmca-policy','following','legal','popout','privacy-policy','search','settings',
    'subscriptions','terms-of-service','video','videos'};
  static const _groups={'games':'游戏','irl':'生活','music':'音乐','gambling':'博彩','creative':'创作','alternative':'其他'};
  @override bool valid(String value)=>RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(value) &&
      !_reserved.contains(value.toLowerCase());
  @override String? pathId(Uri uri) {
    if (![home,'www.kick.com','m.kick.com'].contains(uri.host) || uri.userInfo.isNotEmpty || uri.hasPort) return null;
    return uri.pathSegments.where((s)=>s.isNotEmpty).singleOrNull?.toLowerCase();
  }

  @override
  Future<Map<String,String>> categories() async {
    final raw=jsonDecode(await http.read(Uri.https(home,'/api/v1/categories'),
        headers:headers,maxBytes:4194304));
    if (raw is! List || raw.length>64) throw const Failure(Problem.malformed,'Kick 主分类格式异常');
    final parents=<String,String>{};
    for (final item in raw.whereType<Json>()) {
      final slug=_str(item['slug']).toLowerCase();
      if (!RegExp(r'^[a-z0-9_-]{1,100}$').hasMatch(slug)) continue;
      parents[slug]=_firstLabel([_groups[slug],item['name'],slug]);
    }
    final result=<String,String>{};
    final pictures=<String,Uri>{};
    Failure? error;
    for (final parent in parents.entries) {
      try {
        final page=await data(home,'/api/v1/subcategories',{'category':parent.key,'page':'1','limit':'32'});
        for (final entry in _rows(page['data']).take(100)) {
          final owner=_str(_map(entry['category'])['slug']).toLowerCase();
          final key=_str(entry['slug']).toLowerCase();
          final name=_str(entry['name']);
          if (owner.isNotEmpty && owner!=parent.key || !DirectoryArea(id,key).valid || name.isEmpty) continue;
          result.putIfAbsent(key,()=>parent.value+' · '+name);
          _areaPicture(pictures,key,_map(entry['banner'])['url']);
        }
      } on Failure catch (e) {
        if (e.kind==Problem.cancelled || e.kind==Problem.login || e.kind==Problem.throttled) rethrow;
        error??=e;
      } on FormatException {
        error??=const Failure(Problem.malformed,'Kick 分类格式异常');
      }
    }
    if (result.isEmpty) throw (error??const Failure(Problem.unavailable,'未获取到 Kick 分类列表'));
    return AreaLabels(result,pictures);
  }

  @override Future<Room> resolveSharedRoom(Room candidate)=>status(candidate);
  static const _notice='Kick 已将本场直播标记为 18+。';

  // Kick's space-separated dates are UTC, even without a timezone marker.
  static DateTime? _utc(Object? raw) {
    final s=_str(raw);
    final match=RegExp(r'^(\d{4})-(\d\d)-(\d\d)[ T](\d\d):(\d\d):(\d\d)(?:\.\d+)?(?:Z|[+-]00:?00)?$').firstMatch(s);
    if (match==null) return null;
    final parts=[for (var i=1;i<=6;i++) int.parse(match[i]!)];
    final stamp=DateTime.utc(parts[0],parts[1],parts[2],parts[3],parts[4],parts[5]);
    final actual=[stamp.year,stamp.month,stamp.day,stamp.hour,stamp.minute,stamp.second];
    return stamp.year>2000 && parts.indexed.every((p)=>actual[p.$1]==p.$2)?stamp:null;
  }

  Room? _card(Json row,Json channel,{String? filter,Room? match}) {
    final code=_str(channel['slug']).toLowerCase();
    final channelId=_occurrenceNumber(channel['id']??row['channel_id']);
    final reference=_occurrenceNumber(row['channel_id']);
    if (!valid(code) || channelId.isEmpty || reference.isNotEmpty && channelId!=reference ||
        channel['is_banned']==true || row['is_live']==false) return null;
    final user=_map(channel['user']);
    final groups=_rows(row['categories']);
    final group=filter==null?groups.firstOrNull:groups.where((e)=>_str(e['slug']).toLowerCase()==filter).firstOrNull;
    if (filter!=null && group==null) return null;
    final slug=_str(group?['slug']).toLowerCase();
    final key=DirectoryArea(id,slug);
    final thumbnail=_map(row['thumbnail']);
    final author=_firstLabel([user['username'],match?.name,code]);
    final bio=_RegionalSite.bio(user['bio']);
    final hidden=row['show_view_count']==false || _str(row['show_view_count'])=='0';
    return Room(RoomId(id,code),name:author,
        title:_firstLabel([row['session_title'],row['title'],author]),userId:channelId,
        avatar:_webUrl(user['profilepic'])??_webUrl(user['profile_pic'])??_webUrl(user['profilePic'])??match?.avatar,
        cover:_webUrl(thumbnail['src'])??_webUrl(thumbnail['url'])??_webUrl(row['thumbnail']),
        group:_str(group?['name']),areaId:key.valid?key.code:'',
        online:hidden?null:Room.count(row['viewer_count']??row['viewers']),
        broadcastId:_occurrenceNumber(row['id']),started:_utc(row['start_time']??row['created_at']),
        facts:LiveRoomFacts(channel:code,anchorId:channelId,
            followers:Room.count(channel['followers_count']??channel['followersCount'])??match?.facts?.followers,
            introduction:bio.isEmpty?match?.facts?.introduction??'':bio,notice:row['is_mature']==true?_notice:''),
        status:Broadcast.live);
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);
  @override
  RoomQuery openDirectory({String? area}) {
    final requested=area==null?null:DirectoryArea(id,area);
    if (requested!=null && !requested.valid) throw const Failure(Problem.malformed,'Kick 分类无效');
    return _numberedRooms(this,(page)=>_livePage(page,requested?.code),limit:10000);
  }

  Future<RoomSearchPage> _livePage(int page,String? slug) async {
    final result=await data(home,'/stream/livestreams/en',{
      'page':page.toString(),'limit':'30','sort':'desc',if (slug!=null) 'subcategory':slug,
    });
    final raw=result['data'];
    if (raw is! List || raw.length>60 || _number(result['current_page'])!=page) {
      throw const Failure(Problem.malformed,'Kick 目录页与请求不符');
    }
    final rooms=<RoomId,Room>{};
    var usable=0;
    for (final row in _rows(raw)) {
      final channel=_map(row['channel']);
      if (row['is_live']==false || channel['is_banned']==true) continue;
      if (slug!=null && !_rows(row['categories']).any((e)=>_str(e['slug']).toLowerCase()==slug)) {
        if (valid(_str(channel['slug']).toLowerCase())) usable++;
        continue;
      }
      final card=_card(row,channel,filter:slug);
      if (card!=null) {
        usable++;
        rooms.putIfAbsent(card.id,()=>card);
      }
    }
    if (raw.isNotEmpty && usable==0) throw const Failure(Problem.malformed,'Kick 目录页与请求不符');
    if (slug!=null && usable>0 && rooms.isEmpty) {
      throw const Failure(Problem.unavailable,'分区已变更，请刷新');
    }
    final next=result['next_page_url'];
    return (rooms:rooms.values.toList(),more:raw.isNotEmpty && next is String && next.trim().isNotEmpty);
  }

  @override RoomQuery openHostSearch(String query)=>openRoomSearch(query);
  @override RoomQuery openRoomSearch(String keyword)=>_searchWindow(()=>_results(keyword));
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async=>[
    for (final room in await search(query,page))
      HostMatch(room,followers:room.facts?.followers,description:room.facts?.introduction??''),
  ];

  Future<List<Room>> _results(String query) async {
    final value=query.trim();
    final direct=recognize(value);
    if (direct!=null) return [await status(direct)];
    if (!_searchWords(value,limit:200)) return const [];
    final result=await data(home,'/api/search',{'searched_word':String.fromCharCodes(value.runes.take(50))});
    if (result['channels'] is! List) throw const Failure(Problem.malformed,'Kick 搜索数据异常');
    final matches=<RoomId,Room>{};
    for (final row in _rows(result['channels']).take(100)) {
      final key=_str(row['slug']).toLowerCase(),uid=_occurrenceNumber(row['id']);
      if (!valid(key) || uid.isEmpty || row['is_banned']==true) continue;
      final user=_map(row['user']);
      final name=_firstLabel([user['username'],key]);
      final state=row['isLive']??row['is_live'];
      final room=Room(RoomId(id,key),userId:uid,name:name,title:name,
          avatar:_webUrl(user['profilePic'])??_webUrl(user['profile_pic']),
          facts:LiveRoomFacts(channel:key,anchorId:uid,introduction:_RegionalSite.bio(user['bio']),
              followers:Room.count(row['followersCount']??row['followers_count'])),
          status:state==true?Broadcast.live:state==false?Broadcast.offline:Broadcast.unknown);
      matches.putIfAbsent(room.id,()=>room);
    }
    for (final row in _rows(_map(result['livestreams'])['tags']).take(100)) {
      final channel=_map(row['channel']);
      final key=_str(channel['slug']).toLowerCase();
      if (!valid(key)) continue;
      final old=matches[RoomId(id,key)];
      final room=_card(row,channel,match:old);
      if (room==null || old!=null && old.userId!=room.userId) continue;
      matches[room.id]=room;
    }
    return matches.values.toList();
  }

  Future<(Room,Json)> _channel(Room room) async {
    final code=room.id.value.toLowerCase();
    if (room.id.source!=id || !valid(code)) throw const Failure(Problem.malformed,'Kick 频道名无效');
    final channel=await data(home,'/api/v2/channels/'+code);
    if (channel['is_banned']==true) throw const Failure(Problem.unavailable,'频道暂停服务');
    if (channel['status']==404 || channel['status']=='404') throw const Failure(Problem.unavailable,'未找到当前直播间');
    final user=_map(channel['user']);
    final uid=_occurrenceNumber(channel['id']);
    if (uid.isEmpty || user.isEmpty || _str(channel['slug']).toLowerCase()!=code ||
        room.userId.isNotEmpty && room.userId!=uid || !channel.containsKey('livestream')) {
      throw const Failure(Problem.malformed,'Kick 频道信息不匹配');
    }
    final live=channel['livestream'];
    if (live==null || _map(live)['is_live']==false) {
      final nick=_firstLabel([user['username'],if (!room.lookupHint) room.name,code]);
      return (Room(room.id,name:nick,title:nick,
          cover:_webUrl(_map(channel['offline_banner_image'])['src'])??_webUrl(_map(channel['banner_image'])['url']),
          avatar:_webUrl(user['profile_pic'])??_webUrl(user['profilePic'])??room.avatar,
          userId:uid,status:Broadcast.offline,facts:LiveRoomFacts(channel:code,anchorId:uid,
              followers:Room.count(channel['followers_count']),introduction:_RegionalSite.bio(user['bio']))),channel);
    }
    if (live is! Json || live['is_live']!=true) throw const Failure(Problem.malformed,'Kick 场次资料异常');
    final resolved=_card(live,channel);
    if (resolved==null || resolved.liveOccurrence.isEmpty) {
      throw const Failure(Problem.malformed,'Kick 场次资料异常');
    }
    return (resolved,channel);
  }

  @override Future<Room> status(Room room) async=>(await _channel(room)).$1;
  @override Future<StreamInfo> detail(Room room)=>_play(room,'');
  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,
      required String codec})=>_play(room,level);

  static bool _media(Uri url)=>url.scheme=='https' && url.userInfo.isEmpty && !url.hasFragment &&
      url.port==443 && url.host.endsWith('.live-video.net') && url.path.toLowerCase().endsWith('.m3u8');

  Future<StreamInfo> _play(Room room,String requested) async {
    final (current,channel)=await _channel(room);
    if (current.status==Broadcast.offline) throw const Failure(Problem.offline,'主播已下播');
    if (requested.isNotEmpty && room.liveOccurrence.isNotEmpty && current.liveOccurrence!=room.liveOccurrence) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    final url=_webUrl(channel['playback_url']);
    if (url==null || !_media(url)) throw const Failure(Problem.unavailable,'未提供可用的播放列表');
    final master=Line(url,label:'hls',quality:'自动',qualityId:'auto',formatId:'hls',routeId:url.host,
        headers:{...headers,'Origin':'https://'+home,'Referer':'https://'+home+'/'+current.id.value+'/'},
        validity:MediaValidity(DateTime.now().toUtc().add(const Duration(minutes:2))));
    final variants=await _readRenditions(http,master,allowed:_media);
    final tiers=<String,_HlsChoice>{};
    for (final v in variants) {
      if (v.audio || v.height==0 || v.width==0) continue;
      final label=v.videoName.startsWith(v.height.toString()+'p')?v.videoName:
          v.height.toString()+'p'+(v.fps>=50?v.fps.toString():'');
      final other=tiers[label];
      if (other==null || other.bps<v.bps) tiers[label]=v;
    }
    final order=tiers.entries.toList()..sort((a,b) {
      final first=a.value,second=b.value;
      return first.height==second.height?second.bps.compareTo(first.bps):second.height.compareTo(first.height);
    });
    final options=<String,List<Line>>{
      for (final entry in order)
        entry.key:[entry.value.line(master,site:id,name:entry.key,key:entry.key)],
      'auto':[master],
    };
    if (requested.isNotEmpty && !options.containsKey(requested)) {
      throw const Failure(Problem.unavailable,'所选画质已失效，请重新选择');
    }
    return StreamInfo.renditions(current,options,requested.isEmpty?'auto':requested);
  }
}

class TwitCasting extends _DirectorySite with _PagedDirectory,_PagedSearch implements AreaSource {
  @override Set<Capability> get capabilities=>{...super.capabilities,Capability.chat,Capability.categories};
  TwitCasting(Transport http):super(http,'twitcasting','TwitCasting','twitcasting.tv');
  static const _reserved={'search','help','login','logout','settings','signup','register',
    'terms','privacy','about','index','show','categories'};
  @override bool valid(String value)=>RegExp(r'^(?:(?:c|g|f|ig):)?[a-zA-Z0-9_]{1,64}$').hasMatch(value)
      && !_reserved.contains(value.toLowerCase());
  @override String? pathId(Uri uri) {
    if (![home,'www.twitcasting.tv'].contains(uri.host) || uri.userInfo.isNotEmpty) return null;
    final path=uri.pathSegments.where((segment)=>segment.isNotEmpty).toList();
    if (path.length==3 && path[1]=='movie' && _occurrenceNumber(path[2]).isNotEmpty) return path.first.toLowerCase();
    return path.singleOrNull?.toLowerCase();
  }

  final _labels=<String,String>{};
  @override Map<String,String> get headers=>{...super.headers,'Origin':'https://'+home};
  static final _anchors=RegExp(r'<a\s+([^>]{1,4096})>([\s\S]{1,2048}?)</a\s*>',caseSensitive:false);
  static final _attrs=RegExp(r'''(?:^|\s)(class|data-channel|href)\s*=\s*(?:"([^"]*)"|'([^']*)')''',caseSensitive:false);

  @override
  Future<Map<String,String>> categories() async {
    final page=await http.read(Uri.https(home,'/'),headers:headers,maxBytes:4194304);
    final result=<String,String>{};
    for (final link in _anchors.allMatches(page)) {
      final attr={for (final field in _attrs.allMatches(link[1]!))
        field[1]!.toLowerCase():field[2]??field[3]??''};
      if (!(attr['class']??'').split(RegExp(r'\s+')).contains('tw-top-tab-item')) continue;
      final code=attr['data-channel']??'';
      final name=_htmlChatText(link[2]);
      if (DirectoryArea(id,code).valid && name.isNotEmpty && name.length<=100) result[code]=name;
      if (result.length>=100) break;
    }
    if (result.isEmpty) throw const Failure(Problem.malformed,'TwitCasting 未返回公开分类');
    _labels..clear()..addAll(result);
    return result;
  }

  static DateTime? _started(String? raw) {
    if (raw==null) return null;
    final m=RegExp(r'^[A-Za-z]{3}, (\d{1,2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) ([+-])(\d{2})(\d{2})$')
        .firstMatch(raw.trim());
    if (m==null) return null;
    const months=['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    final month=months.indexOf(m[2]!)+1;
    int field(int index)=>int.parse(m[index]!);
    final stamp=DateTime.utc(field(3),month,field(1),field(4),field(5),field(6));
    if (month==0 || stamp.month!=month || stamp.day!=field(1) || stamp.hour!=field(4) ||
        stamp.minute!=field(5) || stamp.second!=field(6) || field(8)>23 || field(9)>59) return null;
    final zone=Duration(minutes:(field(8)*60+field(9))*(m[7]=='-'?-1:1));
    final utc=stamp.subtract(zone);
    return utc.millisecondsSinceEpoch>0?utc:null;
  }

  (String,String)? _channelOf(String? movie,String? profile) {
    if (movie==null || profile==null) return null;
    try {
      final a=Uri.parse(movie),b=Uri.parse(profile);
      if ([a,b].any((uri)=>uri.hasAuthority || uri.hasScheme || uri.hasQuery || uri.hasFragment)) return null;
      final channel=b.pathSegments.singleOrNull?.toLowerCase();
      final path=a.pathSegments;
      if (channel==null || !valid(channel) || path.length!=3 || path[1]!='movie' ||
          path.first.toLowerCase()!=channel || _occurrenceNumber(path.last).isEmpty) return null;
      return (channel,path.last);
    } on FormatException { return null; }
  }

  Future<List<Room>> _liveMatches(String term) async {
    final url=Uri(scheme:'https',host:'search.twitcasting.tv',
        pathSegments:['search','text',term],queryParameters:{'hl':'en'});
    final doc=htmlParser.parse(await http.read(url,headers:headers,maxBytes:4194304));
    final elements=doc.querySelector('#tw-search-result-live')?.querySelectorAll('.tw-search-result-row');
    if (elements==null || elements.length>50) {
      throw const Failure(Problem.malformed,'TwitCasting 搜索页面格式异常');
    }
    final matches=<RoomId,Room>{};
    var broken=0;
    for (final row in elements) {
      final badges=row.querySelectorAll('.tw-movie-thumbnail2-badge');
      final playable=row.querySelector('.tw-movie-thumbnail2-image-wrapper[data-can-play="true"]')!=null;
      if (playable && !badges.any((e)=>e.attributes['data-status']=='live')) continue;
      final user=row.querySelector('.tw-search-result-row-user-name');
      final identity=_channelOf(row.querySelector('a.tw-movie-thumbnail2')?.attributes['href'],
          user?.querySelector('.usertext a')?.attributes['href']);
      if (identity==null) { broken++; continue; }
      final (channel,show)=identity;
      final key=RoomId(id,channel);
      matches.putIfAbsent(key,()=>Room(key,userId:channel,broadcastId:show,
        name:_firstLabel([user?.querySelector('.username')?.text,channel]),
        title:_str(row.querySelector('.tw-movie-thumbnail-title')?.text),
        status:Broadcast.live,listingNotice:playable?null:ListingNotice.restricted,
        cover:playable?_webUrl(row.querySelector('.tw-movie-thumbnail2-image')?.attributes['src']):null,
        avatar:_webUrl(row.querySelector('.userimage32 img')?.attributes['src']),
        started:_started(row.querySelector('time.tw-movie-thumbnail-date')?.attributes['datetime'])));
    }
    if (broken>0 && broken==elements.length) {
      throw const Failure(Problem.malformed,'TwitCasting 搜索结果与频道不匹配');
    }
    return matches.values.toList();
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final direct=recognize(keyword);
    if (direct!=null) return _searchWindow(() async=>[await status(direct)]);
    if (keyword=='.' || keyword=='..' || !_searchWords(keyword)) return (_) async=>_noHits;
    return _searchWindow(()=>_liveMatches(keyword));
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);
  @override Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);

  @override
  RoomQuery openDirectory({String? area}) {
    if (area==null) return _searchWindow(()=>_catalogue(''));
    final tab=DirectoryArea(id,area);
    if (!tab.valid) throw const Failure(Problem.malformed,'TwitCasting 分类无效');
    return _searchWindow(()=>_catalogue(tab.code));
  }

  Future<List<Room>> _catalogue(String key) async {
    final raw=await data('frontendapi.twitcasting.tv','/top/category',{'id':key,'count':'60'});
    final rows=raw['movies'];
    if (rows is! List || rows.length>60) throw const Failure(Problem.malformed,'TwitCasting 目录异常');
    final cards=<RoomId,Room>{};
    final now=DateTime.now();
    var usable=0;
    for (final movie in _rows(rows)) {
      if (const ['is_live','is_group','is_deleted','is_locked'].any((k)=>movie[k] is! bool)) continue;
      if (movie['is_live']!=true || movie['is_group']==true || movie['is_deleted']==true) {
        usable++;
        continue;
      }
      final code=_str(movie['user_id']).toLowerCase();
      final movieId=_occurrenceNumber(movie['id']);
      final path=_str(movie['live_url']);
      final count=Room.count(movie['current_viewer_count']);
      if (!valid(code) || movieId.isEmpty || count==null ||
          path.replaceFirst(RegExp(r'^/'),'').toLowerCase()!='$code/movie/$movieId') continue;
      usable++;
      final elapsed=Room.count(movie['elapsed_time']);
      final address=RoomId(id,code);
      final locked=movie['is_locked']==true;
      cards.putIfAbsent(address,()=>Room(address,name:_firstLabel([movie['user_name'],code]),userId:code,
        title:_firstLabel([movie['telop'],movie['title'],code]),cover:locked?null:_webUrl(movie['thumbnail_url']),
        avatar:_webUrl(movie['user_icon_url']),status:Broadcast.live,broadcastId:movieId,
        areaId:key,group:_labels[key]??'',listingNotice:locked?ListingNotice.password:null,
        online:count,facts:_sessionTotals(code,movie['total_viewer_count']),
        started:elapsed!=null && elapsed<2592000?now.subtract(Duration(seconds:elapsed)):null));
    }
    if (rows.isNotEmpty && usable==0) throw const Failure(Problem.malformed,'TwitCasting 目录异常');
    return cards.values.toList();
  }

  void _checkChannel(RoomId ref) {
    if (ref.source!=id || !valid(ref.value)) throw const Failure(Problem.malformed,'TwitCasting 频道名无效');
  }

  Future<({Json streams,String show,bool live,bool restricted})> _server(RoomId ref) async {
    _checkChannel(ref);
    final root=await data(home,'/streamserver.php',{'target':ref.value.toLowerCase(),'mode':'client','player':'pc_web'});
    if (root.isEmpty) throw const Failure(Problem.unavailable,'未找到当前直播间');
    final movie=_map(root['movie']);
    final live=movie['live'];
    if (live is! bool) throw const Failure(Problem.malformed,'TwitCasting 节目信息异常');
    final show=_occurrenceNumber(movie['id']);
    final restricted=movie['is_locked']==true || movie['locked']==true || movie['is_group']==true;
    return (show:show,live:live,restricted:restricted,streams:_map(_map(root['tc-hls'])['streams']));
  }

  @override
  Future<Room> status(Room room) async {
    final current=await _server(room.id);
    final channel=room.id.value.toLowerCase();
    if (room.lookupHint && current.live && !current.restricted) {
      try {
        final page=await _channelPage(room.id);
        final same=page.broadcastId==current.show && current.show.isNotEmpty;
        return Room(room.id,name:page.name,title:same?page.title:page.name,avatar:page.avatar,
            userId:channel,status:Broadcast.live,broadcastId:current.show,cover:same?page.cover:null,
            group:same?page.group:'',areaId:same?page.areaId:'',started:same?page.started:null);
      } on Failure catch (error) {
        if (error.kind!=Problem.login) rethrow;
        return Room(room.id,name:channel,title:channel,userId:channel,status:Broadcast.live,
            broadcastId:current.show,listingNotice:ListingNotice.password);
      }
    }
    final same=current.live && current.show.isNotEmpty && current.show==room.liveOccurrence;
    return Room(room.id,name:room.lookupHint?channel:room.name,userId:channel,
        title:same?room.title:channel,avatar:room.avatar,cover:same && !current.restricted?room.cover:null,
        areaId:same?room.areaId:'',group:same?room.group:'',started:same?room.started:null,
        status:current.live?Broadcast.live:Broadcast.offline,broadcastId:current.live?current.show:'',
        listingNotice:current.restricted?ListingNotice.restricted:same?room.listingNotice:null);
  }

  // The channel page has the presenter and genre. Its movie can be older
  // than the streamserver reply, so never derive a live state from HTML.
  Future<Room> _channelPage(RoomId ref) async {
    _checkChannel(ref);
    final channel=ref.value.toLowerCase();
    final body=await http.read(Uri.https(home,'/'+channel),headers:headers,maxBytes:4194304);
    if (body.trim().isEmpty) throw const Failure(Problem.unavailable,'未找到当前直播间');
    if (body.contains('Enter the secret word to access')) {
      throw const Failure(Problem.login,'当前场次限制观看');
    }
    final doc=htmlParser.parse(body);
    final creator=doc.querySelectorAll('meta[name="twitter:creator"]').singleOrNull;
    final header=doc.querySelector('.tw-user-header');
    if (_str(creator?.attributes['content']).toLowerCase()!=channel ||
        _str(header?.attributes['data-user-id']).toLowerCase()!=channel) {
      throw const Failure(Problem.malformed,'TwitCasting 频道资料不匹配');
    }
    final category=doc.querySelector('.category-label');
    String genre='';
    try {
      final href=Uri.tryParse(category?.attributes['href']??'');
      final code=href?.queryParametersAll['genre']?.singleOrNull??'';
      if (code.isNotEmpty && DirectoryArea(id,code).valid) genre=code;
    } on FormatException { /* No reliable category on this page. */ }
    final description=doc.querySelector('.tw-player-page-title-description');
    final title=description?.nodes.where((node)=>node.nodeType==3).map((node)=>node.text).join(' ').trim();
    final name=_firstLabel([doc.querySelector('.tw-user-nav2-name')?.text,channel]);
    final show=_occurrenceNumber(doc.querySelector('[data-movie-id]')?.attributes['data-movie-id']);
    final timer=doc.querySelector('#updatetimer.tw-player-duration-time');
    return Room(ref,userId:channel,name:name,broadcastId:show,
        title:_firstLabel([title,doc.querySelector('meta[name="twitter:title"]')?.attributes['content'],name]),
        group:genre.isEmpty?'':_str(category?.text),areaId:genre,
        cover:_webUrl(doc.querySelector('meta[property="og:image"]')?.attributes['content']),
        avatar:_webUrl(doc.querySelector('.tw-user-nav2-icon img')?.attributes['src']),
        started:_time(timer?.attributes['data-started-at']));
  }

  Future<(Room,Json)> _liveMovie(RoomId ref) async {
    final page=await _channelPage(ref);
    final movie=await _server(ref);
    if (!movie.live) throw const Failure(Problem.offline,'主播已下播');
    if (movie.restricted) throw const Failure(Problem.login,'当前场次限制观看');
    if (movie.show.isEmpty) throw const Failure(Problem.malformed,'TwitCasting 节目信息异常');
    final same=page.broadcastId==movie.show;
    final room=Room(ref,userId:page.userId,name:page.name,avatar:page.avatar,
        title:same?page.title:page.name,cover:same?page.cover:null,
        started:same?page.started:null,areaId:same?page.areaId:'',group:same?page.group:'',
        broadcastId:movie.show,status:Broadcast.live);
    return (room,movie.streams);
  }

  static final _playlist=RegExp(r'^/tc\.livehls/v1/streams/([1-9]\d{0,31})/hls/[0-9]+\.[0-9]+/media\.m3u8$');
  @override
  Future<StreamInfo> detail(Room room) async {
    final (current,variants)=await _liveMovie(room.id);
    final lines=<Line>[];
    const names={'high':'高清','medium':'标清','low':'流畅'};
    for (final pair in names.entries) {
      final uri=_webUrl(variants[pair.key]);
      if (uri==null || uri.scheme!='https' || uri.port!=443 || uri.hasFragment || uri.userInfo.isNotEmpty ||
          !(uri.host==home || uri.host.endsWith('.'+home)) ||
          _playlist.firstMatch(uri.path)?[1]!=current.liveOccurrence) continue;
      lines.add(Line(uri,label:'hls',formatId:'hls',routeId:'tc-hls',headers:headers,
          quality:pair.value,qualityId:pair.key,qualityAliases:['HLS '+pair.key]));
    }
    if (lines.isEmpty) throw const Failure(Problem.unavailable,'未取得公开线路');
    return StreamInfo(current,lines);
  }
}
