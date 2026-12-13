part of 'astra_providers.dart';

Object? _looseJson(Object? payload) {
  if (payload is! String || payload.length > 2097152) return payload;
  try { return jsonDecode(payload); } on FormatException { return null; }
}

int _chatTint(Object? value) {
  if (value is int && value > 0) return value & 0xffffff;
  final hex = _str(value).replaceFirst('#','');
  return RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex) ? int.parse(hex,radix:16) : 0xffffff;
}

class KickChat implements LiveChat {
  KickChat(this.site,this.socket);
  final Kick site;
  final Sockets socket;
  @override
  Stream<ChatEvent> listen(RoomId id) {
    late String chat,stream,gifts;
    bool subscribed = false;
    const empty = <String,Object?>{};
    void push(TextDuplex wire,String action,[Json data = empty]) =>
        wire.sendText(jsonEncode({'event':'pusher:' + action,'data':data}));
    return _textEvents(
      connect:() async {
        final info = await site.data(site.home,'/api/v2/channels/' + id.value.toLowerCase());
        final chatId = _number(_map(info['chatroom'])['id']),channel = _number(info['id']);
        if (info['is_banned'] == true || _str(info['slug']).toLowerCase() != id.value.toLowerCase() ||
            channel < 1 || chatId < 1) throw const Failure(Problem.unavailable,'频道未开放聊天');
        chat = 'chatrooms.' + chatId.toString() + '.v2';
        stream = 'channel.' + channel.toString();
        gifts = 'channel_' + channel.toString();
        return socket.dial(Uri.parse('wss://ws-us2.pusher.com/app/34bf7a0ff419a2a775b9?protocol=7&client=js&version=8.4.0&flash=false'),
            headers:{'Origin':'https://kick.com','User-Agent':site.headers['User-Agent']!});
      },
      silent:const Duration(seconds:85),
      interval:const Duration(seconds:30),
      start:(_) {},
      tick:(wire) {
        if (!subscribed) throw const Failure(Problem.transport,'订阅 Kick 聊天超时');
        push(wire,'ping');
      },
      decode:(wire,text) sync* {
        final item = _map(_looseJson(text));
        final event = _str(item['event']).split('\\').last;
        final channel = item['channel'];
        switch (event) {
          case 'pusher:connection_established':
            for (final label in [chat,stream,gifts]) { push(wire,'subscribe',{'auth':'','channel':label}); }
            return;
          case 'pusher:ping': push(wire,'pong'); return;
          case 'pusher:error':
          case 'pusher_internal:subscription_error':
            if (channel == null || channel == chat) throw const Failure(Problem.transport,'聊天订阅失败');
            return;
          case 'pusher_internal:subscription_succeeded':
            if (channel == chat) {
              subscribed = true;
              yield const ChatEvent(ChatKind.connected,'已连接');
            }
            return;
        }
        final row = _map(_looseJson(item['data']));
        if (channel == stream && event == 'StopStreamBroadcast') throw const Failure(Problem.offline,'主播已下播');
        if (channel != chat && channel != gifts) return;
        final inner = _map(row['message']);
        final author = _map(row['sender'] ?? row['user']);
        final username = _str(author['username']);
        final uid = _str(author['id']);
        if (event == 'MessageDeletedEvent' && channel == chat) {
          final key = _str(inner['id'] ?? row['message_id']);
          if (key.isNotEmpty) yield ChatEvent(ChatKind.deletion,'',id:key);
          return;
        }
        if (username.isEmpty) return;
        if (channel == gifts && event == 'KicksGifted') {
          final gift = _map(row['gift']);
          final amount = _number(gift['amount']);
          if (gift.isEmpty) return;
          final label = _str(gift['name']);
          final message = _str(row['message']);
          yield ChatEvent(message.isNotEmpty ? ChatKind.highlight : ChatKind.gift,'送出 ' + (label.isEmpty ? 'Kicks' : label) +
              (message.isEmpty ? '' : ' · ' + message),author:username,senderId:uid,
              id:_str(row['gift_transaction_id']),
              gift:GiftDetail(count:1,unitPrice:amount > 0 ? amount : null,currency:'Kicks'));
        } else if (event == 'ChatMessageEvent' && channel == chat) {
          final line = inner.isEmpty ? row : inner;
          if (!{'','message','reply'}.contains(_str(line['type']))) return;
          if (line['chatroom_id'] != null && 'chatrooms.' + _str(line['chatroom_id']) + '.v2' != chat) return;
          final body = _str(line['content'] ?? line['message']).replaceAllMapped(
            RegExp(r'\[emote:\d+:([^\]]{1,96})\]'),(m) => '[' + m[1]! + ']');
          if (body.isEmpty) return;
          final face = _map(author['identity']);
          final badge = _rows(face['badges']).where((r) => r['type'] == 'level').firstOrNull;
          yield ChatEvent(ChatKind.text,body,id:_str(line['id']),author:username,senderId:uid,
            userLevel:int.tryParse(_str(badge?['count'])),color:_chatTint(face['color']));
        }
      },
    );
  }
}

