part of 'astra_providers.dart';

/// One outstanding window at a time. Stop scheduling immediately on disposal,
/// even if a previous HTTP response has not yet arrived.
Stream<ChatEvent> _pollMessages(
    Future<Duration> Function(void Function(ChatEvent),bool Function()) read) {
  late final StreamController<ChatEvent> output;
  Timer? next;
  bool finished = false, busy = false;
  void stop() {
    finished = true;
    next?.cancel();
  }
  void publish(ChatEvent e) {
    if (!finished) output.add(e);
  }
  Future<void> collect() async {
    if (busy || finished || output.isPaused) return;
    busy = true;
    try {
      final delay = await read(publish,() => finished);
      if (!finished && !output.isPaused) {
        next = Timer(Duration(milliseconds:delay.inMilliseconds.clamp(100,60000)),collect);
      }
    } catch (error) {
      if (!finished) {
        stop();
        output.addError(error is Failure ? error : const Failure(Problem.transport,'读取弹幕出现异常'));
        unawaited(output.close());
      }
    } finally {
      busy = false;
    }
  }
  output = StreamController<ChatEvent>(onListen:collect,onPause:() => next?.cancel(),
    onResume:collect,onCancel:stop);
  return output.stream;
}

class SteamMessages implements LiveChat {
  SteamMessages(this.site);
  final SteamBroadcast site;
  static Uri _window(String template,int offset) {
    final u = Uri.tryParse(template.replaceFirst('{0}',offset.toString()));
    if (u == null || u.userInfo.isNotEmpty || u.scheme != 'https' || u.port != 443 || u.hasFragment ||
        !(RegExp(r'^steambroadcast[a-z0-9-]*\.akamaized\.net$').hasMatch(u.host) ||
          const ['steamcommunity.com','steamcontent.com','steamserver.net','steamstatic.com']
            .any((d) => u.host == d || u.host.endsWith('.' + d)))) {
      throw const Failure(Problem.malformed,'Steam 聊天地址异常');
    }
    return u;
  }
  @override
  Stream<ChatEvent> listen(RoomId id) {
    final timer = Stopwatch()..start();
    String route = '';
    int cursor = 0, origin = 0, errors = 0, offset = 0;
    bool joined = false;
    final headers = {...site.headers,'Origin':'https://' + site.home,
      'Referer':'https://' + site.home + '/broadcast/watch/' + id.value,
      'Accept':'application/json, text/javascript, */*; q=0.01'};
    return _pollMessages((send,closed) async {
      if (route.isEmpty) {
        final source = await site.broadcast(id.value);
        if (closed()) return Duration.zero;
        final key = _str(source['broadcastid']);
        if (source['is_replay'] == true || !RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(key)) {
          throw const Failure(Problem.unavailable,'此场次没有实时聊天');
        }
        final info = _map(_looseJson(await site.http.read(Uri.https(site.home,'/broadcast/getchatinfo/',{
          'steamid':id.value,'broadcastid':key,'viewertoken':'0','sessionid':'',
        }),headers:headers,maxBytes:524288)));
        if (closed()) return Duration.zero;
        route = _str(info['view_url_template']);
        if (_number(info['success']) != 1 || route.length > 4096 || !route.contains('{0}')) {
          throw const Failure(Problem.unavailable,'Steam 聊天暂未开放');
        }
        cursor = 0;
      }
      final url = _window(route,cursor);
      try {
        final response = await site.http.read(url,headers:headers,maxBytes:2097152);
        if (closed()) return Duration.zero;
        final raw = _map(_looseJson(response));
        final next = _number(raw['next_request']);
        if (next <= cursor) throw const FormatException();
        if (!joined) {
          joined = true;
          send(const ChatEvent(ChatKind.connected,'已连接'));
        }
        if (cursor == 0) {
          origin = timer.elapsedMilliseconds + _number(raw['initial_delay']).clamp(0,60000) - next;
        }
        final rows = _rows(raw['messages']);
        for (final (idx,row) in rows.take(1024).indexed) {
          final text = _str(row['msg']);
          if (text.isEmpty || text.length > 8192) continue;
          send(ChatEvent(ChatKind.text,text,id:'$next/$idx',senderId:_str(row['steamid']),
            author:_str(row['persona_name'])));
        }
        cursor = next;
        errors = 0;
        return Duration(milliseconds:(origin + next + offset - timer.elapsedMilliseconds).clamp(100,60000));
      } catch (error) {
        if (error is Failure && (error.kind == Problem.login || error.kind == Problem.offline)) rethrow;
        if (++errors > 8) rethrow;
        if (errors % 4 == 0) cursor = 0;
        if (errors == 8) route = '';
        offset = min(1000,offset+10);
        return Duration(milliseconds:500*errors);
      }
    });
  }
}

class _FcFilter {
  static const palette = <String,int>{
    'red':0xe63d37,'pink':0xe13396,'orange':0xdc7611,'yellow':0xe1ac00,
    'green':0x33bd4a,'cyan':0x1b94c7,'blue':0x4472f3,'purple':0xb84ac5,
  };
  bool _staff = false;
  int _level = 0;
  final _rules = <String,({String type,String word,String person,String session})>{};

