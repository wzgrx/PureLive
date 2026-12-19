part of 'astra_providers.dart';

typedef _YouTubeWatch=({Json data,String page,Room room});

/// A feed may contain several simultaneous broadcasts by one channel.
/// Typed links, status checks and a running player have different scopes.
extension _YouTubeRoomLookup on YouTubeLive {
  String _ownerOf(Room room) {
    if (YouTubeAddress.channel.hasMatch(room.id.value)) return room.id.value;
    if (YouTubeAddress.channel.hasMatch(room.userId)) return room.userId;
    final owner=room.facts?.channel??'';
    if (YouTubeAddress.channel.hasMatch(owner)) return owner;
    // Some older saved videos retained the public channel URL but no userId.
    final linked=YouTubeAddress.parse(room.link)??'';
    return YouTubeAddress.channel.hasMatch(linked)?linked:'';
  }

  static const _viewerOnly={'LOGIN_REQUIRED','AGE_CHECK_REQUIRED','CONTENT_CHECK_REQUIRED'};
  static final _initialPlayer=RegExp(
      r'''(?:\bytInitialPlayerResponse|window\[['"]ytInitialPlayerResponse['"]\])\s*=\s*\{''');
  static final _initialPage=RegExp(
      r'''(?:\bytInitialData|window\[['"]ytInitialData['"]\])\s*=\s*\{''');

  static Json _readObject(RegExp pattern,String html) {
    // A broken initial assignment may precede the actual page data. Keep
    // the first decodable object and bound rescans of an unclosed object.
    for (final marker in pattern.allMatches(html).take(8)) {
      final value=_jsonAt(html,marker.end-1);
      if (value is Json) return value;
    }
    return const {};
  }

  static final _watchLink=RegExp(
      r'''<link\b[^<>]{0,512}\brel\s*=\s*["']canonical["'][^<>]{0,512}\bhref\s*=\s*["']([^"'<>]{1,2048})["']''',
      caseSensitive:false);

  // A channel can return its selected live shelf instead of a player.
  // Do not take a video from a sidebar or an unrelated featured channel.
  String? _channelProgramme(Json root,String html,String owner) {
    final url=_watchLink.firstMatch(html)?.group(1);
    if (url!=null) {
      final target=YouTubeAddress.parse(Uri.tryParse(url));
      if (target!=null && YouTubeAddress.video.hasMatch(target)) return target;
    }
    final unnamed=<String>{};
    final simple=root['contents']==null;
    final primary=simple?_rows(root['items']):_listingNodes(root['contents']);
    for (final node in primary.take(6000)) {
      final modern=node['lockupViewModel'];
      if (modern is Json) {
        final card=_liveLockup(modern,'','');
        if (card!=null && card.userId==owner) return card.broadcastId;
        continue;
      }
      final item=simple && node.containsKey('videoId')
          ?node:_YouTubeCatalog._videoRow(node);
      final key=_str(item['videoId']);
      if (!YouTubeAddress.video.hasMatch(key)) continue;
      final row=_liveRow(item);
      if (row==null) continue;
      if (row.owners.singleOrNull==owner) return key;
      if (row.owners.isEmpty) unnamed.add(key);
    }
    return unnamed.singleOrNull;
  }

  Room _offlineChannel(Room prior,String reference,Json meta,bool canonical) {
    // Only a positive identity on the channel /live page establishes this.
    final owner=_str(meta['externalId']);
    final name=meta['title'];
    final expected=_ownerOf(prior);
    if (name is! String || name.trim().isEmpty ||
        !YouTubeAddress.channel.hasMatch(owner) || expected.isNotEmpty && owner!=expected ||
        YouTubeAddress.channel.hasMatch(reference) && owner!=reference) {
      throw const Failure(Problem.unavailable,'未找到当前直播间');
    }
    final vanity=YouTubeAddress.parse(Uri.tryParse(_str(meta['vanityChannelUrl'])));
    if (reference.startsWith('@') && vanity!=null && vanity.startsWith('@') &&
        vanity.toLowerCase()!=reference.toLowerCase()) {
      throw const Failure(Problem.malformed,'直播场次已变化，请刷新房间');
    }
    // An offline channel page has no current programme. In particular,
    // do not carry an ended show's title or poster into the next refresh.
    return Room(canonical?RoomId(id,owner):prior.id,
        name:name.trim(),title:'',
        userId:owner,avatar:_channelAvatar(meta['avatar'])??(prior.avatar==prior.cover?null:prior.avatar),
        areaId:prior.areaId,group:prior.areaId.isEmpty?'':prior.group,status:Broadcast.offline,
        link:YouTubeAddress.page(owner),facts:LiveRoomFacts(channel:owner,anchorId:owner,
            introduction:_RegionalSite.bio(meta['description'])));
  }

