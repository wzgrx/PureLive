part of 'astra_providers.dart';

typedef _BiliStreams=({Room room,List<_BiliLine> lines,Map<int,String> levels,bool rotate});

int _biliQuality(Object? value) {
  final q=int.tryParse(Bilibili.text(value));
  return q==null || q<1 || q>0x7fffffff?0:q;
}

String _biliTier(int q,String? caption)=>switch(q) {
  30000=>'杜比',20000=>'4K',15000=>'2K',10000=>'原画',400=>'蓝光',250=>'超清',150=>'高清',80=>'流畅',
  _=>caption!=null && caption.isNotEmpty && caption.length<=42?caption:'清晰度 '+q.toString(),
};

String _biliCodec(Object? value)=>switch(Bilibili.text(value).toLowerCase()) {
  'h264'||'h.264'||'avc'||'avc1'||'live-h264'=>'avc',
  'h265'||'h.265'||'hevc'||'hev1'||'hvc1'||'live-hevc'=>'hevc',
  'av1'||'av01'||'live-av1'=>'av1',
  _=>'',
};

// Hold the metadata next to its own delivery. A second, AVC-only response
// can describe a different tier, resolution and instantaneous bandwidth.
final class _BiliLine {
  _BiliLine(this.uri,this.level,this.accepts,this.protocol,this.format,this.codec,
      this.audio,this.size,this.average)
      : validity=_MediaDeadlines.of('bilibili',uri);
  final Uri uri;
  final MediaValidity? validity;
  final int level,average;
  final Set<int> accepts;
  final String protocol,format,codec,audio;
  final ({int width,int height})? size;
  SourceEncoding? origin;
  // A source candidate can share the entire transport with its converted
  // sibling. Keep the old identifier for ordinary and unclassified lines.
  String get route=>[uri.host,protocol,format,codec,
      if (origin==SourceEncoding.candidate) 'candidate'].join('|');
  int get transportRank {
    final source=switch(protocol) {'http_stream'=>0,'http_hls'=>1,_=>2};
    return source*3+(switch(format) {'flv'=>0,'ts'=>1,_=>2});
  }
  int get edgeRank=>uri.host.contains('mcdn')?1:0;
  int get fallbackRank=>transportRank*4+(codec=='avc'?0:2)+edgeRank;
  bool conflicts(_BiliLine other)=>level!=other.level || codec!=other.codec ||
      protocol!=other.protocol || format!=other.format ||
      size!=null && other.size!=null && size!=other.size;

  Line present(String tier) {
    final container=switch(format) {'flv'=>'FLV','ts'=>'HLS · TS',_=>'HLS · fMP4'};
    return Line(uri,validity:validity,quality:tier,codec:codec,declaredSize:size,
        label:audio.isEmpty?format:container+' · '+audio,origin:origin,
        qualityId:level.toString(),formatId:format=='flv'?'flv':'hls',
        routeId:route,headers:Bilibili._headers);
  }
}

// Compare published names only within one response. A numeric suffix can
// belong to the stream name itself. It proves neither source nor transcode.
final _biliStreamName=RegExp(
    r'/([^/]+?)(?:_(bluray|prohevc|4k|raw))?(?:/index\.m3u8|\.(?:flv|m3u8))$',
    caseSensitive:false);
void _biliSourceHints(Iterable<_BiliLine> lines) {
  final converted=<String>{};
  final unmarked=<_BiliLine,String>{};
  for (final line in lines) {
    if (line.level!=10000) continue;
    final name=_biliStreamName.firstMatch(line.uri.path);
    if (name==null) continue;
    final key=name.group(1)!,marker=name.group(2)?.toLowerCase();
    if (marker=='raw') {
      line.origin=SourceEncoding.candidate;
    } else if (marker!=null) {
      line.origin=SourceEncoding.converted;
      converted.add(key);
    } else if (key.startsWith('live_') && key.length>5) {
      unmarked[line]=key;
    }
  }
  for (final item in unmarked.entries) {
    if (converted.contains(item.value)) item.key.origin=SourceEncoding.candidate;
  }
}

