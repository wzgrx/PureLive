part of 'astra_providers.dart';

class DouyuChat implements BroadcastChat {
  DouyuChat(this.sockets,{Transport? web,this.roomGifts})
      : _tables=web==null?null:_DouyuTables(web is AccountContext?web.anonymous:web);
  final Sockets sockets;
  final Json Function(String rid)? roomGifts;
  final _DouyuTables? _tables;
  int _subscription=0;
  static Uint8List encode(String line) {
    final bytes = utf8.encode(line);
    final raw = Uint8List(13 + bytes.length);
    ByteData.sublistView(raw)
      ..setUint32(0, raw.length - 4, Endian.little)
      ..setUint32(4, raw.length - 4, Endian.little)
      ..setUint16(8, 689, Endian.little);
    raw.setAll(12, bytes);
    return raw;
  }

  static Map<String, String> _fields(String line) {
    final result = <String, String>{};
    for (final part in line.split('/')) {
      final split = part.indexOf('@=');
      if (split < 1) continue;
      result[part.substring(0, split)] = part
          .substring(split + 2)
          .replaceAll('@S', '/')
          .replaceAll('@A', '@');
    }
    return result;
  }

  static const _maxMs=8640000000000000;
  static int? _number(String? value)=>value==null?null:int.tryParse(value.trim(),radix:10);
  static DateTime? _stamp(String? value,{bool seconds=false}) {
    final n=_number(value);
    if (n==null || n<=0 || n>_maxMs) return null;
    if (!seconds && n>100000000000) return DateTime.fromMillisecondsSinceEpoch(n);
    if (n>_maxMs~/1000) return null;
    return DateTime.fromMillisecondsSinceEpoch(n*1000);
  }

  static final _portraitPath=RegExp(r'^/upload/(?:[a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+\.(?:jpe?g|png|webp)$');
  static Uri? _portrait(String? raw,{bool voice=false}) {
    if (raw==null || raw.isEmpty || raw.length>4096) return null;
    var path='/upload/'+raw+'_small.jpg';
    if (voice) {
      // The second element of uat is an escaped host/path, not a key.
      final first=raw.indexOf('/');
      if (first<0) return null;
      final second=raw.indexOf('/',first+1);
      final text=raw.substring(first+1,second<0?raw.length:second)
          .replaceAll('@S','/').replaceAll('@A','@');
      const host='apic.douyucdn.cn';
      if (!text.startsWith(host+'/')) return null;
      path=text.substring(host.length);
    }
    return _portraitPath.hasMatch(path)?Uri.https('apic.douyucdn.cn',path):null;
  }

  static ChatEvent? _paid(String room,String? id,String? body,String name,String? uid,
      String? cost,int start,int until,{bool replayed=false,String? portrait}) {
    final price = _number(cost) ?? 0;
    if (price <= 0 || body == null || body.trim().isEmpty || start<=0 ||
        until<=start || until>_maxMs) return null;
    final code = id?.trim() ?? '';
    final identified=code.isNotEmpty && code!='0';
    final stamp=DateTime.fromMillisecondsSinceEpoch(start);
    final face=_portrait(portrait,voice:replayed);
    return ChatEvent(ChatKind.highlight,body,author:name,senderId:uid ?? '',
      id:identified?'douyu:' + room + ':sc:' + code:'',
      gift:face==null?null:GiftDetail(count:1,unitPrice:price,currency:'分',icon:face),
      amount:price ~/ 100,paidMinor:price,expiresAt:DateTime.fromMillisecondsSinceEpoch(until),
      // #319: simultaneous purchases without a server ID have no shared
      // identity. The displayed timestamp must not become a deduplication key.
      sentAt:stamp,estimatedStart:identified?stamp:null,
      replayed:replayed);
  }

  static bool _matches(Map<String,String> item,String room) {
    final rid=item['rid']??'';
    return rid.isEmpty || rid==room;
  }

