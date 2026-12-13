part of 'astra_providers.dart';

enum _RoomWire { bili, douyu, huya, douyin }

typedef _Decoded = ({List<ChatEvent> messages, Uint8List? reply});
typedef _Setup = (_RoomWire,String,ChatInflaters?);

/// Carries no room session, storage, stream subscription or transport. In
/// particular do not pass a closure over a LiveChat to Isolate.spawn.
_Decoded _readBatch(_Setup config,Uint8List bytes) {
  final (site,room,codec) = config;
  if (site == _RoomWire.douyin) return DouyinChat._batch(bytes,room,codec!);
  final events = switch(site) {
    _RoomWire.bili => BiliChat._decode(bytes,codec!),
    _RoomWire.huya => HuyaChat.parse(bytes),
    _RoomWire.douyu => DouyuChat.parse(bytes,room),
    _RoomWire.douyin => throw StateError('already decoded'),
  };
  final messages = <ChatEvent>[];
  for (final e in events) {
    if (messages.length >= 8192) throw const FormatException('弹幕条数过多');
    messages.add(e);
  }
  return (messages:messages,reply:null);
}

void _runFrames((_Setup,SendPort) init) {
  final (config,port) = init;
  final input = ReceivePort();
  port.send(input.sendPort);
  input.listen((dynamic value) {
    try {
      final bytes = (value as TransferableTypedData).materialize().asUint8List();
      port.send(_readBatch(config,bytes));
    } on Failure catch (f) {
      port.send(f);
    } on FormatException {
      port.send(const FormatException('无效的弹幕帧'));
    } catch (_) {
      port.send(const Failure(Problem.transport,'弹幕处理失败'));
    }
  });
}

/// A lane belongs to one subscription, even if the same room reconnects.
/// asyncMap suspends a single-subscription WebSocket while a frame is in
/// flight. No second frame or unbounded list of pending work lives here.
final class _FrameLane {
  _FrameLane(_RoomWire site,String room,[ChatInflaters? codec])
      : _config = (site,room,codec);
  final _Setup _config;
  Isolate? _worker;
  ReceivePort? _inbox;
  SendPort? _send;
  Completer<Object?>? _waiting;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _inbox?.close();
    _worker?.kill(priority:Isolate.immediate);
    _worker = null;
    _send = null;
    _complete(null);
  }

  void _complete(Object? result) {
    final c = _waiting;
    _waiting = null;
    c?.complete(result);
  }

  Future<Object?> _next() {
    if (_waiting != null) throw StateError('重复提交弹幕帧');
    _waiting = Completer<Object?>();
    return _waiting!.future.timeout(const Duration(seconds:8),onTimeout:() {
      close();
      throw const Failure(Problem.transport,'弹幕解码超时');
    });
  }

  Future<void> _open() async {
    final inbox = _inbox = ReceivePort();
    inbox.listen((dynamic message) {
      if (message == null || message is List) {
        if (!_closed) _complete(const Failure(Problem.transport,'弹幕处理已中断'));
        close();
        return;
      }
      _complete(message);
    });
    // The startup port is created before spawning. Cancellation during
    // spawn must kill the child even if the handshake already arrived.
    final ready = _next();
    unawaited(Isolate.spawn<(_Setup,SendPort)>(_runFrames,(_config,inbox.sendPort),
        onExit:inbox.sendPort,onError:inbox.sendPort,debugName:'PureLive chat').then<void>((isolate) {
      if (_closed) {
        isolate.kill(priority:Isolate.immediate);
      } else {
        _worker = isolate;
      }
    },onError:(Object error) {
      _complete(const Failure(Problem.unavailable,'弹幕处理线程未启动'));
      close();
    }));
    final value = await ready;
    if (value is Failure) throw value;
    if (!_closed) _send = value as SendPort;
  }

  Future<_Decoded> _offload(Uint8List bytes) async {
    if (_send == null) await _open();
    if (_closed) return (messages:const <ChatEvent>[],reply:null);
    final response = _next();
    _send!.send(TransferableTypedData.fromList([bytes]));
    final result = await response;
    if (result is Failure) throw result;
    if (result is FormatException) throw result;
    if (result is _Decoded) return result;
    return (messages:const <ChatEvent>[],reply:null);
  }

  FutureOr<_Decoded> _read(List<int> data) {
    if (_closed) return (messages:const <ChatEvent>[],reply:null);
    if (data.length > 4194304) throw const FormatException('消息帧过大');
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    // Small compressed packets can still expand to several megabytes.
    if (bytes.length >= 8192 || _config.$1 == _RoomWire.douyin ||
        _config.$1 == _RoomWire.bili && bytes.length >= 16 && bytes[7] >= 2) {
      return _offload(bytes);
    }
    return _readBatch(_config,bytes);
  }

  Stream<Iterable<ChatEvent>> _deliver(List<ChatEvent> list) async* {
    for (int i=0;i<list.length && !_closed;i+=96) {
      if (i>0) await Future<void>.delayed(Duration.zero);
      if (_closed) return;
      yield list.sublist(i,min(i+96,list.length));
    }
  }

  Stream<Iterable<ChatEvent>> stream(Duplex socket,Duration silence) {
    final input = socket.frames.timeout(silence).asyncMap(_read).map<List<ChatEvent>>((batch) {
      if (_closed) return const <ChatEvent>[];
      if (batch.reply != null) socket.write(batch.reply!);
      return batch.messages;
    });
    final batches = input.asyncExpand<Iterable<ChatEvent>>(_deliver);
    // A malformed notice in these protocols has no state across batches.
    if (_config.$1 == _RoomWire.huya || _config.$1 == _RoomWire.douyin) {
      return batches.handleError((Object _) {},test:(error) => error is FormatException);
    }
    return batches;
  }
}
