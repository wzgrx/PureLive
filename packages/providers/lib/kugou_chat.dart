part of 'astra_providers.dart';

/// A raw Snappy block starts with the decoded length as a varint. Validate
/// both buffers before every run. Copies can overlap their own output.
Uint8List _snappyBlock(Uint8List data) {
  var input = 0;
  int little(int n) {
    if (n < 1 || n > 4 || input+n > data.length) throw const FormatException();
    int result = 0;
    for (int i=0; i<n; i++) { result |= data[input++] << (i*8); }
    return result;
  }
  int length = 0;
  for (int shift=0;;shift+=7) {
    if (shift > 21) throw const FormatException();
    final b = little(1);
    length |= (b & 127) << shift;
    if (b < 128) break;
  }
  if (length <= 0 || length > 4194304) throw const FormatException();
  final result = Uint8List(length);
  int out = 0;
  while (input < data.length) {
    final token = little(1);
    final kind = token & 3;
    final value = token >> 2;
    if (kind == 0) {
      final n = (value < 60 ? value : little(value-59)) + 1;
      if (out+n > length || input+n > data.length) throw const FormatException();
      result.setRange(out,out+n,data,input);
      input+=n;
      out+=n;
    } else {
      final count = kind == 1 ? 4+(value & 7) : value+1;
      final gap = kind == 1 ? ((token & 224)<<3) | little(1) : little(kind == 2 ? 2 : 4);
      if (gap == 0 || gap > out || out + count > length) throw const FormatException();
      for (int j=0;j<count;j++) { result[out] = result[out-gap]; out++; }
    }
  }
  if (out != length) throw const FormatException();
  return result;
}

class KugouChat extends _ProgrammeChat {
  KugouChat(this.site,this.socket,this.gunzip);
  final KugouLive site;
  final Sockets socket;
  final List<int> Function(Uint8List) gunzip;

  // Uri.port returns zero for wss without an explicit port. The scheduler
  // normally omits :443. Resolve it before the transport sees the address.
  static Uri? chatEndpoint(String address) {
    final uri = Uri.tryParse('wss://' + address);
    if (uri == null || !uri.host.endsWith('.kugou.com') || uri.userInfo.isNotEmpty ||
        uri.hasFragment || uri.hasQuery || uri.hasPort && uri.port != 443) return null;
    return uri.hasPort ? uri : uri.replace(port:443);
  }

