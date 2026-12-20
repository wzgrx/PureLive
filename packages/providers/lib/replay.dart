part of 'astra_providers.dart';

class ReplayArchive implements Source, ScopedReplayBatches, DouyuVideos, ScopedVideoDirectory, OnDemandSource, CreatorProfiles, VariantSource, MusicFolderIdentity {
  @override
  Future<String?> musicOwner() async {
    final viewer=biliClient;
    if (viewer is MusicFolderIdentity) return (viewer as MusicFolderIdentity).musicOwner();
    return null;
  }

  ReplayArchive(this.http,{this.publicVideos,this.biliClient,this.lossless,this.audioCache,JdLive? jd,Douyu? douyu})
      :_jd=jd??JdLive(http),_douyu=douyu??Douyu(http);
  final JdLive _jd;
  final Douyu _douyu;
  @override Future<MediaProfile> creatorProfile(String mid)=>_library.creatorProfile(mid);
  @override final SongCache? audioCache;
  final Transport? biliClient;
  final bool Function()? lossless;
  late final _library=_OnDemand(this);
  @override late final FilmLibrary films=_FilmLibrary(_library);
  @override int get viewerGeneration=>_library.generation;
  @override
  Future<MediaSlice> shelf(MediaSection page,{String argument='',String? cursor,UploadSort sort=UploadSort.recent}) =>
      _library.browse(page,argument,cursor,sort);
  @override
  Future<List<ExternalSong>> readPlaylist(PlaylistRef playlist,Uri endpoint) =>
      _MusicSources(http,endpoint).playlist(playlist);
  @override
  Future<List<LyricOption>> readLyrics(MusicService source,Uri endpoint,String title,String artist) =>
      _MusicSources(http,endpoint).lyrics(source,title,artist);
  final GuestVideos? publicVideos;
  late final _videoBrowser=_VideoBrowser(this);
  @override
  VideoDirectory openVideoDirectory()=>_VideoBrowser(this);
  @override
  Future<VideoBatch> videos(String site,String section,{String? cursor,bool refresh=false}) =>
      _videoBrowser.videos(site,section,cursor:cursor,refresh:refresh);
  final Transport http;
  @override
  String get id => 'replay';
  @override
  String get title => '直播回放';
  @override
  Set<Capability> get capabilities => const {
    Capability.replay,
    Capability.playback,
  };
  @override
  Set<String> get sites => const {'huya', 'douyu', 'bilibili', 'chzzk','soop','jdlive'};
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async =>
      const [];
  static const _web = {
    'huya': 'www.huya.com',
    'douyu': 'v.douyu.com',
    'bilibili': 'www.bilibili.com',
    'chzzk': 'chzzk.naver.com',
    'soop':'vod.sooplive.com',
  };
  Map<String, String> headers(String site) => {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36',
    'Referer': 'https://' + _web[site]! + '/',
  };
  Future<String> get(
    String site,
    String host,
    String path, [
    Map<String, String>? args,
  ]) => http.read(
    Uri.https(host, path, args),
    headers: headers(site),
    maxBytes: 8388608,
  );
  Future<Json> payload(
    String site,
    String host,
    String path, [
    Map<String, String>? args,
  ]) async {
    final body = _map(jsonDecode(await get(site, host, path, args)));
    final code = (site=='douyu'?body['error']??body['code']:
        site=='huya'?body['code']??body['status']:body['code'])?.toString();
    if (['-101', '-401', '401', '403'].contains(code))
      throw const Failure(Problem.login, '平台要求登录后再查看');
    if (['-412', '-352', '429'].contains(code))
      throw const Failure(Problem.throttled, '请求受限，请稍后再试');
    if (code != null && !['0', '200'].contains(code))
      throw const Failure(Problem.unavailable, '平台未返回回放');
    final info = body['data'] ?? body['content'];
    if (info is! Json) throw const Failure(Problem.malformed, '未识别回放信息');
    return info;
  }

