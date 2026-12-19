part of 'astra_providers.dart';

/// Only the visible Gaming shelves contribute to the catalogue. A short
/// duration is not a Shorts marker. The renderer and navigation identify it.
final class _GamingSection {
  _GamingSection(this.label,this.shorts);
  final String label;
  final bool shorts;
  final cards=<String,VideoListing>{};
  bool trending=false;
}

extension _GamingDirectory on ReplayArchive {
  Future<_VideoSections> _youtubeVideos() async {
    final response=await http.read(publicVideoPage('youtube','')!,
        headers:_videoHeaders('youtube'),maxBytes:8388608);
    final data=_YouTubeRoomLookup._readObject(_YouTubeRoomLookup._initialPage,response);
    final root=data['contents'];
    if (root is! Json) throw const Failure(Problem.unavailable,'YouTube 暂未展示公开游戏视频');
    final site=YouTubeLive(http);
    final shelves=<String,_GamingSection>{};
    final shortLabel=RegExp(r'^shorts(?:\s*[·:|／/-]\s*|$)',caseSensitive:false);

    void collect(VideoListing card,bool reel,String title,bool priority) {
      title=title.trim();
      if (title.runes.length>160) return;
      if (reel) {
        title=title.replaceFirst(shortLabel,'').trim();
        if (title.toLowerCase()=='shorts') title='';
      }
      if (title.isEmpty) title=reel?'Shorts':'游戏视频';
      final key=_identity((reel?'shorts:':'videos:')+title).substring(0,24);
      if (shelves.length>=40 && !shelves.containsKey(key)) return;
      final bucket=shelves.putIfAbsent(key,()=>_GamingSection(
          reel && title!='Shorts'?'Shorts · '+title:title,reel));
      if (bucket.cards.length<200) bucket.cards.putIfAbsent(card.id,()=>card);
      if (priority && !reel) bucket.trending=true;
    }

    void walk(Object? source,String shelf,bool priority,int depth) {
      if (depth>36) return;
      if (source is List) {
        for (final child in source) { walk(child,shelf,priority,depth+1); }
        return;
      }
      if (source is! Json) return;
      for (final entry in source.entries) {
        final type=entry.key,value=entry.value;
        if (value is! Json && value is! List || _YouTubeCatalog._aside.contains(type)) continue;
        if (type=='tabRenderer' && _map(value)['selected']==false) continue;
        if (const {'horizontalCardListRenderer','shelfRenderer','richShelfRenderer','reelShelfRenderer'}.contains(type)) {
          final block=_map(value);
          final header=_map(_map(block['header'])['richListHeaderRenderer']);
          final endpoint=_map(_map(header['endpoint'])['commandMetadata']);
          final trending=_map(endpoint['webCommandMetadata'])['url']=='/gaming/trending';
          final name=_cleanTitle(site._text(header['title']??block['title'])).trim();
          walk(block['cards']??block['content']??block['contents']??block['items'],
              name.isEmpty?shelf:name,priority||trending,depth+1);
          continue;
        }
        final reel=type=='shortsLockupViewModel' || type=='reelItemRenderer';
        if (reel || type=='videoCardRenderer' || _YouTubeCatalog._leafRows.contains(type)) {
          final row=_gamingCard(site,_map(value),reel:reel,modern:type=='lockupViewModel');
          if (row!=null) collect(row,reel,shelf,priority);
          continue;
        }
        walk(value,shelf,priority,depth+1);
      }
    }
    walk(root,'',false,0);
    if (shelves.isEmpty) throw const Failure(Problem.unavailable,'YouTube 暂未展示可识别的普通视频');
    // Keep the site's order within each class. A refresh can promote a
    // different shelf without changing a previously selected shelf's key.
    return {
      for (final rank in [0,1,2])
        for (final entry in shelves.entries)
          if ((entry.value.trending?0:entry.value.shorts?2:1)==rank)
            entry.key:(label:entry.value.label,items:entry.value.cards.values.toList(growable:false))
    };
  }

