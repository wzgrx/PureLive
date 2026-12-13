part of 'astra_providers.dart';

/// Closing the subscription tears down waiting sockets as well as active ones.
/// Chat reconnect policy lives in Conversation, separate from the media lease.
Stream<ChatEvent> _textEvents({
  required Future<Duplex> Function() connect,
  required void Function(TextDuplex) start,
  bool connectedOnOpen = false,
  Iterable<ChatEvent> Function(TextDuplex,String)? decode,
  Iterable<ChatEvent> Function(TextDuplex,List<int>)? binary,
  Duration? after,
  void Function(TextDuplex)? join,
  void Function()? ended,
  Duration silent = const Duration(minutes:7),
  Duration? interval,
  void Function(TextDuplex)? tick,
}) {
  late final StreamController<ChatEvent> output;
  StreamSubscription<List<int>>? subscription;
  Duplex? socket;
  Timer? timer, delayed;
  bool done = false;
  Future<void> finish([Object? error]) async {
    if (done) return;
    done = true;
    ended?.call();
    timer?.cancel();
    delayed?.cancel();
    if (error != null && !output.isClosed) {
      output.addError(error is Failure ? error : const Failure(Problem.transport,'弹幕连接已中断'));
    }
    unawaited(output.close());
    try { await subscription?.cancel(); } catch (_) {}
    try { await socket?.close(); } catch (_) {}
  }
  Future<void> begin() async {
    try {
      final wire = await connect();
      if (done) { await wire.close(); return; }
      socket = wire;
      if (wire is! TextDuplex) throw const Failure(Problem.unsupported,'当前连接不支持文字消息');
      subscription = wire.frames.timeout(silent).listen((data) {
        if (done) return;
        try {
          if (data.length > 2097152) throw const FormatException('消息过大');
          final events = binary != null ? binary(wire,data) : decode!(wire,utf8.decode(data,allowMalformed:true));
          for (final event in events) {
            if (done) break;
            output.add(event);
          }
        } catch (e) { unawaited(finish(e)); }
      },onDone:() => unawaited(finish(const Failure(Problem.transport,'弹幕连接已结束'))),onError:(Object e) => unawaited(finish(e)),cancelOnError:true);
      start(wire);
      if (join != null && after != null) {
        delayed = Timer(after, () {
          try { if (!done) join(wire); } catch (e) { unawaited(finish(e)); }
        });
      }
      if (connectedOnOpen) output.add(const ChatEvent(ChatKind.connected,'已连接'));
      if (interval != null && tick != null) {
        timer = Timer.periodic(interval, (_) {
          try { if (!done) tick(wire); } catch (e) { unawaited(finish(e)); }
        });
      }
    } catch (e) { await finish(e); }
  }
  output = StreamController<ChatEvent>(
    onListen:() => unawaited(begin()),onCancel:() => finish(),
    onPause:() => subscription?.pause(),onResume:() => subscription?.resume(),
  );
  return output.stream;
}

/// Read-only IRC. No user-entered text ever goes to a remote channel.
class TwitchChat implements LiveChat {
  TwitchChat(this.sockets);
  final Sockets sockets;

  String _unescape(String value) => value.replaceAllMapped(RegExp(r'\\(.)'), (m) =>
      switch (m[1]) { 's' => ' ', ':' => ';', 'r' || 'n' => ' ', _ => m[1]! });

  @override
  Stream<ChatEvent> listen(RoomId id) {
    final login = id.value.toLowerCase();
    if (id.source != 'twitch' || !RegExp(r'^[a-z0-9_]{1,25}$').hasMatch(login)) {
      throw const Failure(Problem.malformed,'频道标识无效');
    }
    final channel = '#' + login;
    final nick = 'justinfan' + (10000 + Random.secure().nextInt(899999)).toString();
    bool joined = false;
    return _textEvents(
      connect:() => sockets.dial(Uri.parse('wss://irc-ws.chat.twitch.tv/'),
          headers:{'Origin':'https://www.twitch.tv'}),
      start:(wire) {
        wire.sendText('CAP REQ :twitch.tv/tags twitch.tv/commands');
        wire.sendText('NICK $nick');
        wire.sendText('JOIN $channel');
      },
      decode:(wire,text) sync* {
        for (var line in const LineSplitter().convert(text)) {
          if (line.startsWith('PING ')) {
            wire.sendText('PONG ' + line.substring(5));
            continue;
          }
          final tags = <String,String>{};
          if (line.startsWith('@')) {
            final cut = line.indexOf(' ');
            if (cut < 1) continue;
            for (final part in line.substring(1,cut).split(';')) {
              final eq = part.indexOf('=');
              if (eq > 0) tags[part.substring(0,eq)] = _unescape(part.substring(eq + 1));
            }
            line = line.substring(cut + 1);
          }
          final match = RegExp(r'^:([^ ]+) ([A-Z]+)(?: ([^ ]+))?(?: :(.*))?$').firstMatch(line);
          if (match == null) continue;
          final event = match[2], where = match[3], content = match[4] ?? '';
          if (event == 'RECONNECT') throw const Failure(Problem.transport,'Twitch 请求重新连接');
          if (where?.toLowerCase() != channel) continue;
          if (!joined && ['JOIN','USERSTATE','ROOMSTATE','PRIVMSG'].contains(event)) {
            joined = true;
            yield const ChatEvent(ChatKind.connected,'已连接');
          }
          final author = _firstLabel([tags['display-name'],match[1]!.split('!').first]);
          if (event == 'CLEARMSG' && (tags['target-msg-id'] ?? '').isNotEmpty) {
            yield ChatEvent(ChatKind.deletion,'',id:tags['target-msg-id']!);
          } else if (event == 'CLEARCHAT') {
            final user = tags['target-user-id'] ?? '';
            if (user.isNotEmpty || content.isEmpty) {
              yield ChatEvent(ChatKind.deletion,'',senderId:user,clearRoom:user.isEmpty);
            }
          } else if (event == 'PRIVMSG' && content.isNotEmpty) {
            final bits = _number(tags['bits']);
            final color = int.tryParse((tags['color'] ?? '').replaceFirst('#',''),radix:16);
            final body = content.startsWith('\u0001ACTION ') && content.endsWith('\u0001') && content.length >= 9
                ? content.substring(8,content.length-1) : content;
            yield ChatEvent(bits > 0 ? ChatKind.gift : ChatKind.text,body,author:author,
              gift:bits > 0 ? GiftDetail(count:bits,unitPrice:1,currency:'Bits') : null,
              emotes:_ircPictures(body,tags['emotes']),
              senderId:tags['user-id'] ?? '', amount:bits, id:tags['id'] ?? '', color:color ?? 0xffffff);
          } else if (event == 'USERNOTICE' && (tags['system-msg'] ?? '').isNotEmpty) {
            final subscription=const {'sub','resub','subgift','anonsubgift','submysterygift',
              'giftpaidupgrade','anongiftpaidupgrade','primepaidupgrade'}.contains(tags['msg-id']);
            yield ChatEvent(ChatKind.system,tags['system-msg']!,id:tags['id'] ?? '',
              author:subscription ? author : '',senderId:tags['user-id']??'',membership:subscription);
          }
        }
      },
    );
  }
}