class ShowroomChat implements LiveChat {
  ShowroomChat(this.site,this.socket);
  final Showroom site;
  final Sockets socket;
  @override
  Stream<ChatEvent> listen(RoomId id) {
    late String key;
    return _textEvents(
      connect:() async {
        var number = id.value;
        if (_number(number) <= 0) {
          final room = await site.data(site.home,'/api/room/status',{'room_url_key':number});
          number = _str(room['room_id']);
        }
        if (_number(number) <= 0) throw const Failure(Problem.unavailable,'未找到直播间');
        final live = await site.data(site.home,'/api/live/live_info',{'room_id':number});
        final host = _str(live['bcsvr_host']).toLowerCase();
        key = _str(live['bcsvr_key']);
        if (!RegExp(r'^[a-z0-9.-]+\.showroom-live\.com$').hasMatch(host) ||
            key.isEmpty || key.length > 256 || RegExp(r'[\x00-\x20\x7f]').hasMatch(key)) {
          throw const Failure(Problem.unavailable,'未取得当前场次的公开弹幕地址');
        }
        return socket.dial(Uri(scheme:'wss',host:host,path:'/'),headers:{'Origin':'https://' + site.home});
      },
      connectedOnOpen:true,start:(wire) => wire.sendText('SUB\t' + key),
      interval:const Duration(minutes:1),silent:const Duration(seconds:135),
      tick:(wire) => wire.sendText('PING\tshowroom'),
      decode:(wire,text) sync* {
        if (text.startsWith('PING\t')) { wire.sendText('ACK\tshowroom'); return; }
        final start = 'MSG\t' + key + '\t';
        if (!text.startsWith(start)) return;
        final info = _map(_looseJson(text.substring(start.length)));
        final kind = _number(info['t']),name = _str(info['ac']),uid = _str(info['u']);
        if (kind == 1 && _str(info['cm']).isNotEmpty) {
          yield ChatEvent(ChatKind.text,_str(info['cm']),author:name,senderId:uid,
            userLevel:int.tryParse(_str(info['cl'])));
        }
        final item = _str(info['g']);
        if (kind == 2 && RegExp(r'^\d{1,16}$').hasMatch(item)) {
          final n = _number(info['n']).clamp(1,100000);
          yield ChatEvent(ChatKind.gift,'送出礼物 ×' + n.toString(),author:name,senderId:uid,
            gift:GiftDetail(count:n,icon:Uri.https('static.showroom-live.com','/image/gift/' + item + '_s.png')));
        }
      },
    );
  }
}

class TwitChat implements LiveChat {
  TwitChat(this.site,this.socket);
  final TwitCasting site;
  final Sockets socket;
  @override
  Stream<ChatEvent> listen(RoomId id) => _textEvents(
    connect:() async {
      final info = await site.data(site.home,'/streamserver.php',{'target':id.value,'mode':'client','player':'pc_web'});
      final live = _map(info['movie']);
      final code = _str(live['id']);
      if (live['live'] == false || _number(code) < 1) throw const Failure(Problem.offline,'主播已下播');
      final raw = await site.http.read(Uri.https(site.home,'/eventpubsuburl.php'),
        headers:site.headers,form:{'movie_id':code},maxBytes:65536);
      final link = Uri.tryParse(_str(_map(_looseJson(raw))['url']));
      if (link == null || link.scheme != 'wss' || link.userInfo.isNotEmpty || link.hasPort ||
          !(link.host == site.home || link.host.endsWith('.' + site.home)) ||
          !link.path.contains('/streams/' + code + '/')) {
        throw const Failure(Problem.unavailable,'公开聊天地址已失效');
      }
      return socket.dial(link.replace(query:link.query.isEmpty ? 'gift=1' : link.query + '&gift=1'),
          headers:{'Origin':'https://' + site.home,'User-Agent':'Mozilla/5.0'});
    },
    start:(_) {},connectedOnOpen:true,silent:const Duration(seconds:30),
    decode:(_,raw) sync* {
      final packet = _looseJson(raw);
      for (final row in (packet is List ? packet : [packet]).whereType<Json>().take(2000)) {
        final gift = row['type'] == 'gift';
        if (!gift && row['type'] != 'comment') continue;
        final from = _map(row[gift ? 'sender' : 'author']);
        final name = _firstLabel([from['name'],from['screenName']]);
        final uid = _str(from['id']),key = _str(row['id']);
        if (gift) {
          final item = _map(row['item']);
          if (item['showsSenderInfo'] == false || _str(item['name']).isEmpty) continue;
          final icon = _webUrl(item['image']);
          yield ChatEvent(ChatKind.gift,'送出 ' + _str(item['name']),author:name,senderId:uid,id:key,
            gift:GiftDetail(count:1,icon:icon?.scheme == 'https' ? icon : null));
        }
        final body = row[gift ? 'plainMessage' : 'message'];
        if (body is String && body.trim().isNotEmpty) {
          yield ChatEvent(ChatKind.text,body.trim(),id:key,author:name,senderId:uid);
        }
      }
    },
  );
}