  VideoListing? _gamingCard(YouTubeLive site,Json row,{required bool reel,required bool modern}) {
    if (row.isEmpty || row['isLive']==true || row['isUpcoming']==true ||
        row['upcomingEventData']!=null) return null;
    if (modern && row['contentType']!='LOCKUP_CONTENT_TYPE_VIDEO') return null;
    final navigation=_map(row['navigationEndpoint']);
    final tap=modern?_map(_map(_map(row['rendererContext'])['commandContext'])['onTap']):_map(row['onTap']);
    final command=_map(tap['innertubeCommand']??tap['innertubeCommandRenderer']);
    final route=reel?'reelWatchEndpoint':'watchEndpoint';
    final targets=<String>{
      for (final src in [navigation,command,tap])
        if (_map(src[route])['videoId']!=null) _str(_map(src[route])['videoId']),
    };
    final declared=_str(modern?row['contentId']:row['videoId']);
    final id=declared.isEmpty && reel?targets.singleOrNull:declared;
    if (id==null || !YouTubeLive._video.hasMatch(id) ||
        targets.isEmpty && !modern || targets.any((v)=>v!=id)) return null;
    final image=modern?_map(_map(row['contentImage'])['thumbnailViewModel']):
        _map(row['thumbnailViewModel']??row['thumbnail']);
    final metadata=_map(_map(row['metadata'])['lockupMetadataViewModel']);
    final title=_cleanTitle(reel?_firstLabel([site._text(_map(row['overlayMetadata'])['primaryText']),
        site._text(row['headline']),site._text(row['title'])]):
        site._text(modern?metadata['title']:row['title'])).trim();
    if (title.isEmpty) return null;
    var length=reel?Duration.zero:_duration(site._text(row['lengthText']));
    for (final badge in site._nodes([row['badges'],row['thumbnailOverlays'],image['overlays']]).take(180)) {
      final style=badge['badgeStyle']??badge['style'];
      if (const {'LIVE','UPCOMING','BADGE_STYLE_TYPE_LIVE_NOW','BADGE_STYLE_TYPE_UPCOMING',
          'THUMBNAIL_OVERLAY_BADGE_STYLE_UPCOMING','THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE'}.contains(style) ||
          badge['iconType']=='LIVE' || badge['imageName']=='LIVE') return null;
      if (!reel && length==Duration.zero) {
        length=_duration(site._text(badge['text']??badge['badgeText']));
      }
    }

    String author='';
    for (final field in ['bylineText','shortBylineText','ownerText','longBylineText']) {
      author=_cleanTitle(site._text(row[field])).trim();
      if (author.isNotEmpty) break;
    }
    if (modern) {
      final details=_map(_map(metadata['metadata'])['contentMetadataViewModel']);
      for (final line in _rows(details['metadataRows']).take(8)) {
        for (final part in _rows(line['metadataParts']).take(10)) {
          final text=_map(part['text']);
          if (site._watchingNow(text,explicit:false)!=null) return null;
          if (author.isEmpty && site._nodes(text['commandRuns']).take(32).any((dest)=>
              YouTubeAddress.channel.hasMatch(_str(_map(dest['browseEndpoint'])['browseId'])))) {
            author=_cleanTitle(site._text(text)).trim();
          }
        }
      }
    } else if (site._watchingNow(row['viewCountText'],explicit:false)!=null ||
        site._watchingNow(row['shortViewCountText'],explicit:false)!=null) {
      return null;
    }

    Uri? cover;
    var width=-1;
    for (final item in site._nodes(image).take(80)) {
      final uri=_webUrl(item['url']);
      if (uri==null || uri.scheme!='https' || uri.port!=443 ||
          !_atHost(uri.host,'ytimg.com') && !_atHost(uri.host,'ggpht.com')) continue;
      final w=_number(item['width']);
      if (w>=width) { cover=uri; width=w; }
    }
    return VideoListing('youtube',id,title:title,author:author,cover:cover,length:length);
  }

