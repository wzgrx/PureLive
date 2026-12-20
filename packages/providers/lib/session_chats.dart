part of 'astra_providers.dart';

class PandaRoomChat extends _ProgrammeChat {
  PandaRoomChat(this.site,this.socket);
  final PandaLive site;
  final Sockets socket;
  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    late String grant,channel;
    var sequence = 2;
    bool joined = false;
    DateTime? renew;
    return _textEvents(
      connect:(ensureSubscribed) async {
        final (room,result)=await site._publicShow(site.stub(id.value));
        _matchShow(expected,room.liveOccurrence,owner:room.userId);
        if (expected!=null && (expected.replay!=(room.status==Broadcast.replay) ||
            expected.started!=null && expected.started!=room.started)) {
          throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
        }
        channel = _str(result['channel']);
        grant = _str(result['token']);
        if (!RegExp(r'^\d{1,19}$').hasMatch(channel) || grant.isEmpty || grant.length > 4096) {
          throw const Failure(Problem.unavailable,'未取得聊天频道信息');
        }
        ensureSubscribed();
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
              author:name,senderId:uid,gift:GiftDetail(name:'爱心',count:count,unitPrice:1,currency:'爱心'));
            final text = _str(_map(detail['heartMessage'])['message']);
            if (text.isNotEmpty) yield ChatEvent(ChatKind.text,text,id:key,author:name,senderId:uid);
          }
        }
      },
    );
  }
}

class KilaRoomChat extends _ProgrammeChat {
  KilaRoomChat(this.site,this.socket);
  final Kilakila site;
  final Sockets socket;

  // Match the presenter's recovery check. An advertised start can rule
  // out a different programme even if its public room number was reused.
  @override
  ChatBroadcast address(Room playback)=>(
    room:playback.chatRoom,channel:playback.chatRoom.value,anchor:playback.userId,
    occurrence:playback.liveOccurrence,started:playback.started,replay:playback.status==Broadcast.replay,
  );

  static String _identifier(Object? value)=>value is String || value is int?_str(value):'';
  // The guest feed's display name is literal text. Only the message body
  // is trimmed. Numbers (including an identifier) are not display names.
  static String _displayName(Object? value)=>value is String?value:'';
  static const _lastMillis=8640000000000000;
  static const _questionDuration=Duration(minutes:5);
  static DateTime? _sentAt(Object? value)=>value is int && value>0 && value<=_lastMillis
      ?DateTime.fromMillisecondsSinceEpoch(value):null;
  static int? _integer(Object? value) {
    if (value is double && value.isFinite && value==value.truncateToDouble() &&
        value.abs()<=9007199254740991) return value.toInt();
    return int.tryParse(_identifier(value));
  }