  static Iterable<ChatEvent> parse(List<int> input, String room) sync* {
    final gifts=_DouyuGifts(0);
    for (final event in _decode(input,room)) {
      if (event.kind==ChatKind.waiting) break;
      if (event.kind==ChatKind.gift) {
        final gift=gifts.present(event);
        if (gift!=null) yield gift;
      } else {
        yield event;
      }
    }
  }

  // FrameLane reads packets in order, possibly in another isolate. Keep
  // mutable catalogues and programme checks on the subscribing side.
  static Iterable<ChatEvent> _decode(List<int> input,String room) sync* {
    if (input.length > 4194304) throw const FormatException('消息包过大');
    final data = input is Uint8List ? input : Uint8List.fromList(input);
    final fields = ByteData.sublistView(data);
    for (int i = 0; i + 12 <= data.length;) {
      final length = fields.getUint32(i, Endian.little);
      if (length<9 || length>data.length-i-4 ||
          length!=fields.getUint32(i+4,Endian.little)) break;
      final end = i + 4 + length;
      final item = _fields(
        utf8.decode(
          Uint8List.sublistView(
            data,
            i + 12,
            data[end - 1] == 0 ? end - 1 : end,
          ),
          allowMalformed: true,
        ),
      );
      i = end;
      if (!_matches(item,room)) continue;
      final name = item['nn'] ?? '';
      switch (item['type']) {
        case 'loginres':
          yield const ChatEvent(ChatKind.connected, '已连接');
        case 'rss':
          // Internal control item. Let the owner compare the optional
          // end time with the start of the programme before closing.
          if (item['ss']=='0') {
            yield ChatEvent(ChatKind.waiting,'',sentAt:_stamp(item['endtime'],seconds:true));
          }
        case 'oni':
          final viewers=int.tryParse((item['vn']??'').trim());
          if (viewers!=null && viewers>=0) yield ChatEvent(ChatKind.audience,'贵宾',amount:viewers);
        case 'newblackres':
          final target=(item['dnic']??'').trim(),actor=(item['snic']??'').trim();
          if (target.isNotEmpty) {
            yield ChatEvent(ChatKind.system,target+' 被'+(actor.isEmpty?'':' $actor ')+'禁言',color:0xf34c46);
          }
        case 'chatmsg':
          final badge=(item['bnn']??'').trim();
          if ((item['txt'] ?? '').isNotEmpty)
            yield ChatEvent(
              ChatKind.text,
              item['txt']!,
              author: name,
              senderId:item['uid'] ?? '',
              userLevel:int.tryParse(item['level'] ?? ''),
              fansLevel:_number(item['bl']),
              sentAt:_stamp(item['cst']),
              automated:item['dms'] == null && item['if'] != '1',
              color:switch (item['col']) {
                '1' => 0xff0000, '2' => 0x1e87f0, '3' => 0x7ac84b,
                '4' => 0xff7f00, '5' => 0x9b39f4, '6' => 0xff69b4, _ => 0xffffff,
              },
              badge:badge,
              id: (item['cid'] ?? '').trim() == '0' ? '' : (item['cid'] ?? '').trim(),
            );
        case 'comm_chatmsg':
          final inner = _fields(item['chatmsg'] ?? '');
          final start = _number(item['now']),seconds = _number(item['cet']);
          if (!_matches(inner,room) || start==null || start<=0 || start>=_maxMs ||
              seconds==null || seconds<=0 || seconds>(_maxMs-start)~/1000) continue;
          final paid = _paid(room,item['vrid'],inner['txt'],inner['nn'] ?? name,inner['uid'],
            item['cprice'],start,start + seconds*1000,portrait:inner['ic']);
          if (paid != null) yield paid;
        case 'voice_trlt':
          final list=item['list']??'';
          int shown=0;
          for (int at=0;at<list.length && shown<8192;) {
            final slash=list.indexOf('/',at);
            final raw=list.substring(at,slash<0?list.length:slash);
            at=slash<0?list.length:slash+1;
            if (raw.isEmpty) continue;
            final detail = _fields(raw.replaceAll('@S','/').replaceAll('@A','@'));
            final start=_number(detail['acptime']),end=_number(detail['etime']);
            if (!_matches(detail,room) || start==null || start<=0 || end==null ||
                end<=start || end>_maxMs~/1000) continue;
            final paid = _paid(room,detail['vrId'],detail['content'],detail['un'] ?? '',detail['uid'],
              detail['realPrice'],start*1000,end*1000,replayed:true,portrait:detail['uat']);
            if (paid != null) {
              shown++;
              yield paid;
            }
          }
        case 'dgb':
          yield _DouyuGifts.packet(item);
      }
    }
  }

