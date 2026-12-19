part of 'astra_providers.dart';

class BigoMessages extends _ProgrammeChat {
  BigoMessages(this.site,this.socket);
  final Bigo site;
  final Sockets socket;

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    late String room,owner;
    Json? visitor;
    int state = 0;
    Timer? login;
    final gifts = _BigoGifts();
    String now() => DateTime.now().millisecondsSinceEpoch.toString();
    String packet(int code,Json fields) => code.toString() + jsonEncode(fields);
    Json zeroes(String keys) => {for (final key in keys.split(' ')) key:'0'};
    return _textEvents(
      connect:(ensureSubscribed) async {
        if (id.source!=site.id || !site.valid(id.value)) {
          throw const Failure(Problem.malformed,'BIGO 弹幕来源无效');
        }
        final (host,show) = await site.publicShow(site.stub(id.value));
        owner = host.userId;
        room = host.liveOccurrence;
        _matchShow(expected,room,owner:owner);
        if (_str(show['roomType']) == '1' || room.isEmpty) {
          throw const Failure(Problem.offline,'当前场次没有聊天室');
        }
        final device = ['web',_visitorUuid().replaceAll('-',''),_visitorUuid().substring(0,6),now()].join('_');
        ensureSubscribed();
        final body = await site.http.read(Uri.https(Bigo._api,'/official_website/studio/getWebSocketLink'),
            headers:site._siteHeaders,form:{'deviceId':device},maxBytes:262144);
        final raw = _map(_looseJson(body)), user = _map(raw['data']);
        final account = _str(user['userId']), grant = _str(user['uidToken']).replaceAll('###VER2','');
        if (_str(raw['code']) != '0' || !RegExp(r'^\d{1,20}$').hasMatch(account) ||
            grant.isEmpty || grant.length > 4096) {
          throw const Failure(Problem.unavailable,'BIGO 未分配访客会话');
        }
        visitor = {
          'uid':account,'cookie':grant,'userName':_firstLabel([user['userName'],'0']),
          'deviceId':_firstLabel([user['deviceId'],device]),'lang':'cn','clientType':'7',
          ...zeroes('secret userFlag status password sdkVersion displayType pbVersion loginLevel clientVersionCode clientOsVer'),
          'netConf':{...zeroes('clientIp proxySwitch proxyTimestamp mcc mnc'),'countryCode':'CN'},
        };
        ensureSubscribed();
        return socket.dial(Uri.parse('wss://wss.bigolive.tv/live/official/web'),
          headers:{'Origin':'https://' + site.home,'User-Agent':site.headers['User-Agent']!});
      },
      bindEmitter:gifts.bind,
      start:(_) {},ended:() {
        login?.cancel();
        visitor = null;
        gifts.close();
      },
      interval:const Duration(seconds:10),silent:const Duration(seconds:65),
      tick:(s) {
        if (state != 4) throw const Failure(Problem.transport,'BIGO 聊天未收到入场应答');
        s.sendText(packet(791,{'seqid':now(),...zeroes('status flag roomId ownerStatus micUid')}));
      },
      decode:(s,text) sync* {
        final at = text.indexOf('{');
        if (at <= 0 || at > 24) return;
        final command = int.tryParse(text.substring(0,at).replaceAll(RegExp(r'[\s\x00]'),''));
        final row = _map(_looseJson(text.substring(at)));
        if (row['info'] == 'unsigned' || !const {null,'',0,false}.contains(row['errUri'])) {
          throw const Failure(Problem.unavailable,'BIGO 拒绝了访客连接');
        }
        if (command == 256 && state == 0) {
          final challenge = _str(row['challenge']);
          if (challenge.isEmpty) return;
          final suffix = challenge.substring(max(0,challenge.length-8));
          final seconds = DateTime.now().millisecondsSinceEpoch~/1000;
          final fields = ['60','4','5','$seconds','1','1','1','1',suffix];
          final signature = md5.convert(utf8.encode(fields.join('#'))).toString();
          s.sendText(packet(79108,{
            'appId':'60','osType':'4','clientVersion':'5','timeStamp':'$seconds','nonce':'1',
            'reservedForSecurity':'1','appSign':'1','redundancy':'1','sign':signature,
          }));
          state = 1;
          login = Timer(const Duration(seconds:1),() {
            if (state != 1 || visitor == null) return;
            try {
              s.sendText(packet(512279,visitor!));
              state = 2;
            } catch (_) { s.close().ignore(); }
          });
        } else if (command == 512535 && state == 2) {
          if (_str(row['res']) != '200') throw const Failure(Problem.unavailable,'BIGO 未接受访客');
          s.sendText(packet(1304,{'seqId':now(),'roomId':room,'reserver':'1','clientType':'7','version':'15',
            'deviceid':visitor?['deviceId'],'other':[],'secretKey':'0','clientVersion':'0'}));
          visitor = null;
          state = 3;
        } else if (command == 1560 && state == 3) {
          if (_str(row['resCode']) != '200' || const {'','0'}.contains(_str(row['sid']))) {
            throw const Failure(Problem.unavailable,'该房间未开放实时聊天');
          }
          state = 4;
          yield const ChatEvent(ChatKind.connected,'已连接');
          s.sendText(packet(10776,{'uid':owner,'roomid':room,'seqId':now(),'others':[],
            ...zeroes('contribution enterTimestamp number ident userGrade version lastUserBeanGrade lastUserId')}));
        } else if (state == 4 && (command == 11032 || command == 10264)) {
          if (_str(row[command == 11032 ? 'room_id' : 'gid']) != room) return;
          final value = int.tryParse(_str(row[command == 11032 ? 'total' : 'totalUserCount']));
          if (value != null && value >= 0) yield ChatEvent(ChatKind.audience,'在线观众',amount:value);
        } else if (state == 4 && command == 2584) {
          final item = _map(row['payload']);
          final gift = _str(row['oriUri']) == '760969';
          if (_firstLabel([if (gift) item['room_id'],row['room_id']]) != room) return;
          final uid = _BigoGifts.identity(item[gift ? 'from_uid' : 'uid'],row['from_uid']);
          final seq = _BigoGifts.identity(row['seqId']);
          final key = uid.isEmpty || seq.isEmpty ? '' : uid + '/' + seq;
          if (gift) {
            final label = _str(item['vgift_name']);
            if (label.isEmpty || label.length>512) return;
            final n = _number(item['vgift_count']).clamp(1,1000000);
            final streak = _number(item['send_times']);
            gifts.add(uid,key,'送出 $label ×$n' + (streak > 1 ? ' · $streak 连击' : ''),n);
            return;
          }
          final tag = _number(item['tag']);
          if (!const {1,2,6}.contains(tag)) return;
          final encoded = item['content'];
          if (encoded is! String || encoded.length > 65536) return;
          Json content;
          try { content = _map(jsonDecode(utf8.decode(base64Decode(encoded.trim())))); }
          on FormatException { return; }
          final name = _str(content['n']),level = int.tryParse(_str(item['grade']));
          if (name.length>256) return;
          gifts.named(uid,name,level,giftLine:tag==6);
          final message = _str(content['m']);
          if (tag != 6 && message.isNotEmpty && message.length <= 8192) {
            yield ChatEvent(ChatKind.text,message,id:key,author:name,senderId:uid,userLevel:level);
          }
        }
      },
    );
  }
}

