part of 'astra_providers.dart';

/// Browsing and playback share the site's existing transport. Only the
/// selected service can use its own account. Do not persist response URLs.
final class _OnDemand {
  _OnDemand(this.source):_client=source.biliClient??source.http;
  final ReplayArchive source;
  final Transport _client;
  int get generation=>_client is AccountContext?(_client as AccountContext).generation:0;
  static final _id=RegExp(r'^[1-9]\d{0,19}$');

  Future<Object?> response(String path,Map<String,String> query,{bool personal=false}) async {
    final before=generation;
    if (personal && (_client is! AccountContext || !await (_client as AccountContext).hasLogin())) {
      throw const Failure(Problem.login,'请先登录哔哩哔哩账号');
    }
    final raw=await _client.read(Uri.https('api.bilibili.com',path,query),
      maxBytes:8388608,headers:source.headers('bilibili')).timeout(const Duration(seconds:12));
    if (before!=generation) throw const Failure(Problem.cancelled,'账号已切换，请刷新');
    final root=_map(jsonDecode(raw));
    final code=int.tryParse(_str(root['code']));
    if (code==0) return root['data']??root['result'];
    if (const {-101,-111,401}.contains(code)) throw const Failure(Problem.login,'请检查哔哩哔哩登录状态');
    if (const {-412,-352,429}.contains(code)) throw const Failure(Problem.throttled,'平台请求受限，请稍后再试');
    throw const Failure(Problem.unavailable,'平台未提供当前内容，请检查观看资格或稍后再试');
  }

  String label(Object? raw)=>source._cleanTitle(_str(raw).replaceAll(RegExp(r'<[^<>]{1,100}>'),''));
  String _timeLabel(Object? value) {
    final sec=source._duration(value).inSeconds;
    if (sec<1) return '';
    String pad(int n)=>n.toString().padLeft(2,'0');
    return [if (sec>=3600) (sec~/3600).toString(),pad(sec~/60%60),pad(sec%60)].join(':');
  }

  ShelfEntry? _clip(Json row,{String artist='',String mid=''}) {
    final key=_firstLabel([row['bvid'],row['bv_id'],row['bvId'],_map(row['history'])['bvid']]);
    final title=label(row['title']);
    if (!source._valid('bilibili',key) || title.isEmpty || row['is_live']==true) return null;
    final author=_map(row['owner']??row['upper']);
    final who=label(_firstLabel([author['name'],row['author'],row['author_name'],artist]));
    final owner=_firstLabel([author['mid'],row['mid'],row['author_mid'],mid]);
    final page=_number(_map(row['history'])['page']);
    final code=page>1 && page<=10000 ? key+'~p'+page.toString() : key;
    final caption=_timeLabel(row['duration']??row['duration_text']??row['length']);
    final room=Room(RoomId('replay','bilibili:'+code),title:title,
      name:who.isEmpty?'哔哩哔哩':who,userId:_id.hasMatch(owner)?owner:'',
      cover:_webUrl(row['pic']??row['cover']),group:caption,
      started:_time(row['pubdate']??row['pub_time']??row['created']),status:Broadcast.replay);
    return ShelfEntry(room,caption:caption,artistId:room.userId);
  }

  ShelfEntry? _group(MediaSection page, Object? raw, Object? title, Object? cover,{String detail=''}) {
    final key=_str(raw),name=label(title);
    if (!_id.hasMatch(key) || name.isEmpty) return null;
    return ShelfEntry(Room(RoomId('shelf',page.name+':'+key),title:name,
      name:detail.isEmpty?page.label:label(detail),cover:_webUrl(cover)),target:page,argument:key,caption:page.label);
  }

  Future<String> _member() async {
    final who=_map(await response('/x/member/web/account',const {},personal:true));
    final id=_str(who['mid']);
    if (!_id.hasMatch(id)) throw const Failure(Problem.login,'账号身份未确认，请刷新登录状态');
    return id;
  }

