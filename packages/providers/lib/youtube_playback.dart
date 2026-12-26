part of 'astra_providers.dart';

/// The watch page and its media belong to one broadcast. Keep HLS, complete
/// progressive files and DASH distinct even when they share a resolution.
extension _YouTubePlayback on YouTubeLive {
  static bool _mediaHost(String host)=>_atHost(host,'googlevideo.com') ||
      _atHost(host,'youtube.com') || _atHost(host,'youtube-nocookie.com');

  Future<StreamInfo> _youtubeStreams(Room target,String level,String route,{bool keepLevel=false}) async {
    final generation=_profileVersion;
    final web=http is AccountContext?(http as AccountContext).anonymous:http;
    if (keepLevel && _publicPlayerGeneration[target]==generation && web is JsonPoster) {
      // A quality change still fetches fresh player data and validates
      // both identities, without downloading the same watch page twice.
      return _fromPublicPlayer(web as JsonPoster,target,level,route,generation,keepLevel);
    }
    final watch=_requirePlaying(await _openProgramme(target,resume:!keepLevel));
    final current=watch.room;
    final initial=_map(watch.data['streamingData']);
    final available=await _youtubeChoices(current,initial,level,route,generation,keepLevel);
    if (available!=null) return available;

    // Some public live pages only carry SABR and partial adaptive tracks.
    // Request the same programme's player descriptors once. Never pass a
    // server-ABR control endpoint or a video-only track to the decoder.
    if (web is JsonPoster && (initial['serverAbrStreamingUrl'] is String ||
        _rows(initial['adaptiveFormats']).isNotEmpty)) {
      return _fromPublicPlayer(web as JsonPoster,current,level,route,generation,keepLevel);
    }
    throw Failure(Problem.unavailable,'平台未返回可播放的直播线路',roomDetails:current);
  }

