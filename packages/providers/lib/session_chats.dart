part of 'astra_providers.dart';

class PandaRoomChat implements LiveChat {
  PandaRoomChat(this.site,this.socket);
  final PandaLive site;
  final Sockets socket;
  @override
  Stream<ChatEvent> listen(RoomId id) {
    late String grant,channel;
    var sequence = 2;
    bool joined = false;
    DateTime? renew;
    return _textEvents(
      connect:() async {
        final result = await site.form('live/play',{
          'action':'watch','userId':id.value,'password':'','shareLinkType':'',
        });
        final room = _map(result['media']);
        if (!site.available(room) || _str(room['userId']).toLowerCase() != id.value.toLowerCase()) {
          throw const Failure(Problem.login,'聊天仅在公开场次开放');
        }
        channel = _str(result['channel']);
        grant = _str(result['token']);
        if (!RegExp(r'^\d{1,19}$').hasMatch(channel) || grant.isEmpty || grant.length > 4096) {
          throw const Failure(Problem.unavailable,'未取得聊天频道信息');
        }
        return socket.dial(Uri.parse('wss://chat-ws.neolive.kr/connection/websocket'),
          headers:{'Origin':'https://' + site.home,'User-Agent':site.headers['User-Agent']!});
      },
      start:(wire) {
        wire.sendText(jsonEncode({'params':{'token':grant,'name':'js'},'id':1}));
        grant = '';
      },
      silent:const Duration(seconds:80),interval:const Duration(seconds:25),
      tick:(wire) {
        if (!joined || renew?.isBefore(DateTime.now()) == true) {
          throw const Failure(Problem.transport,'正在重新连接访客频道');
        }
        wire.sendText(jsonEncode({'method':7,'id':++sequence}));
      },
      decode:(wire,packet) sync* {
        for (final line in const LineSplitter().convert(packet).take(2048)) {
          final reply = _map(_looseJson(line));
          if (reply.isEmpty) continue;
          final result = _map(reply['result']);
          if (reply['id'] != null) {
            if (reply['error'] != null) throw const Failure(Problem.unavailable,'频道拒绝聊天连接');
            if (reply['id'] == 1) {
              final ttl = _number(result['ttl']);
              if (result['expires'] == true && ttl > 0 && ttl <= 86400) {
                renew = DateTime.now().add(Duration(seconds:max(1,ttl-30)));
              }
              wire.sendText(jsonEncode({'method':1,'params':{'channel':channel},'id':2}));
            }
            if (reply['id'] == 2) {
              joined = true;
              yield const ChatEvent(ChatKind.connected,'已连接');
            }
            continue;
          }
          if (_str(result['channel']) != channel) continue;
          final data = _map(result['data']);
          final item = _map(data['data']);
          final offset = _str(data['offset']);
          final key = offset.isEmpty ? '' : channel + ':' + offset;
          if (const {'bj','chatter','manager','support'}.contains(item['type'])) {
            final emoji = _str(_map(item['emoticon'])['name']);
            final message = _firstLabel([item['message'],if (emoji.isNotEmpty) '[' + emoji + ']']);
            if (message.isNotEmpty) yield ChatEvent(ChatKind.text,message,id:key,
              author:_str(item['nk']),senderId:_str(item['id']));
          }
          if (item['type'] == 'SponCoin') {
            final detail = _map(_looseJson(item['message']));
            final count = _number(detail['coin']);
            if (count < 1) continue;
            final name = _str(detail['nick']),uid = _str(detail['id']);
            yield ChatEvent(ChatKind.gift,'送出爱心 ×' + count.toString(),id:key,
              author:name,senderId:uid,gift:GiftDetail(count:count,unitPrice:1,currency:'爱心'));
            final text = _str(_map(detail['heartMessage'])['message']);
            if (text.isNotEmpty) yield ChatEvent(ChatKind.text,text,id:key,author:name,senderId:uid);
          }
        }
      },
    );
  }
}

