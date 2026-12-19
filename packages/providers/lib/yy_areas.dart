part of 'astra_providers.dart';

typedef _YyArea = ({String title,String parent,Uri uri});
typedef _YyModule = ({int id,String biz,String sub});

/// YY publishes paged grids and hand-curated single-page collections.
mixin _YyDirectory on _DirectorySite implements AreaSource,PagedRoomDirectory {
  Room _room(Json item,String asked,{bool live=true});
  final _areas=<String,_YyArea>{};
  final _modules=<Uri,_YyModule>{};
  final _areaForBiz=<String,String>{};
  static final _code=RegExp(r'^[A-Za-z0-9_.-]{1,72}$');
  static const _fallback={
    'sing':'音乐','talk':'脱口秀','dance':'舞蹈','red':'户外','pretty':'颜值',
    'mc':'喊麦','sport':'体育','car':'二次元','game':'王者荣耀','zonghe':'综合',
  };
  int _directoryRevision=0;

  String _labelFor(String biz) => _areas[_areaForBiz[biz]??biz]?.title??_fallback[biz]??'';

  @override
  Future<Map<String,String>> categories() async {
    final version=++_directoryRevision;
    final header=await data(home,'/yyweb/module/data/header');
    if (header['categoryTabs'] is! List) throw const Failure(Problem.malformed,'YY 分区导航暂不可用');
    final tabs=<String,String>{};
    for (final row in _rows(header['categoryTabs'])) {
      final key=_str(row['id']);
      if (_code.hasMatch(key)) tabs.putIfAbsent(key,()=>_hostName(row['title'],'直播'));
    }
    final found=<String,_YyArea>{};
    final pictures=<String,Uri>{};
    Future<List<Json>> collect(String tab) async {
      try {
        final raw=await data(home,'/c/yycom/category/getCategory.action',{'parentId':tab})
            .timeout(const Duration(seconds:5));
        return _rows(raw['data']);
      } on Failure catch (e) {
        if (e.kind==Problem.cancelled) rethrow;
        return const [];
      } on Exception {
        return const [];
      }
    }
    final ordered=tabs.keys.take(48).toList();
    for (var i=0;i<ordered.length;i+=4) {
      if (version!=_directoryRevision) throw const Failure(Problem.cancelled,'YY 分区已刷新');
      final batch=ordered.skip(i).take(4).toList();
      final sections=await Future.wait(batch.map(collect));
      for (final (index,rows) in sections.indexed) {
        for (final row in rows) {
          final key=_str(row['id']),title=_hostName(row['title'],'');
          if (!_code.hasMatch(key) || title.isEmpty || title.length>110) continue;
          final raw=_str(row['url']).replaceAll('&amp;','&');
          if (raw.isEmpty || raw.length>2048) continue;
          final page=Uri.tryParse(raw);
          if (page==null) continue;
          final url=Uri.https(home,'/').resolveUri(page);
          if (!_atHost(url.host,'yy.com') || !const {'http','https'}.contains(url.scheme) ||
              url.hasPort || url.userInfo.isNotEmpty ||
              url.pathSegments.where((s)=>s.isNotEmpty).firstOrNull?.toLowerCase()=='sv') continue;
          found.putIfAbsent(key,()=>(title:title,parent:tabs[batch[index]]!,
              uri:url.replace(scheme:'https').removeFragment()));
          _areaPicture(pictures,key,row['cover']);
        }
      }
    }
    if (version!=_directoryRevision) throw const Failure(Problem.cancelled,'YY 分区已刷新');
    if (found.isEmpty && tabs.isNotEmpty) throw const Failure(Problem.unavailable,'YY 未返回直播分区');
    _areas..clear()..addAll(found);
    _modules.removeWhere((uri,_)=>!found.values.any((e)=>e.uri==uri));
    _areaForBiz.removeWhere((_,key)=>!found.containsKey(key));
    return AreaLabels({for (final e in found.entries) e.key:e.value.parent+' · '+e.value.title},pictures);
  }

  // Read literals only. The page script is never evaluated.
  static final _block=RegExp(r'\bpageInfo\s*=\s*\{');
  static final _field=RegExp(r'''(?:^|[,{]\s*)["']?(\w+)["']?\s*:\s*(?:decodeURIComponent\()?(?:"([^"]*)"|'([^']*)'|(-?\d+))''');
  Map<String,String> _pageFields(String page) {
    final open=_block.firstMatch(page);
    if (open==null) return const {};
    final block=page.substring(open.end,min(page.length,open.end+65536));
    final close=RegExp(r'\}\s*;').firstMatch(block);
    if (close==null) return const {};
    final source=block.substring(0,close.start).trim();
    final result=<String,String>{};
    for (final match in _field.allMatches(source)) {
      var value=match[2]??match[3]??match[4]??'';
      if (match[0]!.contains('decodeURIComponent(')) {
        try { value=Uri.decodeComponent(value); } on FormatException {continue;}
      }
      result[match[1]!]=value;
    }
    return result;
  }

  Future<RoomSearchPage> _grid(_YyModule module,int page,{String area=''}) async {
    if (page<1 || page>100000) return _noHits;
    final reply=await data(home,'/more/page.action',{
      'page':page.toString(),'pageSize':'30','biz':module.biz,
      'subBiz':module.sub,'moduleId':module.id.toString(),
    });
    final rows=_map(reply['data'])['data'];
    if (_str(reply['resultCode'])!='0' || rows is! List) {
      throw const Failure(Problem.unavailable,'YY 直播列表暂不可用');
    }
    final result=<RoomId,Room>{};
    for (final row in rows.whereType<Json>()) {
      final sid=_str(row['sid']);
      if (!valid(sid)) continue;
      final room=_room({...row,if(area.isNotEmpty) 'astraArea':area},sid);
      result[room.id]=room;
    }
    final total=Room.count(_map(reply['data'])['totalCount']);
    final more=rows.isNotEmpty && (total==null ? rows.length>=30 : (page-1)*30+rows.length<total);
    return (rooms:result.values.toList(),more:more);
  }

  @override
  RoomQuery openDirectory({String? area})=>_numberedRooms(this,
      (page)=>area==null?_grid((id:-1,biz:'other',sub:'idx'),page):_sectionPage(area,page),
      limit:100000);

  @override
  Future<List<Room>> directory(int page) async=>
      (await _grid((id:-1,biz:'other',sub:'idx'),page)).rooms;

  @override
  Future<List<Room>> area(String area,int page) async=>(await _sectionPage(area,page)).rooms;

  Future<RoomSearchPage> _sectionPage(String area,int page) async {
    if (!_code.hasMatch(area) || page<1 || page>100000) return _noHits;
    if (!_areas.containsKey(area)) await categories();
    final section=_areas[area];
    if (section==null) throw const Failure(Problem.unavailable,'YY 分区已调整，请刷新分区');
    var module=_modules[section.uri];
    if (module==null) {
      final html=await http.read(section.uri,headers:headers,maxBytes:4194304);
      final fields=_pageFields(html);
      final number=int.tryParse(fields['moduleId']??'')??0;
      final biz=fields['biz']??'',sub=fields['subBiz']??'';
      if (number==0 || biz=='null' || sub=='null' || !_code.hasMatch(biz) || !_code.hasMatch(sub)) {
        if (page!=1) return _noHits;
        return (rooms:_collection(html,area),more:false);
      }
      module=(id:number,biz:biz,sub:sub);
      _modules[section.uri]=module;
    }
    _areaForBiz.putIfAbsent(module.biz,()=>area);
    try {
      return await _grid(module,page,area:area);
    } on Failure catch (error) {
      if (error.kind==Problem.unavailable) _modules.remove(section.uri);
      rethrow;
    }
  }

  static final _attrs=RegExp(r'''([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''');
  static final _cardStart=RegExp(r'<li\b[^>]{0,4096}>',caseSensitive:false);
  static final _tag=RegExp(r'<([a-zA-Z][\w-]*)\b[^>]{0,4096}>');
  Map<String,String> _attributes(String tag)=>{
    for(final m in _attrs.allMatches(tag)) m[1]!.toLowerCase():(m[2]??m[3]??m[4]??'').replaceAll('&amp;','&'),
  };

  List<Room> _collection(String html,String area) {
    final result=<String,Room>{};
    for (final start in _cardStart.allMatches(html).take(2400)) {
      if (result.length>=800) break;
      if (!start[0]!.toLowerCase().contains('data-sid')) continue;
      final meta=_attributes(start[0]!);
      final sid=meta['data-sid']??'';
      if (!valid(sid) || result.containsKey(sid)) continue;
      final body=html.substring(start.end,min(html.length,start.end+24576));
      final end=body.indexOf('</li>');
      if (end<0) continue;
      final card=body.substring(0,end);
      final text=<String,String>{};
      for (final tag in _tag.allMatches(card).take(96)) {
        final attrs=_attributes(tag[0]!);
        final classes=(attrs['class']??'').split(RegExp(r'\s+'));
        if (classes.contains('box') && attrs.containsKey('data-title')) text['box']=attrs['data-title']!;
        if (!classes.any(const {'cover','avt','title','intro','usr'}.contains)) continue;
        final close=card.indexOf('</'+tag[1]!+'>',tag.end);
        if (close<0) continue;
        final inner=card.substring(tag.end,close);
        for (final name in classes) {
          if (name=='cover' || name=='avt') {
            final img=RegExp(r'<img\b[^>]*>',caseSensitive:false).firstMatch(inner);
            if (img!=null) text[name]=_attributes(img[0]!)['data-original']??'';
          } else if (name=='title' || name=='intro' || name=='usr') {
            text[name]=_hostName(inner,'');
          }
        }
      }
      result[sid]=_room({
        'sid':sid,'ssid':meta['data-ssid'],'uid':meta['data-uid'],'astraArea':area,
        'name':text['intro']=='YY用户'?'':text['intro'],'users':text['usr'],
        'desc':text['box']??text['title'],'avatar':text['avt'],'thumb':text['cover'],
        'startTime':meta['data-pid']?.split('_').elementAtOrNull(3),
      },sid);
    }
    if (result.isEmpty && !html.contains('pageInfo') && !html.contains('data-sid')) {
      throw const Failure(Problem.malformed,'YY 分区页面未返回房间列表');
    }
    return result.values.toList();
  }
}
