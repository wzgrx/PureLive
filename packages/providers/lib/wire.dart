part of 'astra_providers.dart';

/// Read only the selected field numbers. Unknown fixed-width fields can be
/// skipped, byte ranges remain views and nested messages decode on demand.
final class _Packet {
  _Packet(List<int> data, {int limit = 4194304}) {
    if (data.length > limit) throw const FormatException('消息过大');
    final source = data is Uint8List ? data : Uint8List.fromList(data);
    int at = 0, count = 0;
    int readInt() {
      int n = 0;
      for (int offset = 0; offset < 70; offset += 7) {
        if (at >= source.length) break;
        final octet = source[at++];
        if (offset == 63 && octet > 1) break;
        n |= (octet & 127) << offset;
        if (octet < 128) return n;
      }
      throw const FormatException('消息整数截断');
    }

    while (at < source.length) {
      if (++count > 32768) throw const FormatException('消息字段过多');
      final tag = readInt(), number = tag >>> 3;
      if (number < 1 || number > 0x1fffffff) throw const FormatException('无效字段编号');
      switch (tag & 7) {
        case 0:
          _numbers[number] = readInt();
        case 1:
          at += 8;
        case 2:
          final size = readInt();
          if (size < 0 || size > source.length - at) throw const FormatException('消息长度错误');
          (_chunks[number] ??= []).add(Uint8List.sublistView(source,at,at + size));
          at += size;
        case 5:
          at += 4;
        default:
          throw const FormatException('消息类型不支持');
      }
      if (at > source.length) throw const FormatException('消息尾部缺失');
    }
  }
  final _numbers = <int,int>{};
  final _chunks = <int,List<Uint8List>>{};
  int? integer(int n) => _numbers[n];
  Iterable<Uint8List> all(int n) => _chunks[n] ?? const [];
  Uint8List? bytes(int n) => _chunks[n]?.lastOrNull;
  String text(int n) => utf8.decode(bytes(n) ?? const <int>[],allowMalformed:true);
  _Packet field(int n) => _Packet(bytes(n) ?? const <int>[]);
  String id(int n) {
    final v = _numbers[n] ?? 0;
    if (v == 0) return '';
    return v > 0 ? v.toString() : BigInt.from(v).toUnsigned(64).toString();
  }

  static Uint8List encode(Map<int,Object> fields) {
    final result = BytesBuilder(copy:false);
    void number(int n) {
      while ((n & ~127) != 0) {
        result.addByte((n & 127) | 128);
        n = n >>> 7;
      }
      result.addByte(n);
    }
    for (final entry in fields.entries) {
      final field = entry.key << 3, value = entry.value;
      if (value is int) {
        number(field);
        number(value);
      } else {
        final bytes = value is String ? utf8.encode(value) : value as List<int>;
        number(field | 2);
        number(bytes.length);
        result.add(bytes);
      }
    }
    return result.takeBytes();
  }
}

/// A closed subscription may still be awaiting shared room metadata.
/// Check before subsequent reads and each fallback endpoint. A dial already
/// in progress is closed by its owning controller as soon as it returns.
typedef _ChatConnect=Future<Duplex> Function(void Function() ensureSubscribed);

// Cancelling a transformed stream can itself wait for the socket's done
// event. Start both operations before waiting, with one shared time budget.
Future<void> _retireChatSocket(StreamSubscription<dynamic>? input,Duplex? socket) async {
  Future<void> release(Future<void> Function() action) async {
    try { await action().timeout(const Duration(seconds:2)); } catch (_) {}
  }
  await Future.wait<void>([
    if (input!=null) release(input.cancel),
    if (socket!=null) release(socket.close),
  ]);
}

// Text and binary feeds share the same transport failures. Preserve explicit
// provider errors, including the join budget, without showing a raw socket URL.
Failure _chatFailure(Object error) => switch (error) {
  Failure failure => failure,
  TimeoutException() => const Failure(Problem.transport,'弹幕连接超时'),
  _ => const Failure(Problem.transport,'弹幕连接已断开'),
};

