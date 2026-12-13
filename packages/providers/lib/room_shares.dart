part of 'astra_providers.dart';

/// Room IDs here identify a broadcast. A user ID alone must not become a
/// room ID, nor should the last viewed broadcast be replaced silently.
class Xiaohongshu extends _DirectorySite implements AreaSource {
  final PublicLivePages? visitor;
  Xiaohongshu(Transport http,{this.visitor}):super(http,'xiaohongshu','小红书','www.xiaohongshu.com');
  final _cursors = <String,Map<int,String>>{};
  @override
  Set<Capability> get capabilities => {
    ...super.capabilities,Capability.categories,if(visitor != null) Capability.chat,
  };

  Future<Json> _feed({String? category,String cursor = '0'}) async {
    final path = category == null ? 'category' : 'v1/squarefeed';
    final query = <String,String>{
      if (category != null) ...{
        'category':category,'source':'13','pre_source':'','size':'27','cursor_score':cursor,
        'extra_info':'{"image_formats":["jpg","webp","avif"]}',
      },
    };
    try {
      final raw = await data('live-room.xiaohongshu.com','/api/sns/red/live/web/feed/' + path,query);
      final contents = _map(raw['data']);
      if (raw['success'] == true && _str(raw['code']) == '0' &&
          contents[category == null ? 'categories' : 'feeds'] is List) return contents;
    } catch (e) {
      if (e is Failure && e.kind == Problem.throttled) rethrow;
      if (visitor == null) rethrow;
    }
    final host = visitor;
    if (host == null) throw const Failure(Problem.unavailable,'小红书暂未开放游客列表，可粘贴直播间链接');
    return host.directory(category:category,cursor:cursor);
  }
  @override
  Future<Map<String,String>> categories() async {
    final groups = _rows((await _feed())['categories']);
    if (groups.isEmpty) throw const Failure(Problem.login,'小红书未开放访客分区，可使用分享链接');
    return {for (final row in groups.take(100))
      if (RegExp(r'^\d{1,8}$').hasMatch(_str(row['id'])) && _str(row['desc']).isNotEmpty)
        _str(row['id']):_str(row['desc'])};
  }
  @override bool valid(String v)=>RegExp(r'^[1-9]\d{0,19}$').hasMatch(v);
  @override String? pathId(Uri uri){
    if(![home,'xiaohongshu.com','live-room.xiaohongshu.com'].contains(uri.host))return null;
    final hit=RegExp(r'^/(?:hina/)?livestream/(?:dynpath[a-zA-Z0-9]{8}/)?(\d+)(?:/[\w-]{0,64})?$').firstMatch(uri.path);
    return hit?[1];
  }