  Future<StreamInfo> _fromPublicPlayer(JsonPoster web,Room current,String level,
      String route,int generation,bool keepLevel) async {
    final reply=await web.postJson(
      Uri.https(home,'/youtubei/v1/player',{'prettyPrint':'false'}),
      {
        'videoId':current.broadcastId,
        'context':{
          'client':{'clientName':'ANDROID','clientVersion':'21.08.266'},
          'request':{'useSsl':true},
        },
      },
      headers:{
        'Origin':'https://www.youtube.com','Accept':'application/json',
        'Referer':YouTubeAddress.page(current.broadcastId)!.toString(),
      },
    ).timeout(const Duration(seconds:6));
    if (generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    final player=_map(jsonDecode(reply));
    final details=_map(player['videoDetails']);
    final status=_str(_map(player['playabilityStatus'])['status']);
    if (_YouTubeRoomLookup._viewerOnly.contains(status) || details['isPrivate']==true) {
      throw Failure(Problem.login,'该节目需要观看资格',roomDetails:current);
    }
    if (status!='OK') {
      throw Failure(Problem.unavailable,'平台暂未开放此直播',roomDetails:current);
    }
    if (details['videoId']!=current.broadcastId || details['channelId']!=current.userId) {
      throw Failure(Problem.malformed,'直播场次已变化，请刷新房间',roomDetails:current);
    }
    if (details['isLive']!=true) {
      throw Failure(Problem.offline,'本场直播已结束',roomDetails:current);
    }
    final result=await _youtubeChoices(current,_map(player['streamingData']),
        level,route,generation,keepLevel);
    if (result==null) {
      throw Failure(Problem.unavailable,'平台未返回可播放的直播线路',roomDetails:current);
    }
    _publicPlayerGeneration[current]=generation;
    return result;
  }

  Future<StreamInfo?> _youtubeChoices(Room current,Json media,String level,String route,
      int generation,bool keepLevel) async {
    final mediaHeaders={...headers,'Origin':'https://www.youtube.com',
      'Referer':YouTubeAddress.page(current.broadcastId)!.toString()};
    final tiers=<String,List<Line>>{};
    final ranks=<String,int>{};
    void insert(String key,Line line,int rank) {
      final group=tiers.putIfAbsent(key,()=>[]);
      if(group.any((other)=>other.uri==line.uri && other.hlsPair?.audio==line.hlsPair?.audio &&
          other.hlsPair?.video==line.hlsPair?.video)) return;
      if(route.isNotEmpty && line.routeId==route) {
        group.insert(0,line);
      } else {
        group.add(line);
      }
      ranks[key]=max(ranks[key]??0,rank);
    }
    int number(Object? raw,int high) {
      final parsed=int.tryParse(_str(raw));
      return parsed!=null && parsed>0 && parsed<=high?parsed:0;
    }
    final root=_RegionalSite.https(media['hlsManifestUrl'],_mediaHost);
    if(root!=null) {
      final master=Line(root,headers:mediaHeaders,quality:'HLS 自动',qualityId:'hls:auto',
          label:'hls',routeId:'hls:auto',formatId:'hls',validity:_MediaDeadlines.of(id,root));
      insert('hls:auto',master,30);
      // A fixed tier uses the self-contained A/V stream. The automatic
      // master still retains its optional subtitle groups.
      final options=await _readRenditions(http,master,optionalSubtitles:true,
          selecting:keepLevel && level.startsWith('hls:') && level!='hls:auto',allowed:(v)=>
          v.scheme=='https' && v.port==443 && _mediaHost(v.host));
      for(final item in options) {
        if(item.audio || item.height<=0 || item.height>10000) continue;
        final frames=item.fps>30?item.fps:0;
        final codec=item.codec.isEmpty?'auto':item.codec;
        final key='hls:'+item.height.toString()+':'+frames.toString()+':'+codec;
        final label=[
          item.height.toString()+'P'+(frames>0?frames.toString():''),
          if(item.codec.isNotEmpty) item.codec.toUpperCase(),
          'HLS',
        ].join(' · ');
        insert(key,item.line(master,site:id,name:label,key:key,route:'youtube.hls'),
            item.height*1000+item.fps+30);
      }
    }
    // Do not treat a video-only adaptive track as a progressive file.
    for(final format in _rows(media['formats']).take(64)) {
      final mime=_str(format['mimeType']).toLowerCase();
      if(!mime.startsWith('video/mp4') && !mime.startsWith('video/webm')) continue;
      if(_str(format['audioQuality']).isEmpty && number(format['audioChannels'],16)==0 &&
          !RegExp(r'\b(?:mp4a|opus|vorbis)\b').hasMatch(mime)) continue;
      final uri=_RegionalSite.https(format['url'],_mediaHost);
      final tag=number(format['itag'],100000);
      if(uri==null || tag==0) continue;
      final key='http:'+tag.toString();
      final label=_str(format['qualityLabel']).trim();
      final height=number(format['height'],16384),width=number(format['width'],16384);
      if(label.length>60 || label.isEmpty && height==0) continue;
      final fps=number(format['fps'],480),bitrate=number(format['bitrate'],1000000000);
      final encoding=_hlsCodec(mime.split('codecs=').last.replaceAll('"',''));
      final container=mime.startsWith('video/mp4')?'mp4':'webm';
      insert(key,Line(uri,headers:mediaHeaders,qualityId:key,routeId:key,codec:encoding,
          label:container,formatId:container,quality:[
            label.isEmpty?height.toString()+'P':label,
            if(encoding.isNotEmpty) encoding.toUpperCase(),container.toUpperCase(),
          ].join(' · '),declaredSize:width>0 && height>0?(width:width,height:height):null,
          declaredBitrate:bitrate>0?bitrate:null,validity:_MediaDeadlines.of(id,uri)),
          height*1000+fps+20);
    }
    final dash=_RegionalSite.https(media['dashManifestUrl'],_mediaHost);
    if(dash!=null) {
      insert('dash:auto',Line(dash,headers:mediaHeaders,quality:'DASH 自动',qualityId:'dash:auto',
          label:'dash',routeId:'dash:auto',formatId:'dash',validity:_MediaDeadlines.of(id,dash)),10);
    }
    if(generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    if(tiers.isEmpty) return null;
    final keys=tiers.keys.toList()..sort((a,b) {
      final order=ranks[b]!.compareTo(ranks[a]!);
      return order==0?a.compareTo(b):order;
    });
    if (keepLevel && level.isNotEmpty && !tiers.containsKey(level)) {
      throw const Failure(Problem.unavailable,'所选画质已失效，请重新选择');
    }
    final chosen=tiers.containsKey(level)?level:keys.first;
    return StreamInfo.renditions(current,{for(final key in keys) key:tiers[key]!},chosen,
        current:()=>_profileVersion==generation);
  }
}
