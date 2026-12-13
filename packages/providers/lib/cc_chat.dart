part of 'astra_providers.dart';

/// The two outbound public-channel requests need only small maps with
/// string keys and non-negative integers. Preserve integer identity fields.
Uint8List _ccFrame(int group,int command,[Json fields = const {}]) {
  final out = BytesBuilder(copy:false);
  final header = ByteData(8)
    ..setUint16(0,group,Endian.little)
    ..setUint16(2,command,Endian.little);
  out.add(header.buffer.asUint8List());
  void put(Object? value) {
    if (value is int && value >= 0) {
      if (value < 128) {
        out.addByte(value);
      } else if (value < 65536) {
        out.addByte(0xcd);
        out.add((ByteData(2)..setUint16(0,value)).buffer.asUint8List());
      } else if (value <= 0xffffffff) {
        out.addByte(0xce);
        out.add((ByteData(4)..setUint32(0,value)).buffer.asUint8List());
      } else {
        out.addByte(0xcf);
        out.add((ByteData(8)..setUint64(0,value)).buffer.asUint8List());
      }
    } else if (value is String) {
      final bytes = utf8.encode(value);
      if (bytes.length < 32) {
        out.addByte(0xa0 + bytes.length);
      } else if (bytes.length < 256) {
        out.add([0xd9,bytes.length]);
      } else {
        throw const FormatException();
      }
      out.add(bytes);
    } else if (value is Map && value.length <= 15) {
      out.addByte(0x80 + value.length);
      for (final pair in value.entries) {
        put(pair.key);
        put(pair.value);
      }
    } else {
      throw const FormatException();
    }
  }
  put(fields);
  return out.takeBytes();
}

/// MessagePack field numbers and field names can coexist in the same map.
class _CcData {
  _CcData(this.bytes):data=ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData data;
  int offset = 0,remaining = 50000;
  int take(int n) {
    if (n < 0 || n > bytes.length-offset) throw const FormatException();
    offset += n;
    return offset-n;
  }
  int count(int width) => switch (width) {
    1 => data.getUint8(take(1)),
    2 => data.getUint16(take(2)),
    _ => data.getUint32(take(4)),
  };
  Object? unpack([int depth = 0]) {
    if (--remaining < 0 || depth > 18) throw const FormatException();
    final code = count(1);
    if (code <= 127) return code;
    if (code >= 224) return code-256;
    if (code >= 160 && code < 192 || code >= 217 && code <= 219) {
      final length = code < 192 ? code-160 : count(1 << (code-217));
      return utf8.decode(Uint8List.sublistView(bytes,take(length),offset),allowMalformed:true);
    }
    if (code < 160 || code >= 220) {
      final map = code < 144 || code >= 222;
      final n = code < 160 ? (code & 15) : count(code.isEven ? 2 : 4);
      if (n > 8192 || n > remaining) throw const FormatException();
      if (!map) return [for (var i=0;i<n;i++) unpack(depth+1)];
      final fields = <Object,Object?>{};
      for (int i=0;i<n;i++) {
        final key = unpack(depth+1),value = unpack(depth+1);
        if (key is int || key is String) fields[key!] = value;
      }
      return fields;
    }
    if (code >= 196 && code <= 201) {
      final n = count(1 << ((code-196)%3));
      take(n + (code > 198 ? 1 : 0));
      return null;
    }
    if (code >= 212 && code <= 216) {
      take(1 + (1 << (code-212)));
      return null;
    }
    return switch(code) {
      192 => null,194 => false,195 => true,
      202 => data.getFloat32(take(4)),203 => data.getFloat64(take(8)),
      204 => count(1),205 => count(2),206 => count(4),207 => data.getUint64(take(8)),
      208 => data.getInt8(take(1)),209 => data.getInt16(take(2)),
      210 => data.getInt32(take(4)),211 => data.getInt64(take(8)),
      _ => throw const FormatException(),
    };
  }
}

class CcChat implements LiveChat {
  CcChat(this.site,this.sockets);
  final NeteaseCC site;
  final Sockets sockets;

  static String _visitor() {
    final random = Random.secure();
    final digits = List.generate(16,(_) => random.nextInt(256));
    digits[6] = 0x40 | (digits[6] & 15);
    digits[8] = 0x80 | (digits[8] & 63);
    final key = StringBuffer();
    for (final (i,n) in digits.indexed) {
      if (const {4,6,8,10}.contains(i)) key.write('-');
      key.write(n.toRadixString(16).padLeft(2,'0'));
    }
    return key.toString();
  }

  static ChatEvent? _present(Map row,int host) {
    if (host <= 0 || _number(row['toid']) != host || {true,1,'1'}.contains(row['hide_chat_msg'])) return null;
    final sku = _str(row['saleid']),uid = _str(row['fromid']);
    if (sku.isEmpty || uid.isEmpty) return null;
    int count = _number(row['num']);
    final digits = _str(row['key']);
    if (row['num'] is String && digits.isNotEmpty) {
      final coded = _str(row['num']);
      if (coded.length > 9 || digits.length != 10 || digits.split('').toSet().length != 10) return null;
      count = 0;
      for (final ch in coded.split('')) {
        final value = digits.indexOf(ch);
        if (value < 0) return null;
        count = count*10 + value;
      }
    }
    if (count < 1 || count > 1000000) return null;
    final title = _firstLabel([row['gift_name'],'礼物']);
    final combo = _str(row['comboid']);
    return ChatEvent(ChatKind.gift,'送出 $title ×$count',senderId:uid,author:_str(row['fromnick']),
      gift:GiftDetail(count:count,combo:combo.isEmpty ? '' : '$uid/$host/$sku/$combo',
        icon:_chatImage(row['icon'] ?? row['pic'],const ['163.com','126.net','netease.com'])));
  }