bool _biliFlag(Object? v)=>v==true || v==1 || v=='1' || v=='true';

void _biliAllowed(Json json) {
  final guarded=_biliFlag(json['encrypted']) && !_biliFlag(json['pwd_verified']);
  if (guarded || _biliFlag(json['is_locked']) || _biliFlag(json['is_hidden']) ||
      _biliFlag(json['is_blocked']) || _biliFlag(json['is_preview'])) {
    throw const Failure(Problem.login,'请先在哔哩哔哩确认观看资格');
  }
}

Room _broadcastRoom(Room room,bool rerun,Json response) {
  // S06 reports live_start_time, S07 live_time. A long room number can
  // stay unchanged across back-to-back broadcasts. Never merge those.
  final rawOwner=Bilibili.text(response['uid']);
  final owner=RegExp(r'^[1-9]\d{0,19}$').hasMatch(rawOwner)?rawOwner:room.userId;
  final announced=rerun?null:Bilibili._liveStart(response['live_time']);
  final prior=room.status==Broadcast.live?room.started:null;
  if (room.userId.isNotEmpty && room.userId!='0' && owner!=room.userId ||
      prior!=null && announced!=null && !prior.isAtSameMomentAs(announced)) {
    throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
  }
  final start=rerun?null:prior??announced;
  if (rerun==(room.status==Broadcast.replay) &&
      rerun==(room.listingNotice==ListingNotice.carousel) &&
      (rerun || room.status==Broadcast.live) && owner==room.userId && start==room.started) return room;
  final ongoing=!rerun && room.status==Broadcast.live;
  return Room(room.id,title:room.title,name:room.name,userId:owner,
    areaId:room.areaId,group:room.group,avatar:room.avatar,cover:room.cover,link:room.link,
    started:start,popularity:ongoing?room.popularity:null,
    online:ongoing?room.online:null,
    facts:ongoing && room.facts!=null?room.facts:LiveRoomFacts(channel:room.chatRoom.value,
      introduction:room.facts?.introduction??'',notice:room.facts?.notice??''),
    status:rerun?Broadcast.replay:Broadcast.live,
    listingNotice:rerun?ListingNotice.carousel:null);
}

/// A directory's 'online' is popularity, not concurrent viewers. Only the
/// enabled watched_show field represents a cumulative count.
LiveRoomFacts _biliFacts(Json row,String room,{required bool live,LiveRoomFacts? previous}) {
  final watched=_map(row['watched_show']);
  final total=live && watched['switch']==true?Room.count(watched['num']):null;
  String plain(Object? value) {
    if (value is! String || value.length>32768) return '';
    final text=value.replaceAll(RegExp(r'<(?:br\s*/?|/p|/div)>',caseSensitive:false),'\n')
        .replaceAll(RegExp(r'[\u0000-\u0008\u000b-\u001f\u007f]'),' ');
    return _htmlChatText(text).replaceAll(RegExp(r'\n{3,}'),'\n\n').trim();
  }
  final notice=plain(_map(row['news_info'])['content']??row['notice']);
  return LiveRoomFacts(channel:room,
      followers:Room.count(row['attentions'])??Room.count(row['attention'])??previous?.followers,
      totalViewers:total??
      (live && !row.containsKey('watched_show')?previous?.totalViewers:null),
      introduction:row.containsKey('description')?plain(row['description']):previous?.introduction??'',
      notice:row.containsKey('news_info')||row.containsKey('notice')?notice:previous?.notice??'');
}

extension _BiliPlayback on Bilibili {
  int get _playViewer {
    final client=http;
    return client is AccountContext?client.generation:0;
  }
  void _sameViewer(int expected) {
    if (_playViewer!=expected) throw const Failure(Problem.cancelled,'账号已切换，请返回房间重新播放');
  }

