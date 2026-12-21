part of 'astra_providers.dart';

/// NetEase's form uses two CBC layers and the web application's public
/// RSA modulus. Generate a fresh content key per POST. No user credentials.
class LookLive extends _DirectorySite with _PagedDirectory implements AreaSource {
  @override
  Set<Capability> get capabilities => {...super.capabilities,Capability.categories,Capability.chat};
  @override
  Future<Map<String,String>> categories() async => const {'video':'视频','audio':'语音'};
  @override
  Future<List<Room>> area(String area,int page)=>_directoryRooms(area,page);
  static const _api='api.look.163.com';
  static final _playlistPath=RegExp(r'^/live/[a-f0-9]{32}/playlist\.m3u8$');
  static final _flvPath=RegExp(r'^/live/[a-f0-9]{32}\.flv$');

  LookLive(Transport web) : super(web, 'looklive', 'LOOK 直播', 'look.163.com');
  static final _publicKey = BigInt.parse(
    'e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b72515'
    '2b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ec'
    'bda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d8'
    '13cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7',
    radix:16);
  static final _cipher = AesCbc.with128bits(macAlgorithm: MacAlgorithm.empty);
  static final _random = Random.secure();

  @override
  bool valid(String value) => RegExp(r'^[1-9]\d{1,17}$').hasMatch(value);

  @override
  String? pathId(Uri uri) {
    if (uri.host != home || uri.userInfo.isNotEmpty || !RegExp(r'^/live/?$', caseSensitive:false).hasMatch(uri.path)) return null;
    return uri.queryParametersAll['id']?.singleOrNull;
  }

  Future<String> _encode(String body, List<int> key) async {
    final box = await _cipher.encrypt(utf8.encode(body),
        secretKey: SecretKey(key), nonce: ascii.encode('0102030405060708'));
    return base64Encode(box.cipherText);
  }

  Future<Json> _post(String route, Json payload) async {
    const symbols = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final key = List<int>.generate(16, (_) => symbols.codeUnitAt(_random.nextInt(symbols.length)));
    var word = BigInt.zero;
    for (final byte in key.reversed) {
      word = (word << 8) | BigInt.from(byte);
    }
    final stage = await _encode(jsonEncode(payload), ascii.encode('0CoJUm6Qyw8W8jud'));
    final body = await http.read(Uri.https(_api,'/weapi/livestream/'+route),maxBytes:2097152,
      headers:{...headers,'Origin':'https://'+home,'Accept':'application/json, text/plain, */*'},
      form: {
        'params': await _encode(stage, key),
        'encSecKey': word.modPow(BigInt.from(65537), _publicKey).toRadixString(16).padLeft(256,'0'),
      });
    final root = _map(jsonDecode(body));
    final code=_number(root['code']);
    if (route=='room/get/v3') {
      if (code==404) return const <String,Object?>{};
      if (code==424) throw const Failure(Problem.unsupported,'本场仅限 LOOK 客户端观看');
      if (code==555) throw const Failure(Problem.unsupported,'本场设置了观看口令');
    }
    if (const {424,520,522,555}.contains(code)) {
      throw const Failure(Problem.throttled,'LOOK 请求受限，请稍后重试');
    }
    if (code!=200 || root['data'] is! Json || _map(root['data']).isEmpty) {
      throw const Failure(Problem.unavailable, 'LOOK 暂未返回房间信息');
    }
    return _map(root['data']);
  }