/// A gift animation has the product and count. A separate tag-6 row names
/// its sender. Match FIFO per sender, never by proximity between two users.
final class _BigoGifts {
  static final _digits=RegExp(r'^[0-9]{1,24}$');
  static String identity(Object? value,[Object? other]) {
    for (final candidate in [value,other]) {
      final text=_str(candidate);
      if (_digits.hasMatch(text) && text!='0') return text;
    }
    return '';
  }

  final _names=<String,(String,int?)>{};
  final _seen=<String>{};
  final _pending=<({String uid, String key, String text, int count, Timer timer})>[];
  late void Function(ChatEvent) _emit;
  void bind(void Function(ChatEvent) emit) => _emit=emit;

  void _deliver(int index) {
    final item=_pending.removeAt(index);
    item.timer.cancel();
    final who=_names[item.uid];
    _emit(ChatEvent(ChatKind.gift,item.text,id:item.key,senderId:item.uid,
      author:who?.$1 ?? '',userLevel:who?.$2,gift:GiftDetail(count:item.count)));
  }

  void add(String uid,String key,String text,int count) {
    if (key.isNotEmpty && !_seen.add(key)) return;
    if (_seen.length>512) _seen.remove(_seen.first);
    if (uid.isEmpty) {
      _emit(ChatEvent(ChatKind.gift,text,gift:GiftDetail(count:count)));
      return;
    }
    if (_pending.length>=128) _deliver(0);
    late final Timer timer;
    timer=Timer(const Duration(seconds:1),() {
      final i=_pending.indexWhere((e)=>identical(e.timer,timer));
      if (i>=0) _deliver(i);
    });
    _pending.add((uid:uid,key:key,text:text,count:count,timer:timer));
  }

  void named(String uid,String name,int? level,{required bool giftLine}) {
    if (uid.isEmpty) return;
    if (name.isNotEmpty) {
      final previous=_names.remove(uid);
      _names[uid]=(name,level ?? previous?.$2);
      if (_names.length>256) _names.remove(_names.keys.first);
    }
    if (!giftLine || !_names.containsKey(uid)) return;
    final index=_pending.indexWhere((entry)=>entry.uid==uid);
    if (index>=0) _deliver(index);
  }

  void close() {
    // Server disconnects flush remaining gifts. The emitter ignores a cancelled listener.
    while (_pending.isNotEmpty) {
      _deliver(0);
    }
    _seen.clear();
    _names.clear();
  }
}
