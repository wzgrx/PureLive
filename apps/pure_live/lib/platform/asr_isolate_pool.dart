import 'dart:async';
import 'dart:isolate';

enum _SlotState { leased, returning, idle, disposed }

/// A worker owns its ports for its entire lifetime, across session leases.
final class WarmAsrWorkerEntry {
  /// Binds each receive port once, routing events to the current lease.
  new({
    required this.key,
    required this.workerId,
    required this.isolate,
    required this.controlPort,
    required this.receivePort,
    required this.errorPort,
    required this.vadActive,
    this.vadFallbackReason,
  }) {
    receivePort.listen((msg) {
      if (msg == null) _alive = false;
      final handler = onMessage;
      if (handler != null) {
        handler(msg);
      } else if (msg == null) {
        onIdleDeath?.call();
      }
    });
    errorPort.cast<Object?>().listen((err) {
      _alive = false;
      final handler = onError;
      if (handler != null) {
        handler(err ?? StateError('ASR worker exited'));
      } else {
        onIdleDeath?.call();
      }
    });
  }

  bool _alive = true;

  /// False once the worker has exited or reported an isolate error.
  bool get isAlive => _alive;

  /// Evicts an idle worker when no lease is listening for failures.
  void Function()? onIdleDeath;

  /// Model and configuration identity.
  final String key;

  /// Stable worker identity across leases.
  final int workerId;

  /// Running recognizer isolate.
  final Isolate isolate;

  /// Worker command destination.
  final SendPort controlPort;

  /// Worker replies.
  final ReceivePort receivePort;

  /// Worker failures.
  final ReceivePort errorPort;

  /// Whether the neural detector is active.
  final bool vadActive;

  /// Why the worker selected RMS detection.
  final String? vadFallbackReason;

  /// Current reply handler.
  void Function(Object? msg)? onMessage;

  /// Current error handler.
  void Function(Object err)? onError;

  _SlotState _state = _SlotState.leased;
  final _disposed = Completer<void>();
}

/// Retains at most one reset ASR worker between sessions.
final class AsrIsolatePool {
  /// Maximum number of idle or returning workers.
  static const maxSlots = 1;

  /// Maximum time an unused worker stays warm.
  static const idleTtl = Duration(seconds: 45);

  int _generation = 0;
  bool _shuttingDown = false;
  WarmAsrWorkerEntry? _slot;
  Future<void> Function()? _disposeWorker;
  Timer? _timer;

  /// Leases a compatible idle worker and immediately retires a mismatch.
  WarmAsrWorkerEntry? take(String key) {
    final entry = _slot;
    if (_shuttingDown || entry == null || entry._state != _SlotState.idle) return null;
    if (!entry.isAlive || entry.key != key) {
      unawaited(_dispose(entry));
      return null;
    }
    _timer?.cancel();
    _slot = null;
    _disposeWorker = null;
    entry
      ..onIdleDeath = null
      .._state = _SlotState.leased;
    return entry;
  }

  /// Reserves the slot before awaiting the reset acknowledgement.
  Future<bool> release(
    WarmAsrWorkerEntry entry, {
    required Future<bool> Function() resetWorker,
    required Future<void> Function() disposeWorker,
  }) async {
    if (entry._state != _SlotState.leased) return false;
    final gen = _generation;
    if (_shuttingDown || _slot != null) {
      entry._state = _SlotState.disposed;
      await disposeWorker();
      return false;
    }
    _slot = entry;
    _disposeWorker = disposeWorker;
    entry._state = _SlotState.returning;
    bool ready;
    try {
      ready = await resetWorker().timeout(const Duration(milliseconds: 800));
    } on Object {
      ready = false;
    }
    if (!ready || !entry.isAlive || gen != _generation) {
      await _dispose(entry);
      return false;
    }
    entry
      ..onMessage = null
      ..onError = null
      ..onIdleDeath = () {
        if (identical(_slot, entry)) unawaited(_dispose(entry));
      }
      .._state = _SlotState.idle;
    _timer = Timer(idleTtl, () {
      if (identical(_slot, entry) && gen == _generation) unawaited(_dispose(entry));
    });
    return true;
  }

  Future<void> _dispose(WarmAsrWorkerEntry entry) {
    if (entry._state == _SlotState.disposed) return entry._disposed.future;
    entry
      .._state = _SlotState.disposed
      ..onIdleDeath = null;
    _timer?.cancel();
    final disposeWorker = _disposeWorker!;
    if (!entry.isAlive) {
      _slot = null;
      _disposeWorker = null;
      entry._disposed.complete(Future<void>.sync(disposeWorker));
      return entry._disposed.future;
    }
    entry._disposed.complete(
      Future<void>.sync(disposeWorker).whenComplete(() {
        _slot = null;
        _disposeWorker = null;
      }),
    );
    return entry._disposed.future;
  }

  /// Invalidates pending returns and waits for the occupied slot to close.
  Future<void> evictAll() async {
    _generation++;
    final entry = _slot;
    if (entry != null) await _dispose(entry);
  }

  /// Model changes invalidate the sole cached configuration.
  Future<void> evictModel(String modelId) => evictAll();

  /// Permanently stops leases and retires any cached or returning worker.
  Future<void> beginShutdown() {
    _shuttingDown = true;
    return evictAll();
  }
}
