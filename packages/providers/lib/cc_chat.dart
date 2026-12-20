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
      } else if (value < 256) {
        out.addByte(0xcc);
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
  // On native Dart an unsigned 64-bit delivery number may exceed the
  // signed int range. Preserve its decimal digits for de-duplication,
  // including when the other service sends the same ID as text.
  Object _unsigned64() {
    final at=take(8);
    final hi=data.getUint32(at);
    if (hi<0x80000000) return data.getUint64(at);
    return ((BigInt.from(hi)<<32) | BigInt.from(data.getUint32(at+4))).toString();
  }
  Object? unpack([int depth = 0]) {
    if (--remaining < 0 || depth > 18) throw const FormatException();
    final code = count(1);
    if (code <= 127) return code;
    if (code >= 224) return code-256;
    if (code >= 160 && code < 192 || code >= 217 && code <= 219) {
      final length = code < 192 ? code-160 : count(1 << (code-217));
      return utf8.decode(Uint8List.sublistView(bytes,take(length),offset));
    }
    if (code < 160 || code >= 220) {
      final map = code < 144 || code >= 222;
      final n = code < 160 ? (code & 15) : count(code.isEven ? 2 : 4);
      if (n > 8192 || n > remaining) throw const FormatException();
      if (!map) return [for (var i=0;i<n;i++) unpack(depth+1)];
      final fields = <Object,Object?>{};
      for (int i=0;i<n;i++) {
        final key = unpack(depth+1);
        if (key is! int && key is! String || fields.containsKey(key)) throw const FormatException();
        fields[key!] = unpack(depth+1);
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
    if (code==202 || code==203) {
      final value=code==202?data.getFloat32(take(4)):data.getFloat64(take(8));
      if (!value.isFinite) throw const FormatException();
      return value;
    }
    return switch(code) {
      192 => null,194 => false,195 => true,
      204 => count(1),205 => count(2),206 => count(4),207 => _unsigned64(),
      208 => data.getInt8(take(1)),209 => data.getInt16(take(2)),
      210 => data.getInt32(take(4)),211 => data.getInt64(take(8)),
      _ => throw const FormatException(),
    };
  }
}

class CcChat implements BroadcastChat {
  CcChat(this.site,this.sockets);
  final NeteaseCC site;
  final Sockets sockets;

  static String _field(Object? value) => value is String || value is int ? _str(value) : '';

  static String _delivery(Object? raw) {
    final id=_field(raw);
    return id=='0'?'':id;
  }

  static bool _hiddenGift(Map row) {
    final hidden=row['hide_chat_msg'];
    return hidden==true || hidden==1 ||
        hidden is String && const {'true','1'}.contains(hidden.trim().toLowerCase());
  }

  static ChatEvent? _present(Map row,String host,String publicRoom,_CcGiftBook book) {
    if (host.isEmpty || _occurrenceNumber(row['toid'])!=host || _hiddenGift(row)) return null;
    final sku = _field(row['saleid']),uid = _field(row['fromid']);
    if (sku.isEmpty || sku.length>64 || uid.isEmpty) return null;
    final raw=row['num'];
    if (raw is! int && (raw is! String || raw.length>9)) return null;
    int count = raw is int?raw:0;
    final digits = row['key'];
    if (raw is String && digits!=null && digits!='') {
      if (digits is! String || digits.length != 10 || digits.split('').toSet().length != 10) return null;
      count = 0;
      for (final ch in raw.split('')) {
        final value = digits.indexOf(ch);
        if (value < 0) return null;
        count = count*10 + value;
      }
    } else if (raw is String) {
      if (!RegExp(r'^[0-9]{1,9}$').hasMatch(raw)) return null;
      count=int.parse(raw);
    }
    if (count < 1 || count > 1000000) return null;
    final title=_field(row['gift_name']);
    final receiver=_field(row['tonick']);
    final combo=_delivery(row['comboid']),author=_field(row['fromnick']);
    final message=_delivery(row['sn_id']);
    if (title.length>512 || author.length>512 || receiver.length>512 ||
        combo.length>128 || uid.length>128 || message.length>256) return null;
    const imageHosts=['163.com','126.net','netease.com'];
    // Only comboid links different sends. Without it, two notifications
    // with the same serial can still complete a single receipt, but a
    // different serial must not inherit that receipt's quantity or caption.
    final scope=jsonEncode([publicRoom,uid,host,sku]);
    // Anonymous sends must never combine across people on a shared batch
    // number. A serial still allows a fuller copy of the same send.
    final chain=uid!='0' && combo.isNotEmpty?'cc:'+jsonEncode([publicRoom,uid,host,sku,combo]):
        message.isNotEmpty?'cc:delivery:'+jsonEncode([publicRoom,uid,host,sku,message]):'';
    final meta=book.caption(chain:chain,scope:scope,batch:combo,count:count,sku:sku,serial:message,
        title:title,sender:author,receiver:receiver,
        icon:_chatImage(row['icon'],imageHosts)??_chatImage(row['pic'],imageHosts));
    if (meta==null) return null;
    return ChatEvent(ChatKind.gift,'送出 '+meta.name+' ×'+count.toString(),
      senderId:uid,author:meta.sender,id:message,
      gift:GiftDetail(name:meta.name,count:count,receiver:meta.receiver,combo:chain,icon:meta.icon,
          perDelivery:true,productId:sku,batch:combo,
          deliveryScope:scope,hasLabel:_CcGiftBook.named(sku,title)));
  }

  @override
  ChatBroadcast address(Room playback)=>(
    room:playback.chatRoom,channel:playback.userId,anchor:playback.facts?.anchorId??'',started:playback.started,
    occurrence:playback.liveOccurrence,replay:playback.status==Broadcast.replay || playback.listingNotice==ListingNotice.carousel,
  );

  @override
  Stream<ChatEvent> listen(RoomId id)=>_open(id,null);

  @override
  Stream<ChatEvent> listenFor(ChatBroadcast broadcast)=>_open(broadcast.room,broadcast);

  void _checkProgramme(ChatBroadcast expected,int channel,Json row) {
    final started=site._start(row['startat']);
    final title=_hostName(_firstLabel([row['title'],row['live_title']]),'');
    final expectedStart=expected.started;
    if (expected.channel!=channel.toString() ||
        expected.anchor.isNotEmpty && expected.anchor!=_occurrenceNumber(row['uid']) ||
        expectedStart!=null && (started==null || !expectedStart.isAtSameMomentAs(started)) ||
        expected.occurrence.isNotEmpty && expected.occurrence!=started?.millisecondsSinceEpoch.toString() ||
        expected.replay!=site._rerun(title)) {
      throw const Failure(Problem.offline,'网易 CC 直播场次已变更，请刷新房间');
    }
  }

  Stream<ChatEvent> _open(RoomId id,ChatBroadcast? expected) {
    final trace = _visitorUuid();
    final account = '$trace@web.cc.163.com';
    final agent = site.headers['User-Agent']!;
    final transport=sockets;
    final codec=transport is CompressedSockets?transport.detachedCodec:null;
    late final _CcDecoder decoder;
    late final _CcWatch watch;
    bool finishIfChanged(EventSink<ChatEvent> sink) {
      if (!watch.stale) return false;
      sink.addError(watch.currentProfile()
          ?const Failure(Problem.offline,'网易 CC 直播场次已变更，请刷新房间')
          :const Failure(Problem.cancelled,'账号已更改，请刷新房间'));
      sink.close();
      return true;
    }
    return _byteEvents(
      connect:(ensureSubscribed) async {
        watch=site._watch(id.value);
        try {
          if (id.source!=site.id) throw const Failure(Problem.malformed,'网易 CC 弹幕房间来源不符');
          final station=await site._station(id.value,watch,expected:expected,ensureSubscribed:ensureSubscribed);
          ensureSubscribed();
          final row=station?.row;
          if (station==null || row==null || _hostState(row['status'])!=Broadcast.live) {
            throw const Failure(Problem.offline,'网易 CC 主播未开播');
          }
          final channel=station.channel;
          if (NeteaseCC._channelId(row)!=channel) {
            throw const Failure(Problem.malformed,'网易 CC 弹幕频道未确认');
          }
          if (expected!=null) _checkProgramme(expected,channel,row);
          // S05 can publish the internal room on the first lookup alone.
          // _readStation accepts that fallback only for the same public
          // presenter and channel, after rejecting conflicting room IDs.
          // The gift recipient still needs independent evidence on the row.
          final room=int.tryParse(station.roomId)??0;
          final category = int.tryParse(_str(row['gametype'])) ?? -1;
          final anchor = _occurrenceNumber(row['uid']);
          if (category < 0 || room <= 0) throw const Failure(Problem.unavailable,'缺少频道资料');
          decoder=_CcDecoder(id.value,room,channel,anchor,[
            _ccFrame(513,4),
            _ccFrame(512,1,{'roomId':room,'cid':channel,'gametype':category,'account_id':account,
              'client_type':4000,'hall_version':1,'motive':'','recom_token':''}),
          ]);
          final socket=await sockets.dial(Uri.parse('wss://weblink.cc.163.com/'),
            headers:{'Origin':'https://cc.163.com','User-Agent':agent});
          return _CcChannel(socket,watch);
        } catch (_) {
          watch.close();
          rethrow;
        }
      },
      start:(s) => s.write(_ccFrame(6144,2,{
        'web-cc':DateTime.now().millisecondsSinceEpoch,'page_uuid':trace,
        'account_id':account,'macAdd':account,'device_token':account,
        'webccType':8382,'client_type':8382,'client_source':8382,
        'memory':1,'version':1,'system':'win',
        'update_req_info':{'22':1280,'23':720,'24':'web','25':'Windows NT',
          '29':'163_cc','30':'','31':agent,'39':0},
      })),
      readyWithin:const Duration(seconds:15),
      interval:const Duration(seconds:30),silence:const Duration(seconds:80),
      ping:(s) => s.write(_ccFrame(6144,5)),
      schedule:codec==null?null:()=>_FrameLane.cc(decoder,codec),
      decode:codec!=null?null:(socket,payload)=>decoder.direct(socket,payload,sockets),
    ).transform(StreamTransformer<ChatEvent,ChatEvent>.fromHandlers(
      handleData:(event,sink) {
        // The channel can change while FrameLane is decoding the last batch.
        if (!finishIfChanged(sink)) sink.add(event);
      },
      handleError:(error,stack,sink) {
        // A deliberate close must not reconnect a recorder to the next show.
        if (!finishIfChanged(sink)) sink.addError(error,stack);
      },
    ));
  }
}

final class _CcChannel implements Duplex {
  _CcChannel(this.socket,this.watch) {
    if (!watch.stale) watch.timeline.channels.add(_retire);
  }
  final Duplex socket;
  final _CcWatch watch;
  Future<void>? _closing;
  void _retire()=>close().ignore();
  @override
  Stream<List<int>> get frames=>socket.frames;
  @override
  void write(List<int> data) {
    // A dial started in the previous programme can also finish late.
    watch.check(chat:true);
    socket.write(data);
  }
  @override
  Future<void> close() {
    watch.timeline.channels.remove(_retire);
    watch.close();
    return _closing??=Future<void>.sync(socket.close);
  }
}

/// All state below belongs to exactly one public room subscription. Only
/// identifiers and the two prepared join frames cross the isolate boundary.
/// The socket, cookies and playback services stay with their owner.
final class _CcDecoder {
  _CcDecoder(this.publicRoom,this.room,this.channel,this.anchor,this._join);

  static const limit=2*1024*1024;
  final String publicRoom;
  final int room,channel;
  final String anchor;
  final List<Uint8List> _join;
  final _gifts=_CcGiftBook();
  bool registered=false,joined=false;
  static const _rooms=['room_id','roomid','roomId'];
  static const _channels=['channel_id','channelid','channelId'];
  static const _pairedChannels=[..._channels,'cid'];

  // A conflicting pair of aliases makes the combined identifier null, just
  // like an omitted field. A positive reference to a different destination
  // must still disqualify that reply before acting on its result.
  static bool _otherTarget(Map packet,List<String> names,int expected) {
    for (final name in names) {
      final id=_occurrenceNumber(packet[name]);
      if (id.isNotEmpty && id!=expected.toString()) return true;
    }
    return false;
  }

  // Some relays attach the destination to the outer packet, others to
  // individual deliveries. A batch can include site-wide notifications.
  // Do not learn labels, icons, or delivery IDs from a different channel.
  bool _addressedHere(Map fields) {
    final numbered=_rooms.any((name)=>fields[name]!=null && fields[name]!='');
    if (numbered) {
      final target=NeteaseCC._identifier(fields,_rooms);
      // Unlike a join ACK, the optional display room may use the public ID.
      if (target==null || target!=room && target.toString()!=publicRoom) return false;
    }
    // A bare 'cid' can be ambiguous outside a join ACK. Interpret it as
    // a route only when accompanied by its room, as in the join pair.
    if (_channels.any((name)=>fields[name]!=null && fields[name]!='') ||
        numbered && fields['cid']!=null && fields['cid']!='') {
      final names=numbered?_pairedChannels:_channels;
      if (NeteaseCC._identifier(fields,names)!=channel) return false;
    }
    return true;
  }

  // Also used for the basic Sockets implementation without a detached codec.
  Iterable<ChatEvent> direct(Duplex socket,List<int> payload,Sockets transport) sync* {
    if (payload.length<9 || payload.length>limit) return;
    final bytes=payload is Uint8List?payload:Uint8List.fromList(payload);
    final batch=decode(bytes,(raw,maximum)=>transport.inflate(raw,maxBytes:maximum));
    for (final reply in batch.replies) { socket.write(reply); }
    yield* batch.messages;
  }

  _Decoded decode(Uint8List bytes,List<int> Function(List<int>,int) inflate) {
    if (bytes.length<9 || bytes.length>limit) return const _Decoded();
    final h=ByteData.sublistView(bytes);
    final svc=h.getUint16(0,Endian.little),cmd=h.getUint16(2,Endian.little);
    final registration=!registered && svc==6144 && cmd==2;
    final entry=registered && svc == 512 && cmd == 1;
    final gift=joined && (svc==40961 || svc==41016) && cmd==4;
    final chat=joined && (svc==515 && cmd==32785 || svc==535 && cmd==32769);
    // Ignore unknown services, banners and pre-join chat before inflating.
    if (!registration && !entry && !gift && !chat) return const _Decoded();
    final flag=h.getUint32(4,Endian.little);
    final Uint8List data;
    if (flag==0) {
      data=Uint8List.sublistView(bytes,8);
    } else if (flag==1 && bytes.length>12 && h.getUint32(8,Endian.little)==bytes.length-12) {
      final raw=inflate(Uint8List.sublistView(bytes,12),limit);
      if (raw.isEmpty || raw.length>limit) return const _Decoded();
      data=raw is Uint8List?raw:Uint8List.fromList(raw);
    } else {
      return const _Decoded();
    }
    final reader=_CcData(data);
    final packet=reader.unpack();
    if (packet is! Map || reader.offset!=data.length) return const _Decoded();
    if (registration) {
      if (CcChat._field(packet['result'])!='0') throw const Failure(Problem.unavailable,'CC 暂不接收访客');
      registered=true;
      return _Decoded(replies:_join);
    }
    // The join acknowledgement uses an internal room/channel pair.
    // Ignore another channel's response before interpreting its result.
    // An unscoped denial of our own pending join must still surface.
    if (entry) {
      final replyRoom=NeteaseCC._internalRoomId(packet),replyChannel=NeteaseCC._channelId(packet);
      // A relay's channelId can contradict cid even when cid itself is
      // valid. It can disqualify a reply, never confirm a join by itself.
      if (_otherTarget(packet,_rooms,room) || _otherTarget(packet,_pairedChannels,channel)) {
        return const _Decoded();
      }
      if (CcChat._field(packet['result'])!='0') throw const Failure(Problem.unavailable,'CC 频道暂时不可用');
      if (replyRoom!=room || replyChannel!=channel) {
        return const _Decoded();
      }
      final notify=!joined;
      joined=true;
      final viewers=Room.count(packet['usercount']);
      return _Decoded(messages:[
        if (notify) const ChatEvent(ChatKind.connected,'已连接'),
        if (viewers!=null)
          ChatEvent(ChatKind.audience,'在线观众',amount:viewers),
      ]);
    }
    if (!_addressedHere(packet)) return const _Decoded();
    if (gift) {
      final value=svc==40961?packet:packet['data'];
      if (value is! Map) return const _Decoded();
      if (svc==41016) {
        // The relay envelope may suppress a notification independently
        // of its payload. A conflicting recipient cannot teach the gift
        // book a label or consume a serial intended for the local room.
        if (!_addressedHere(value) || CcChat._hiddenGift(packet)) return const _Decoded();
        final recipient=packet['toid'];
        if (recipient!=null && recipient!='' && _occurrenceNumber(recipient)!=anchor) {
          return const _Decoded();
        }
      }
      final event=CcChat._present(value,anchor,publicRoom,_gifts);
      return _Decoded(messages:[if (event!=null) event]);
    }
    final rows=packet['msg'];
    if (rows is! List || rows.length>1024) return const _Decoded();
    final messages=<ChatEvent>[];
    for (final row in rows.whereType<Map>()) {
      final event=_text(row,svc);
      if (event!=null) messages.add(event);
    }
    return _Decoded(messages:messages);
  }

  ChatEvent? _text(Map row,int svc) {
    if (!_addressedHere(row)) return null;
    // Numeric and string keys can coexist on a mixed relay. A conflicting
    // body has no unambiguous author or content. Drop only that row.
    for (final key in const [4,197]) {
      final left=row[key],right=row[key.toString()];
      if (left!=null && right!=null && left!=right) return null;
    }
    final text = row[4] ?? row['4'];
    if (text is! String || text.length>8192 || text.trim().isEmpty) return null;
    var name=CcChat._field(row[197]??row['197']);
    if (svc==535) {
      // Field 7 can be either a profile map or its JSON representation.
      // Compare the decoded names, so a JSON null cannot hide the other
      // spelling and two conflicting authors never claim the same text.
      var preferred='';
      try {
        for (final key in const [7,'7']) {
          final profile=row[key];
          if (profile is String && profile.length>65536) return null;
          final details=profile is String?jsonDecode(profile):profile;
          if (details is! Map) continue;
          final nickname=CcChat._field(details['nickname']);
          if (nickname.isEmpty) continue;
          if (preferred.isNotEmpty && preferred!=nickname) return null;
          preferred=nickname;
        }
      } on FormatException { return null; }
      if (preferred.isNotEmpty) name=preferred;
    }
    final sender=CcChat._field(row['uid']),message=CcChat._delivery(row['msgid']);
    if (name.length>512 || sender.length>128 || message.length>256) return null;
    return ChatEvent(ChatKind.text,text,author:name,senderId:sender,id:message);
  }
}
