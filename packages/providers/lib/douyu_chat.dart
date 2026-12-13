part of 'astra_providers.dart';

class DouyuChat implements LiveChat {
  DouyuChat(this.sockets);
  final Sockets sockets;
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

  static ChatEvent? _paid(String room,String? id,String? body,String name,String? uid,
      String? cost,int until) {
    final price = int.tryParse(cost ?? '') ?? 0;
    if (price <= 0 || body == null || body.trim().isEmpty || until <= 0 ||
        until >= 8640000000000000) return null;
    final code = id?.trim() ?? '';
    return ChatEvent(ChatKind.highlight,body,author:name,senderId:uid ?? '',
      id:code.isEmpty || code == '0' ? '' : 'douyu:' + room + ':sc:' + code,
      amount:price ~/ 100,paidMinor:price,expiresAt:DateTime.fromMillisecondsSinceEpoch(until));
  }

  static Iterable<ChatEvent> parse(List<int> input, String room) sync* {
    if (input.length > 4194304) throw const FormatException('消息包过大');
    final data = input is Uint8List ? input : Uint8List.fromList(input);
    final fields = ByteData.sublistView(data);
    for (int i = 0; i + 12 <= data.length;) {
      final length = fields.getUint32(i, Endian.little);
      final end = i + 4 + length;
      if (length < 9 ||
          end > data.length ||
          length != fields.getUint32(i + 4, Endian.little))
        throw const FormatException('消息包无效');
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
      final rid = item['rid'];
      if (rid != null && rid != '0' && rid != room) continue;
      final name = item['nn'] ?? '';
      switch (item['type']) {
        case 'loginres':
          yield const ChatEvent(ChatKind.connected, '已连接');
        case 'oni':
          final viewers=int.tryParse((item['vn']??'').trim());
          if (viewers!=null && viewers>=0) yield ChatEvent(ChatKind.audience,'贵宾',amount:viewers);
        case 'newblackres':
          final target=(item['dnic']??'').trim(),actor=(item['snic']??'').trim();
          if (target.isNotEmpty) {
            yield ChatEvent(ChatKind.system,target+' 被'+(actor.isEmpty?'':' $actor ')+'禁言',color:0xf34c46);
          }
        case 'chatmsg':
          if ((item['txt'] ?? '').isNotEmpty)
            yield ChatEvent(
              ChatKind.text,
              item['txt']!,
              author: name,
              senderId:item['uid'] ?? '',
              userLevel:int.tryParse(item['level'] ?? ''),
              fansLevel:int.tryParse(item['bl'] ?? ''),
              automated:item['dms'] == null && item['if'] != '1',
              color:switch (item['col']) {
                '1' => 0xff0000, '2' => 0x1e87f0, '3' => 0x7ac84b,
                '4' => 0xff7f00, '5' => 0x9b39f4, '6' => 0xff69b4, _ => 0xffffff,
              },
              badge: item['bnn'] ?? '',
              id: item['cid'] ?? '',
            );
        case 'comm_chatmsg':
          final inner = _fields(item['chatmsg'] ?? '');
          final start = int.tryParse(item['now'] ?? ''),seconds = int.tryParse(item['cet'] ?? '');
          if (start == null || seconds == null || seconds <= 0) continue;
          final paid = _paid(room,item['vrid'],inner['txt'],inner['nn'] ?? name,inner['uid'],
            item['cprice'],start + seconds*1000);
          if (paid != null) yield paid;
        case 'voice_trlt':
          for (final raw in (item['list'] ?? '').split('/').take(1000)) {
            final detail = _fields(raw.replaceAll('@S','/').replaceAll('@A','@'));
            final end = int.tryParse(detail['etime'] ?? '');
            if (end == null || end <= (int.tryParse(detail['acptime'] ?? '') ?? 0)) continue;
            final paid = _paid(room,detail['vrId'],detail['content'],detail['un'] ?? '',detail['uid'],
              detail['realPrice'],end*1000);
            if (paid != null) yield paid;
          }
        case 'dgb':
          final gift = item['gfn'] ?? '礼物';
          yield ChatEvent(
            ChatKind.gift,
            '送出 ' + gift + ' ×' + (item['gfcnt'] ?? '1'),
            senderId:item['uid'] ?? '',
            userLevel:int.tryParse(item['level']??''),
            fansLevel:int.tryParse(item['bl']??''),
            badge:(item['bnn']??'').trim(),
            gift:GiftDetail(count:(int.tryParse(item['gfcnt']??'')??1).clamp(1,1000000)),
            author: name,
          );
      }
    }
  }

  @override
  Stream<ChatEvent> listen(RoomId id) {
    final number = id.value;
    if (!RegExp(r'^\d+$').hasMatch(number))
      throw const FormatException('房间号无效');
    Duplex? channel;
    Timer? timer;
    StreamSubscription<List<int>>? input;
    var done = false;
    late final StreamController<ChatEvent> messages;
    Future<void> stop() async {
      if (done) return;
      done = true;
      timer?.cancel();
      await input?.cancel();
      await channel?.close();
    }

    void fail(Object error) {
      if (done) return;
      messages.addError(const Failure(Problem.transport, '斗鱼弹幕已断开'));
      unawaited(stop());
      unawaited(messages.close());
    }

    Future<void> start() async {
      try {
        final wire = await sockets.dial(
          Uri.parse('wss://danmuproxy.douyu.com:8506/'),
          headers: {'Origin': 'https://www.douyu.com'},
        );
        if (done) {
          await wire.close();
          return;
        }
        channel = wire;
        input = wire.frames
            .timeout(const Duration(seconds: 80))
            .listen(
              (chunk) {
                if (done) return;
                try {
                  for (final item in parse(chunk, number)) {
                    messages.add(item);
                  }
                } catch (e) {
                  fail(e);
                }
              },
              onError: fail,
              onDone: () => fail('closed'),
            );
        wire.write(encode('type@=loginreq/roomid@=$number/'));
        wire.write(encode('type@=joingroup/rid@=$number/gid@=-9999/'));
        timer = Timer.periodic(const Duration(seconds: 29), (_) {
          try {
            wire.write(encode('type@=mrkl/'));
          } catch (e) {
            fail(e);
          }
        });
      } catch (e) {
        fail(e);
      }
    }

    messages = StreamController(
      onListen: () => unawaited(start()),
      onCancel: stop,
    );
    return messages.stream;
  }
}
