import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

/// Serial decoding with bounded retained wire payloads and transport pressure.
/// Small generic control frames keep their immediate response. Costly chat
/// frames use a reusable worker regardless of compressed size, and never retry
/// their decoder on the UI isolate. Dispatch is awaited before the next frame.
final class FrameDecode {
  /// Creates a decoder. Pressure pauses reads at half either hard limit.
  new({
    this.offloadThreshold = 8 * 1024,
    this.maxBacklogBytes = 16 * 1024 * 1024,
    this.maxPendingFrames = 1024,
    this.onPressure,
    this.onOverflow,
    this.onFailure,
  }) : assert(offloadThreshold > 0, 'offloadThreshold must be positive'),
       assert(maxBacklogBytes > 0, 'maxBacklogBytes must be positive'),
       assert(maxPendingFrames > 0, 'maxPendingFrames must be positive');

  /// Generic frames at least this large are decoded in another isolate.
  final int offloadThreshold;

  /// All retained wire payloads, including queued frames and the active one.
  final int maxBacklogBytes;

  /// Bounds queue bookkeeping even when every frame is tiny.
  final int maxPendingFrames;

  /// Pauses or resumes only this transport's incoming subscription.
  final void Function(bool paused)? onPressure;

  /// Requests a visible reconnect after the wire backlog limit is exceeded.
  final void Function()? onOverflow;

  /// Requests a visible reconnect when required background work fails.
  /// No decoder exception or packet content is needed by this notification.
  final void Function()? onFailure;

  final Queue<_QueuedFrame> _queue = Queue();
  int _bytes = 0;
  int _activeBytes = 0;
  bool _active = false;
  bool _closed = false;
  bool _pressured = false;
  Future<void>? _drainFuture;
  _ChatDecodeWorker? _chatWorker;

  /// Current retained payload bytes, for pressure diagnostics.
  int get pendingBytes => _bytes;

  /// Current retained frames, including the frame whose dispatch is pending.
  int get pendingFrames => _queue.length + (_active ? 1 : 0);

  /// Completes after current decode and asynchronous dispatch have finished.
  Future<void> get idle => _drainFuture ?? Future.value();

  /// Reads and dispatches frames in wire order while the decoder is current.
  /// [requireOffload] is for costly chat, including small compressed batches.
  /// Its decoder must be a sendable pure task, not a connection closure.
  void run<T>(
    List<int> data,
    T Function(List<int> data) decode,
    FutureOr<void> Function(T result) dispatch, {
    bool requireOffload = false,
  }) {
    if (_closed) return;
    if (data.length > maxBacklogBytes - _bytes || pendingFrames >= maxPendingFrames) {
      close();
      final overflow = onOverflow;
      if (overflow != null) {
        overflow();
        return;
      }
      throw StateError('Danmaku decode backlog limit exceeded');
    }
    if (!requireOffload && pendingFrames == 0 && data.length < offloadThreshold) {
      // Keep generic authentication/control replies synchronous, but charge an
      // asynchronous dispatch and serialize any reentrant frames behind it.
      _bytes += data.length;
      _activeBytes = data.length;
      _active = true;
      try {
        final result = dispatch(decode(data));
        if (result is Future<void>) {
          _drainFuture = _finishInline(result, data.length);
          return;
        }
      } on Object {
        _releaseActive(data.length);
        _scheduleDrain();
        rethrow;
      }
      _releaseActive(data.length);
      _scheduleDrain();
      return;
    }
    _bytes += data.length;
    _queue.add(
      _QueuedFrame(data.length, requireOffload, () async {
        final T result;
        if (requireOffload) {
          result = await (_chatWorker ??= _ChatDecodeWorker()).read(data, decode);
        } else {
          result = data.length >= offloadThreshold ? await _offloadGeneric(data, decode) : decode(data);
        }
        if (!_closed) {
          final pending = dispatch(result);
          if (pending is Future<void>) await pending;
        }
      }),
    );
    _pressure();
    _scheduleDrain();
  }

  Future<void> _finishInline(Future<void> result, int bytes) async {
    try {
      await result;
    } on Object catch (error, stack) {
      if (!_closed) Zone.current.handleUncaughtError(error, stack);
    } finally {
      _releaseActive(bytes);
    }
    await _drain();
  }

  void _scheduleDrain() {
    if (!_closed && !_active && _queue.isNotEmpty) {
      _drainFuture ??= Future<void>.microtask(_drain);
    }
  }

  void _releaseActive(int bytes) {
    _bytes -= bytes;
    _activeBytes = 0;
    _active = false;
    _pressure();
  }