class PicartoChat implements LiveChat {
  PicartoChat(this.site,this.socket);
  final Picarto site;
  final Sockets socket;
  @override
  Stream<ChatEvent> listen(RoomId id) => _textEvents(
    connect:() async {
      final poster = site.http;
      if (poster is! JsonPoster || !site.valid(id.value)) throw const Failure(Problem.unsupported,'缺少聊天连接参数');
      final body = await (poster as JsonPoster).postJson(Uri.https('ptvintern.picarto.tv','/ptvapi'),{
        'query':r'query ChatGuest($name: String) { generateJwtToken(channel_name: $name) { key } }',
        'variables':{'name':id.value},
      },headers:{...site.headers,'Origin':'https://picarto.tv'});
      final grant = _str(_map(_map(_map(_looseJson(body))['data'])['generateJwtToken'])['key']);
      if (grant.length > 4096 || !RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$').hasMatch(grant)) {
        throw const Failure(Problem.unavailable,'未获得访客聊天权限');
      }
      return socket.dial(Uri(scheme:'wss',host:'chat.picarto.tv',path:'/chat/token=' + grant),
          headers:{'Origin':'https://picarto.tv','User-Agent':site.headers['User-Agent']!});
    },
    connectedOnOpen:true,start:(_) {},
    interval:const Duration(seconds:50),
    tick:(wire) => wire.sendText('{"type":"ping","message":"__ping__"}'),
    decode:(_,raw) sync* {
      final data = _map(_looseJson(raw));
      if (data['success'] == false && data['code'] == 'JWT_TOKEN') {
        throw const Failure(Problem.transport,'访客聊天已到期');
      }
      if ([true,1,'1'].contains(data['paginated'] ?? data['p'])) return;
      final kind = data['type'] ?? data['t'];
      final content = data['messages'] ?? data['m'];
      if (kind == 'rm') {
        final key = _str(_map(content)['id'] ?? _map(content)['_id']);
        if (key.isNotEmpty) yield ChatEvent(ChatKind.deletion,'',id:key);
        return;
      }
      if (!{'c','ct','system'}.contains(kind) || data['c'] == 'b') return;
      for (final line in _rows(content).take(1000)) {
        final type = line['t'] ?? kind;
        if (!{'c','ct','system'}.contains(type)) continue;
        final name = _str(line['n']),uid = _str(line['u']),key = _str(line['id'] ?? line['_id']);
        final message = _str(line['m']);
        final amount = _number(line['x']);
        if (amount > 0 && (type == 'ct' || [true,1,'1'].contains(line['v']))) {
          yield ChatEvent(ChatKind.highlight,message.isEmpty ? '送出 Kudos' : message,
            author:name,senderId:uid,id:key,gift:GiftDetail(count:1,unitPrice:amount,currency:'Kudos'));
        } else if (message.isNotEmpty) {
          yield ChatEvent(type == 'system' ? ChatKind.system : ChatKind.text,message,
            author:name,senderId:uid,id:key,color:_chatTint(line['k']));
        }
      }
    },
  );
}