class KilaRoomChat implements LiveChat {
  KilaRoomChat(this.site,this.socket);
  final Kilakila site;
  final Sockets socket;
  @override
  Stream<ChatEvent> listen(RoomId id) {
    const path = '/live_chat_room_guest';
    late String channel,params;
    bool joined = false;
    return _textEvents(
      connect:() async {
        final info = await site.publicRoom(id.value);
        channel = _str(info['roomIdStr']);
        params = 'roomId=' + channel + '&appId=111&clientType=1';
        return socket.dial(Uri.parse('wss://wim.hongrenshuo.com.cn/socket.io/?' + params + '&EIO=3&transport=websocket'),
          headers:{'Origin':'https://' + site.home,'User-Agent':site.headers['User-Agent']!});
      },
      start:(wire) => wire.sendText('40' + path + '?' + params + ','),
      interval:const Duration(seconds:25),silent:const Duration(seconds:70),
      tick:(wire) {
        if (!joined) throw const Failure(Problem.transport,'聊天订阅超时');
        wire.sendText('2');
      },
      decode:(wire,raw) sync* {
        if (raw == '1' || raw.startsWith('41' + path) || raw.startsWith('44' + path)) {
          throw const Failure(Problem.transport,'聊天已断开');
        }
        if (raw.startsWith('40' + path)) {
          joined = true;
          yield const ChatEvent(ChatKind.connected,'已连接');
          return;
        }
        const prefix = '42' + path + ',';
        if (!raw.startsWith(prefix)) return;
        final items = _looseJson(raw.substring(prefix.length));
        if (items is! List || items.length < 2) return;
        final envelope = _map(_looseJson(items[1]));
        if (items[0] == 'connect_error') {
          if (envelope['code'] != 0) throw const Failure(Problem.unavailable,'房间暂未开放弹幕');
          joined = true;
          yield const ChatEvent(ChatKind.connected,'已连接');
          return;
        }
        if (items.first != 'text_message') return;
        final row = _map(_map(envelope['body'])['response']);
        if (row['room_id'] != null && _str(row['room_id']) != channel) return;
        final body = _map(_looseJson(row['content']));
        final who = _str(body['n']),uid = _str(body['u']),key = _str(row['mid']);
        final type = _number(body['t']);
        if (type == 200 && body['c'] is String && _str(body['c']).isNotEmpty) {
          yield ChatEvent(ChatKind.text,_str(body['c']),author:who,senderId:uid,id:key,
            userLevel:int.tryParse(_str(body['l'])));
        } else if (type == 220 || type == 10004) {
          final gift = _map(_looseJson(body['c']));
          final label = _str(gift['name']);
          if (label.isEmpty) return;
          final count = _number(gift['doubleCount']).clamp(1,100000),price = _number(gift['price']);
          final combo = _str(gift['no']);
          yield ChatEvent(ChatKind.gift,'送出 ' + label + ' ×' + count.toString(),author:who,senderId:uid,
            id:combo.isEmpty ? key : '',gift:GiftDetail(count:count,unitPrice:price > 0 ? price : null,
              currency:'红豆',combo:combo.isEmpty ? '' : uid + ':' + combo));
        } else if (const {240,300,301,532,534,706}.contains(type)) {
          final board = _map(body['uc']);
          if (!const {2,3,6,7,10,11,14,15}.contains(_number(board['uiType']))) return;
          final question = _map(_looseJson(board['question']));
          final price = _number(question['goldPrice']),text = _str(question['content']);
          if (price > 0 && text.isNotEmpty) {
            yield ChatEvent(ChatKind.highlight,text,id:_str(question['questionId']),
              author:_str(question['questionNickname']),senderId:_str(question['questionUid']),
              gift:GiftDetail(count:1,unitPrice:price,currency:'红豆'),
              expiresAt:DateTime.now().add(const Duration(minutes:5)));
          }
        }
      },
    );
  }
}

class SoopChat implements LiveChat {
  SoopChat(this.site,this.socket);
  final Soop site;
  final Sockets socket;

