part of 'astra_providers.dart';

typedef _VideoSections = Map<String,({String label,List<VideoListing> items})>;

extension _VideoSources on ReplayArchive {
  Future<_VideoSections> _douyuPopular() async {
    final page=await douyuVideos(const DouyuListing(),1);
    const prefix='douyu:';
    final cards=<VideoListing>[
      for (final room in page.items)
        if (room.id.source=='replay' && room.id.value.startsWith(prefix))
          VideoListing('douyu',room.id.value.substring(prefix.length),
              title:room.title,author:room.name,cover:room.cover,published:room.started),
    ];
    return {'':(label:'推荐',items:cards)};
  }

  Transport get _kwaiTransport {
    final client=http;
    return client is AccountContext?client.anonymous:client;
  }

  Future<({List<Json> rows,Json data})> _kwai(String path,Json body) async {
    final client=_kwaiTransport;
    final url=Uri.https('www.kwai.com','/rest/o/w/pwa/'+path);
    final headers={..._videoHeaders('kwai'),'Content-Type':'application/json'};
    const max=2097152;
    const timeout=Duration(seconds:15);
    final String text;
    if (client is PublicBinaryPoster) {
      final bytes=await (client as PublicBinaryPoster).postBinary(url,utf8.encode(jsonEncode(body)),
          headers:headers,maxBytes:max,timeout:timeout);
      text=utf8.decode(bytes);
    } else if (client is JsonPoster) {
      text=await (client as JsonPoster).postJson(url,body,headers:headers).timeout(timeout);
      if (text.length>max || text.length>max~/3 && utf8.encode(text).length>max) {
        throw const Failure(Problem.malformed,'远端内容超出限制');
      }
    } else {
      throw const Failure(Problem.unsupported,'当前客户端缺少视频请求支持');
    }
    final data=_map(jsonDecode(text));
    final restriction=data['isBrElectionTakedown'];
    if (data['result']==5002 || restriction==true) {
      throw const Failure(Problem.unavailable,'Kwai 在当前地区未提供这些视频');
    }
    final raw=data['feeds'];
    if (restriction!=null && restriction!=false || data['result']!=1 || raw is! List || raw.length>1000) {
      throw const Failure(Problem.malformed,'Kwai 暂未返回公开视频');
    }
    final rows=raw.whereType<Json>().toList(growable:false);
    if (raw.isNotEmpty && rows.isEmpty) throw const Failure(Problem.malformed,'Kwai 暂未返回公开视频');
    return (rows:rows,data:data);
  }

  String? _kwaiNext(Json data,String? current) {
    final primary=data['cursor'],secondary=data['pcursor'];
    if (primary=='no_more' || secondary=='no_more') return null;
    bool empty(Object? value)=>value==null || value=='' || value==0 || value=='0';
    final raw=empty(primary)?secondary:primary;
    if (empty(raw)) return null;
    if (raw is! int && raw is! String || !RegExp(r'^\d{1,7}$').hasMatch(raw.toString())) {
      throw const Failure(Problem.malformed,'视频分类或页码无效');
    }
    final number=int.parse(raw.toString());
    if (number>1000000) throw const Failure(Problem.malformed,'视频分类或页码无效');
    return number==0 || number.toString()==current?null:number.toString();
  }

  Iterable<Uri> _kwaiUrls(Object? raw) sync* {
    if (raw is! List) return;
    for (final part in raw.whereType<Json>()) {
      final value=part['url'];
      if (value is! String || value.length>8192) continue;
      final uri=Uri.tryParse(value);
      if (uri!=null && uri.scheme=='https' && uri.host.isNotEmpty && uri.port==443 &&
          uri.userInfo.isEmpty && !uri.authority.contains('@') && !uri.hasFragment) yield uri;
    }
  }