  Future<MediaSlice> browse(MediaSection mode,String argument,String? cursor) async {
    if (argument.length>200 || (cursor?.length??0)>160) {
      throw const Failure(Problem.malformed,'查询内容过长');
    }
    final revision=generation;
    final page=cursor==null || mode==MediaSection.dynamics || mode==MediaSection.onlineHistory
        ? 1 : int.tryParse(cursor)??0;
    if (page<1 || page>500) throw const Failure(Problem.malformed,'页码超出范围');
    const size=20;
    final pages={'ps':'20','pn':page.toString()};
    final results=<RoomId,ShelfEntry>{};
    void add(ShelfEntry? item) {
      if (item!=null && results.length<500) results.putIfAbsent(item.room.id,()=>item);
    }
    String? next;
    Map<String,String> sections=const {};
    void further(bool more) {
      if (more && page<500) next=(page+1).toString();
    }
    void clips(Object? raw,{bool paged=true}){
      final list=_rows(raw);
      for (final item in list.take(500)) { add(_clip(item)); }
      if (paged) further(list.length>=size);
    }
    void seasons(Object? raw) {
      final list=_rows(raw);
      for (final item in list.take(100)) {
        add(_group(MediaSection.season,item['season_id'],item['title']??item['season_title'],
          item['cover'],detail:_firstLabel([item['index_show'],item['season_type_name'],
              _map(item['new_ep'])['index_show']])));
      }
      further(list.length>=size);
    }

    switch(mode) {
      case MediaSection.popular || MediaSection.charts:
        final series=await source.videos('bilibili',mode==MediaSection.charts?argument:'',cursor:cursor);
        sections=series.sections;
        next=series.next;
        for (final item in series.items) {
          add(ShelfEntry(item.media,caption:_timeLabel(item.length.inSeconds)));
        }
      case MediaSection.recommended:
        final data=await response('/x/web-interface/index/top/feed/rcmd',{
          'ps':'20','fresh_idx':page.toString(),'fresh_idx_1h':page.toString(),'feed_version':'V8',
        });
        clips(_map(data)['item']??_map(data)['list']);
        further(results.isNotEmpty);
      case MediaSection.dynamics:
        final data=_map(await response('/x/polymer/web-dynamic/v1/feed/all',{
          'type':'video',if (cursor!=null) 'offset':cursor,
        },personal:true));
        for (final entry in _rows(data['items']).take(100)) {
          final cards=_map(entry['modules']);
          final author=_map(cards['module_author']);
          final post=_map(_map(cards['module_dynamic'])['major']);
          add(_clip(_map(post['archive']),artist:_str(author['name']),mid:_str(author['mid'])));
        }
        if (data['has_more']==true && _str(data['offset']).isNotEmpty) next=_str(data['offset']);
      case MediaSection.videos || MediaSection.users || MediaSection.anime || MediaSection.movies:
        if (argument.trim().isEmpty) return const MediaSlice([]);
        final kind=switch(mode) {
          MediaSection.users=>'bili_user',MediaSection.anime=>'media_bangumi',
          MediaSection.movies=>'media_ft',_=>'video',
        };
        final data=_map(await response('/x/web-interface/search/type',{
          'search_type':kind,'keyword':argument.trim(),'page':page.toString(),'page_size':'20',
        }));
        final list=_rows(data['result']);
        if (mode==MediaSection.users) {
          for (final user in list.take(100)) {
            add(_group(MediaSection.author,user['mid'],user['uname'],user['upic'],
              detail:_str(user['usign'])));
          }
        } else if (mode==MediaSection.videos) {
          clips(list);
        } else {
          seasons(list);
        }
        further(_number(data['numPages'])>page);
      case MediaSection.cinema:
        if (!const {'1','2','3','4','5','7'}.contains(argument)) {
          throw const Failure(Problem.malformed,'影视分类无效');
        }
        final data=_map(await response('/pgc/season/index/result',{
          'st':argument,'season_type':argument,'type':'1','order':'3','sort':'0',
          'page':page.toString(),'pagesize':'20',
          for (final key in ['area','is_finish','copyright','season_status','season_month','year','style_id'])
            key:'-1',
        }));
        seasons(data['list']);
      case MediaSection.season:
        final data=await season(argument);
        for (final episode in _episodes(data)) {
          add(ShelfEntry(episode,caption:episode.group));
        }
      case MediaSection.following:
        final data=_map(await response('/x/relation/followings',{
          ...pages,'vmid':await _member(),
        },personal:true));
        final users=_rows(data['list']);
        for (final user in users.take(100)) {
          add(_group(MediaSection.author,user['mid'],user['uname'],user['face'],detail:_str(user['sign'])));
        }
        further(users.length>=size);
      case MediaSection.author:
        if (!_id.hasMatch(argument)) throw const Failure(Problem.malformed,'作者编号无效');
        final data=_map(await response('/x/space/arc/search',{
          ...pages,'mid':argument,'order':'pubdate',
        }));
        clips(_map(data['list'])['vlist']);
      case MediaSection.related:
        if (!source._valid('bilibili',argument)) throw const Failure(Problem.malformed,'视频编号无效');
        clips(await response('/x/web-interface/archive/related',{'bvid':argument}),paged:false);
      case MediaSection.later:
        final data=_map(await response('/x/v2/history/toview',const {},personal:true));
        clips(data['list'],paged:false);
      case MediaSection.folders:
        final data=_map(await response('/x/v3/fav/folder/created/list-all',{
          'up_mid':await _member(),'type':'2',
        },personal:true));
        for (final row in _rows(data['list']).take(500)) {
          add(_group(MediaSection.folder,row['id'],row['title'],row['cover'],
              detail:_number(row['media_count']).toString()+' 个视频'));
        }
      case MediaSection.folder:
        if (!_id.hasMatch(argument)) throw const Failure(Problem.malformed,'收藏夹编号无效');
        final data=_map(await response('/x/v3/fav/resource/list',{
          ...pages,'media_id':argument,'order':'mtime','platform':'web','type':'0',
        }));
        clips(data['medias']);
        if (data['has_more']==false) next=null;
      case MediaSection.onlineHistory:
        final marker=(cursor??'0:0:').split(':');
        if (marker.length!=3) throw const Failure(Problem.malformed,'历史分页失效');
        final data=_map(await response('/x/web-interface/history/cursor',{
          'type':'archive','max':marker.first,'view_at':marker[1],'business':marker.last,'ps':'20',
        },personal:true));
        clips(data['list'],paged:false);
        final tail=_map(data['cursor']);
        if (_number(tail['view_at'])>0) {
          next=[_str(tail['max']),_str(tail['view_at']),_str(tail['business'])].join(':');
        }
      case MediaSection.animeList || MediaSection.dramaList:
        final data=_map(await response('/x/space/bangumi/follow/list',{
          ...pages,'vmid':await _member(),'type':mode==MediaSection.animeList?'1':'2',
        },personal:true));
        seasons(data['list']);
      case MediaSection.parts || MediaSection.partsMusic:
        final info=await detail(argument);
        final author=_map(info['owner']);
        final pages=_rows(info['pages']);
        for (final row in pages.take(10000)) {
          final n=_number(row['page']);
          if (n<1 || n>10000) continue;
          final caption=_timeLabel(row['duration']);
          final key=(mode==MediaSection.partsMusic?'music:':'bilibili:')+argument+(n==1?'':'~p'+n.toString());
          final part=label(row['part']);
          add(ShelfEntry(Room(RoomId('replay',key),name:label(author['name']),
            title:pages.length>1 && part.isNotEmpty?part:label(info['title']),
            group:caption,cover:_webUrl(info['pic']),userId:_str(author['mid']),
            status:Broadcast.replay),caption:caption,artistId:_str(author['mid'])));
        }
      default:
        throw const Failure(Problem.unsupported,'请从本机资料库查看这个列表');
    }
    if (generation!=revision) throw const Failure(Problem.cancelled,'账号已更换，请刷新');
    final token=next;
    return MediaSlice(List.unmodifiable(results.values),categories:sections,
        next:token==cursor || (token?.length??0)>160?null:token);
  }

