part of 'astra_providers.dart';

final class _YouTubeShelf {
  _YouTubeShelf(this.name,this.preview,this.browse,this.params,this.continuation,this.visitor);
  final String? continuation,visitor;
  final String name, browse, params;
  final List<Room> preview;
}

// The public live destination owns its tab list, page order and continuation.
// Each view has its own cursor. Neither page context nor media addresses
// are written into bookmarks or restored from another account.
final class _YouTubeDirectory {
  _YouTubeDirectory(this.version,this.profile);
  final String version;
  final int profile;
  final created=DateTime.now();
  final shelves=<String,_YouTubeShelf>{};
  // The public /live destination in the S01 listing can have a selected
  // tab with no endpoint. A chip-only layout still needs to recognize it.
  // This is an allow-list, never a source of fabricated category links.
  final destinations=<String>{'UC4R8DWoMoI7CAwX8_LjQHig'};
  final read=<String>{};
  String? next,visitor;
  ({String cursor,Future<void> request})? loading;
}

/// The same show can appear in several shelves. A channel can also have
/// multiple simultaneous shows. Keep the channel key for one of them and
/// use the other shows' public watch ids so RoomId-based grids keep both.
final class _YouTubeCards {
  final _seen=<String>{};
  final _primary=<String,String>{};

  List<Room> take(List<Room> rows) {
    // Choose deterministically within the first page for this channel,
    // without sorting the cards or changing an id already on screen.
    final first=<String,String>{};
    for (final room in rows) {
      final owner=room.userId,video=room.broadcastId;
      if (_primary.containsKey(owner) || _seen.contains(video)) continue;
      final before=first[owner];
      if (before==null || video.compareTo(before)<0) first[owner]=video;
    }
    _primary.addAll(first);
    return [
      for (final room in rows)
        if (_seen.add(room.broadcastId))
          _primary[room.userId]==room.broadcastId?room:
              Room(RoomId(room.id.source,room.broadcastId),name:room.name,title:room.title,
              userId:room.userId,broadcastId:room.broadcastId,link:room.link,status:room.status,
              listingNotice:room.listingNotice,online:room.online,started:room.started,
              group:room.group,areaId:room.areaId,cover:room.cover,avatar:room.avatar,facts:room.facts),
    ];
  }
}

/// Read the public live destination and only use continuation parameters
/// belonging to that response. A bookmark stores only the public area address.
extension _YouTubeCatalog on YouTubeLive {
  Iterable<Json> _nodes(Object? value,[int depth=0]) sync* {
    if (depth > 36) return;
    if (value is Json) {
      yield value;
      for (final child in value.values) {
        if (child is Map || child is List) yield* _nodes(child,depth+1);
      }
    } else if (value is List) {
      for (final child in value) { yield* _nodes(child,depth+1); }
    }
  }

  // Only rows in the public result column belong to this feed. A secondary
  // recommendation, hidden tab or menu can carry its own unrelated cards.
  static const _leafRows={'videoRenderer','gridVideoRenderer','compactVideoRenderer',
      'playlistVideoRenderer','lockupViewModel'};
  static const _aside={'secondaryResults','secondaryContents','guideRenderer',
      'commentsEntryPointHeaderRenderer','adSlotRenderer','promotedVideoRenderer',
      'menu','navigationEndpoint','continuationItemRenderer'};

  Iterable<Json> _listingNodes(Object? value,[int depth=0]) sync* {
    if (depth>36) return;
    if (value is List) {
      for (final child in value) { yield* _listingNodes(child,depth+1); }
    } else if (value is Json) {
      yield value;
      for (final entry in value.entries) {
        if (_leafRows.contains(entry.key) || _aside.contains(entry.key) ||
            entry.key=='tabRenderer' && _map(entry.value)['selected']==false) continue;
        if (entry.value is List || entry.value is Json) yield* _listingNodes(entry.value,depth+1);
      }
    }
  }