  Future<StreamInfo> _watchYouTubeVideo(Room room,String id,String? requested) async {
    final page=publicVideoPage('youtube',id)!;
    final body=await http.read(page,headers:_videoHeaders('youtube'),maxBytes:8388608);
    final player=_YouTubeRoomLookup._readObject(_YouTubeRoomLookup._initialPlayer,body);
    final details=_map(player['videoDetails']);
    final status=_map(player['playabilityStatus'])['status'];
    if (status!='OK' || details['videoId']!=id ||
        details['isLive']==true || details['isUpcoming']==true) {
      throw const Failure(Problem.unavailable,'当前视频需在 YouTube 网页查看');
    }
    final tracks=_map(player['streamingData']);
    final headers={..._videoHeaders('youtube'),'Referer':page.toString()};
    final choices=<String,List<Line>>{};
    final ranks=<String,int>{};
    final rows=_rows(tracks['formats']);
    if (rows.length<=100) {
      for (final row in rows) {
        if (row['cipher']!=null || row['signatureCipher']!=null) continue;
        final mime=_str(row['mimeType']).toLowerCase();
        // Only ordinary, public, muxed files. A video-only track with an
        // audio bitrate hint must never replace a complete rendition.
        if (mime.split(';').first.trim()!='video/mp4' ||
            !RegExp(r'\bmp4a\b').hasMatch(mime)) continue;
        final url=_webUrl(row['url']);
        final tag=_number(row['itag']),height=_number(row['height']),width=_number(row['width']);
        if (tag<=0 || tag>100000 || height<=0 || height>8640 || url==null ||
            url.scheme!='https' || url.port!=443 || url.hasFragment || url.toString().length>16384 ||
            !url.host.endsWith('.googlevideo.com') || url.path!='/videoplayback') continue;
        final key=tag.toString();
        final label=_str(row['qualityLabel']).trim();
        final codec=_hlsCodec(mime.split('codecs=').last.replaceAll('"',''));
        final bitrate=_number(row['bitrate']);
        final line=Line(url,headers:headers,qualityId:key,routeId:'http:'+key,
            label:'mp4',formatId:'mp4',codec:codec,
            quality:label.isEmpty || label.length>60?height.toString()+'p':label,
            declaredSize:width>0 && width<=16384?(width:width,height:height):null,
            declaredBitrate:bitrate>0 && bitrate<=1000000000?bitrate:null,
            validity:_MediaDeadlines.of('youtube',url));
        if (choices.containsKey(key)) continue;
        choices[key]=[line];
        ranks[key]=height*1000+_number(row['fps']).clamp(0,480).toInt();
      }
    }
    final manifest=_RegionalSite.https(tracks['hlsManifestUrl'],_YouTubePlayback._mediaHost);
    if (manifest!=null && manifest.port==443 && !manifest.hasFragment &&
        (manifest.path.startsWith('/api/manifest/hls') || manifest.path.endsWith('.m3u8'))) {
      const auto='hls:auto';
      choices[auto]=[Line(manifest,headers:headers,label:'hls',quality:'HLS 自动',
          qualityId:auto,routeId:auto,formatId:'hls',validity:_MediaDeadlines.of('youtube',manifest))];
      ranks[auto]=0;
    }
    final keys=choices.keys.toList()..sort((a,b)=>ranks[b]!.compareTo(ranks[a]!));
    if (requested!=null && !choices.containsKey(requested)) {
      throw const Failure(Problem.unavailable,'所选画质已失效，请重新选择');
    }
    // A reload may change the CDN or retire a format. Only inspect the
    // selected public file. On initial open allow another available format.
    final transport=http;
    var remaining=3;
    for (final key in keys) {
      if (requested!=null && key!=requested) continue;
      final line=choices[key]!.single;
      if (line.formatId=='mp4' && transport is PublicVideoProbe) {
        if (remaining<=0) continue;
        remaining--;
        if (!await (transport as PublicVideoProbe).publicMp4Header(line.uri,headers:headers)) {
          choices.remove(key);
          continue;
        }
      }
      return StreamInfo.renditions(room,{for (final k in keys) if (choices.containsKey(k)) k:choices[k]!},key,
          reuseInitialLevels:false);
    }
    throw const Failure(Problem.unavailable,'暂无可在应用内播放的公开版本');
  }
}