  @override
  ChatBroadcast address(Room playback)=>(
    room:playback.chatRoom,channel:playback.chatRoom.value,anchor:playback.userId,
    occurrence:playback.liveOccurrence,started:playback.started,replay:playback.status==Broadcast.replay,
  );

  @override
  Stream<ChatEvent> listenFor(ChatBroadcast broadcast)=>_open(broadcast.room,broadcast.started);

  @override
  Stream<ChatEvent> listen(RoomId id)=>_open(id,null);

  Stream<ChatEvent> _open(RoomId id,DateTime? started) {
    final number = id.value;
    if (id.source!='douyu' || !DouyuAddress.number(number))
      throw const FormatException('房间号无效');
    final gifts=_DouyuGifts(++_subscription);
    final seen=<String>{};
    bool ended=false;
    return _byteEvents(
      connect:(_) async=>_DouyuSocket(await sockets.dial(Uri.parse('wss://danmuproxy.douyu.com:8506/'),
          headers:{'Origin':'https://www.douyu.com'}),gifts),
      start:(socket) {
        socket.write(encode('type@=loginreq/roomid@=$number/'));
        socket.write(encode('type@=joingroup/rid@=$number/gid@=-9999/'));
        gifts.load(number,roomGifts,_tables);
      },
      ping:(socket) => socket.write(encode('type@=mrkl/')),
      interval:const Duration(seconds:45),silence:const Duration(seconds:135),
      schedule:() => _FrameLane(_RoomWire.douyu,number),
    ).transform(StreamTransformer<ChatEvent,ChatEvent>.fromHandlers(handleData:(event,sink) {
      if (ended) return;
      if (event.kind==ChatKind.waiting) {
        // S16 endtime has second precision. Discard only an explicit end
        // before this programme; either side can be missing its time.
        final end=event.sentAt;
        if (started!=null && end!=null &&
            end.millisecondsSinceEpoch~/1000<started.millisecondsSinceEpoch~/1000) return;
        ended=true;
        sink.addError(const Failure(Problem.offline,'本场直播已结束',joinRetryLimit:0));
        sink.close();
        return;
      }
      if (event.kind==ChatKind.gift) {
        final gift=gifts.present(event);
        if (gift!=null) sink.add(gift);
        return;
      }
      // An active card and its voice list entry share one purchase ID.
      // Ordinary chat traffic must not evict that ID on a busy channel.
      if (event.kind==ChatKind.highlight && event.id.isNotEmpty) {
        if (!seen.add(event.id)) return;
        if (seen.length>1024) seen.remove(seen.first);
      }
      sink.add(event);
    }));
  }
}

// Release interest in the two optional catalogues on cancellation as well
// as on a socket error. A recording may still be using the same tables.
final class _DouyuSocket implements Duplex {
  _DouyuSocket(this.socket,this.gifts);
  final Duplex socket;
  final _DouyuGifts gifts;
  @override
  Stream<List<int>> get frames=>socket.frames;
  @override
  void write(List<int> data)=>socket.write(data);
  @override
  Future<void> close() {
    gifts.close();
    return socket.close();
  }
}

typedef _DouyuProduct=({String name,int? price,Uri? icon});
typedef _DouyuBook=Map<String,_DouyuProduct>;

