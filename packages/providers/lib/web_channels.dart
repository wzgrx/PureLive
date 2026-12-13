part of 'astra_providers.dart';

class WeiboLive extends _DirectorySite {
  WeiboLive(Transport http):super(http,'weibo','微博直播','weibo.com');
  @override bool valid(String value)=>RegExp(r'^\d{3,8}:[A-Za-z0-9]{16,48}$').hasMatch(value);
  @override String? pathId(Uri uri){
    if(![home,'www.weibo.com','m.weibo.cn'].contains(uri.host))return null;
    final p=uri.pathSegments;
    if(p.length<5||p[0]!='l'||p[1]!='wblive'||!['m','p'].contains(p[2])||p[3]!='show')return null;
    return p[4];
  }
  Future<Json> request(String kind,Map<String,String> args)async{
    final body=await data(home,'/l/!/2/wblive/'+kind+'.json',args);
    if(_str(body['code'])!='100000'||_str(body['error_code'])!='0')throw const Failure(Problem.unavailable,'微博直播暂未返回可用数据');
    return _map(body['data']);
  }
  @override Future<List<Room>> directory(int page)async{
    final result=await request('pc_recommend/list',{'count':'100','uid':''});
    final cards=<Room>[];
    for(final item in _rows(result['data'])){
      final code=_str(item['liveid']);
      if(!valid(code))continue;
      final owner=_str(item['nickname']);
      cards.add(Room(RoomId(id,code),name:owner,title:owner,userId:_str(item['uid']),
        status:Broadcast.live,cover:_webUrl(item['cover'])));
    }
    return cards.skip((page-1)*30).take(30).toList();
  }
  @override Future<StreamInfo> detail(Room room)async{
    final item=await request('room/show_pc_live',{'live_id':room.id.value});
    final owner=_map(item['user']);
    if(item['liveId']!=room.id.value||room.userId.isNotEmpty&&_str(owner['uid'])!=room.userId)throw const Failure(Problem.malformed,'主播或场次不一致');
    if(_str(item['status'])=='5')throw const Failure(Problem.offline,'这场直播已结束');
    if(_str(item['watch_limit'])!='0'||!['1','true'].contains(_str(item['play_switch'])))throw const Failure(Problem.login,'请通过微博确认观看权限');
    if(_str(item['status'])!='1')throw const Failure(Problem.unavailable,'当前场次没有直播流');
    final lines=<Line>[];
    const tiers={'origin':'原画','uhd':'超高清','fhd':'全高清','hd':'高清','sd':'标清','ld':'流畅'};
    for (final tier in tiers.entries) {
      for(final format in ['flv','hls']) {
        add(lines,item['live_'+tier.key+'_'+format+'_url'],label:format,name:tier.value);
      }
    }
    for (final entry in _rows(item['stream_list']??item['live_stream_list']).take(32)) {
      final identity=_str(entry['live_id']??entry['liveId']);
      if (identity.isNotEmpty && identity!=room.id.value) continue;
      final title=_firstLabel([entry['quality_name'],entry['definition_name'],entry['name']]);
      if (title.isEmpty || title.length>40) continue;
      for(final format in ['flv','hls']) {
        add(lines,entry[format+'_url'],name:title,label:format);
      }
    }
    final playlist=lines.where((v)=>v.label=='hls' && v.uri.path.toLowerCase().endsWith('.m3u8')).firstOrNull;
    if (playlist!=null && lines.map((e)=>e.quality).toSet().length==1) {
      await _variantsFromManifest(playlist,lines);
    }
    final target=Room(room.id,userId:_str(owner['uid']),name:_str(owner['screenName']),title:_str(item['title']),
      avatar:_webUrl(owner['avatar']??owner['profileImageUrl']),cover:_webUrl(item['cover']),started:_time(item['startTime']),status:Broadcast.live);
    return StreamInfo(target,lines);
  }