  @override Future<List<Room>> directory(int page) => area('0',page);
  @override Future<List<Room>> area(String area,int page)async{
    if (!RegExp(r'^\d{1,8}$').hasMatch(area)) throw const Failure(Problem.malformed,'小红书分区号无效');
    if(page==1) _cursors[area]={1:'0'};
    final pages=_cursors[area];
    if(pages==null)return [];
    final cursor=pages[page];
    if(cursor==null)return [];
    final res = await _feed(category:area,cursor:cursor);
    final list = res['feeds'];
    if(list is! List){
      if(res['success']==false)throw const Failure(Problem.login,'小红书暂未开放访客目录，可粘贴公开直播间链接');
      throw const Failure(Problem.unavailable,'未取得直播列表，请尝试通过直播间链接进入');
    }
    final cards=<Room>[];
    String next='';
    for(final row in list.whereType<Json>().take(200)){
      final score=_str(row['cursor_score']);
      if(score.isNotEmpty&&score.length<=128)next=score;
      if(row['type']!='live'||row['model_type']!='live_v2')continue;
      final feed=_map(row['live']),info=_map(feed['t_room_info']),user=_map(feed['t_live_host_info']);
      final value=_str(info['room_id_str']??info['room_id']);
      if(!valid(value))continue;
      cards.add(Room(RoomId(id,value),name:_str(user['nickname']),userId:_str(user['user_id']),
        avatar:_webUrl(user['avatar']),title:_str(info['name']),cover:_webUrl(info['cover']),status:Broadcast.live));
    }
    if(next.isNotEmpty&&next!=cursor)pages[page+1]=next;
    return cards;
  }
  @override Future<List<Room>> search(String text,int page)async{
    if(valid(text))return page==1?[stub(text)]:[];
    return super.search(text,page);
  }
  @override Future<StreamInfo> detail(Room room)async{
    final page=await http.read(Uri.https(home,'/livestream/'+room.id.value),headers:headers,maxBytes:8388608);
    final match=RegExp(r'window\.__INITIAL_STATE__\s*=\s*\{').firstMatch(page);
    if(match==null)throw const Failure(Problem.unavailable,'小红书未返回直播间资料');
    final state=_map(_map(_jsonAt(page,match.end-1))['liveStream']);
    final payload=_map(state['roomData']);
    final info=_map(payload['roomInfo']),user=_map(payload['hostInfo']);
    if(state['pageStatus']!='success'||_str(info['roomId'])!=room.id.value)throw const Failure(Problem.unavailable,'该分享链接已过期或房间号发生变化');
    if(_number(info['status'])==3&&state['liveStatus']=='end')throw const Failure(Problem.offline,'本场直播已结束');
    if(_number(info['status'])!=2||state['liveStatus']!='success')throw const Failure(Problem.unavailable,'平台未确认当前直播状态');
    final limits=info['joinLimitTypes'];
    final values=limits is String?jsonDecode(limits):limits;
    if(_str(info['monetizeType'])!='0'||values is! List||values.any((v)=>_str(v)!='0')){
      throw const Failure(Problem.login,'请在小红书平台确认该场直播的观看权限');
    }
    final raw=info['pullConfig'];
    final options=_map(raw is String?jsonDecode(raw):raw);
    final lines=<Line>[];
    for(final kind in ['h264','h265','streams','streams_list']){
      for(final r in _rows(options[kind]).take(64)){
        final codec=_str(r['codec']??r['codec_v2']??r['codecV2']??(kind.startsWith('h')?kind:''));
        final label=_str(r['quality_type_name']??r['qualityTypeName']??r['quality_type']);
        final backups=r['backup_urls']??r['backupUrls']??r['backup_url']??r['backupUrl'];
        for(final address in [r['master_url']??r['masterUrl'],if(backups is List)...backups.take(32)]){
          final url=_webUrl(address);
          if(url==null||!url.host.endsWith('.xhscdn.com')||url.hasPort||
              !RegExp(r'^/live/[a-zA-Z0-9_.-]+\.(?:flv|m3u8)$').hasMatch(url.path))continue;
          if(kind.startsWith('h')&&url.pathSegments.last.split('.').first!=room.id.value)continue;
          add(lines,url.replace(scheme:'https'),name:label,codec:codec,label:url.path.endsWith('.m3u8')?'hls':'flv');
        }
      }
    }
    final target=Room(room.id,name:_str(user['nickName']??room.name),title:_str(info['roomTitle']??room.title),
      avatar:_webUrl(user['avatar'])??room.avatar,cover:_webUrl(info['roomCover'])??room.cover,userId:room.userId,status:Broadcast.live);
    return StreamInfo(target,lines);
  }
}

class Inke extends _DirectorySite {
  Inke(Transport web):super(web,'inke','映客','www.inke.cn');
  @override bool valid(String v)=>RegExp(r'^[1-9]\d{0,18}$').hasMatch(v);
  @override String? pathId(Uri uri){
    if(![home,'inke.cn','m.inke.cn'].contains(uri.host))return null;
    return uri.queryParameters['uid']??uri.queryParameters['userid'];
  }
  @override Map<String,String> get headers=>{...super.headers,'Origin':'https://'+home};
  @override Future<List<Room>> directory(int page)async{
    final response=await data('service.inke.cn','/api/live/simpleall');
    if(_str(response['dm_error'])!='0'||response['lives'] is! List)throw const Failure(Problem.unavailable,'映客暂未提供直播目录');
    final output=<Room>[];
    for(final live in _rows(response['lives'])){
      final user=_map(live['creator']);
      final uid=_str(user['id']);
      if(!valid(uid)||_str(live['status'])!='1')continue;
      output.add(Room(RoomId(id,uid),name:_str(user['nick']??uid),title:_str(live['name']??user['nick']),
        cover:_webUrl(live['cover']??user['portrait']),avatar:_webUrl(user['portrait']),
        started:_time(live['start_time']),status:Broadcast.live));
    }
    return output.skip((page-1)*30).take(30).toList();
  }
  @override Future<StreamInfo> detail(Room room)async{
    final uid=room.id.value;
    final profile=await data('webapi.busi.inke.cn','/web/live_share_pc',{'uid':uid});
    if(_number(profile['error_code'])==1099999920)throw const Failure(Problem.offline,'主播未开播');
    final info=_map(profile['data']),owner=_map(info['media_info']);
    if(_str(info['live_uid'])!=uid||_str(owner['inke_id'])!=uid)throw const Failure(Problem.unavailable,'映客用户身份未匹配');
    final response=await data('service.inke.cn','/api/live/now_publish',{'id':uid});
    final current=_map(response['live']);
    if(_str(response['dm_error'])!='0'||_str(current['creator'])!=uid||_str(current['id'])!=_str(info['liveid']))throw const Failure(Problem.unavailable,'主播场次发生变化，请刷新');
    final lines=<Line>[];
    for(final pair in [('stream_addr','高清','avc'),('stream_multi_addr','原画','hevc')]){
      final url=_webUrl(current[pair.$1]);
      if(url==null||!url.path.contains(_str(info['liveid']))||!url.path.endsWith('.flv'))continue;
      add(lines,url.replace(scheme:'https'),name:pair.$2,codec:pair.$3,label:'flv');
    }
    return StreamInfo(Room(room.id,name:_str(owner['nick']),title:_str(info['live_name']??owner['nick']),
      avatar:_webUrl(owner['portrait']),cover:_webUrl(info['portrait']),started:_time(current['start_time']),status:Broadcast.live),lines);
  }
}