/// The gift list is per room, the prop table is shared. No chat, presenter
/// or delivery is retained in either table. A price of zero means known free.
final class _DouyuTable {
  final age=Stopwatch()..start();
  _DouyuBook? book;
  int readers=0;
  bool failed=false;
}

final class _DouyuTables {
  _DouyuTables(this.web);
  final Transport web;
  final _rooms=<String,_DouyuTable>{};
  _DouyuTable? _props;

  _DouyuTable open(String room) {
    final props=room.isEmpty;
    var entry=props?_props:_rooms.remove(room);
    final ttl=entry?.failed==true?const Duration(minutes:5):
        props?const Duration(hours:6):const Duration(minutes:30);
    if (entry==null || entry.age.elapsed>=ttl || entry.readers==0 && entry.book==null) {
      entry=_DouyuTable();
      entry.readers++;
      unawaited(_read(room,entry));
    } else {
      entry.readers++;
    }
    if (props) {
      _props=entry;
    } else {
      _rooms[room]=entry;
      if (_rooms.length>16) _rooms.remove(_rooms.keys.first);
    }
    return entry;
  }

  Future<void> _read(String room,_DouyuTable entry) async {
    try {
      final props=room.isEmpty;
      final uri=props?Uri.https('webconf.douyucdn.cn','/resource/common/prop_gift_list/prop_gift_config.json'):
          Uri.https('gift.douyucdn.cn','/api/gift/v3/web/list',{'rid':room});
      final headers={'Referer':'https://www.douyu.com/'+room,'User-Agent':'Mozilla/5.0'};
      const limit=Duration(seconds:8);
      const size=4194304;
      final client=web;
      final raw=await (client is DeadlineTransport
          ?client.read(uri,headers:headers,maxBytes:size,deadline:RequestDeadline(limit))
          :client.read(uri,headers:headers,maxBytes:size)).timeout(limit);
      if (entry.readers==0) return;
      final book=await _decode(raw,props);
      if (entry.readers>0) entry.book=book;
    } catch (_) {
      if (entry.readers==0) return;
      entry.failed=true;
      entry.book=const {};
      entry.age.reset();
    }
  }

  static Future<_DouyuBook> _decode(String raw,bool props)=>
      Isolate.run(()=>_catalogue(raw,props));

  static int? _integer(Object? value)=>value is int?value:
      value is String?DouyuChat._number(value):null;
  static String _id(Object? value) {
    final id=_integer(value);
    return id!=null && id>0?id.toString():'';
  }

  static const _root='https://gfs-op.douyucdn.cn/dygift';
  static final _path=RegExp(r'^/?[\w./-]+\.(png|gif|jpe?g|webp)(/\w+)?$');
  static Uri? _picture(Object? value,[Object? prefix]) {
    if (value is! String || value.isEmpty || value.length>2048) return null;
    var text=value.trim();
    if (text.startsWith('//')) {
      text='https:'+text;
    } else if (_path.hasMatch(text)) {
      if (text.split('/').contains('..')) return null;
      final base=prefix is String && prefix.isNotEmpty?prefix:_root;
      text=(base.endsWith('/')?base:base+'/')+(text.startsWith('/')?text.substring(1):text);
    }
    final url=Uri.tryParse(text);
    if (url==null || url.scheme!='https' && url.scheme!='http' || url.hasPort ||
        url.userInfo.isNotEmpty || url.hasQuery || url.hasFragment ||
        !_atHost(url.host,'douyucdn.cn') || url.host=='gfs-test-op.douyucdn.cn') return null;
    return url.replace(scheme:'https');
  }