  Future<void> _variantsFromManifest(Line master,List<Line> output) async {
    try {
      final source=await http.read(master.uri,headers:master.headers,maxBytes:262144)
          .timeout(const Duration(seconds:3));
      if(!source.trimLeft().startsWith('#EXTM3U') || source.contains('#EXT-X-SESSION-KEY:')) return;
      String? pending;
      String videoCodec='';
      for(final line in const LineSplitter().convert(source).take(1024)) {
        final value=line.trim();
        if(value.startsWith('#EXT-X-STREAM-INF:')) {
          pending=null;
          videoCodec='';
          final fields=RegExp(r'(?:[:,])\s*CODECS="([^"]{1,512})"',caseSensitive:false).firstMatch(value)?[1];
          for(final codec in (fields??'').split(',')) {
            final name=codec.trim().toLowerCase().split('.').first;
            videoCodec=switch(name) {
              'avc1'||'avc3'||'h264'=>'h264',
              'hev1'||'hvc1'||'hevc'||'h265'=>'h265',
              'av01'||'av1'=>'av1','vp09'||'vp9'=>'vp9','vp08'||'vp8'=>'vp8',_=>'',
            };
            if (videoCodec.isNotEmpty) break;
          }
          // A detached audio rendition requires the master manifest.
          if(value.contains('AUDIO=') || value.contains('VIDEO=')) continue;
          final height=RegExp(r'(?:[:,])\s*RESOLUTION=\d+x([0-9]{2,5})\b').firstMatch(value)?[1];
          final rate=int.tryParse(RegExp(r'(?:[:,])\s*BANDWIDTH=(\d+)\b').firstMatch(value)?[1]??'');
          if(height!=null) {
            pending=height+'P';
          } else if(rate!=null && rate>=1000) {
            pending=(rate/1000000).toStringAsFixed(2)+' Mbps';
          }
          continue;
        }
        if(pending==null || value.isEmpty || value.startsWith('#')) continue;
        final name=pending;
        pending=null;
        final resolved=master.uri.resolve(value);
        if(resolved.origin!=master.uri.origin || resolved.userInfo.isNotEmpty || resolved.hasFragment) continue;
        add(output,resolved.toString(),name:name,label:'hls',codec:videoCodec);
        if(output.length>=24) break;
      }
    } catch (_) {
      // The live master is still usable without a separately advertised tier.
    }
  }
}

class SeventeenLive extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  SeventeenLive(Transport web):super(web,'17live','17LIVE','17.live');
  static const backend='api-dsa.17app.co';
  final _cursor=<int,String>{1:''};
  @override String? pathId(Uri uri){
    if(![home,'www.17.live'].contains(uri.host))return null;
    return RegExp(r'^/(?:[\w-]+/)?(?:live|profile/r)/([1-9]\d*)/?$',caseSensitive:false).firstMatch(uri.path)?[1];
  }
  @override bool valid(String value)=>RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(value);
  Uri? picture(Object? raw){
    final value=_str(raw);
    if(value.isEmpty)return null;
    if(value.startsWith('https://'))return _webUrl(raw);
    if(value.contains('..')||value.contains(':'))return null;
    return Uri.https('cdn.17app.co',value);
  }
  bool restricted(Json data){
    final plan=data['premiumContent'];
    return plan!=null&&(plan is! Json||_str(plan['premiumType'])!='0');
  }
  Room? card(Json data){
    final key=_str(data['liveStreamID']);
    final owner=_map(data['userInfo']);
    if(!valid(key)||owner.isEmpty||_number(data['status'])!=2||restricted(data))return null;
    if(owner['roomID']!=null&&_str(owner['roomID'])!=key)return null;
    final uid=_str(data['userID']);
    if(uid.isEmpty||uid!=_str(owner['userID']))return null;
    final author=_str(owner['displayName']??owner['openID']);
    return Room(RoomId(id,key),name:author,title:_str(data['caption']??author),userId:uid,
      avatar:picture(owner['picture']),cover:picture(data['coverPhoto']??data['thumbnail']),
      started:_time(data['beginTime']),status:Broadcast.live);
  }
  @override Future<List<Room>> directory(int page)async{
    final cursor=_cursor[page];
    if(cursor==null)return [];
    final reply=await data(backend,'/api/v1/sections',{'count':'20','typeTab':'2','region':'JP','cursor':cursor});
    if(page==1)_cursor.removeWhere((i,_)=>i>1);
    final next=_str(reply['cursor']);
    if(next.isNotEmpty&&next!=cursor&&next.length<=1024)_cursor[page+1]=next;
    final result=<Room>[];
    for(final shelf in _rows(reply['sections'])){
      if(['TopBanner','ArchiveVideo','Vod'].contains(shelf['id']))continue;
      for(final slot in _rows(shelf['grids'])){
        final row=card(_map(slot['stream']));
        if(row!=null)result.add(row);
      }
    }
    return result;
  }
  Future<Json> liveInfo(String key)async{
    final info=await data(backend,'/api/v1/lives/'+key);
    if(_str(info['status'])=='0')throw const Failure(Problem.offline,'主播已下播');
    if(restricted(info))throw const Failure(Problem.login,'该房间需要在 17LIVE 确认观看资格');
    if(card(info)?.id.value!=key)throw const Failure(Problem.unavailable,'未找到当前直播间');
    return info;
  }
  @override Future<StreamInfo> detail(Room room)async{
    final info=await liveInfo(room.id.value);
    final item=card(info)!;
    final providers=_map(info['pullURLsInfo'])['rtmpURLs']??info['rtmpUrls'];
    final lines=<Line>[];
    const keys={'原画':['urlLowQuality','webUrlLowQuality','urlHighQuality'],
      '增强高清':['urlQualityEnhancedHD'],'高清':['urlLowBitrateHD','webUrl','url'],'H.264':['url264']};
    for(final level in keys.entries){
      for(final entry in _rows(providers).take(12)){
        for(final k in level.value){
          final uri=_webUrl(entry[k]);
          if(uri==null||!uri.host.endsWith('.17app.co')||!uri.host.contains('pull-rtmp')||!uri.path.endsWith('.flv'))continue;
          add(lines,uri.replace(scheme:'https'),name:level.key,label:'flv',codec:k=='url264'?'avc':'',audio:_number(info['audioOnly'])==1);
        }
      }
    }
    return StreamInfo(item,lines);
  }
}

