part of 'astra_providers.dart';

class BiliChat implements LiveChat {
  BiliChat(this.source, this.sockets);
  final Bilibili source;
  final Sockets sockets;

  Future<Json> _session(String room) async {
    final nav = jsonDecode(
      await source.http.read(
        Uri.https('api.bilibili.com', '/x/web-interface/nav'),
        headers: Bilibili._headers,
      ),
    );
    final image = nav['data']?['wbi_img'];
    if (image == null) throw const Failure(Problem.unavailable, '弹幕服务暂不可用');
    String basename(String key) =>
        Uri.parse(image[key] as String).pathSegments.last.split('.').first;
    final pair = basename('img_url') + basename('sub_url');
    if (pair.length < 64) throw const FormatException('平台返回异常');
    const order = [
      46,
      47,
      18,
      2,
      53,
      8,
      23,
      32,
      15,
      50,
      10,
      31,
      58,
      3,
      45,
      35,
      27,
      43,
      5,
      49,
      33,
      9,
      42,
      19,
      29,
      28,
      14,
      39,
      12,
      38,
      41,
      13,
    ];
    final suffix = order.map((n) => pair[n]).join();
    final query = {
      'id': room,
      'type': '0',
      'wts': (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
    };
    final encoded = Uri(queryParameters: query).query + suffix;
    query['w_rid'] = md5.convert(utf8.encode(encoded)).toString();
    final result = await source.data(
      '/xlive/web-room/v1/index/getDanmuInfo',
      query,
    );
    if (result is! Json || result['token'] is! String || result['token'] == '')
      throw const Failure(Problem.unavailable, '暂时没有可用的弹幕会话');
    final who = _map(nav['data']);
    return {...result,'viewer':who['isLogin'] == true ? _number(who['mid']) : 0};
  }

  @override
  Stream<ChatEvent> listen(RoomId id) {
    late StreamController<ChatEvent> out;
    StreamSubscription<List<int>>? subscription;
    Timer? beat, deadline;
    Duplex? connection;
    bool cancelled = false, ready = false;
    Future<void> stop() async {
      if (cancelled) return;
      cancelled = true;
      beat?.cancel();
      deadline?.cancel();
      await subscription?.cancel();
      await connection?.close();
    }

    void failed(Object error) {
      if (cancelled) return;
      out.addError(
        error is Failure ? error : const Failure(Problem.transport, '弹幕连接中断'),
      );
      unawaited(stop());
      unawaited(out.close());
    }

    Future<void> start() async {
      try {
        final room = int.tryParse(id.value);
        if (room == null || room <= 0) throw const FormatException('房间号无效');
        final session = await _session(id.value);
        if (cancelled) return;
        final hosts = Bilibili.rows(session['host_list']);
        final host =
            hosts
                .map((v) => v['host'])
                .whereType<String>()
                .where((v) => v.endsWith('.bilibili.com'))
                .firstOrNull ??
            'broadcastlv.chat.bilibili.com';
        final ws = await sockets.dial(
          Uri(scheme: 'wss', host: host, path: '/sub'),
          headers: {
            ...Bilibili._headers,
            'Origin': 'https://live.bilibili.com',
          },
        );
        if (cancelled) {
          await ws.close();
          return;
        }
        connection = ws;
        deadline = Timer(
          const Duration(seconds: 9),
          () => failed(const Failure(Problem.transport, '弹幕连接超时')),
        );
        subscription = ws.frames
            .timeout(const Duration(seconds: 70))
            .listen(
              (chunk) {
                if (cancelled) return;
                try {
                  for (final msg in decode(chunk)) {
                    if (msg.kind == ChatKind.connected && !ready) {
                      ready = true;
                      deadline?.cancel();
                      beat = Timer.periodic(const Duration(seconds: 27), (_) {
                        try {
                          ws.write(packet(2, ''));
                        } catch (e) {
                          failed(e);
                        }
                      });
                    }
                    if (!cancelled) out.add(msg);
                  }
                } catch (e) {
                  failed(e);
                }
              },
              onError: failed,
              onDone: () => failed(const Failure(Problem.transport, '连接已结束')),
            );
        ws.write(
          packet(
            7,
            jsonEncode({
              'uid': session['viewer'],
              'roomid': room,
              'protover': sockets is CompressedSockets ? 3 : 2,
              'platform': 'web',
              'type': 2,
              'key': session['token'],
            }),
          ),
        );
      } catch (e) {
        failed(e);
      }
    }

    out = StreamController<ChatEvent>(
      onListen: () => unawaited(start()),
      onCancel: stop,
    );
    return out.stream;
  }

  static Uint8List packet(int type, String payload) {
    final bytes = utf8.encode(payload);
    final out = Uint8List(bytes.length + 16);
    ByteData.sublistView(out)
      ..setUint32(0, out.length)
      ..setUint16(4, 16)
      ..setUint16(6, 1)
      ..setUint32(8, type)
      ..setUint32(12, 1);
    out.setAll(16, bytes);
    return out;
  }

  Iterable<ChatEvent> decode(List<int> data, {int depth = 0}) sync* {
    const max = 4 * 1024 * 1024;
    if (depth > 1 || data.length > max) throw const FormatException('弹幕帧太大');
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    final header = ByteData.sublistView(bytes);
    var pos = 0;
    while (pos + 16 <= bytes.length) {
      final total = header.getUint32(pos);
      final offset = header.getUint16(pos + 4);
      if (offset < 16 || total < offset || total + pos > bytes.length)
        throw const FormatException('弹幕长度错误');
      final encoding = header.getUint16(pos + 6);
      final op = header.getUint32(pos + 8);
      final body = Uint8List.sublistView(bytes, pos + offset, pos + total);
      pos += total;
      if (op != 5 && op != 8) continue;
      if (encoding == 2) {
        yield* decode(sockets.inflate(body, maxBytes: max), depth: depth + 1);
        continue;
      }
      final decoder = sockets;
      if (encoding == 3 && decoder is CompressedSockets) {
        if (depth > 0) throw const FormatException('嵌套弹幕压缩');
        yield* decode(decoder.brotliFrame(body,max),depth:depth+1);
        continue;
      }
      if (encoding > 1) continue;
      dynamic object;
      try {
        object = jsonDecode(utf8.decode(body));
      } on FormatException {
        continue;
      }
      if (object is! Json) continue;
      if (op == 8) {
        if (object['code'] != 0)
          throw const Failure(Problem.login, '当前访客弹幕连接未获确认');
        yield const ChatEvent(ChatKind.connected, '已连接');
        continue;
      }
      yield* parse(object);
    }
  }

  static ({String name,int? rank,BadgePalette? colors}) _medal(
    List<Object?> users, {Object? older, Object? gift}
  ) {
    int? number(Object? v) => v is int ? v : v is String ? int.tryParse(v) : null;
    int? rgb(Object? v) {
      final value = number(v);
      return value != null && value >= 0 && value <= 0xffffff ? value : null;
    }
    String title(Object? v) => v is String ? v.trim() : '';
    int? level(Object? v) {
      final n = number(v);
      return n != null && n > 0 ? n : null;
    }
    Object? at(int i) => older is List && i < older.length ? older[i] : null;
    final oldName = title(at(1)), oldRank = level(at(0));
    BadgePalette? oldColors() {
      final start = rgb(at(8)) ?? rgb(at(4));
      return start == null ? null : BadgePalette(start,end:rgb(at(9)),edge:rgb(at(7)));
    }
    for (final raw in [for(final u in users) _map(u)['medal'],gift]) {
      if (raw is! Map) continue;
      final name = title(raw['name'] ?? raw['medal_name']);
      if (name.isEmpty) continue;
      final rank = level(raw['level'] ?? raw['medal_level']);
      final start = rgb(raw['color_start']) ?? rgb(raw['color']) ??
          rgb(raw['medal_color_start']) ?? rgb(raw['medal_color']);
      final colors = start != null
          ? BadgePalette(start, end:rgb(raw['color_end'] ?? raw['medal_color_end']),
              edge:rgb(raw['color_border'] ?? raw['medal_color_border']))
          : name == oldName && rank == oldRank ? oldColors() : null;
      return (name:name,rank:rank,colors:colors);
    }
    return (name:oldName,rank:oldName.isEmpty ? null : oldRank,
        colors:oldName.isEmpty ? null : oldColors());
  }

  static Iterable<ChatEvent> parse(Json message) sync* {
    final cmd = (message['cmd'] ?? '').toString().split(':').first;
    Object? part(Object? obj, int i) =>
        obj is List && obj.length > i ? obj[i] : null;
    String str(Object? v) => v is String || v is num ? v.toString() : '';
    String nickname(Object? value) {
      if (value is! Json) return '';
      return str(value['uname'] ?? value['name']);
    }

    final data = message['data'];
    if (cmd == 'DANMU_MSG') {
      final info = message['info'];
      final style = part(info, 0);
      final meta = _map(_looseJson(part(style,15)));
      final people = [meta['user'],meta,message['uinfo'],_map(data)['uinfo']];
      final medal = _medal(people,older:part(info,3));
      final names = [
        for (final raw in people)
          nickname(_map(raw)['base']).trim(),
        str(part(part(info,2),1)).trim(),
      ].where((name) => name.isNotEmpty);
      final user = names.where((n) => !n.contains('**')).firstOrNull ?? names.firstOrNull ?? '';
      final text = str(part(info, 1));
      if (text.isEmpty) return;
      yield ChatEvent(
        ChatKind.text,
        text,
        author: user,
        emotes:_biliPictures(text,style,meta),
        senderId:str(part(part(info,2),0)),
        userLevel:int.tryParse(str(part(part(info,4),0))),
        fansLevel:medal.rank, badge:medal.name, badgePalette:medal.colors,
        color: int.tryParse(str(part(style, 3))) ?? 0xffffff,
      );
    } else if (data is Json) {
      if (cmd == 'SUPER_CHAT_MESSAGE') {
        final ends = int.tryParse(str(data['end_time']));
        final medal = _medal([data['user_info'],data['uinfo']],gift:data['medal_info']);
        yield ChatEvent(
          ChatKind.highlight,
          str(data['message']),
          id: str(data['id']),
          author: nickname(data['user_info']),
          fansLevel:medal.rank, badge:medal.name, badgePalette:medal.colors,
          senderId:str(data['uid']),
          amount: int.tryParse(str(data['price'])) ?? 0,
          expiresAt:ends == null || ends <= 0 || ends > 4102444800 ? null :
              DateTime.fromMillisecondsSinceEpoch(ends * 1000),
        );
      }
      if (cmd == 'SUPER_CHAT_MESSAGE_DELETE' && data['ids'] is List) {
        for (final v in data['ids'] as List) {
          yield ChatEvent(ChatKind.deletion, '', id: str(v));
        }
      }
      if (cmd == 'SEND_GIFT' || cmd == 'SEND_GIFT_V2') {
        final gift = str(data['giftName'] ?? data['gift_name']);
        final medal = _medal([data['sender_uinfo'],data['uinfo']],gift:data['medal_info']);
        if (gift.isNotEmpty)
          yield ChatEvent(
            ChatKind.gift,
            '送出 ' + gift + ' ×' + str(data['num'] ?? 1),
            author: nickname(data),
            fansLevel:medal.rank, badge:medal.name, badgePalette:medal.colors,
            senderId:str(data['uid']),
            gift: GiftDetail(
              count:_number(data['num']).clamp(1,1000000),
              currency:data['coin_type'] == 'gold' ? '金瓜子' : '',
              unitPrice:int.tryParse(_str(data['price'])),
            ),
          );
      }
    }
  }
}
