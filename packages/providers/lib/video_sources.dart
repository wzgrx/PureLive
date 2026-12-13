part of 'astra_providers.dart';

typedef _VideoSections = Map<String,({String label,List<VideoListing> items})>;

extension _VideoSources on ReplayArchive {
  VideoBatch _slice(_VideoSections sections,String section,int page) {
    final group = sections[section];
    if (group == null) throw const Failure(Problem.unavailable,'当前分类已变化，请刷新');
    const perPage = 24;
    return VideoBatch(group.items.skip((page-1)*perPage).take(perPage).toList(),
        next:page*perPage<group.items.length ? (page+1).toString() : null,
        sections: {for(final e in sections.entries) e.key:e.value.label});
  }

  Future<VideoBatch> _youtubeVideos(String section,int page) async {
    final ticket = _videoRequests['youtube'];
    final previous = _snapshots['youtube'];
    if (previous != null && (section.isNotEmpty || page>1)) return _slice(previous,section,page);
    final response = await http.read(publicVideoPage('youtube','')!,headers:_videoHeaders('youtube'),maxBytes:8388608);
    final hit = RegExp(r'(?:\bytInitialData|window\["ytInitialData"\])\s*=\s*\{').firstMatch(response);
    if (hit == null) throw const Failure(Problem.unavailable,'YouTube 暂未展示公开游戏视频');
    final data = _jsonAt(response,hit.end-1);
    final site = YouTubeLive(http);
    final main = <String,VideoListing>{}, shorts = <String,VideoListing>{};
    final sections = <String,({String label,List<VideoListing> items})>{};
    for (final node in site._nodes(data)) {
      final standard = _map(node['videoRenderer'] ?? node['gridVideoRenderer']);
      final reel = _map(node['reelItemRenderer'] ?? node['shortsLockupViewModel']);
      if (standard.isEmpty && reel.isEmpty) continue;
      final short = reel.isNotEmpty;
      final item = short ? reel : standard;
      final command = _map(_map(_map(item['onTap'])['innertubeCommand'])['reelWatchEndpoint']);
      final id = _str(item['videoId']??command['videoId']);
      if (!YouTubeLive._video.hasMatch(id) || item['upcomingEventData'] != null ||
          _rows(item['badges']).any((v)=>_map(v['metadataBadgeRenderer'])['style']=='BADGE_STYLE_TYPE_LIVE_NOW') ||
          _rows(item['thumbnailOverlays']).any((v)=>_map(v['thumbnailOverlayTimeStatusRenderer'])['style']=='LIVE')) continue;
      final overlay = _map(item['overlayMetadata']);
      final title = _firstLabel([site._text(item['title'] ?? item['headline']),_map(overlay['primaryText'])['content']]);
      if (title.isEmpty) continue;
      final thumbnail = _rows(_map(item['thumbnail'])['sources']).lastOrNull;
      final row = VideoListing('youtube',id,title:_cleanTitle(title),
          author:_cleanTitle(site._text(item['ownerText']??item['shortBylineText'])),
          cover:site._thumb(item['thumbnail'])??_webUrl(thumbnail?['url']),
          length:_duration(site._text(item['lengthText'])));
      if (short && shorts.length < 240) shorts[id] = row;
      if (main.length < 480) main[id] = row;
    }
    if (main.isEmpty) throw const Failure(Problem.unavailable,'YouTube 暂未展示可识别的普通视频');
    sections[''] = (label:'游戏视频',items:main.values.toList());
    if (shorts.isNotEmpty) sections['shorts'] = (label:'Shorts',items:shorts.values.toList());
    for (final node in site._nodes(data)) {
      final shelf = _map(node['richShelfRenderer']??node['shelfRenderer']);
      if (shelf.isEmpty || sections.length >= 30) continue;
      final label = _cleanTitle(site._text(shelf['title']));
      if (label.isEmpty || label.toLowerCase().contains('shorts') || label.length > 50) continue;
      final cards = <String,VideoListing>{};
      for (final child in site._nodes(shelf)) {
        final key = _str(_map(child['videoRenderer']??child['gridVideoRenderer'])['videoId']);
        if (main[key] case final row?) cards[key] = row;
      }
      if (cards.isNotEmpty) sections[_identity(label)] = (label:label,items:cards.values.toList());
    }
    if (ticket == _videoRequests['youtube']) _snapshots['youtube'] = sections;
    return _slice(sections,section,page);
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

  Future<StreamInfo> _watchVideo(Room room,String site,String id) async {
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
      final body = await http.read(publicVideoPage(site,id)!,headers:_videoHeaders(site),maxBytes:8388608);
      final hit = RegExp(r'\bytInitialPlayerResponse\s*=\s*\{').firstMatch(body);
      final info = hit == null ? null : _map(_jsonAt(body,hit.end-1));
      final details = _map(info?['videoDetails']);
      if (_map(info?['playabilityStatus'])['status'] != 'OK' || details['videoId'] != id || details['isLive']==true) {
        throw const Failure(Problem.unavailable,'当前视频需在 YouTube 网页查看');
      }
      final tracks = _map(info?['streamingData']);
      for (final format in _rows(tracks['formats'])) {
        if (format['audioQuality'] == null || !_str(format['mimeType']).startsWith('video/mp4')) continue;
        add(format['url'],const ['googlevideo.com'],quality:_str(format['qualityLabel']));
      }
      add(tracks['hlsManifestUrl'],const ['googlevideo.com','youtube.com']);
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
