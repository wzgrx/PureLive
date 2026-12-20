part of 'astra_providers.dart';

final class _TwitchPlayerHint {
  _TwitchPlayerHint(this.version);
  final int version;
  final age=Stopwatch()..start();
  String owner='',show='';
}

class Twitch extends _DirectorySite with _PagedDirectory,_PagedSearch,_PresenterSearch implements PagedAreas,PreferredPlayback,VariantSource,BatchStatusSource,LocalizedDirectory {
  Twitch(Transport web,{this.languages,this.language}) : super(web, 'twitch', 'Twitch', 'www.twitch.tv');
  static final _random = Random.secure();
  static String _session() => List.generate(16, (_) =>
      _random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  final _device = _session();
  final List<String> Function()? languages;
  static final _slug = RegExp(r'^[a-z0-9][a-z0-9._-]{0,95}$');

  final String Function()? language;
  @override String get catalogLanguage=>_catalogLocale;
  @override String get broadcastFilter=>_languageFilter().join(',');

  String get _catalogLocale {
    final tag=(language?.call()??'zh-CN').replaceAll('_','-');
    return RegExp(r'^[A-Za-z]{2,3}(?:-[a-zA-Z0-9]{2,8}){0,2}$').hasMatch(tag)?tag:'zh-CN';
  }

  @override
  Future<Map<String,String>> categories() async => (await groupedCategories()).categories;

  @override
  Future<AreaIndex> groupedCategories() async => (await openAreas()).first.index;

  static final _tagId=RegExp(r'^[a-zA-Z0-9_-]{1,80}$');
  String _genre(Json row) {
    final label=_hostName(_firstLabel([row['tagName'],row['localizedName']]),'');
    return label.length<=40 && label!='全部'?label:'';
  }

  Future<Map<String,String>> _tags(String locale) async {
    final result=await _gql(_operation('SearchCategoryTags',
        'b4cb189d8d17aadf29c61e9d7c7e7dcfc932e93b77b3209af5661bffb484195f',
        {'userQuery':'','limit':100}),locale:locale);
    final tags=<String,String>{};
    for (final row in _rows(result['searchCategoryTags']).take(100)) {
      final id=_str(row['id']);
      if (!_tagId.hasMatch(id)) continue;
      if ((tags[id]??'').isEmpty) tags[id]=_genre(row);
    }
    return tags;
  }

  Future<Map<String,String>> _tagNames(String locale) async {
    // A missing translation of one genre must not hide the entire index.
    final names=<String,String>{};
    try {
      names.addAll(await _tags(locale).timeout(const Duration(seconds:4)));
      if (names.values.any((v)=>v.isEmpty) && !locale.toLowerCase().startsWith('en')) {
        final english=await _tags('en-US').timeout(const Duration(seconds:3));
        names.updateAll((id,name)=>name.isEmpty?english[id]??'':name);
      }
    } on Exception {
      // The first page still supplies tags on individual games.
    }
    return names;
  }

  Json _searchRequest(String text,String? cursor,String index) =>
      _operation('SearchResultsPage_SearchResults',
        '7f3580f6ac6cd8aa1424cff7c974a07143827d6fa36bba1b54318fe7f0b68dc5',{
      'query':text,'platform':'web','includeIsDJ':true,'requestID':_session(),
      'options':{'shouldSkipDiscoveryControl':false,
        'targets':cursor==null?null:[{'index':index,'cursor':cursor}]},
    });

  @override
  Future<AreaCatalog> openAreas() async {
    final version=_profileVersion,locale=_catalogLocale;
    final tags=<String,String>{};
    final names=_tagNames(locale);
    void check() {
      if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      if (locale!=_catalogLocale) throw const Failure(Problem.cancelled,'语言已切换，请重新刷新');
    }

    Future<AreaPage> read({String group='',String query='',String? cursor,Set<String> seen=const {}}) async {
      check();
      final search=query.isNotEmpty;
      final operation=search?_searchRequest(query,cursor,'GAME'):
          _operation('BrowsePage_AllDirectories',
            '2f67f71ba89f3c0ed26a141ec00da1defecb2303595f5cda4298169549783d9e',{
          'limit':group.isEmpty?60:30,'options':{'recommendationsContext':{'platform':'web'},
            'requestID':_session(),'sort':'VIEWER_COUNT','tags':<String>[if (group.isNotEmpty) group]},
          if (cursor!=null) 'cursor':cursor,
        });
      final Json response;
      try {
        response=await _gql(operation,locale:locale);
      } on Failure catch (error) {
        check();
        if (cursor!=null && identical(error,_viewerCheck)) {
          return const AreaPage((categories:{},groups:{}));
        }
        rethrow;
      }
      final catalogNames=await names;
      check();
      final result=response['searchFor'];
      if (search && (response.containsKey('searchFor') && result==null ||
          result is Map && result.containsKey('games') && result['games']==null)) {
        return const AreaPage((categories:{},groups:{}));
      }
      final data=search?_map(_map(result)['games']):_map(response['directoriesWithTags']);
      if (data['edges'] is! List) throw const Failure(Problem.malformed,'Twitch 列表数据异常');
      final rows=_rows(data['edges']);
      final entries=<String,String>{},pictures=<String,Uri>{};
      final ids=<String,String>{},slugs=<String,String>{};
      final groups=<String,Set<String>>{};
      for (final record in rows) {
        final item=_map(record[search?'item':'node']);
        if (item['slug'] is! String) continue;
        final slug=_str(item['slug']);
        if (!_slug.hasMatch(slug)) continue;
        // The public ID belongs to this game, never to its tag, cursor or
        // position. Keep conflicts marked through the end of this page.
        final number=_occurrenceNumber(item['id']);
        if (number.isNotEmpty && number.length<=24) {
          ids.update(slug,(old)=>old==number?old:'',ifAbsent:()=>number);
          slugs.update(number,(old)=>old==slug?old:'',ifAbsent:()=>slug);
        }
        final title=_firstLabel([item['displayName'],item['name']]);
        if (title.isEmpty || title.length>120) continue;
        entries.putIfAbsent(slug,()=>'全部 · '+title);
        _areaPicture(pictures,slug,item['avatarURL']);
        _areaPicture(pictures,slug,item['boxArtURL']);
        final labels=groups.putIfAbsent(slug,()=><String>{});
        for (final tag in _rows(item['tags']).take(32)) {
          if (tag['isLanguageTag']==true) continue;
          final id=_str(tag['id']),name=_genre(tag);
          if (name.isNotEmpty) {
            labels.add(name);
            if (_tagId.hasMatch(id)) tags.putIfAbsent(id,()=>name);
          }
          // S01: a game can carry a local label while the corresponding
          // menu tag needed an English fallback. Both are searchable.
          final menuName=catalogNames[id];
          if (menuName!=null && menuName.isNotEmpty) labels.add(menuName);
        }
        if (group.isNotEmpty && tags.containsKey(group)) labels.add(tags[group]!);
      }
      final next=search?_str(data['cursor']):_str(rows.lastOrNull?['cursor']);
      final more=rows.isNotEmpty && (search || _map(data['pageInfo'])['hasNextPage']==true) &&
          next.isNotEmpty && next.length<=4096 && !seen.contains(next) && seen.length<49;
      ids.removeWhere((slug,id)=>slug==id || !entries.containsKey(slug) || slugs[id]!=slug);
      return AreaPage((categories:AreaLabels(entries,pictures,gameIds:ids),groups:groups),
        next:more?()=>read(group:group,query:query,cursor:next,seen:{...seen,next}):null);
    }

    // Two requests on entry. Each additional genre or results page is
    // requested by its own reader, not by a background crawl.
    final first=await read();
    final labels=await names;
    check();
    for (final row in labels.entries) {
      if (row.value.isNotEmpty) tags[row.key]=row.value;
    }
    if (first.index.categories.isEmpty && first.next==null && tags.isEmpty) {
      throw const Failure(Problem.unavailable,'Twitch 暂未返回分区');
    }
    return AreaCatalog(first:first,tags:Map.unmodifiable(tags),
      byTag:(id) async {
        if (!tags.containsKey(id)) throw const Failure(Problem.malformed,'Twitch 分区编号无效');
        return read(group:id);
      },
      find:(input) async {
        final text=input.trim();
        if (!_searchWords(text,limit:512)) return const AreaPage((categories:{},groups:{}));
        return read(query:text);
      });
  }

  @override
  Future<List<Room>> area(String area,int page) {
    if (!_slug.hasMatch(area)) throw const Failure(Problem.malformed,'Twitch 分区编号无效');
    return _directoryRooms(area,page);
  }

  @override
  Set<Capability> get capabilities => {...super.capabilities,Capability.chat,Capability.categories};

  @override
  bool valid(String value) => TwitchLink.valid(value);
  @override
  String? pathId(Uri uri) => TwitchLink.parse(uri);

  // A missing profile picture or title must not invalidate an explicit
  // stream state. Never accept an error on the stream, identity or type.
  bool _optionalStatusField(Json user,List path) {
    if (path.isEmpty || path.length>3) return false;
    if (path.length==1) return const {'displayName','description','profileImageURL','lastBroadcast'}.contains(path.first);
    if (path.first=='lastBroadcast') {
      return path.length==2 && const {'id','title','startedAt'}.contains(path[1]);
    }
    if (path.first!='stream' || user['stream'] is! Json) return false;
    if (path.length==2) return const {'title','viewersCount','previewImageURL','game'}.contains(path[1]);
    return path[1]=='game' && const {'name','displayName','slug'}.contains(path[2]);
  }

  // A field error can materialize as an explicit null. Preserve an earlier
  // description only for that error and only after matching the owner in
  // _channel. A successful response can still clear the description.
  Json _statusProfile(Json user,bool missingDescription)=>missingDescription
      ?(Map<String,Object?>.of(user)..remove('description')):user;

  // A response can include an error for a single nested user field.
  // Keep every original array position, including failed rows. A null
  // stream at a failed index is not evidence that the channel is offline.
  List<Json?>? _partialUsers(Json data,List errors) {
    final users=data['users'];
    if (users is! List || users.length>20 || errors.length>256) return null;
    final omitted=<int>{};
    final missingDescriptions=<int>{};
    final invalidLogins=<String>{};
    for (final error in errors) {
      if (error is! Json) return null;
      final path=error['path'];
      if (path is! List || path.length<2 || path.first!='users') return null;
      final n=path[1];
      if (n is! int || n<0 || n>=users.length) return null;
      if (path.length<=5 && _optionalStatusField(_map(users[n]),path.sublist(2))) {
        if (path.length==3 && path.last=='description') missingDescriptions.add(n);
        continue;
      }
      omitted.add(n);
      final login=_str(_map(users[n])['login']).toLowerCase();
      if (login.isNotEmpty) invalidLogins.add(login);
    }
    return [for (final (i,row) in users.indexed)
      if (!omitted.contains(i) && row is Json &&
          !invalidLogins.contains(_str(row['login']).toLowerCase()))
        _statusProfile(row,missingDescriptions.contains(i))
      else null];
  }

  static const _viewerCheck=Failure(Problem.login,'Twitch 要求验证浏览器会话');

  Future<Json> _gql(Json operation,{String? locale,bool userBatch=false,bool userStatus=false,bool viewer=false}) async {
    // Public catalogue, bulk refresh and chat lookups remain independent
    // of the selected account. Only the playback operation needs a viewer.
    final source=http;
    final transport=!viewer && source is AccountContext?source.anonymous:source;
    if (transport is! JsonPoster) throw const Failure(Problem.unsupported,'缺少 GraphQL 请求支持');
    final String response;
    try {
      response = await (transport as JsonPoster).postJson(
        Uri.https('gql.twitch.tv','/gql'), operation, headers:{
          ...headers, 'Origin':'https://' + home, 'Device-ID':_device,
          if (locale!=null) 'Accept-Language':locale,
          'Client-ID':const String.fromEnvironment('TWITCH_CLIENT_ID',
              defaultValue:'kimne78kx3ncx6brgo4mv6wki5h1ko'),
        });
    } on Failure catch (error) {
      // Stop the whole group on an authentication failure. Retrying it
      // once per channel cannot yield a trustworthy offline conclusion.
      if (error.httpStatus==401) throw const Failure(Problem.login,'登录已过期',httpStatus:401);
      rethrow;
    }
    // A single public directory operation can arrive in a one-item batch
    // (DirectoryPage_Game). Never pick an arbitrary result from a batch.
    final decoded=jsonDecode(response);
    final body=_map(!viewer && decoded is List && decoded.length==1?decoded.single:decoded);
    final errors=body['errors'];
    if (body['data'] is! Json || errors!=null && (errors is! List || errors.isNotEmpty)) {
      if (_rows(body['errors']).any((e) => _str(e['message']).toLowerCase().contains('integrity'))) {
        throw _viewerCheck;
      }
      if (userBatch && errors is List && errors.isNotEmpty) {
        final partial=_partialUsers(_map(body['data']),errors);
        if (partial!=null) return {'users':partial};
      }
      if (userStatus && errors is List && errors.isNotEmpty && errors.length<=256) {
        final user=_map(_map(body['data'])['user']);
        var missingDescription=false;
        if (user.isNotEmpty && errors.every((error) {
          final path=_map(error)['path'];
          if (path is List && path.length==2 && path.last=='description') missingDescription=true;
          return path is List && path.length>=2 && path.length<=4 && path.first=='user' &&
              _optionalStatusField(user,path.sublist(1));
        })) return {'user':_statusProfile(user,missingDescription)};
      }
      throw const Failure(Problem.unavailable,'Twitch 未返回频道信息');
    }
    return _map(body['data']);
  }

  Json _operation(String name, String digest, Json variables) => {
    'operationName':name,'variables':variables,
    'extensions':{'persistedQuery':{'version':1,'sha256Hash':digest}},
  };

  Uri? _preview(Object? image) {
    final url=_webUrl(_str(image).replaceAll('{width}','640').replaceAll('{height}','360'));
    // Twitch reuses this path on every broadcast of the same channel.
    // Refresh only the plain live screenshot, never a profile or game image.
    if (url==null || url.host!='static-cdn.jtvnw.net' ||
        !url.path.startsWith('/previews-ttv/live_user_') || url.hasQuery) return url;
    return url.replace(query:'&t=${DateTime.now().millisecondsSinceEpoch~/1000}');
  }

  static LiveRoomFacts? _channelFacts(Room room) {
    final facts=room.facts;
    return facts!=null && facts.channel.toLowerCase()==room.id.value.toLowerCase()?facts:null;
  }

  Room? _channel(Json user,{bool search=false,Room? previous}) {
    if (user['login'] is! String) return null;
    final login = _str(user['login']).toLowerCase();
    if (!valid(login)) return null;
    // A search hit can identify a channel without saying whether it is
    // live. A premiere is explicitly inactive for live playback. Missing
    // fields and unfamiliar types still require an independent lookup.
    final hasStream=user.containsKey('stream');
    if (!search && !hasStream) return null;
    if (user['stream']!=null && (user['stream'] is! Map || _map(user['stream']).isEmpty)) return null;
    final stream = _map(user['stream']), last = _map(user['lastBroadcast']);
    final game = _map(stream['game']);
    final status = switch (_str(stream['type']).toLowerCase()) {
      'rerun' => Broadcast.replay,
      'live' => Broadcast.live,
      'premiere' => Broadcast.offline,
      _ => hasStream && stream.isEmpty ? Broadcast.offline : Broadcast.unknown,
    };
    final onAir=status==Broadcast.live || status==Broadcast.replay;
    final show=onAir?_occurrenceNumber(stream['id']):'';
    final lastShow=_occurrenceNumber(last['id']);
    final sameBroadcast=show.isNotEmpty && show==lastShow;
    final title=_firstLabel([stream['title'],_map(user['broadcastSettings'])['title'],
        if (!onAir || !last.containsKey('id') || sameBroadcast) last['title']]);
    final started=onAir?_time(stream['createdAt'])??(sameBroadcast?_time(last['startedAt']):null):null;
    // RoomId folds Twitch logins for equality, but local observations use
    // the exact stored spelling. Keep the old key and the facts in step.
    final key=RoomId(id,login);
    final channel=previous!=null && previous.id==key?previous:null;
    final roomId=channel?.id??key;
    final owner=_occurrenceNumber(user['id']);
    final known=channel==null?null:_channelFacts(channel);
    final sameOwner=owner.isNotEmpty && known?.anchorId==owner;
    return Room(roomId, name:_firstLabel([user['displayName'],login]), title:title,
      facts:LiveRoomFacts(channel:roomId.value,anchorId:owner,
        // S04 carries the follower count. S05 does not request it.
        followers:!user.containsKey('followers') && sameOwner
            ?known?.followers:Room.count(_map(user['followers'])['totalCount']),
        introduction:!user.containsKey('description') && sameOwner
            ?known?.introduction??'':_searchCut(_hostName(user['description'],''),2048)),
      userId:login,online:onAir?Room.count(stream['viewersCount']):null,avatar:_webUrl(user['profileImageURL']),
      link:roomId.publicPage,cover:onAir?_preview(stream['previewImageURL']):null,
      group:_firstLabel([game['displayName'],game['name']]),status:status,
      broadcastId:show,
      listingNotice:onAir && stream['restriction']!=null ? ListingNotice.restricted : null,
      areaId:_slug.hasMatch(_str(game['slug'])) ? _str(game['slug']) : '',
      started:started);
  }

  @override
  RoomQuery openDirectory({String? area}) {
    if (area!=null && !_slug.hasMatch(area)) throw const Failure(Problem.malformed,'Twitch 分区编号无效');
    return _directory('',area??'');
  }

  static const _channelPageLimit=150;
  @override
  RoomQuery openRoomSearch(String keyword) {
    final text=keyword.trim(),room=recognize(keyword);
    if (room!=null) return (page) async=>(rooms:page==1?[room]:<Room>[],more:false);
    if (!_searchWords(text,limit:512)) return (page) async=>_noHits;
    return _directory(text,'');
  }

  // The page-number API can be interleaved with a room search. Its CHANNEL
  // continuation belongs to this presenter search, even for the same words.
  String? _hostWord;
  RoomQuery? _hostPages;
  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async {
    if (page<1 || page>_channelPageLimit) return const [];
    final word=query.trim();
    if (page==1) {
      _hostWord=word;
      _hostPages=openHostSearch(word);
    }
    final read=_hostPages;
    if (read==null || _hostWord!=word) return const [];
    final batch=await read(page);
    if (!identical(read,_hostPages)) return const [];
    return batch.rooms.map(HostMatch.fromRoom).toList(growable:false);
  }

  List<String> _languageFilter() {
    final selected=<String>{};
    for (final value in languages?.call()??const <String>[]) {
      final name=value.trim().toLowerCase().replaceAll('-','_');
      if (broadcastLanguages.containsKey(name)) selected.add(name.toUpperCase());
    }
    return selected.toList()..sort();
  }

  RoomQuery _directory(String text,String area) {
    final locale=_catalogLocale;
    final selected=text.isEmpty?_languageFilter():const <String>[];
    final listed=<RoomId>{};
    void checkFilter() {
      if (locale!=_catalogLocale || text.isEmpty && selected.join(',')!=_languageFilter().join(',')) {
        throw const Failure(Problem.cancelled,'语言已切换，请重新刷新');
      }
    }
    final chunks=_roomCursor<String>(this,(_,cursor) async {
      try {
        final chunk=await _chunk(text,area,selected,cursor,locale);
        checkFilter();
        // Live rankings can move between requests. Keep the first position
        // and stop if a new cursor merely repeats the same channels.
        final rooms=[for (final room in chunk.rooms) if (listed.add(room.id)) room];
        final repeated=text.isEmpty && chunk.rooms.isNotEmpty && rooms.isEmpty;
        return (rooms:rooms,next:repeated?null:chunk.next);
      } on Failure catch (error) {
        // Preserve the usable first page when the service explicitly
        // declines a continuation. Transport errors keep their retry cursor.
        if (cursor!=null && identical(error,_viewerCheck)) return (rooms:const <Room>[],next:null);
        rethrow;
      }
    },limit:_channelPageLimit);
    final read=area.isEmpty?chunks:_gamePages(chunks);
    return (page) async {
      checkFilter();
      final result=await read(page);
      checkFilter();
      return result;
    };
  }

  // S02 may return 87 usable streams for a 100-row game request. Consume
  // that answer as 30, 30, 27 before following the game's next cursor.
  // A new reader or language selection owns a completely separate buffer.
  RoomQuery _gamePages(RoomQuery chunks) {
    RoomSearchPage? current;
    var chunk=0,offset=0;
    return _roomCursor<int>(this,(page,_) async {
      var batch=current;
      if (batch==null || offset>=batch.rooms.length) {
        batch=await chunks(chunk+1);
        current=batch;
        chunk++;
        offset=0;
      }
      final end=offset+30<batch.rooms.length?offset+30:batch.rooms.length;
      final rows=batch.rooms.sublist(offset,end);
      offset=end;
      final more=end<batch.rooms.length || batch.more;
      return (rooms:rows,next:more?page+1:null);
    },limit:_channelPageLimit);
  }

  Future<_RoomChunk<String>> _chunk(String text,String area,List<String> selected,String? cursor,String locale) async {
    final browse=text.isEmpty;
    final result = area.isNotEmpty ? await _gql(_operation('DirectoryPage_Game',
        '76cb069d835b8a02914c08dc42c421d0dafda8af5b113a3f19141824b901402f',{
      'imageWidth':50,'slug':area,'limit':100,'includeCostreaming':true,'sortTypeIsRecency':false,
      'options':{'sort':'VIEWER_COUNT','recommendationsContext':{'platform':'web'},
        'requestID':_session(),'freeformTags':null,'tags':<String>[],
        'broadcasterLanguages':selected,'systemFilters':<String>[]},
      if (cursor != null) 'cursor':cursor,
    }),locale:locale) : browse ? await _gql({
      'query':r'''query TopLive($after:Cursor, $languages:[Language!]) {
        streams(first:30,after:$after,options:{broadcasterLanguages:$languages}) {
          edges { cursor node { id title type createdAt viewersCount restriction {type} previewImageURL(width:640,height:360)
            broadcaster { id login displayName profileImageURL(width:150) }
            game { name displayName slug } } }
          pageInfo { hasNextPage }
        }
      }''',
      'variables':{'after':cursor,'languages':selected},
    },locale:locale) : await _gql(_searchRequest(text,cursor,'CHANNEL'),locale:locale);
    final game=_map(result['game']);
    if (area.isNotEmpty && result['game'] == null) throw const Failure(Problem.unavailable,'Twitch 分区已变化');
    if (area.isNotEmpty && game.containsKey('streams') && game['streams']==null) {
      return (rooms:const <Room>[],next:null);
    }
    final search=result['searchFor'];
    if (!browse && (result.containsKey('searchFor') && search==null ||
        search is Map && search['channels']==null)) {
      return (rooms:const <Room>[],next:null);
    }
    final feed = area.isNotEmpty ? _map(game['streams']) :
        browse ? _map(result['streams']) : _map(_map(search)['channels']);
    if (feed['edges'] is! List) throw const Failure(Problem.malformed,'Twitch 列表数据异常');
    final rows=_rows(feed['edges']);
    final info=_map(feed['pageInfo']);
    // Only directory and game connections put the continuation on an
    // edge. Search returns searchFor.channels.cursor for index CHANNEL.
    final next=browse?_firstLabel([rows.lastOrNull?['cursor'],info['endCursor']])
        :_str(feed['cursor']);
    final more=rows.isNotEmpty && next.isNotEmpty && next.length<=4096 &&
        next!=cursor && (!browse || info['hasNextPage']==true);
    final rooms = <Room>[];
    for (final edge in rows) {
      final stream = {..._map(edge['node'])};
      if (area.isNotEmpty && stream['game'] == null) {
        stream['game'] = {'slug':area,'displayName':game['displayName'],'name':game['name']};
      }
      final room=browse
          ? _channel({..._map(stream['broadcaster']),'stream':stream})
          : _channel(_map(edge['item']),search:true);
      if (room != null) rooms.add(room);
    }
    // An empty channel result ends the index even if the service echoes a
    // cursor. Filtering visible cards later must not affect a valid page.
    return (rooms:rooms,next:more && rooms.isNotEmpty?next:null);
  }

  @override
  Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  Future<List<Json?>> _users(List<String> logins) async {
    final result = await _gql({
      'query':r'''query Lookup($logins:[String!]!) {
        users(logins:$logins) {
          id login displayName description profileImageURL(width:150) lastBroadcast {id title startedAt}
          stream { id type title createdAt viewersCount restriction {type} previewImageURL(width:640,height:360)
            game {name displayName slug} }
        }
      }''',
      'variables':{'logins':logins},
    },userBatch:true,locale:_catalogLocale);
    final rows=result['users'];
    if (rows is! List || rows.length>20) return const [];
    return [for (final row in rows) if (row is Json) row else null];
  }

  // The single-channel operation is intentionally independent of users().
  // It is also the fallback for missing and conflicted batch entries.
  Future<Json> _user(RoomId key,{bool statusOnly=false}) async {
    if (key.source!=id || !valid(key.value)) throw const Failure(Problem.malformed,'Twitch 频道标识无效');
    final version=_profileVersion;
    final result=await _gql({
      'query':r'''query Channel($login:String!) {
        user(login:$login) {
          id login displayName description profileImageURL(width:150) lastBroadcast {id title startedAt}
          stream { id type title createdAt viewersCount restriction {type} previewImageURL(width:640,height:360)
            game {name displayName slug} }
        }
      }''',
      'variables':{'login':key.value.toLowerCase()},
    },userStatus:statusOnly,locale:_catalogLocale);
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    final user=_map(result['user']);
    if (_str(user['login']).toLowerCase()!=key.value.toLowerCase()) {
      throw const Failure(Problem.unavailable,'未找到 Twitch 频道');
    }
    return user;
  }

  // Let the first IRC connection reuse the public identity read by the
  // player. A later reconnect must check the current programme again.
  // No media URL, header or response body is retained here.
  final _recent=<RoomId,_TwitchPlayerHint>{};

  // A channel name can be reassigned. A saved numeric owner is separate
  // from the changing stream ID and must survive status and player checks.
  static Failure? _ownerFailure(Room previous,Json user) {
    final owner=_occurrenceNumber(_channelFacts(previous)?.anchorId);
    if (owner.isEmpty) return null;
    final current=_occurrenceNumber(user['id']);
    if (current.isEmpty) return const Failure(Problem.malformed,'未找到 Twitch 频道');
    return owner==current?null:const Failure(Problem.unavailable,'房间对应的主播已变化，请重新确认');
  }

  Future<({Room room,String owner})> _programme(RoomId id,{Room? expected}) async {
    final user=await _user(id);
    if (expected!=null) {
      final failure=_ownerFailure(expected,user);
      if (failure!=null) throw failure;
    }
    final room=_channel(user,previous:expected);
    if (expected==null) _checkPlayer(id,room);
    if (room==null || room.id!=id || room.status==Broadcast.unknown) {
      throw const Failure(Problem.unavailable,'未找到 Twitch 频道');
    }
    if (room.status==Broadcast.offline) throw const Failure(Problem.offline,'频道未开播');
    final restriction=_map(user['stream'])['restriction'];
    if (restriction!=null) {
      final type=_str(_map(restriction)['type']).toUpperCase();
      final account=http;
      if (!const {'SUB_ONLY_LIVE','SUBSCRIBER_ONLY','SUBSCRIBERS_ONLY'}.contains(type) ||
          account is! AccountContext || !await account.hasLogin()) {
        throw const Failure(Problem.login,'该节目需要观看资格');
      }
    }
    return (room:room,owner:_occurrenceNumber(user['id']));
  }

  _TwitchPlayerHint _beginPlayer(RoomId key,int version) {
    // The age starts with the channel read. A slow playlist from a previous
    // show can finish later, but it can only fill its own detached hint.
    _recent.remove(key);
    if (_recent.length>=32) _recent.remove(_recent.keys.first);
    final hint=_TwitchPlayerHint(version);
    _recent[key]=hint;
    return hint;
  }

  void _checkPlayer(RoomId key,Room? latest) {
    final entry=_recent[key];
    if (entry!=null && (latest==null || !latest.hasCurrentAudience ||
        latest.streamOccurrence!=entry.show || latest.facts?.anchorId!=entry.owner)) {
      _recent.remove(key);
    }
  }

  String? _takePlayer(ChatBroadcast expected) {
    final entry=_recent[expected.room];
    if (entry==null || entry.owner.isEmpty || entry.show.isEmpty ||
        entry.show!=expected.occurrence || entry.show.startsWith('rerun:')!=expected.replay ||
        expected.anchor.isNotEmpty && expected.anchor!=entry.owner ||
        entry.version!=_profileVersion || entry.age.elapsed>const Duration(seconds:15)) return null;
    _recent.remove(expected.room);
    return entry.owner;
  }

  @override
  Future<Map<RoomId,Room>> statusBatch(List<Room> rooms) async {
    final selected=<RoomId,Room>{};
    final conflicts=<RoomId>{};
    for (final room in rooms) {
      final key=room.id;
      if (key.source!=id || !valid(key.value) || conflicts.contains(key)) continue;
      final prior=selected[key];
      if (prior==null) {
        selected[key]=room;
      } else if ((_channelFacts(prior)?.anchorId??'')!=(_channelFacts(room)?.anchorId??'')) {
        // A single result keyed only by channel cannot validate two
        // different stored owners. Leave both to their individual checks.
        selected.remove(key);
        conflicts.add(key);
      }
    }
    if (selected.length < 2 || selected.length > 20) return {};
    final version=_profileVersion;
    final users = await _users(selected.keys.map((k) => k.value.toLowerCase()).toList());
    if (version!=_profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    return _mergeChannels(selected,users);
  }

  Map<RoomId,Room> _mergeChannels(Map<RoomId,Room> selected,List<Json?> users) {
    final result = <RoomId,Room>{};
    final seen = <RoomId>{};
    final requested=selected.keys.toList(growable:false);
    for (final (index,user) in users.indexed) {
      if (user==null) continue;
      final login = _str(user['login']).toLowerCase();
      if (!valid(login)) continue;
      final key = RoomId(id,login);
      final old = selected[key];
      if (old == null) continue;
      // Both the requested slot and the public name must agree. A second
      // row invalidates the first even when the duplicate is incomplete.
      if (!seen.add(key) || index>=requested.length || requested[index]!=key) {
        result.remove(key);
        continue;
      }
      if (_ownerFailure(old,user)!=null || !user.containsKey('stream') ||
          user['stream'] != null && user['stream'] is! Map) continue;
      final value = _channel(user,previous:old);
      if (value == null || value.status == Broadcast.unknown) continue;
      final onAir=value.status==Broadcast.live || value.status==Broadcast.replay;
      final streamId=_map(user['stream'])['id'];
      // S04 labels the broadcast with lastBroadcast.startedAt. The directory
      // and detail use stream.createdAt. Keep one clock for the same stream.
      final bothKnown=old.broadcastId.isNotEmpty && value.broadcastId.isNotEmpty;
      final continued=onAir && old.status==value.status &&
          (bothKnown?old.broadcastId==value.broadcastId:
              (streamId==null || value.broadcastId.isNotEmpty) &&
                  old.started!=null && old.started==value.started);
      // A partial batch must not erase a confirmed occurrence. Give the
      // individual read a chance to establish a restart. With neither an
      // ID, a start nor a state change, keep the existing observation.
      if (onAir && !continued && old.streamOccurrence.isNotEmpty && value.broadcastId.isEmpty &&
          (selected.length>1 || old.status==value.status && value.started==null)) continue;
      final avatar=value.avatar??old.avatar;
      final sameGame=continued && (value.areaId.isEmpty || value.areaId==old.areaId) &&
          (value.group.isEmpty || value.group==old.group);
      result[key] = Room(old.id,
        name: _firstLabel([user['displayName'],old.name,login]),
        title: (!onAir || continued) && value.title.isEmpty ? old.title : value.title,
        userId: value.userId,facts:value.facts,listingNotice:value.listingNotice,
        broadcastId:continued && value.broadcastId.isEmpty?_occurrenceNumber(old.broadcastId):value.broadcastId,
        avatar: avatar, cover: value.cover ?? (continued?old.cover:null) ?? avatar,
        group: sameGame && value.group.isEmpty ? old.group : value.group,
        areaId: sameGame && value.areaId.isEmpty ? old.areaId : value.areaId,
        link: value.link??old.link, status: value.status,
        online: onAir ? (value.online ?? (continued ? old.online : null)) : null,
        started: continued?old.started??value.started:onAir?value.started:null,
      );
    }
    for (final key in selected.keys) {
      _checkPlayer(key,result[key]);
    }
    return result;
  }
  @override
  Future<Room> status(Room room) async {
    final user=await _user(room.id,statusOnly:true);
    final failure=_ownerFailure(room,user);
    if (failure!=null) {
      _recent.remove(room.id);
      throw failure;
    }
    return _mergeChannels({room.id:room},[user])[room.id] ??
        (throw const Failure(Problem.unavailable,'未找到 Twitch 频道'));
  }

  @override
  Future<StreamInfo> detail(Room room) => resolveWith(room,'auto');

  @override
  Future<StreamInfo> resolveWith(Room room,String codec) =>
      variant(room,level:'',route:'',codec:codec);

  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,
      required String codec}) async {
    final login = room.id.value.toLowerCase();
    if (room.id.source!=id || !valid(login)) throw const Failure(Problem.malformed,'Twitch 频道标识无效');
    final generation=_profileVersion;
    final requested=switch(codec) {
      'h265'=>'h265,h264','av1'=>'av1,h264',_=>'h264',
    };
    final hint=_beginPlayer(room.id,generation);
    final programme=await _programme(room.id,expected:room);
    final current=programme.room;
    if (generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换，请重新打开直播间');
    final raw = await _gql(_operation('PlaybackAccessToken',
        'ed230aa1e33e07eebb8928504583da78a5173989fadfb1ac94be06a04f3cdbe9',{
      'login': login, 'isLive':true, 'playerType':'site', 'platform':'site',
      'isVod':false, 'vodID':'', 'isClip':false, 'clipID':'',
    }),viewer:true);
    if (generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换，请重新打开直播间');
    final grant = _map(raw['streamPlaybackAccessToken']);
    final token = _str(grant['value']), signature = _str(grant['signature']);
    final claims = _map(_jsonAt(token,0));
    if (token.isEmpty || signature.isEmpty || (claims['channel'] != null && claims['channel'] != login) ||
        _map(claims['authorization'])['forbidden'] == true ||
        current.listingNotice==ListingNotice.restricted &&
          (claims['channel']!=login || _map(claims['authorization'])['forbidden']!=false)) {
      throw const Failure(Problem.login,'该节目需要观看资格');
    }
    final uri = Uri.https('usher.ttvnw.net','/api/channel/hls/$login.m3u8',{
      'allow_source':'true','playlist_include_framerate':'true','player_backend':'mediaplayer',
      'platform':'web','play_session_id':_session(),'supported_codecs':requested,
      'p':_random.nextInt(10000000).toString(),'token':token,'sig':signature,
    });
    final master=Line(uri,quality:'自动',qualityId:'auto',label:'hls',formatId:'hls',
        headers:{...headers,'Origin':'https://' + home,'Referer':'https://$home/$login'});
    final choices=await _readRenditions(http,master,allowed:(u)=>
        u.scheme=='https' && !u.hasPort &&
        (u.host==uri.host || u.host.endsWith('.ttvnw.net') || u.host.endsWith('.twitchcdn.net') ||
          u.host.endsWith('.live-video.net')));
    if (generation!=_profileVersion) throw const Failure(Problem.cancelled,'账号已切换，请重新打开直播间');
    StreamInfo ready(StreamInfo info) {
      hint.owner=programme.owner;
      hint.show=current.streamOccurrence;
      return info;
    }
    if (choices.isEmpty) {
      // A native adaptive master may still work. It is not proof that
      // the user-selected rendition was returned.
      return ready(StreamInfo(current,[master],currentLevel:'auto',unratedFallback:true));
    }

    // An encoder may advertise several CDNs or codecs for the same viewing
    // quality. Keep one menu entry and distinct, ordered fallback lines.
    final order=<_HlsChoice,int>{for (final (i,row) in choices.indexed) row:i};
    choices.sort((a,b) {
      if (a.original!=b.original) return a.original?-1:1;
      if (a.audio!=b.audio) return a.audio?1:-1;
      if (a.height!=b.height) return b.height.compareTo(a.height);
      if (a.fps!=b.fps) return b.fps.compareTo(a.fps);
      if ((a.codec==codec)!=(b.codec==codec)) return a.codec==codec?-1:1;
      final rate=b.bps.compareTo(a.bps);
      return rate!=0?rate:order[a]!.compareTo(order[b]!);
    });
    final variants=<String,Set<(int,int)>>{};
    final rates=<String,Set<int>>{};
    for (final row in choices) {
      (variants[row.tier]??=<(int,int)>{}).add((row.height,row.fps));
      (rates[_renditionLabel(row)]??=<int>{}).add(row.fps);
    }
    final options=<String,List<Line>>{};
    for (final option in choices) {
      // Source and named groups can contain more than one frame rate.
      // Leave ordinary tier keys stable and split only a real collision.
      final split=variants[option.tier]!.length>1;
      final precise='${option.tier}:${option.height}:${option.fps}';
      final key=split?precise:option.tier;
      final base=_renditionLabel(option);
      final label=rates[base]!.length>1 && option.fps>0?'$base · ${option.fps} FPS':base;
      final name=options[key]?.first.quality??label;
      (options[key]??=[]).add(option.line(master,site:id,name:name,key:key,
          route:'twitch.hls',requested:codec=='auto'?'':codec,
          aliases:[
            [option.height,option.fps,option.bps,option.group].join(':'),
            if (option.original && option.resolution.isNotEmpty) option.resolution+'（原画）',
            if (option.height>0 && option.group.isNotEmpty && !option.original && !option.audio)
              'group.'+option.group,
            if (label!=option.label) option.label,
            if (split) option.tier,
            if (!split && (option.original || option.height==0)) precise,
          ]));
    }
    final fallback=choices.first.audio?'auto':options.keys.first;
    options['auto']=[master];
    final chosen=_matchQuality(options,level)??fallback;
    return ready(StreamInfo.renditions(current,options,chosen,current:()=>_profileVersion==generation));
  }

  static String _renditionLabel(_HlsChoice option)=>
      option.height==0 && option.videoName.isNotEmpty && !option.audio && !option.original
          ?option.videoName.toUpperCase():option.label;

  // Old Twitch selections contain height:fps:bandwidth:VIDEO. A re-open
  // often changes only bandwidth. Never infer a tier from bandwidth alone.
  static final _oldQuality=RegExp(r'^(\d{1,5}):(\d{1,3}):\d{1,10}:([a-z0-9_.-]{0,48})$');
  static final _frameTier=RegExp(r'^(?:video\.\d+\.\d+|(?:source|audio|group\.[a-z0-9_.-]+|bitrate\.\d+):\d+:\d+)$');
  static String? _matchQuality(Map<String,List<Line>> options,String raw) {
    final wanted=raw.trim();
    if (wanted.isEmpty || wanted.length>100) return null;
    if (options.containsKey(wanted)) return wanted;
    if (wanted=='自动') return 'auto';
    final previous=_oldQuality.firstMatch(wanted);
    final exact=<String>{},compatible=<String>{};
    for (final entry in options.entries) {
      if (entry.key=='auto') continue;
      for (final line in entry.value) {
        if (line.quality==wanted || line.qualityAliases.contains(wanted)) exact.add(entry.key);
        if (previous==null || previous[3]!.isEmpty && previous[1]=='0') continue;
        for (final alias in line.qualityAliases) {
          final current=_oldQuality.firstMatch(alias);
          if (current==null || previous[3]!=current[3]) continue;
          if (previous[1]==current[1] && previous[2]==current[2]) compatible.add(entry.key);
        }
      }
    }
    final matches=exact.isEmpty?compatible:exact;
    if (matches.length>1 || matches.isEmpty && (previous!=null || _frameTier.hasMatch(wanted))) {
      throw const Failure(Problem.unavailable,'原画质或线路已变化，请重新选择');
    }
    return matches.singleOrNull;
  }
}
