part of 'astra_providers.dart';

/// The player owns the viewing seat. The chat reader never opens a second
/// seat and does not keep playback or a recording alive on its own.
final class _NicoSeat {
  _NicoSeat(this.program,this.owner);
  final String program,owner;
  final address = Completer<Uri?>();
  final listeners = <void Function()>{};
  bool ended = false;
  static bool accepts(Uri? uri) => uri != null && uri.scheme == 'https' &&
      _atHost(uri.host,'nicovideo.jp') && !uri.hasPort && !uri.hasFragment &&
      uri.userInfo.isEmpty && uri.toString().length <= 8192;
  void expose(String text) {
    final url = Uri.tryParse(text);
    if (accepts(url) && !address.isCompleted) address.complete(url);
  }
  void retire() {
    ended = true;
    if (!address.isCompleted) address.complete(null);
    for (final f in listeners.toList()) { f(); }
    listeners.clear();
  }
}

/// A prefix and the message it sizes may both straddle network reads.
class _Delimited {
  final store = BytesBuilder(copy:false);
  int size = 0, shift = 0;
  bool reading = false;
  Iterable<_Packet> add(List<int> bytes) sync* {
    var at = 0;
    while (at < bytes.length) {
      if (!reading) {
        final b = bytes[at++];
        if (shift > 21) throw const FormatException('无效消息长度');
        size |= (b & 127) << shift;
        shift += 7;
        if (size > 1048576) throw const FormatException('弹幕消息过长');
        if (b >= 128) continue;
        shift = 0;
        if (size == 0) continue;
        reading = true;
      }
      final end = min(bytes.length,at + size-store.length);
      if (end == at) return;
      store.add(bytes is Uint8List ? Uint8List.sublistView(bytes,at,end) : bytes.sublist(at,end));
      at = end;
      if (store.length == size) {
        final data = store.takeBytes();
        size = 0;
        reading = false;
        try { yield _Packet(data); } on FormatException { continue; }
      }
    }
  }
}

class NicoMessages extends _ProgrammeChat {
  NicoMessages(this.site);
  final Niconico site;
  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    // A recording and a player can overlap in one channel across a restart.
    // A comment window must belong to the programme actually on screen.
    final active=site._seats[id]?.where((seat)=>!seat.ended &&
        (expected==null || expected.occurrence.isEmpty || seat.program==expected.occurrence) &&
        (expected==null || expected.anchor.isEmpty || seat.owner==expected.anchor)).lastOrNull;
    final web = site.http;
    if (active == null || web is! PublicStreams) {
      throw const Failure(Problem.transport,'尚未取得节目评论席位');
    }
    final task = _NicoReader(active,web,site.headers);
    return task.stream;
  }
}