  /// A reader owns both source positions. Refreshing the search sheet
  /// never reopens a finished video feed in another window.
  @override
  RoomQuery openDirectory({String? area}) {
    if (area!=null && area!='video' && area!='audio') {
      throw const Failure(Problem.malformed,'LOOK 分区无效');
    }
    // Video and voice have independent offsets. If one feed times out,
    // show the other feed's results and retry only the missed page next.
    var pending=<bool,int>{if (area!='audio') false:1,if (area!='video') true:1};
    final lastKeys=<bool,Set<String>>{};
    return _roomCursor<int>(this,(page,_) async {
      Exception? failure;
      Future<RoomSearchPage?> read(bool audio,int number) async {
        try {
          return await _list(number,audio:audio);
        } on Exception catch (e) {
          if (pending.length==1 || e is Failure &&
              e.kind!=Problem.transport && e.kind!=Problem.unavailable) rethrow;
          failure??=e;
          return null;
        }
      }

      final requests=pending.entries.toList();
      final parts=await Future.wait([for(final entry in requests) read(entry.key,entry.value)]);
      final rooms=<RoomId,Room>{};
      final next=<bool,int>{};
      for (final (i,part) in parts.indexed) {
        final MapEntry(key:audio,value:number)=requests[i];
        if (part==null) {
          next[audio]=number;
          continue;
        }
        final keys=part.rooms.map((r)=>r.id.value).toList()..sort();
        if (keys.isNotEmpty && !(lastKeys[audio]??=<String>{}).add(keys.join(','))) continue;
        for (final card in part.rooms) {
          rooms.putIfAbsent(card.id,()=>card);
        }
        if (part.more) next[audio]=number+1;
      }
      // An empty response from the healthy side must not hide an outage.
      if (rooms.isEmpty && failure!=null) throw failure!;
      pending=next;
      return (rooms:rooms.values.toList(),next:next.isEmpty?null:page);
    },limit:10000);
  }

  Future<RoomSearchPage> _list(int page,{required bool audio}) async {
    final list=await _post(audio?'listen/homepage/recommend/list':'homepage/recommend',
        {'offset':20*(page-1),'limit':20});
    final rows=list['itemList'],more=list['hasMore'];
    if (rows==null && more==false) return _noHits;
    if (rows is! List || rows.length>100 || more is! bool) {
      throw const Failure(Problem.malformed,'LOOK 推荐分页信息异常');
    }
    final result=<String,Room>{};
    for (final item in _rows(rows)) {
      if (_number(item['type'])!=1) continue;
      final live=_map(item['liveData']);
      if (_number(live['liveType'])!=(audio?2:1)) continue;
      final user=_map(live['userInfo']);
      final key=_str(user['liveRoomNo']);
      final owner=_occurrenceNumber(user['userId']),show=_occurrenceNumber(live['liveId']);
      if (!valid(key) || owner.isEmpty || show.isEmpty) continue;
      final identity=RoomId(id,key);
      final appOnly=_number(live['liveStreamType']??live['type'])==50 &&
          !_hasMedia(live);
      result[key]=Room(identity,link:identity.publicPage,name:_firstLabel([user['nickname'],key]),
          title:_str(live['liveTitle']),userId:owner,broadcastId:show,
          online:Room.count(live['onlineNumber']),popularity:Room.count(live['popularity']),
          cover:_webUrl(live['liveCoverUrl']),avatar:_webUrl(user['avatarUrl']),
          areaId:audio?'audio':'video',group:audio?'语音':'视频',status:Broadcast.live,
          listingNotice:appOnly?ListingNotice.restricted:null);
    }
    return (rooms:result.values.toList(),more:more);
  }

  static bool _hasMedia(Json info) {
    final urls=_map(info['liveUrl']);
    return _str(urls['hlsPullUrl']).isNotEmpty || _str(urls['httpPullUrl']).isNotEmpty;
  }

  @override
  Future<List<Room>> directory(int page)=>_directoryRooms(null,page);

  @override
  Future<List<Room>> search(String text,int page) async {
    if (page!=1) return const [];
    final query=text.trim();
    final direct=recognize(query)??(valid(query)?stub(query):null);
    if (direct!=null) {
      try {
        final answer=await _inspect(direct);
        return answer==null?const []:[answer.$1];
      } on Failure catch (failure) {
        if (failure.httpStatus==404) return const [];
        rethrow;
      }
    }
    if (!_searchWords(query,limit:200)) return const [];
    final lower=query.toLowerCase();
    final first=await openDirectory()(1);
    return first.rooms.where((r)=>_containsQuery(r,lower)).toList();
  }

