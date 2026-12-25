part of 'astra_providers.dart';

/// Public listings and playback share the same stable channel code. Access
/// conditions are mapped to explicit UI states rather than retrying indefinitely.
class Soop extends _DirectorySite implements VariantSource,AccountSnapshotSource,AreaSource,
    PagedRoomDirectory,PagedRoomSearch,LocalizedDirectory {
  @override Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};
  Soop(Transport web,{this.language}):super(web,'soop','SOOP','play.sooplive.com');
  static const api='live.sooplive.com';
  final String Function()? language;
  @override String get catalogLanguage=>_locale;
  @override String get broadcastFilter=>'';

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
    if (auth is! AccountContext) return {};
    final ids={for(final card in rooms)
      if(card.id.source==id && valid(card.id.value)) card.id:card};
    if (ids.length<2) return {};
    final generation=auth.generation;
    final lang=_locale;
    final deadline=RequestDeadline(const Duration(seconds:5));
    void verify() {
      if (generation!=auth.generation || lang!=_locale) {
        throw const Failure(Problem.cancelled,'关注列表已切换，请重新刷新');
      }
      if (deadline.expired) throw const Failure(Problem.transport,'连接超时，请检查网络后重试');
    }
    final loggedIn=await auth.hasLogin().timeout(deadline.remaining);
    verify();
    if (!loggedIn) return {};
    final url=Uri.https('myapi.sooplive.com','/api/favorite');
    final fields={...headers,'Origin':'https://www.sooplive.com','Referer':'https://www.sooplive.com/'};
    const limit=8*1024*1024;
    final request=switch(auth) {
      final DeadlineTransport timed=>timed.read(url,headers:fields,maxBytes:limit,deadline:deadline),
      _=>auth.read(url,headers:fields,maxBytes:limit),
    };
    final raw=await request.timeout(deadline.remaining);
    verify();
    final payload=_map(jsonDecode(raw));
    if (const {'-10000','-6'}.contains(_str(payload['code']))) {
      throw const Failure(Problem.login,'登录已过期');
    }
    final groups=payload['data'];
    if (groups is! List || (payload['code']!=null &&
        !const {'0','1'}.contains(_str(payload['code'])))) return {};
    final result=<RoomId,Room>{};
    final conflict=<RoomId>{};
    void reject(RoomId key) {
      conflict.add(key);
      result.remove(key);
    }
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
        // An array is a single programme wrapper, not a ranked list.
        // A contradictory duplicate must also retract an earlier good row.
        final data=_map(info is List?info.singleOrNull:info);
        final bno=live?_occurrenceNumber(data['broad_no']):'';
        final owner=_str(data['user_id']).toLowerCase();
        if (info is List && info.length>1 || live && (bno.isEmpty || bno.length>24) ||
            owner.isNotEmpty && owner!=code || !live && old.listingNotice==ListingNotice.restricted) {
          reject(key);
          continue;
        }
        final date=live?_started(data['broad_start']):null;
        final notice=live?_notice(data):null;
        final prior=result[key];
        if (prior!=null) {
          if (prior.broadcastId!=bno || prior.listingNotice!=notice ||
              prior.started!=null && date!=null && prior.started!=date) reject(key);
          continue;
        }
        final same=live && old.liveOccurrence==bno;
        final area=live?_areaCode(data['broad_cate_no']??data['category_no']):'';
        final name=_hostName(row['user_nick'],old.name.isEmpty?code:old.name);
        result[key]=Room(old.id,name:name,
          title:live?_hostName(_title(data,'broad_title',''),same?old.title:name):old.title,
          cover:live?(_webUrl(data['broad_img'])??(same?old.cover:null)??
              Uri.https('liveimg.sooplive.co.kr','/m/'+bno)):old.cover,
          avatar:_webUrl(row['profile_image'])??old.avatar??thumb(code),
          online:live?(_viewers(data)??(same?old.online:null)):null,broadcastId:bno,
          userId:code,listingNotice:notice,group:live?_hostName(data['broad_cate_name']??data['category_name'],
              area.isEmpty || area==old.areaId?old.group:''):old.group,
          areaId:area.isEmpty?old.areaId:area,link:old.link??Uri.https(home,'/'+code),
          facts:LiveRoomFacts(channel:code,anchorId:code,introduction:old.facts?.introduction??''),
          started:date??(same?old.started:null),
          status:live?Broadcast.live:Broadcast.offline);
      }
    }
    verify();
    return result;
  }
  @override bool valid(String value)=>SoopLink.valid(value);
  @override String? pathId(Uri uri)=>SoopLink.parse(uri);
  @override Map<String,String> get headers {
    final tag=_locale;
    final primary=tag.split('-').first;
    return {...super.headers,'Origin':'https://'+home,
      'Accept-Language':primary==tag?tag:tag+','+primary+';q=0.9'};
  }
  void _sameLocale(String requested) {
    if (requested!=_locale) throw const Failure(Problem.cancelled,'语言已切换，请重新刷新');
  }
  Uri? thumb(String code)=>code.length<2?null:Uri.https('stimg.sooplive.co.kr','/LOGO/'+code.substring(0,2)+'/'+code+'/'+code+'.jpg');
  String _areaCode(Object? raw) {
    final value=_str(raw);
    return RegExp(r'^[0-9]{1,8}$').hasMatch(value) && _number(value)>0?value.padLeft(8,'0'):'';
  }

  static bool _yes(Object? value)=>const {'true','y','yes','1'}.contains(_str(value).toLowerCase());

  static ListingNotice? _notice(Json row) {
    if (_yes(row['is_password'])) return ListingNotice.password;
    final subscribers=row['subscription_only'];
    if (_yes(subscribers) || _number(subscribers)>0) return ListingNotice.subscribers;
    if (_number(row['broad_grade']??row['grade'])>=19) return ListingNotice.restricted;
    return null;
  }

  static DateTime? _started(Object? raw) {
    final match=RegExp(r'^(\d{4})-(\d\d)-(\d\d)[ T](\d\d):(\d\d)(?::(\d\d)(?:\.\d+)?)?$')
        .firstMatch(_str(raw));
    if (match==null) return null;
    final parts=[for(var i=1;i<=6;i++) _number(match[i])];
    final local=DateTime.utc(parts[0],parts[1],parts[2],parts[3],parts[4],parts[5]);
    if (parts[0]<2000 || local.month!=parts[1] || local.day!=parts[2] ||
        local.hour!=parts[3] || local.minute!=parts[4] || local.second!=parts[5]) return null;
    final time=local.subtract(const Duration(hours:9));
    return time.isAfter(DateTime.now())?null:time;
  }

  static int? _viewers(Json row) {
    int? zero;
    int? number(String key)=>Room.count(_str(row[key]).replaceAll('，',','));
    for (final key in const ['total_view_cnt','current_sum_viewer','view_cnt','VIEW_CNT']) {
      final value=number(key);
      if (value==null) continue;
      if (value>0) return value;
      zero=0;
    }
    for (final keys in const [('pc_view_cnt','mobile_view_cnt'),('current_view_cnt','m_current_view_cnt')]) {
      final left=number(keys.$1),right=number(keys.$2);
      if (left==null && right==null) continue;
      final value=(left??0)+(right??0);
      if (value>0) return value;
      zero=0;
    }
    return zero;
  }

  // Catalogue codes, unlike account ids, require eight digits including
  // leading zeroes. Keep the localized label out of the saved key.
  Map<String,String> _labels=const {};
  String? _languageOfLabels;
  int _catalogueGeneration=0;

  Json _catalogueData(Json body) {
    final result=body['result'];
    final data=_map(body['data']);
    if (result!=null && _str(result)!='1' || data['list'] is! List) {
      throw const Failure(Problem.malformed,'SOOP 分区列表格式异常');
    }
    return data;
  }

  @override
  Future<Map<String,String>> categories() async {
    final start=_locale;
    final generation=++_catalogueGeneration;
    final labels=<String,String>{};
    final pictures=<String,Uri>{};
    for (var page=1;page<=20;page++) {
      if (generation!=_catalogueGeneration) throw const Failure(Problem.cancelled,'分区已刷新');
      try {
        final response=await data('sch.sooplive.com','/api.php',{
          'm':'categoryList','szKeyword':'','szOrder':'view_cnt',
          'nPageNo':'$page','nListCnt':'120','nOffset':'0','szPlatform':'pc',
        }).timeout(const Duration(seconds:5));
        _sameLocale(start);
        final section=_catalogueData(response);
        final rows=_rows(section['list']);
        final before=labels.length;
        for (final row in rows) {
          final code=_areaCode(row['category_no']);
          final name=_hostName(_title(row,'category_name',''),'');
          if (code.isNotEmpty && name.isNotEmpty && name.length<=140) {
            labels.putIfAbsent(code,()=>name);
            _areaPicture(pictures,code,row['cate_img']);
          }
        }
        final more=section['is_more']==null?rows.length>=120:_yes(section['is_more']);
        if (!more || labels.length==before) break;
      } on Exception catch (e) {
        if (page==1 || e is Failure && e.kind==Problem.cancelled) rethrow;
        break;
      }
    }
    _sameLocale(start);
    if (generation!=_catalogueGeneration) throw const Failure(Problem.cancelled,'分区已刷新');
    _labels=Map.unmodifiable(labels);
    _languageOfLabels=start;
    return AreaLabels({for (final row in labels.entries) row.key:'热门 · '+row.value},pictures);
  }

  // A search response may have an empty REAL_BROAD and 30 unrelated
  // EXTRA_BROAD hits. Keep those and their counts out of the room feed.
  RoomQuery _localizedPages(Future<RoomSearchPage> Function(int) fetch) {
    final locale=_locale;
    final read=_numberedRooms(this,fetch,limit:10000);
    return (page) async {
      _sameLocale(locale);
      final result=await read(page);
      _sameLocale(locale);
      return result;
    };
  }

  @override
  RoomQuery openDirectory({String? area}) {
    if (area==null) return _localizedPages(_mainPage);
    final code=_areaCode(area);
    if (code.isEmpty) throw const Failure(Problem.malformed,'SOOP 分区或页码无效');
    return _localizedPages((page)=>_areaPage(code,page));
  }

  @override
  RoomQuery openRoomSearch(String keyword) {
    final direct=recognize(keyword);
    if (direct!=null) return (page) async=>(rooms:page==1?[direct]:<Room>[],more:false);
    final text=keyword.trim();
    if (!_searchWords(text,limit:512)) return (page) async=>_noHits;
    return _localizedPages((page)=>_searchPage(text,page));
  }

  // Keep the original stateless numbered API for direct callers. The UI
  // uses a reader per tab, so a refresh cannot move a different tab.
  @override
  Future<List<Room>> area(String area,int page) async {
    final code=_areaCode(area);
    if (code.isEmpty || page<1 || page>100000) throw const Failure(Problem.malformed,'SOOP 分区或页码无效');
    return (await _areaPage(code,page)).rooms;
  }

  Future<RoomSearchPage> _areaPage(String code,int page) async {
    final start=_locale;
    final response=await data('sch.sooplive.com','/api.php',{
      'm':'categoryContentsList','szType':'live','nPageNo':'$page','nListCnt':'30',
      'szPlatform':'pc','szOrder':'view_cnt_desc','szCateNo':code,
    });
    _sameLocale(start);
    final section=_catalogueData(response);
    final raw=section['list'] as List;
    return (rooms:_listing(raw,area:code),
        more:raw.isNotEmpty && (section['is_more']==null?raw.length>=30:_yes(section['is_more'])));
  }

  @override
  Future<List<Room>> directory(int page) async =>
      page<1 || page>100000 ? const <Room>[] : (await _mainPage(page)).rooms;

  Future<RoomSearchPage> _mainPage(int page) async {
    final languageAtStart=_locale;
    final response=await data(api,'/api/main_broad_list_api.php',{
      'selectType':'action','selectValue':'all','orderType':'view_cnt','pageNo':page.toString(),'lang':'ko_KR'
    });
    _sameLocale(languageAtStart);
    final raw=response['broad'];
    final rooms=_listing(raw);
    // main_broad_list_api pages are 60 rows before filtering. cnt is
    // this page's length, not a page size (the last page can be short).
    final total=Room.count(response['total_cnt']);
    final more=raw is List && raw.isNotEmpty &&
        (total==null || total==0 ? raw.length>=60 : (page-1)*60+raw.length<total);
    return (rooms:rooms,more:more);
  }

  List<Room> _listing(Object? raw,{String area=''}) {
    if (raw is! List) throw const Failure(Problem.malformed,'SOOP 未返回直播列表');
    final cards=<RoomId,Room>{};
    for (final row in raw.whereType<Json>()) {
      final code=_str(row['user_id']??row['bj_id']).toLowerCase();
      if (!valid(code) || _number(row['broad_grade']??row['grade'])>=19) continue;
      final restricted=_notice(row);
      final key=RoomId(id,code);
      final category=_areaCode(row['broad_cate_no']??row['category_no']);
      final current=category.isNotEmpty?category:area;
      final known=_languageOfLabels==_locale?_labels[current]:null;
      cards.putIfAbsent(key,()=>Room(key,
        name:_hostName(_firstLabel([row['user_nick'],row['bj_nick']]),code),
        online:_viewers(row),listingNotice:restricted,
        title:_hostName(_title(row,'broad_title',''),''),
        cover:_webUrl(row['thumbnail'])??_webUrl(row['broad_thumb'])??_webUrl(row['broad_img']),
        avatar:_webUrl(row['user_profile_img'])??thumb(code),
        started:_started(row['broad_start']),
        group:_hostName(_firstLabel([row['category_name'],row['broad_cate_name'],
            row['standard_broad_cate_name'],known]),''),
        link:Uri.https(home,'/'+code),userId:code,broadcastId:_occurrenceNumber(row['broad_no']),
        areaId:current,status:Broadcast.live));
    }
    return cards.values.toList();
  }
  @override
  Future<List<Room>> search(String text,int page) async {
    if (page<1 || page>10000) return const [];
    final direct=recognize(text);
    if (direct!=null) return page==1?[direct]:const [];
    final term=text.trim();
    if (!_searchWords(term,limit:512)) return const [];
    return (await _searchPage(term,page)).rooms;
  }

  Future<RoomSearchPage> _searchPage(String text,int page) async {
    final languageAtStart=_locale;
    final response=await data('sch.sooplive.com','/api.php',{
      'l':'DF','m':'liveSearch','c':'UTF-8','w':'webk','isMobile':'0','onlyParent':'1','szType':'json',
      'szOrder':'score','szKeyword':text,'nPageNo':page.toString(),'nListCnt':'30','tab':'live',
      'location':'total_search','isHashSearch':'0','v':'2.0'
    });
    _sameLocale(languageAtStart);
    if (response['RESULT']!=null && _str(response['RESULT'])!='1') {
      throw const Failure(Problem.malformed,'SOOP 搜索结果暂时不可用');
    }
    final raw=response['REAL_BROAD'];
    final result=_listing(raw);
    final more=raw is List && raw.isNotEmpty &&
        (response['HAS_MORE_LIST']==null?raw.length>=30:_yes(response['HAS_MORE_LIST']));
    if (raw is List && raw.isEmpty && page==1 && valid(text)) result.add(stub(text));
    return (rooms:result,more:more);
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
  Room _card(Room original,Json state) {
    final live=state['VIEWPRESET']!=null;
    final actual=_str(state['BJID']).toLowerCase();
    if (actual.isNotEmpty && actual!=original.id.value.toLowerCase()) {
      throw const Failure(Problem.malformed,'SOOP 返回了其他主播的场次');
    }
    final bno=live?_str(state['BNO']):'';
    final continuing=bno.isNotEmpty && original.liveOccurrence==bno;
    final elapsed=_number(state['BTIME']);
    final now=DateTime.now().toUtc();
    // BTIME is an elapsed second count, not a platform timestamp. Derive
    // the start once per confirmed broadcast so variant changes and renewals
    // do not look like a new show just because the response arrived later.
    final started=continuing && original.started!=null ? original.started :
        live && elapsed>0 && elapsed<now.millisecondsSinceEpoch~/1000
            ?now.subtract(Duration(seconds:elapsed)):null;
    final area=_areaCode(state['CATE']??state['broad_cate_no']);
    final tags=state['CATEGORY_TAGS'];
    final sameArea=area.isEmpty || area==original.areaId;
    final known=_languageOfLabels==_locale?_labels[area]:null;
    final cover=RegExp(r'^[1-9]\d{0,23}$').hasMatch(bno)
        ?Uri.https('liveimg.sooplive.co.kr','/m/'+bno):null;
    return Room(original.id,
      name:_hostName(state['BJNICK'],original.name),
      online:live?(_viewers(state)??(continuing?original.online:null)):null,
      title:_hostName(_title(state,'TITLE',original.title),original.title),
      avatar:original.avatar??thumb(original.id.value),
      userId:original.id.value.toLowerCase(),facts:original.facts,link:original.link??Uri.https(home,'/'+original.id.value),
      group:_hostName(_firstLabel([if(tags is List) tags.firstOrNull,known,
        if(sameArea) original.group]),''),
      areaId:area.isEmpty?original.areaId:area,broadcastId:bno,
      cover:cover??original.cover,started:started,
      status:live?Broadcast.live:Broadcast.offline);
  }
  // The public station reports what is on air, independently of this
  // viewer's eligibility. Playback still goes through the player response.
  Future<Room?> _station(Room old) async {
    final code=old.id.value.toLowerCase();
    final Json payload;
    try {
      payload=await data('chapi.sooplive.com','/api/'+code+'/station')
          .timeout(const Duration(seconds:3));
    } on Failure catch (e) {
      if (e.kind!=Problem.transport && e.kind!=Problem.unavailable &&
          e.kind!=Problem.unsupported) rethrow;
      return null;
    } on TimeoutException {
      return null;
    }
    if (_str(payload['code'])=='9000') throw const Failure(Problem.unavailable,'频道不存在');
    final profile=_map(payload['station']);
    if (profile.isEmpty || !payload.containsKey('broad')) return null;
    if (_str(profile['user_id']).toLowerCase()!=code) {
      throw const Failure(Problem.malformed,'SOOP 返回了其他主播的场次');
    }
    final live=payload['broad']!=null;
    final broadcast=_map(payload['broad']);
    final number=_occurrenceNumber(broadcast['broad_no']);
    if (live && (number.isEmpty || _str(broadcast['user_id']).toLowerCase()!=code)) {
      throw const Failure(Problem.malformed,'SOOP 返回了其他主播的场次');
    }
    final same=live && number==old.liveOccurrence;
    final area=_areaCode(broadcast['broad_cate_no']);
    final name=_hostName(profile['user_nick'],old.name);
    final label=_languageOfLabels==_locale?_labels[area]:null;
    final about=_hostName(profile['station_title'],'');
    return Room(old.id,name:name,
      title:live?_hostName(_title(broadcast,'broad_title',''),same?old.title:name):old.title,
      online:live?(_viewers(broadcast)??(same?old.online:null)):null,
      avatar:_webUrl(payload['profile_image'])??old.avatar??thumb(code),
      cover:live?Uri.https('liveimg.sooplive.co.kr','/m/'+number):old.cover,
      link:Uri.https(home,'/'+code),userId:code,broadcastId:number,
      areaId:area.isNotEmpty?area:old.areaId,
      group:label??(area.isEmpty || area==old.areaId?old.group:''),
      started:live?(_started(profile['broad_start'])??(same?old.started:null)):null,
      listingNotice:live?_notice(broadcast):null,
      facts:LiveRoomFacts(channel:code,anchorId:code,introduction:_searchCut(about,2048)),
      status:live?Broadcast.live:Broadcast.offline);
  }

  @override
  Future<Room> status(Room room) async {
    if (room.id.source!=id || !valid(room.id.value)) throw const Failure(Problem.malformed,'频道标识无效');
    final locale=_locale;
    final version=_profileVersion;
    void verify() {
      _sameLocale(locale);
      if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    }
    final station=await _station(room);
    verify();
    if (station!=null) return station;
    try {
      final state=await _session(room.id.value);
      verify();
      return _card(room,state);
    } on Failure catch (e) {
      verify();
      if (e.kind!=Problem.offline) rethrow;
      return Room.read({...room.toJson(),'broadcast':'offline'}..remove('startedAt')
        ..remove('onlineViewers')..remove('popularity')..remove('listingNotice'));
    }
  }
  // The player and recorder rank fixed tiers from best to lowest. SOOP
  // sends them in ascending order with adaptive playback at the end.
  // Keep the wire key: e.g. hd4k can actually mean 720p.
  static Map<String,String> _qualityMenu(Object? presets) {
    final validKey=RegExp(r'^[a-zA-Z0-9_-]{1,24}$');
    final resolution=RegExp(r'^(\d{3,4})(?:p(?:\d{2,3})?)?$',caseSensitive:false);
    final labels=<String,String>{};
    final heights=<String,int>{};
    for (final row in _rows(presets)) {
      final key=_str(row['name']);
      if (!validKey.hasMatch(key)) continue;
      final label=_firstLabel([row['label'],row['label_resolution'],key]);
      labels[key]=label;
      heights[key]=switch(key) {
        'original'=>10000,
        'auto'=>-1,
        _=>int.tryParse(resolution.firstMatch(_str(row['label_resolution']))?[1] ??
            resolution.firstMatch(label)?[1] ?? '')??0,
      };
    }
    final order=labels.keys.indexed.toList()..sort((a,b) {
      final rank=heights[b.$2]!.compareTo(heights[a.$2]!);
      return rank==0?a.$1.compareTo(b.$1):rank;
    });
    return {for (final (_,key) in order) key:labels[key]!};
  }

  @override Future<StreamInfo> detail(Room room)=>variant(room,level:'',route:'',codec:'auto');
  @override Future<StreamInfo> variant(Room room,{required String level,required String route,required String codec})async{
    final code=room.id.value;
    if (room.id.source!=id || !valid(code)) throw const Failure(Problem.malformed,'SOOP 频道标识无效');
    final languageAtStart=_locale;
    final generation=_profileVersion;
    final info=await _session(code);
    final card=_card(room,info);
    if(card.status==Broadcast.offline)throw const Failure(Problem.offline,'该主播未开播');
    final broadcast=_str(info['BNO']);
    final manager=_webUrl(info['RMD']);
    if(manager==null||!manager.host.endsWith('.sooplive.com')||manager.hasPort||
        !RegExp(r'^\d{1,24}$').hasMatch(broadcast))throw const Failure(Problem.unavailable,'没有可用的播放分配服务');
    final qualities=_qualityMenu(info['VIEWPRESET']);
    if(qualities.isEmpty)throw const Failure(Problem.unavailable,'主播尚未提供播放档位');
    final tier=qualities.containsKey(level)?level:qualities.keys.first;
    // Keep the codec tied to this preset. Never copy it from another
    // quality or guess when the platform lists conflicting variants.
    final codecs={
      for (final row in _rows(info['VIEWPRESET']))
        if (_str(row['name'])==tier)
          switch (_str(row['vcodec']).trim().toLowerCase()) {
            'h264' || 'avc'=>'avc',
            'h265' || 'hevc'=>'hevc',
            _=>'',
          },
    };
    final encoding=codecs.singleOrNull??'';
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
        return Line(signed,quality:qualities[tier]!,qualityId:tier,codec:encoding,
            routeId:cdn,formatId:'hls',label:'hls',headers:headers);
      }catch(_){return null;}
    }
    final choices=await Future.wait(providers.map(resolveCdn));
    _sameLocale(languageAtStart);
    if (generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换，请刷新直播间');
    // Several labels may resolve to a single endpoint. Keep the user's
    // requested label for that endpoint, otherwise preserve provider order.
    final distinct=<Uri,Line>{};
    for (final choice in choices.whereType<Line>()) {
      if (choice.routeId==route || !distinct.containsKey(choice.uri)) distinct[choice.uri]=choice;
    }
    if(distinct.isEmpty)throw const Failure(Problem.transport,'SOOP 线路未响应，请稍后重试');
    final lines=distinct.values.toList();
    final slot=lines.indexWhere((line)=>line.routeId==route);
    if (slot>0) lines.insert(0,lines.removeAt(slot));
    return StreamInfo(card,lines,levels:qualities,currentLevel:tier,
        currentRoute:lines.first.routeId??'');
  }
}
