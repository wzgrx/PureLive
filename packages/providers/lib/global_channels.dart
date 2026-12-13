part of 'astra_providers.dart';

/// Public listings and playback share the same stable channel code. Access
/// conditions are mapped to explicit UI states rather than retrying indefinitely.
class Soop extends _DirectorySite implements VariantSource,AccountSnapshotSource {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Soop(Transport web,{this.language}):super(web,'soop','SOOP','play.sooplive.com');
  static const api='live.sooplive.com';
  final String Function()? language;
  String get _locale {
    final name=(language?.call()??'zh-CN').replaceAll('_','-');
    return RegExp(r'^[a-zA-Z]{2,3}(?:-[a-zA-Z0-9]{2,8}){0,2}$').hasMatch(name)?name:'zh-CN';
  }
  String _title(Json row,String key,String fallback) {
    final translated=row[key+(key=='TITLE'?'_TRANSLATE':'_translate')];
    return _firstLabel([if (translated is String) translated,row[key],fallback]);
  }

  @override
  Future<Map<RoomId,Room>> statusBatch(List<Room> rooms) async {
    final auth=http;
    if (auth is! AccountContext || !await auth.hasLogin()) return {};
    final ids={for(final card in rooms)
      if(card.id.source==id && valid(card.id.value)) card.id:card};
    if (ids.length<2) return {};
    final generation=auth.generation;
    final lang=_locale;
    final raw=await auth.read(Uri.https('myapi.sooplive.com','/api/favorite'),
        headers:{...headers,'Origin':'https://www.sooplive.com','Referer':'https://www.sooplive.com/'},
        maxBytes:8*1024*1024);
    if (generation!=auth.generation || lang!=_locale) {
      throw const Failure(Problem.cancelled,'关注列表已切换，请重新刷新');
    }
    final payload=_map(jsonDecode(raw));
    final groups=payload['data'];
    if (groups is! List || (payload['code']!=null &&
        !const {'0','1'}.contains(_str(payload['code'])))) return {};
    final result=<RoomId,Room>{};
    final versions=<RoomId,String>{};
    final conflict=<RoomId>{};
    int count=0;
    for (final group in groups) {
      for (final item in group is List?group:[group]) {
        if (++count>20000) return {};
        final row=_map(item);
        final code=_str(row['user_id']).trim().toLowerCase();
        if (!valid(code) || row['is_live'] is! bool) continue;
        final key=RoomId(id,code);
        final old=ids[key];
        if (old==null || conflict.contains(key)) continue;
        final live=row['is_live']==true;
        final info=row['broad_info'];
        final data=_map(info is List ? info.firstOrNull:info);
        final bno=live?_str(data['broad_no']).trim():'';
        final owner=_str(data['user_id']).trim().toLowerCase();
        if (live && !RegExp(r'^[1-9]\d{0,23}$').hasMatch(bno) ||
            owner.isNotEmpty && owner!=code) continue;
        if (versions.containsKey(key)) {
          if (versions[key]!=bno) {conflict.add(key);result.remove(key);}
          continue;
        }
        versions[key]=bno;
        final date=_time(_str(data['broad_start']).replaceFirst(' ','T')+'+09:00');
        result[key]=Room(old.id,name:_firstLabel([row['user_nick'],old.name,code]),
          title:live?_title(data,'broad_title',old.title):old.title,
          cover:live?(_webUrl(data['broad_img'])??old.cover):old.cover,
          avatar:_webUrl(row['profile_image'])??old.avatar??thumb(code),
          userId:old.userId,group:old.group,areaId:old.areaId,link:old.link,
          started:live && date!=null && !date.isAfter(DateTime.now())?date:null,
          status:live?Broadcast.live:Broadcast.offline);
      }
    }
    return result;
  }
  @override bool valid(String value)=>RegExp(r'^[a-zA-Z0-9_-]{2,32}$').hasMatch(value);
  @override String? pathId(Uri uri){
    if(!{home,'www.sooplive.com','ch.sooplive.com','play.afreecatv.com','bj.afreecatv.com',
        'www.sooplive.co.kr','ch.sooplive.co.kr','play.sooplive.co.kr'}.contains(uri.host))return null;
    if(uri.pathSegments.length == 3 && uri.pathSegments.first == 'station' && uri.pathSegments.last == 'vod') {
      return uri.pathSegments[1];
    }
    return uri.pathSegments.firstOrNull;
  }
  @override Map<String,String> get headers {
    final tag=_locale;
    final primary=tag.split('-').first;
    return {...super.headers,'Origin':'https://'+home,
      'Accept-Language':primary==tag?tag:tag+','+primary+';q=0.9'};
  }
  void _sameLocale(String requested) {
    if (requested!=_locale) throw const Failure(Problem.cancelled,'语言已切换，请重新刷新');
  }
  Uri thumb(String code)=>Uri.https('stimg.sooplive.co.kr','/LOGO/'+code.substring(0,2)+'/'+code+'/'+code+'.jpg');
  @override Future<List<Room>> directory(int page)async{
    final languageAtStart=_locale;
    final response=await data(api,'/api/main_broad_list_api.php',{
      'selectType':'action','selectValue':'all','orderType':'view_cnt','pageNo':page.toString(),'lang':'ko_KR'
    });
    _sameLocale(languageAtStart);
    return _listing(response['broad']);
  }
  List<Room> _listing(Object? raw){
    final cards=<Room>[];
    for(final row in _rows(raw)){
      final code=_str(row['user_id']??row['bj_id']);
      if (!valid(code) || _number(row['broad_grade'])>=19) continue;
      final restricted=row['is_password']=='Y' ? ListingNotice.password :
          _str(row['subscription_only'])=='1' ? ListingNotice.subscribers : null;
      cards.add(Room(RoomId(id,code),name:_str(row['user_nick']??row['bj_nick']??code),
        online:Room.count(row['total_view_cnt']??row['view_cnt']??row['VIEW_CNT']),
        listingNotice:restricted,
        title:_title(row,'broad_title',''),cover:_webUrl(row['broad_thumb']),avatar:thumb(code),
        started:_time(_str(row['broad_start']).replaceFirst(' ','T')+'+09:00'),
        group:_str(row['category_name']),status:Broadcast.live));
    }
    return cards;
  }
  @override Future<List<Room>> search(String text,int page)async{
    final languageAtStart=_locale;
    final response=await data('sch.sooplive.com','/api.php',{
      'l':'DF','m':'liveSearch','c':'UTF-8','w':'webk','isMobile':'0','onlyParent':'1','szType':'json',
      'szOrder':'score','szKeyword':text,'nPageNo':page.toString(),'nListCnt':'30','tab':'live',
      'location':'total_search','isHashSearch':'0','v':'2.0'
    });
    _sameLocale(languageAtStart);
    final result=_listing(response['REAL_BROAD']);
    if(result.isEmpty&&page==1&&valid(text))result.add(stub(text));
    return result;
  }
  Future<Json> _session(String code,{String broadcast='',String level='HD'})async{
    final languageAtStart=_locale;
    final raw=await http.read(Uri.https(api,'/afreeca/player_live_api.php',{'bjid':code}),
      headers:{...headers,'Referer':'https://'+home+'/'+code},
      form:{'bid':code,'bno':broadcast,'type':broadcast.isEmpty?'live':'aid',
        'pwd':'','player_type':'html5','stream_type':'common','quality':level,
        'mode':'landing','from_api':'0','is_revive':'false'});
    _sameLocale(languageAtStart);
    final info=_map(_map(jsonDecode(raw))['CHANNEL']);
    final result=_str(info['RESULT']);
    if(result=='-6')throw const Failure(Problem.login,'该直播需要在 SOOP 登录并完成年龄验证');
    if(result=='-8'||_str(info['BPWD'])=='1')throw const Failure(Problem.login,'需要先在 SOOP 输入房间密码');
    if(result=='-14')throw const Failure(Problem.login,'该主播限制为订阅者观看');
    if(result=='0'&&broadcast.isEmpty)throw const Failure(Problem.offline,'该主播未开播');
    if(result!='1')throw const Failure(Problem.unavailable,'暂未取得 SOOP 播放权限');
    return info;
  }
  Room _card(Room original,Json state)=>Room(original.id,name:_str(state['BJNICK']??original.name),
    online:Room.count(state['VIEW_CNT'])??original.online,
    title:_title(state,'TITLE',original.title),avatar:thumb(original.id.value),
    group:original.group,cover:original.cover,started:original.started,
    status:state['VIEWPRESET']==null?Broadcast.offline:Broadcast.live);
  @override Future<Room> status(Room room)async{
    if(!valid(room.id.value))throw const Failure(Problem.malformed,'频道标识无效');
    try{return _card(room,await _session(room.id.value));}on Failure catch(e){
      if(e.kind!=Problem.offline)rethrow;
      return Room.read({...room.toJson(),'broadcast':'offline'}..remove('startedAt'));
    }
  }
  @override Future<StreamInfo> detail(Room room)=>variant(room,level:'',route:'',codec:'auto');
  @override Future<StreamInfo> variant(Room room,{required String level,required String route,required String codec})async{
    final code=room.id.value;
    final info=await _session(code);
    final card=_card(room,info);
    if(card.status==Broadcast.offline)throw const Failure(Problem.offline,'该主播未开播');
    final broadcast=_str(info['BNO']);
    final manager=_webUrl(info['RMD']);
    if(manager==null||!manager.host.endsWith('.sooplive.com')||manager.hasPort||
        !RegExp(r'^\d{1,24}$').hasMatch(broadcast))throw const Failure(Problem.unavailable,'没有可用的播放分配服务');
    final items=_rows(info['VIEWPRESET']);
    final qualities={for(final item in items)
      if(RegExp(r'^[a-zA-Z0-9_-]{1,24}$').hasMatch(_str(item['name'])))
        _str(item['name']):_str(item['label']??item['label_resolution']??item['name'])};
    if(qualities.isEmpty)throw const Failure(Problem.unavailable,'主播尚未提供播放档位');
    final tier=qualities.containsKey(level)?level:qualities.containsKey('original')?'original':qualities.keys.last;
    final access=await _session(code,broadcast:broadcast,level:tier);
    final authorization=_str(access['AID']);
    if(authorization.isEmpty)throw const Failure(Problem.unavailable,'没有可用的播放凭据');
    final preferred=_str(info['CDN']);
    final providers={
      if(RegExp(r'^[a-z0-9_]+$').hasMatch(preferred))preferred,
      'gcp_cdn','gs_cdn_pc_web','lg_cdn_pc_web',
    }.take(3);
    final base=manager.replace(scheme:'https',path:manager.path.replaceFirst(RegExp(r'/$'),'')+'/broad_stream_assign.html');
    Future<Line?> resolveCdn(String cdn)async{
      try{
        final raw=await http.read(base.replace(queryParameters:{
          'return_type':cdn,'broad_key':broadcast+'-common-'+tier+'-hls'
        }),headers:headers).timeout(const Duration(seconds:4));
        final result=_map(jsonDecode(raw));
        if(_str(result['result'])!='1')return null;
        final url=_webUrl(result['view_url']);
        if(url==null||url.scheme!='https')return null;
        final signed=url.replace(queryParameters:{...url.queryParameters,'aid':authorization});
        return Line(signed,quality:qualities[tier]!,label:'hls',headers:headers);
      }catch(_){return null;}
    }
    final choices=await Future.wait(providers.map(resolveCdn));
    final distinct={for(final choice in choices.whereType<Line>())choice.uri:choice};
    if(distinct.isEmpty)throw const Failure(Problem.transport,'SOOP 线路未响应，请稍后重试');
    return StreamInfo(card,distinct.values,levels:qualities,currentLevel:tier);
  }
}