  Future<_YouTubeWatch> _readProgramme(Room prior,String reference,
      {bool canonical=false,bool allowChannel=false,String viaChannel=''}) async {
    final url=YouTubeAddress.page(reference);
    if (prior.id.source!=id || url==null) throw const Failure(Problem.malformed,'直播链接无效');
    final profile=_profileVersion;
    final html=await http.read(url,headers:headers,maxBytes:8388608);
    if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    final data=_readObject(_initialPlayer,html);
    final details=_map(data['videoDetails']);
    final condition=_str(_map(data['playabilityStatus'])['status']);
    final restricted=_viewerOnly.contains(condition) || details['isPrivate']==true;
    if (details.isEmpty) {
      if (restricted) throw const Failure(Problem.login,'该节目需要观看资格');
      if (condition.isNotEmpty && condition!='LIVE_STREAM_OFFLINE') {
        throw const Failure(Problem.unavailable,'未找到当前直播间');
      }
      if (YouTubeAddress.video.hasMatch(reference)) {
        throw const Failure(Problem.unavailable,'未找到当前直播间');
      }
      final root=_readObject(_initialPage,html);
      final metadata=_map(_map(root['metadata'])['channelMetadataRenderer']);
      final room=metadata.isEmpty?null:_offlineChannel(prior,reference,metadata,canonical);
      final channel=room?.userId??(YouTubeAddress.channel.hasMatch(reference)?reference:_ownerOf(prior));
      if (condition.isEmpty && channel.isNotEmpty) {
        final video=_channelProgramme(root,html,channel);
        if (video!=null) return _readProgramme(prior,video,canonical:canonical,viaChannel:channel);
      }
      if (room==null) throw const Failure(Problem.unavailable,'未找到当前直播间');
      return (room:room,data:data,page:html);
    }
    final meta=_map(_map(data['microformat'])['playerMicroformatRenderer']);
    final detailsOwner=_str(details['channelId']),pageOwner=_str(meta['externalChannelId']);
    final owner=detailsOwner.isNotEmpty?detailsOwner:pageOwner;
    final expected=_ownerOf(prior);
    final key=_str(details['videoId']);
    if (!YouTubeAddress.video.hasMatch(key) || !YouTubeAddress.channel.hasMatch(owner) ||
        pageOwner.isNotEmpty && pageOwner!=owner ||
        YouTubeAddress.video.hasMatch(reference) && reference!=key ||
        YouTubeAddress.channel.hasMatch(reference) && reference!=owner ||
        viaChannel.isNotEmpty && viaChannel!=owner ||
        expected.isNotEmpty && expected!=owner) {
      throw const Failure(Problem.malformed,'直播场次已变化，请刷新房间');
    }
    final times=_map(meta['liveBroadcastDetails']);
    final ended=_time(times['endTimestamp'])!=null;
    final on=!ended && condition!='LIVE_STREAM_OFFLINE' &&
        (details['isLive']==true || times['isLiveNow']==true);
    final liveInfo=_map(_map(_map(data['playabilityStatus'])['liveStreamability'])['liveStreamabilityRenderer']);
    final slate=_map(_map(liveInfo['offlineSlate'])['liveStreamOfflineSlateRenderer']);
    final scheduledTime=_time(slate['scheduledStartTime']);
    final start=_time(times['startTimestamp']);
    // An elapsed start timestamp alone also occurs on an ended show.
    // A delayed premiere can retain its explicit slate past its start.
    final scheduled=!on && !ended && (details['isUpcoming']==true ||
        condition=='LIVE_STREAM_OFFLINE' && (scheduledTime!=null || start?.isAfter(DateTime.now())==true));
    if (!on && !scheduled && details['isLiveContent']!=true && times.isEmpty) {
      if (restricted) throw const Failure(Problem.login,'该节目需要观看资格');
      // A regular public video identifies its creator for lookup only.
      // Never feed that video's finite media into a live player.
      if (viaChannel.isEmpty && (canonical || allowChannel) && condition=='OK' && details['isLiveContent']==false &&
          YouTubeAddress.video.hasMatch(reference)) {
        return _readProgramme(prior,owner,canonical:canonical);
      }
      throw const Failure(Problem.unavailable,'未找到当前直播间');
    }
    final same=YouTubeAddress.selected(prior)==key;
    final name=_firstLabel([details['author'],meta['ownerChannelName']]);
    final title=_text(details['title']).trim();
    if (on && (name.isEmpty || title.isEmpty)) {
      throw const Failure(Problem.malformed,'未找到当前直播间');
    }
    final image=_thumb(details['thumbnail'])??_thumb(meta['thumbnail']);
    final watch=_watchMetadata(html,owner);
    final avatar=prior.avatar==prior.cover?null:prior.avatar;
    final facts=LiveRoomFacts(channel:owner,anchorId:owner,upcoming:scheduled,
        scheduledFor:scheduled?scheduledTime??start:null,introduction:_RegionalSite.bio(details['shortDescription']));
    final room=Room(canonical?RoomId(id,owner):prior.id,
      name:name.isEmpty?prior.name:name,
      title:title.isEmpty && same && !prior.lookupHint?prior.title:title,userId:owner,
      online:on?watch.viewers:null,cover:image??(same?prior.cover:null),
      avatar:watch.avatar??avatar,started:on?start:null,
      status:on?Broadcast.live:Broadcast.offline,
      listingNotice:restricted?ListingNotice.restricted:null,
      broadcastId:on?key:'',areaId:prior.areaId,
      group:_firstLabel([if (prior.areaId.isNotEmpty) prior.group,meta['category'],
          if (same) prior.group]),facts:facts,
      link:YouTubeAddress.page(on || scheduled || YouTubeAddress.video.hasMatch(reference)?key:owner));
    return (room:room,data:data,page:html);
  }

