part of 'astra_providers.dart';

/// A Huya room, its presenter, a moment and a definition are four different
/// identities. Only the last two participate in reopening an archive stream.
extension _HuyaReplays on ReplayArchive {
  static final _numeric=RegExp(r'^[1-9][0-9]{0,18}$');
  static final _definition=RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
  static final _assignment=RegExp(r'\bwindow\s*\.\s*HNF_GLOBAL_INIT\s*=\s*\{');
  static final _response=RegExp(r'"userPageLiveRecordVideoRsp"\s*:\s*\{');
  static final _metadata=RegExp(
      r'"_(?:proto|write|read)"\s*:\s*function\s*\([^)]{0,128}\)\s*\{[^{}]{0,1024}\}');

  // Ignore look-alike fields in markup, recommendations and unrelated scripts.
  // Extract data only. The response also contains short serialization stubs.
  static Json _archivePage(String html) {
    for (final script in htmlParser.parse(html).querySelectorAll('script')) {
      final body=script.text;
      final start=_assignment.firstMatch(body);
      if (start==null) continue;
      final field=_response.allMatches(body,start.end).firstOrNull;
      if (field==null) continue;
      final literal=body.substring(field.end-1).replaceAll(_metadata,'"_meta":null');
      final data=_map(_jsonAt(literal,0));
      if (_str(_map(data['respHeader'])['code'])!='0') {
        throw const Failure(Problem.unavailable,'虎牙未提供回放内容');
      }
      final entries=_map(data['videoDataList'])['value'];
      if (entries is! List || entries.length>100) {
        throw const Failure(Problem.malformed,'回放列表结构变化');
      }
      return data;
    }
    throw const Failure(Problem.unavailable,'虎牙回放列表加载失败');
  }

  static String _duration(Object? value) {
    final text=_str(value);
    final fields=RegExp(r'^([0-9]{1,4}):([0-5]?[0-9]):([0-5]?[0-9])$').firstMatch(text);
    if (fields==null || int.parse(fields[1]!)>1000) return '';
    return text;
  }

  static Uri? _media(Object? value) {
    if (value is! String || value.length>16384) return null;
    final uri=_webUrl(value);
    if (uri==null || uri.hasFragment) return null;
    final path=uri.path.toLowerCase();
    if (!path.endsWith('.m3u8') && !path.endsWith('.mp4')) return null;
    return uri.scheme=='http' && !uri.hasPort ? uri.replace(scheme:'https') : uri;
  }

  // The source URL may say "yuanhua" even when the row says "4000".
  // Never use display text, a CDN hostname or the URL as the saved quality.
  static String? _tier(Uri uri,Json row) {
    try {
      final query=uri.queryParametersAll['definition'];
      if (query!=null && query.toSet().length!=1) return null;
      final value=_str(query?.firstOrNull);
      final id=value.isNotEmpty?value:_str(row['definition']);
      if (id.isNotEmpty) return _definition.hasMatch(id)?id:null;
      final height=_number(row['height']);
      return height>0 && height<=16384?'h'+height.toString():'default';
    } on FormatException {
      return null;
    }
  }

  static String _name(String id,Json row) {
    if (id=='yuanhua') return '原画';
    final name=_htmlChatText(row['defName']);
    if (name.isNotEmpty && name.length<=64 && !RegExp(r'[\x00-\x1f\x7f]').hasMatch(name)) return name;
    final height=_number(row['height']);
    if (height>0 && height<=16384) return height.toString()+'P';
    return switch(id) {'1300'=>'720P','350'=>'360P',_=>'默认'};
  }