  Future<VideoBatch> _kwaiVideos(String section,String? cursor) async {
    final topic=section.isEmpty?_kwaiTopics.keys.first:section;
    if (!_kwaiTopics.containsKey(topic)) throw const Failure(Problem.malformed,'视频分类或页码无效');
    final reply=await _kwai('v2/search/word/outer',{
      'searchWord':topic,'pcursor':int.parse(cursor??'0'),'count':15,'mobile':true,
      'url':'https://www.kwai.com/discover','request_source':1102,'fromUser':false,
      'need_tdk':false,'need_ld_json':false,'ai_content':false,'seoDefaultFilterV2':true,
    });
    final rows=reply.rows;
    final items=<String,VideoListing>{};
    String label(Object? value)=>value is String?_cleanTitle(value):'';
    for (final row in rows) {
      final code=row['photo_id_str'];
      if (code is! String || !_kwaiId.hasMatch(code) || items.containsKey(code) ||
          _kwaiUrls(row['main_mv_urls']).isEmpty) continue;
      final cover=_kwaiUrls(row['cover_thumbnail_urls']).firstOrNull??
          _kwaiUrls(row['cover_first_frame_urls']).firstOrNull;
      final title=label(row['caption']),artist=row['user_id_str'];
      final stamp=int.tryParse(_str(row['timestamp']))??0;
      final seconds=stamp>=946684800 && stamp<=4102444800;
      final millis=stamp>=946684800000 && stamp<=4102444800000;
      items[code]=VideoListing('kwai',code,title:title.isEmpty?'Kwai · '+code:title,
          author:label(row['user_name']),authorId:artist is String && _kwaiId.hasMatch(artist)?artist:'',
          cover:cover,published:seconds || millis?
              DateTime.fromMillisecondsSinceEpoch(seconds?stamp*1000:stamp,isUtc:true):null);
    }
    if (rows.isNotEmpty && items.isEmpty) throw const Failure(Problem.malformed,'Kwai 暂未返回公开视频');
    return VideoBatch(items.values.toList(growable:false),sections:{
      for (final e in _kwaiTopics.entries) (e.key==_kwaiTopics.keys.first?'':e.key):e.value,
    },next:items.isEmpty?null:_kwaiNext(reply.data,cursor));
  }

  Future<StreamInfo> _selectedKwai(Room room,String id) async {
    if (!_kwaiId.hasMatch(id)) throw const Failure(Problem.malformed,'视频编号无效');
    final feeds=await _kwai('feed/slides',{'photo_id_str':id,'count':3,'request_source':1105,'mobile':true});
    final selected=feeds.rows.where((e)=>e['photo_id_str']==id).firstOrNull;
    if (selected==null) throw const Failure(Problem.unavailable,'暂无可在应用内播放的公开版本');
    final client=_kwaiTransport;
    if (client is! PublicVideoProbe) throw const Failure(Problem.unsupported,'当前客户端缺少视频请求支持');
    final headers=_videoHeaders('kwai');
    final urls=_kwaiUrls(selected['main_mv_urls']).take(8).where((u)=>
        _kwaiVideoHosts.contains(u.host) && u.path.toLowerCase().endsWith('.mp4')).toSet();
    var networkError=false;
    for (final url in urls.take(2)) {
      try {
        if (await (client as PublicVideoProbe).publicMp4Header(url,headers:headers)) {
          return StreamInfo(room,[Line(url,headers:headers,label:'mp4',quality:'自动')]);
        }
      } on Failure catch (error) {
        if (error.kind!=Problem.transport) rethrow;
        networkError=true;
      } on TimeoutException {
        networkError=true;
      }
    }
    if (networkError) throw const Failure(Problem.transport,'网络连接失败，请稍后重试');
    throw const Failure(Problem.unavailable,'暂无可在应用内播放的公开版本');
  }

  Map<String,String> _videoHeaders(String site) {
    final url = publicVideoPage(site,'')!;
    return {'User-Agent':headers('bilibili')['User-Agent']!,'Referer':url.origin+'/','Origin':url.origin};
  }

  Future<StreamInfo> _watchVideo(Room room,String site,String id,{String? requested}) async {
    if (id.isEmpty) throw const Failure(Problem.malformed,'视频编号无效');
    final lines = <Uri,Line>{};
    void add(Object? value, Iterable<String> domains,{String? quality}) {
      final url = _webUrl(value);
      if (url == null || url.scheme!='https' || url.port!=443 || url.hasFragment ||
          url.toString().length>16384 || !domains.any((d)=>url.host==d || url.host.endsWith('.'+d))) return;
      final hls = url.path.toLowerCase().endsWith('.m3u8');
      lines[url] = Line(url,headers:_videoHeaders(site),label:hls?'hls':'mp4',
          quality:quality?.isNotEmpty == true ? quality! : '自动');
    }
    if (site=='kwai') return _selectedKwai(room,id);
    if (site == 'youtube' && YouTubeLive._video.hasMatch(id)) {
      return _watchYouTubeVideo(room,id,requested);
    } else {
      final hosts = _publicHosts[site];
      if (hosts != null && publicVideoPage(site,id)!=null) {
        final data = await _publicVideo(site,id);
        if (data['identity']==id && data['site']==site) {
          add(data['media'],hosts);
        }
      }
    }
    if (lines.isEmpty) throw const Failure(Problem.unavailable,'暂无可在应用内播放的公开版本');
    return StreamInfo(room,lines.values);
  }
}
