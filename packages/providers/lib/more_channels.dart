part of 'astra_providers.dart';

class YouTubeLive extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  YouTubeLive(Transport http):super(http,'youtube','YouTube Live','www.youtube.com');
  static final _video=RegExp(r'^[0-9A-Za-z_-]{11}$');
  @override bool valid(String v)=>_video.hasMatch(v)||RegExp(r'^@[A-Za-z0-9_.-]{1,60}$').hasMatch(v)||
      RegExp(r'^UC[A-Za-z0-9_-]{22}$').hasMatch(v);
  @override String? pathId(Uri uri){
    final paths=uri.pathSegments;
    if(uri.host=='youtu.be')return paths.firstOrNull;
    if(![home,'youtube.com','m.youtube.com','music.youtube.com'].contains(uri.host))return null;
    if(uri.path=='/watch')return uri.queryParameters['v'];
    if(['live','embed','channel'].contains(paths.firstOrNull))return paths.elementAtOrNull(1);
    if(paths.isNotEmpty&&paths.first.startsWith('@'))return paths.first;
    return null;
  }

  String _text(Object? value){
    final data=_map(value);
    if(data['simpleText']!=null)return _str(data['simpleText']);
    return _rows(data['runs']).map((entry)=>_str(entry['text'])).join();
  }
  Uri? _thumb(Object? data)=>_webUrl(_rows(_map(data)['thumbnails']).lastOrNull?['url']);
  Iterable<Json> _entries(Object? tree,int depth)sync*{
    if(depth>40)return;
    if(tree is Json){
      final item=tree['videoRenderer'];
      if(item is Json){yield item;return;}
      for(final v in tree.values)yield* _entries(v,depth+1);
    }else if(tree is List){
      for(final v in tree)yield* _entries(v,depth+1);
    }
  }
  Future<List<Room>> _page(String path,[Map<String,String>? query])async{
    final body=await http.read(Uri.https(home,path,query),headers:headers,maxBytes:8388608);
    final found=RegExp(r'\bytInitialData\s*=\s*\{').firstMatch(body);
    if(found==null)throw const Failure(Problem.unavailable,'YouTube 未返回公开视频目录');
    final root=_jsonAt(body,found.end-1);
    final list=<Room>[];
    for(final item in _entries(root,0).take(150)){
      final video=_str(item['videoId']);
      final live=_rows(item['badges']).any((r)=>_map(r['metadataBadgeRenderer'])['style']=='BADGE_STYLE_TYPE_LIVE_NOW')||
        _rows(item['thumbnailOverlays']).any((r)=>_map(r['thumbnailOverlayTimeStatusRenderer'])['style']=='LIVE');
      if(!live||!_video.hasMatch(video))continue;
      list.add(Room(RoomId(id,video),name:_text(item['ownerText']??item['shortBylineText']),
        title:_text(item['title']),cover:_thumb(item['thumbnail']),status:Broadcast.live));
    }
    return list;
  }
  @override Future<List<Room>> directory(int page)async=>page==1?await _page('/live'):[];
  @override Future<List<Room>> search(String text,int page)async{
    if(page!=1)return [];
    if(valid(text))return [stub(text)];
    return _page('/results',{'search_query':text,'sp':'EgJAAQ=='});
  }
  Future<(Json,String)> watchPage(String code)async{
    final url=_video.hasMatch(code)?Uri.https(home,'/watch',{'v':code}):
      Uri.https(home,code.startsWith('@')?'/'+code+'/live':'/channel/'+code+'/live');
    final html=await http.read(url,headers:headers,maxBytes:8388608);
    final hit=RegExp(r'\bytInitialPlayerResponse\s*=\s*\{').firstMatch(html);
    if(hit==null)throw const Failure(Problem.unavailable,'视频页没有公开播放信息');
    final data=_map(_jsonAt(html,hit.end-1));
    final condition=_map(data['playabilityStatus'])['status'];
    if(condition=='LOGIN_REQUIRED')throw const Failure(Problem.login,'需要在 YouTube 登录后观看');
    if(condition=='LIVE_STREAM_OFFLINE')throw const Failure(Problem.offline,'频道未开播');
    if(condition!='OK')throw const Failure(Problem.unavailable,'平台限制了当前视频的播放');
    final info=_map(data['videoDetails']);
    if(_video.hasMatch(code)&&info['videoId']!=code)throw const Failure(Problem.unavailable,'视频编号不匹配');
    if(info['isLive']!=true)throw const Failure(Problem.offline,'该视频当前未在直播');
    return (data,html);
  }
  @override Future<StreamInfo> detail(Room room)async{
    final (data,_) = await watchPage(room.id.value);
    final info=_map(data['videoDetails']);
    final media=_map(data['streamingData']);
    final list=<Line>[];
    add(list,media['hlsManifestUrl'],label:'hls');
    for(final track in _rows(media['formats'])){
      if(_str(track['mimeType']).startsWith('video/mp4')&&track['audioQuality']!=null){
        add(list,track['url'],name:_str(track['qualityLabel']),label:'mp4');
      }
    }
    final times=_map(_map(_map(data['microformat'])['playerMicroformatRenderer'])['liveBroadcastDetails']);
    return StreamInfo(Room(room.id,name:_str(info['author']),title:_str(info['title']),userId:_str(info['channelId']),
      cover:_thumb(info['thumbnail']),started:_time(times['startTimestamp']),status:Broadcast.live),list);
  }
}