  bool _valid(String site, String v) => switch (site) {
    'bilibili' => RegExp(r'^BV[0-9A-Za-z]{10}$').hasMatch(v),
    'douyu' => RegExp(r'^[a-zA-Z0-9]{1,64}$').hasMatch(v),
    'huya' || 'chzzk' || 'soop' => RegExp(r'^[1-9]\d{0,18}$').hasMatch(v),
    _ => false,
  };
  Room _item(
    String site,
    String code, {
    String? author,
    String? name,
    Uri? image,
    DateTime? date,
    String length = '',
    String creatorId = '',
    String episodeCid = '',
    bool fromArchive=false,
  }) => Room(
    RoomId(id, site + ':' + code),
    name: author?.isNotEmpty == true ? author! : site,
    title: name?.isNotEmpty == true ? name! : '直播回放',
    cover: image,
    started: date,
    group: length,
    userId: creatorId,
    episodeCid:episodeCid,
    fromArchive:fromArchive,
    status: Broadcast.replay,
  );
  @override
  Room? recognize(String input) {
    for (final uri in shareLinks(input,webOnly:true)) {
      if (uri.hasPort || uri.userInfo.isNotEmpty ||
          !const {'http','https'}.contains(uri.scheme)) continue;
      final target=publicVideoTarget(uri);
      if (target!=null) {
        final name=videoSites[target.site]!;
        return VideoListing(target.site,target.id,title:name+' · '+target.id).media;
      }
      final segments=uri.pathSegments;
      final parts=segments.lastOrNull==''?segments.sublist(0,segments.length-1):segments;
      if (parts.length < 2) continue;
      if (const {'www.bilibili.com','m.bilibili.com','bilibili.com'}.contains(uri.host) &&
          parts.length==3 && parts[0]=='bangumi' && parts[1]=='play' &&
          RegExp(r'^ep[1-9]\d{0,19}$').hasMatch(parts[2])) {
        return _item('episode',parts[2].substring(2),name:'影视剧集');
      }
      if (uri.host == 'vod.sooplive.com' && uri.scheme == 'https' &&
          (parts.length == 2 && parts.first == 'player' ||
          parts.length == 3 && parts.first == 'PLAYER' && parts[1] == 'STATION') && _valid('soop',parts.last)) {
        return _item('soop',parts.last);
      }
      final site = switch (uri.host) {
        'v.douyu.com' when parts.first=='show' && parts.length==2 => 'douyu',
        'chzzk.naver.com' when parts.length==2 && parts.first=='video' => 'chzzk',
        'www.bilibili.com' ||
        'bilibili.com' ||
        'm.bilibili.com' when parts.length==2 && parts.first == 'video' => 'bilibili',
        'www.huya.com' || 'huya.com'
            when parts.first == 'video' &&
                parts[1] == 'play' &&
                parts.length == 3 && RegExp(r'^[1-9]\d{0,18}(?:\.html)?$').hasMatch(parts[2]) =>
          'huya',
        _ => '',
      };
      if (site.isEmpty) continue;
      final code = site == 'huya' ? parts[2].split('.').first : parts[1];
      if (_valid(site, code)) {
        if (site=='bilibili') {
          final values=uri.queryParametersAll['p'];
          if (values!=null) {
            if (values.length!=1 || !RegExp(r'^[1-9]\d{0,4}$').hasMatch(values.single)) continue;
            final page=int.parse(values.single);
            if (page>10000) continue;
            if (page>1) return _item(site,code+'~p'+values.single);
          }
        }
        return _item(site,code);
      }
    }
    return null;
  }

  Future<FrameIndex?> _frames(String video,String cid,int baseMs) async {
    if (!_valid('bilibili',video) || !RegExp(r'^[1-9]\d{0,19}$').hasMatch(cid)) return null;
    final result = await payload('bilibili','api.bilibili.com','/x/player/videoshot',
       {'bvid':video,'cid':cid,'index':'1'}).timeout(const Duration(seconds:5));
    if (result['cid']!=null && result['cid'].toString()!=cid ||
        result['bvid']!=null && result['bvid']!=video) return null;
    final raw = result['image'],seconds = result['index'];
    int dimension(Object? value) => value is num && value.isFinite &&
        value>=1 && value<=8192 && value==value.truncate() ? value.toInt() : 0;
    final cols=dimension(result['img_x_len']),rows=dimension(result['img_y_len']);
    final w=dimension(result['img_x_size']),h=dimension(result['img_y_size']);
    if (raw is! List || raw.isEmpty || raw.length > 128 || seconds is! List || seconds.length < 2 ||
        seconds.length > 20001 || seconds.first != 0 || cols < 1 || rows < 1 || w < 1 || h < 1 ||
        w > 1024 || h > 1024 || cols > 50 || rows > 50 || cols*w > 8192 || rows*h > 8192 ||
        cols*w*rows*h > 16777216 || seconds.length-1 > raw.length*cols*rows) return null;
    final images = <Uri>[], clock = <int>[];
    for (final path in raw) {
      if (path is! String || path.length>4096) return null;
      final uri = _webUrl(path);
      if (uri == null || !uri.host.endsWith('.hdslb.com') && !uri.host.endsWith('.bilibili.com') ||
          uri.userInfo.isNotEmpty || uri.hasPort || uri.hasFragment) return null;
      images.add(uri.replace(scheme:'https'));
    }
    for (final t in seconds.skip(1)) {
      if (t is! int || t < 0 || t > 604800) return null;
      final position = t*1000 - baseMs;
      if (clock.isNotEmpty && clock.last > position) return null;
      clock.add(position);
    }
    final context=Map<String,String>.unmodifiable(headers('bilibili'));
    final source=http is AccountContext?(http as AccountContext).anonymous:http;
    if (source is! PublicBytes) return null;
    final reader=source as PublicBytes;
    // Keep a single short-lived result per part. A pointer leaving and
    // re-entering the track should not download the same public sheet twice.
    ({Uri url,Future<Uint8List> bytes})? last;
    Timer? expiry;
    Future<Uint8List> sheet(Uri url) {
      if (!images.contains(url)) throw const Failure(Problem.malformed,'分镜地址与当前分段不符');
      final recent=last;
      if (recent!=null && recent.url==url) return recent.bytes;
      expiry?.cancel();
      final bytes=reader.readPublicBytes(url,headers:context,maxBytes:8388608);
      last=(url:url,bytes:bytes);
      void forget() {
        if (identical(last?.bytes,bytes)) last=null;
      }
      unawaited(bytes.then<void>((_) {
        if (identical(last?.bytes,bytes)) expiry=Timer(const Duration(seconds:5),forget);
      },onError:(Object _,StackTrace __)=>forget()));
      return bytes;
    }
    return FrameIndex(List.unmodifiable(images),List.unmodifiable(clock),cols,rows,w,h,context,
        readSheet:sheet);
  }

