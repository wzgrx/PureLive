part of 'astra_providers.dart';

/// Browsing and playback share the site's existing transport. Only the
/// selected service can use its own account. Do not persist response URLs.
final class _OnDemand {
  _OnDemand(this.source):_client=source.biliClient??source.http;
  final ReplayArchive source;
  final Transport _client;
  int get generation=>_client is AccountContext?_client.generation:0;
  static final _id=RegExp(r'^[1-9]\d{0,19}$');

  Future<Object?> response(String path,Map<String,String> query,{bool personal=false}) async {
    final before=generation;
    if (personal && (_client is! AccountContext || !await _client.hasLogin())) {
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
    return ShelfEntry(room,caption:caption,artistId:room.userId,
      categoryId:_number(row['tid']??row['typeid']??row['t_id']),
      categoryName:label(row['typename']??row['tname']??row['type_name']),
      views:_number(row['play']??_map(row['stat'])['view']??row['view']),
      durationSeconds:source._duration(row['duration']??row['duration_text']??row['length']).inSeconds);
  }

  ShelfEntry? _group(MediaSection page, Object? raw, Object? title, Object? cover,{String detail='',int? count}) {
    final key=_str(raw),name=label(title);
    if (!_id.hasMatch(key) || name.isEmpty) return null;
    return ShelfEntry(Room(RoomId('shelf',page.name+':'+key),title:name,
      name:detail.isEmpty?page.label:label(detail),cover:_webUrl(cover)),target:page,argument:key,caption:page.label,reportedCount:count);
  }

  static bool? _followFlag(Object? state)=>switch(state) {
    true || 1 || '1'=>true,
    false || 0 || '0'=>false,
    _=>null,
  };

  String _summary(Object? raw) {
    final text=_str(raw).replaceAll(RegExp(r'[\x00-\x09\x0b-\x1f]'),'').trim();
    return String.fromCharCodes(text.runes.take(4000));
  }

  Future<MediaProfile> creatorProfile(String mid) async {
    if (!_id.hasMatch(mid)) throw const Failure(Problem.malformed,'作者编号无效');
    final data=_map(await response('/x/web-interface/card',{'mid':mid}));
    final card=_map(data['card']);
    final name=label(card['name']);
    if (_str(card['mid'])!=mid || name.isEmpty) {
      throw const Failure(Problem.unavailable,'作者资料暂不可用');
    }
    final followers=int.tryParse(_str(data['follower']??card['fans']));
    return MediaProfile(id:mid,name:name,picture:_webUrl(card['face']),
        summary:_summary(card['sign']),followed:_followFlag(data['following']),
        followers:followers!=null && followers>=0?followers:null);
  }

  MediaProfile _seasonProfile(Json data,String id) {
    final rating=double.tryParse(_str(_map(data['rating'])['score']));
    final tags=<String>{};
    final styles=data['styles'];
    if (styles is List) {
      for (final raw in styles.take(12)) {
        final tag=label(raw is String?raw:_map(raw)['name']);
        if (tag.isNotEmpty) tags.add(tag);
      }
    }
    final date=label(_map(data['publish'])['pub_time']);
    if (date.isNotEmpty) tags.add(date);
    final related=<String,String>{};
    for (final row in _rows(data['seasons']).take(100)) {
      final key=_str(row['season_id']);
      final name=label(_firstLabel([row['season_title'],row['title'],row['season_title_short']]));
      if (key!=id && _id.hasMatch(key) && name.isNotEmpty) related[key]=name;
    }
    return MediaProfile(id:id,name:label(_firstLabel([data['season_title'],data['title']])),
        summary:_summary(data['evaluate']),picture:_webUrl(data['cover']),
        followed:_followFlag(_map(data['user_status'])['follow']),
        score:rating!=null && rating>0 && rating<=10?rating:null,
        tags:List.unmodifiable(tags),related:Map.unmodifiable(related));
  }

  CloudProgressTarget? progressTarget(int viewer,String aid,String cid,{String episode='',String season=''}) {
    final sink=_client;
    if (viewer!=generation || sink is! CloudProgressCommands || !_id.hasMatch(aid) ||
        !_id.hasMatch(cid) || episode.isNotEmpty && (!_id.hasMatch(episode) || !_id.hasMatch(season))) return null;
    return CloudProgressTarget(sink as CloudProgressCommands,viewer,aid,cid,episode,season);
  }

  ShelfEntry? _historyEntry(Json row,{required bool music}) {
    final data=_map(row['history']);
    final type=_str(data['business']);
    final season=type=='pgc';
    if (season?music:type!='archive') return null;
    final kid=_str(row['kid']);
    final subject=season
        ? _firstLabel([data['season_id'],row['season_id'],kid.startsWith('pgc_')?kid.substring(4):kid])
        : _str(data['oid']);
    if (!_id.hasMatch(subject)) return null;
    if (season && _id.hasMatch(kid) && kid!=subject) return null;
    if (kid.startsWith('pgc_') && (!season || kid!='pgc_'+subject) ||
        kid.startsWith('archive_') && (season || kid!='archive_'+subject)) return null;
    final bv=_str(data['bvid']);
    if (!season && !source._valid('bilibili',bv)) return null;
    final rawPage=_number(data['page']);
    if (!season && (rawPage<0 || rawPage>10000)) return null;
    final page=rawPage>0 && rawPage<=10000?rawPage:1;
    final title=label(_firstLabel([row['show_title'],row['title'],data['title']]));
    if (title.isEmpty) return null;
    final cid=_str(data['cid']),episode=_str(data['epid']??data['ep_id']);
    final time=_number(row['view_at']);
    final seconds=int.tryParse(_str(row['progress']))??0;
    final duration=_number(row['duration']);
    final watch=CloudWatch(subject:subject,series:season?'ss'+subject:bv,page:page,
        cid:_id.hasMatch(cid)?cid:'',episode:season && _id.hasMatch(episode)?episode:'',
        positionSeconds:seconds<0?0:seconds,durationSeconds:duration,
        viewedSeconds:time>0 && time<=32503680000?time:0,
        finished:seconds<0 || duration>0 && seconds>=duration);
    final covers=row['covers'];
    final image=_webUrl(row['cover'])??(covers is List?_webUrl(covers.firstOrNull):null);
    final part=label(data['part']);
    if (season) {
      return ShelfEntry(Room(RoomId('shelf','season:'+subject),title:title,
          name:part.isEmpty?'剧集':part,cover:image),target:MediaSection.season,
          argument:subject,cloud:watch,contentId:watch.cid);
    }
    final id=RoomId('replay','bilibili:'+bv+(page>1?'~p'+page.toString():''));
    final mid=_str(row['author_mid']);
    final owner=_id.hasMatch(mid)?mid:'';
    final who=label(row['author_name']);
    return ShelfEntry(Room(id,title:title,cover:image,avatar:_webUrl(row['author_face']),
        name:who.isEmpty?'哔哩哔哩':who,userId:owner,group:part,status:Broadcast.replay),
        artistId:owner,durationSeconds:duration,contentId:watch.cid,cloud:watch);
  }

  Future<MediaSlice> _history(String kind,String? cursor) async {
    if (kind.isNotEmpty && kind!='archive') throw const Failure(Problem.malformed,'历史范围无效');
    final marker=(cursor??'0:0:').split(':');
    final number=RegExp(r'^\d{1,20}$'),category=RegExp(r'^[a-zA-Z0-9_]{0,40}$');
    if (marker.length!=3 || !number.hasMatch(marker[0]) || !number.hasMatch(marker[1]) ||
        !category.hasMatch(marker[2])) throw const Failure(Problem.malformed,'历史分页失效');
    final music=kind=='archive';
    final data=_map(await response('/x/web-interface/history/cursor',{
      'type':music?'archive':'all','max':marker.first,'view_at':marker[1],
      'business':marker.last,'ps':'20',
    },personal:true));
    final list=data['list'];
    if (list is! List) throw const Failure(Problem.malformed,'云历史格式有变化');
    final entries=<String,ShelfEntry>{};
    for (final row in _rows(list).take(100)) {
      final entry=_historyEntry(row,music:music);
      if (entry!=null) entries.putIfAbsent(entry.cloud!.key,()=>entry);
    }
    final tail=_map(data['cursor']);
    final max=_str(tail['max']),time=_str(tail['view_at']),business=_str(tail['business']);
    final token=[max,time,business].join(':');
    final more=list.isNotEmpty && _id.hasMatch(max) && _id.hasMatch(time) &&
        category.hasMatch(business) && token!=cursor;
    return MediaSlice(List.unmodifiable(entries.values),next:more?token:null);
  }

  Future<MediaSlice> _trending(String kind) async {
    if (kind!='music' && kind!='video') throw const Failure(Problem.malformed,'搜索范围无效');
    final limit=kind=='music'?10:20;
    // Public trends only. The text editor never transmits an unfinished query.
    final raw=await source.http.read(Uri.https('api.bilibili.com','/x/web-interface/search/square',
        {'limit':limit.toString(),'platform':'web'}),
        headers:{...source.headers('bilibili'),'Referer':'https://search.bilibili.com/'},
        maxBytes:524288).timeout(const Duration(seconds:8));
    final body=_map(jsonDecode(raw));
    final entries=_map(_map(body['data'])['trending'])['list'];
    if (_str(body['code'])!='0' || entries is! List) {
      throw const Failure(Problem.unavailable,'热搜暂不可用');
    }
    final words=<String,String>{};
    for (final item in _rows(entries).take(100)) {
      final word=item['keyword'];
      if (word is! String || word.length>128 || word.trim().isEmpty ||
          word.contains('://') || word.contains(RegExp(r'[\x00-\x1f\x7f<>]'))) continue;
      words.putIfAbsent(word.trim().toLowerCase(),()=>word.trim());
      if (words.length==limit) break;
    }
    return MediaSlice(const [],words:List.unmodifiable(words.values));
  }

  Future<String> _member() async {
    final who=_map(await response('/x/member/web/account',const {},personal:true));
    final id=_str(who['mid']);
    if (!_id.hasMatch(id)) throw const Failure(Problem.login,'账号身份未确认，请刷新登录状态');
    return id;
  }

  Future<MediaSlice> browse(MediaSection mode,String argument,String? cursor,UploadSort sort) async {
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
    Room? album;
    MediaProfile? profile;
    final limit=const {MediaSection.partsMusic,MediaSection.parts,MediaSection.season}.contains(mode)?3000:500;
    void add(ShelfEntry? item) {
      if (item!=null && results.length<limit) results.putIfAbsent(item.room.id,()=>item);
    }
    String? next;
    var folderOwner='';
    int? rawCount;
    Map<String,String> sections=const {};
    void further(bool more) {
      if (more && page<500) next=(page+1).toString();
    }
    void clips(Object? raw,{bool paged=true}){
      final list=_rows(raw);
      for (final item in list.take(500)) { add(_clip(item)); }
      if (paged) further(list.length>=size);
    }
    void seasons(Object? raw,{bool paged=true}) {
      final list=_rows(raw);
      for (final item in list.take(100)) {
        add(_group(MediaSection.season,item['season_id'],item['title']??item['season_title'],
          item['cover'],detail:_firstLabel([item['index_show'],item['season_type_name'],
              _map(item['new_ep'])['index_show']])));
      }
      if (paged) further(list.length>=size);
    }

    switch(mode) {
      case MediaSection.trending:
        return _trending(argument);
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
        if (data['result'] is! List && _str(data['numResults'])!='0') {
          throw const Failure(Problem.malformed,'搜索结果格式有变化');
        }
        final list=_rows(data['result']);
        if (mode==MediaSection.users) {
          for (final user in list.take(100)) {
            add(_group(MediaSection.author,user['mid'],user['uname'],user['upic'],
              detail:_str(user['usign'])));
          }
        } else if (mode==MediaSection.videos) {
          clips(list,paged:false);
        } else {
          seasons(list,paged:false);
        }
        // A full last page is still the last page. Keep the size heuristic
        // only for older responses that omit both pagination fields.
        final pagesTotal=int.tryParse(_str(data['numPages']));
        final hits=int.tryParse(_str(data['numResults']));
        further(pagesTotal!=null?page<pagesTotal:hits!=null?page*size<hits:list.length>=size);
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
        final more=_followFlag(data['has_next']);
        seasons(data['list'],paged:more==null);
        if (more!=null) further(more);
      case MediaSection.season:
        final data=await season(argument);
        profile=_seasonProfile(data,argument);
        for (final episode in _episodeEntries(data)) { add(episode); }
      case MediaSection.following:
        final data=_map(await response('/x/relation/followings',{
          ...pages,'vmid':await _member(),
        },personal:true));
        final users=_rows(data['list']);
        for (final user in users.take(100)) {
          add(_group(MediaSection.author,user['mid'],user['uname'],user['face'],detail:_str(user['sign'])));
        }
        final total=int.tryParse(_str(data['total']));
        further(total!=null?page*size<total:users.length>=size);
      case MediaSection.author:
        if (!_id.hasMatch(argument)) throw const Failure(Problem.malformed,'作者编号无效');
        final data=_map(await response('/x/space/arc/search',{
          ...pages,'mid':argument,'order':sort.key,
        }));
        final uploads=_map(data['list'])['vlist'];
        if (uploads is! List) throw const Failure(Problem.malformed,'投稿列表格式有变化');
        for (final row in _rows(uploads).take(100)) {
          final item=_clip(row,mid:argument);
          if (item?.artistId==argument) add(item);
        }
        final count=int.tryParse(_str(_map(data['page'])['count']));
        further(count!=null?page*size<count:uploads.length>=size);
      case MediaSection.creatorLists:
        final directory=await source._creatorDirectory(argument,page);
        for (final entry in directory.entries) {
          final choice=entry.pick;
          final key=argument+':'+choice.key;
          add(ShelfEntry(Room(RoomId('shelf','collection:'+key),name:choice.season?'合集':'系列',
              title:choice.name,cover:entry.cover),target:MediaSection.creatorList,argument:key));
        }
        further(directory.more);
      case MediaSection.creatorList:
        final keys=argument.split(':');
        if (keys.length!=3 || !const {'season','series'}.contains(keys[1])) {
          throw const Failure(Problem.malformed,'合集编号无效');
        }
        final choice=ReplayCollection(keys.last,'',season:keys[1]=='season');
        final pack=await source._creatorVideos(keys.first,choice,page);
        final archives=_rows(pack['archives']);
        for (final row in archives) {
          final item=_clip(row,mid:keys.first);
          if (item?.artistId==keys.first) add(item);
        }
        final count=int.tryParse(_str(_map(pack['page'])['total']));
        further(count!=null?page*size<count:archives.length>=size);
      case MediaSection.related:
        if (!source._valid('bilibili',argument)) throw const Failure(Problem.malformed,'视频编号无效');
        final related=await response('/x/web-interface/archive/related',{'bvid':argument});
        final videos=related is List?related:_map(related)['list'];
        if (videos is! List) throw const Failure(Problem.malformed,'相关推荐格式异常');
        clips(videos,paged:false);
      case MediaSection.later:
        final data=_map(await response('/x/v2/history/toview',const {},personal:true));
        clips(data['list'],paged:false);
      case MediaSection.folders:
        folderOwner=await _member();
        if (generation!=revision) throw const Failure(Problem.cancelled,'账号已切换，请刷新');
        final data=_map(await response('/x/v3/fav/folder/created/list-all',{
          'up_mid':folderOwner,'type':'2',
        },personal:true));
        final folders=data['list'];
        if (folders is! List && !(folders==null && _str(data['count'])=='0')) {
          throw const Failure(Problem.malformed,'收藏夹列表格式异常');
        }
        rawCount=folders is List?folders.length:0;
        final reported=int.tryParse(_str(data['count']));
        if (reported!=null && reported>rawCount) rawCount=reported;
        for (final row in _rows(folders).take(500)) {
          add(_group(MediaSection.folder,row['id'],row['title'],row['cover'],
              detail:_number(row['media_count']).toString()+' 个视频',count:int.tryParse(_str(row['media_count']))));
        }
      case MediaSection.folder:
        if (!_id.hasMatch(argument)) throw const Failure(Problem.malformed,'收藏夹编号无效');
        final data=_map(await response('/x/v3/fav/resource/list',{
          ...pages,'media_id':argument,'order':'mtime','platform':'web','type':'0',
        }));
        final identity=_map(data['info']);
        final folderId=_str(identity['id']);
        if (folderId.isNotEmpty && folderId!=argument) {
          throw const Failure(Problem.malformed,'收藏夹编号不匹配');
        }
        folderOwner=_str(_map(identity['upper'])['mid']??identity['mid']);
        final media=data['medias'];
        final more=data['has_more'];
        if (media is! List && !(media==null && more==false &&
            (page>1 || _str(identity['media_count'])=='0'))) {
          throw const Failure(Problem.malformed,'收藏夹内容格式异常');
        }
        rawCount=media is List?media.length:0;
        if (rawCount>500 || more==true && rawCount==0) {
          throw const Failure(Problem.malformed,'收藏夹分页异常');
        }
        if (media is List && media.any((e)=>e is! Json) ||
            more!=null && more is! bool) {
          throw const Failure(Problem.malformed,'收藏夹分页异常，原副本已保留');
        }
        for (final row in _rows(media)) {
          if (_str(row['type']).isNotEmpty && _str(row['type'])!='2') continue;
          if (_str(row['title'])=='已失效视频' || _number(row['attr']).isOdd) continue;
          final track=_clip(row);
          if (track==null) {
            throw const Failure(Problem.malformed,'收藏夹条目无法识别，原副本已保留');
          }
          add(track);
        }
        further(more==true || more==null && rawCount>=size);
      case MediaSection.onlineHistory:
        return _history(argument,cursor);
      case MediaSection.animeList || MediaSection.dramaList:
        final data=_map(await response('/x/space/bangumi/follow/list',{
          ...pages,'vmid':await _member(),'type':mode==MediaSection.animeList?'1':'2',
        },personal:true));
        final total=int.tryParse(_str(data['total']));
        final shown=_number(data['ps']);
        seasons(data['list'],paged:total==null);
        if (total!=null) further(page*(shown>0?shown:size)<total);
      case MediaSection.parts || MediaSection.partsMusic:
        final info=await detail(argument);
        final author=_map(info['owner']);
        // Keep public video selection and playback on the same validated
        // page list, including single-part responses without a pages array.
        final videoParts=_ReplayCollections._biliParts(info);
        final pages=[
          for (final number in (videoParts.keys.toList()..sort()))
            <String,Object?>{...videoParts[number]!.data,'page':number,'cid':videoParts[number]!.cid},
        ];
        if (mode==MediaSection.partsMusic) {
          final original=_clip(info)?.room;
          if (original!=null) album=TrackId.convert(original,audio:true);
          // Reject incomplete album imports even if invalid or conflicting
          // pages were omitted from the playable list.
          final raw=info['pages'];
          rawCount=raw is List && raw.isNotEmpty?raw.length:pages.length;
        }
        for (final row in pages.take(10000)) {
          final n=_number(row['page']);
          if (n<1 || n>10000) continue;
          final caption=_timeLabel(row['duration']);
          final cid=videoParts[n]!.cid;
          final key=(mode==MediaSection.partsMusic?'music:':'bilibili:')+argument+(n==1?'':'~p'+n.toString());
          final part=label(row['part']);
          add(ShelfEntry(Room(RoomId('replay',key),name:label(author['name']),
            title:pages.length>1 && part.isNotEmpty?part:label(info['title']),
            group:caption,cover:_webUrl(info['pic']),userId:_str(author['mid']),
            episodeCid:cid,
            status:Broadcast.replay),caption:caption,artistId:_str(author['mid']),
            contentId:cid));
        }
      default:
        throw const Failure(Problem.unsupported,'请从本机资料库查看这个列表');
    }
    if (generation!=revision) throw const Failure(Problem.cancelled,'账号已更换，请刷新');
    final token=next;
    return MediaSlice(List.unmodifiable(results.values),categories:sections,owner:folderOwner,rawCount:rawCount,album:album,profile:profile,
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
    if (!_id.hasMatch(_str(data['season_id'])) || !byEpisode && _str(data['season_id'])!=id) {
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

  Iterable<ShelfEntry> _episodeEntries(Json data) sync* {
    final seen=<String>{};
    for (final ep in _rowsOfSeason(data).take(2000)) {
      final id=_str(ep['id']??ep['ep_id']);
      if (!_id.hasMatch(id) || !seen.add(id)) continue;
      final shown=label(ep['show_title']);
      final short=label(ep['title']);
      final prefix=int.tryParse(short)==null?short:'第 '+short+' 集';
      final name=shown.isNotEmpty?shown:
          [prefix,label(ep['long_title'])].where((v)=>v.isNotEmpty).join(' · ');
      final seconds=_number(ep['duration'])~/1000;
      final badge=label(_firstLabel([ep['badge'],_map(ep['badge_info'])['text']]));
      final caption=[badge,_timeLabel(seconds)].where((s)=>s.isNotEmpty).join(' · ');
      final title=label(_firstLabel([data['season_title'],data['title']]));
      final cid=_str(ep['cid']);
      yield ShelfEntry(Room(RoomId('replay','episode:'+id),name:title,
          episodeCid:_id.hasMatch(cid)?cid:'',
          title:name.isEmpty?title:name,cover:_webUrl(ep['cover'])??_webUrl(data['cover']),
          status:Broadcast.replay,group:caption),contentId:cid,
          caption:caption,durationSeconds:seconds);
    }
  }

  // The same height may be offered at different frame rates or bitrates.
  // Only use these names for ids actually returned by the platform.
  static const _qualityNames=<String,String>{
    '127':'8K 超高清','126':'杜比视界','125':'HDR 真彩色','120':'4K 超清',
    '116':'1080P 60帧','112':'1080P 高码率','80':'1080P 高清',
    '74':'720P 60帧','64':'720P 高清','32':'480P 清晰','16':'360P 流畅','6':'240P 极速',
  };

  // Include only qualities actually advertised by this response. Entitlement
  // labels describe the platform rule, never infer the user's membership.
  ({String current,Map<String,String> names,Map<String,String> notes}) formats(Json data,String? requested) {
    final current=_str(data['quality']);
    if (requested!=null && requested!=current) {
      throw const Failure(Problem.unavailable,'平台未提供所选画质，请检查账号权限。已保留原画质');
    }
    final names=<String,String>{},notes=<String,String>{};
    final numeric=RegExp(r'^[1-9]\d{0,3}$');
    if (numeric.hasMatch(current)) {
      final labels=data['accept_description'],ids=data['accept_quality'];
      if (ids is List) {
        for (final (i,value) in ids.take(40).indexed) {
          final key=_str(value);
          if (!numeric.hasMatch(key)) continue;
          final title=labels is List && i<labels.length?label(labels[i]):'';
          names[key]=title.isNotEmpty?title:_qualityNames[key]??'QN '+key;
        }
      }
      bool flag(Object? raw)=>raw==true || raw==1 || raw=='1';
      for (final row in _rows(data['support_formats']).take(40)) {
        final id=_str(row['quality']);
        if (!numeric.hasMatch(id)) continue;
        final title=label(_firstLabel([row['new_description'],row['display_desc'],row['description']]));
        if (title.isNotEmpty) names[id]=title;
        names.putIfAbsent(id,()=>_qualityNames[id]??'QN '+id);
        if (flag(row['need_vip'])) {
          notes[id]='需大会员';
        } else if (flag(row['need_login'])) {
          notes[id]='需登录';
        }
      }
      names.putIfAbsent(current,()=>_qualityNames[current]??'当前画质');
    }
    return (current:current,names:names,notes:notes);
  }

  Future<StreamInfo> episode(Room room,String id,{String? requested}) async {
    final revision=generation;
    final key=id.split('~s');
    if (key.length>2) throw const Failure(Problem.malformed,'剧集编号不完整');
    id=key.first;
    var segment=key.length>1?int.tryParse(key.last)??0:1;
    final show=await season(id,byEpisode:true);
    final record=_rowsOfSeason(show).where((e)=>_str(e['id']??e['ep_id'])==id).firstOrNull;
    final cid=_str(record?['cid']);
    if (record==null || !_id.hasMatch(cid)) throw const Failure(Problem.unavailable,'当前剧集已下架');
    if (room.episodeCid.isNotEmpty && room.episodeCid!=cid) {
      throw const Failure(Problem.unavailable,'原剧集内容已变化，请重新选择');
    }
    final resume=room.videoResume;
    final seasonId=_str(show['season_id']);
    if (resume!=null && (resume.episode!=id || resume.cid!=cid || resume.series!='ss'+seasonId)) {
      throw const Failure(Problem.unavailable,'上次观看的剧集已变化，请重新选择');
    }
    final rights=_map(record['rights']);
    if (_number(rights['area_limit'])==1 || _number(rights['allow_play'])==0 && rights.containsKey('allow_play')) {
      throw const Failure(Problem.unavailable,'该剧集未开放播放，请在哔哩哔哩确认');
    }
    final media=await this._videoMedia(viewer:revision,cid:cid,episode:id,requested:requested,
        progressive:key.length>1);
    final data=media.player,files=media.files;
    if (resume!=null) segment=_resumeFile(resume,files);
    if (segment<1 || segment>files.length || files.length>1000) {
      throw const Failure(Problem.unavailable,'当前剧集分段已变化');
    }
    final entries=_episodeEntries(show).toList();
    final pos=entries.indexWhere((e)=>e.room.id.value=='episode:'+id && e.contentId==cid);
    if (pos<0) throw const Failure(Problem.unavailable,'原剧集分段已变化，请重新选择');
    return _partStream(item:entries[pos].room,viewer:revision,metadata:record,player:data,cid:cid,
        files:files,file:segment,page:pos+1,season:seasonId,episode:id,requested:requested,tracks:media.tracks,
        episodes:entries.map((e)=>e.room).toList(),
        contents:{for (final e in entries) if (_id.hasMatch(e.contentId)) e.room.id:e.contentId});
  }

  /// One catalogue entry per actual part, even if the platform delivered
  /// multiple files. A handoff uses the original response, with its own
  /// backup URLs, offset and viewer check, without requesting the next title.
  StreamInfo _partStream({
    required Room item,required int viewer,required Json metadata,
    required Json player,required String cid,required List<Json> files,
    required int file,required int page,required List<Room> episodes,
    required Map<RoomId,String> contents,required String? requested,
    String? video,String season='',String episode='',_BiliTracks? tracks,
    Map<String,String> restricted=const {},
  }) {
    final options=tracks==null?formats(player,requested):null;
    final levels=tracks?.names??options!.names;
    // A progressive reply may list every quality but supply just one
    // file. Retain known restrictions from the same viewer and part.
    final locked=tracks?.unavailable??{
      for (final entry in restricted.entries)
        if (levels.containsKey(entry.key) && entry.key!=options!.current) entry.key:entry.value,
    };
    final notes=tracks==null?{...options!.notes,...locked}:locked;
    final points=VideoFiles.offsets(files.map((row)=>_number(row['length'])));
    final parts=List<Room>.unmodifiable(episodes);
    final ids=Map<RoomId,String>.unmodifiable(contents);
    final age=Stopwatch()..start();
    // All files and quality variants in this response share one lyric sheet.
    final loadLyrics=video==null?null:()=>lyrics(video,cid,viewer);
    StreamInfo select(int index,String quality) {
      if (viewer!=generation) throw const Failure(Problem.cancelled,'账号已更换，请重新打开');
      if (index<0 || index>=files.length) throw const Failure(Problem.unavailable,'当前剧集分段已变化');
      final text=levels[quality]??'自动';
      final choices=tracks?.choices[quality]??<Line>[
        for (final uri in _candidates(files[index]))
          Line(uri,quality:text.isEmpty?'自动':text,qualityId:quality,headers:source.headers('bilibili'),
              label:uri.path.endsWith('.m3u8')?'hls':''),
      ];
      final annotations=_videoText(this,viewer,metadata,cid,files,index+1,
          bv:video,page:page,season:season,episode:episode);
      final plan=files.length>1?VideoFiles(cid:cid,index:index,count:files.length,
          boundaries:points,open:(i)=>select(i,quality)):null;
      return StreamInfo(item,choices,levels:levels,currentLevel:quality,levelNotes:notes,
        unavailableLevels:locked.keys.toSet(),
        levelCodecs:tracks==null?const {}:{
          for (final e in tracks.choices.entries) e.key:{for (final line in e.value) line.codec},
        },
        initialLevel:tracks==null?null:(key) {
          if (!tracks.choices.containsKey(key) || age.elapsed>const Duration(seconds:10)) return null;
          return select(0,key);
        },
        progressive:tracks==null?null:() async {
          final replacement=await this._videoMedia(viewer:viewer,cid:cid,requested:quality,video:video,
              episode:episode,progressive:true);
          return _partStream(item:item,viewer:viewer,metadata:metadata,player:replacement.player,
              cid:cid,files:replacement.files,file:1,page:page,episodes:parts,contents:ids,
              requested:quality,video:video,season:season,episode:episode,restricted:locked);
        },
        videoFiles:plan,episodeContentIds:ids,annotations:annotations,previewFrames:annotations?.previewFrames,
        cloudProgress:item.fromArchive || annotations?.chapter==null?null:
            progressTarget(viewer,_str(metadata['aid']),cid,episode:episode,season:season),
        lyrics:loadLyrics,
        episodes:parts.length>1?()async=>parts:null);
    }
    return select(file-1,tracks?.selected??options!.current);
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
    if (revision!=generation) throw const Failure(Problem.cancelled,'账号已更换，请重试');
    final pages=_ReplayCollections._biliParts(info);
    final selectedCid=room.episodeCid;
    final matches=selectedCid.isEmpty?null:
        pages.values.where((part)=>part.cid==selectedCid).take(2).toList();
    final cid=matches!=null && matches.length==1?matches.single.cid:pages[page]?.cid;
    if (cid==null || selectedCid.isNotEmpty && selectedCid!=cid) {
      throw const Failure(Problem.unavailable,'音轨所属的分集已变化');
    }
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
    ],episodeContentIds:{room.id:cid},lyrics:()=>lyrics(bv,cid,revision),
    cloudProgress:progressTarget(revision,_str(info['aid']),cid),cacheAudio:!canStore || cache==null?null:(line,current) {
      if (line.uri.scheme!='https' || line.qualityId!=selected.qualityId ||
          line.codec!=selected.codec || line.quality!=selected.quality) return;
      cache.keep(key,line,()=>current() && revision==generation);
    });
  }
}
