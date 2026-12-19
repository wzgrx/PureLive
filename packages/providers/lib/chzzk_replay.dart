part of 'astra_providers.dart';

/// A recording is a single public video, regardless of the number of media
/// pieces or encodings. Use the channel from the verified detail for links
/// opened outside the archive and check it against the catalogue when known.
extension _ChzzkRecordings on ReplayArchive {
  static final _channel=RegExp(r'^[0-9a-f]{32}$');
  static final _level=RegExp(r'^mp4-[1-9][0-9]{2,3}$');

  static bool _published(Json row,{bool detail=false}) {
    final author=_map(row['channel']);
    final title=row['videoTitle'];
    return row['videoType']=='REPLAY' && row['adult']==false &&
        row['paidProductId']==null && row['blindType']==null &&
        (!detail || row['exposure']==true) &&
        title is String && title.trim().isNotEmpty && title.length<=4096 &&
        _channel.hasMatch(_str(author['channelId']));
  }

  static bool _plain(Json row) {
    final drm=row['contentProtection'];
    return (drm==null || drm is List && drm.isEmpty) &&
        row['segmentBase']==null && row['segmentList']==null;
  }

  static Uri? _rewind(Object? value) {
    if (value is! String || value.isEmpty || value.length>262144) return null;
    try {
      final rows=_map(jsonDecode(value))['media'];
      if (rows is! List || rows.length>16) return null;
      for (final row in rows.whereType<Json>()) {
        if (row['mediaId']!='HLS' || !_plain(row)) continue;
        final raw=row['path'];
        if (raw is! String || raw.length>8192) continue;
        final uri=Uri.tryParse(raw);
        if (uri==null || uri.scheme!='https' || uri.hasPort || uri.userInfo.isNotEmpty ||
            uri.hasFragment || !uri.path.toLowerCase().endsWith('.m3u8')) continue;
        if (const ['akamaized.net','naver.com','navercdn.com','pstatic.net']
            .any((zone)=>uri.host==zone || uri.host.endsWith('.'+zone))) return uri;
      }
    } on FormatException {
      // A completed MPD may still be available after the rewind window.
    }
    return null;
  }

  static Uri? _file(Object? value) {
    if (value is! String || value.length>8192) return null;
    final uri=Uri.tryParse(value);
    return uri!=null && _NaverTimeline.cdn(uri) && uri.path.toLowerCase().endsWith('.mp4')?uri:null;
  }

  static int? _height(Object? value) {
    final height=_number(value);
    return height>=100 && height<=4320?height:null;
  }

  Future<StreamInfo> _chzzkRecording(Room room,String video,String? requested) async {
    if (requested!=null && requested!='auto' && !_level.hasMatch(requested)) {
      throw const Failure(Problem.unsupported,'此视频未提供可切换的画质');
    }
    final info=await payload('chzzk','api.chzzk.naver.com','/service/v3/videos/'+video);
    if (!_published(info,detail:true)) throw const Failure(Problem.login,'该回放暂不可公开播放');
    final channel=_map(info['channel']);
    final id=_str(channel['channelId']);
    if (_str(info['videoNo'])!=video || room.userId.isNotEmpty && room.userId.toLowerCase()!=id) {
      throw const Failure(Problem.unavailable,'视频标识已变更');
    }
    final seconds=_number(info['duration']);
    final actual=_item('chzzk',video,creatorId:id,fromArchive:room.fromArchive,
        name:_str(info['videoTitle']),author:_firstLabel([channel['channelName'],room.name]),
        date:_time(info['publishDateAt'])??room.started,
        length:room.group.isNotEmpty?room.group:ReplayArchive._partLength(seconds),
        image:_webUrl(info['thumbnailImageUrl'])??room.cover);
    final request=headers('chzzk');
    final playlist=_rewind(info['liveRewindPlaybackJson']);
    if (playlist!=null && (requested==null || requested=='auto')) {
      return StreamInfo.renditions(actual,{
        'auto':[Line(playlist,quality:'自动',qualityId:'auto',headers:request,label:'hls',formatId:'hls')],
      },'auto');
    }
    final key=info['inKey'],asset=_str(info['videoId']);
    if (info['vodStatus']!='ABR_HLS' || !RegExp(r'^[a-zA-Z0-9_-]{16,128}$').hasMatch(asset) ||
        key is! String || key.trim().isEmpty || key.length>2048) {
      throw const Failure(Problem.unavailable,'平台暂未提供可播放的公开回放');
    }
    final response=await http.read(Uri.https('apis.naver.com','/neonplayer/vodplay/v1/playback/'+asset,
        {'key':key,'env':'real','lc':'en_US','cpl':'en_US'}),
        headers:{...request,'Accept':'application/json'},maxBytes:2*1024*1024);
    return _renditions(actual,_map(jsonDecode(response)),seconds,request,requested);
  }