class Kick extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  Kick(Transport http):super(http,'kick','Kick','kick.com');
  @override bool valid(String value)=>RegExp(r'^[a-zA-Z0-9_-]{1,40}$').hasMatch(value)&&
      !{'categories','browse','search','clips','video','videos','settings'}.contains(value.toLowerCase());
  @override String? pathId(Uri uri)=>[home,'www.kick.com'].contains(uri.host)?uri.pathSegments.firstOrNull:null;
  Room? _card(Json row,Json channel){
    final code=_str(channel['slug']);
    if(!valid(code)||channel['is_banned']==true||row['is_mature']==true)return null;
    final user=_map(channel['user']);
    return Room(RoomId(id,code),name:_str(user['username']??code),title:_str(row['session_title']),
      avatar:_webUrl(user['profile_pic']),cover:_webUrl(_map(row['thumbnail'])['src']??row['thumbnail']),
      group:_str(_rows(row['categories']).firstOrNull?['name']),
      started:_time(row['start_time']??row['created_at']),status:Broadcast.live);
  }
  @override Future<List<Room>> directory(int page)async{
    final result=await data(home,'/stream/livestreams/en',{'page':page.toString(),'limit':'30','sort':'desc'});
    return [for(final v in _rows(result['data']))if(v['is_live']!=false) ...[_card(v,_map(v['channel']))].whereType<Room>()];
  }
  @override Future<StreamInfo> detail(Room room)async{
    final channel=await data(home,'/api/v2/channels/'+room.id.value.toLowerCase());
    if(channel['is_banned']==true)throw const Failure(Problem.unavailable,'频道暂停服务');
    final live=channel['livestream'];
    if(live==null&&channel['slug']!=null)throw const Failure(Problem.offline,'主播已下播');
    final resolved=_card(_map(live),channel);
    if(resolved==null||resolved.id!=room.id)throw const Failure(Problem.unavailable,'频道不可用');
    final url=_webUrl(channel['playback_url']);
    if(url==null||url.scheme!='https'||!url.path.endsWith('.m3u8'))throw const Failure(Problem.unavailable,'未提供可用的播放列表');
    return StreamInfo(resolved,[Line(url,label:'hls',headers:headers,quality:'自动')]);
  }
}

