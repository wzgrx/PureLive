part of 'astra_providers.dart';

class _MessageList {
  _MessageList(this.uri);
  final Uri uri;
  final seen = <String>{};
  final errors = <String,int>{};
  bool ready = false;
  int skip = 0,failures = 0;
  void done(String key) {
    seen.add(key);
    if (seen.length > 256) seen.remove(seen.first);
    errors.remove(key);
  }
}

class BaiduMessages implements LiveChat {
  BaiduMessages(this.site,this.inflate);
  final BaiduLive site;
  final List<int> Function(Uint8List) inflate;
  Uri? _list(Object? raw) {
    final uri = _webUrl(raw);
    if (uri == null || uri.host != 'liveshowstatic.baidu.com' || uri.hasFragment || uri.hasPort ||
        !uri.path.endsWith('.m3u8')) return null;
    return uri.replace(scheme:'https');
  }

  Future<Uint8List> _download(PublicStreams client,Uri url,Map<String,String> headers,bool Function() done) async {
    final result = BytesBuilder(copy:false);
    await for (final bytes in client.chunks(url,headers:headers,silence:const Duration(seconds:10))) {
      if (done()) return Uint8List(0);
      if (result.length + bytes.length > 2097152) throw const FormatException();
      result.add(bytes);
    }
    return result.takeBytes();
  }

  @override
  Stream<ChatEvent> listen(RoomId id) {
    final client = site.http;
    if (client is! PublicStreams) throw const Failure(Problem.unsupported,'缺少分段消息支持');
    final lists = <_MessageList>[];
    final headers = {...site.headers,'Origin':'https://live.baidu.com',
      'Referer':'https://live.baidu.com/m/room/' + id.value};
    int interval = 5;
    return _pollMessages((send,closed) async {
      if (lists.isEmpty) {
        final (room,cmd) = await site._inspect(site.stub(id.value));
        if (room.status != Broadcast.live) throw const Failure(Problem.offline,'没有实时弹幕');
        final video = _map(cmd['video']);
        final chat = _list(cmd['chat_msg_hls_url']) ?? _list(video['msg_hls_url']);
        if (chat == null) throw const Failure(Problem.unavailable,'该房间没有聊天列表');
        final delay = _number(cmd['msg_hls_pull_internal_in_second'] ?? video['msg_hls_pull_internal_in_second']);
        if (delay > 0) interval = delay.clamp(1,10);
        final urls = <Uri?>{chat,_list(cmd['reliable_msg_hls_url']),_list(cmd['host_msg_hls_url'])};
        lists.addAll(urls.whereType<Uri>().map(_MessageList.new));
      }
      for (final list in lists) {
        if (closed()) break;
        if (list.skip > 0) { list.skip--; continue; }
        late List<String> lines;
        try {
          final bytes = await _download(client,list.uri,headers,closed);
          if (closed()) break;
          lines = const LineSplitter().convert(utf8.decode(bytes)).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
          if (lines.firstOrNull != '#EXTM3U') throw const FormatException();
        } catch (_) {
          if (list == lists.first) rethrow;
          list.skip = min(12,1 << list.failures.clamp(0,4));
          list.failures++;
          continue;
        }
        list.failures = 0;
        final entries = <String,Uri>{};
        for (final line in lines.where((l) => !l.startsWith('#')).take(128)) {
          final uri = Uri.tryParse(line);
          if (uri == null || uri.hasFragment || uri.userInfo.isNotEmpty) continue;
          final segment = list.uri.resolveUri(uri);
          if (segment.scheme == 'https' && segment.host == list.uri.host && segment.port == 443) {
            entries[segment.path] = segment;
          }
        }
        if (!list.ready) {
          entries.keys.forEach(list.done);
          list.ready = true;
          if (list == lists.first) send(const ChatEvent(ChatKind.connected,'已连接'));
          continue;
        }
        for (final part in entries.entries.where((v) => !list.seen.contains(v.key)).take(12)) {
          if (closed()) break;
          Json data;
          try {
            var raw = await _download(client,part.value,headers,closed);
            if (closed()) break;
            for (int i = 0; i < 2 && raw.length >= 2 && raw[0] == 31 && raw[1] == 139; i++) {
              final result = inflate(raw);
              raw = result is Uint8List ? result : Uint8List.fromList(result);
            }
            data = _map(jsonDecode(utf8.decode(raw)));
          } catch (_) {
            if (list.errors.update(part.key,(n) => n+1,ifAbsent:() => 1) >= 3) list.done(part.key);
            continue;
          }
          list.done(part.key);
          for (final batch in _rows(data['list'])) {
            for (final envelope in _rows(batch['messages'])) {
              final event = _parse(envelope,id.value);
              if (event != null) send(event);
            }
          }
        }
        list.errors.removeWhere((k,_) => !entries.containsKey(k));
      }
      return Duration(seconds:interval);
    });
  }

  ChatEvent? _parse(Json raw,String room) {
    if (_str(raw['type']) != '0') return null;
    final row = _map(_looseJson(_map(_looseJson(raw['content']))['text']));
    final data = _map(row['data']);
    final bound = _str(row['room_id'] ?? data['room_id']);
    if (bound.isNotEmpty && bound != room) return null;
    final key = _str(raw['msgid']);
    switch (_str(row['type'])) {
      case '0':
        final body = _map(row['message_body']);
        final words = _str(_map(body['txt'])['word']);
        final quote = _str(_map(_map(row['at_message_body'])['txt'])['word']);
        final reply = quote.isNotEmpty && _str(row['at_name']).isNotEmpty && _str(row['at_message_type']) == '0';
        final text = reply && words.isNotEmpty ? words : switch (_str(row['message_type'])) {
          '1' || '2' || '4' || '5' => '',
          '3' => _str(_map(body['link'])['title']),
          _ => _firstLabel([row['content'],words]),
        };
        if (text.isEmpty || text.length > 8192) return null;
        return ChatEvent(ChatKind.text,text,id:key,author:_str(row['name']),senderId:_str(row['uid']));
      case '101':
        final n = int.tryParse(_str(data['onlineusercnt']));
        if (n != null && n >= 0) return ChatEvent(ChatKind.audience,'在线观众',amount:n);
      case '102':
        throw const Failure(Problem.offline,'本场直播已结束');
      case '107':
        if (_str(data['service_type']) != '10024') return null;
        final sender = _map(data['service_info']);
        if (_str(sender['room_id']).isNotEmpty && _str(sender['room_id']) != room) return null;
        final gift = _map(_looseJson(sender['content']));
        final title = _str(gift['gift_name']);
        if (title.isEmpty) return null;
        final count = _number(gift['gift_count']).clamp(1,1000000);
        return ChatEvent(ChatKind.gift,'送出 $title ×$count',id:key,author:_str(sender['user_name']),
          senderId:_str(sender['user_id']),gift:GiftDetail(count:count,
            icon:_chatImage(gift['gift_url'],const ['baidu.com','bdimg.com','bcebos.com'])));
    }
    return null;
  }
}