class TikTokLive extends _DirectorySite implements AreaSource {
  TikTokLive(Transport web,{this.visitor}):super(web,'tiktok','TikTok LIVE','www.tiktok.com');
  final TikTokDirectory? visitor;
  final _views = <String,_TikSnapshot>{};
  final _opening = <String,Future<_TikSnapshot>>{};
  @override Set<Capability> get capabilities=>{...super.capabilities,Capability.categories,Capability.chat};
  @override String? pathId(Uri uri){
    if(![home,'tiktok.com','m.tiktok.com'].contains(uri.host))return null;
    final p=uri.pathSegments;
    if(p.isEmpty||!p.first.startsWith('@')||p.length>1&&!['live',''].contains(p[1]))return null;
    return p.first.substring(1);
  }
  @override bool valid(String v)=>RegExp(r'^[A-Za-z0-9_][A-Za-z0-9._]{0,23}$').hasMatch(v)&&!v.endsWith('.');
  @override Future<List<Room>> directory(int page)=>_feed('',page);
  @override Future<List<Room>> area(String area,int page)=>_feed(area,page);
  @override Future<Map<String,String>> categories() async {
    final data = await _view('',refresh:true);
    if (data.tabs.isEmpty) throw const Failure(Problem.unavailable,'TikTok 暂未展示分类，请查看热门或使用直播链接');
    return data.tabs;
  }
  @override Future<List<Room>> search(String text,int page) async{
    if(page!=1)return [];
    final name=text.replaceFirst(RegExp(r'^@'),'').toLowerCase();
    if(!valid(name))throw const Failure(Problem.malformed,'请输入用户名或 @用户名');
    return [await status(stub(name))];
  }
  @override Future<StreamInfo> detail(Room room)async{
    final slug=room.id.value.toLowerCase();
    final result=await data(home,'/api-live/user/room/',{'aid':'1988','sourceType':'54','staleTime':'600000','uniqueId':slug});
    final payload=_map(result['data']);
    final user=_map(payload['user']),live=_map(payload['liveRoom']);
    if (result['regionRestricted']==true || payload['regionRestricted']==true ||
        live['regionRestricted']==true || user['regionRestricted']==true) {
      throw const Failure(Problem.unavailable,'TikTok 在当前地区未开放此直播');
    }
    if (live['ageRestricted']==true || live['isAgeRestricted']==true) {
      throw const Failure(Problem.login,'TikTok 要求在官网确认观看资格');
    }
    if(_str(user['uniqueId']).toLowerCase()!=slug)throw const Failure(Problem.unavailable,'未能确认 TikTok 账号');
    if(user['secret']==true||_number(live['liveSubOnly'])==1||_number(_map(live['paidEvent'])['paid_type'])>0)
      throw const Failure(Problem.login,'该直播不是公开访客场次');
    final state=_number(live['status']??user['status']);
    if(state==4)throw const Failure(Problem.offline,'该主播未开播');
    if(state!=2)throw const Failure(Problem.unavailable,'当前直播状态未知');
    final lines=<Line>[];
    for(final key in ['streamData','hevcStreamData']){
      final pull=_map(_map(live[key])['pull_data']);
      final levels=_rows(_map(pull['options'])['qualities']);
      final names={for(final row in levels)_str(row['sdk_key']):_str(row['name'])};
      final raw=pull['stream_data'];
      if(raw is! String||raw.isEmpty||raw.length>4194304)continue;
      Json tiers;
      try{tiers=_map(_map(jsonDecode(raw))['data']);}on FormatException{continue;}
      for(final entry in tiers.entries){
        if(entry.key=='ao')continue;
        final track=_map(_map(entry.value)['main']);
        for(final proto in ['flv','hls']){
          final url=_webUrl(track[proto]);
          if(url==null||!['tiktokcdn.com','tiktokv.com','byteoversea.com','tiktokcdn-us.com','tiktokcdn-eu.com'].any((s)=>url.host==s||url.host.endsWith('.'+s)))continue;
          add(lines,url,label:proto,name:names[entry.key]??entry.key,codec:key=='streamData'?'h264':'h265');
        }
      }
    }
    final target=Room(room.id,userId:_str(user['id']),name:_str(user['nickname']??slug),title:_str(live['title']),
      avatar:_webUrl(user['avatarLarger']??user['avatarThumb']),cover:_webUrl(live['cover']),started:_time(live['startTime']),
      areaId:room.areaId,group:room.group,status:Broadcast.live);
    return StreamInfo(target,lines);
  }
}
