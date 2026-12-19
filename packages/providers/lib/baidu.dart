part of 'astra_providers.dart';

final class _BaiduCatalog extends BaiduLive implements ChannelLabels {
  _BaiduCatalog(Transport web,String suffix,BaiduDirectory? visitor):super._(web,suffix,visitor);
  @override String? channelLabel(String code)=>_channels[code]?.$1;
  @override
  Set<Capability> get capabilities=>{...super.capabilities,Capability.categories};
  @override
  Future<Map<String,String>> categories() async {
    if (feedSuffix.isEmpty) return (await _publicChannel('rec')).labels;
    return {for (final item in _channels.entries)item.key:item.value.$1};
  }
  @override
  Future<List<Room>> area(String area,int page) async {
    if (feedSuffix.isNotEmpty && !_channels.containsKey(area)) throw const Failure(Problem.unavailable,'百度直播频道已变化，请刷新分区');
    return _directoryRooms(area,page);
  }
}

class BaiduLive extends _DirectorySite with _PagedDirectory,_PagedSearch implements SharedRoomSource,RecoverySource,LiveCheckSource {
  factory BaiduLive(Transport web,{String feedSuffix=const String.fromEnvironment('BAIDU_LIVE_FEED_SUFFIX'),
      BaiduDirectory? visitor})=>feedSuffix.isEmpty && visitor==null?
      BaiduLive._(web,feedSuffix,null):_BaiduCatalog(web,feedSuffix,visitor);

  BaiduLive._(Transport web,this.feedSuffix,this.visitor):super(web,'baidulive','百度直播','live.baidu.com');
  final BaiduDirectory? visitor;
  bool get _hasDirectory=>feedSuffix.isNotEmpty || visitor!=null;

  static const _defaultTabs=<String,(String,int)>{
    'rec':('推荐',570),'shopping':('购物',574),'finance':('财经',611),
    'health':('健康',612),'education':('教育',613),'news':('新闻',575),'leisure':('休闲',616),
  };
  Map<String,(String,int)> _channels=_defaultTabs;
  Set<String> _visibleChannels=const {'rec'};
  int _catalogVersion=0;
  int _readOrder=0;
  final _recent=<RoomId,({Room room,int order,DateTime at,DateTime? counted,String occurrence})>{};

  // Cache only bounded, public card data. Never use a feed playback URL as
  // a room's recording or let a previous show supply a stale audience.
  void _remember(Room room,int order,{DateTime? counted,String priorShow=''}) {
    if ((_recent[room.id]?.order??0)>order) return;
    _recent.remove(room.id);
    if (_recent.length>=256) _recent.remove(_recent.keys.first);
    final now=DateTime.now();
    _recent[room.id]=(room:room,order:order,at:now,counted:room.online==null?null:counted??now,
        occurrence:room.broadcastId.isEmpty?priorShow:room.broadcastId);
  }

  Room? _known(RoomId key,String owner) {
    final entry=_recent[key];
    if (entry==null) return null;
    final age=DateTime.now().difference(entry.at);
    if (age.isNegative || age>=const Duration(minutes:2) ||
        owner.isNotEmpty && entry.room.userId.isNotEmpty && entry.room.userId!=owner) return null;
    return entry.room;
  }

  void _updateChannels(Json response) {
    final info=_map(_map(response['data'])['tab']);
    if (_str(info['inner_errno'])!='0') return;
    final sections=<String,(String,int)>{};
    for (final item in _rows(info['items']).take(120)) {
      final code=_str(item['type']).toLowerCase(),name=_str(item['name']);
      final channel=_number(item['channel_id']);
      if (!DirectoryArea(id,code).valid || channel<=0 || name.isEmpty || name.length>80) continue;
      sections.putIfAbsent(code,()=>(name,channel));
    }
    if (sections.isNotEmpty) _channels=sections;
  }

  // The room endpoint and share links operate independently of feed configuration.
  final String feedSuffix;
  final _device = 'pc-' + DateTime.now().microsecondsSinceEpoch.toRadixString(36) + 'purelive';

