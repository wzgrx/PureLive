part of 'astra_providers.dart';

/// YY fields are little endian. Byte strings are opaque, chat lines are
/// UTF-16LE, and the optional display name at the end is UTF-8.
class _YyBuffer {
  _YyBuffer(this.bytes):view = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData view;
  int pos = 0;
  int get left => bytes.length-pos;
  int skip(int n) {
    if (n < 0 || n > left) throw const FormatException('频道消息截断');
    pos += n;
    return pos-n;
  }
  int small() => view.getUint8(skip(1));
  int short() => view.getUint16(skip(2),Endian.little);
  int word() => view.getUint32(skip(4),Endian.little);
  int wide() => view.getUint64(skip(8),Endian.little);
  Uint8List take(int n) => Uint8List.sublistView(bytes,skip(n),pos);
  Uint8List slice() => take(short());
  _YyBuffer block() => _YyBuffer(take(word()));
  String text() {
    final body = block();
    if (body.left > 65536 || body.left.isOdd) throw const FormatException();
    final count = body.left ~/ 2;
    return String.fromCharCodes(List.generate(count,(_) => body.short()));
  }
  int header() {
    if (word() != bytes.length) throw const FormatException();
    final value = word();
    skip(2);
    return value;
  }
}

/// Plain integers are four-byte words. Width-tagged integers handle the
/// nonstandard fields. Short strings and blocks are length-prefixed.
Uint8List _yyBytes(List<Object> parts,{int? id}) {
  final out = BytesBuilder(copy:false);
  void append(int n,int width) {
    final buf = Uint8List(width);
    for (int i=0; i<width; i++) { buf[i] = (n >>> (i*8)) & 255; }
    out.add(buf);
  }
  if (id != null) { append(0,4); append(id,4); append(200,2); }
  for (final entry in parts) {
    switch (entry) {
      case int n: append(n,4);
      case (int width,int n): append(n,width);
      case (int width,Uint8List raw):
        append(raw.length,width);
        out.add(raw);
      case String text:
        append(text.length,2);
        out.add(text.codeUnits);
      default: throw const FormatException();
    }
  }
  final framed = out.takeBytes();
  if (id != null) ByteData.sublistView(framed).setUint32(0,framed.length,Endian.little);
  return framed;
}

class _YyVisit {
  _YyVisit(this.top,this.sub,this.key);
  final int top,sub;
  final String key;
  late final String device = RegExp(r'..').allMatches(key.replaceAll('-','')).take(6)
      .map((m) => m[0]!.toUpperCase()).join('-');
  int step = 0,visitor = 0;

  Uint8List enter() => _yyBytes(['',19822,(4,_yyBytes(['',0,device,device,0,'yymwebh5']))],id:778244);

  Uint8List _accept(_YyBuffer input) {
    input.slice();
    final status = input.word(),kind = input.word();
    if (kind != 20078 || !const {0,200}.contains(status)) {
      throw const Failure(Problem.unavailable,'YY 未提供匿名会话');
    }
    final ticket = input.block();
    ticket.slice();
    final code = ticket.word(),id = ticket.word();
    ticket.skip(4);
    final username = ticket.slice(),pass = ticket.slice(),cookie = ticket.slice();
    for (int i=0; i<3; i++) { ticket.slice(); }
    visitor = ticket.left >= 8 ? ticket.wide() : id;
    if (!const {0,200}.contains(code) || visitor == 0) {
      throw const Failure(Problem.unavailable,'YY 暂未开放访客服务');
    }
    final auth = _yyBytes([(2,username),(2,pass),2,0,0,'yytianlaitv',device,'yymwebn_yymwebh5',0,0,0,0,key]);
    return _yyBytes([(4,auth),259,(8,visitor),(1,0),'',(2,cookie),'259:0','','','',(1,0),
        0,0,0xffffffff,'',1,'BCIFVer','V2'],id:775684);
  }

  Uint8List _join() {
    final payload = _yyBytes([visitor,top,sub,2,2,'0',3,'1',(8,visitor)]);
    final trace = 'F' + visitor.toString() + '_yymwebh5_' + (key.hashCode % 100000).toString() + '_0';
    const route = 'channelAuther';
    const cmd = 2048258;
    final head = _yyBytes([
      0x01000008,cmd,0x02000010,259,(8,visitor),
      0x0400000c,0,0,0x05000008,0,
      0x06000000 | (22 + route.length),0,(2,0),0,route,0,'',
      0x07000000 | (24 + trace.length),2,1,(2,_yyBytes([top])),103,trace,
      0x08000006,'',0xff787878,
    ]);
    return _yyBytes(['',cmd,(2,0),(4,payload),(4,head)],id:513035);
  }

  Uint8List _groups(bool all) => _yyBytes([
    (8,visitor),all ? 6 : 2,1,0,top,0,2,0,sub,0,
    if (all) ...[1024,259,sub,top,768,259,0,top,256,259,0,top,256,259,sub,top],
    '',
  ],id:537944);