  Future<_BiliStreams> _streamSet(Room room,int requested,String codecs,int viewer,
      {required Duration budget}) async {
    _sameViewer(viewer);
    final number=room.chatRoom.value;
    final envelope=_map(await data('/xlive/web-room/v2/index/getRoomPlayInfo',{
      'room_id':number,'protocol':'0,1','format':'0,1,2','codec':codecs,
      'qn':requested.toString(),'platform':'web','ptype':'8','dolby':'5','panorama':'1','mask':'0',
    },deadline:RequestDeadline(budget)));
    _sameViewer(viewer);
    _biliAllowed(envelope);
    final actual=Bilibili.text(envelope['room_id']);
    if (actual.isNotEmpty && actual!='0' && actual!=number) {
      throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
    }
    final state=Bilibili.text(envelope['live_status']);
    if (state=='0') throw const Failure(Problem.offline,'主播尚未开播');
    final rerun=state=='2' || state.isEmpty && room.status==Broadcast.replay;
    final status=_broadcastRoom(room,rerun,envelope);
    if (envelope['playurl_info']==null) {
      final types=envelope['all_special_types'];
      if (types is List && types.any((v)=>Bilibili.text(v)=='1')) {
        throw const Failure(Problem.login,'该场直播需要平台观看资格');
      }
      if (state=='2') return (room:status,lines:<_BiliLine>[],levels:<int,String>{},rotate:true);
      if (state=='1') throw const Failure(Problem.unavailable,'平台暂未提供该场直播线路');
      throw const Failure(Problem.malformed,'直播播放信息缺失');
    }
    final play=_map(_map(envelope['playurl_info'])['playurl']);
    final names=<int,String>{
      for (final item in _rows(play['g_qn_desc']))
        _biliQuality(item['qn']):Bilibili.text(item['desc']),
    };
    final levels=<int,String>{};
    final all=<_BiliLine>[];
    for (final stream in _rows(play['stream'])) {
      final protocol=Bilibili.text(stream['protocol_name']);
      for (final format in _rows(stream['format'])) {
        final kind=Bilibili.text(format['format_name']).toLowerCase();
        if (!const {'flv','ts','fmp4'}.contains(kind)) continue;
        for (final variant in _rows(format['codec'])) {
          final served=_biliQuality(variant['current_qn']);
          final accepted=variant['accept_qn'];
          final tiers=<int>{
            served,if (accepted is List) ...accepted.take(64).map(_biliQuality),
          }..remove(0);
          for (final q in tiers) { levels[q]=_biliTier(q,names[q]); }
          if (served==0) continue;
          final named=_biliCodec(variant['codec_name']);
          final type=named.isNotEmpty?named:
              _biliCodec(Bilibili.text(_map(variant['video_codecs'])['base']).split('.').first);
          final declaredAudio=Bilibili.text(_map(variant['audio_codecs'])['base']).toLowerCase();
          final audio=declaredAudio=='mp4a.40.2'?'AAC-LC':'';
          final media=_map(variant['media_info']);
          final w=_biliQuality(media['width']),h=_biliQuality(media['height']);
          final size=w>0 && h>0 && w<=16384 && h<=16384?(width:w,height:h):null;
          final average=_biliQuality(media['realtime_avg_bw']);
          final base=Bilibili.text(variant['base_url']);
          if (!base.startsWith('/') || base.startsWith('//') || base.contains('\\')) continue;
          for (final edge in _rows(variant['url_info'])) {
            final host=Bilibili.text(edge['host']);
            final origin=Uri.tryParse(host);
            if (origin==null || !const {'https','http'}.contains(origin.scheme) ||
                origin.host.isEmpty || origin.userInfo.isNotEmpty || origin.hasQuery || origin.hasFragment ||
                origin.path.isNotEmpty && origin.path!='/') continue;
            // The path and the transport parameters must come from this
            // very codec and CDN. Do not reuse a peer's query or host.
            final prefix=host.endsWith('/')?host.substring(0,host.length-1):host;
            final uri=Uri.tryParse(prefix+base+Bilibili.text(edge['extra']));
            if (uri==null || uri.origin!=origin.origin || uri.hasFragment || uri.userInfo.isNotEmpty) continue;
            all.add(_BiliLine(uri,served,tiers,protocol,kind,type,audio,size,average));
          }
        }
      }
    }
    return (room:status,lines:all,levels:levels,rotate:false);
  }