  // A field can mix literal Chinese, emoji and runs of escaped UTF-8 bytes.
  // Decode each run once, leaving plain text (including '+') untouched.
  static final _invalidEscape=RegExp(r'%(?![0-9a-fA-F]{2})');
  static final _escapeRun=RegExp(r'(?:%[0-9a-fA-F]{2})+');
  static String? _decodeField(String value) {
    if (!value.contains('%')) return value;
    if (_invalidEscape.hasMatch(value)) return null;
    try {
      return value.replaceAllMapped(_escapeRun,(m)=>Uri.decodeComponent(m[0]!));
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static ChatEvent? _question(Json board,DateTime? stamp) {
    if (!const {2,3,6,7,10,11,14,15}.contains(_integer(board['uiType']))) return null;
    final question=<String,Object?>{};
    for (final field in _map(board['question']).entries) {
      final value=field.value;
      if (value is String) {
        final decoded=_decodeField(value);
        if (decoded==null) return null;
        question[field.key]=decoded;
      } else {
        question[field.key]=value;
      }
    }
    final price=_integer(question['goldPrice']),text=Kilakila._label(question['content']);
    if (price==null || price<=0 || text.isEmpty) return null;
    final head=Kilakila._label(question['questionHeadUrl']);
    final avatar=head.isEmpty || head.length>4096?null:Uri.tryParse(head);
    final face=avatar!=null && avatar.scheme=='https' && avatar.host.isNotEmpty &&
        avatar.userInfo.isEmpty && !avatar.hasFragment && ProxyEndpoint.external(avatar)?avatar:null;
    final start=stamp??DateTime.now();
    final end=DateTime.fromMillisecondsSinceEpoch(
        min(_lastMillis,start.millisecondsSinceEpoch+_questionDuration.inMilliseconds));
    final amount=price.toString().replaceAllMapped(RegExp(r'\d(?=(?:\d{3})+$)'),(m)=>m[0]!+',');
    return ChatEvent(ChatKind.highlight,text,id:_identifier(question['questionId']),
      author:_displayName(question['questionNickname']),senderId:_identifier(question['questionUid']),
      gift:GiftDetail(count:1,unitPrice:price,currency:'红豆',icon:face),priceLabel:amount+'红豆',
      sentAt:stamp,estimatedStart:start,expiresAt:end);
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    const path = '/live_chat_room_guest';
    const refused=Failure(Problem.unavailable,'房间暂未开放弹幕',joinRetryLimit:3);
    bool packet(String raw,String op)=>raw==op+path || raw.startsWith(op+path+',');
    late String channel,params;
    bool joined=false;
    final counts=<String,int>{};
    // Filtering at delivery also discards frames buffered by a paused
    // listener before a new observation retired the programme.
    final scope=site._profileVersion;
    void current() {
      if (scope!=site._profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    }
    _KilaOpening? active;
    late void Function(Failure) stop;
    return _textEvents(
      bindTerminal:(close)=>stop=close,
      ended:()=>site._openings.remove(active),
      connect:(ensureSubscribed) async {
        if (id.source!=site.id || !site.valid(id.value)) {
          throw const Failure(Problem.malformed,'克拉克拉主播不匹配');
        }
        if (expected!=null && (expected.replay || expected.channel!=id.value ||
            expected.anchor!=id.value || !Kilakila._numberId.hasMatch(expected.occurrence))) {
          throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
        }
        current();
        final opening=_KilaOpening((){
          ensureSubscribed();
          current();
        },retire:(){
          stop(const Failure(Problem.offline,'直播场次已变化，请刷新房间'));
        });
        active=opening;
        final (room,_)=await site._confirmedRoom(site.stub(id.value),opening);
        opening.ensureActive();
        channel=room.liveOccurrence;
        _matchShow(expected,channel,owner:room.userId);
        final before=expected?.started,now=room.started??opening.newerStart;
        if (before!=null && now!=null && !before.isAtSameMomentAs(now)) {
          throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
        }
        opening.newerStart??=before;
        params = 'roomId=' + channel + '&appId=111&clientType=1';
        return socket.dial(Uri.parse('wss://wim.hongrenshuo.com.cn/socket.io/?' + params + '&EIO=3&transport=websocket'),
          headers:{'Origin':'https://' + site.home,'User-Agent':site.headers['User-Agent']!});
      },
      start:(wire) {
        current();
        wire.sendText('40' + path + '?' + params + ',');
      },
      after:const Duration(seconds:8),
      join:(_) {
        if (!joined) throw const Failure(Problem.transport,'聊天订阅超时');
      },
      interval:const Duration(seconds:25),silent:const Duration(seconds:90),
      tick:(wire){ current(); wire.sendText('2'); },
      decode:(wire,raw) sync* {
        current();
        if (raw.startsWith('1') || packet(raw,'41')) {
          throw const Failure(Problem.transport,'聊天已断开');
        }
        if (packet(raw,'44')) throw refused;
        if (packet(raw,'40')) {
          if (joined) return;
          joined = true;
          yield const ChatEvent(ChatKind.connected,'已连接');
          return;
        }
        const prefix = '42' + path + ',';
        if (!raw.startsWith(prefix)) return;
        final items = _looseJson(raw.substring(prefix.length));
        if (items is! List || items.length < 2 || items[1] is! String) return;
        final envelope = _looseJson(items[1]);
        if (envelope is! Json) return;
        if (items[0] == 'connect_error') {
          if (envelope['code'] != 0) throw refused;
          if (joined) return;
          joined = true;
          yield const ChatEvent(ChatKind.connected,'已连接');
          return;
        }
        if (items.first != 'text_message') return;
        final row = _map(_map(envelope['body'])['response']);
        if (row['room_id'] != null && row['room_id'].toString() != channel) return;
        final body = _map(_looseJson(row['content']));
        final type=body['t'];
        if (type is! int) return;
        if (type==637) {
          // Here watchNumber is the live audience. The same field in
          // the HTTP room response is the cumulative viewer count.
          final encoded=body['c'];
          if (encoded is! String) return;
          final watching=_map(_looseJson(_decodeField(encoded)))['watchNumber'];
          if (watching is int && watching>=0) {
            yield ChatEvent(ChatKind.audience,'在线听众',amount:watching);
          }
          return;
        }
        final who=_displayName(body['n']),uid=_identifier(body['u']),key=_identifier(row['mid']);
        final rank=int.tryParse(_identifier(body['l']));
        final level=rank!=null && rank>0?rank:null;
        final stamp=_sentAt(row['created_at']);
        if (type == 200 && body['c'] is String && _str(body['c']).isNotEmpty) {
          yield ChatEvent(ChatKind.text,_str(body['c']),author:who,senderId:uid,id:key,
            userLevel:level,sentAt:stamp);
        } else if (type == 220 || type == 10004) {
          final gift = _map(_looseJson(body['c']));
          final label = Kilakila._label(gift['name']);
          if (label.isEmpty) return;
          final number=_integer(gift['doubleCount']),cost=_integer(gift['price']);
          final count=number!=null && number>0?number:1,price=cost!=null && cost>0?cost:0;
          final summary=type==10004;
          // A hit carries the running total price, the final line a unit price.
          final unit=summary?price:price%count==0?price~/count:null;
          final sequence=_identifier(gift['no']);
          final product=_identifier(gift['id']),receiver=Kilakila._label(gift['giftReceiverName']);
          final single=!summary && gift['isDoubleHit']!=true;
          // A 220 without a hit flag can still have its own order number.
          // Keep independent orders apart. Without a number, only combine
          // matching sends whose unit price and recipient are known alike.
          final scope=single?jsonEncode([channel,uid,if (uid.isEmpty) who,
              product.isEmpty?label:product,receiver,unit,if (unit==null) key]):'';
          final combo=sequence.isNotEmpty
              ?jsonEncode([channel,uid,single?'send':'hit',sequence])
              :single && unit!=null && (uid.isNotEmpty || who.trim().isNotEmpty)
                  ?'sender:'+jsonEncode([who,scope]):'';
          if (!single && combo.isNotEmpty) {
            // A delayed summary refreshes the combo's recency without
            // reducing its total or becoming another gift.
            final highest=counts.remove(combo)??0;
            counts[combo]=max(highest,count);
            if (counts.length>256) counts.remove(counts.keys.first);
            if (count<=highest) return;
          }
          final icon=_webUrl(gift['pic']);
          yield ChatEvent(ChatKind.gift,'送出 ' + label + ' ×' + count.toString(),author:who,senderId:uid,
            id:key,userLevel:level,sentAt:stamp,priceLabel:unit==null?price.toString()+'红豆':'',
            gift:GiftDetail(name:label,count:count,unitPrice:unit,currency:'红豆',combo:combo,summary:summary,
              productId:product,receiver:receiver,batch:sequence,hasLabel:true,
              perDelivery:single,deliveryScope:scope,
              icon:icon?.scheme=='https'?icon:null));
        } else if (const {240,300,301,532,534,706}.contains(type)) {
          final question=_question(_map(body['uc']),stamp);
          if (question!=null) yield question;
        }
      },
    ).where((_)=>active?.obsolete!=true && scope==site._profileVersion);
  }
}

class SoopChat extends _ProgrammeChat {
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
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    late String room;
    _RoomPictures? icons;
    bool joined = false;
    return _textEvents(
      connect:(ensureSubscribed) async {
        final dialer = socket;
        if (dialer is! ProtocolSockets) throw const Failure(Problem.unsupported,'客户端缺少聊天子协议');
        final channel = await site._session(id.value);
        _matchShow(expected,_str(channel['BNO']));
        unawaited(_signatureIcons(site,id.value).then<void>((table) { icons = table; }));
        final port = _number(channel['CHPT']);
        room = _str(channel['CHATNO']);
        if (port < 1 || port >= 65535 || !RegExp(r'^[0-9]{1,32}$').hasMatch(room)) {
          throw const Failure(Problem.unavailable,'场次未开通公开聊天');
        }
        ensureSubscribed();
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
              author:user,senderId:sender(start),membership:true,id:at(9).isEmpty ? '' : 'sub:' + at(9));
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
            gift:GiftDetail(name:name,count:count,unitPrice:kind == 87 ? null : 1,currency:kind == 87 ? '广告气球' : '星气球'));
        }
      },
    );
  }
}
