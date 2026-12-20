part of 'astra_providers.dart';

class LookChat extends _ProgrammeChat {
  LookChat(this.site,this.sockets);
  final LookLive site;
  final Sockets sockets;
  static final _packet = RegExp(r'^(\d+):(\d*)(\+)?:([^:]*)(?::([\s\S]*))?$');
  static Iterable<String> _split(String data) sync* {
    if (!data.startsWith('\ufffd')) {
      yield data;
      return;
    }
    var start = 0;
    while (start < data.length && data.codeUnitAt(start) == 65533) {
      final end = data.indexOf('\ufffd',start+1);
      if (end < 0 || end-start > 9) return;
      final n = int.tryParse(data.substring(start+1,end));
      if (n == null || n <= 0 || n > data.length-end-1) return;
      start = end+1+n;
      yield data.substring(end+1,start);
    }
  }

  static String _subscribe(int room) {
    // Public Yunxin application identifier used by LOOK's browser client.
    const app = '3a6a3e48f6854dfa4e4464f3bdaec3b4';
    String nonce() => _visitorUuid().replaceAll('-','');
    final device = nonce(),visitor = 'nimanon_' + nonce(),session = nonce();
    final who = <String,Object>{'1':app,'2':visitor,'3':device,'5':room,'8':0,
      '20':'匿名用户','21':' ','26':session,'38':1};
    final client = <String,Object>{'4':'Windows 10 64-bit','6':'47','8':1,'9':1,'13':device,
      '18':app,'19':visitor,'24':'Chrome 140.0.0.0','26':session,'1000':''};
    return '3:::' + jsonEncode({'SID':13,'CID':2,'SER':1,'Q':[
      {'t':'byte','v':1},{'t':'Property','v':who},{'t':'Property','v':client},
    ]});
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    late int channel;
    bool anonymous = true, joined = false, sent = false;
    int idle = 0;
    return _textEvents(
      connect:(ensureSubscribed) async {
        if (id.source!=site.id || !site.valid(id.value)) {
          throw const Failure(Problem.malformed,'LOOK 房间号无效');
        }
        final (current,room)=await site.publicShow(site.stub(id.value));
        _matchShow(expected,current.liveOccurrence,owner:current.userId);
        anonymous = room['anonymousMode'] == true;
        channel = _number(_map(room['roomInfo'])['roomId']);
        if (channel <= 0 || channel > 9007199254740991) throw const Failure(Problem.unavailable,'缺少聊天室信息');
        ensureSubscribed();
        final addresses = (await site._post('chat/address',{'liveRoomNo':id.value,'os':0}))['address'];
        if (addresses is! List) throw const Failure(Problem.unavailable,'LOOK 没有分配聊天线路');
        final headers = {...site.headers,'Origin':'https://' + site.home,
          'Referer':'https://' + site.home + '/live?id=' + id.value};
        for (final server in addresses.whereType<String>().take(5)) {
          ensureSubscribed();
          if (!RegExp(r'^[a-zA-Z0-9.-]+:\d{1,5}$').hasMatch(server)) continue;
          final u = Uri.tryParse('https://' + server + '/socket.io/1/');
          if (u == null || u.port < 1 || u.port > 65535 ||
              !const ['yunxinfw.com','netease.im','163.com','netease.com','yunxinapi.com'].any((s) => _atHost(u.host,s))) continue;
          try {
            final reply = await site.http.read(u.replace(queryParameters:{
              't':DateTime.now().millisecondsSinceEpoch.toString()}),headers:headers,maxBytes:4096);
            final fields = reply.trim().split(':');
            if (fields.length < 4 || !fields[3].split(',').contains('websocket') ||
                !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(fields.first)) continue;
            ensureSubscribed();
            return await sockets.dial(u.replace(scheme:'wss',path:u.path+'websocket/'+fields.first),headers:headers);
          } catch (_) { continue; }
        }
        throw const Failure(Problem.transport,'LOOK 聊天线路均未连接');
      },
      start:(_) {},after:const Duration(seconds:10),join:(_) {
        if (!joined) throw const Failure(Problem.transport,'LOOK 聊天订阅超时');
      },
      interval:const Duration(seconds:30),silent:const Duration(seconds:93),
      tick:(s) {
        if (++idle % 6 == 0) s.sendText('3:::{"SID":1,"CID":2,"SER":0}');
      },
      decode:(s,text) sync* {
        for (final raw in _split(text).take(1024)) {
          final m = _packet.firstMatch(raw);
          if (m == null || (m[4] ?? '').isNotEmpty) continue;
          switch (m[1]) {
            case '0' || '7':
              throw const Failure(Problem.transport,'LOOK 聊天连接已中断');
            case '1':
              if (!sent) { sent = true; s.sendText(_subscribe(channel)); }
            case '2':
              s.sendText('2::');
            case '3':
              if (m[3] == null && m[2]!.isNotEmpty) s.sendText('6:::' + m[2]!);
              final reply = _map(_looseJson(m[5]));
              final status = _number(reply['code']);
              var sid = _number(reply['sid']),cmd = _number(reply['cid']);
              Object? args = reply['r'];
              if (args is! List) continue;
              if (sid == 4 && (cmd == 10 || cmd == 11)) {
                final inner = _map(args.elementAtOrNull(1));
                final header = _map(inner['headerPacket']);
                sid = _number(header['sid']);
                cmd = _number(header['cid']);
                args = inner['body'];
              }
              if (sid != 13) continue;
              if (cmd == 2) {
                if (status != 200) throw const Failure(Problem.unavailable,'聊天室未开放访客权限');
                if (!joined) yield const ChatEvent(ChatKind.connected,'已连接');
                joined = true;
              } else if (cmd == 3 && status == 200) {
                throw const Failure(Problem.unavailable,'频道已结束本次聊天会话');
              } else if (cmd == 7 && status == 200 && joined && args is List) {
                final entry = _message(_map(args.firstOrNull),anonymous);
                if (entry != null) yield entry;
              }
          }
        }
      },
    );
  }