  Future<(Room,Json)?> _inspect(Room room) async {
    if (room.id.source!=id || !valid(room.id.value)) {
      throw const Failure(Problem.malformed,'LOOK 房间号无效');
    }
    final raw=await _post('room/get/v3',{'liveRoomNo':room.id.value});
    if (raw.isEmpty) return null;
    final user=_map(raw['anchor']),info=_map(raw['roomInfo']);
    final owner=_occurrenceNumber(user['userId']),show=_occurrenceNumber(info['id']);
    final type=_number(info['liveType']);
    if (_str(user['liveRoomNo'])!=room.id.value || owner.isEmpty || show.isEmpty ||
        room.userId.isNotEmpty && room.userId!=owner || (type!=1 && type!=2)) {
      throw const Failure(Problem.malformed,'LOOK 返回的房间不匹配');
    }
    final code=_str(raw['liveStatus']);
    final banned=code=='-10' || code=='-4';
    final state=switch(code) {
      '1'=>Broadcast.live,
      '-1' || '-2' || '0'=>Broadcast.offline,
      _=>Broadcast.unknown,
    };
    final live=state==Broadcast.live;
    final fee=_map(raw['feeInfo'])['fee'];
    final paid=fee==true || fee is num && fee!=0 || _number(fee)>0;
    final appOnly=live && _number(info['liveStreamType'])==50 && !_hasMedia(info);
    final access=banned || appOnly?ListingNotice.restricted:live && paid?ListingNotice.paid:null;
    final note=banned?'LOOK 暂停了这个房间的直播':appOnly?'本场仅限 LOOK 客户端观看':
        access==ListingNotice.paid?'请在 LOOK 核对门票':'';
    final result=Room(room.id,link:room.id.publicPage,
        name:_firstLabel([user['nickName'],if (!room.lookupHint) room.name,room.id.value]),
        title:_firstLabel([info['title'],if(!room.lookupHint) room.title,user['nickName']]),
        userId:owner,listingNotice:access,status:state,
        avatar:_webUrl(user['avatarUrl'])??room.avatar,cover:_webUrl(info['liveCoverUrl'])??room.cover,
        areaId:type==2?'audio':'video',group:type==2?'语音':'视频',
        facts:LiveRoomFacts(channel:room.id.value,anchorId:owner,notice:note),
        broadcastId:live?show:'',started:live?_time(info['startTime']):null,
        online:live?Room.count(info['onlineNumber']):null,
        popularity:live?Room.count(info['popularity']):null);
    return (result,live && access==null?raw:const <String,Object?>{});
  }

  Future<(Room,Json)> _known(Room room) async => (await _inspect(room))??
      (throw const Failure(Problem.unavailable,'未找到 LOOK 直播间'));

  @override
  Future<Room> status(Room room) async => (await _known(room)).$1;

  Future<(Room,Json)> publicShow(Room room) async {
    final (profile,raw)=await _known(room);
    if (profile.status==Broadcast.offline) throw const Failure(Problem.offline,'主播未开播');
    if (profile.listingNotice==ListingNotice.paid) {
      throw const Failure(Problem.login,'请在 LOOK 核对门票');
    }
    if (profile.listingNotice==ListingNotice.restricted) {
      throw Failure(Problem.unsupported,profile.facts!.notice);
    }
    if (profile.status!=Broadcast.live || raw.isEmpty) {
      throw const Failure(Problem.unavailable,'当前场次未开放');
    }
    return (profile,raw);
  }

  @override
  Future<StreamInfo> detail(Room room) async {
    final (profile,raw)=await publicShow(room);
    final info=_map(raw['roomInfo']),urls=_map(info['liveUrl']);
    final lines=<Line>[];
    for (final hls in [true,false]) {
      final media=_webUrl(urls[hls?'hlsPullUrl':'httpPullUrl']);
      if (media==null || media.hasPort || media.hasFragment || media.userInfo.isNotEmpty ||
          media.query.length>2048 || !RegExp(r'^[a-z0-9-]+\.live\.126\.net$').hasMatch(media.host) ||
          !(hls?_playlistPath:_flvPath).hasMatch(media.path)) continue;
      final format=hls?'hls':'flv';
      lines.add(Line(media.replace(scheme:'https'),quality:hls?'HLS 原始线路':'FLV 原始线路',
          qualityId:format+':source',qualityAliases:[format,if(hls) '原始'],
          routeId:media.host,label:format,formatId:format,
          audioOnly:profile.areaId=='audio',headers:{...headers,'Origin':'https://'+home,
            'Referer':room.id.publicPage!.toString()}));
    }
    if (lines.isEmpty && _number(info['liveStreamType'])==50) {
      throw const Failure(Problem.unsupported,'本场仅限 LOOK 客户端观看');
    }
    return StreamInfo(profile,lines);
  }
}