  @override
  Set<Capability> get capabilities => {
    Capability.search, Capability.playback, Capability.chat, if (_hasDirectory) Capability.directory,
  };

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{5,19}$').hasMatch(value);
  @override
  String? pathId(Uri uri) {
    if (uri.host!=home || uri.userInfo.isNotEmpty || uri.hasFragment || uri.hasPort) return null;
    final pieces=uri.pathSegments.where((s)=>s.isNotEmpty).toList();
    final ids=uri.queryParametersAll['room_id'];
    if (ids!=null && ids.length!=1) return null;
    if (pieces case ['m','room',final key]) {
      return valid(key) && (ids==null || ids.single==key)?key:null;
    }
    final desktop=pieces.join('/')=='m/media/pclive/pchome/live.html';
    final mobile=pieces.length==6 && pieces.take(5).join('/')=='m/media/multipage/liveshow/index' &&
        RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(pieces.last);
    if ((!desktop && !mobile) || ids==null || !valid(ids.single)) return null;
    return ids.single;
  }

  @override
  Future<Room> resolveSharedRoom(Room candidate) async {
    // All supported public links carry the room number. Room entry resolves
    // its current state, so importing a link needs no extra room command.
    if (candidate.id.source!=id || !valid(candidate.id.value)) {
      throw const Failure(Problem.malformed,'房间标识无效');
    }
    return candidate;
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final text=keyword.trim();
    final direct=recognize(text)??(valid(text)?stub(text):null);
    if (direct!=null) {
      final lookup=_searchWindow(() async {
        try {
          final result=await _lookup(direct);
          return result==null?const <Room>[]:[result.$1];
        } on Failure catch (failure) {
          if (failure.httpStatus==404 || failure.httpStatus==410) return const <Room>[];
          rethrow;
        }
      });
      return (page)=>page==1?lookup(1):Future.value(_noHits);
    }
    if (!_searchWords(text,limit:200)) return (_) async=>_noHits;
    if (!_hasDirectory) {
      return (_) async=>throw const Failure(Problem.unsupported,'请粘贴百度直播链接或输入房间号');
    }
    return _directoryQuery(needle:text.toLowerCase());
  }

  // Display tags such as 国内 are more specific than the 新闻 channel.
  // Keep the channel code for navigation. A tag is not itself a route.
  String _areaFor(String origin,String label) {
    if (origin.isNotEmpty && origin!='rec') return origin;
    if (label.isEmpty || !_hasDirectory) return origin;
    final matches=_channels.entries.where((e)=>e.value.$1==label &&
        (feedSuffix.isNotEmpty || _visibleChannels.contains(e.key))).take(2).toList();
    return matches.length==1?matches.single.key:origin;
  }

  @override Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  @override
  RoomQuery openDirectory({String? area})=>_directoryQuery(area:area);

  static bool _matchesTags(Json row,String needle) {
    // Retain secondary labels only while filtering the current response.
    // They should not become a saved channel name or a permanent note.
    for (final text in [row['live_tag'],_map(row['left_label'])['text'],row['feed_tag']]) {
      if (text is String && text.length<=8192 && text.toLowerCase().contains(needle)) return true;
    }
    return false;
  }

  // One isolated page per active channel. The directory, category picker
  // and keyword search share a pending read without sharing their positions.
  final _openPages=<(int,String),Future<({List<Json> cards,Map<String,String> labels,int order})>>{};

  Future<({List<Json> cards,Map<String,String> labels,int order})> _publicChannel(String key) {
    final visit=(_profileVersion,key);
    final current=_openPages[visit];
    if (current!=null) return current;
    if (_openPages.length>=2) {
      throw const Failure(Problem.throttled,'访客页面正在加载，请稍后重试');
    }
    return _openPages[visit]=_visitChannel(key,visit.$1).whenComplete(() { _openPages.remove(visit); });
  }