  // Only a live counter represents concurrent viewers. videoDetails.viewCount
  // and counts on suggested videos describe different metrics.
  int? _watchingNow(Object? data,{required bool explicit}) {
    final text=_text(data).trim().replaceAll('\u202f',',').replaceAll('\u00a0',',');
    if (text.length>96) return null;
    final match=RegExp(
      r'^([\d,.]+(?:\s*[kKmM万萬亿億])?)(?:\s*(watching(?: now)?|人正在观看|人在看|人正在觀看|位觀眾正在收看|人が視聴中))?$',
      caseSensitive:false,
    ).firstMatch(text);
    if (match==null || !explicit && match[2]==null) return null;
    return Room.count(match[1]);
  }

  Uri? _channelAvatar(Object? thumbnail) {
    Uri? best;
    var width=-1;
    for (final image in _rows(_map(thumbnail)['thumbnails']).take(32)) {
      final uri=_webUrl(image['url']);
      if (uri==null || uri.scheme!='https' || uri.port!=443 ||
          !(_atHost(uri.host,'ytimg.com') || _atHost(uri.host,'ggpht.com') ||
            _atHost(uri.host,'googleusercontent.com'))) continue;
      final pixels=_number(image['width']);
      if (pixels>=width) {
        best=uri;
        width=pixels;
      }
    }
    return best;
  }

  // Read the primary watch column once. The programme poster and channel
  // portrait have separate lifetimes, especially for simultaneous shows.
  ({int? viewers,Uri? avatar}) _watchMetadata(Object page,String owner) {
    int? viewers;
    Uri? avatar;
    try {
      final obj=page is String
          ?_YouTubeRoomLookup._readObject(_YouTubeRoomLookup._initialPage,page):_map(page);
      final watch=_map(obj['contents']);
      final layout=_map(watch['twoColumnWatchNextResults']??watch['singleColumnWatchNextResults']);
      final primary=_map(layout['results']);
      for (final node in _nodes(primary).take(2400)) {
        if (viewers==null && node['videoPrimaryInfoRenderer'] is Json) {
          final info=_map(node['videoPrimaryInfoRenderer']);
          final count=_map(_map(info['viewCount'])['videoViewCountRenderer']);
          if (count['isLive']==true) viewers=_watchingNow(count['viewCount'],explicit:true);
        }
        if (avatar==null && node['videoOwnerRenderer'] is Json) {
          final profile=_map(node['videoOwnerRenderer']);
          final links=[profile,..._rows(_map(profile['title'])['runs'])];
          final channels={
            for (final link in links)
              _str(_map(_map(link['navigationEndpoint'])['browseEndpoint'])['browseId']),
          }..remove('');
          if (channels.singleOrNull==owner) avatar=_channelAvatar(profile['thumbnail']);
        }
        if (viewers!=null && avatar!=null) break;
      }
    } on Exception {
      // Optional watch-page metadata must not prevent media playback.
    }
    return (viewers:viewers,avatar:avatar);
  }