  @override
  Stream<ChatEvent> listen(RoomId id) {
    final trace = _visitor();
    final account = '$trace@web.cc.163.com';
    final agent = site.headers['User-Agent']!;
    late int anchor,channel,room,category;
    bool joined = false;
    return _byteEvents(
      connect:() async {
        final lookup = await site.data('api.cc.163.com','/v1/activitylives/anchor/lives',{'anchor_ccid':id.value});
        final broadcast = _map(_map(lookup['data'])[id.value]);
        channel = _number(broadcast['channel_id']);
        if (lookup['code'] != 'OK' || channel <= 0) throw const Failure(Problem.offline,'主播未开播');
        final live = await site.data(site.home,'/live/channel/',{'channelids':'$channel'});
        final row = _rows(live['data']).firstOrNull;
        if (row == null || _number(row['status']) != 1 || _number(row['nolive']) == 1 ||
            _str(row['ccid'] ?? row['cuteid']) != id.value ||
            _number(row['channel_id'] ?? row['channelid'] ?? row['cid']) != channel) {
          throw const Failure(Problem.offline,'网易 CC 直播场次已变更');
        }
        room = _number(row['room_id'] ?? row['roomid']);
        category = int.tryParse(_str(row['gametype'])) ?? -1;
        anchor = _number(row['uid']);
        if (category < 0 || room <= 0) throw const Failure(Problem.unavailable,'缺少频道资料');
        return sockets.dial(Uri.parse('wss://weblink.cc.163.com/'),
          headers:{'Origin':'https://cc.163.com','User-Agent':agent});
      },
      start:(s) => s.write(_ccFrame(6144,2,{
        'web-cc':DateTime.now().millisecondsSinceEpoch,'page_uuid':trace,
        'account_id':account,'macAdd':account,'device_token':account,
        'webccType':8382,'client_type':8382,'client_source':8382,
        'memory':1,'version':1,'system':'win',
        'update_req_info':{'22':1280,'23':720,'24':'web','25':'Windows NT',
          '29':'163_cc','30':'','31':agent,'39':0},
      })),
      interval:const Duration(seconds:25),silence:const Duration(seconds:80),
      ping:(s) {
        if (!joined) throw const Failure(Problem.transport,'CC 频道未确认进房');
        s.write(_ccFrame(6144,5));
      },
      decode:(s,payload) sync* {
        if (payload.length < 9 || payload.length > 2097152) return;
        final bytes = payload is Uint8List ? payload : Uint8List.fromList(payload);
        final h = ByteData.sublistView(bytes);
        final svc = h.getUint16(0,Endian.little),cmd = h.getUint16(2,Endian.little);
        final flag = h.getUint32(4,Endian.little);
        Uint8List data;
        if (flag == 0) {
          data = Uint8List.sublistView(bytes,8);
        } else if (flag == 1 && bytes.length >= 12 && h.getUint32(8,Endian.little) == bytes.length-12) {
          final raw = sockets.inflate(Uint8List.sublistView(bytes,12),maxBytes:2097152);
          data = raw is Uint8List ? raw : Uint8List.fromList(raw);
        } else { return; }
        final packet = _CcData(data).unpack();
        if (packet is! Map) return;
        if (svc == 6144 && cmd == 2) {
          if (packet['result'] != 0) throw const Failure(Problem.unavailable,'CC 暂不接收访客');
          s.write(_ccFrame(513,4));
          s.write(_ccFrame(512,1,{'roomId':room,'cid':channel,'gametype':category,'account_id':account,
            'client_type':4000,'hall_version':1,'motive':'','recom_token':''}));
        } else if (svc == 512 && cmd == 1) {
          if (packet['result'] != 0) throw const Failure(Problem.unavailable,'CC 频道暂时不可用');
          if (packet['roomId'] == room && packet['cid'] == channel && !joined) {
            joined = true;
            yield const ChatEvent(ChatKind.connected,'已连接');
          }
        } else if (joined && (svc == 40961 || svc == 41016) && cmd == 4) {
          final gift = svc == 40961 ? packet : packet['data'];
          if (gift is Map) {
            final event = _present(gift,anchor);
            if (event != null) yield event;
          }
        } else if (joined && (svc == 515 && cmd == 32785 || svc == 535 && cmd == 32769)) {
          final rows = packet['msg'];
          if (rows is! List) return;
          for (final row in rows.whereType<Map>().take(1024)) {
            final text = _str(row[4]);
            if (text.isEmpty || text.length > 8192) continue;
            final details = _looseJson(row[7]);
            final name = svc == 535 && details is Map ? _str(details['nickname']) : _str(row[197]);
            if (name.length <= 512) yield ChatEvent(ChatKind.text,text,author:name,
                senderId:_str(row['uid']),id:_str(row['msgid']));
          }
        }
      },
    );
  }
}