  static Uint8List _send(int cmd,Map<int,Object> values) {
    final body = _Packet.encode({7:_Packet.encode({1:cmd,...values})});
    final bytes = Uint8List(body.length+18);
    ByteData.sublistView(bytes)
      ..setUint8(0,100)..setUint16(1,3)..setUint8(3,1)
      ..setUint16(4,12)..setUint32(6,cmd)..setUint32(10,body.length);
    bytes.setAll(18,body);
    return bytes;
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    late String guest;
    final number = int.parse(id.value);
    bool joined = false;
    return _byteEvents(
      connect:(ensureSubscribed) async {
        final room = await site.status(site.stub(id.value));
        if (room.status != Broadcast.live) throw const Failure(Problem.offline,'当前直播未开始');
        _matchShow(expected,room.liveOccurrence,owner:room.userId);
        final params = {'_p':'0','_v':'7.0.0','pv':'20240801','rid':id.value,
            'clienttime':DateTime.now().millisecondsSinceEpoch.toString(),'cid':'100','at':'102'};
        final keys = params.keys.toList()..sort();
        final query = keys.map((k) => k + '=' + params[k]!).join('&') + r'$_fan_xing_$';
        params['sign'] = md5.convert(utf8.encode(query)).toString().substring(8,24);
        ensureSubscribed();
        final response = await site.http.read(
          Uri.https(KugouLive._api,'/socket_scheduler/pc/binary/v2/address.jsonp',params),
          headers:{...site.headers,'Origin':'https://' + site.home,'Referer':'https://' + site.home + '/' + id.value});
        final info = site._content(_map(_looseJson(response)));
        guest = _str(info['soctoken']);
        if (!RegExp(r'^[!-~]{1,1024}$').hasMatch(guest)) throw const Failure(Problem.unavailable,'酷狗聊天未开放');
        for (final addr in _rows(info['addrs']).take(4)) {
          ensureSubscribed();
          final endpoint = chatEndpoint(_str(addr['host']));
          if (endpoint == null) continue;
          try {
            return await socket.dial(endpoint,headers:{'User-Agent':site.headers['User-Agent']!,
              'Origin':'https://' + site.home});
          } catch (_) { continue; }
        }
        throw const Failure(Problem.transport,'未连接酷狗聊天频道');
      },
      start:(s) {
        s.write(_send(201,{2:number,3:0,4:'',6:1010,7:7,10:_visitorUuid(),
          12:20240801,13:0,14:100,15:guest,18:_visitorUuid(),23:'',29:0,38:'-'}));
        guest = '';
      },
      interval:const Duration(seconds:10),silence:const Duration(seconds:50),
      ping:(s) {
        if (!joined) throw const Failure(Problem.transport,'聊天入场超时');
        s.write(const [100,0,1,0]);
      },
      decode:(s,payload) sync* {
        if (payload.length < 10 || payload.length > 4194304 || payload[0] != 100 || payload[3] == 0) return;
        final bytes = payload is Uint8List ? payload : Uint8List.fromList(payload);
        final header = ByteData.sublistView(bytes);
        final from = 6+header.getUint16(4),cmd = header.getUint32(6);
        if (from < 10 || from >= bytes.length || !const {901,501,400305,301005,601}.contains(cmd)) return;
        final envelope = _Packet(Uint8List.sublistView(bytes,from));
        final wire = envelope.bytes(7);
        if (wire == null) return;
        final body = switch (envelope.integer(5) ?? 0) {
          0 => wire,1 => gunzip(wire),2 => _snappyBlock(wire),_ => throw const FormatException(),
        };
        final raw = envelope.integer(6) == 1 ? _normalize(cmd,_Packet(body)) : _map(jsonDecode(utf8.decode(body)));
        if (cmd == 901 && _number(raw['type']) == 1) {
          if (_number(raw['status']) != 1) throw const Failure(Problem.unavailable,'酷狗暂未接受访客');
          if (!joined) yield const ChatEvent(ChatKind.connected,'已连接');
          joined = true;
          return;
        }
        if (!joined) return;
        final key = envelope.text(4);
        if (cmd == 601 && envelope.integer(2) == 1) {
          s.write(_send(211,{2:number,3:0,4:envelope.text(1),5:key,6:envelope.integer(3) ?? 0}));
        }
        final outer = _number(raw['roomid']);
        if (outer != 0 && number != outer) return;
        final info = _map(raw['content']);
        if (info.isEmpty) return;
        if (cmd == 301005 && info['actionId'] == 'roomAuNumber') {
          final stats = _map(info['data']);
          for (final (field,label) in const [('count','在线观众'),('visited','累计观看')]) {
            final value = int.tryParse(_str(stats[field]));
            if (value != null && value >= 0) yield ChatEvent(ChatKind.audience,label,amount:value);
          }
          return;
        }
        String plain(Object? value) => _str(value).replaceAll(RegExp(r'[\u2027-\u202e]'),'').trim();
        final author = plain(info['sendername']);
        final source = _number(info['senderid']) > 0 ? info : raw;
        final alias = _map(raw['sinfo']);
        final uid = _number(alias['ck']) == 1 || _number(info['mysticStatus']) == 1 ?
            _str(alias['ckid']) : _str(source['senderid']);
        final tier = _number(info['senderrichlevelV2']);
        final level = tier > 0 ? tier : _number(info['senderrichlevel']);
        if (cmd == 601) {
          final target = _number(info['roomid']);
          if (target != 0 && target != number || _number(info['giftid']) < 1) return;
          final group = [_str(info['comboIdV2']),_str(info['comboId'])].where((id) => id.isNotEmpty && id != '0').firstOrNull;
          final count = max(_number(info['num']),_number(info['comboGiftSum'])).clamp(1,1000000);
          final price = int.tryParse(_str(info['price']));
          final image = _str(info['image']);
          final title = _firstLabel([plain(info['giftname']),'礼物']);
          final recipient=plain(info['receivername']);
          final receiver=_str(info['receiverid']);
          final chain=group==null?'':jsonEncode([uid,info['giftid'],receiver,recipient,group]);
          yield ChatEvent(ChatKind.gift,'送出 $title ×$count',senderId:uid,author:author,userLevel:level,
            id:key,gift:GiftDetail(name:title,count:count,receiver:recipient,combo:chain,
              currency:'星币',unitPrice:price == null || price < 0 ? null : price,
              icon:_chatImage(image.startsWith('/') && !image.startsWith('//') ? 'https://s4fx.kgimg.com'+image : image,
                const ['kgimg.com','kugou.com'])));
        } else if (cmd == 501 || cmd == 400305) {
          if (_number(raw['receiverid']) != 0 || _number(raw['senderid']) < 0 || _number(info['privateType']) == 1) return;
          if (cmd == 400305) {
            final from = _map(raw['source']);
            final other = _number(from['roomid']);
            if (other <= 0 || other == number || _number(from['tags']).isEven) return;
          }
          final text = plain(info['chatmsg']);
          if (text.isEmpty || text.length > 8192) return;
          final badge = _map(_map(_looseJson(raw['ext']))['intimacyVo']);
          final seq = _number(info['seq']);
          final lit = _number(badge['lightUp']) > 0;
          yield ChatEvent(ChatKind.text,text,author:author,senderId:uid,
            id:key.isNotEmpty || seq <= 0 || uid.isEmpty ? key : '$uid/$seq',
            userLevel:level,badge:lit ? _str(badge['nameplate']) : '',
            fansLevel:lit ? _number(badge['level']) : null);
        }
      },
    );
  }