  Room? _liveLockup(Json item,String area,String title) {
    final video=_str(item['contentId']);
    if(!YouTubeLive._video.hasMatch(video) ||
        item['contentType']!='LOCKUP_CONTENT_TYPE_VIDEO' || item['isUpcoming']==true ||
        item['upcomingEventData']!=null) return null;
    final image=_map(_map(item['contentImage'])['thumbnailViewModel']);
    final meta=_map(_map(item['metadata'])['lockupMetadataViewModel']);
    final heading=_text(meta['title']).trim();
    if(heading.isEmpty || image.isEmpty) return null;
    // Never infer a broadcast from a word such as "live" in the title,
    // a channel's profile badge or the total views of a completed video.
    var live=false;
    for(final node in _nodes(image['overlays']).take(128)) {
      final style=node['badgeStyle']??node['style'];
      if(style=='THUMBNAIL_OVERLAY_BADGE_STYLE_UPCOMING' ||
          style=='BADGE_STYLE_TYPE_UPCOMING' || node['upcomingEventData']!=null) return null;
      if(style=='THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE' || style=='BADGE_STYLE_TYPE_LIVE_NOW' ||
          node['iconType']=='LIVE' || node['imageName']=='LIVE') live=true;
    }
    String author='';
    final owners=<String>{};
    final metadata=_map(meta['metadata']);
    final bylines=_rows(_map(metadata['contentMetadataViewModel'])['metadataRows']);
    final firstPart=_rows(bylines.firstOrNull?['metadataParts']).firstOrNull;
    int? viewers;
    for(final node in _nodes(metadata).take(180)) {
      final caption=node['text'];
      if(caption is! Json) continue;
      final value=_text(caption).trim();
      if(value.isEmpty) continue;
      viewers??=_watchingNow(caption,explicit:false);
      for (final run in _rows(caption['commandRuns'])) {
        for(final link in _nodes(run).take(24)) {
          final channel=_str(_map(link['browseEndpoint'])['browseId']);
          if(!YouTubeAddress.channel.hasMatch(channel)) continue;
          owners.add(channel);
          if (author.isNotEmpty) continue;
          final start=run['startIndex'],length=run['length'];
          final content=caption['content'];
          author=content is String && start is int && length is int &&
              start>=0 && length>0 && start+length<=content.length
              ?content.substring(start,start+length).trim():value;
        }
      }
    }
    // Some lockups link the creator through the avatar alone. Never guess
    // the owner from the video id, the thumbnail, or an arbitrary sidebar.
    for (final node in _nodes(meta['image']).take(72)) {
      final channel=_str(_map(node['browseEndpoint'])['browseId']);
      if (YouTubeAddress.channel.hasMatch(channel)) owners.add(channel);
    }
    final account=owners.singleOrNull;
    if (author.isEmpty && _watchingNow(firstPart?['text'],explicit:false)==null) {
      author=_text(firstPart?['text']).trim();
    }
    final avatar=_nodes(meta['image']).map((node)=>_channelAvatar({'thumbnails':node['sources']})).nonNulls.firstOrNull;
    if (account==null || author.isEmpty || !live && viewers==null) return null;
    return Room(RoomId(id,account),name:author,link:YouTubeAddress.page(video),
        listingNotice:_membersOnly(image['overlays']) || _membersOnly(meta['badges'])
            ?ListingNotice.restricted:null,
        title:heading,avatar:avatar,cover:_poster(_map(image['image'])['sources']),online:viewers,
        status:Broadcast.live,areaId:area,group:title,userId:account,broadcastId:video);
  }

  // A response can contain many horizontal shelf continuations. Only a
  // continuation belonging to the current vertical feed can turn its page.
  String? _feedContinuation(Object? root) {
    final found=<String>{};
    void visit(Object? value,int depth) {
      if(depth>36 || found.length>1) return;
      if(value is List) {
        for(final child in value) { visit(child,depth+1); }
        return;
      }
      if(value is! Json) return;
      final item=value['continuationItemRenderer'];
      if(item is Json) {
        final endpoint=_map(item['continuationEndpoint']);
        final code=_str(_map(endpoint['continuationCommand'])['token']);
        if(code.isNotEmpty && code.length<=16384) found.add(code);
        return;
      }
      for(final entry in value.entries) {
        if(_aside.contains(entry.key) || _leafRows.contains(entry.key) ||
            const {'richShelfRenderer','shelfRenderer','chipCloudChipRenderer',
                'chipViewModel'}.contains(entry.key)) continue;
        if(entry.key=='tabRenderer' && _map(entry.value)['selected']==false) continue;
        if(entry.value is Map || entry.value is List) visit(entry.value,depth+1);
      }
    }
    visit(root,0);
    return found.length==1?found.single:null;
  }

  bool _membersOnly(Object? source)=>_nodes(source).take(128).any((node)=>
      node['style']=='BADGE_STYLE_TYPE_MEMBERS_ONLY' ||
      node['badgeStyle']=='BADGE_STYLE_TYPE_MEMBERS_ONLY');

  static Json _videoRow(Json obj)=>_map(obj['videoRenderer']??obj['gridVideoRenderer']??
      obj['compactVideoRenderer']??obj['playlistVideoRenderer']);