  Future<({List<Json> cards,Map<String,String> labels,int order})> _visitChannel(String key,int profile) async {
    final guest=visitor;
    if (guest==null) throw const Failure(Problem.unsupported,'请通过搜索打开百度直播房间');
    final order=++_readOrder;
    final data=await guest.publicBaidu(key);
    if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    if (data['site']!=id || data['kind']!='catalog' || data['category']!=key || data['tab']!=key) {
      throw const Failure(Problem.unavailable,'百度直播频道已变化，请刷新分区');
    }
    final list=data['rooms'];
    if (list is! List || list.length>80) throw const Failure(Problem.malformed,'频道未返回房间列表');
    final cards=_rows(list);
    if (cards.length!=list.length || cards.isEmpty && data['empty']!=true) {
      throw const Failure(Problem.unavailable,'当前网页没有可用的公开内容');
    }
    final labels=<String,String>{};
    // Never use item.selected as proof of the feed's channel. The news
    // and shopping pages both have rec marked selected in S01.
    final visible=<String,(String,int)>{};
    for (final tab in _rows(data['tabs']).take(120)) {
      final code=_str(tab['type']).toLowerCase(),name=_str(tab['name']);
      final channel=_number(tab['channel_id']);
      final area=DirectoryArea(id,code);
      if (!area.valid || area.code!=code || name.isEmpty || name.length>80 ||
          channel<=0 || channel>2147483647) continue;
      visible.putIfAbsent(code,()=>(name,channel));
    }
    if (key=='rec') {
      visible.putIfAbsent('rec',()=>_defaultTabs['rec']!);
      // Known codes allow a saved channel to be tried again. Unseen
      // channels cannot turn a recommendation's text tag into a new route.
      _channels={..._defaultTabs,...visible};
      _visibleChannels=visible.keys.toSet();
      for (final entry in visible.entries) { labels[entry.key]=entry.value.$1; }
    } else if (visible[key] case final tab?) {
      // A saved channel can be opened before the first home visit, including
      // channels added since this client shipped. Only the matched feed may
      // introduce its own name. Do not infer sibling channels from its tags.
      labels[key]=tab.$1;
      if (_channels.containsKey(key) || _channels.length<128) {
        _channels={..._channels,key:tab};
      }
    }
    return (cards:cards,labels:labels,order:order);
  }

  static Uri? _artwork(Object? raw) {
    if (raw is! String || raw.length>2048) return null;
    final image=_webUrl(raw);
    if (image==null || image.scheme!='https' || image.userInfo.isNotEmpty ||
        image.hasFragment || image.port!=443 ||
        !const ['bdstatic.com','bdimg.com','bcebos.com','baidu.com'].any((root)=>_atHost(image.host,root))) return null;
    return image;
  }

  ({List<Room> matches,int count}) _cards(List<Json> rows,String key,String label,
      String? needle,Set<RoomId> displayed,int order,{required bool publicPage}) {
    final items=<RoomId,Room>{};
    final matching=<Room>[];
    for (final row in rows) {
      final code=_str(row['room_id']);
      final keyId=valid(code)?RoomId(id,code):publicPage?null:recognize(code)?.id;
      if (keyId==null || displayed.contains(keyId) || items.containsKey(keyId)) continue;
      final host=_map(row['host']);
      final state=switch (_str(row['live_status'])) {
        '1'=>Broadcast.live,'3'=>Broadcast.replay,'0' || '2'=>Broadcast.offline,_=>Broadcast.unknown,
      };
      final paid=_number(row['has_pay_service'])>0;
      final name=_str(host['name']);
      final cover=_artwork(row['cover']);
      final upcoming=_str(row['live_status'])=='0';
      final notice=paid && (state==Broadcast.live || state==Broadcast.replay)
          ?ListingNotice.paid
          :state==Broadcast.replay && (publicPage?row['recording']==false:
                  _replayUrl(row['play_url'],keyId.value)==null)
              ?ListingNotice.noRecording:null;
      final tag=_hostName(_firstLabel([row['live_tag'],_map(row['left_label'])['text']]),'');
      final card=Room(keyId,name:name,areaId:_areaFor(key,tag),group:tag.isEmpty?label:tag,
          link:keyId.publicPage,
          title:_firstLabel([row['title'],name,keyId.value]),avatar:_artwork(host['avatar'])??cover,cover:cover,
          online:state==Broadcast.live?Room.count(row['audience_count']):null,
          facts:upcoming?LiveRoomFacts(channel:keyId.value,anchorId:_str(host['uk']),upcoming:true):null,
          listingNotice:notice,userId:_str(host['uk']),status:state);
      items[keyId]=card;
      if (needle==null || _containsQuery(card,needle,owner:true,group:true) ||
          (_channels[card.areaId]?.$1.toLowerCase().contains(needle)??false) ||
          _matchesTags(row,needle)) matching.add(card);
    }
    // Pagination uses unfiltered identities even on a zero-match page.
    for (final item in items.values) { _remember(item,order); }
    displayed.addAll(items.keys);
    return (matches:matching,count:items.length);
  }