class Kilakila extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Kilakila(Transport web):super(web,'kilakila','克拉克拉','live.kilakila.cn');
  static const profile='live.hongrenshuo.com.cn';
  @override bool valid(String v)=>RegExp(r'^(?:show-)?[1-9]\d{0,19}$').hasMatch(v);
  @override String? pathId(Uri uri){
    if(uri.host==profile&&uri.path.startsWith('/index/roomuser/uid/'))return uri.pathSegments.last;
    if(![home,'www.hongdoufm.com'].contains(uri.host))return null;
    final paths=uri.pathSegments;
    if(paths.firstOrNull=='zhubo')return paths.elementAtOrNull(1);
    final value=paths.firstOrNull=='room'?paths.elementAtOrNull(1):uri.queryParameters['roomId'];
    return value==null?null:'show-'+value;
  }
  final _airing=<String,String>{};
  Room card(Json r,Json owner)=>Room(RoomId(id,_str(r['uid'])),name:_str(owner['nickname']),
      title:_str(r['title']),avatar:_webUrl(owner['headPortraitUrl']),cover:_webUrl(r['backPic']??r['defaultBackgroundPicUrl']),
      started:_time(r['actualTime']),status:_number(r['status'])==4?Broadcast.live:Broadcast.offline);
  @override Future<List<Room>> directory(int page)async{
    final body=await data(home,'/pcLive/timeline',{'tag':'0','type':'0','genderType':'0','pageNo':page.toString(),'pageSize':'30'});
    final list=_map(_map(_map(body['data'])['body'])['b'])['data'];
    if(list is! List)throw const Failure(Problem.unavailable,'克拉克拉目录暂不可用');
    final result=<Room>[];
    for(final entry in _rows(list)){
      final r=_map(entry['roomResq']),owner=_map(entry['userResp']);
      final key=_str(r['uid']),show=_str(r['roomIdStr']);
      if(!valid(key)||!valid(show)||key!=_str(owner['id'])||_number(r['status'])!=4||_str(r['goldPrice'])!='0')continue;
      if(_airing.length>=256)_airing.remove(_airing.keys.first);
      _airing[key]=show;result.add(card(r,owner));
    }
    return result;
  }
  Future<Json> publicRoom(String key)async{
    String? current=key.startsWith('show-')?key.substring(5):_airing.remove(key);
    if(current==null){
      final profileData=await data(profile,'/Tg/personalH5',{'uid':key});
      final block=_map(_map(profileData['data'])['liveCard']);
      current=_str(block['roomIdStr']);
      if(!valid(current))throw const Failure(Problem.offline,'当前没有正在直播的场次');
      if(_str(block['uid'])!=key)throw const Failure(Problem.unavailable,'主播不匹配');
    }
    final info=await data(home,'/LiveRoom/getRoomInfo',{'roomId':current});
    final row=_map(info['b']),user=_map(row['userInfo']);
    if(_number(row['status'])==10)throw const Failure(Problem.offline,'本场直播已结束');
    if(_str(row['roomIdStr'])!=current||_number(row['status'])!=4||_str(user['id'])!=_str(row['uid'])||
       !key.startsWith('show-')&&key!=_str(row['uid']))throw const Failure(Problem.unavailable,'直播间资料不完整');
    if(_str(row['goldPrice'])!='0')throw const Failure(Problem.login,'请在平台确认付费场次观看权限');
    return row;
  }
  @override Future<StreamInfo> detail(Room room)async{
    final row=await publicRoom(room.id.value);
    final user=_map(row['userInfo']),current=_str(row['roomIdStr']);
    final lines=<Line>[];
    for(final type in ['flv','hls']){
      final link=_webUrl(row[type+'PlayUrl']);
      if(link!=null&&link.host=='pull.live.hongrenshuo.com.cn'&&link.path.contains(current)){
        add(lines,link.replace(scheme:'https'),label:type);
      }
    }
    return StreamInfo(card(row,user),lines);
  }
}