  // Use the same evidence on search, browse and a channel's /live page.
  // Only the last of these can verify an unnamed row against a known owner
  // by opening the public watch page before it is shown.
  ({Set<String> owners,String? name,Json avatar,int? viewers})? _liveRow(Json item) {
    if (item.isEmpty || item['isUpcoming']==true || item['upcomingEventData']!=null) return null;
    final flags=[
      for (final entry in _rows(item['badges'])) _map(entry['metadataBadgeRenderer'])['style'],
      for (final entry in _rows(item['thumbnailOverlays']))
        _map(entry['thumbnailOverlayTimeStatusRenderer'])['style'],
    ];
    if (flags.contains('UPCOMING') || flags.contains('BADGE_STYLE_TYPE_UPCOMING')) return null;
    final viewers=_watchingNow(item['viewCountText'],explicit:false)??
        _watchingNow(item['shortViewCountText'],explicit:false);
    if (viewers==null && item['isLive']!=true && item['isLiveNow']!=true &&
        !flags.contains('LIVE') && !flags.contains('BADGE_STYLE_TYPE_LIVE_NOW')) return null;
    final avatar=_map(_map(item['channelThumbnailSupportedRenderers'])['channelThumbnailWithLinkRenderer']);
    final bylines=[item['ownerText'],item['longBylineText'],item['shortBylineText']];
    final owners=<String>{
      for (final row in [for (final line in bylines) ..._rows(_map(line)['runs']),avatar])
        _str(_map(_map(row['navigationEndpoint'])['browseEndpoint'])['browseId']),
    }..removeWhere((v)=>!YouTubeAddress.channel.hasMatch(v));
    final name=bylines.map(_text).map((s)=>s.trim()).where((s)=>s.isNotEmpty).firstOrNull;
    return (owners:owners,name:name,avatar:avatar,viewers:viewers);
  }

  List<Room> _cards(Object? page,{String area='',String title='',bool requireIdentity=false}) {
    final result=<String,Room>{};
    var invalidLive=false;
    for (final obj in _listingNodes(page)) {
      final modern=obj['lockupViewModel'];
      if (modern is Json) {
        final card=_liveLockup(modern,area,title);
        if (card!=null) result.putIfAbsent(card.broadcastId,()=>card);
        if (result.length>=150) break;
        continue;
      }
      final item=_videoRow(obj);
      final row=_liveRow(item);
      if (row==null) continue;
      final owner=row.owners.singleOrNull,name=row.name,avatar=row.avatar,viewers=row.viewers;
      final heading=_text(item['title']).trim();
      final video=_str(item['videoId']);
      if (owner==null || name==null || heading.isEmpty || !YouTubeAddress.video.hasMatch(video)) {
        invalidLive=true;
        continue;
      }
      // Resolve repeated cards by video, preserving the site's first row.
      result.putIfAbsent(video,()=>Room(RoomId(id,owner),name:name,online:viewers,
          title:heading,cover:_thumb(item['thumbnail']),
          avatar:_channelAvatar(avatar['thumbnail'])??_channelAvatar(item['channelThumbnail']),
          listingNotice:_membersOnly(item['badges'])?ListingNotice.restricted:null,
          link:YouTubeAddress.page(video),status:Broadcast.live,
          areaId:area,group:title,userId:owner,broadcastId:video));
      if (result.length>=150) break;
    }
    if (requireIdentity && invalidLive && result.isEmpty) {
      throw const Failure(Problem.malformed,'YouTube 暂未返回这个分区或下一页');
    }
    return result.values.toList();
  }

