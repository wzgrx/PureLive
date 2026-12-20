part of 'astra_providers.dart';

class _MessageList {
  _MessageList(this.uri);
  final Uri uri;
  final seen = <String>{};
  final errors = <String,int>{};
  final pending=<String,Uri>{};
  bool ready = false;
  int skip = 0,failures = 0;
  int _retained=256;
  void window(int size) {
    // Keep the entire current window if it exceeds the normal history.
    // Otherwise an unchanged long playlist replays its own oldest rows.
    _retained=max(256,size);
    while (seen.length>_retained) { seen.remove(seen.first); }
  }
  void backOff() {
    skip=min(12,1<<min(failures,4));
    failures++;
  }
  void done(String key) {
    seen.add(key);
    if (seen.length>_retained) seen.remove(seen.first);
    errors.remove(key);
  }
}

class BaiduMessages extends _ProgrammeChat {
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

  Future<Map<String,Uri>?> _playlist(PublicStreams client,Uri url,
      Map<String,String> headers,bool Function() closed) async {
    final Uint8List bytes;
    try {
      bytes=await _download(client,url,headers,closed);
    } on Failure catch (error) {
      // A new room can exist before its first message file is published.
      if (error.httpStatus==404) return null;
      rethrow;
    }
    if (closed()) return null;
    final lines=const LineSplitter().convert(utf8.decode(bytes)).map((s)=>s.trim()).where((s)=>s.isNotEmpty);
    if (lines.firstOrNull!='#EXTM3U') throw const FormatException();
    final entries=<String,Uri>{};
    for (final line in lines) {
      if (line.startsWith('#') || line.length>8192) continue;
      final uri=Uri.tryParse(line);
      if (uri==null || uri.hasFragment || uri.userInfo.isNotEmpty) continue;
      final segment=url.resolveUri(uri);
      if (segment.scheme!='https' || segment.host!=url.host || segment.port!=443) continue;
      entries[segment.path]=segment;
      if (entries.length>512) entries.remove(entries.keys.first);
    }
    return entries;
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    if (id.source!=site.id || !site.valid(id.value)) throw const Failure(Problem.malformed,'房间标识无效');
    if (expected?.replay==true) throw const Failure(Problem.offline,'没有实时弹幕');
    final client = site.http;
    if (client is! PublicStreams) throw const Failure(Problem.unsupported,'缺少分段消息支持');
    final lists = <_MessageList>[];
    final headers = {...site.headers,'Origin':'https://live.baidu.com',
      'Referer':'https://live.baidu.com/m/room/' + id.value};
    int interval = 5;
    return _pollMessages((send,closed) async {
      if (lists.isEmpty) {
        final (room,cmd,_)=await site._inspect(site.stub(id.value));
        if (closed()) return Duration.zero;
        _matchShow(expected,room.liveOccurrence,owner:room.userId);
        if (room.listingNotice!=null) throw const Failure(Problem.unsupported,'该场次未开放访客播放');
        if (room.status != Broadcast.live) throw const Failure(Problem.offline,'没有实时弹幕');
        final video = _map(cmd['video']);
        final chat = _list(cmd['chat_msg_hls_url']) ?? _list(video['msg_hls_url']);
        if (chat == null) throw const Failure(Problem.unavailable,'该房间没有聊天列表');
        final delay=_integer(cmd['msg_hls_pull_internal_in_second']??video['msg_hls_pull_internal_in_second']);
        if (delay!=null && delay>0) interval=min(10,delay);
        final urls = <Uri?>{chat,_list(cmd['reliable_msg_hls_url']),_list(cmd['host_msg_hls_url'])};
        lists.addAll(urls.whereType<Uri>().map(_MessageList.new));
      }
      // Finish the snapshot before polling again. A long list can rotate
      // between polls, so retain unread paths, not only the first twelve.
      final draining=lists.any((list)=>list.pending.isNotEmpty);
      for (final list in lists) {
        if (closed()) break;
        if (!draining) {
          if (list.skip>0) { list.skip--;continue; }
          final primary=list==lists.first;
          final Map<String,Uri>? entries;
          try {
            entries=await _playlist(client,list.uri,headers,closed);
          } catch (_) {
            if (primary) rethrow;
            list.backOff();
            continue;
          }
          if (closed()) break;
          if (entries==null && !primary) {
            list.ready=true;
            list.backOff();
            continue;
          }
          list.failures=0;
          if (entries!=null) list.window(entries.length);
          if (!list.ready) {
            entries?.keys.forEach(list.done);
            list.ready=true;
            if (primary) {
              send(const ChatEvent(ChatKind.connected,'已连接'));
              break;
            }
            continue;
          }
          if (entries==null) continue;
          final snapshot=entries;
          list.errors.removeWhere((k,_)=>!snapshot.containsKey(k));
          for (final part in entries.entries) {
            if (!list.seen.contains(part.key)) list.pending[part.key]=part.value;
          }
        }
        for (final part in list.pending.entries.take(12).toList()) {
          if (closed()) break;
          list.pending.remove(part.key);
          Json data;
          Uint8List raw;
          try {
            raw=await _download(client,part.value,headers,closed);
          } catch (error) {
            final code=error is Failure?error.httpStatus:null;
            if (error is FormatException || code!=null && code<500 ||
                list.errors.update(part.key,(n)=>n+1,ifAbsent:()=>1)>=3) list.done(part.key);
            continue;
          }
          if (closed()) break;
          list.done(part.key);
          try {
            for (int i = 0; i < 2 && raw.length >= 2 && raw[0] == 31 && raw[1] == 139; i++) {
              final result = inflate(raw);
              raw = result is Uint8List ? result : Uint8List.fromList(result);
            }
            data = _map(jsonDecode(utf8.decode(raw)));
          } catch (_) {
            // A malformed payload already arrived. Downloading that same
            // segment again would only delay the next readable one.
            continue;
          }
          bool ended=false;
          void markEnded() { ended=true; }
          for (final batch in _rows(data['list'])) {
            for (final envelope in _rows(batch['messages'])) {
              final event=_parse(envelope,id.value,markEnded);
              if (event != null) send(event);
            }
          }
          if (ended) throw const Failure(Problem.offline,'本场直播已结束');
        }
      }
      if (lists.any((list)=>list.pending.isNotEmpty)) return const Duration(milliseconds:100);
      return Duration(seconds:interval);
    });
  }