  static String _endpoint(Json channel) {
    final domain = _str(channel['CHDOMAIN']).toLowerCase();
    if (RegExp(r'^[a-z0-9-]+\.(?:sooplive\.com|sooplive\.co\.kr|afreecatv\.com)$').hasMatch(domain)) return domain;
    final parts = _str(channel['CHIP']).split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((n) => n == null || n < 0 || n > 255)) {
      throw const Failure(Problem.malformed,'未找到 SOOP 聊天服务器');
    }
    final hex = parts.map((n) => n!.toRadixString(16).padLeft(2,'0')).join();
    return 'chat-' + hex + '.sooplive.com';
  }

  @override
  Stream<ChatEvent> listen(RoomId id) {
    late String room;
    _RoomPictures? icons;
    bool joined = false;
    return _textEvents(
      connect:() async {
        final dialer = socket;
        if (dialer is! ProtocolSockets) throw const Failure(Problem.unsupported,'客户端缺少聊天子协议');
        final channel = await site._session(id.value);
        unawaited(_signatureIcons(site,id.value).then<void>((table) { icons = table; }));
        final port = _number(channel['CHPT']);
        room = _str(channel['CHATNO']);
        if (port < 1 || port >= 65535 || !RegExp(r'^[0-9]{1,32}$').hasMatch(room)) {
          throw const Failure(Problem.unavailable,'场次未开通公开聊天');
        }
        return dialer.negotiated(
          Uri(scheme:'wss',host:_endpoint(channel),port:port+1,pathSegments:['Websocket',id.value]),
          protocols:const ['chat'],headers:site.headers,
        );
      },
      start:(wire) => wire.sendText('\x1b\t000100000600\f\f\f16\f'),
      after:const Duration(milliseconds:200),
      join:(wire) {
        final length = (room.length+6).toString().padLeft(6,'0');
        wire.sendText('\x1b\t0002' + length + '00\f' + room + '\f\f\f\f\f');
      },
      interval:const Duration(seconds:20),
      tick:(wire) {
        if (!joined) throw const Failure(Problem.transport,'未收到 SOOP 的进房确认');
        wire.sendText('\x1b\t000000000100\f');
      },
      binary:(wire,bytes) sync* {
        int pos = 0;
        while (bytes.length - pos >= 14 && bytes[pos] == 27 && bytes[pos+1] == 9) {
          final kind = int.tryParse(String.fromCharCodes(bytes,pos+2,pos+6));
          final size = int.tryParse(String.fromCharCodes(bytes,pos+6,pos+12));
          pos += 14;
          if (size == null || size < 0 || pos + size > bytes.length) return;
          final from = pos;
          pos += size;
          if (!joined && const {2,5,18,33,87,91,93,105}.contains(kind)) {
            joined = true;
            yield const ChatEvent(ChatKind.connected,'已连接');
          }
          if (!const {5,18,33,87,91,93,105}.contains(kind) || size > 65536) continue;
          final fields = utf8.decode(bytes.sublist(from,pos),allowMalformed:true).split('\f');
          String at(int i) => i < fields.length ? fields[i].trim() : '';
          String sender(int i) => at(i).replaceFirst(RegExp(r'\(\d+\)$'),'');
          if (kind == 5) {
            if (at(1).isNotEmpty && at(6).isNotEmpty) {
              yield ChatEvent(ChatKind.text,at(1),author:at(6),senderId:sender(2),
                emotes:icons?.find(at(1)) ?? const []);
            }
            continue;
          }
          // Gift and subscription indices below include the empty leading field.
          if (kind == 91 || kind == 93) {
            final start = kind == 91 ? 3 : 2;
            final months = kind == 91 ? 0 : (int.tryParse(at(7)) ?? int.tryParse(at(4)) ?? 0);
            final user = at(start+1);
            if (user.isEmpty) continue;
            yield ChatEvent(ChatKind.system,user + ' 订阅了频道' + (months > 0 ? ' · $months 个月' : ''),
              author:user,senderId:sender(start),id:at(9).isEmpty ? '' : 'sub:' + at(9));
            continue;
          }
          final (index,value,key,name) = switch (kind) {
            18 => (2,4,at(12),'星气球'),
            33 => (4,6,at(13),'星气球'),
            87 => (3,10,at(16),'广告气球'),
            _ => (3,5,'','视频气球'),
          };
          final count = int.tryParse(at(value)) ?? 0;
          if (count < 1 || at(index+1).isEmpty || at(index).isEmpty) continue;
          yield ChatEvent(ChatKind.gift,'送出 $name ×$count',id:key,author:at(index+1),senderId:sender(index),
            gift:GiftDetail(count:count,unitPrice:kind == 87 ? null : 1,currency:kind == 87 ? '广告气球' : '星气球'));
        }
      },
    );
  }
}