  void _collectShelves(Json page,_YouTubeDirectory view) {
    final visible=view.shelves,homes=view.destinations;
    final version=view.version;
    final visitor=_visitor(page)??view.visitor;
    final filters=<Json>[];
    bool valid(String browse,String params)=>RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(browse) &&
        RegExp(r'^[a-zA-Z0-9_+/=-]{0,1024}$').hasMatch(params);
    for(final node in _listingNodes(page)) {
      if(visible.length>=128) break;
      final tab=_map(node['tabRenderer']);
      if(tab['selected']==true) {
        final endpoint=_map(_map(tab['endpoint'])['browseEndpoint']);
        final home=_str(endpoint['browseId']);
        if(home.isNotEmpty && valid(home,'')) homes.add(home);
      } else if (tab.isNotEmpty && tab['content']==null && filters.length<128) {
        // Unselected tabs often have only a title and a public endpoint.
        // Check the destination after visiting all the live shelves below.
        filters.add(node);
      }
      final bar=_map(node['feedFilterChipBarRenderer']??node['feedFilterChipBarViewModel']);
      if(bar.isNotEmpty && filters.length<128) {
        filters.addAll(_rows(bar['contents']??bar['chips']).take(128-filters.length));
      }
      final chips=_map(node['chipCloudRenderer']);
      if(chips.isNotEmpty && filters.length<128) {
        filters.addAll(_rows(chips['chips']).take(128-filters.length));
      }
      final section=_map(node['itemSectionRenderer']);
      final shelf=_map(node['richShelfRenderer']??node['shelfRenderer']??
          (section['header'] is Json?section:null));
      if(shelf.isEmpty) continue;
      final container=_map(shelf['header']);
      final header=_map(container['richShelfHeaderRenderer']??container['shelfHeaderRenderer']??
          container['itemSectionHeaderRenderer']??container);
      final label=shelf['title']??header['title'];
      final name=_text(label).trim();
      if(name.isEmpty || name.length>120) continue;
      final more=_map(shelf['showMoreButton']??header['showMoreButton']);
      final heading=_rows(_map(label)['runs']).firstOrNull;
      final endpoints=[
        _map(shelf['endpoint']),_map(header['endpoint']),_map(header['navigationEndpoint']),
        _map(_map(more['buttonRenderer'])['navigationEndpoint']),
        _map(heading?['navigationEndpoint']),
        for(final child in _nodes(more['buttonViewModel']).take(24))
          if (child['browseEndpoint'] is Json) child,
        for(final child in _nodes(_map(label)['commandRuns']).take(24))
          if (child['browseEndpoint'] is Json) child,
      ];
      String browse='',params='';
      for(final endpoint in endpoints) {
        final api=_map(endpoint['browseEndpoint']);
        final root=_str(api['browseId']),args=_str(api['params']);
        // A plain destination can point back to the same home for many
        // shelves. Keep its preview separate unless a scoped command exists.
        if(valid(root,args) && args.isNotEmpty) { browse=root;params=args;break; }
      }
      final key=browse.isEmpty?DirectoryArea.youtubeKey('preview',name):DirectoryArea.youtubeKey(browse,params);
      final cards=_cards(shelf,area:browse.isEmpty?key:browse+'/'+params,title:name);
      if(cards.isEmpty) continue;
      if(browse.isNotEmpty) homes.add(browse);
      final prior=visible[key];
      final combined=<String,Room>{
        if(prior!=null) for(final card in prior.preview) card.broadcastId:card,
      };
      for (final card in cards) {combined.putIfAbsent(card.broadcastId,()=>card);}
      final next=_feedContinuation(shelf);
      visible[key]=_YouTubeShelf(prior?.name??name,combined.values.take(150).toList(),browse,params,
          next??prior?.continuation,next==null?prior?.visitor??visitor:visitor);
    }
    // The Live destination may expose filters in place of shelves. Only
    // accept a scoped public command for the Live destination or for a
    // destination this page established through its own shelves.
    if(version.isNotEmpty && http is JsonPoster) {
      for(final entry in filters) {
        if(visible.length>=128) break;
        final chip=_map(entry['chipCloudChipRenderer']??entry['chipViewModel']??entry['tabRenderer']);
        if(chip.isEmpty || chip['isSelected']==true || chip['selected']==true) continue;
        final text=chip['text']??chip['title'];
        final name=text is String?text.trim():_text(text).trim();
        if(name.isEmpty || name.length>120) continue;
        final action=chip['navigationEndpoint']??chip['tapCommand']??chip['onTap']??chip['endpoint']??
            _map(_map(chip['rendererContext'])['commandContext'])['onTap'];
        final targets=_nodes(action).take(24).where((v)=>v['browseEndpoint'] is Json);
        final api=_map(targets.singleOrNull?['browseEndpoint']);
        final browse=_str(api['browseId']),params=_str(api['params']);
        if(!homes.contains(browse) || params.isEmpty || !valid(browse,params)) continue;
        final key=DirectoryArea.youtubeKey(browse,params);
        visible.putIfAbsent(key,()=>_YouTubeShelf(name,const [],browse,params,null,visitor));
      }
    }
  }