  ChatEvent? _push(_YyBuffer payload,int kind) {
    if (step != 3) return null;
    final int app;
    final _YyBuffer packet;
    if (kind == 28760) {
      app = payload.short();
      payload.skip(4);
      packet = _YyBuffer(payload.slice());
    } else {
      payload.skip(16);
      app = payload.word();
      packet = payload.block();
    }
    final type = packet.header();
    if (app == 103 && type == 3139586) {
      final heat = packet.word();
      packet.skip(4);
      if (packet.word() == top) return ChatEvent(ChatKind.audience,'热度',amount:heat);
    }
    if (app != 31 || type != 3104600) return null;
    packet.skip(4);
    if (packet.word() != top || packet.word() != sub) return null;
    final line = _YyBuffer(packet.slice());
    line.skip(4);
    line.block();
    line.skip(8);
    var text = line.text().trim();
    line.skip(4);
    packet.slice();
    packet.slice();
    String name = '';
    if (packet.left > 0) name = utf8.decode(packet.slice(),allowMalformed:true).trim();
    if (text.startsWith('<msg') || text.startsWith('<?xml')) {
      final values = RegExp(r"""<txt\b[^>]*?\bdata\s*=\s*(?:"([^"]*)"|'([^']*)')""");
      text = values.allMatches(text).take(256).map((match) => _htmlChatText(match[1] ?? match[2])).join();
    }
    if (text.isEmpty || text.length > 8192) return null;
    return ChatEvent(ChatKind.text,text,author:name.isEmpty ? 'YY用户' : name);
  }

  ChatEvent? consume(_YyBuffer packet,Duplex socket) {
    final type = packet.header();
    if (step == 0 && type == 778500) {
      socket.write(_accept(packet));
      step = 1;
    } else if (step == 1 && type == 775940) {
      packet.skip(4);
      if (packet.word() != 200) throw const Failure(Problem.unavailable,'YY 访客连接未获确认');
      socket.write(_join());
      socket.write(_yyBytes([(8,visitor),5,31,101,102,103,17],id:538456));
      step = 2;
    } else if (type == 512011) {
      packet.slice();
      final action = packet.word(),status = packet.short();
      final body = packet.block();
      if (!const {0,200}.contains(status)) {
        if (action == 2048514) throw const Failure(Problem.unavailable,'频道未开放');
        return null;
      }
      if (action == 533080) return _push(body,action);
      if (step == 2 && action == 2048514) {
        final parent = body.word();
        body.skip(4);
        final child = body.word();
        body.skip(8);
        if (body.small() != 4 || parent != top || child != sub) {
          throw const Failure(Problem.unavailable,'YY 主频道或子频道不匹配');
        }
        socket.write(_groups(true));
        socket.write(_groups(false));
        step = 3;
        return const ChatEvent(ChatKind.connected,'已连接');
      }
    } else if (type == 533080 || type == 28760) {
      return _push(packet,type);
    }
    return null;
  }
}

class YyChat extends _ProgrammeChat {
  YyChat(this.site,this.socket);
  final YyLive site;
  final Sockets socket;
  @override
  ChatBroadcast address(Room playback)=>(room:playback.chatRoom,
      channel:playback.facts?.channel??'',anchor:playback.userId,
      occurrence:playback.liveOccurrence,started:playback.started,replay:false);

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    late _YyVisit visit;
    int ticks = 0;
    return _byteEvents(
      connect:(ensureSubscribed) async {
        if (id.source!=site.id || !site.valid(id.value)) {
          throw const Failure(Problem.malformed,'YY 频道号无效');
        }
        final current=await site.status(site.stub(id.value));
        ensureSubscribed();
        if (current.status!=Broadcast.live) throw const Failure(Problem.offline,'YY 主播尚未开播');
        _matchShow(expected,current.liveOccurrence,owner:current.userId);
        if (expected!=null && expected.channel.isNotEmpty && expected.channel!=current.facts?.channel) {
          throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
        }
        final pair=site._forBroadcast(current);
        final top = _number(pair?.$1),sub = _number(pair?.$2);
        if (top <= 0 || top > 0xffffffff || sub <= 0 || sub > 0xffffffff) {
          throw const Failure(Problem.unavailable,'YY 没有分配当前聊天频道');
        }
        final guest = _visitorUuid();
        visit = _YyVisit(top,sub,guest);
        return socket.dial(Uri(scheme:'wss',host:'h5-sinchl.yy.com',path:'/websocket',
          queryParameters:{'appid':'yymwebh5','version':'3.2.10','uuid':guest}),
          headers:{'Origin':'https://www.yy.com','User-Agent':site.headers['User-Agent']!});
      },
      start:(s) => s.write(visit.enter()),
      silence:const Duration(seconds:45),interval:const Duration(seconds:5),
      ping:(s) {
        if (++ticks >= 3 && visit.step != 3) throw const Failure(Problem.transport,'YY 连接超时');
        if (visit.step > 0) s.write(_yyBytes([0],id:794116));
      },
      decode:(s,raw) sync* {
        if (raw.length > 4194304) return;
        final frame = _YyBuffer(raw is Uint8List ? raw : Uint8List.fromList(raw));
        while (frame.left >= 10) {
          final length = frame.view.getUint32(frame.pos,Endian.little);
          if (length < 10 || length > frame.left) break;
          final packet = _YyBuffer(frame.take(length));
          try {
            final event = visit.consume(packet,s);
            if (event != null) yield event;
          } on FormatException {
            if (visit.step < 3) throw const Failure(Problem.malformed,'YY 进房应答不完整');
          }
        }
      },
    );
  }
}
