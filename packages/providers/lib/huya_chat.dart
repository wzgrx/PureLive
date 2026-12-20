part of 'astra_providers.dart';

/// Bounded reader for the field types used by Huya push messages.
class _Fields {
  _Fields(this.bytes) : values = ByteData.sublistView(bytes) {
    if (bytes.length > 2 * 1024 * 1024) throw const FormatException('消息过大');
  }
  final Uint8List bytes;
  final ByteData values;
  int _pos = 0;
  int pop(int n) {
    if (n < 0 || n > bytes.length - _pos) throw const FormatException('残缺消息');
    final pos = _pos;
    _pos += n;
    return pos;
  }

  int byte() => values.getUint8(pop(1));
  (int, int) tag() {
    final header = byte();
    final id = header >> 4;
    return (id == 15 ? byte() : id, header & 15);
  }

  int count(int max) {
    final size = read(tag().$2, 0, number: true);
    if (size is! int || size < 0 || size > max)
      throw const FormatException('消息长度越界');
    return size;
  }

  Object read(int type, int depth, {bool number = false}) {
    if (depth > 15) throw const FormatException('消息嵌套过深');
    if (number && type > 3 && type != 12)
      throw const FormatException('消息长度格式异常');
    switch (type) {
      case 0:
        return values.getInt8(pop(1));
      case 1:
        return values.getInt16(pop(2));
      case 2:
        return values.getInt32(pop(4));
      case 3:
        return values.getInt64(pop(8));
      case 4:
        return values.getFloat32(pop(4));
      case 5:
        return values.getFloat64(pop(8));
      case 6:
      case 7:
        final n = type == 6 ? byte() : values.getUint32(pop(4));
        final start = pop(n);
        return utf8.decode(
          Uint8List.sublistView(bytes, start, start + n),
          allowMalformed: true,
        );
      case 8:
        final n = count(4096);
        for (var i = 0; i < n * 2; i++) {
          read(tag().$2, depth + 1);
        }
        return const {};
      case 9:
        final n = count(8192);
        return List<Object>.generate(n, (_) => read(tag().$2, depth + 1));
      case 10:
        return map(depth + 1);
      case 12:
        return 0;
      case 13:
        if (tag().$2 != 0) throw const FormatException('未知字节序列');
        final n = count(bytes.length);
        final start = pop(n);
        return Uint8List.sublistView(bytes, start, start + n);
      default:
        throw const FormatException('未知字段');
    }
  }

  // Only the WUP parameter table requires map retention. Skip general maps
  // in chat pushes to avoid growing the decoded message set.
  Map<String,Uint8List> parameters() {
    if (tag() != (0,8)) throw const FormatException('缺少留言板响应参数');
    final result = <String,Uint8List>{};
    final length = count(32);
    for (int i=0; i<length; i++) {
      final key = read(tag().$2,1);
      final data = read(tag().$2,1);
      if (key is! String || data is! Uint8List) throw const FormatException('留言板参数异常');
      result[key] = data;
    }
    return result;
  }

  Map<int, Object> map([int depth = 0]) {
    final result = <int, Object>{};
    while (_pos < bytes.length) {
      final (no, type) = tag();
      if (type == 11) break;
      result[no] = read(type, depth);
    }
    return result;
  }
}

class HuyaChat implements LiveChat {
  HuyaChat(this.source, this.sockets);
  final Huya source;
  final Sockets sockets;
  static List<int> command(int op, List<int> body) {
    if (body.length > 127) throw const FormatException('客户端包过长');
    return [0, op, 0x1d, 0, 0, body.length, ...body];
  }

  static List<int> join(int uid) {
    final bytes = <int>[9, 0, 2];
    for (final room in ['live:$uid', 'chat:$uid']) {
      bytes.addAll([6, room.length, ...utf8.encode(room)]);
    }
    bytes.addAll([0x16, 0]);
    return command(16, bytes);
  }