  Future<StreamInfo> _selectStreams(Room room,String level,String route,String codec,
      {bool recovering=false}) async {
    final viewer=_playViewer;
    final requested=level=='carousel'?10000:_biliQuality(level);
    if (requested==0) throw const Failure(Problem.unavailable,'请选择有效画质');
    final preference=switch(codec) {'h265'=>'hevc','av1'=>'av1','auto'=>'',_=>'avc'};
    // Ask for all decodable variants in one operation. If that answer is
    // malformed or has dropped the desired tier, check the standard set once.
    // Recovery uses only the standard set and never repeats discovery.
    _BiliStreams? full;
    if (!recovering) {
      try {
        full=await _streamSet(room,requested,'0,1,2',viewer,budget:const Duration(seconds:3));
      } on Failure catch (e) {
        if (!const {Problem.malformed,Problem.transport}.contains(e.kind) ||
            const {401,403,412,429,451}.contains(e.httpStatus)) rethrow;
      } on TimeoutException {
        // A fresh standard request below gets its own deadline.
      } on FormatException {
        // A malformed optional codec list should not hide a usable AVC stream.
      }
    }
    if (full!=null && full.rotate) return _roundVideo(full.room,viewer);
    final offered=full?.lines??const <_BiliLine>[];
    _BiliStreams? standard;
    if (!offered.any((line)=>line.codec=='avc' && line.level==requested)) {
      try {
        // The first answer may supply an owner or start missing from
        // the room card. Preserve it when checking the second answer.
        standard=await _streamSet(full?.room??room,requested,'0',viewer,
            budget:Duration(seconds:offered.isEmpty?9:3));
      } on TimeoutException {
        if (offered.isEmpty) throw const Failure(Problem.transport,'连接超时，请检查网络后重试');
      } catch (error) {
        if (offered.isEmpty || error is Failure && (const {
          Problem.login,Problem.cancelled,Problem.offline,
        }.contains(error.kind) || const {401,403,451}.contains(error.httpStatus))) rethrow;
      }
    }
    _sameViewer(viewer);
    if (standard!=null && standard.rotate) return _roundVideo(standard.room,viewer);
    final main=standard!=null && standard.lines.isNotEmpty?standard:full;
    if (main==null || main.lines.isEmpty) throw const Failure(Problem.unavailable,'该场次暂无可播放线路');
    final sets=[main,if (full!=null && !identical(full,main) && full.room.status==main.room.status) full];
    // Resolve duplicate deliveries before picking the tier. If the later
    // standard answer acknowledges 250 for the same URI, an earlier 10000
    // must not promote it or serve as evidence for a sibling's source hint.
    final lines=<Uri,(_BiliLine,int)>{};
    final disputed=<Uri>{};
    final tiers=<int,String>{};
    final available=<String,Set<String>>{};
    for (final (i,set) in sets.indexed) {
      for (final tier in set.levels.entries) {
        tiers.putIfAbsent(tier.key,()=>tier.value);
      }
      for (final line in set.lines) {
        final previous=lines[line.uri];
        if (previous==null) {
          lines[line.uri]=(line,i);
        } else if (line.conflicts(previous.$1)) {
          disputed.add(line.uri);
          if (previous.$2==i && line.fallbackRank<previous.$1.fallbackRank) {
            lines[line.uri]=(line,i);
          }
        }
      }
    }
    final exact=lines.values.any((entry)=>entry.$1.level==requested);
    final served=exact?requested:lines.values.where((entry)=>entry.$2==0)
        .map((entry)=>entry.$1).reduce((a,b)=>a.fallbackRank<=b.fallbackRank?a:b).level;
    lines.removeWhere((_,entry)=>entry.$1.level!=served);
    for (final (i,set) in sets.indexed) {
      if (served==10000) {
        _biliSourceHints(set.lines.where((line)=>!disputed.contains(line.uri)));
      }
      for (final line in set.lines) {
        if (disputed.contains(line.uri)) continue;
        if (line.codec.isNotEmpty) {
          for (final q in line.accepts) {
            (available[q.toString()]??=<String>{}).add(line.codec);
          }
        }
        if (line.level!=served) continue;
        // A standard response can repeat one delivery without its sibling.
        // Retain the complete observation, never mix fields across replies.
        if (line.origin==SourceEncoding.candidate && lines[line.uri]!.$1.origin==null) {
          lines[line.uri]=(line,i);
        }
      }
    }
    final original=served==10000 && requested==10000 && preferRaw?.call()==true &&
        lines.values.any((row)=>row.$1.origin==SourceEncoding.candidate);
    int rank(_BiliLine item) {
      final explicit=preference.isNotEmpty && item.codec!=preference;
      final encoding=item.codec=='avc'?0:item.codec.isEmpty?2:1;
      return (route.isNotEmpty && item.route!=route?100000:0)+(explicit?10000:0)+
          (original?_originRank(item)*1000:0)+encoding*100+item.transportRank*10+item.edgeRank;
    }
    final ordered=lines.values.indexed.toList()..sort((a,b) {
      final (left,one)=a.$2;
      final (right,two)=b.$2;
      final diff=rank(left).compareTo(rank(right));
      if (diff!=0) return diff;
      if (original && left.origin==SourceEncoding.candidate && right.origin==SourceEncoding.candidate &&
          left.codec.isNotEmpty && right.codec.isNotEmpty) {
        // Compare realtime_avg_bw only within one sample and codec. Its
        // units are unspecified, so it is not a declared bits/s value.
        final codecOrder=left.codec.compareTo(right.codec);
        if (codecOrder!=0) return codecOrder;
        if (one!=two) return one.compareTo(two);
        final bandwidth=right.average.compareTo(left.average);
        if (bandwidth!=0) return bandwidth;
      }
      return a.$1.compareTo(b.$1);
    });
    final qualities=tiers.keys.toList()..sort((a,b)=>b.compareTo(a));
    final age=Stopwatch()..start();
    late final StreamInfo result;
    result=StreamInfo(main.room,ordered.map((row)=>row.$2.$1.present(tiers[served]!)),levels:{
      for (final q in qualities) q.toString():tiers[q]!,
    },currentLevel:served.toString(),levelCodecs:available,
        // Opening a room already asked for this tier. A default preference
        // must not immediately repeat both requests after a downgrade.
        initialLevel:!recovering && !exact && tiers.containsKey(requested)?(key) {
          if (key!=requested.toString() || age.elapsed>const Duration(seconds:10)) return null;
          _sameViewer(viewer);
          if (result.lines.any((line)=>line.validity?.expired(DateTime.now())==true)) return null;
          return result;
        }:null);
    return result;
  }