  RoomQuery _directoryQuery({String? area,String? needle}) {
    if (!_hasDirectory) throw const Failure(Problem.unsupported,'请通过搜索打开百度直播房间');
    final key=area??(_channels.containsKey('rec')?'rec':_channels.keys.first);
    final tab=_channels[key];
    if (feedSuffix.isEmpty) {
      final target=DirectoryArea(id,key);
      if (!target.valid || target.code!=key) throw const Failure(Problem.malformed,'未找到当前频道');
      // The isolated page owns any scrolling. A new page must never
      // receive a cursor, URL or replay reference from an earlier visit.
      return _searchWindow(() async {
        final view=await _publicChannel(key);
        final label=view.labels[key]??_channels[key]?.$1??tab?.$1;
        if (label==null) throw const Failure(Problem.unavailable,'百度直播频道已变化，请刷新分区');
        final result=_cards(view.cards,key,label,
            needle,<RoomId>{},view.order,publicPage:true);
        if (view.cards.isNotEmpty && result.count==0) {
          throw const Failure(Problem.malformed,'频道未返回房间列表');
        }
        return result.matches;
      },size:10,timeout:const Duration(seconds:11));
    }
    if (tab==null) throw const Failure(Problem.unavailable,'未找到当前频道');
    final displayed=<RoomId>{};
    return _roomCursor<(String,int)>(this,(page,last) async {
      final cursor=last??('',1);
      final version=page==1?++_catalogVersion:_catalogVersion;
      final order=++_readOrder;
      final root=await _feedData(key,tab.$2,page,cursor);
      final feed=_map(_map(root['data'])['feed']);
      if (_str(root['errno'])!='0' || _str(feed['inner_errno'])!='0') {
        throw const Failure(Problem.unavailable,'百度直播推荐暂不可用');
      }
      final token=_str(feed['session_id']),index=Room.count(feed['refresh_index']);
      final raw=feed['items'];
      if (raw is! List || raw.length>1000 || token.isEmpty || token.length>2048 ||
          index==null || index>1000000) {
        throw const Failure(Problem.malformed,'频道未返回房间列表');
      }
      final returned=_str(feed['tab']).toLowerCase();
      if (returned.isNotEmpty && returned!=key) {
        throw const Failure(Problem.malformed,'百度直播频道已变化，请刷新分区');
      }
      if (page==1 && version==_catalogVersion) _updateChannels(root);
      final result=_cards(_rows(raw),key,_channels[key]?.$1??tab.$1,needle,displayed,order,publicPage:false);
      final more=raw.length>=10 && result.count>0 && (page==1 || index>=cursor.$2);
      return (rooms:result.matches,next:more?(token,index+1):null);
    },limit:10000);
  }