  Future<void> _drain() async {
    try {
      while (!_closed && _queue.isNotEmpty) {
        final frame = _queue.removeFirst();
        _active = true;
        _activeBytes = frame.bytes;
        try {
          await frame.read();
        } on Object catch (error, stack) {
          if (!_closed) {
            if (frame.requireOffload) {
              close();
              final failure = onFailure;
              if (failure != null) {
                failure();
              } else {
                Zone.current.handleUncaughtError(error, stack);
              }
            } else {
              Zone.current.handleUncaughtError(error, stack);
            }
          }
        } finally {
          _releaseActive(frame.bytes);
        }
      }
    } finally {
      _drainFuture = null;
    }
  }

  void _pressure() {
    final next = !_closed && (_bytes >= (maxBacklogBytes + 1) ~/ 2 || pendingFrames >= (maxPendingFrames + 1) ~/ 2);
    if (next == _pressured) return;
    _pressured = next;
    onPressure?.call(next);
  }

  /// Drops queued references, stops the chat worker and suppresses late work.
  void close() {
    if (_closed) return;
    _closed = true;
    _queue.clear();
    _bytes = _activeBytes;
    _chatWorker?.close();
    _chatWorker = null;
    _pressure();
  }

  // Compatibility for existing generic protocol callbacks, whose small auth
  // replies and non-sendable callback fallback predate the strict chat path.
  static Future<T> _offloadGeneric<T>(List<int> data, T Function(List<int> data) decode) async {
    try {
      return await Isolate.run(() => decode(data));
    } on Object {
      return decode(data);
    }
  }
}

final class _QueuedFrame {
  const new(this.bytes, this.requireOffload, this.read);
  final int bytes;
  final bool requireOffload;
  final Future<void> Function() read;
}

/// One worker per current chat session; only a pure decoder and bytes cross it.
/// At most one request is active because FrameDecode awaits its dispatch too.
final class _ChatDecodeWorker {
  final Map<int, Completer<Object?>> _waiting = {};
  Future<SendPort>? _port;
  Completer<SendPort>? _ready;
  ReceivePort? _inbox;
  Isolate? _isolate;
  bool _closed = false;
  int _next = 0;

  Future<T> read<T>(List<int> data, T Function(List<int>) decode) async {
    final port = await (_port ??= _spawn());
    if (_closed) throw StateError('Chat decoder closed');
    final id = _next++;
    final done = _waiting[id] = Completer<Object?>();
    try {
      port.send((id, data, decode));
    } on Object {
      _waiting.remove(id);
      rethrow;
    }
    return await done.future as T;
  }

  Future<SendPort> _spawn() {
    final inbox = _inbox = ReceivePort();
    final ready = _ready = Completer<SendPort>();
    inbox.listen((message) {
      switch (message) {
        case final SendPort port:
          if (!ready.isCompleted) ready.complete(port);
        case (final int id, final Object? value):
          _waiting.remove(id)?.complete(value);
        case (final int id, final Object error, final StackTrace stack):
          _waiting.remove(id)?.completeError(error, stack);
        case null || List<Object?>():
          _fail(StateError('Chat decoder ended'));
      }
    });
    unawaited(
      Isolate.spawn(
        _chatDecodeMain,
        inbox.sendPort,
        onExit: inbox.sendPort,
        onError: inbox.sendPort,
        debugName: 'danmaku chat decoder',
      ).then((isolate) {
        if (_closed) {
          isolate.kill(priority: Isolate.immediate);
        } else {
          _isolate = isolate;
        }
      }, onError: _fail),
    );
    return ready.future;
  }

  void _fail(Object error, [StackTrace? stack]) {
    if (_closed) return;
    _closed = true;
    final ready = _ready;
    if (ready != null && !ready.isCompleted) ready.completeError(error, stack);
    for (final done in _waiting.values) {
      done.completeError(error, stack);
    }
    _waiting.clear();
    _inbox?.close();
    _inbox = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
  }

  void close() => _fail(StateError('Chat decoder closed'));
}

void _chatDecodeMain(SendPort reply) {
  final inbox = ReceivePort();
  reply.send(inbox.sendPort);
  inbox.listen((message) {
    final (int id, List<int> bytes, Function decode) = message as (int, List<int>, Function);
    try {
      reply.send((id, Function.apply(decode, [bytes])));
    } on Object catch (error, stack) {
      try {
        reply.send((id, error, stack));
      } on Object {
        reply.send((id, StateError('Chat decoder result is not sendable'), StackTrace.empty));
      }
    }
  });
}
