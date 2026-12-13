part of 'astra_providers.dart';

class FmMessages implements LiveChat {
  FmMessages(this.site,this.sockets);
  final MissEvan site;
  final Sockets sockets;
  @override
  Stream<ChatEvent> listen(RoomId id) {
    final transport = sockets;
    if (transport is! CompressedSockets) throw const Failure(Problem.unsupported,'缺少访客连接支持');
    final session = _visitorUuid();
    var joined = false;
    return _textEvents(
      connect:() async {
        final room = await site.liveInfo(id.value);
        final addresses = room['websocket'];
        Uri? target;
        if (addresses is List) {
          for (final path in addresses.whereType<String>()) {
            final uri = Uri.tryParse(path);
            if (uri == null || uri.scheme != 'wss' || !uri.host.endsWith('.missevan.com') ||
                uri.hasPort || uri.hasFragment || uri.userInfo.isNotEmpty || path.length > 2048) continue;
            final values = uri.queryParametersAll['room_id'];
            if (values != null && (values.length != 1 || values.single != id.value)) continue;
            target = uri.replace(queryParameters:{...uri.queryParameters,'room_id':id.value});
            break;
          }
        }
        return transport.guest(Uri.https(site.home,'/api/user/info'),
          target ?? Uri(scheme:'wss',host:'im.missevan.com',path:'/ws',queryParameters:{'room_id':id.value}),
          name:'FM_SESS',headers:{...site.headers,'Origin':'https://' + site.home,
            'Referer':'https://' + site.home + '/live/' + id.value});
      },
      start:(wire) => wire.sendText(jsonEncode({'action':'join','type':'room','room_id':int.parse(id.value),'uuid':session})),
      after:const Duration(seconds:8),join:(_) {
        if (!joined) throw const Failure(Problem.unavailable,'语音房间未确认加入');
      },
      interval:const Duration(seconds:30),silent:const Duration(seconds:85),
      tick:(wire) => wire.sendText('❤️'),
      binary:(wire,bytes) sync* {
        if (bytes.isEmpty) return;
        List<int> body = bytes;
        if (bytes[0] == 1) {
          if (bytes.length < 5) return;
          final length = bytes[1] | bytes[2]<<8 | bytes[3]<<16;
          if (length <= 0 || length > 2097152) return;
          try { body = transport.brotliFrame(bytes.sublist(4),length); }
          on FormatException { return; }
          if (body.length != length) return;
        }
        final raw = _looseJson(utf8.decode(body,allowMalformed:true));
        for (final row in (raw is List ? raw : [raw]).whereType<Json>().take(2048)) {
          if (row['room_id'] != null && _str(row['room_id']) != id.value) continue;
          final event = _str(row['event']), type = _str(row['type']);
          if (type == 'room' && event == 'join') {
            if (row['uuid'] != session) continue;
            if (row['code'] != 0) throw const Failure(Problem.unavailable,'该房间拒绝访客连接');
            if (!joined) yield const ChatEvent(ChatKind.connected,'已连接');
            joined = true;
            continue;
          }
          if (!joined) continue;
          final user = _map(row['user']);
          final name = _str(user['username']), uid = _str(user['user_id']);
          switch ((type,event)) {
            case ('message','new' || 'danmaku'):
              final text = _str(row['message']);
              if (text.isEmpty || text.length > 8192) continue;
              final tags = _rows(user['titles']);
              final medal = tags.where((v) => v['type'] == 'medal').firstOrNull;
              final level = tags.where((v) => v['type'] == 'level').firstOrNull;
              yield ChatEvent(ChatKind.text,text,author:name,senderId:uid,id:_str(row['msg_id']),
                badge:_str(medal?['name']),userLevel:int.tryParse(_str(level?['level'])),
                fansLevel:int.tryParse(_str(medal?['level'])));
            case ('room','statistics'):
              final stats = _map(row['statistics']);
              for (final (key,label) in const [('online','在线听众'),('score','热度')]) {
                final value = int.tryParse(_str(stats[key]));
                if (value != null && value >= 0) yield ChatEvent(ChatKind.audience,label,amount:value);
              }
            case ('question','ask'):
              final q = _map(row['question']);
              final text = _str(q['question']),price = int.tryParse(_str(q['price']));
              if (text.isEmpty || price == null || price < 0) continue;
              yield ChatEvent(ChatKind.highlight,text,author:_firstLabel([name,q['username']]),
                senderId:_firstLabel([uid,q['user_id']]),id:_str(q['question_id']),
                gift:GiftDetail(count:1,unitPrice:price,currency:'钻'),
                expiresAt:(_time(q['created_time']) ?? DateTime.now()).add(const Duration(minutes:1)));
            case ('admin','message_clear'):
              if (_number(row['opt']) == 1) {
                yield const ChatEvent(ChatKind.deletion,'',clearRoom:true);
              } else if (_number(row['opt']) == 2 && row['msg_ids'] is List) {
                for (final id in (row['msg_ids'] as List).take(2048).map(_str).toSet()) {
                  if (id.isNotEmpty) yield ChatEvent(ChatKind.deletion,'',id:id);
                }
              }
            case ('noble','registration' || 'renewal' || 'cross_registration' || 'cross_renewal'):
              final rank = _str(_map(row['noble'])['name']);
              if (rank.isNotEmpty) yield ChatEvent(ChatKind.system,
                (event.endsWith('renewal') ? '续费了' : '开通了') + rank + '贵族',senderId:uid,author:name);
            case ('gift','send'):
              final gift = _map(row['gift']), combo = _map(row['combo']);
              final title = _str(gift['name']),price = int.tryParse(_str(gift['price']));
              if (title.isEmpty) continue;
              final group = _str(combo['id']);
              final count = max(1,max(_number(gift['num']),_number(combo['num']))).clamp(1,1000000);
              final extra = _str(_map(row['lucky'])['name']);
              final ref = _str(row['oid']);
              final combined = group.isNotEmpty && !RegExp(r'^0+$').hasMatch(group);
              yield ChatEvent(ChatKind.gift,'送出 $title ×$count' + (extra.isEmpty ? '' : ' · 开出 $extra'),
                author:name,senderId:uid,id:combined || ref == '0' ? '' : ref,
                gift:GiftDetail(count:count,unitPrice:price != null && price >= 0 ? price : null,
                  icon:_chatImage(gift['icon_url'],const ['missevan.com','maoer.com']),
                  currency:'钻',combo:combined ? uid + '/' + group : ''));
          }
        }
      },
    );
  }
}
