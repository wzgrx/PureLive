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
      connect:(ensureSubscribed) async {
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
        ensureSubscribed();
        return transport.guest(Uri.https(site.home,'/api/user/info'),
          target ?? Uri(scheme:'wss',host:'im.missevan.com',path:'/ws',queryParameters:{'room_id':id.value}),
          name:'FM_SESS',ensureSubscribed:ensureSubscribed,headers:{...site.headers,'Origin':'https://' + site.home,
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
            case ('pk' || 'global_pk' || 'team_pk',_):
              for (final line in _FmContest.notices(row,type,event,id.value)) {
                yield ChatEvent(ChatKind.system,line);
              }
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
                gift:GiftDetail(name:title,count:count,unitPrice:price != null && price >= 0 ? price : null,
                  icon:_chatImage(gift['icon_url'],const ['missevan.com','maoer.com']),
                  currency:'钻',combo:combined ? uid + '/' + group : ''));
          }
        }
      },
    );
  }
}

/// Notices are local text. A room's HTML links and image CTAs do not work
/// outside the official page and must not be presented as available actions.
abstract final class _FmContest {
  static final _tags = RegExp(r'<(/?)font\b([^<>]*)>|<br\s*/?>',caseSensitive:false);
  static final _hint = RegExp(r'''(?:^|\s)color\s*=\s*['"]?#bdbdbd(?:['"]|\s|$)''',caseSensitive:false);
  static final _spaces = RegExp(r'\s+');

  static String _label(Object? input) {
    if (input is! String || input.isEmpty || input.length>8192) return '';
    final text=StringBuffer();
    var pos=0, hidden=0;
    for (final tag in _tags.allMatches(input)) {
      if (hidden==0) text.write(input.substring(pos,tag.start));
      pos=tag.end;
      if (tag[1]==null) {
        if (hidden==0) text.write(' ');
      } else if (tag[1]=='/') {
        if (hidden>0) hidden--;
      } else if (hidden>0 || _hint.hasMatch(tag[2]!)) {
        hidden++;
      }
    }
    if (hidden==0) text.write(input.substring(pos));
    return _htmlChatText(text.toString()).replaceAll(_spaces,' ').trim();
  }

  static String _duel(String event,Json pk,String room) => switch (event) {
    'match_start' => '主播正在匹配 PK 对手',
    'match_success' => 'PK 已开始',
    'invite_refuse' => '对方未接受 PK 邀请',
    'invite_timeout' when _str(pk['from_room_id'])==room => 'PK 邀请已超时',
    'finish' || 'close' => switch (_str(pk['result'])) {
      '1' => '主播赢得了本场 PK',
      '0' => '主播本场 PK 惜败',
      '2' => '本场 PK 战成平局',
      _ => '',
    },
    _ => '',
  };

  static const _phantom=<String,String>{
    'match_ready':'幻影 PK 即将开始','match_start':'正在匹配幻影 PK 对手',
    'match_skip':'已跳过本场幻影 PK','match_fail':'本次未匹配到幻影 PK 对手',
    'match_success':'幻影 PK 已开始','finish':'幻影 PK 已结束',
    'update':'','match_stop':'','close':'','punish_finish':'',
    'mute':'','forced_mute':'','unmute':'','forced_unmute':'',
    'invite_request':'','rank_invite_request':'','invite_cancel':'',
    'invite_refuse':'','invite_timeout':'',
  };

  static Iterable<String> notices(Json row,String kind,String event,String room) sync* {
    final pk=_map(row['pk']);
    if (kind=='team_pk') {
      final line=_label(pk['message_tip']);
      if (line.isNotEmpty) yield line;
      return;
    }
    final global=kind=='global_pk';
    if (global && (row['pk'] is! Map || !_phantom.containsKey(event))) return;
    final raid=const {'match_success','update','finish','close'}.contains(event)
        ? _label(_map(_map(row['raid'])['progress'])['message_tip']) : '';
    var line=global ? _label(pk['message_tip']) : _duel(event,pk,room);
    if (global && line.isEmpty) {
      line=event=='finish' ? switch (_str(pk['result'])) {
        '1'=>'主播赢得了本场幻影 PK',
        '2'=>'本场幻影 PK 战成平局',
        '0'=>'本场幻影 PK 惜败',
        _=>_phantom[event]!,
      } : _phantom[event]!;
    }
    // In ordinary PK the blessing precedes the result, in phantom PK it follows.
    if (!global && raid.isNotEmpty && raid!=line) yield raid;
    if (line.isNotEmpty) yield line;
    if (global && raid.isNotEmpty && raid!=line) yield raid;
  }
}