Stream<ChatEvent> _byteEvents({
  required _ChatConnect connect,
  required void Function(Duplex) start,
  Iterable<ChatEvent> Function(Duplex,List<int>)? decode,
  _FrameLane Function()? schedule,
  Duration? readyWithin,
  required Duration silence,
  required Duration interval,
  required void Function(Duplex) ping,
  void Function()? ended,
  bool connectedOnOpen = false,
  Stream<ChatEvent> Function()? initialNotices,
}) {
  late final StreamController<ChatEvent> out;
  Duplex? wire;
  assert((schedule == null) != (decode == null));
  StreamSubscription<Iterable<ChatEvent>>? listener;
  StreamSubscription<ChatEvent>? notices;
  _FrameLane? lane;
  Timer? timer,deadline;
  bool stopped = false;
  Future<void> stop([Object? error]) async {
    if (stopped) return;
    stopped = true;
    timer?.cancel();
    deadline?.cancel();
    lane?.close();
    unawaited(notices?.cancel().catchError((Object _) {}));
    if (error != null) {
      try { ended?.call(); } catch (_) {}
      out.addError(_chatFailure(error));
    }
    unawaited(out.close());
    final old=listener, socket=wire;
    listener=null;
    wire=null;
    await _retireChatSocket(old,socket);
  }
  Future<void> begin() async {
    try {
      final socket = await connect(() {
        if (stopped) throw const Failure(Problem.cancelled,'已取消');
      });
      if (stopped) { await _retireChatSocket(null,socket); return; }
      wire = socket;
      void heartbeat() {
        timer ??= Timer.periodic(interval, (_) {
          try { if (!stopped) ping(socket); } catch (e) { unawaited(stop(e)); }
        });
      }
      lane = schedule?.call();
      final events = lane?.stream(socket,silence) ??
          socket.frames.timeout(silence).map((data) => decode!(socket,data));
      listener = events.listen((data) {
        if (stopped) return;
        try {
          for (final message in data) {
            if (stopped) break;
            if (message.kind == ChatKind.connected && readyWithin != null) {
              deadline?.cancel();
              heartbeat();
            }
            out.add(message);
          }
        } on FormatException {
          // Later pushes remain independent of an unreadable batch.
        } catch (e) { unawaited(stop(e)); }
      },onDone:() => unawaited(stop(const Failure(Problem.transport,'弹幕连接已断开'))),
        onError:(Object e) => unawaited(stop(e)),cancelOnError:true);
      if (stopped) {
        final stale=listener;
        listener=null;
        await _retireChatSocket(stale,null);
        return;
      }
      if (out.isPaused) listener?.pause();
      if (readyWithin != null) {
        deadline = Timer(readyWithin,() => unawaited(stop(const Failure(Problem.transport,'弹幕连接超时'))));
      } else {
        heartbeat();
      }
      start(socket);
      if (connectedOnOpen && !stopped) out.add(const ChatEvent(ChatKind.connected,'已连接'));
      if (initialNotices!=null && !stopped) {
        try {
          notices=initialNotices().listen((event) {
            if (!stopped && (event.bulletin!=null || event.kind==ChatKind.highlight)) out.add(event);
          },onError:(Object _) {},cancelOnError:true);
        } catch (_) {
          // An optional information response cannot interrupt the socket.
        }
      }
    } catch (e) { await stop(e); }
  }
  out = StreamController<ChatEvent>(onListen:() => unawaited(begin()),onCancel:() => stop(),
      onPause:() => listener?.pause(),onResume:() => listener?.resume());
  return out.stream;
}

String _visitorUuid() {
    final random = Random.secure();
    final digits = List.generate(16,(_) => random.nextInt(256));
    digits[6] = 0x40 | (digits[6] & 15);
    digits[8] = 0x80 | (digits[8] & 63);
    final key = StringBuffer();
    for (final (i,n) in digits.indexed) {
      if (const {4,6,8,10}.contains(i)) key.write('-');
      key.write(n.toRadixString(16).padLeft(2,'0'));
    }
    return key.toString();
  }

String _htmlChatText(Object? raw) {
    if (raw is! String || raw.length > 8192) return '';
    return raw.replaceAll(RegExp(r'<[/!?a-zA-Z][^<>]*>'),'').replaceAllMapped(
      RegExp(r'&(?:amp|lt|gt|quot|apos|nbsp|#\d{1,7}|#[xX][a-fA-F0-9]{1,6});'),(m) {
        final symbol = m[0]!;
        final letter = const {'&amp;':'&','&gt;':'>','&lt;':'<','&quot;':'"','&apos;':"'",'&nbsp;':' '}[symbol];
        if (letter != null) return letter;
        final hex = symbol.startsWith('&#x') || symbol.startsWith('&#X');
        final c = int.tryParse(symbol.substring(hex ? 3 : 2,symbol.length-1),radix:hex ? 16 : 10);
        if (c == null || c <= 0 || c > 0x10ffff || c >= 0xd800 && c <= 0xdfff) return symbol;
        return String.fromCharCode(c);
      }).trim();
  }