class ChzzkChat implements LiveChat {
  ChzzkChat(this.site,this.socket);
  final Chzzk site;
  final Sockets socket;
  int _round = 0;
  @override
  Stream<ChatEvent> listen(RoomId id) {
    late String chat,grant;
    var joined = false;
    return _textEvents(
      connect:() async {
        if (!site.valid(id.value)) throw const Failure(Problem.malformed,'直播间标识有误');
        final status = await site.data(Chzzk.api,'/polling/v3.1/channels/' + id.value + '/live-status');
        final content = _map(status['content']);
        if (content['status'] == 'CLOSE') throw const Failure(Problem.offline,'主播已下播');
        chat = _str(content['chatChannelId']);
        if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(chat)) {
          throw const Failure(Problem.unavailable,'暂无公开聊天频道');
        }
        final replies = await Future.wait([
          site.data('routing.chat.naver.com','/routing/getRouting',{'serviceId':'game'}),
          site.data('comm-api.game.naver.com','/nng_main/v1/chats/access-token',
            {'channelId':chat,'chatType':'STREAMING'}),
        ]);
        final raw = _map(replies[0]['result'])['sessionServerList'];
        final hosts = raw is List ? raw.whereType<String>()
            .where((e) => RegExp(r'^[a-z0-9-]{1,63}\.chat\.naver\.com$').hasMatch(e))
            .take(8).toList() : const <String>[];
        grant = _str(_map(replies[1]['content'])['accessToken']);
        if (hosts.isEmpty || grant.isEmpty || grant.length > 8192) {
          throw const Failure(Problem.unavailable,'聊天服务暂未开放');
        }
        return socket.dial(Uri(scheme:'wss',host:hosts[_round++ % hosts.length],path:'/chat'),
          headers:{'Origin':'https://' + site.home,'User-Agent':site.headers['User-Agent']!});
      },
      silent:const Duration(seconds:65),interval:const Duration(seconds:20),
      start:(wire) {
        wire.sendText(jsonEncode({'ver':'3','cmd':100,'cid':chat,'svcid':'game','tid':1,
          'bdy':{'devType':2001,'uid':null,'auth':'READ','accTkn':grant}}));
        grant = '';
      },
      tick:(wire) {
        if (!joined) throw const Failure(Problem.transport,'CHZZK 聊天连接超时');
        wire.sendText('{"ver":"3","cmd":0}');
      },
      decode:(wire,text) sync* {
        final packet = _map(_looseJson(text));
        if (packet.isEmpty || packet['cid'] != null && packet['cid'] != chat) return;
        final cmd = _number(packet['cmd']),body = packet['bdy'];
        if (cmd == 0) { wire.sendText('{"ver":"3","cmd":10000}'); return; }
        if (cmd == 90102) throw const Failure(Problem.offline,'直播间聊天已结束');
        if (cmd == 10100) {
          if (packet['retCode'] != 0) throw const Failure(Problem.unavailable,'CHZZK 聊天服务繁忙');
          joined = true;
          yield const ChatEvent(ChatKind.connected,'已连接');
          final session = _str(_map(body)['sid']);
          if (session.isNotEmpty) {
            wire.sendText(jsonEncode({'ver':'3','cmd':5101,'svcid':'game','cid':chat,'sid':session,
              'bdy':{'recentMessageCount':50},'tid':2}));
          }
          return;
        }
        if (cmd == 94008 && body is Json && body['blindType'] != 'CANCEL') {
          final who = _str(body['userId']),time = _number(body['messageTime']);
          if (who.isNotEmpty && time > 0) yield ChatEvent(ChatKind.deletion,'',id:who + ':' + time.toString());
          return;
        }
        final backlog = cmd == 15101 && packet['retCode'] == 0;
        if (!backlog && cmd != 93101 && cmd != 93102) return;
        for (final item in _rows(backlog ? _map(body)['messageList'] : body).take(1000)) {
          final status = item[backlog ? 'messageStatusType' : 'msgStatusType'];
          if (status != null && status != 'NORMAL') continue;
          final when = _number(item[backlog ? 'messageTime' : 'msgTime']);
          final type = _number(item[backlog ? 'messageTypeCode' : 'msgTypeCode'] ?? 1);
          final sender = _str(item[backlog ? 'userId' : 'uid']);
          final text = _str(item[backlog ? 'content' : 'msg']);
          final profile = _map(_looseJson(item['profile'])),extras = _map(_looseJson(item['extras']));
          final anonymous = sender == 'anonymous' || extras['isAnonymous'] == true;
          final author = anonymous ? '匿名' : _firstLabel([profile['nickname'],extras['nickname']]);
          final uid = anonymous ? '' : sender;
          final key = when <= 0 ? '' : (anonymous ? 'anonymous' : sender) + ':' + when.toString();
          if (type == 10) {
            final price = _number(extras['payAmount']);
            if (price < 1 && text.isEmpty) continue;
            yield ChatEvent(ChatKind.highlight,text.isEmpty ? '赞助' : text,id:key,author:author,senderId:uid,
              gift:GiftDetail(count:1,unitPrice:price > 0 ? price : null,currency:'奶酪'));
          } else if ((type == 1 || type == 11) && text.isNotEmpty) {
            yield ChatEvent(ChatKind.text,text,author:author,senderId:uid,id:key,
              emotes:_chzzkPictures(text,extras['emojis']));
          } else if (type == 11 || type == 12) {
            yield ChatEvent(ChatKind.system,type == 11 ? '已订阅频道' : '赠送订阅',author:author,senderId:uid,id:key);
          }
        }
      },
    );
  }
}