  Future<Json> detail(String id) async {
    if (!source._valid('bilibili',id)) throw const Failure(Problem.malformed,'视频编号无效');
    final row=_map(await response('/x/web-interface/view',{'bvid':id}));
    if (row['bvid']!=id) throw const Failure(Problem.unavailable,'视频信息已变更');
    return row;
  }

  Future<Json> season(String id,{bool byEpisode=false}) async {
    if (!_id.hasMatch(id)) throw const Failure(Problem.malformed,'剧集编号无效');
    final data=_map(await response('/pgc/view/web/season',{(byEpisode?'ep_id':'season_id'):id}));
    if (!byEpisode && _str(data['season_id'])!=id) {
      throw const Failure(Problem.unavailable,'剧集信息已变更');
    }
    return data;
  }

  Iterable<Json> _rowsOfSeason(Json data) sync* {
    yield* _rows(data['episodes']);
    for (final block in _rows(data['section']).take(40)) {
      yield* _rows(block['episodes']);
    }
  }

  Iterable<Room> _episodes(Json data) sync* {
    final seen=<String>{};
    for (final ep in _rowsOfSeason(data).take(2000)) {
      final id=_str(ep['id']??ep['ep_id']);
      if (!_id.hasMatch(id) || !seen.add(id)) continue;
      final name=[label(ep['title']),label(ep['long_title'])].where((v)=>v.isNotEmpty).join(' · ');
      yield Room(RoomId('replay','episode:'+id),name:label(data['title']),
          title:name.isEmpty?label(data['title']):name,
          cover:_webUrl(ep['cover']??data['cover']),status:Broadcast.replay,
          group:_firstLabel([ep['badge'],_timeLabel(_number(ep['duration'])~/1000)]));
    }
  }