  Future<StreamInfo> _huyaRecording(Room room,String video,String? requested) async {
    if (requested!=null && !_definition.hasMatch(requested)) {
      throw const Failure(Problem.unsupported,'此视频未提供可切换的画质');
    }
    final data=await payload('huya','liveapi.huya.com','/moment/getMomentContent',{'videoId':video});
    final info=_map(_map(data['moment'])['videoInfo']);
    if (info['vid']!=null && _str(info['vid'])!=video) {
      throw const Failure(Problem.unavailable,'视频标识已变更');
    }
    final rows=info['definitions'];
    if (rows is! List || rows.isEmpty) {
      throw const Failure(Problem.unavailable,'平台暂未提供可播放的公开回放');
    }
    if (rows.length>100) throw const Failure(Problem.malformed,'未识别回放信息');

    final buckets=<String,List<Line>>{};
    final rank=<String,int>{};
    final unique=<Uri>{};
    for (final row in rows.whereType<Json>()) {
      final width=_number(row['width']),height=_number(row['height']);
      // Test each field independently. An unexpected primary path should
      // not suppress a valid second HLS address or a native MP4 file.
      for (final raw in [row['m3u8'],row['url']]) {
        final uri=_media(raw);
        if (uri==null) continue;
        final key=_tier(uri,row);
        if (key==null || !unique.add(uri)) continue;
        final hls=uri.path.toLowerCase().endsWith('.m3u8');
        final score=key=='yuanhua'?1<<30:height.clamp(0,16384).toInt();
        rank[key]=max(score,rank[key]??0);
        final lines=buckets.putIfAbsent(key,()=>[]);
        final line=Line(uri,qualityId:key,quality:_name(key,row),
            declaredSize:width>0 && height>0 && width<=16384 && height<=16384
                ?(width:width,height:height):null,
            formatId:hls?'hls':'mp4',label:hls?'hls':'mp4',headers:headers('huya'));
        if (hls) {
          final firstFile=lines.indexWhere((l)=>l.formatId=='mp4');
          lines.insert(firstFile<0?lines.length:firstFile,line);
        } else {
          lines.add(line);
        }
      }
    }
    if (buckets.isEmpty) throw const Failure(Problem.unavailable,'平台暂未提供可播放的公开回放');
    if (requested!=null && !buckets.containsKey(requested)) {
      throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
    }
    final order=buckets.keys.toList()..sort((a,b) {
      final bySize=rank[b]!.compareTo(rank[a]!);
      return bySize!=0?bySize:a.compareTo(b);
    });
    final title=_htmlChatText(info['videoTitle']);
    final author=_htmlChatText(info['actorNick']);
    final uid=_str(info['actorUid']);
    final item=room.huyaRecording?room:_item('huya',video,fromArchive:room.fromArchive,
        name:title.isEmpty?room.title:title,author:author.isEmpty?room.name:author,
        creatorId:room.userId.isEmpty && _numeric.hasMatch(uid)?uid:room.userId,
        date:room.started??_time(info['videoUploadTime']),
        image:room.cover??_webUrl(info['videoBigCover'])??_webUrl(info['videoCover']),
        length:room.group.isEmpty?_duration(info['videoDuration']):room.group);
    return StreamInfo.renditions(item,{for (final id in order) id:buckets[id]!},requested??order.first);
  }
}

/// The presenter's room may currently point at an official recording. Keep
/// its room identity for following, but use the VOD timeline for playback.
extension _HuyaRoomRecording on Huya {
  Future<StreamInfo> _roomRecording(Room room,Json live,Json owner,String level,
      {required bool statusOnly}) async {
    Uri? media;
    String? tier;
    String video='';
    for (final field in const ['hls','hlsUrl']) {
      final candidate=_HuyaReplays._media(live[field]);
      if (candidate==null || !candidate.path.toLowerCase().endsWith('.m3u8')) continue;
      final id=_HuyaReplays._tier(candidate,const {});
      if (id==null) continue;
      try {
        final ids=candidate.queryParametersAll['vid']?.toSet();
        if (ids!=null && ids.length!=1) continue;
        final code=ids?.firstOrNull??'';
        if (_HuyaReplays._numeric.hasMatch(code)) video=code;
      } on FormatException {
        continue;
      }
      media=candidate;
      tier=id;
      break;
    }
    if (media==null || tier==null) {
      throw const Failure(Problem.offline,'平台暂未提供可播放的公开回放');
    }
    final target=Room(room.id,name:_firstLabel([owner['nick'],live['nick'],room.name]),
        title:_firstLabel([live['introduction'],live['roomName'],room.title]),
        cover:Huya._img(live['screenshot'])??room.cover,avatar:Huya._img(owner['avatar180'])??room.avatar,
        userId:Huya._presenterId(owner,live),status:Broadcast.replay,broadcastId:video,
        group:_firstLabel([live['gameFullName'],room.group]),
        areaId:_firstLabel([live['gid'],live['gameId'],room.areaId]));
    if (level.isNotEmpty && (!room.huyaRecording || video.isEmpty || video!=room.broadcastId)) {
      throw const Failure(Problem.unavailable,'视频标识已变更');
    }
    // Status refreshes for hundreds of follows must not resolve VOD ladders.
    // If the optional detail page disappears, the profile may still supply
    // one public stream. Never downgrade an explicit, different selection.
    final transport=net;
    final library=ReplayArchive(transport is AccountContext?(transport as AccountContext).anonymous:transport);
    if (!statusOnly && video.isNotEmpty) {
      try {
        return await library._huyaRecording(target,video,level.isEmpty?null:level)
            .timeout(const Duration(seconds:6));
      } on Failure catch (error) {
        if (error.kind==Problem.login || error.kind==Problem.cancelled ||
            error.kind==Problem.throttled || level.isNotEmpty && level!=tier) rethrow;
      } on TimeoutException {
        // The profile line below remains tied to this recording.
      } on FormatException {
        // Only the unrecognized optional metadata is discarded.
      }
    }
    if (level.isNotEmpty && level!=tier) {
      throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
    }
    final line=Line(media,quality:_HuyaReplays._name(tier,const {}),
        qualityId:tier,label:'hls',formatId:'hls',headers:library.headers('huya'));
    return StreamInfo.renditions(target,{tier:[line]},tier);
  }
}