  Future<(Json,String)> _first(String keyword) async {
    final uri = keyword.isEmpty ? Uri.https(home,'/live') :
        Uri.https(home,'/results',{'search_query':keyword,'sp':'EgJAAQ=='});
    final text = await http.read(uri,headers:headers,maxBytes:8388608);
    final page=_YouTubeRoomLookup._readObject(_YouTubeRoomLookup._initialPage,text);
    if (page.isEmpty) throw const Failure(Problem.unavailable,'YouTube 未返回公开直播目录，请稍后重试');
    final version = RegExp(r'"(?:INNERTUBE_CLIENT_VERSION|INNERTUBE_CONTEXT_CLIENT_VERSION)"\s*:\s*"([0-9.]{4,48})"')
        .firstMatch(text)?[1] ?? '';
    return (page,version);
  }

  Future<Json> _more(String action,String version,Json body,{String? visitor}) async {
    final client = http;
    if (client is! JsonPoster || version.isEmpty) {
      throw const Failure(Problem.unavailable,'YouTube 暂未提供更多页面');
    }
    final text = await (client as JsonPoster).postJson(
        Uri.https(home,'/youtubei/v1/'+action,{'prettyPrint':'false'}),{
      'context':{'client':{'clientName':'WEB','clientVersion':version,
        if (visitor!=null && body.containsKey('continuation')) 'visitorData':visitor}},...body,
    },headers:{...headers,'Referer':'https://www.youtube.com/live',
      'Origin':'https://www.youtube.com','X-YouTube-Client-Name':'1','X-YouTube-Client-Version':version});
    final response = _map(_looseJson(text));
    if (response['error'] != null || response.isEmpty) {
      throw const Failure(Problem.unavailable,'YouTube 暂未返回这个分区或下一页');
    }
    return response;
  }

  // A structurally empty final page is valid. A context-only response must
  // leave its cursor retryable instead of silently completing the catalogue.
  void _requireFeed(Json root) {
    final known=root['contents'] is List || _map(root['contents']).isNotEmpty ||
        _map(root['continuationContents']).isNotEmpty ||
        _nodes(root).any((node)=>node['appendContinuationItemsAction'] is Json ||
            node['reloadContinuationItemsCommand'] is Json || node['richGridRenderer'] is Json ||
            node['sectionListRenderer'] is Json || node['richShelfRenderer'] is Json ||
            node['shelfRenderer'] is Json || node['itemSectionRenderer'] is Json);
    if (!known || root['error']!=null) {
      throw const Failure(Problem.malformed,'YouTube 暂未返回这个分区或下一页');
    }
  }

  String? _visitor(Json page) {
    final value=_map(page['responseContext'])['visitorData'];
    return value is String && value.isNotEmpty && value.length<=4096 &&
        !value.contains(RegExp(r'[\s\x00-\x1f\x7f]'))?value:null;
  }