  // The library is a channel shortcut. Recent visits may still point to the
  // selected programme, whereas an explicit link, a new search result and
  // every in-flight player/recorder retry must stay on the exact video.
  Future<_YouTubeWatch> _openProgramme(Room target,{required bool resume}) async {
    final selected=YouTubeAddress.selected(target);
    final known=_ownerOf(target);
    final reference=selected.isNotEmpty?selected:known.isNotEmpty?known:target.id.value;
    final saved=target.libraryTimeMs;
    if (!resume || saved==null || selected.isEmpty) return _readProgramme(target,reference);
    final profile=_profileVersion;
    final owner=known;
    final age=DateTime.now().millisecondsSinceEpoch-saved;
    // A watch-keyed bookmark can be the channel's other simultaneous show.
    // Age alone must not switch it to the channel's default live programme.
    if (!YouTubeAddress.video.hasMatch(target.id.value) && owner.isNotEmpty &&
        (saved<=0 || age<0 || age>=const Duration(minutes:30).inMilliseconds)) {
      return _readProgramme(target,owner);
    }
    final _YouTubeWatch current;
    try {
      current=await _readProgramme(target,selected,allowChannel:true);
    } on Failure catch (error) {
      final missing=error.httpStatus==404 || error.httpStatus==410 ||
          error.httpStatus==null && error.kind==Problem.unavailable && error.description=='未找到当前直播间';
      if (!missing || owner.isEmpty || profile!=_profileVersion) rethrow;
      return _readProgramme(target,owner);
    }
    final room=current.room;
    if (room.status==Broadcast.live || room.facts?.upcoming==true || room.listingNotice!=null ||
        !YouTubeAddress.channel.hasMatch(room.userId) ||
        !YouTubeAddress.video.hasMatch(YouTubeAddress.parse(room.link)??'')) return current;
    if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    return _readProgramme(room,room.userId);
  }

  Future<Room> _refreshProgramme(Room previous,{bool canonical=false}) async {
    final owner=_ownerOf(previous);
    final value=previous.id.value;
    final watchKey=YouTubeAddress.video.hasMatch(value);
    if (!canonical && previous.libraryTimeMs!=null) {
      if (watchKey) return (await _openProgramme(previous,resume:true)).room;
      if (owner.isNotEmpty) return (await _readProgramme(previous,owner)).room;
    }
    // Imported legacy ids can also arrive before the first library save.
    // An explicit live card, unlike a bare old id, pins a particular show.
    final legacy=!canonical && watchKey && !previous.lookupHint &&
        previous.link==null && (previous.broadcastId.isEmpty || owner.isEmpty);
    final confirmedEnd=!canonical && watchKey && owner.isNotEmpty &&
        previous.status==Broadcast.offline && previous.facts?.channel==owner &&
        previous.facts?.upcoming!=true && previous.listingNotice==null;
    if (confirmedEnd) return (await _readProgramme(previous,owner)).room;
    // A selected watch link can reach a status check before the initial
    // player has opened. It still selects that show, even with no live flag.
    final pinned=canonical || watchKey || previous.status==Broadcast.live ||
        previous.status==Broadcast.unknown || previous.facts?.upcoming==true
        ?YouTubeAddress.selected(previous):'';
    final profile=_profileVersion;
    final current=await _readProgramme(previous,pinned.isEmpty?value:pinned,
        canonical:canonical,allowChannel:legacy);
    final room=current.room;
    if (legacy && room.status==Broadcast.offline && room.facts?.upcoming!=true &&
        room.listingNotice==null && YouTubeAddress.channel.hasMatch(room.userId) &&
        YouTubeAddress.video.hasMatch(YouTubeAddress.parse(room.link)??'')) {
      if (profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      return (await _readProgramme(room,room.userId)).room;
    }
    return room;
  }

  _YouTubeWatch _requirePlaying(_YouTubeWatch result) {
    final room=result.room;
    final condition=_str(_map(result.data['playabilityStatus'])['status']);
    if (room.listingNotice==ListingNotice.restricted || _viewerOnly.contains(condition)) {
      throw Failure(Problem.login,'该节目需要观看资格',roomDetails:room);
    }
    if (room.status!=Broadcast.live) {
      throw Failure(Problem.offline,room.facts?.upcoming==true?'开播预告':
          result.data.isEmpty?'频道未开播':'本场直播已结束',roomDetails:room);
    }
    if (condition!='OK') throw Failure(Problem.unavailable,'平台限制了当前视频的播放',roomDetails:room);
    return result;
  }
}