class SteamBroadcast extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  SteamBroadcast(Transport web):super(web,'steambroadcast','Steam 直播','steamcommunity.com');
  @override bool valid(String name)=>RegExp(r'^7656119\d{10}$').hasMatch(name);
  @override String? pathId(Uri uri)=>uri.host==home&&uri.path.startsWith('/broadcast/watch/')?uri.pathSegments.elementAtOrNull(2):null;
  @override Future<List<Room>> directory(int page)async{
    final raw=await http.read(Uri.https(home,'/apps/allcontenthome',{
      'l':'english','browsefilter':'trend','appHubSubSection':'13','forceanon':'1','p':page.toString(),
      'broadcastsoffset':((page-1)*10).toString(),'numperpage':'10'}),headers:headers);
    final output=<Room>[];
    for(final block in raw.split('Broadcast_Card').skip(1).take(50)){
      final code=RegExp(r'/broadcast/watch/(\d{17})').firstMatch(block)?[1];
      if(code==null||!valid(code))continue;
      final host=RegExp(r'apphub_CardContentAuthorName[^>]*>(?:\s*<a[^>]*>)?\s*([^<]{1,200})',caseSensitive:false).firstMatch(block)?[1]?.trim();
      final thumb=RegExp(r'<img[^>]*\ssrc="(https://[^"]+)"',caseSensitive:false).firstMatch(block)?[1];
      output.add(Room(RoomId(id,code),name:host?.isNotEmpty==true?host!:code,title:title,cover:_webUrl(thumb),status:Broadcast.live));
    }
    return output;
  }
  @override Future<Room> status(Room room)async{
    final info=await data(home,'/broadcast/getbroadcastinfo/',{'steamid':room.id.value,'broadcastid':'0','location':'5'});
    if(![1,42].contains(_number(info['success'])))throw const Failure(Problem.unavailable,'Steam 直播信息不可用');
    final on=[true,1,'1'].contains(info['is_online']);
    return Room(room.id,name:room.name,title:_str(info['title']??room.title),cover:_webUrl(info['thumbnail_url'])??room.cover,
      group:_str(info['app_title']),status:on?Broadcast.live:Broadcast.offline);
  }
  Future<Json> broadcast(String key)async{
    final manifest=await data(home,'/broadcast/getbroadcastmpd/',{'broadcastid':'0','steamid':key,'viewertoken':'0','sessionid':''});
    final state=_str(manifest['success']).toLowerCase();
    if(['offline','unavailable','no_broadcast','not_live'].contains(state))throw const Failure(Problem.offline,'直播已结束');
    if(['missing_subscription','user_restricted'].contains(state))throw const Failure(Problem.login,'请在 Steam 确认直播访问资格');
    if(state!='ready')throw const Failure(Problem.unavailable,'Steam 直播尚未准备好');
    return manifest;
  }
  @override Future<StreamInfo> detail(Room room)async{
    final key=room.id.value;
    final manifest=await broadcast(key);
    final hls=_webUrl(manifest['hls_url']);
    if(hls==null||hls.scheme!='https'||!hls.path.startsWith('/broadcast/'+key+'/')||!hls.path.endsWith('.m3u8'))
      throw const Failure(Problem.unavailable,'Steam 尚未发布播放列表');
    final extra=_str(manifest['cdn_auth_url_parameters']).replaceFirst(RegExp(r'^[?&]'),'');
    if(extra.length>8192||extra.contains('#'))throw const Failure(Problem.malformed,'媒体参数无效');
    final stream=extra.isEmpty?hls:hls.replace(query:[if(hls.query.isNotEmpty)hls.query,extra].join('&'));
    return StreamInfo(Room.read({...room.toJson(),'broadcast':manifest['is_replay']==true?'replay':'live'}),
      [Line(stream,quality:'自动',label:'hls',headers:headers)]);
  }
}