  Future<StreamInfo> episode(Room room,String id) async {
    final revision=generation;
    final key=id.split('~s');
    if (key.length>2) throw const Failure(Problem.malformed,'剧集编号不完整');
    id=key.first;
    final segment=key.length>1?int.tryParse(key.last)??0:1;
    final show=await season(id,byEpisode:true);
    final record=_rowsOfSeason(show).where((e)=>_str(e['id']??e['ep_id'])==id).firstOrNull;
    final cid=_str(record?['cid']);
    if (record==null || !_id.hasMatch(cid)) throw const Failure(Problem.unavailable,'当前剧集已下架');
    final rights=_map(record['rights']);
    if (_number(rights['area_limit'])==1 || _number(rights['allow_play'])==0 && rights.containsKey('allow_play')) {
      throw const Failure(Problem.unavailable,'该剧集未开放播放，请在哔哩哔哩确认');
    }
    final data=_map(await response('/pgc/player/web/playurl',{
      'ep_id':id,'cid':cid,'qn':'80','fnval':'0','fnver':'0',
    }));
    if (generation!=revision) throw const Failure(Problem.cancelled,'账号已更换，请重新选择');
    if (data['is_preview']==1 || data['is_preview']==true) {
      throw const Failure(Problem.login,'该剧集当前只提供试看，请在哔哩哔哩确认观看资格');
    }
    final files=_rows(data['durl']);
    if (files.isEmpty) throw const Failure(Problem.unavailable,'平台未提供可直接播放的剧集线路');
    if (segment<1 || segment>files.length || files.length>1000) {
      throw const Failure(Problem.unavailable,'当前剧集分段已变化');
    }
    final available=<Room>[];
    for (final entry in _episodes(show)) {
      available.add(entry);
      if (entry.id.value=='episode:'+id) {
        for (var i=2;i<=files.length;i++) {
          available.add(Room(RoomId('replay','episode:'+id+'~s'+i.toString()),name:entry.name,
            title:entry.title+' · 第 '+i.toString()+' 段',status:Broadcast.replay,cover:entry.cover));
        }
      }
    }
    final item=available.where((r)=>r.id==room.id).firstOrNull??room;
    final lines=<Line>[];
    final quality=_str(data['quality']);
    final names=_rows(data['support_formats']);
    final text=label(names.where((r)=>_str(r['quality'])==quality).firstOrNull?['new_description']);
    for (final uri in _candidates(files[segment-1])) {
      lines.add(Line(uri,quality:text.isEmpty?'自动':text,qualityId:quality,headers:source.headers('bilibili')));
    }
    return StreamInfo(item,lines,episodes:available.length>1?()async=>available:null);
  }

  Iterable<Uri> _candidates(Json row) sync* {
    final backup=row['backupUrl']??row['backup_url'];
    final seen=<Uri>{};
    for (final raw in [row['baseUrl']??row['base_url']??row['url'],
        if (backup is List) ...backup.take(16)]) {
      final uri=_webUrl(raw);
      if (uri==null || uri.userInfo.isNotEmpty || uri.hasPort || uri.hasFragment) continue;
      final candidate=uri.replace(scheme:'https');
      if (seen.add(candidate)) yield candidate;
    }
  }