  static int? _integer(Object? raw)=>switch(raw) {
    int n=>n,
    double n when n.isFinite && n.abs()<9.2e18 && n==n.truncateToDouble()=>n.toInt(),
    String s=>int.tryParse(s.trim(),radix:10),
    _=>null,
  };
  static String _field(Object? value)=>value is String ? value.trim() : '';
  static String _id(Object? value)=>value is num ? (_integer(value)?.toString()??'') : _field(value);

  ChatEvent? _parse(Json raw,String room,void Function() ended) {
    if (_integer(raw['type'])!=0) return null;
    final row = _map(_looseJson(_map(_looseJson(raw['content']))['text']));
    final data = _map(row['data']);
    for (final declared in [row['room_id'],data['room_id']]) {
      if (declared!=null && declared!='' && _id(declared)!=room) return null;
    }
    final key=_id(raw['msgid']);
    final seconds=_integer(raw['create_time']);
    final sent=seconds!=null && seconds>0 && seconds<=8640000000000
        ?DateTime.fromMillisecondsSinceEpoch(seconds*1000):null;
    switch (_integer(row['type'])) {
      case 0:
        final body = _map(row['message_body']);
        final words=_field(_map(body['txt'])['word']);
        final quote=_field(_map(_map(row['at_message_body'])['txt'])['word']);
        final reply=quote.isNotEmpty && _field(row['at_name']).isNotEmpty && _integer(row['at_message_type'])==0;
        final content=_field(row['content']);
        final text = reply && words.isNotEmpty ? words : switch (_id(row['message_type'])) {
          '0'=>content.isNotEmpty?content:words,
          '1' || '2' || '4' || '5' => '',
          '3' => _field(_map(body['link'])['title']),
          _ => content,
        };
        if (text.isEmpty || text.length > 8192) return null;
        return ChatEvent(ChatKind.text,text,id:key,author:_field(row['name']),senderId:_id(row['uid']),sentAt:sent);
      case 101:
        final n=_integer(data['onlineusercnt']);
        if (n != null && n >= 0) return ChatEvent(ChatKind.audience,'在线观众',amount:n);
      case 102:
        ended();
        return null;
      case 107:
        if (_integer(data['service_type'])!=10024) return null;
        final sender = _map(data['service_info']);
        final source=_id(sender['room_id']);
        if (source.isNotEmpty && source!=room) return null;
        final gift = _map(_looseJson(sender['content']));
        final title=_field(gift['gift_name']);
        if (title.isEmpty) return null;
        final count=(_integer(gift['gift_count'])??1).clamp(1,1000000).toInt();
        final icon=_field(gift['gift_url']);
        return ChatEvent(ChatKind.gift,'送出 $title ×$count',id:key,author:_field(sender['user_name']),
          senderId:_id(sender['user_id']),sentAt:sent,gift:GiftDetail(name:title,count:count,
            productId:_id(gift['gift_id']),unitPrice:_integer(gift['is_free'])==1?0:null,
            icon:icon.startsWith('https://')?_chatImage(icon,const ['baidu.com','bdimg.com','bcebos.com']):null));
    }
    return null;
  }
}