class PandaLive extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  PandaLive(Transport http):super(http,'pandalive','PandaLive','www.pandalive.co.kr');
  @override bool valid(String code)=>RegExp(r'^[a-zA-Z0-9_.-]{1,64}$').hasMatch(code)&&!code.startsWith('.');
  @override String? pathId(Uri uri)=>[home,'pandalive.co.kr'].contains(uri.host)&&uri.pathSegments.firstOrNull=='play'?uri.pathSegments.elementAtOrNull(1):null;
  bool flag(Object? v)=>['Y','1','TRUE'].contains(_str(v).toUpperCase());
  bool available(Json raw)=>raw['type']=='free'&&!flag(raw['isPw'])&&!flag(raw['isAdult']);
  Future<Json> form(String path,Map<String,String> fields)async{
    final raw=await http.read(Uri.https('api.pandalive.co.kr','/v1/'+path),headers:{
      ...headers,'Origin':'https://'+home,'Referer':'https://'+home+(fields['userId']==null?'/live':'/play/'+fields['userId']!)},form:fields);
    final root=_map(jsonDecode(raw));
    if(root['result']==false||root['success']==false)throw const Failure(Problem.unavailable,'平台未开放该场直播');
    return root['data'] is Json?_map(root['data']):root;
  }
  Room? card(Json data){
    final who=_str(data['userId']);
    if(!valid(who)||!available(data))return null;
    return Room(RoomId(id,who),name:_str(data['userNick']??who),title:_str(data['title']),
      avatar:_webUrl(data['userImg']),cover:_webUrl(data['thumbUrl']??data['ivsThumbnail']),
      started:_time(_str(data['startTime']).replaceFirst(' ','T')+'+09:00'),status:Broadcast.live);
  }
  @override Future<List<Room>> directory(int page)async{
    final raw=await form('live/index',{'offset':((page-1)*30).toString(),'limit':'30','orderBy':'hot'});
    return _rows(raw['list']).where((r)=>flag(r['isLive'])).map(card).whereType<Room>().toList();
  }
  @override Future<Room> status(Room room)async{
    final v=await form('member/bj',{'userId':room.id.value,'info':'media'});
    if(_str(_map(v['bjInfo'])['id']).toLowerCase()!=room.id.value.toLowerCase())throw const Failure(Problem.unavailable,'未找到主播');
    if(v['media']==null)return Room.read({...room.toJson(),'broadcast':'offline'}..remove('startedAt'));
    final result=card(_map(v['media']));
    if(result==null||result.id!=room.id)throw const Failure(Problem.login,'该直播不是公开访客场次');
    return result;
  }
  @override Future<StreamInfo> detail(Room room)async{
    final profile=await status(room);
    if(profile.status==Broadcast.offline)throw const Failure(Problem.offline,'主播未开播');
    final reply=await form('live/play',{'action':'watch','userId':room.id.value,'password':'','shareLinkType':''});
    final media=_map(reply['media']);
    if(!available(media)||_str(media['userId']).toLowerCase()!=room.id.value.toLowerCase())throw const Failure(Problem.unavailable,'未取得公开线路');
    final options=_map(reply['PlayList']);
    final lines=<Line>[];
    for(final k in ['hls3','hls2','hls']){
      for(final target in _rows(options[k]).take(16)){
        final uri=_webUrl(target['url']);
        if(uri!=null&&uri.scheme=='https'&&uri.host.endsWith('.live-video.net')&&uri.path.endsWith('.m3u8'))add(lines,uri,label:'hls');
      }
    }
    return StreamInfo(profile,lines);
  }
}