  void _appendShelves(_YouTubeDirectory view,Json root,{String? used}) {
    if(view.profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    _requireFeed(root);
    _collectShelves(root,view);
    if (used!=null) view.read.add(used);
    view.visitor=_visitor(root)??view.visitor;
    final next=_feedContinuation(root);
    view.next=view.version.isNotEmpty && http is JsonPoster && view.shelves.length<128 &&
        next!=null && !view.read.contains(next) && view.read.length<24?next:null;
  }

  Future<_YouTubeDirectory> _ensureShelves({bool refresh=false}) async {
    final current=_directory;
    if (!refresh && current!=null && current.profile==_profileVersion) {
      final age=DateTime.now().difference(current.created);
      if (!age.isNegative && age<const Duration(minutes:10)) return current;
    }
    final profile=_profileVersion;
    final pending=_loading;
    final request=pending!=null && pending.profile==profile?pending.request:_refreshShelves();
    _loading=(profile:profile,request:request);
    try {
      final view=await request;
      if (view.profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      return view;
    } finally {
      if (identical(request,_loading?.request)) _loading=null;
    }
  }

  Future<_YouTubeDirectory> _refreshShelves() async {
    final generation=++_catalogGeneration,account=_profileVersion;
    final (root,version)=await _first('');
    final view=_YouTubeDirectory(version,account);
    _appendShelves(view,root);
    if (generation==_catalogGeneration) _directory=view;
    return view;
  }

  Future<void> _nextShelves(_YouTubeDirectory view,String cursor) async {
    if (view.profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    if (view.next!=cursor) return;
    Future<void> append() async {
      final page=await _more('browse',view.version,{'continuation':cursor},visitor:view.visitor);
      if (view.next==cursor) _appendShelves(view,page,used:cursor);
    }
    final pending=view.loading;
    final request=pending!=null && pending.cursor==cursor?pending.request:append();
    view.loading=(cursor:cursor,request:request);
    try {
      await request;
    } finally {
      if (identical(request,view.loading?.request)) view.loading=null;
    }
  }

  AreaIndex _areaIndex(_YouTubeDirectory view,{String word=''}) {
    final needle=word.trim().toLowerCase();
    final selected=view.shelves.entries.where((e)=>needle.isEmpty ||
        e.value.name.toLowerCase().contains(needle)).toList();
    return (categories:AreaLabels({
      for (final item in selected) item.key:'YouTube Live · '+item.value.name,
    },const {},references:{
      for (final item in selected)
        if (item.value.browse.isNotEmpty && item.value.params.isNotEmpty)
          item.key:item.value.browse+'/'+item.value.params,
    }),groups:const <String,Set<String>>{});
  }

  Future<AreaCatalog> _areaCatalog() async {
    final view=await _ensureShelves(refresh:true);
    if (view.shelves.isEmpty && view.next==null) {
      throw const Failure(Problem.unavailable,'YouTube 目前未列出带直播的分区');
    }
    // Reuse downloaded pages for local filtering. Only a next-page action
    // can request more, even if a keyword did not match the first page.
    AreaPage page(String word) {
      if (view.profile!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      final cursor=view.next;
      return AreaPage(_areaIndex(view,word:word),discovered:word.isEmpty?null:page(''),
          next:cursor==null?null:() async {
        await _nextShelves(view,cursor);
        return page(word);
      });
    }
    return AreaCatalog(first:page(''),tags:const {},byTag:(_) async=>page(''),
        find:(word) async=>page(word));
  }

  Future<_YouTubeShelf?> _savedShelf(_YouTubeDirectory view,DirectoryArea address) async {
    final key=address.code;
    final reference=address.youtubeReference;
    if (reference.isNotEmpty && !view.shelves.containsKey(key) &&
        view.version.isNotEmpty && http is JsonPoster) {
      // Fresh public browse, never restore a previous visitor or continuation.
      // The validated area can remain available after it rotates off /live.
      final slash=reference.indexOf('/');
      return _YouTubeShelf('',const [],reference.substring(0,slash),
          reference.substring(slash+1),null,null);
    }
    // A preview bookmark predates a later, fully browsable version of
    // the same shelf. Recover only an unambiguous public title hash.
    _YouTubeShelf? match() {
      final exact=view.shelves[key];
      if (exact!=null || reference.isNotEmpty) return exact;
      return view.shelves.values.where((s)=>s.browse.isNotEmpty &&
          DirectoryArea.youtubeKey('preview',s.name)==key).singleOrNull;
    }
    // A bookmark opened on a fresh launch can point at a later page.
    // Do not discard it or substitute the first live shelf on a miss.
    final wait=Stopwatch()..start();
    var found=match();
    while (found==null && view.next!=null) {
      final left=const Duration(seconds:8)-wait.elapsed;
      if (left<=Duration.zero) throw const Failure(Problem.transport,'YouTube 暂未返回这个分区或下一页');
      await _nextShelves(view,view.next!).timeout(left);
      found=match();
    }
    return found;
  }

  // Hold the exact shelf, client version and continuation chain for this
  // reader. Another player opening /live cannot change a pending next page.
  RoomQuery _youtubeFeed({String keyword='',String area='',Room? direct,bool ambiguous=false}) {
    // Bare lower-case words like "programming" are search terms. An
    // explicit watch URL still selects that exact eleven-character ID.
    final keywordOnly=ambiguous && RegExp(r'^[a-z]{11}$').hasMatch(keyword) ||
        direct?.id.value==keyword && keyword.startsWith('@') && (keyword.length<4 || keyword.length>31);
    _YouTubeShelf? active;
    var version='';
    String? visitor;
    final account=_profileVersion;
    final visible=_YouTubeCards();
    var category=area.isEmpty?'':DirectoryArea(id,area).route;
    return _roomCursor<String>(this,(page,cursor) async {
      if (account!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      if (page==1 && direct!=null && !keywordOnly) {
        try {
          final result=await resolveSharedRoom(direct);
          if (result.status!=Broadcast.unknown || !ambiguous) return (rooms:[result],next:null);
        } on Failure catch (error) {
          final missing=error.httpStatus==404 || error.httpStatus==410;
          if (missing && !ambiguous) return (rooms:const <Room>[],next:null);
          if (!missing && (!ambiguous || error.kind!=Problem.unavailable && error.kind!=Problem.offline)) rethrow;
        }
      }
      final Json data;
      if (cursor!=null) {
        data=await _more(keyword.isEmpty?'browse':'search',version,{'continuation':cursor},visitor:visitor);
      } else if (area.isNotEmpty) {
        final address=DirectoryArea(id,area);
        if (!address.valid) throw const Failure(Problem.malformed,'该直播分区当前未展示，请刷新分区目录');
        final view=await _ensureShelves();
        final shelf=await _savedShelf(view,address);
        if (account!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
        if (shelf==null) throw const Failure(Problem.unavailable,'该直播分区当前未展示，请刷新分区目录');
        active=shelf;
        if (shelf.browse.isNotEmpty && shelf.params.isNotEmpty) category=shelf.browse+'/'+shelf.params;
        version=view.version;
        visitor=shelf.visitor;
        if(version.isEmpty || http is! JsonPoster || shelf.browse.isEmpty) {
          final next=version.isNotEmpty && http is JsonPoster?shelf.continuation:null;
          return (rooms:visible.take(shelf.preview),next:next);
        }
        try {
          data=await _more('browse',version,{'browseId':shelf.browse,
              if (shelf.params.isNotEmpty) 'params':shelf.params});
          // A new browse command owns a new continuation context.
          visitor=null;
        } on Failure catch (error) {
          if (account!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
          if (shelf.preview.isEmpty || error.kind!=Problem.unavailable && error.kind!=Problem.transport) rethrow;
          return (rooms:visible.take(shelf.preview),next:shelf.continuation);
        }
      } else {
        final home=keyword.isEmpty;
        final generation=home?++_catalogGeneration:0;
        final (root,api)=await _first(keyword);
        data=root;
        version=api;
        if (home && generation==_catalogGeneration) {
          final view=_YouTubeDirectory(version,account);
          _appendShelves(view,data);
          _directory=view;
        }
      }
      if (account!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      _requireFeed(data);
      visitor=_visitor(data)??visitor;
      final cards=_cards(data,area:category,title:active?.name??'',requireIdentity:true);
      // Search can end with a feed of ordinary videos and previews but
      // still include a continuation. A directory can contain empty shelves.
      if (keyword.isNotEmpty && cards.isEmpty) return (rooms:const <Room>[],next:null);
      final next=http is JsonPoster && version.isNotEmpty?_feedContinuation(data):null;
      return (rooms:visible.take(cards),next:next);
    },limit:80);
  }
}