  Future<Json> _feedData(String key,int channel,int page,(String,int) cursor) async {
    final fields = {
      'appname':'pclive','sid':'','ua':'320_480_pc_1.0_0','uid':_device,
      'timestamp':(DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
      'source':'pclive','resource':page == 1 ? 'banner,tab,feed' : 'feed',
      'scene':'pc_channel','session_id':cursor.$1,'refresh_type':page == 1 ? '0' : '1',
      'refresh_index':cursor.$2.toString(),'tab':key,'channel_id':channel.toString(),
    };
    final names = fields.keys.toList()..sort();
    final canonical = [...names.map((k) => k + '=' + fields[k]!), feedSuffix].join('&');
    fields['sign'] = md5.convert(utf8.encode(canonical)).toString();
    final response = await http.read(Uri.https('tiebac.baidu.com','/livefeed/feed'),
        headers:{...headers,'Origin':'https://' + home},form:fields);
    return _map(jsonDecode(response));
  }

  // The room command reports Unix seconds. Interpreting a millisecond
  // value as a second representation would manufacture a show identity.
  static DateTime? _broadcastStart(Object? raw) {
    final seconds=switch (raw) {
      int value=>value,
      double value when value.isFinite && value==value.truncateToDouble() &&
          value>0 && value<=9999999999=>value.toInt(),
      String value=>int.tryParse(value.trim(),radix:10),
      _=>null,
    };
    if (seconds==null || seconds<=0 || seconds>9999999999) return null;
    return DateTime.fromMillisecondsSinceEpoch(seconds*1000,isUtc:true);
  }

  Future<(Room,Json,List<Line>)> _inspect(Room room) async {
    final hit=await _lookup(room);
    if (hit==null) throw const Failure(Problem.unavailable,'未找到当前直播间');
    return hit;
  }

  Future<(Room,Json,List<Line>)?> _lookup(Room room) async {
    final order=++_readOrder;
    final code=room.id.value;
    if (room.id.source!=id || !valid(code)) throw const Failure(Problem.malformed,'房间标识无效');
    final body = await data('mbd.baidu.com','/searchbox',{
      'cmd':'371','action':'star','service':'bdbox','osname':'pc',
      'data':jsonEncode({
        'data':{'room_id':code,'device_id':_device,'source_type':0},'replay_slice':0,'nid':'',
        'schemeParams':{
          'src_pre':'pc','src_suf':'other','shareTaskInfo':jsonEncode({'room_id':code}),
          for (final key in ['bd_vid','share_uid','share_cuk','share_ecid','zb_tag','share_from','ext_params','nid']) key:'',
        },
      }),
      'uid':_device,'ua':'360_740_ANDROID_0','bd_vid':'',
      '_':DateTime.now().millisecondsSinceEpoch.toString(),
    });
    final result=_map(body['data']);
    if (_str(body['errno'])!='0' || !result.containsKey('371') ||
        result['371']!=null && result['371'] is! Json) {
      throw const Failure(Problem.unavailable,'百度直播间暂不可用');
    }
    final cmd=_map(result['371']);
    if (cmd.isEmpty || const {'1','4'}.contains(_str(cmd['error_code']))) return null;
    final preview=cmd['error_code']==null && cmd['template']=='preview';
    if (!preview && _str(cmd['error_code'])!='0') {
      throw const Failure(Problem.unavailable,'百度直播间暂不可用');
    }
    final advertised=_str(cmd['room_id']),share=_str(cmd['share_url']);
    final shared=valid(share)?share:recognize(share)?.id.value;
    final host=_map(cmd['host']),video=_map(cmd['video']),cover=_map(video['cover']);
    final owner=_firstLabel([host['uk'],if (preview) cmd['uk']]);
    final hasPreview=preview && owner.isNotEmpty && _str(cmd['title']).isNotEmpty;
    // Legacy follow rows used the room number when the host was absent.
    // A real host ID must still match any non-placeholder saved identity.
    final priorOwner=room.userId==code?'':room.userId;
    if (advertised.isNotEmpty && advertised!=code ||
        shared!=null && shared!=code || priorOwner.isNotEmpty && owner.isNotEmpty && owner!=priorOwner) {
      throw const Failure(Problem.malformed,'百度直播场次不匹配');
    }
    if (host.isEmpty && video.isEmpty && !hasPreview) return null;
    final state=switch (_str(cmd['status'])) {
      '0'=>Broadcast.live,'3'=>Broadcast.replay,
      '-1' || '1' || '2' || '20'=>Broadcast.offline,_=>Broadcast.unknown,
    };
    final blocked=_number(cmd['is_forbidden_url'])>0 || _number(cmd['ban_status'])>0;
    final paid=_number(cmd['has_pay_service'])>0;
    final known=_known(room.id,owner.isNotEmpty?owner:priorOwner);
    final author=owner.isNotEmpty?owner:_firstLabel([priorOwner,known?.userId]);
    final name=_firstLabel([host['nick_name'],host['name'],if (preview) cmd['source'],
        if (known?.name!=code) known?.name,if (!room.lookupHint) room.name,code]);
    final on=state==Broadcast.live;
    final started=on?_broadcastStart(cmd['create_time']):null;
    final active=on || state==Broadcast.replay;
    final note=!active?null:blocked?ListingNotice.restricted:paid?ListingNotice.paid:null;
    final selection=state==Broadcast.replay && note==null
        ?_recording(cmd,code,preferred:room.hasBaiduRecording?room.broadcastId:''):null;
    // Do not attach a different programme's details to a failed history
    // request. Doing so would turn a second attempt into a fresh room open.
    if (room.hasBaiduRecording && selection?.$1!=room.broadcastId) {
      if (note!=null) throw const Failure(Problem.unsupported,'该场次未开放访客播放');
      if (state==Broadcast.replay) throw const Failure(Problem.unavailable,'本场直播暂无公开回放');
      throw const Failure(Problem.unavailable,'百度直播场次不匹配');
    }
    final show=state==Broadcast.replay ? selection?.$1??'' :
        on && started!=null?'start-'+started.millisecondsSinceEpoch.toString():'';
    final label=_hostName(cmd['category'],_firstLabel([room.group,known?.group]));
    final area=_firstLabel([room.areaId,known?.areaId]);
    // A sparse command between two different broadcasts must not erase
    // the last confirmed identity of an inherited count or cover.
    final remembered=known==null?'':_recent[room.id]?.occurrence??'';
    final same=known!=null && state==known.status &&
        (show.isEmpty || remembered.isEmpty || show==remembered)?known:null;
    final prior=!room.lookupHint && (room.status==state || room.status==Broadcast.unknown) &&
        (show.isEmpty || room.broadcastId.isEmpty || room.broadcastId==show)?room:null;
    final upcoming=const {'-1','1'}.contains(_str(cmd['status']));
    final completed=state==Broadcast.replay?Room.count(cmd['total_users']):null;
    final announced=upcoming?_broadcastStart(cmd['start_time']):null;
    final observed=on?Room.count(cmd['online_users']):null;
    final counted=_recent[room.id]?.counted;
    final age=counted==null?null:DateTime.now().difference(counted);
    final carry=on && observed==null && same?.online!=null && age!=null &&
        !age.isNegative && age<const Duration(minutes:2);
    final picture=_artwork(cover['cover_100'])??_artwork(cover['vertical_cover'])??
        _artwork(cmd['cover'])??_artwork(cmd['vertical_cover'])??same?.cover??prior?.cover;
    final current=Room(room.id,name:name,title:_firstLabel([video['title'],cmd['title'],
          if (same?.title!=code && same?.title!=same?.name) same?.title,
          if (prior?.title!=code) prior?.title,name]),
        link:room.id.publicPage,
        userId:author,broadcastId:show,started:started,status:state,
        listingNotice:note??(state==Broadcast.replay && selection==null?ListingNotice.noRecording:null),
        areaId:_areaFor(area,label),group:label,
        online:observed??(carry?same?.online:null),
        facts:LiveRoomFacts(channel:code,anchorId:author,scheduledFor:announced,upcoming:upcoming,
            // Live total_users_count can mirror real_online_users. Only
            // a finished show's explicit cumulative count is meaningful.
            totalViewers:completed!=null && completed>0 ? completed:null,
            introduction:_firstLabel([_RegionalSite.bio(video['description']),_RegionalSite.bio(cmd['description'])]),
            followers:Room.count(cmd['real_fans_num'])??Room.count(host['fans'])??known?.facts?.followers),
        avatar:_artwork(_map(host['image'])['image_33'])??_artwork(cmd['avatar'])??
            (known?.avatar!=known?.cover?known?.avatar:null)??(room.avatar!=room.cover?room.avatar:null)??picture,
        cover:picture);
    // Refresh titles, pictures and host data even when the live count was
    // absent. Its own observation time must not advance along with them.
    _remember(current,order,counted:carry?counted:null,priorShow:same==null?'':remembered);
    return (current,cmd,selection?.$2??const <Line>[]);
  }

  @override Future<Room> status(Room room) async=>(await _inspect(room)).$1;

  // A history entry can intentionally pin a particular recording. Preserve
  // that binding for playback, but monitor the room for its *current* show.
  @override
  Future<Room> checkLive(Room room) {
    if (!room.hasBaiduRecording) return status(room);
    final channel=Room(room.id,name:room.name,title:room.title,userId:room.userId,
        areaId:room.areaId,group:room.group,link:room.id.publicPage,
        avatar:room.avatar,cover:room.cover);
    return status(channel);
  }

  Map<String,String> _mediaHeaders(String key)=>{
    ...headers,'Origin':'https://'+home,'Referer':'https://'+home+'/m/room/'+key,
  };

  Uri? _replayUrl(Object? raw,String key) {
    if (raw is! String || raw.length>8192) return null;
    final uri=_webUrl(raw);
    if (uri==null || !uri.host.endsWith('.bdstatic.com') || uri.hasPort ||
        uri.userInfo.isNotEmpty || uri.hasFragment ||
        !uri.path.toLowerCase().endsWith('.m3u8') || !uri.path.contains('_'+key+'/')) return null;
    return uri.replace(scheme:'https');
  }

  // Pick the first recording with a valid playable source. Do not aggregate
  // quality choices or bookmarks across two different recorded programmes.
  (String,List<Line>)? _recording(Json cmd,String key,{String preferred=''}) {
    String identity(Json item) {
      final raw=item['id'];
      if (raw is! String && (raw is! int || raw<=0 || raw>9007199254740991)) return '';
      final value=_str(raw);
      return Room.validOccurrence(value)?value:'';
    }
    final rows=_rows(cmd['replay_list']).take(64);
    // Keep an explicitly selected recording if the platform reorders the
    // list. An unbound entry still takes the first playable recording.
    final candidates=preferred.isEmpty?rows:rows.where((row)=>identity(row)==preferred);
    for (final item in candidates) {
      final levels=<String,Line>{};
      final seen=<Uri>{};
      void addLevel(Object? raw,String code,String title,{bool hevc=false}) {
        final address=_replayUrl(raw,key);
        if (address==null) return;
        if (code.isNotEmpty && !RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(code)) return;
        final name=code.isEmpty?'replay':'replay:'+code.toLowerCase()+(hevc?':hevc':'');
        if (levels.containsKey(name) || !seen.add(address)) return;
        levels[name]=Line(address,quality:title+(hevc?' · H.265':''),qualityId:name,
            qualityAliases:[if (!hevc) title,if (hevc) title+' HEVC'],codec:hevc?'hevc':'avc',
            routeId:address.host,label:'hls',formatId:'hls',headers:_mediaHeaders(key));
      }
      final ext=_map(_map(item['videoInfo'])['ext']);
      for (final row in _rows(ext['clarityUrl']).take(32)) {
        final label=_str(row['key']);
        if (label.isNotEmpty) addLevel(row['url'],label,_firstLabel([row['title'],label]));
      }
      if (levels.isEmpty) addLevel(item['video'],'','回放');
      final raw=item['video_hevc'];
      for (final entry in _map(_looseJson(raw)).entries.take(32)) {
        if (entry.key.trim().isNotEmpty) addLevel(entry.value,entry.key.trim(),entry.key.trim(),hevc:true);
      }
      if (levels.isNotEmpty) {
        return (identity(item),levels.values.toList());
      }
    }
    return null;
  }

  static bool _primary(String host)=>host=='hls-live.bdstatic.com' || host=='flv-live.bdstatic.com' ||
      host.endsWith('.liveshow.bdstatic.com');

  static String _basename(Uri uri) {
    final path=uri.pathSegments;
    final file=path.last;
    if (file.toLowerCase()=='playlist.m3u8' && path.length>=2) return path[path.length-2];
    return file.substring(0,file.lastIndexOf('.'));
  }

  List<Line> _liveLines(Json video,String key) {
    final belongs=RegExp(r'(?:^|[_/])'+key+r'(?:[-_./]|$)');
    final sourceName=RegExp(r'(?:^|_)'+key+r'$');
    Uri? parse(Object? raw,String format) {
      if (raw is! String || raw.length>8192) return null;
      final url=_webUrl(raw);
      if (url==null || url.hasPort || url.hasFragment || !url.path.startsWith('/live/') ||
          !belongs.hasMatch(url.path) || !url.path.toLowerCase().endsWith(format=='flv'?'.flv':'.m3u8')) return null;
      if (!_primary(url.host)) return url.host.endsWith('.liveshow.lss-user.baidubce.com')?url:null;
      if (url.scheme=='http' && url.host!='flv-live.bdstatic.com') return url.replace(scheme:'https');
      return url;
    }

    final entries=<({int height,String format,String codec,Uri url})>[];
    final heights=<String,int>{};
    void collect(Json fields,int height) {
      for (final (key,format,codec) in const [
        ('avc_flv','flv','avc'),('flv','flv','avc'),('hls','hls','avc'),('hevc_flv','flv','hevc'),
      ]) {
        final url=parse(fields[key],format);
        if (url==null) continue;
        if (codec=='avc') heights.putIfAbsent(_basename(url),()=>height);
        entries.add((height:height,format:format,codec:codec,url:url));
      }
    }
    final clarity=_rows(video['url_clarity_list']);
    for (final level in [...clarity,..._rows(video['url_list'])].take(64)) {
      final height=_number(level['resolution']);
      if (height<=0 || height>16384) continue;
      final raw=level['urls'];
      if (raw is Json) {
        collect(raw,height);
      } else {
        for (final group in _rows(raw).take(24)) { collect(group,height); }
      }
    }

    // A named field can point at an already listed transcode. Reuse the
    // advertised height; assigning "source" by field name invents a tier.
    bool avcOriginal=false,avcTranscode=false;
    for (final (field,format) in const [
      ('live_hls_url','hls'),('live_flv_url','flv'),('avc_url','flv'),('avc_hls_url','hls'),('play_url','flv'),
    ]) {
      final url=parse(video[field],format);
      if (url==null) continue;
      final name=_basename(url);
      final height=sourceName.hasMatch(name)?0:heights[name];
      if (height==null) continue;
      if (height==0) { avcOriginal=true; } else if (field!='live_hls_url') { avcTranscode=true; }
      entries.add((height:height,format:format,codec:'avc',url:url));
    }
    final originalCodec=avcOriginal?'avc':clarity.isEmpty && avcTranscode?'hevc':'';
    for (final (field,format) in const [('live_hls_url_origin','hls'),('live_flv_url_origin','flv')]) {
      final url=parse(video[field],format);
      if (url==null) continue;
      final name=_basename(url);
      final height=sourceName.hasMatch(name)?0:heights[name];
      if (height!=null) {
        entries.add((height:height,format:format,codec:height==0?originalCodec:'avc',url:url));
      }
    }
    final hevc=parse(video['hevc_url'],'flv');
    if (hevc!=null) entries.add((height:0,format:'flv',codec:'hevc',url:hevc));

    final tiers=<(int,bool),List<Line>>{};
    final seen=<(int,bool,String,String)>{};
    final occurrences=<(int,bool,String),int>{};
    final media=_mediaHeaders(key);
    for (final backup in const [false,true]) {
      for (final format in const ['flv','hls']) {
        for (final entry in entries) {
          final url=entry.url;
          if (entry.format!=format || _primary(url.host)==backup) continue;
          final height=entry.height,h265=entry.codec=='hevc';
          if (!seen.add((height,h265,url.host,url.path))) continue;
          final label=height==0?'原画':height.toString()+'p';
          final code=height==0?'source':label;
          final index=occurrences.update((height,h265,url.host),(n)=>n+1,ifAbsent:()=>1);
          final tier=tiers.putIfAbsent((height,h265),()=>[]);
          tier.add(Line(url,quality:label+(h265?' · H.265':''),qualityId:code+(h265?':hevc':''),
              qualityAliases:[if (!h265) ...['flv:$height:avc','hls:$height:avc',if (height>0) '$height P']],
              routeId:index==1?url.host:url.host+'#'+index.toString(),
              codec:entry.codec,formatId:format,label:format,headers:media));
        }
      }
    }
    final order=tiers.keys.toList()..sort((a,b) {
      if (a.$1==b.$1) return a.$2==b.$2?0:a.$2?1:-1;
      if (a.$1==0 || b.$1==0) return a.$1==0?-1:1;
      return b.$1.compareTo(a.$1);
    });
    return [for (final level in order) ...tiers[level]!];
  }

  @override
  Future<StreamInfo> recover(Room room,{required String level,required String route,required String codec}) async {
    // A replay URL belongs to a recording, not just to the room. _lookup
    // will reselect that recording by ID even after a server-side reorder.
    if (room.baiduReplay ? !room.hasBaiduRecording : room.liveOccurrence.isEmpty) {
      throw const Failure(Problem.unavailable,'百度直播场次不匹配');
    }
    final legacy=RegExp(r'^(?:flv|hls):(\d{1,5}):avc$',caseSensitive:false).firstMatch(level.trim());
    final height=legacy==null?null:int.parse(legacy[1]!);
    final tier=height==null?level.trim():height==0?'source':height.toString()+'p';
    final fresh=await detail(room);
    final current=fresh.room;
    if (current.id!=room.id || current.status!=room.status || current.broadcastId!=room.broadcastId ||
        room.userId.isNotEmpty && room.userId!=room.id.value && current.userId!=room.userId) {
      throw const Failure(Problem.unavailable,'百度直播场次不匹配');
    }
    if (!fresh.lines.any((line)=>line.qualityId==tier)) {
      throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
    }
    return fresh;
  }

  @override Future<StreamInfo> detail(Room room) async {
    final (info,cmd,archive)=await _inspect(room);
    if (info.status==Broadcast.offline) {
      throw Failure(Problem.offline,info.facts?.upcoming==true?'当前场次未开播':'本场直播已结束',
          roomDetails:info);
    }
    if (info.listingNotice==ListingNotice.noRecording) {
      throw Failure(Problem.unavailable,'本场直播暂无公开回放',roomDetails:info);
    }
    if (info.status==Broadcast.unknown || info.listingNotice!=null) {
      throw Failure(Problem.unsupported,'该场次未开放访客播放',roomDetails:info);
    }
    if (info.baiduReplay) {
      if (archive.isEmpty) throw Failure(Problem.unavailable,'本场直播暂无公开回放',roomDetails:info);
      return StreamInfo(info,archive);
    }
    final lines=_liveLines(_map(cmd['video']),info.id.value);
    if (lines.isEmpty) throw Failure(Problem.unavailable,'未取得公开线路',roomDetails:info);
    return StreamInfo(info,lines);
  }
}