  static String _person(Object? value) {
    final id = _str(value);
    if (id.isEmpty || id.length > 256) return '';
    // The same viewer can have a different offset on each message.
    if (RegExp(r'^a[0-9].{1,10}$').hasMatch(id)) {
      final offset = int.parse(id[1]);
      final parts = [for (int j = 2;j < id.length;j++) id.codeUnitAt(j) + 3*j - offset];
      return _identity('fc2-person-' + parts.join('.'));
    }
    return _identity('fc2-guest-' + id);
  }
  static String _session(Object? raw) => _str(raw).isEmpty ? '' : _identity(_str(raw));

  void update(Json data) {
    if (data.containsKey('admin_ng')) _staff = {true,1,'1'}.contains(data['admin_ng']);
    if (data.containsKey('shared_ng_level')) _level = _number(data['shared_ng_level']).clamp(0,2);
    for (final row in _rows(data['ng_comments']).take(4096)) {
      final type = _str(row['type']);
      if (!const {'user','channel_user','admin_user','share_high','share_low','share_hyper',
          'keyword','channel_keyword','admin_keyword'}.contains(type)) continue;
      final entry = (type:type,word:_str(row['ng_keyword']).toLowerCase(),
          person:_person(row['ng_encrypted_user_id']),session:_session(row['ng_orz_token']));
      final id = _str(row['ng_comment_id']);
      final key = id.isEmpty || id == '0' ? _identity(entry.toString()) : id;
      if (row['mode'] == null || row['mode'] == 'add') {
        if (_rules.length >= 4096 && !_rules.containsKey(key)) {
          throw const Failure(Problem.unavailable,'频道过滤条目过多');
        }
        _rules[key] = entry;
      } else {
        _rules.remove(key);
      }
    }
  }

  String _plain(Object? raw) {
    if (raw is! String || raw.length > 8192) return '';
    return raw.replaceAll(RegExp(r'<[/!?a-zA-Z][^<>]*>'),'').replaceAllMapped(
      RegExp(r'&(?:amp|lt|gt|quot|apos|nbsp|#\d{1,7}|#x[a-fA-F0-9]{1,6});'),(m) {
        final symbol = m[0]!;
        final letter = const {'&amp;':'&','&gt;':'>','&lt;':'<','&quot;':'"','&apos;':"'",'&nbsp;':' '}[symbol];
        if (letter != null) return letter;
        final hex = symbol.startsWith('&#x');
        final c = int.tryParse(symbol.substring(hex ? 3 : 2,symbol.length-1),radix:hex ? 16 : 10);
        if (c == null || c <= 0 || c > 0x10ffff || c >= 0xd800 && c <= 0xdfff) return symbol;
        return String.fromCharCode(c);
      }).trim();
  }

  ChatEvent? parse(Json row) {
    if ({true,'1',1}.contains(row['history'])) return null;
    final body = _plain(row['comment']);
    if (body.isEmpty) return null;
    final anonymous = {true,1,'1'}.contains(row['anonymous']);
    final owner = _number(row['owner']) == 1;
    final name = anonymous ? '' : _plain(row['user_name']);
    final person = _person(row['encrypted_user_id']);
    final session = _session(row['orz_token']);
    String compare(String input) => input.toLowerCase().replaceAll('&','&amp;').replaceAll('<','&lt;');
    final text = compare(body), who = compare(name);
    for (final rule in _rules.values) {
      if (owner && rule.type != 'keyword' || !_staff && rule.type.startsWith('admin_') ||
          rule.type == 'share_high' && _level < 2 || rule.type == 'share_low' && _level < 1) continue;
      if (rule.word.isNotEmpty && (text.contains(rule.word) || who.contains(rule.word))) return null;
      if (!owner && (rule.person.isNotEmpty && rule.person == person ||
          rule.session.isNotEmpty && rule.session == session)) return null;
    }
    return ChatEvent(ChatKind.text,body,author:name.isEmpty ? '[anonymous]' : name,
      senderId:anonymous ? '' : person,color:palette[_str(row['color']).toLowerCase()] ?? 0xffffff);
  }
}

class FcComments implements LiveChat {
  FcComments(this.site);
  final Fc2Live site;
  @override
  Stream<ChatEvent> listen(RoomId id) {
    final filter = _FcFilter();
    bool joined = false;
    int missed = 0, sequence = 0;
    return _textEvents(
      connect:() async {
        final (profile,info) = await site._inspect(site.stub(id.value));
        if (profile.status != Broadcast.live) throw const Failure(Problem.offline,'频道未开播');
        final (url,headers) = await site.grant(profile,info);
        return site.sockets.dial(url,headers:headers);
      },
      start:(_) {},
      interval:const Duration(seconds:30),silent:const Duration(seconds:70),
      tick:(wire) {
        if (!joined || missed >= 2) throw const Failure(Problem.transport,'FC2 聊天服务器没有应答');
        missed++;
        wire.sendText(jsonEncode({'name':'heartbeat','arguments':<String,Object?>{},'id':++sequence}));
      },
      decode:(wire,packet) sync* {
        final row = _map(_looseJson(packet)), content = _map(row['arguments']);
        switch (row['name']) {
          case 'connect_complete':
            if (!joined) yield const ChatEvent(ChatKind.connected,'已连接');
            joined = true;
          case '_response_':
            if (_number(content['status']) == 0) missed = 0;
          case 'ng_comment':
            filter.update(content);
          case 'comment':
            if (joined) {
              for (final item in _rows(content['comments']).take(1024)) {
                final e = filter.parse(item);
                if (e != null) yield e;
              }
            }
          case 'control_disconnection' || 'move_server':
            throw const Failure(Problem.transport,'FC2 频道连接已更换');
        }
      },
    );
  }
}