  Future<String?> lyrics(String bv,String cid,int revision) async {
    if (generation!=revision || !_id.hasMatch(cid)) return null;
    final player=_map(await response('/x/player/wbi/v2',{'bvid':bv,'cid':cid}));
    final key=_str(_map(player['bgm_info'])['music_id']);
    if (generation!=revision || !_id.hasMatch(key)) return null;
    final meta=_map(await response('/x/copyright-music-publicity/bgm/detail',{
      'music_id':key,'relation_from':'bgm_page',
    }));
    final url=_webUrl(meta['mv_lyric']);
    if (revision!=generation || url==null || url.hasPort || url.userInfo.isNotEmpty ||
        !const ['hdslb.com','bilivideo.com','bilibili.com'].any((h)=>url.host==h || url.host.endsWith('.'+h))) {
      return null;
    }
    final raw=await source.http.read(url.replace(scheme:'https'),maxBytes:262144)
        .timeout(const Duration(seconds:6));
    return revision==generation?raw:null;
  }

  Future<StreamInfo> music(Room room) async {
    final track=TrackId.parse(room);
    if (track==null) throw const Failure(Problem.malformed,'音乐条目标识无效');
    final (bv,page)=track;
    final revision=generation;
    final info=await detail(bv);
    final rows=_rows(info['pages']);
    final part=rows.where((r)=>_number(r['page'])==page).firstOrNull;
    final cid=_str(part?['cid']??(page==1 && rows.isEmpty?info['cid']:null));
    if (!_id.hasMatch(cid)) throw const Failure(Problem.unavailable,'音轨所属的分集已变化');
    final data=_map(await response('/x/player/playurl',{
      'bvid':bv,'cid':cid,'fnval':'4048','fnver':'0','qn':'16',
    }));
    if (revision!=generation) throw const Failure(Problem.cancelled,'账号已更换，请重试');
    final dash=_map(data['dash']);
    final audio=_rows(dash['audio'])..sort((a,b)=>_number(b['bandwidth']).compareTo(_number(a['bandwidth'])));
    final lossless=_map(_map(dash['flac'])['audio']);
    final lines=<Uri,Line>{};
    final best=source.lossless?.call()==true;
    for (final track in [if (best && lossless.isNotEmpty) lossless,...audio.take(32)]) {
      final rate=_number(track['bandwidth'])~/1000;
      final codec=_str(track['codecs']);
      final quality=identical(track,lossless)?'无损 FLAC':rate>0?rate.toString()+' kbps':'音频';
      for (final uri in _candidates(track)) {
        lines.putIfAbsent(uri,()=>Line(uri,headers:source.headers('bilibili'),audioOnly:true,
          quality:quality,codec:codec,qualityId:_str(track['id']),routeId:uri.host));
      }
    }
    if (lines.isEmpty) throw const Failure(Problem.unavailable,'当前视频没有可独立播放的音轨');
    // Check current permissions before reusing a local audio file. Caching is
    // limited to public downloadable tracks, even when using a signed-in view.
    final cache=source.audioCache,rights=_map(info['rights']);
    final canStore=_number(rights['download'])==1 && _number(rights['pay'])==0 &&
        _number(rights['is_cooperation'])==0 && _number(rights['no_reprint'])==0 &&
        data['is_preview']!=true && _number(data['is_preview'])!=1;
    final selected=lines.values.first;
    final key=[bv,cid,selected.qualityId??'',selected.codec,selected.quality].join('/');
    final cached=canStore && cache!=null?await cache.lookup(key):null;
    if (revision!=generation) throw const Failure(Problem.cancelled,'账号已更换，请重试');
    return StreamInfo(room,[
      if (cached!=null && cached.scheme=='file')
        Line(cached,quality:selected.quality,codec:selected.codec,audioOnly:true,
            qualityId:selected.qualityId,routeId:'local'),
      ...lines.values,
    ],lyrics:()=>lyrics(bv,cid,revision),cacheAudio:!canStore || cache==null?null:(line,current) {
      if (line.uri.scheme!='https' || line.qualityId!=selected.qualityId ||
          line.codec!=selected.codec || line.quality!=selected.quality) return;
      cache.keep(key,line,()=>current() && revision==generation);
    });
  }
}
