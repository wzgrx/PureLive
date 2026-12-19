part of 'astra_providers.dart';

class SeventeenChat extends _ProgrammeChat {
  SeventeenChat(this.site,this.socket,this.inflate);
  final SeventeenLive site;
  final Sockets socket;
  final List<int> Function(Uint8List) inflate;
  final _last = <(RoomId,String,String),(DateTime,String)>{};

  Future<String> _token() async {
    final client = site.http;
    if (client is! JsonPoster) throw const Failure(Problem.unsupported,'缺少聊天请求支持');
    final response = await (client as JsonPoster).postJson(
      Uri.https(SeventeenLive.backend,'/api/v1/messenger/auth'),{},
      headers:{...site.headers,'Origin':'https://17.live'});
    final auth = _map(_looseJson(response));
    final value = _str(auth['token']);
    if (auth['provider'] != 1 || !RegExp(r'^[\x21-\x7e]{1,4096}$').hasMatch(value)) {
      throw const Failure(Problem.unavailable,'17LIVE 聊天暂不接受访客');
    }
    return value;
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    bool joined = false, attaching = false, renewing = false;
    int generation = 0;
    (RoomId,String,String)? cursor;
    String resume='';
    Future<void> renew(TextDuplex wire) async {
      if (renewing) return;
      final current = generation;
      renewing = true;
      try {
        final fresh = await _token();
        if (generation == current) wire.sendText(jsonEncode({'action':17,'auth':{'accessToken':fresh}}));
      } catch (_) {
        if (generation == current) {
          try { await wire.close(); } catch (_) {}
        }
      } finally { renewing = false; }
    }
    return _textEvents(
      connect:(ensureSubscribed) async {
        final (room,_)=await site.liveInfo(site.stub(id.value));
        final show=room.liveOccurrence;
        _matchShow(expected,show,owner:room.userId);
        if (expected!=null && expected.started!=null && expected.started!=room.started) {
          throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
        }
        if (show.isNotEmpty) {
          cursor=(id,room.userId,show);
          final previous=_last[cursor];
          if (previous!=null) {
            final age=DateTime.now().difference(previous.$1);
            if (!age.isNegative && age<const Duration(minutes:2)) resume=previous.$2;
          }
        }
        ensureSubscribed();
        final access = await _token();
        const hosts = ['17media.realtime.ably.net','17-media-a-fallback.ably-realtime.com',
          '17-media-b-fallback.ably-realtime.com','17-media-c-fallback.ably-realtime.com'];
        for (final host in hosts) {
          ensureSubscribed();
          try {
            return await socket.dial(Uri(scheme:'wss',host:host,path:'/',queryParameters:{
              'access_token':access,'format':'json','heartbeats':'true','v':'3',
            }),headers:{'Origin':'https://17.live','User-Agent':site.headers['User-Agent']!});
          } catch (_) {
            if (host == hosts.last) throw const Failure(Problem.transport,'17LIVE 聊天线路暂不可用');
          }
        }
        throw const Failure(Problem.transport,'聊天连接未建立');
      },
      start:(_) {},ended:() { generation++; },
      after:const Duration(seconds:12),join:(_) {
        if (!joined) throw const Failure(Problem.transport,'17LIVE 频道订阅超时');
      },
      silent:const Duration(seconds:50),
      decode:(wire,text) sync* {
        final raw = _looseJson(text);
        for (final frame in (raw is List ? raw : [raw]).whereType<Json>().take(128)) {
          if (frame['channel'] != null && frame['channel'] != id.value) continue;
          final serial = _str(frame['channelSerial']);
          switch (frame['action']) {
            case 4:
              if (!attaching) {
                attaching = true;
                wire.sendText(jsonEncode({'action':10,'channel':id.value,
                  if (resume.isNotEmpty) ...{'channelSerial':resume,'flags':32}}));
              }
            case 11:
              if (!joined && frame['channel'] == id.value) {
                joined = true;
                yield const ChatEvent(ChatKind.connected,'已连接');
              }
            case 6 || 8 || 9 || 13:
              throw const Failure(Problem.transport,'17LIVE 聊天连接已结束');
            case 17:
              unawaited(renew(wire));
            case 15:
              if (!joined || frame['channel'] != id.value) continue;
              final batch = _str(frame['id']);
              int budget = 4194304;
              for (final (i,entry) in _rows(frame['messages']).take(512).indexed) {
                final raw = entry['data'];
                if (raw is! String || raw.length > 1048576 || budget <= 0) continue;
                Json payload;
                try {
                  final bytes = inflate(base64Decode(raw));
                  budget -= bytes.length;
                  if (budget < 0) break;
                  payload = _map(jsonDecode(utf8.decode(bytes)));
                } catch (_) { continue; }
                final key = _firstLabel([entry['id'],if (batch.isNotEmpty) '$batch:$i']);
                final update = _parse(payload,key);
                if (update != null) yield update;
              }
          }
          // A partial frame must be eligible for redelivery. Never transfer
          // a resume position to another stream in the same numeric room.
          final key=cursor;
          if (key!=null && joined && frame['channel']==id.value &&
              (frame['action']==11 || frame['action']==15) && serial.isNotEmpty && serial.length<=1024) {
            _last.remove(key);
            if (_last.length>=24) _last.remove(_last.keys.first);
            _last[key]=(DateTime.now(),serial);
          }
        }
      },
    );
  }

