part of 'astra_providers.dart';

/// Session IDs change every time the broadcaster comes back online.
/// Never save them in favorites or treat them as the streamer's public ID.
final class _Broadcasts {
  final _items = <RoomId,(String,DateTime)>{};

  void update(RoomId room, String key) {
    if (!RegExp(r'^[\w-]{1,128}$').hasMatch(key) || const {'0','null','undefined'}.contains(key)) return;
    _items.remove(room);
    if (_items.length >= 512) _items.remove(_items.keys.first);
    _items[room] = (key,DateTime.now());
  }

  String? recent(RoomId room) {
    final row = _items[room];
    if (row==null) return null;
    final elapsed=DateTime.now().difference(row.$2);
    if (elapsed.isNegative || elapsed>=const Duration(minutes:2)) return null;
    return row.$1;
  }
  static String occurrence(Object? raw) {
    final key=raw is String || raw is int?_str(raw):'';
    return Room.validOccurrence(key) && !const {'null','undefined'}.contains(key)?key:'';
  }

  // An abandoned decoder's socket may finish after another screen opens
  // the same host. It can only invalidate the programme it actually used.
  void forget(RoomId room,String key) {
    if (key.isNotEmpty && _items[room]?.$1==key) _items.remove(room);
  }

  void clear(RoomId room) => _items.remove(room);
}

final class KuaishouChat extends _ProgrammeChat {
  KuaishouChat(this.site);
  final Kuaishou site;
  static const _hosts = ['livev.m.chenzhongtech.com','m.gifshow.com'];

  Future<Json> _pull(String key, String cursor) async {
    for (final host in _hosts) {
      try {
        final url = Uri.https(host,'/wap/live/feed',{'liveStreamId':key,if (cursor.isNotEmpty) 'cursor':cursor});
        Object? raw = await site.http.read(url,headers:{
          'Referer':'https://livev.m.chenzhongtech.com/',
          'Accept':'application/json, text/plain, */*',
          'User-Agent':'Mozilla/5.0 (Linux; Android 16; Mobile) AppleWebKit/537.36 Chrome/139.0 Mobile Safari/537.36',
        },maxBytes:2097152);
        for (int pass=0; pass<4 && raw is String; pass++) {
          raw = jsonDecode(raw);
        }
        final root = _map(raw);
        final feed = root['data'] is Json ? _map(root['data']) : root;
        if (feed.isEmpty || !feed.containsKey('result')) throw const FormatException('快手响应缺项');
        if (_str(feed['result']) != '1') throw const Failure(Problem.unavailable,'快手暂未开放此场次的弹幕');
        return feed;
      } on Failure catch (e) {
        if (e.kind != Problem.transport || host == _hosts.last) rethrow;
      } on FormatException {
        if (host == _hosts.last) rethrow;
      } catch (_) {
        if (host == _hosts.last) rethrow;
      }
    }
    throw const Failure(Problem.transport,'快手消息服务暂不可用');
  }

  ChatEvent? _message(Json item) {
    final type = _str(item['type']).toLowerCase();
    if (type != 'comment' && type != 'gift') return null;
    final text = _str(item['content']).trim(), author = _map(item['author']);
    if (text.isEmpty || text.length > 4096) return null;
    final time = _str(item['time']);
    final stamp=int.tryParse(time);
    if (stamp!=null && (stamp< -8640000000000000 || stamp>8640000000000000)) return null;
    final uid = _str(author['userId']);
    final supplied = _str(item['id']).trim();
    final key = supplied.isNotEmpty ? supplied : _identity(jsonEncode([time,uid,author['userName'],text]));
    final gift = type == 'gift';
    // Some mobile feeds provide only localized text. Never derive a price
    // or a gift identity by matching free-form user content.
    return ChatEvent(gift ? ChatKind.gift : ChatKind.text,text,
      senderId:uid,id:key.isEmpty ? '' : 'ks:$type:$key', author:_firstLabel([author['userName'],'快手用户']));
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    final profile=site._profileVersion;
    late final StreamController<ChatEvent> output;
    Timer? timer;
    final seen = <String>{};
    String cursor = '', key = '';
    bool done = false, ready = false, fetching = false;
    Future<void> pull() async {
      if (done || fetching || output.isPaused) return;
      fetching = true;
      try {
        if (key.isEmpty) {
          site._requireProfile(profile);
          final current=await site.broadcast(id);
          site._requireProfile(profile);
          _matchShow(expected,current);
          key=current;
        }
        if (done) return;
        site._requireProfile(profile);
        final payload = await _pull(key,cursor);
        if (done) return;
        site._requireProfile(profile);
        final matches = _str(payload['liveStreamId']);
        if (matches.isNotEmpty && matches!=key) {
          _matchShow(expected,matches);
          throw const Failure(Problem.unavailable,'快手场次已经更新');
        }
        if (!ready) {
          output.add(const ChatEvent(ChatKind.connected,'已连接'));
          ready = true;
        }
        final watchers=Room.count(payload['currentWatchingCount']);
        if (watchers!=null) output.add(ChatEvent(ChatKind.audience,'在线观众',amount:watchers));
        final next = _str(payload['cursor']);
        if (next.isNotEmpty && next.length <= 4096) cursor = next;
        for (final row in _rows(payload['liveStreamFeeds']).take(1024)) {
          final message = _message(row);
          if (message == null || (message.id.isNotEmpty && !seen.add(message.id))) continue;
          if (seen.length > 2048) seen.remove(seen.first);
          output.add(message);
        }
        final delay = int.tryParse(_str(payload['pullCycleSeconds'])) ?? 3;
        timer = Timer(Duration(seconds:delay.clamp(1,10)),() => unawaited(pull()));
      } catch (error) {
        if (done) return;
        if(profile==site._profileVersion) site._shows.forget(id,key);
        output.addError(error is Failure ? error : const Failure(Problem.transport,'快手消息连接已断开'));
        unawaited(output.close());
      } finally {
        fetching = false;
      }
    }
    output = StreamController<ChatEvent>(
      onListen:() => unawaited(pull()),
      onCancel:() { done = true; timer?.cancel(); },
      onResume:() { if (timer?.isActive != true) unawaited(pull()); },
    );
    return output.stream;
  }
}
