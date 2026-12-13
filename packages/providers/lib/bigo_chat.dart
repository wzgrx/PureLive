part of 'astra_providers.dart';

class BigoMessages implements LiveChat {
  BigoMessages(this.site,this.socket);
  final Bigo site;
  final Sockets socket;

  @override
  Stream<ChatEvent> listen(RoomId id) {
    late String room,owner;
    Json? visitor;
    int state = 0;
    Timer? login;
    final senders = <String,(String,int?)>{};
    String now() => DateTime.now().millisecondsSinceEpoch.toString();
    String packet(int code,Json fields) => code.toString() + jsonEncode(fields);
    Json zeroes(String keys) => {for (final key in keys.split(' ')) key:'0'};
    return _textEvents(
      connect:() async {
        final (host,show) = await site.publicShow(site.stub(id.value));
        owner = host.userId;
        room = _str(show['roomId']);
        if (_str(show['roomType']) == '1' || !RegExp(r'^[1-9]\d{0,19}$').hasMatch(room)) {
          throw const Failure(Problem.offline,'当前场次没有聊天室');
        }
        final device = ['web',_visitorUuid().replaceAll('-',''),_visitorUuid().substring(0,6),now()].join('_');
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
        return socket.dial(Uri.parse('wss://wss.bigolive.tv/live/official/web'),
          headers:{'Origin':'https://' + site.home,'User-Agent':site.headers['User-Agent']!});
      },
      start:(_) {},ended:() {
        login?.cancel();
        visitor = null;
        senders.clear();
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
          final uid = _firstLabel([item[gift ? 'from_uid' : 'uid'],row['from_uid']]);
          final seq = _str(row['seqId']);
          final key = uid.isEmpty || seq.isEmpty ? '' : uid + '/' + seq;
          if (gift) {
            final label = _str(item['vgift_name']);
            if (label.isEmpty) return;
            final n = _number(item['vgift_count']).clamp(1,1000000);
            final streak = _number(item['send_times']);
            final sender = senders[uid];
            yield ChatEvent(ChatKind.gift,'送出 $label ×$n' + (streak > 1 ? ' · $streak 连击' : ''),
              author:sender?.$1 ?? '',userLevel:sender?.$2,senderId:uid,id:key,gift:GiftDetail(count:n));
            return;
          }
          final tag = _number(item['tag']);
          if (!const {1,2,6}.contains(tag)) return;
          Json content;
          try { content = _map(jsonDecode(utf8.decode(base64Decode(_str(item['content']))))); }
          on FormatException { return; }
          final name = _str(content['n']),level = int.tryParse(_str(item['grade']));
          if (uid.isNotEmpty && name.isNotEmpty) {
            if (senders.length >= 256) senders.remove(senders.keys.first);
            senders[uid] = (name,level);
          }
          final message = _str(content['m']);
          if (tag != 6 && message.isNotEmpty && message.length <= 8192) {
            yield ChatEvent(ChatKind.text,message,id:key,author:name,senderId:uid,userLevel:level);
          }
        }
      },
    );
  }
}