  final _dyGroups=_DouyuSessions();

  Future<List<Room>> _douyuParts(Room current,String video,String uid) async {
    if (!_DouyuDirectory._authorKey.hasMatch(uid)) return [current];
    final cached=_dyGroups.lookup(uid,current);
    if (cached!=null) return cached;
    final result=await payload('douyu','v.douyu.com','/wgapi/vod/center/getShowReplayList',
        {'vid':video,'up_id':uid}).timeout(const Duration(seconds:7));
    final clips=_matchingSession(result,current,uid);
    _dyGroups.remember(uid,clips);
    return clips;
  }

  final _accounts = <RoomId, String>{};
  final _chosenPlaylists=<String,String>{};
  int? _playlistViewer;
  Future<String> identity(Room room) async {
    final site = room.id.source, slug = room.id.value;
    if (site=='douyu') return _douyuAuthor(room);
    if (site=='soop') {
      final station=_ReplayCollections._soopStation(slug);
      if (station.isNotEmpty) return station;
      throw const Failure(Problem.malformed,'未取得主播的回放标识');
    }
    if (site=='chzzk') {
      final channel=slug.toLowerCase();
      if (_ChzzkRecordings._channel.hasMatch(channel)) return channel;
      throw const Failure(Problem.malformed,'未取得主播的回放标识');
    }
    String uid=site=='huya' && !_HuyaReplays._numeric.hasMatch(room.userId)?'':room.userId;
    // A recycled vanity number must not remain pinned to a previous owner.
    // ReplayShelf already retains the resolved UID for the whole page chain.
    if (uid.isEmpty && site!='huya' && _accounts.containsKey(room.id)) return _accounts[room.id]!;
    if (uid.isEmpty && !RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(slug))
      throw const Failure(Problem.malformed, '请先选择主播');
    if (uid.isEmpty) {
      switch (site) {
        case 'bilibili':
          uid = _str(
            (await payload(
              site,
              'api.live.bilibili.com',
              '/room/v1/Room/room_init',
              {'id': slug},
            ))['uid'],
          );
        case 'huya':
          final body = _map(
            jsonDecode(
              await get(site, 'mp.huya.com', '/cache.php', {
                'm': 'Live',
                'do': 'profileRoom',
                'roomid': slug,
              }),
            ),
          );
          final data=_map(body['data']);
          uid=Huya._presenterId(_map(data['profileInfo']),_map(data['liveData']));
      }
    }
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(uid))
      throw const Failure(Problem.unavailable, '未取得主播的回放标识');
    if (site=='huya' || room.userId.isNotEmpty) return uid;
    if (_accounts.length >= 100) _accounts.remove(_accounts.keys.first);
    return _accounts[room.id] = uid;
  }

  @override
  Future<ReplayBatch> douyuVideos(DouyuListing request,int page)=>_dyBrowse(request,page);

  @override
  Room? replayCreator(String site,String address)=>site=='jdlive'
      ?_jd._archiveAddress(address):_creatorFromAddress(site,address);

  @override
  Future<ReplayShelf> replayShelf(Room creator,{bool Function()? current}) async {
    final site=creator.id.source;
    if (!sites.contains(site)) throw const Failure(Problem.unsupported,'平台暂无回放');
    if (site=='jdlive') {
      final shelf=await _jd._replayOwner(creator,current);
      if (current!=null && !current()) throw const Failure(Problem.cancelled,'回放目录已关闭');
      return shelf;
    }
    final uid=await identity(creator);
    if (current!=null && !current()) throw const Failure(Problem.cancelled,'回放目录已关闭');
    if (site=='bilibili') return _biliShelf(creator,uid,current);
    return ReplayShelf(creator,uid);
  }

  @override
  Future<List<Room>> archives(Room room, int page) async {
    if (page<1 || page>10000) throw const Failure(Problem.malformed,'回放页码无效');
    // JD's shop response has no continuation. Avoid looking up the
    // broadcast's owner again just to learn that the next page is empty.
    if (room.id.source=='jdlive' && page>1) return const [];
    final shelf=await replayShelf(room);
    final items=(await replayBatch(shelf,page,collection:shelf.initial)).items;
    if (room.id.source!='bilibili' || items.length<2) return items;
    // This legacy entry point bypasses ArchiveCatalog's date ordering.
    final ordered=items.indexed.toList()..sort((a,b) {
      final left=a.$2.started?.millisecondsSinceEpoch??0;
      final right=b.$2.started?.millisecondsSinceEpoch??0;
      return left==right?a.$1.compareTo(b.$1):right.compareTo(left);
    });
    return ordered.map((row)=>row.$2).toList(growable:false);
  }

  // A sparse or moderated page may be empty even with more pages
  // advertised. Without an explicit total only a full raw page advances.
  static bool _nextPage(int page,int size,int count,Object? total) {
    final n=int.tryParse(_str(total));
    return n!=null && n>0?page*size<n:count>=size;
  }

  @override
  Future<ReplayBatch> replayBatch(ReplayShelf shelf,int page,
      {ReplayCollection? collection,bool Function()? current}) async {
    void ensureVisit() {
      if (current?.call()==false) throw const Failure(Problem.cancelled,'回放目录已关闭');
      if (shelf.creator.id.source=='bilibili' && shelf.revision!=viewerGeneration) {
        throw const Failure(Problem.cancelled,'账号或合集已更换，请刷新');
      }
    }
    ensureVisit();
    final room=shelf.creator;
    final uid=shelf.uid;
    final site=room.id.source;
    if (!sites.contains(site) || page<1 || page>10000 ||
        !RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(uid)) {
      throw const Failure(Problem.unsupported,'平台暂无回放');
    }
    // JD has one stable ID per programme, shared by live and archived
    // playback. Keep its native room ID for history, sharing and resume.
    if (site=='jdlive') return _jd._recordings(shelf,page,current:current);
    bool more=false;
    bool hasNext(int size,int count,Object? total)=>_nextPage(page,size,count,total);
    final list = <String, Room>{};
    void put(
      Object? code,
      Object? title,
      Object? image,
      Object? date,
      Object? duration, {
      Object? author,
    }) {
      final value = _str(code);
      if (!_valid(site,value) || list.containsKey(value)) return;
      String durationText(Object? raw) {
        final chunks = _str(raw).split(':');
        if (chunks.length > 3) return '';
        int n = 0;
        for (final piece in chunks) {
          final value = double.tryParse(piece);
          if (value == null || !value.isFinite || value < 0 || value > 31536000)
            return '';
          n = n * 60 + value.floor();
        }
        return n > 0
            ? [
                if (n >= 3600) n ~/ 3600,
                n ~/ 60 % 60,
                n % 60,
              ].map((v) => v.toString().padLeft(2, '0')).join(':')
            : '';
      }

      final length =
          (duration is List ? duration : [duration])
              .map(durationText)
              .where((s) => s.isNotEmpty)
              .firstOrNull ??
          '';
      final when=switch(site) {
        'soop'=>Soop._started(date)??_time(date),
        'bilibili'=>_ReplayCollections._biliDate(date),
        _=>_time(date),
      };
      list[value] = _item(
        site,
        value,
        creatorId:uid,fromArchive:true,
        name: _str(title),
        author: _firstLabel([author,room.name]),
        image: _webUrl(image),
        date: when,
        length: length,
      );
    }

    switch (site) {
      case 'huya':
        final html = await get(site, 'www.huya.com', '/video/u/' + uid, {
          'tabName': 'live',
          'pageIndex': page.toString(),
        });
        final envelope=_HuyaReplays._archivePage(html);
        final entries=(_map(envelope['videoDataList'])['value'] as List);
        more=hasNext(10,entries.length,envelope['total']);
        for (final e in _rows(entries)) {
          final v = _map(e['videoData']),
              creator = _map(v['userInfo']),
              cover = _map(v['covers']);
          if (creator['uid']!=null && _str(creator['uid'])!=uid) continue;
          final title=_htmlChatText(v['videoTitle']);
          if (title.isEmpty) continue;
          put(
            v['vid'],
            title,
            cover['cover320'] ?? cover['cover'],
            e['date'],
            _HuyaReplays._duration(v['duration']),
            author: _htmlChatText(creator['userNick']),
          );
        }
      case 'douyu':
        final content = await payload(
          site,
          'v.douyu.com',
          '/wgapi/vod/center/authorShowVideoList',
          {'up_id': uid, 'page': page.toString(), 'limit': '10'},
        );
        final sessions=content['list'];
        if (sessions is! List || sessions.length>100) {
          throw const Failure(Problem.malformed,'斗鱼回放列表结构变化');
        }
        // The total counts sessions, not the individual videos they contain.
        more=hasNext(10,sessions.length,content['count']);
        final groups=<({String show,List<Room> clips})>[];
        final ambiguous=<RoomId>{};
        for (final session in sessions.whereType<Json>()) {
          final clips=_sessionClips(session,uid,room.name);
          if (clips.isEmpty) continue;
          for (final item in clips) {
            final key=item.id.value.substring('douyu:'.length);
            if (list.containsKey(key)) ambiguous.add(item.id);
            list.putIfAbsent(key,()=>item);
          }
          final show=_str(session['show_id']);
          groups.add((show:_ReplayCollections._positive.hasMatch(show)?show:'',clips:clips));
        }
        for (final group in groups) {
          _dyGroups.remember(uid,group.clips,show:group.show,ambiguous:ambiguous);
        }
      case 'bilibili':
        final choice=collection??shelf.initial;
        if (choice==null) return (items:const <Room>[],more:false);
        final pack=await _biliPage(shelf,choice,page);
        ensureVisit();
        final videos=pack['archives'] as List;
        more=hasNext(20,videos.length,_map(pack['page'])['total']);
        for (final row in videos.whereType<Json>()) {
          final author=_map(row['owner']);
          final owner=_str(author['mid']??row['mid']);
          final title=_library.label(row['title']);
          if (title.isEmpty || owner.isNotEmpty && owner!=uid) continue;
          final nickname=_str(author['name']??row['author']);
          put(row['bvid'],title,row['pic']??row['cover'],row['pubdate'],row['duration'],
              author:nickname.isEmpty?room.name:nickname);
        }
      case 'soop':
        final response = _map(jsonDecode(await get(site,'chapi.sooplive.com','/api/' + uid + '/vods/review',{
          'page':page.toString(),'per_page':'20','orderby':'reg_date',
        })));
        final meta = _map(response['meta']);
        final entries=response['data'];
        final last=int.tryParse(_str(meta['last_page']));
        if (_number(meta['current_page'])!=page || entries is! List || entries.length>100 ||
            last==null || last<0) {
          throw const Failure(Problem.malformed,'SOOP 回放目录格式有变化');
        }
        more=page<last;
        for (final row in entries.whereType<Json>()) {
          final data=row['ucc'];
          final title=_htmlChatText(row['title_name']);
          if (_str(row['user_id']).toLowerCase()!=uid.toLowerCase() || data is! Json ||
              title.isEmpty || title.length>4096) continue;
          put(row['title_no'],title,data['thumb'],row['reg_date'],
              _number(data['total_file_duration']) ~/ 1000,author:_htmlChatText(row['user_nick']));
        }
      case 'chzzk':
        final info = await payload(
          site,
          'api.chzzk.naver.com',
          '/service/v1/channels/' + uid + '/videos',
          {
            'size': '20',
            'page': (page - 1).toString(),
            'videoType': 'REPLAY',
            'sortType': 'LATEST',
          },
        );
        final items=info['data'];
        final pages=int.tryParse(_str(info['totalPages']));
        if (items is! List || items.length>100 ||
            int.tryParse(_str(info['page']))!=page-1 ||
            pages==null || pages<0) {
          throw const Failure(Problem.malformed,'CHZZK 回放页码不匹配');
        }
        more=page<pages;
        for (final v in items.whereType<Json>()) {
          final channel=_map(v['channel']);
          if (!_ChzzkRecordings._published(v) || channel['channelId']!=uid) continue;
          put(
            v['videoNo'],
            v['videoTitle'],
            v['thumbnailImageUrl'],
            v['publishDateAt'],
            v['duration'],
            author:_firstLabel([channel['channelName'],room.name]),
          );
        }
    }
    ensureVisit();
    return (items:list.values.toList(growable:false),more:more && page<10000);
  }

  static String _partLength(int seconds) {
    if (seconds<=0 || seconds>31536000) return '';
    return [if(seconds>=3600) seconds~/3600,seconds~/60%60,seconds%60]
        .map((v)=>v.toString().padLeft(2,'0')).join(':');
  }

  Future<StreamInfo> _soopRecording(Room room,String identifier,{String? requested}) async {
    final match = RegExp(r'^([1-9]\d{0,18})(?:~f([1-9]\d{0,5}))?$').firstMatch(identifier);
    if (match == null) throw const Failure(Problem.malformed,'无效的 SOOP 回放编号');
    final key = match[1]!,part = int.tryParse(match[2] ?? '');
    final request = {...headers('soop'),'Referer':'https://vod.sooplive.com/player/' + key};
    final reply = _map(jsonDecode(await http.read(Uri.https('api.m.sooplive.com','/station/video/a/view'),
      form:{'nTitleNo':key,'nApiLevel':'10'},headers:request)));
    final data = _map(reply['data']);
    if (_number(data['code']) == -6221 || _number(data['code']) == -6205) {
      throw const Failure(Problem.unavailable,'该回放已移除或非公开');
    }
    bool restricted(Object? value)=>value==true || value==1 ||
        value is String && const {'1','y','true'}.contains(value.trim().toLowerCase());
    if (restricted(data['is_paid']) || restricted(data['is_ppv']) || data['adult_status'] == 'notLogin') {
      throw const Failure(Problem.login,'该回放需通过平台验证');
    }
    final all=data['files'];
    if (_number(reply['result']) != 1 || _str(data['title_no']) != key ||
        all is! List || all.length>500) {
      throw const Failure(Problem.malformed,'SOOP 回放信息不匹配');
    }
    final author=_str(data['bj_id']);
    if (author.isNotEmpty && room.userId.isNotEmpty &&
        author.toLowerCase()!=room.userId.toLowerCase()) {
      throw const Failure(Problem.unavailable,'回放作者已变化，请重新打开');
    }
    final host=_ReplayCollections._soopStation(author.isEmpty?room.userId:author);
    final date=Soop._started(data['write_tm'])??room.started;
    final image=_webUrl(data['thumb'])??room.cover;
    final parts=<int,Map<String,List<Line>>>{};
    final durations=<int,String>{};
    for (final file in all.whereType<Json>()) {
      final order = _number(file['file_order']);
      if (order < 1 || order > 100000 || parts.containsKey(order) || restricted(file['hide'])) continue;
      final urls=<Uri>{};
      final tiers=<String,List<Line>>{};
      void include(Object? raw,String label,String tier) {
        final url = _webUrl(raw);
        if (url==null || url.scheme!='https' || url.hasPort || url.hasFragment || url.userInfo.isNotEmpty ||
            url.toString().length>8192 || tier.isEmpty || tier.length>64 ||
            RegExp(r'[\x00-\x1f\x7f]').hasMatch(tier+label) ||
            !const ['sooplive.com','sooplive.co.kr','afreecatv.com'].any((d) => url.host == d || url.host.endsWith('.' + d))) return;
        if (!urls.add(url)) return;
        final path=url.path.toLowerCase();
        final format=path.endsWith('.m3u8')?'hls':path.endsWith('.mp4')?'mp4':null;
        tiers.putIfAbsent(tier,()=>[]).add(Line(url,quality:tier=='original'?'原画':label,
            headers:request,qualityId:tier,formatId:format,label:format??''));
      }
      final offered=file['quality_info'];
      if (offered is List && offered.length<=32) {
        for (final q in offered.whereType<Json>()) {
          if (restricted(q['hide']) || restricted(q['is_paid']) || restricted(q['is_ppv'])) continue;
          final label=_htmlChatText(q['label']),code=_str(q['name']);
          if (label.isNotEmpty && label.length<=64) include(q['file'],label,code);
        }
      }
      if (tiers.isEmpty) include(file['file'],'原画','source');
      if (tiers.isNotEmpty) {
        parts[order]=tiers;
        durations[order]=_partLength(_number(file['duration'])~/1000);
      }
    }
    if (parts.isEmpty || part != null && !parts.containsKey(part)) {
      throw const Failure(Problem.unavailable,'SOOP 暂无此分段的公开播放地址');
    }
    final order = parts.keys.toList()..sort();
    final title=_firstLabel([_htmlChatText(data['title']),
        room.title.replaceFirst(RegExp(r' · 第 [0-9]+ 段$'),'')]);
    final choices = [
      for (final n in order) _item('soop',key + '~f' + n.toString(),creatorId:host,
        author:_firstLabel([_htmlChatText(data['writer_nick']),room.name]),image:image,date:date,
        fromArchive:room.fromArchive,length:durations[n]??'',
        name:title + (order.length > 1 ? ' · 第 ' + n.toString() + ' 段' : '')),
    ];
    // A disappeared implicit bookmark may fall back. An explicitly chosen
    // file must never silently open a different part.
    final preferred=int.tryParse(room.archivePart);
    final selected=part??(preferred!=null && parts.containsKey(preferred)?preferred:order.first);
    final options=parts[selected]!;
    final initial=requested??(options.containsKey('original')?'original':options.keys.first);
    if (!options.containsKey(initial)) {
      throw const Failure(Problem.unavailable,'所选画质已变化，请重新选择画质');
    }
    return StreamInfo.renditions(choices[order.indexOf(selected)],options,initial,
        episodes:choices.length>1?() async=>choices:null,replayFallback:true);
  }

  @override
  Future<StreamInfo> resolve(Room room)=>_resolve(room);

  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,required String codec}) {
    if (level.isEmpty) return resolve(room);
    if (room.id.value.startsWith('youtube:')) {
      if (level!='hls:auto' && !RegExp(r'^[1-9]\d{0,5}$').hasMatch(level)) {
        throw const Failure(Problem.unsupported,'此视频未提供可切换的画质');
      }
      return _resolve(room,requested:level);
    }
    if (room.id.value.startsWith('douyu:')) {
      if (!_DouyuRecordings._qualityId.hasMatch(level)) {
        throw const Failure(Problem.unsupported,'此视频未提供可切换的画质');
      }
      return _resolve(room,requested:level);
    }
    if (room.id.value.startsWith('huya:') || room.id.value.startsWith('chzzk:') ||
        room.id.value.startsWith('soop:')) {
      return _resolve(room,requested:level);
    }
    if (!RegExp(r'^[1-9]\d{0,3}$').hasMatch(level) ||
        !(room.id.value.startsWith('bilibili:') || room.id.value.startsWith('episode:'))) {
      throw const Failure(Problem.unsupported,'此视频未提供可切换的画质');
    }
    return _resolve(room,requested:level);
  }

  Future<StreamInfo> _resolve(Room room,{String? requested}) async {
    final parts = room.id.value.split(':');
    if (parts.length==2 && parts.first=='episode') return _library.episode(room,parts.last,requested:requested);
    if (parts.length==2 && parts.first=='music') return _library.music(room);
    if (parts.length==2 && const {'tiktok','instagram','xiaohongshu','douyin','kuaishou','kwai','youtube'}.contains(parts.first)) {
      return _watchVideo(room,parts.first,parts.last,requested:requested);
    }
    final match = RegExp(r'^([A-Za-z0-9]+)(?:~p([1-9]\d{0,4}))?(?:~s([1-9]\d{0,3}))?$').firstMatch(parts.last);
    if (parts.length==2 && parts.first=='soop') {
      if (requested!=null && (requested.isEmpty || requested.length>64)) {
        throw const Failure(Problem.unsupported,'此视频未提供可切换的画质');
      }
      return _soopRecording(room,parts.last,requested:requested);
    }
    if (parts.length != 2 || match == null || !_valid(parts.first,match[1]!) ||
        parts.first != 'bilibili' && match[0] != match[1]) {
      throw const Failure(Problem.malformed,'回放标识有误');
    }
    final site = parts.first, video = match[1]!;
    var pageNo = int.parse(match[2] ?? '1'),segmentNo = int.parse(match[3] ?? '1');
    switch (site) {
      case 'huya':
        return _huyaRecording(room,video,requested);
      case 'bilibili':
        final revision=viewerGeneration;
        final info=await _library.detail(video);
        final owner=_map(info['owner']);
        final uid=_str(owner['mid']);
        if (room.fromArchive && room.userId.isNotEmpty && _OnDemand._id.hasMatch(uid) && uid!=room.userId) {
          throw const Failure(Problem.unavailable,'回放作者已变化，请重新打开');
        }
        final pages=_ReplayCollections._biliParts(info);
        final resume=room.videoResume;
        final selected=room.episodeCid;
        if (resume!=null && (resume.series!=video || resume.season || !_OnDemand._id.hasMatch(resume.cid) ||
            selected.isNotEmpty && selected!=resume.cid)) {
          throw const Failure(Problem.unavailable,'上次观看的分集已变化，请重新选择');
        }
        final requiredCid=resume?.cid??selected;
        final hint=requiredCid.isNotEmpty?requiredCid:
            pageNo==1 && segmentNo==1?room.archivePart:'';
        if (hint.isNotEmpty) {
          final found=pages.entries.where((e)=>e.value.cid==hint).take(2).toList();
          if (found.length==1) {
            pageNo=found.single.key;
          } else if (requiredCid.isNotEmpty &&
              (resume!=null || selected.isEmpty || pages[pageNo]?.cid!=selected)) {
            // Only a fresh, explicit selection with both page and CID
            // intact can disambiguate an upload that reuses a file.
            throw Failure(Problem.unavailable,resume!=null?'上次观看的分集已变化，请重新选择':'该分集已下架或编号已变更');
          }
        }
        final page=pages[pageNo];
        if (page==null) {
          throw const Failure(Problem.unavailable,'该分集已下架或编号已变更');
        }
        final cid=page.cid;
        // A legacy segment number refers to the old progressive response.
        final media=await _library._videoMedia(viewer:revision,cid:cid,video:video,
            requested:requested,progressive:match[3]!=null);
        final player=media.player,files=media.files;
        if (resume!=null) segmentNo=_resumeFile(resume,files);
        if (segmentNo<1 || segmentNo>files.length || files.length>1000) {
          throw const Failure(Problem.unavailable,'未找到对应视频分段');
        }
        final series=<Room>[],contents=<RoomId,String>{};
        Room? current;
        final name=_firstLabel([_library.label(owner['name']),room.name]);
        final creator=_OnDemand._id.hasMatch(uid)?uid:room.userId;
        final cover=room.cover??_webUrl(info['pic']??info['cover']);
        final published=room.started??_ReplayCollections._biliDate(info['pubdate']);
        final numbers=pages.keys.toList()..sort();
        for (final number in numbers) {
          final part=pages[number]!;
          final row=part.data;
          final suffix=number==1?'':'~p'+number.toString();
          final clip=_item('bilibili',video+suffix,
              name:pages.length<=1?_firstLabel([info['title'],room.title,row['part']]):
                  _firstLabel([row['part'],info['title'],room.title]),
              author:name,creatorId:creator,fromArchive:room.fromArchive,
              episodeCid:part.cid,length:_partLength(_number(row['duration'])),
              image:cover,date:published);
          contents[clip.id]=part.cid;
          series.add(clip);
          if (number==pageNo) current=clip;
        }
        if (current==null) throw const Failure(Problem.unavailable,'暂时找不到原视频分集，请重新选择');
        return _library._partStream(item:current,viewer:revision,metadata:info,player:player,
            cid:cid,files:files,file:segmentNo,page:pageNo,episodes:series,contents:contents,
            requested:requested,video:video,tracks:media.tracks);
      case 'chzzk':
        return _chzzkRecording(room,video,requested);
      case 'douyu':
        final body = await get(site, 'v.douyu.com', '/show/' + video);
        final dataAt = body.indexOf(r'window.$DATA');
        if (dataAt < 0) throw const Failure(Problem.unavailable, '未取得回放详情');
        final field = RegExp(r'\bROOM\s*:\s*\{')
            .firstMatch(body.substring(dataAt));
        if (field == null || field.start > 1024)
          throw const Failure(Problem.malformed, '缺少视频元数据');
        final data = _map(_jsonAt(body, dataAt + field.end - 1));
        if (data['vid'] != video ||
            !RegExp(r'^\d{1,20}$').hasMatch(_str(data['point_id'])))
          throw const Failure(Problem.unavailable, '视频编号与页面不符');
        final actual=_firstLabel([data['up_id'],data['upId']]);
        if (actual.isNotEmpty && room.userId.isNotEmpty && actual!=room.userId) {
          throw const Failure(Problem.unavailable,'回放作者已变化，请重新打开');
        }
        final author=actual.isEmpty?room.userId:actual;
        final detail=_dyCard({...data,'hashId':video},owner:author,nickname:room.name);
        final playbackRoom=detail==null?room:_item('douyu',video,
            author:const {'douyu','斗鱼'}.contains(room.name)?detail.name:room.name,
            name:room.title=='直播回放' || room.title=='斗鱼回放 · '+video?detail.title:room.title,
            creatorId:detail.userId,image:room.cover??detail.cover,fromArchive:room.fromArchive,
            date:room.started??detail.started,length:room.group.isEmpty?detail.group:room.group);
        final form = _vodForm(body, _str(data['point_id']), video);
        final reply = _map(
          jsonDecode(
            await http.read(
              Uri.https(
                'v.douyu.com',
                '/wgapi/vodnc/front/stream/getStreamUrlWeb',
              ),
              form: form,
              headers: headers(site),
            ),
          ),
        );
        return _douyuRenditions(playbackRoom,video,author,reply,requested);
      default:
        throw const Failure(Problem.unsupported,'平台暂无回放');
    }
  }
}