  ChatEvent? _message(Json raw,bool anonymous) {
    final data = _map(_looseJson(raw['4']));
    final body = _map(data['content'] ?? data['c']);
    final risk = _map(body['commonCtrl'])['riskLevelKey'];
    if (risk != null && risk != false && risk != 0 && risk != '') return null;
    final author = _map(body['user'] ?? body['u']);
    final club = _map(author['fanClubInfo']);
    int? positive(List<Object?> fields) {
      for(final field in fields) {
        final level=_number(field);
        if(level>0) return level;
      }
      return null;
    }
    final nickname = _firstLabel([author['nickname'],author['nickName'],author['n']]);
    final name = anonymous && nickname.isNotEmpty ? String.fromCharCode(nickname.runes.first) + '***' : nickname;
    final sender = anonymous ? '' : _firstLabel([author['userId'],author['i'],raw['21']]);
    String text;
    GiftDetail? gift;
    if (_str(raw['2']) == '0' && data['bizName'] == 'iplay') {
      text = _str(raw['3']);
    } else if (_str(raw['2']) == '100' && raw['21'] == 'musiclive_server' && _number(data['type']) == 2601) {
      final symbol = _str(_map(_looseJson(body['emoji']))['name']);
      if (symbol.isEmpty) return null;
      text = '[$symbol]';
    } else if (_str(raw['2']) == '100' && _number(data['type']) == 102 && _number(body['giftId']) > 0) {
      final n = _number(body['number']).clamp(1,1000000);
      final value = int.tryParse(_str(body['giftWorth']));
      text = '送出 ' + _firstLabel([body['giftName'],'礼物']) + ' ×$n';
      gift = GiftDetail(name:_firstLabel([body['giftName'],'礼物']),count:n,unitPrice:value != null && value >= 0 ? value : null,currency:'音符',
          icon:_chatImage(body['giftIconUrl'],const ['126.net','163.com']));
    } else { return null; }
    if (text.isEmpty || text.length > 8192) return null;
    return ChatEvent(gift == null ? ChatKind.text : ChatKind.gift,text,
      author:name,senderId:sender,id:_str(raw['1']),gift:gift,
      badge:_firstLabel([author['fanClubName'],author['fcn'],club['fanClubName']]),
      sentAt:_time(raw['20']),
      userLevel:positive([author['liveLevel'],author['l']]),
      fansLevel:positive([author['fanClubLevel'],author['fcl'],club['fanClubLevel']]));
  }
}