  static _DouyuBook _catalogue(String raw,bool props) {
    if (props) {
      // S18 is JSONP. Only decode the enclosed JSON object.
      final text=raw.trim();
      if (text.startsWith('DYConfigCallback(')) {
        final end=text.lastIndexOf(')');
        if (end<0) throw const FormatException();
        raw=text.substring(text.indexOf('(')+1,end);
      }
    }
    final root=jsonDecode(raw);
    if (root is! Json || _integer(root['error']??root['code'])!=0) throw const FormatException();
    final data=root['data'];
    if (data is! Json) throw const FormatException();
    if (props) {
      final result=<String,_DouyuProduct>{};
      for (final entry in data.entries) {
        final row=entry.value,id=_id(entry.key);
        if (row is! Json || id.isEmpty) continue;
        final rawName=row['name'];
        if (rawName is! String || rawName.trim().isEmpty) continue;
        final name=rawName.trim();
        final icon=_picture(row['bimg'])??_picture(row['pc_full_icon'])??_picture(row['himg']);
        result[id]=(name:name,price:0,icon:icon);
      }
      return result;
    }
    final list=data['giftList'];
    if (list is! List) throw const FormatException();
    return _items(list,room:false);
  }

  static _DouyuBook _items(Iterable<Object?> rows,{required bool room}) {
    final result=<String,_DouyuProduct>{};
    for (final row in rows) {
      if (row is! Json) continue;
      final id=_id(row['id']),rawName=row['name'];
      if (id.isEmpty || rawName is! String || rawName.trim().isEmpty) continue;
      final name=rawName.trim();
      final price=room?row:_map(row['priceInfo']);
      final type=room?(switch (_integer(row['unit'])) {1=>'YUWAN',2=>'YUCHI',_=>''}):
          _str(price['priceType']).toUpperCase();
      final cents=_integer(price['price']);
      final unit=type=='YUWAN'?0:type=='YUCHI' && cents!=null && cents>0?cents:null;
      final icon=room?_picture(row['pc_icon']):
          _picture(_map(row['basicInfo'])['giftPic'],row['picUrlPrefix']);
      result[id]=(name:name,price:unit,icon:icon);
    }
    return result;
  }
}

/// The packet carries no delivery ID. Its count is a send, not a running
/// total. In S15 even different senders have consecutive hits on a prop.
final class _DouyuGifts {
  _DouyuGifts(this.subscription);
  final int subscription;
  _DouyuBook _room=const {};
  _DouyuTable? _list,_props;
  final _runs=<(String,String),({int hits,int sequence})>{};
  int _sequence=0;

  void load(String room,Json Function(String)? initial,_DouyuTables? tables) {
    try {
      final items=initial?.call(room)['gift'];
      if (items is Json) _room=_DouyuTables._items(items.values,room:true);
    } catch (_) {
      // Optional room metadata has no bearing on chat delivery.
    }
    _list=tables?.open(room);
    _props=tables?.open('');
  }

  void close() {
    for (final table in [_list,_props]) {
      if (table!=null) table.readers--;
    }
    _list=_props=null;
  }

  static ChatEvent packet(Map<String,String> fields) {
    final gift=_DouyuTables._id(fields['gfid']);
    final prop=gift.isEmpty?_DouyuTables._id(fields['pid']):'';
    final pack=fields['gpf']=='1' || prop.isNotEmpty;
    final badge=(fields['bnn']??'').trim();
    final count=DouyuChat._number(fields['gfcnt'])??1;
    final hits=DouyuChat._number(fields['hits'])??0;
    return ChatEvent(ChatKind.gift,'',author:fields['nn']??'',senderId:(fields['uid']??'').trim(),
        userLevel:DouyuChat._number(fields['level']),badge:badge,
        fansLevel:DouyuChat._number(fields['bl']),
        gift:GiftDetail(name:(fields['gfn']??'').trim(),count:count>0?count:1,
            productId:prop.isEmpty?gift:'pid:'+prop,receiver:(fields['receive_nn']??'').trim(),
            deliveryScope:_DouyuTables._id(fields['receive_uid']),
            unitPrice:pack?0:null,comboTotal:hits>0?hits:null));
  }