  static Json _normalize(int cmd,_Packet body) {
    if (cmd == 901) return {'type':body.integer(2),'status':body.integer(4)};
    if (body.integer(16) != 1) return const {};
    final content = body.field(2);
    final frame = <String,Object?>{'roomid':body.integer(3),'receiverid':body.integer(4),'senderid':body.integer(6)};
    if (cmd == 601) {
      frame['content'] = {
        'giftid':content.integer(2),'giftname':content.text(3),'num':content.integer(4),
        'price':content.integer(5),'image':content.text(8),'roomid':content.integer(12),
        'senderid':content.integer(13),'sendername':content.text(15),'senderrichlevel':content.integer(17),
        'receiverid':content.integer(18),'receivername':content.text(19),
        'comboId':content.text(26),'comboIdV2':content.text(28),'comboGiftSum':content.integer(75),
        'mysticStatus':content.integer(38),'senderrichlevelV2':content.integer(78),
      };
    } else if (cmd == 501 || cmd == 400305) {
      final mark = body.field(14).field(39);
      frame['ext'] = {'intimacyVo':{'level':mark.integer(1),'nameplate':mark.text(2),'lightUp':mark.integer(5)}};
      frame['source'] = {'roomid':body.field(18).integer(1),'tags':body.field(18).integer(2)};
      frame['sinfo'] = {'ck':body.field(15).integer(5),'ckid':body.field(15).text(8)};
      frame['content'] = {'chatmsg':content.text(1),'senderid':content.integer(2),
        'sendername':content.text(4),'senderrichlevel':content.integer(5),'seq':content.integer(13),
        'senderrichlevelV2':content.integer(25)};
    }
    return frame;
  }
}