class _NicoReader {
  _NicoReader(this.seat,this.web,this.headers);
  final _NicoSeat seat;
  final PublicStreams web;
  final Map<String,String> headers;
  late final _out = StreamController<ChatEvent>(onListen:start,onCancel:stop);
  Stream<ChatEvent> get stream => _out.stream;
  final _inputs = <StreamSubscription<List<int>>>{};
  final _seen = <Uri>{};
  bool finished = false,joined = false;
  Timer? _delay;
  void disconnected() => stop(const Failure(Problem.transport,'节目连接已断开'));
  void stop([Object? e]) {
    if (finished) return;
    finished = true;
    _delay?.cancel();
    seat.listeners.remove(disconnected);
    for (final item in _inputs.toList()) { unawaited(item.cancel()); }
    _inputs.clear();
    _seen.clear();
    if (e != null) _out.addError(e is Failure ? e : const Failure(Problem.transport,'节目评论连接中断'));
    unawaited(_out.close());
  }
  Future<void> start() async {
    if (seat.ended) { disconnected(); return; }
    seat.listeners.add(disconnected);
    final uri = await seat.address.future.timeout(const Duration(seconds:10),onTimeout:() => null);
    if (finished) return;
    if (uri == null) { stop(const Failure(Problem.unavailable,'该节目未提供评论服务器')); return; }
    _watch(uri,'now');
  }
  void _read(Uri uri, Duration timeout,void Function(_Packet) receive,void Function(Object?) end) {
    if (finished) return;
    final parser = _Delimited();
    StreamSubscription<List<int>>? sub;
    bool complete = false;
    void finish([Object? error]) {
      if (complete) return;
      complete = true;
      final reader = sub;
      if (reader != null) {
        _inputs.remove(reader);
        if (error != null) unawaited(reader.cancel());
      }
      if (!finished) end(error);
    }
    try {
      final source = web.chunks(uri,headers:{...headers,'Origin':'https://live.nicovideo.jp'},silence:timeout);
      sub = source.listen((bytes) {
        if (finished || complete) return;
        try {
          for (final entry in parser.add(bytes)) {
            if (finished || complete) break;
            try { receive(entry); } on FormatException { continue; }
          }
        } catch (e) { finish(e); }
      },onError:(Object e) => finish(e),onDone:finish,cancelOnError:true);
      if (!complete) _inputs.add(sub);
    } catch (e) { finish(e); }
  }
  void _watch(Uri address,String cursor) {
    String next = '';
    _read(address.replace(queryParameters:{...address.queryParameters,'at':cursor}),
      Duration(seconds:cursor == 'now' ? 15 : 60),(row) {
        if (!joined) {
          _out.add(const ChatEvent(ChatKind.connected,'已连接'));
          joined = true;
        }
        if (row.bytes(1) != null) {
          final part = row.field(1);
          final url = Uri.tryParse(part.text(3));
          if (url == null || !_NicoSeat.accepts(url) || _inputs.length >= 9 || !_seen.add(url)) return;
          if (_seen.length > 64) _seen.remove(_seen.first);
          final end = part.field(2).integer(1);
          final left = end == null ? 40 : (end-DateTime.now().millisecondsSinceEpoch~/1000).clamp(0,60);
          _read(url,Duration(seconds:left+20),_receive,(_) {});
        }
        final pos = row.field(4).integer(1);
        if (pos != null && pos > 0) next = pos.toString();
      },(error) {
        if (error != null || next.isEmpty || next == cursor) {
          stop(error ?? const Failure(Problem.transport,'节目评论窗口过期'));
        } else {
          _delay = Timer(const Duration(milliseconds:100),() => _watch(address,next));
        }
      });
  }

  int _color(_Packet modifier) {
    if (modifier.bytes(4) != null) {
      final rgb = modifier.field(4);
      int part(int i) => (rgb.integer(i) ?? 0).toSigned(32).clamp(0,255);
      return (part(1)<<16) | (part(2)<<8) | part(3);
    }
    const colors = [0xffffff,0xff0000,0xff8080,0xffc000,0xffff00,0x00ff00,0x00ffff,
      0x0000ff,0xc000ff,0x000000,0xcccc99,0xcc0033,0xff33cc,0xff6600,0x999900,
      0x00cc66,0x00cccc,0x3399ff,0x6633cc,0x666666];
    final n = modifier.integer(3) ?? 0;
    return n >= 0 && n < colors.length ? colors[n] : 0xffffff;
  }

  void _receive(_Packet packet) {
    final id = packet.field(1).text(1);
    if (packet.bytes(4) != null) {
      final state = packet.field(4);
      final people = state.field(1).integer(1);
      if (people != null && people >= 0) _out.add(ChatEvent(ChatKind.audience,'观众',amount:people));
      final announcement = state.field(4).field(1).field(1);
      final note = announcement.text(1).trim();
      if (note.isNotEmpty) _out.add(ChatEvent(ChatKind.system,note,id:id,author:announcement.text(2),
        color:_color(announcement.field(3))));
      if (state.field(9).integer(1) == 1) stop(const Failure(Problem.offline,'节目已结束'));
      return;
    }
    final body = packet.field(2);
    if (body.bytes(8) != null) {
      final gift = body.field(8);
      final points = gift.integer(4) ?? 0;
      final name = _firstLabel([gift.text(6),gift.text(1)]);
      if (points < 0 || name.isEmpty) return;
      final caption = gift.text(5).trim();
      _out.add(ChatEvent(ChatKind.gift,'送出 $name' + (caption.isEmpty ? '' : ' · ' + caption),
        id:id,author:gift.text(3),senderId:gift.id(2),gift:GiftDetail(name:name,count:1,unitPrice:points,currency:'点')));
      return;
    }
    final line = body.field(body.bytes(20) != null ? 20 : 1);
    final text = line.text(1).trim();
    if (text.isEmpty || text.length > 8192) return;
    _out.add(ChatEvent(ChatKind.text,text,author:line.text(2),
      senderId:_firstLabel([line.text(6),line.id(5)]),id:id,color:_color(line.field(7))));
  }
}