  ChatEvent? present(ChatEvent event) {
    final raw=event.gift!;
    final key=raw.productId;
    final prop=key.startsWith('pid:');
    // The pid namespace is independent of gfid. Do not price a backpack
    // item from a gift whose numerical identifier happens to be the same.
    final entry=prop || key.isEmpty?null:_props?.book?[key]??_list?.book?[key]??_room[key];
    final title=raw.name.isNotEmpty?raw.name:entry?.name??'';
    if (title.isEmpty || raw.count>raw.quantityLimit) return null;
    final unit=raw.unitPrice??entry?.price;
    final owner=raw.deliveryScope.isNotEmpty?raw.deliveryScope:raw.receiver;
    final hits=raw.comboTotal;
    final sender=event.senderId;
    var combo='';
    if (hits!=null && sender.isNotEmpty && sender!='0') {
      final scope=jsonEncode([owner,key,key.isEmpty?title:'',unit]);
      final identity=(sender,scope);
      final previous=_runs.remove(identity);
      final sequence=previous==null || hits<=previous.hits?++_sequence:previous.sequence;
      _runs[identity]=(hits:hits,sequence:sequence);
      if (_runs.length>512) _runs.remove(_runs.keys.first);
      combo='dy:'+subscription.toString()+':'+sequence.toString();
    }
    final gift=GiftDetail(name:title,hasLabel:raw.name.isNotEmpty,
        productId:prop?key.substring(4):key,receiver:raw.receiver,
        count:raw.count,unitPrice:unit,currency:unit!=null && unit>0?'分':'',
        icon:entry?.icon,combo:combo,perDelivery:combo.isNotEmpty);
    return event.withGift(gift,'送出 '+title+' ×'+raw.count.toString());
  }
}

/// Keep only the unfinished packet of this subscription. A transport read
/// may contain several messages, the next header, or part of its UTF-8 body.
/// Complete batches stay together so large rooms keep the isolate fast path.
final class _DouyuPackets {
  static const _limit=4194304;
  // As soon as both length words arrive, an invalid header can be dropped
  // without consuming any bytes of the following transport frame.
  static const _header=8;
  Uint8List? _pending;
  int _used=0;

  int? _size(ByteData data,int at,int available) {
    if (available<4) return _header;
    final n=data.getUint32(at,Endian.little);
    if(n<9 || n>_limit-4) return null;
    if(available<_header) return _header;
    return n==data.getUint32(at+4,Endian.little)?n+4:null;
  }

  Iterable<List<int>> add(List<int> frame) sync* {
    if(frame.isEmpty)return;
    if(frame.length>_limit)throw const FormatException('消息帧过大');
    final bytes=frame is Uint8List?frame:Uint8List.fromList(frame);
    int at=0;
    while(_pending!=null && at<bytes.length) {
      final fragment=_pending!;
      final take=min(fragment.length-_used,bytes.length-at);
      fragment.setRange(_used,_used+take,bytes,at);
      _used+=take;
      at+=take;
      if(fragment.length==_header) {
        final full=_size(ByteData.sublistView(fragment),0,_used);
        if(full==null) {
          _pending=null;
          _used=0;
          return;
        }
        if(_used<_header)return;
        _pending=Uint8List(full)..setRange(0,_header,fragment);
      } else {
        if(_used<fragment.length)return;
        _pending=null;
        _used=0;
        yield fragment;
      }
    }
    if(at==bytes.length)return;
    var start=at;
    final data=ByteData.sublistView(bytes);
    while(at<bytes.length) {
      final left=bytes.length-at;
      final length=_size(data,at,left);
      // A bad length ends this frame, not the subscription. Never scan
      // for another header inside an untrusted body.
      if(length==null) break;
      if(length>left) {
        _pending=Uint8List(length)..setRange(0,left,bytes,at);
        _used=left;
        break;
      }
      // FrameLane caps a decoded batch at 8192 rows. Split large bursts
      // only on verified packet boundaries, including a large voice list.
      if(at>start && at-start+length>98304) {
        yield Uint8List.sublistView(bytes,start,at);
        start=at;
      }
      at+=length;
    }
    if(at>start)yield start==0 && at==bytes.length?bytes:Uint8List.sublistView(bytes,start,at);
  }
}