  ChatEvent? _parse(Json raw,String key) {
    final type = raw['type'];
    if (type == 5) throw const Failure(Problem.offline,'本场直播已结束');
    if (type == 38) {
      final n = int.tryParse(_str(_map(raw['liveinfo'])['liveViewerCount']));
      return n == null || n < 0 ? null : ChatEvent(ChatKind.audience,'在线观众',amount:n);
    }
    if (type != 3 && type != 13) return null;
    final row = _map(raw[type == 3 ? 'commentMsg' : 'giftMsg']);
    if (['isDirty','isDirtyWord','isDirtyUser'].any((k) => row[k] == true)) return null;
    final profile = _map(row['displayUser']);
    final name = _firstLabel([profile['displayName'],profile['openID']]);
    final uid = _str(profile['userID']);
    final level = int.tryParse(_str(profile['level'] ?? row['level']));
    if (type == 13) {
      final gift = _str(row['giftID']);
      if (gift.isEmpty) return null;
      final meta = _rows(row['giftMetas']);
      final item = meta.where((x) => x['targetGiftID'] == gift).firstOrNull ?? meta.firstOrNull;
      final total = _number(_map(item?['combo'])['count']);
      final points = int.tryParse(_str(row['point']));
      // Each delivery is one gift. The displayed streak is cumulative.
      return ChatEvent(ChatKind.gift,'送出 $gift ×1' + (total > 1 ? ' · $total 连击' : ''),
        author:name,senderId:uid,userLevel:level,id:key,
        gift:GiftDetail(name:gift,count:1,unitPrice:points != null && points >= 0 ? points : null,currency:'金币'));
    }
    final body = _map(row['comment']);
    final text = _firstLabel([row['content'],body['text']]);
    if (text.isEmpty || text.length > 8192) return null;
    final point = _number(_map(row['barrage'])['point']);
    final paid = row['barrageStyle'] == true && point > 0;
    final tint = _str(body['textColor']).replaceFirst('#','');
    return ChatEvent(paid ? ChatKind.highlight : ChatKind.text,text,author:name,id:key,senderId:uid,userLevel:level,
      gift:paid ? GiftDetail(count:1,unitPrice:point,currency:'金币') : null,
      expiresAt:paid ? (_time(row['sendTime']) ?? DateTime.now()).add(const Duration(seconds:20)) : null,
      color:_chatTint(tint.length == 8 ? tint.substring(2) : tint));
  }
}