  static Iterable<ChatEvent> parse(List<int> frame, {void Function()? missingPanel}) sync* {
    final fields = _Fields(
      frame is Uint8List ? frame : Uint8List.fromList(frame),
    ).map();
    final payload = fields[1];
    if (fields[0] == 17) {
      yield const ChatEvent(ChatKind.connected, '已连接');
      return;
    }
    if (payload is! Uint8List) return;
    final cmd = fields[0];
    if (cmd != 7 && cmd != 22) return;
    final body = _Fields(payload).map();
    final items = cmd == 7 ? [body] : body[1];
    if (items is! List) return;
    for (final item in items.whereType<Map<int, Object>>()) {
      final type = item[cmd == 7 ? 1 : 0];
      final record = item[cmd == 7 ? 2 : 1];
      if (type == 2001314) {
        Object? cards;
        if (record is Uint8List) {
          try {
            cards = _Fields(record).map()[1];
          } on FormatException {
            // Some notifications carry no panel at all.
          }
        }
        if (cards is List && cards is! Uint8List) {
          yield* _HuyaBoard.cards(cards, DateTime.now());
        } else {
          missingPanel?.call();
        }
        continue;
      }
      if (record is! Uint8List || type != 1400 && type != 6501) continue;
      Map<int,Object> event;
      try { event = _Fields(record).map(); } on FormatException { continue; }
      final id = item[cmd == 7 ? 5 : 2]?.toString() ?? '';
      if (type == 6501) {
        final name = event[20] ?? '礼物';
        yield ChatEvent(
          ChatKind.gift,
          '送出 ' + name.toString() + ' ×' + (event[2] ?? 1).toString(),
          gift:GiftDetail(name:name.toString(),count:_number(event[2]).clamp(1,1000000)),
          id: id,
          author: event[6]?.toString() ?? '',
        );
        continue;
      }
      final text = event[3];
      if (text is! String || text.isEmpty) continue;
      final from = event[0];
      final color = event[6];
      String badge = '';
      int? level;
      for (final tag in [8, 9, 12, 15]) {
        final data = event[tag];
        if (data is! List) continue;
        for (final m in data.whereType<Map<int, Object>>()) {
          if (m[0] != 10400 || m[2] is! Uint8List) continue;
          try {
            final parts = _Fields(m[2] as Uint8List).map();
            final title = parts[3], rank = parts[4];
            if (title is String && title.trim().isNotEmpty && rank is int && rank > 0) {
              badge = title.trim();
              level = rank;
              break;
            }
          } on FormatException {
            continue;
          }
        }
        if (badge.isNotEmpty) break;
      }
      yield ChatEvent(
        ChatKind.text,
        text,
        id: id,
        author: from is Map ? from[2]?.toString() ?? '' : '',
        senderId: from is Map ? from[0]?.toString() ?? '' : '',
        badge: badge,
        fansLevel: level,
        color: color is Map && color[0] is int ? color[0] as int : 0xffffff,
      );
    }
  }

  @override
  Stream<ChatEvent> listen(RoomId id) {
    final room = source._presenters[id.value];
    final uid = room?.uid;
    if (uid == null || uid <= 0) {
      return Stream.error(const Failure(Problem.unavailable,'直播间缺少主播信息'));
    }
    final net = source.net;
    final web = net is AccountContext ? net.anonymous : net;
    final channel = room?.channel ?? 0;
    final board = switch(web) {
      final PublicBinaryPoster poster when channel>0 => _HuyaBoard(poster,channel),
      _ => null,
    };
    return _byteEvents(
      connect:(_) => sockets.dial(
        Uri.https('wsapi.huya.com','/').replace(scheme:'wss'),
        headers:{'Origin':'https://www.huya.com'}),
      start:(socket) => socket.write(join(uid)),
      ping:(socket) => socket.write(command(20,[])),
      interval:const Duration(seconds:50),silence:const Duration(seconds:85),
      schedule:() {
        final lane = _FrameLane(_RoomWire.huya, id.value);
        lane.onBoard = board?.acceptPush;
        return lane;
      },
      initialNotices: board == null ? null : () => board.notices.stream,
    );
  }
}