  StreamInfo _renditions(Room room,Json manifest,int seconds,Map<String,String> request,String? requested) {
    final sequences=<int,VodSequence>{};
    final files=<int,Uri>{};
    final sizes=<int,({int width,int height})>{};
    final periods=manifest['period'];
    if (!_plain(manifest) || manifest['segmentTemplate']!=null) {
      throw const Failure(Problem.unsupported,'此视频未提供可切换的画质');
    }
    if (periods!=null) {
      if (_str(manifest['type']).toLowerCase()!='static' || periods is! List || periods.length!=1) {
        throw const Failure(Problem.malformed,'未识别回放信息');
      }
      final period=_map(periods.single);
      final tracks=period['adaptationSet'];
      if (!_plain(period) || period['segmentTemplate']!=null || tracks is! List || tracks.length>16) {
        throw const Failure(Problem.malformed,'未识别回放信息');
      }
      for (final group in tracks.whereType<Json>()) {
        final variants=group['representation'];
        if (!_plain(group) || variants is! List || variants.length>24) continue;
        for (final rep in variants.whereType<Json>()) {
          final mime=rep['mimeType']??group['mimeType'];
          final codecs=_str(rep['codecs']??group['codecs']).toLowerCase().split(',').map((c)=>c.trim());
          final h=_height(rep['height']??group['height']);
          if (h==null || !_plain(rep) || !codecs.any((c)=>c.startsWith('avc1.')) ||
              !codecs.any((c)=>c.startsWith('mp4a.'))) continue;
          if (mime=='video/mp2t' && !sequences.containsKey(h)) {
            final schedule=_NaverTimeline.read(group,rep,seconds);
            if (schedule==null) continue;
            sequences[h]=schedule;
          } else if (mime=='video/mp4' && group['segmentTemplate']==null &&
              rep['segmentTemplate']==null && !files.containsKey(h)) {
            final urls=rep['baseURL'];
            if (urls is! List || urls.length>8) continue;
            final url=urls.whereType<Json>().map((row)=>_file(row['value'])).whereType<Uri>().firstOrNull;
            if (url==null) continue;
            files[h]=url;
          } else {
            continue;
          }
          final width=_number(rep['width']??group['width']);
          if (width>0 && width<=8192) sizes.putIfAbsent(h,()=>(width:width,height:h));
        }
      }
    } else if (manifest['type']==null || _str(manifest['type']).toLowerCase()=='static') {
      // The older whole-file response has no periods. Never use this
      // branch to reinterpret a rejected period or an encrypted track.
      final legacy=_map(manifest['videos']);
      final entries=legacy['list'];
      if (_plain(legacy) && legacy['segmentTemplate']==null && entries is List && entries.length<=64) {
        for (final row in entries.whereType<Json>()) {
          if (!_plain(row) || row['segmentTemplate']!=null) continue;
          final option=_map(row['encodingOption']);
          final h=_height(option['height']??row['height']??
              RegExp(r'^([0-9]{3,4})[pP]$').firstMatch(_str(option['name']))?.group(1));
          final url=_file(row['source']);
          if (h!=null && url!=null) files.putIfAbsent(h,()=>url);
        }
      }
    }
    final heights={...files.keys,...sequences.keys}.toList()..sort();
    if (heights.isEmpty) throw const Failure(Problem.unavailable,'平台暂未提供可播放的公开回放');
    final options=<String,List<Line>>{};
    for (final h in heights) {
      final id='mp4-'+h.toString();
      final timeline=sequences[h],mp4=files[h];
      options[id]=[Line(mp4??timeline!.first,quality:h.toString()+'P',qualityId:id,
          codec:'avc',formatId:mp4==null?'vod-ts':'mp4',declaredSize:sizes[h],
          vodSequence:timeline,headers:request,label:mp4==null?'ts':'mp4')];
    }
    if (requested!=null && requested!='auto' && !options.containsKey(requested)) {
      throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
    }
    return StreamInfo.renditions(room,options,
        requested==null || requested=='auto'?options.keys.first:requested,replayFallback:true);
  }
}