class TwitCasting extends _DirectorySite {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat};
  TwitCasting(Transport http):super(http,'twitcasting','TwitCasting','twitcasting.tv');
  @override bool valid(String value)=>RegExp(r'^(?:c:)?[a-zA-Z0-9_]{1,64}$').hasMatch(value);
  @override String? pathId(Uri uri)=>uri.host==home?uri.pathSegments.firstOrNull:null;
  List<Room>? _listing;
  @override Future<List<Room>> directory(int page)async{
    if(page>2)return [];
    if(page==1||_listing==null){
      final raw=await data('frontendapi.twitcasting.tv','/top/category',{'id':'','count':'60'});
      final cards=<Room>[];
      for(final movie in _rows(raw['movies'])){
        final code=_str(movie['user_screen_name']);
        if(!valid(code)||movie['is_locked']==true||movie['is_deleted']==true||movie['is_live']!=true)continue;
        final elapsed=_number(movie['elapsed_time']);
        cards.add(Room(RoomId(id,code),name:_str(movie['user_name']??code),
          title:_str(movie['title']??movie['telop']),cover:_webUrl(movie['thumbnail_url']),
          avatar:_webUrl(movie['user_icon_url']),status:Broadcast.live,
          online:Room.count(movie['current_viewer_count']),
          started:elapsed>0&&elapsed<2592000?DateTime.now().subtract(Duration(seconds:elapsed)):null));
      }
      _listing=cards;
    }
    return _listing!.skip((page-1)*30).take(30).toList();
  }
  @override Future<StreamInfo> detail(Room room)async{
    final root=await data(home,'/streamserver.php',{'target':room.id.value,'mode':'client','player':'pc_web'});
    final movie=_map(root['movie']);
    if(movie['live']==false)throw const Failure(Problem.offline,'主播已下播');
    final movieId=_str(movie['id']);
    if(_number(movieId)<=0)throw const Failure(Problem.unavailable,'当前未提供公开直播');
    final variants=_map(_map(root['tc-hls'])['streams']);
    final lines=<Line>[];
    for(final key in ['high','medium','low']){
      final uri=_webUrl(variants[key]);
      if(uri==null||uri.scheme!='https'||!(uri.host==home||uri.host.endsWith('.'+home))||
        !uri.path.contains('/streams/'+movieId+'/')||!uri.path.endsWith('.m3u8'))continue;
      add(lines,uri,label:'hls',name:key);
    }
    return StreamInfo(Room.read({...room.toJson(),'broadcast':'live'}),lines);
  }
}
