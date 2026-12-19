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

  Future<Json> _kwai(String path, Json body) async {
    final client = http;
    if (client is! JsonPoster) throw const Failure(Problem.unsupported,'当前客户端缺少视频请求支持');
    final data = _map(jsonDecode(await (client as JsonPoster).postJson(
        Uri.https('www.kwai.com','/rest/o/w/pwa/'+path),body,headers:_videoHeaders('kwai'))));
    if (data['result']==5002 || data['isBrElectionTakedown']==true) {
      throw const Failure(Problem.unavailable,'Kwai 在当前地区未提供这些视频');
    }
    if (data['result']!=1 || data['feeds'] is! List) {
      throw const Failure(Problem.unavailable,'Kwai 暂未返回公开视频');
    }
    return data;
  }

  Future<VideoBatch> _kwaiVideos(String section,String? cursor) async {
    final topic = section.isEmpty ? _kwaiTopics.keys.first : section;
    if (!_kwaiTopics.containsKey(topic)) throw const Failure(Problem.malformed,'无效分类');
    final data = await _kwai('v2/search/word/outer',{
      'searchWord':topic,'pcursor':int.parse(cursor??'0'),'count':15,'mobile':true,
      'url':'https://www.kwai.com/discover','request_source':1102,'fromUser':false,
      'need_tdk':false,'need_ld_json':false,'ai_content':false,'seoDefaultFilterV2':true,
    });
    final items = <VideoListing>[];
    for (final row in _rows(data['feeds']).take(80)) {
      final code = _str(row['photo_id_str']);
      if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(code) || _rows(row['main_mv_urls']).isEmpty) continue;
      final cover = _rows(row['cover_thumbnail_urls']).firstOrNull ?? _rows(row['cover_first_frame_urls']).firstOrNull;
      final title = _cleanTitle(row['caption']);
      items.add(VideoListing('kwai',code,title:title.isEmpty?'Kwai · '+code:title,
          author:_cleanTitle(row['user_name']),cover:_webUrl(cover?['url']),published:_time(row['timestamp'])));
    }
    final position = _number(data['cursor'])>0 ? _number(data['cursor']) : _number(data['pcursor']);
    final more = items.isNotEmpty && position > 0 && position <= 1000000 &&
        data['cursor']!='no_more' && data['pcursor']!='no_more' && position.toString()!=cursor;
    return VideoBatch(items,sections:{
      for (final e in _kwaiTopics.entries) (e.key == _kwaiTopics.keys.first ? '' : e.key):e.value,
    },next:more?position.toString():null);
  }

  Map<String,String> _videoHeaders(String site) {
    final url = publicVideoPage(site,'')!;
    return {'User-Agent':headers('bilibili')['User-Agent']!,'Referer':url.origin+'/','Origin':url.origin};
  }

  Future<StreamInfo> _watchVideo(Room room,String site,String id,{String? requested}) async {
    if (id.isEmpty) throw const Failure(Problem.malformed,'无效的视频编号');
    final lines = <Uri,Line>{};
    void add(Object? value, Iterable<String> domains,{String? quality}) {
      final url = _webUrl(value);
      if (url == null || url.scheme!='https' || url.port!=443 || url.hasFragment ||
          url.toString().length>16384 || !domains.any((d)=>url.host==d || url.host.endsWith('.'+d))) return;
      final hls = url.path.toLowerCase().endsWith('.m3u8');
      lines[url] = Line(url,headers:_videoHeaders(site),label:hls?'hls':'mp4',
          quality:quality?.isNotEmpty == true ? quality! : '自动');
    }
    if (site == 'kwai' && RegExp(r'^[1-9]\d{0,19}$').hasMatch(id)) {
      final data = await _kwai('feed/slides',{'photo_id_str':id,'count':3,'request_source':1105,'mobile':true});
      for (final item in _rows(data['feeds']).where((r)=>r['photo_id_str']==id)) {
        for (final part in _rows(item['main_mv_urls'])) {
          final url = _webUrl(part['url']);
          if (url != null && _kwaiVideoHosts.contains(url.host) && url.path.endsWith('.mp4')) {
            add(url,_kwaiVideoHosts);
          }
        }
      }
    } else if (site == 'youtube' && YouTubeLive._video.hasMatch(id)) {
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
