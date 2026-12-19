part of 'astra_providers.dart';

class SixComments extends _ProgrammeChat {
  SixComments(this.site,this.transport);
  final SixRooms site;
  final Sockets transport;

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    final socket = transport;
    if (socket is! CompressedSockets) throw const Failure(Problem.unsupported,'缺少原始压缩帧支持');
    final guest = 1800000000 + Random.secure().nextInt(100000000);
    bool joined = false;
    late String owner;
    return _textEvents(
      connect:(ensureSubscribed) async {
        final (room,_) = await site._inspect(site.stub(id.value));
        if (room.status != Broadcast.live) throw const Failure(Problem.offline,'主播未开播');
        if (room.listingNotice!=null) throw const Failure(Problem.unsupported,'当前场次未开放观看');
      _matchShow(expected,room.liveOccurrence,owner:room.userId);
      owner = room.userId;
        final origin = 'https://' + site.home;
        ensureSubscribed();
        final raw = await site.http.read(Uri.https(site.home,'/room/getChat.php',{'rid':owner}),
          headers:{...site.headers,'Referer':origin + '/' + id.value,
            'X-Requested-With':'XMLHttpRequest','Accept':'application/json, text/javascript, */*; q=0.01'});
        final hosts = _map(_looseJson(raw))['websock'];
        if (hosts is List) {
          for (final host in hosts.whereType<String>().take(5)) {
            ensureSubscribed();
            if (!RegExp(r'^[\w.-]+:\d{1,5}$').hasMatch(host)) continue;
            final server = Uri.tryParse('wss://' + host);
            if (server == null || !_atHost(server.host,'6rooms.com') || server.port < 1 || server.port > 65535) continue;
            try {
              return await socket.dial(server,headers:{'User-Agent':site.headers['User-Agent']!,'Origin':origin});
            } catch (_) { continue; }
          }
        }
        throw const Failure(Problem.transport,'六间房聊天线路未连接');
      },
      start:(s) => s.sendText('command=login\r\nuid=$guest\r\nencpass=\r\nroomid=$owner\r\n'),
      after:const Duration(seconds:7),join:(_) {
        if (!joined) throw const Failure(Problem.transport,'六间房入场超时');
      },
      interval:const Duration(seconds:16),silent:const Duration(seconds:85),
      tick:(s) => s.sendText('command=sendmessage\r\ncontent=y8vPLwAA\r\n'),
      decode:(s,text) sync* {
        final fields = <String,String>{};
        for (final line in const LineSplitter().convert(text).take(64)) {
          final i = line.indexOf('=');
          if (i > 0) fields[line.substring(0,i)] = line.substring(i+1).trim();
        }
        final content = fields['content'];
        if (content == null) return;
        if (fields['command'] == 'result') {
          if (content == 'login.failed') throw const Failure(Problem.unavailable,'六间房未接受访客连接');
          if (!joined && content == 'login.success') {
            joined = true;
            yield const ChatEvent(ChatKind.connected,'已连接');
          }
          return;
        }
        if (!joined || fields['command'] != 'receivemessage') return;
        Json reply;
        try {
          final bytes = base64Decode(content.replaceAll('(','+').replaceAll(')','/').replaceAll('@','='));
          final decoded = fields['enc'] == 'yes' ? socket.rawFrame(bytes,4194304) : bytes;
          reply = _map(jsonDecode(utf8.decode(decoded)));
        } on FormatException { return; }
        final status = _str(reply['flag']);
        if (status == '001') {
          yield* _events(_map(reply['content']),0);
        } else if (const {'101','102','103','104','109','110','111','112','113','114','204','305','306'}.contains(status)) {
          throw const Failure(Problem.unavailable,'本次访客会话已结束');
        }
      },
    );
  }

  Iterable<ChatEvent> _events(Json row,int depth,{bool batchLine = false}) sync* {
    if (depth > 4 || row.isEmpty) return;
    final client = row['cli'];
    if (client != null && client != false && client != 0 && client != '' && client != true && _number(client).isEven) return;
    if (row.containsKey('newLimitLevel') && _number(row['newLimitLevel']) != -1) return;
    final level = int.tryParse(_str(row['starLimitLevel']));
    if (level != null && level != -1) return;
    final type = batchLine ? '101' : _str(row['typeID']);
    if (type == '1413' || type == '110') {
      for (final item in _rows(row['content']).take(1024)) {
        yield* _events(item,depth+1,batchLine:type == '110');
      }
      return;
    }
    final detail = _map(row['content']);
    final follow = type == '324';
    final mystery = _number(row['supremeMystery']) == 1;
    final uid = mystery ? '' : _str(follow ? detail['uid'] : row['fid']);
    final name = mystery ? '神秘用户' : _str(follow ? detail['alias'] : row['from']);
    String label(Object? raw) => _htmlChatText(_str(raw).replaceAll('&amp;','&'));
    if (type == '201') {
      final item = _str(detail['item']);
      if (uid.isEmpty || uid == '0' || const {'','0','106','1516'}.contains(item)) return;
      final coins = _number(detail['giftCoin']);
      final n = _number(detail['num']).clamp(1,1000000);
      final key = _str(_map(detail['keep'])['tmp_id']);
      final ongoing = _number(detail['isContinue']) == 1 && key.isNotEmpty && key != '0';
      final qty = n*(ongoing ? _number(detail['groupnum']).clamp(1,100000) : 1);
      final title = _firstLabel([label(detail['itemName']),'礼物']);
      yield ChatEvent(ChatKind.gift,'送出 $title ×$qty',author:name,senderId:uid,id:ongoing ? '' : _str(row['askId']),
        gift:GiftDetail(name:title,count:qty,combo:ongoing ? '$uid/$item/$key' : '',
          currency:'六币',unitPrice:coins > 0 && coins%n == 0 ? coins~/n : null,
          icon:_chatImage(detail['aiGiftPic'],const ['6.cn','6rooms.com','6img.com'])));
      return;
    }
    if (type == '101' && name.isEmpty || follow && _number(detail['type']) != 1) return;
    if (!const {'101','108','324'}.contains(type)) return;
    final picture = _chatImage(_map(row['picEmoji'])['pic'],const ['6.cn','6rooms.com','6img.com']);
    final text = picture != null ? '[AI表情]' : label(follow ? detail['msg'] : row['content']);
    if (text.isEmpty) return;
    final key = _str(detail['id']);
    final promoted = type != '101';
    yield ChatEvent(promoted ? ChatKind.highlight : ChatKind.text,text,author:name,senderId:uid,
      id:follow && key.isNotEmpty ? 'follow:$key' : '',
      emotes:[if (picture != null) ChatEmote(0,text.length,picture)],
      expiresAt:promoted ? (_time(row['tm']) ?? DateTime.now()).add(const Duration(minutes:1)) : null,
      gift:promoted ? GiftDetail(count:1,unitPrice:follow ? 2000 : 1000,currency:'六币') : null);
  }
}