  /// A public carousel without a live CDN plays its currently scheduled
  /// archive. The room owns the chat and history, not the underlying BV.
  Future<StreamInfo> _roundVideo(Room room,int viewer,{bool refresh=true}) async {
    final number=room.chatRoom.value;
    _sameViewer(viewer);
    final programme=_map(await data('/live/getRoundPlayVideo',{'room_id':number}));
    final age=Stopwatch()..start();
    _sameViewer(viewer);
    _biliAllowed(programme);
    final bv=Bilibili.text(programme['bvid']),cid=Bilibili.text(programme['cid']);
    final reported=Bilibili.text(programme['room_id']);
    if (!RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(bv) ||
        !RegExp(r'^[1-9]\d{0,19}$').hasMatch(cid) ||
        reported.isNotEmpty && reported!=number) {
      throw const Failure(Problem.unavailable,'轮播节目暂未就绪，请刷新直播间');
    }
    final rawTime=Bilibili.text(programme['play_time']);
    final seconds=rawTime.isEmpty?0:int.tryParse(rawTime);
    if (seconds==null || seconds<0 || seconds>=604800) {
      throw const Failure(Problem.unavailable,'轮播时间异常，请刷新直播间');
    }
    final path=_map(await data('/x/player/playurl',{
      'bvid':bv,'cid':cid,'qn':'80','fnval':'0','fnver':'0',
      'fourk':'1','platform':'html5','high_quality':'1',
    },host:'api.bilibili.com'));
    _sameViewer(viewer);
    _biliAllowed(path);
    for (final item in {'bvid':bv,'cid':cid}.entries) {
      final echo=Bilibili.text(path[item.key]);
      if (echo.isNotEmpty && echo!=item.value) {
        throw const Failure(Problem.unavailable,'轮播内容已变化，请刷新直播间');
      }
    }
    final rawFiles=path['durl'];
    if (rawFiles is! List || rawFiles.isEmpty || rawFiles.length>1000 ||
        rawFiles.any((entry)=>entry is! Json)) {
      throw const Failure(Problem.unavailable,'平台没有返回可播放的轮播视频');
    }
    final files=rawFiles.cast<Json>().toList();
    if (files.every((f)=>_number(f['order'])>0)) {
      files.sort((a,b)=>_number(a['order']).compareTo(_number(b['order'])));
      if (files.indexed.any((pair)=>_number(pair.$2['order'])!=pair.$1+1)) {
        throw const Failure(Problem.unavailable,'轮播分段不完整，请刷新直播间');
      }
    }
    // Account for the archive lookup before choosing a segment. Starting
    // late can move the player into the next file of this very programme.
    var offset=seconds*1000+age.elapsedMilliseconds;
    age.reset();
    final headers={...Bilibili._headers,'Referer':'https://www.bilibili.com/video/'+bv+'/'};
    for (var i=0;i<files.length;i++) {
      final entry=files[i];
      var length=_number(entry['length']);
      if (length<=0 && files.length==1) length=_number(path['timelength']);
      if (length>604800000 || length<=0 && files.length>1) {
        throw const Failure(Problem.unavailable,'轮播分段时长异常，请稍后重试');
      }
      if (length>0 && offset>=length) {
        offset-=length;
        continue;
      }
      final slot=CarouselSlot(bv+'/'+cid,i+1,Duration(milliseconds:offset),
          length>0?Duration(milliseconds:length):null,age);
      final urls=<Uri>{};
      final backups=entry['backup_url'];
      for (final raw in [entry['url'],if (backups is List) ...backups.take(32)]) {
        final uri=Uri.tryParse(Bilibili.text(raw));
        if (uri==null || !const {'https','http'}.contains(uri.scheme) ||
            uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment) continue;
        urls.add(uri);
      }
      if (urls.isEmpty) throw const Failure(Problem.unavailable,'该轮播分段暂无线路');
      final lines=[
        for (final uri in urls) Line(uri,carousel:slot,quality:'轮播',qualityId:'carousel',
          label:'mp4',formatId:'mp4',routeId:'carousel|'+uri.host,headers:headers),
      ];
      return StreamInfo(room,lines,levels:const {'carousel':'轮播'},currentLevel:'carousel');
    }
    if (refresh) {
      await Future<void>.delayed(const Duration(milliseconds:900));
      _sameViewer(viewer);
      return _roundVideo(room,viewer,refresh:false);
    }
    throw const Failure(Problem.unavailable,'当前轮播片段已结束，请刷新直播间');
  }
}
