import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:live_translate/live_translate.dart';

// Native C-ABI signatures for `libpurelive_llama.so`.
typedef _PlTokenCbNative = Void Function(Pointer<Utf8> chunk, Int32 byteLen, Pointer<Void> userData);
typedef _PlInitNative = Pointer<Void> Function(
  Pointer<Utf8> modelPath,
  Int32 nThreads,
  Int32 nCtx,
  Pointer<Utf8> errBuf,
  Int32 errBufLen,
);
typedef _PlInitDart = Pointer<Void> Function(
  Pointer<Utf8> modelPath,
  int nThreads,
  int nCtx,
  Pointer<Utf8> errBuf,
  int errBufLen,
);

typedef _PlGenerateNative = Int32 Function(
  Pointer<Void> handle,
  Pointer<Utf8> promptUtf8,
  Int32 maxTokens,
  Pointer<Int32> cancelFlag,
  Pointer<NativeFunction<_PlTokenCbNative>> tokenCb,
  Pointer<Void> userData,
  Pointer<Utf8> outBuf,
  Int32 outBufLen,
);
typedef _PlGenerateDart = int Function(
  Pointer<Void> handle,
  Pointer<Utf8> promptUtf8,
  int maxTokens,
  Pointer<Int32> cancelFlag,
  Pointer<NativeFunction<_PlTokenCbNative>> tokenCb,
  Pointer<Void> userData,
  Pointer<Utf8> outBuf,
  int outBufLen,
);

typedef _PlResetCacheNative = Void Function(Pointer<Void> handle);
typedef _PlResetCacheDart = void Function(Pointer<Void> handle);

typedef _PlFreeNative = Void Function(Pointer<Void> handle);
typedef _PlFreeDart = void Function(Pointer<Void> handle);

final class _PendingHyMtJob {
  new({
    required this.reqId,
    required this.requestId,
    required this.itemId,
    required this.prompt,
    required this.maxTokens,
    required this.cancelFlagPtr,
    required this.controller,
    this.cancelToken,
  });

  final int reqId;
  final String requestId;
  final String itemId;
  final String prompt;
  final int maxTokens;
  final Pointer<Int32> cancelFlagPtr;
  final StreamController<TranslationEvent> controller;
  final TranslationCancelToken? cancelToken;
  VoidCallback? cancelListener;
  bool streamClosed = false;
  bool nativeFreed = false;
}

/// Resident on-device `Tencent HY-MT1.5-1.8B Q4_K_M` neural translation engine
/// backed by `libpurelive_llama.so` running in a dedicated background [Isolate].
///
/// Guarantees:
/// - Serialized load/unload lifecycle with monotonic worker generation fencing
///   so concurrent callers can never orphan isolates or let stale callbacks mutate active state.
/// - Zero use-after-free on `cancelFlagPtr`: native flag pointers are freed ONLY after
///   the worker reports `done` for that request OR the isolate's OS-confirmed `onExit` fires.
/// - Strictly honors `OfflineGuardrailSpec.maxSharedThreads` (`<= 2` threads).
final class OfflineHyMtEngine {
  /// Creates an idle HY-MT1.5 engine manager. Call [ensureLoaded] to initialize.
  new();

  ReceivePort? _rx;
  ReceivePort? _errPort;
  ReceivePort? _exitPort;
  SendPort? _workerPort;
  Isolate? _isolate;
  String? _loadedModelPath;
  int _workerGen = 0;
  // Two-slot native teardown handoff shared with the worker isolate:
  // `[0]` = native `PlLlamaHandle*` address written synchronously right after `pl_llama_init`;
  // `[1]` = `1` written immediately before `pl_llama_free` inside worker `cleanup()`.
  // Main reads & frees ONLY after OS-confirmed `onExit` guarantees zero concurrent worker access.
  Pointer<Int64>? _nativeHandleState;
  bool _ready = false;
  bool _loading = false;
  bool _disposed = false;
  Completer<bool>? _disposedAck;
  Completer<void>? _exitedAck;

  final Queue<Future<void> Function()> _lifecycleQueue = Queue();
  bool _lifecycleDraining = false;

  int _reqSeq = 0;
  final Queue<_PendingHyMtJob> _queue = Queue();
  _PendingHyMtJob? _activeJob;
  int? _lastTtftMs;
  int? _lastTotalMs;

  /// Whether the resident HY-MT1.5 model is loaded and ready for inference.
  bool get isReady => _ready && !_disposed && _workerPort != null;

  /// Whether a model load is currently in progress.
  bool get isLoading => _loading;

  /// Absolute path of the currently loaded `.gguf` file, if any.
  String? get loadedModelPath => _loadedModelPath;

  /// Most recent HY-MT1.5 time-to-first-token in milliseconds.
  int? get lastTtftMs => _lastTtftMs;

  /// Most recent HY-MT1.5 full-sentence inference time in milliseconds.
  int? get lastTotalMs => _lastTotalMs;

  /// Whether another request is currently occupying the worker isolate.
  bool get isBusy => _activeJob != null || _queue.isNotEmpty;

  Future<T> _serializeLifecycle<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _lifecycleQueue.add(() async {
      try {
        completer.complete(await action());
      } on Object catch (e, st) {
        completer.completeError(e, st);
      }
    });
    if (!_lifecycleDraining) {
      unawaited(_drainLifecycleQueue());
    }
    return completer.future;
  }

  Future<void> _drainLifecycleQueue() async {
    if (_lifecycleDraining) return;
    _lifecycleDraining = true;
    try {
      while (_lifecycleQueue.isNotEmpty) {
        await _lifecycleQueue.removeFirst()();
      }
    } finally {
      _lifecycleDraining = false;
      if (_lifecycleQueue.isNotEmpty) {
        unawaited(_drainLifecycleQueue());
      }
    }
  }

  /// Loads [modelPath] into the background worker isolate (no-op if already loaded).
  /// Defaults to 1 thread so `1 (ASR) + 1 (HY-MT1.5) == 2 <= OfflineGuardrailSpec.maxSharedThreads`
  /// strictly honors the shared offline thread ceiling even during simultaneous live ASR + MT.
  Future<bool> ensureLoaded(String modelPath, {int threads = 1, int nCtx = 1024}) =>
      _serializeLifecycle(() => _ensureLoadedSerialized(modelPath, threads: threads, nCtx: nCtx));

  Future<bool> _ensureLoadedSerialized(String modelPath, {required int threads, required int nCtx}) async {
    if (_disposed || defaultTargetPlatform != TargetPlatform.android) return false;
    final trimmed = modelPath.trim();
    if (trimmed.isEmpty || !File(trimmed).existsSync()) return false;
    if (_ready && _loadedModelPath == trimmed && _workerPort != null) return true;

    await _unloadSerialized();
    if (_disposed) return false;

    final gen = ++_workerGen;
    _loading = true;
    _loadedModelPath = trimmed;
    final nativeHandleState = _nativeHandleState = calloc<Int64>(2);
    final loadCompleter = Completer<bool>();
    final disposedAck = _disposedAck = Completer<bool>();
    final exitedAck = _exitedAck = Completer<void>();
    final rx = _rx = ReceivePort();
    final exitPort = _exitPort = ReceivePort()
      ..listen((_) {
        if (!exitedAck.isCompleted) exitedAck.complete();
        if (!disposedAck.isCompleted) disposedAck.complete(false);
        if (gen == _workerGen) {
          _handleWorkerExited(gen, 'HY-MT1.5 推理进程已退出');
        }
        if (!loadCompleter.isCompleted) loadCompleter.complete(false);
      });
    final errPort = _errPort = ReceivePort()
      ..listen((err) {
        debugPrint('OfflineHyMtEngine isolate error: $err');
        if (gen == _workerGen) {
          _handleWorkerError(gen, 'HY-MT1.5 后台推理异常：$err');
        }
        if (!loadCompleter.isCompleted) loadCompleter.complete(false);
      });

    rx.listen((msg) {
      if (msg is! Map) return;
      final type = msg['type'] as String?;
      if (type == 'disposed') {
        if (!disposedAck.isCompleted) disposedAck.complete(msg['freeOk'] == true);
        return;
      }
      if (gen != _workerGen) {
        // Stale event from a retired worker: only honor `control` to tell it to dispose.
        if (type == 'control') {
          (msg['port'] as SendPort?)?.send({'cmd': 'dispose'});
        }
        return;
      }
      switch (type) {
        case 'control':
          _workerPort = msg['port']! as SendPort;
          if (_disposed) _workerPort!.send({'cmd': 'dispose'});
        case 'ready':
          _loading = false;
          _ready = !_disposed && _workerPort != null;
          if (_ready) debugPrint('OfflineHyMtEngine ready model=$_loadedModelPath');
          if (!loadCompleter.isCompleted) loadCompleter.complete(_ready);
          _pumpNextJob();
        case 'init_error':
          _loading = false;
          _ready = false;
          debugPrint('OfflineHyMtEngine init error: ${msg['message']}');
          if (!loadCompleter.isCompleted) loadCompleter.complete(false);
        case 'partial':
          final reqId = (msg['reqId'] as int?) ?? 0;
          final job = _activeJob;
          if (job != null && job.reqId == reqId && !job.streamClosed && !(job.cancelToken?.isCancelled ?? false)) {
            final text = (msg['text'] as String?) ?? '';
            final ttft = msg['ttftMs'] as int?;
            if (ttft != null && _lastTtftMs == null) _lastTtftMs = ttft;
            if (text.isNotEmpty && !job.controller.isClosed) {
              job.controller.add(TranslationPartial(requestId: job.requestId, itemId: job.itemId, text: text));
            }
          }
        case 'done':
          final reqId = (msg['reqId'] as int?) ?? 0;
          final job = _activeJob;
          if (job != null && job.reqId == reqId) {
            _activeJob = null;
            final rc = (msg['rc'] as int?) ?? -1;
            final text = HyMtPromptBuilder.cleanOutput((msg['text'] as String?) ?? '');
            final ttft = msg['ttftMs'] as int?;
            final total = msg['totalMs'] as int?;
            if (ttft != null && ttft >= 0) _lastTtftMs = ttft;
            if (total != null && total >= 0) _lastTotalMs = total;
            debugPrint('OfflineHyMtEngine done rc=$rc ttft=${ttft}ms total=${total}ms len=${text.length}');
            _closeJobStream(
              job,
              result: rc >= 0 && text.isNotEmpty ? text : null,
              cancelled: rc == -2 || (job.cancelToken?.isCancelled ?? false),
              errorMessage: rc < 0 && rc != -2 ? 'HY-MT1.5 推理返回错误码 $rc' : null,
            );
            _freeJobNative(job);
            _pumpNextJob();
          }
      }
    });

    try {
      final safeThreads = threads.clamp(1, OfflineGuardrailSpec.maxSharedThreads);
      _isolate = await Isolate.spawn(
        _hyMtWorkerEntry,
        {
          'replyPort': rx.sendPort,
          'modelPath': trimmed,
          'threads': safeThreads,
          'nCtx': nCtx.clamp(512, 2048),
          'nativeHandleStateAddr': nativeHandleState.address,
        },
        onError: errPort.sendPort,
        onExit: exitPort.sendPort,
      );
      final ok = await loadCompleter.future.timeout(const Duration(seconds: 20), onTimeout: () => false);
      if (!ok || _disposed || gen != _workerGen) {
        await _unloadSerialized();
        return false;
      }
      return true;
    } on Object catch (e) {
      debugPrint('OfflineHyMtEngine spawn failed: $e');
      await _unloadSerialized();
      return false;
    }
  }

  /// Clears KV-cache prefix state (e.g. when switching rooms) without unloading mmap weights.
  void resetCache() {
    if (!isReady) return;
    _workerPort?.send({'cmd': 'reset_cache'});
  }

  /// Streams a single HY-MT1.5 translation using the resident worker isolate.
  Stream<TranslationEvent> translatePrompt({
    required String requestId,
    required String itemId,
    required String prompt,
    int maxTokens = 144,
    TranslationCancelToken? cancelToken,
  }) {
    final controller = StreamController<TranslationEvent>();
    if (!isReady) {
      controller.add(
        TranslationFailure(
          requestId: requestId,
          error: const TranslationError(TranslationErrorKind.modelUnavailable, 'HY-MT1.5 离线模型尚未就绪'),
        ),
      );
      unawaited(controller.close());
      return controller.stream;
    }
    if (cancelToken?.isCancelled ?? false) {
      unawaited(controller.close());
      return controller.stream;
    }

    // Keep queue strictly bounded to 2 latest utterances so live speech never lags behind!
    while (_queue.length >= 2) {
      final dropped = _queue.removeFirst();
      _closeJobStream(dropped, cancelled: true);
      _freeJobNative(dropped);
    }

    final cancelPtr = calloc<Int32>()..value = 0;
    final job = _PendingHyMtJob(
      reqId: ++_reqSeq,
      requestId: requestId,
      itemId: itemId,
      prompt: prompt,
      maxTokens: maxTokens.clamp(16, 320),
      cancelFlagPtr: cancelPtr,
      controller: controller,
      cancelToken: cancelToken,
    );

    void onCancel() {
      if (job.streamClosed) return;
      if (!job.nativeFreed) job.cancelFlagPtr.value = 1;
      if (_queue.remove(job)) {
        _closeJobStream(job, cancelled: true);
        _freeJobNative(job);
      } else {
        // Active in native worker (or retiring via unload): close Dart stream promptly,
        // defer `calloc.free` strictly until worker `done` or OS-confirmed `onExit`.
        _closeJobStream(job, cancelled: true);
      }
    }

    job.cancelListener = onCancel;
    cancelToken?.addListener(onCancel);
    controller.onCancel = onCancel;

    _queue.addLast(job);
    _pumpNextJob();
    return controller.stream;
  }

  void _pumpNextJob() {
    if (_disposed || !_ready || _workerPort == null || _activeJob != null) return;
    while (_queue.isNotEmpty) {
      final next = _queue.removeFirst();
      if (next.streamClosed || (next.cancelToken?.isCancelled ?? false)) {
        _closeJobStream(next, cancelled: true);
        _freeJobNative(next);
        continue;
      }
      _activeJob = next;
      _workerPort!.send({
        'cmd': 'generate',
        'reqId': next.reqId,
        'prompt': next.prompt,
        'maxTokens': next.maxTokens,
        'cancelFlagAddr': next.cancelFlagPtr.address,
      });
      return;
    }
  }

  void _closeJobStream(_PendingHyMtJob job, {String? result, bool cancelled = false, String? errorMessage}) {
    if (job.streamClosed) return;
    job.streamClosed = true;
    final listener = job.cancelListener;
    if (listener != null) {
      job.cancelToken?.removeListener(listener);
      job.cancelListener = null;
    }
    if (!job.controller.isClosed) {
      if (!cancelled) {
        if (result != null && result.isNotEmpty) {
          job.controller.add(TranslationResult(requestId: job.requestId, itemId: job.itemId, translatedText: result));
        } else {
          job.controller.add(
            TranslationFailure(
              requestId: job.requestId,
              error: TranslationError(TranslationErrorKind.protocol, errorMessage ?? 'HY-MT1.5 返回空译文'),
            ),
          );
        }
      }
      unawaited(job.controller.close());
    }
  }

  void _freeJobNative(_PendingHyMtJob job) {
    if (job.nativeFreed) return;
    job.nativeFreed = true;
    calloc.free(job.cancelFlagPtr);
  }

  void _handleWorkerError(int gen, String reason) {
    if (gen != _workerGen) return;
    _loading = false;
    _ready = false;
    final active = _activeJob;
    if (active != null) _closeJobStream(active, errorMessage: reason);
    while (_queue.isNotEmpty) {
      final q = _queue.removeFirst();
      _closeJobStream(q, errorMessage: reason);
      _freeJobNative(q);
    }
  }

  void _handleWorkerExited(int gen, String reason) {
    if (gen != _workerGen) return;
    _loading = false;
    _ready = false;
    _workerPort = null;
    _isolate = null;
    final active = _activeJob;
    _activeJob = null;
    if (active != null) {
      _closeJobStream(active, errorMessage: reason);
      _freeJobNative(active);
    }
    while (_queue.isNotEmpty) {
      final q = _queue.removeFirst();
      _closeJobStream(q, errorMessage: reason);
      _freeJobNative(q);
    }
  }

  /// Unloads the resident model and terminates the worker isolate cleanly.
  Future<void> unload() => _serializeLifecycle(_unloadSerialized);

  Future<void> _unloadSerialized() async {
    _workerGen++;
    _loading = false;
    _ready = false;
    _loadedModelPath = null;

    // Drain unstarted queued jobs immediately.
    while (_queue.isNotEmpty) {
      final q = _queue.removeFirst();
      _closeJobStream(q, cancelled: true);
      _freeJobNative(q);
    }

    // Signal cooperative cancel to active native job and close its Dart stream,
    // retaining `cancelFlagPtr` strictly until worker `done` or OS-confirmed `onExit`.
    final active = _activeJob;
    _activeJob = null;
    if (active != null) {
      if (!active.nativeFreed) active.cancelFlagPtr.value = 1;
      _closeJobStream(active, cancelled: true);
    }

    final isolate = _isolate;
    final port = _workerPort;
    final disposedAck = _disposedAck;
    final exitedAck = _exitedAck;
    final rx = _rx;
    final errPort = _errPort;
    final exitPort = _exitPort;
    final nativeHandleState = _nativeHandleState;

    _workerPort = null;
    _isolate = null;
    _disposedAck = null;
    _exitedAck = null;
    _rx = null;
    _errPort = null;
    _exitPort = null;
    _nativeHandleState = null;

    var workerFreedHandle = false;
    void releaseRemainingNativeAfterExit() {
      if (active != null) _freeJobNative(active);
      if (nativeHandleState != null) {
        final handleAddr = nativeHandleState[0];
        final workerStartedFree = workerFreedHandle || nativeHandleState[1] != 0;
        if (!workerStartedFree && handleAddr != 0) {
          _freeNativeHandleOnMain(handleAddr);
        }
        calloc.free(nativeHandleState);
      }
      exitPort?.close();
    }

    if (isolate != null) {
      var cleanlyExited = false;
      if (port != null) {
        port.send({'cmd': 'dispose'});
      }
      try {
        if (disposedAck != null) {
          workerFreedHandle = await disposedAck.future.timeout(
            port != null ? const Duration(seconds: 2) : const Duration(milliseconds: 250),
          );
        }
        if (exitedAck != null) {
          await exitedAck.future.timeout(const Duration(seconds: 2));
        }
        cleanlyExited = true;
      } on TimeoutException {
        isolate.kill(priority: Isolate.immediate);
        if (exitedAck != null) {
          try {
            await exitedAck.future.timeout(const Duration(seconds: 2));
            cleanlyExited = true;
          } on TimeoutException {
            // Defer native frees strictly until `onExit` fires so a still-running native thread can never UAF.
            unawaited(exitedAck.future.whenComplete(releaseRemainingNativeAfterExit));
          }
        }
      }
      if (cleanlyExited) {
        releaseRemainingNativeAfterExit();
      }
    } else {
      releaseRemainingNativeAfterExit();
    }

    rx?.close();
    errPort?.close();
  }

  static void _freeNativeHandleOnMain(int handleAddr) {
    if (handleAddr == 0 || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final lib = DynamicLibrary.open('libpurelive_llama.so');
      final freeFn = lib.lookupFunction<_PlFreeNative, _PlFreeDart>('pl_llama_free');
      freeFn(Pointer<Void>.fromAddress(handleAddr));
    } on Object {
      // Best-effort fallback release after forced isolate termination.
    }
  }

  /// Permanently disposes this engine.
  Future<void> dispose() async {
    _disposed = true;
    await unload();
  }
}

Future<void> _hyMtWorkerEntry(Map<String, Object?> init) async {
  final reply = init['replyPort']! as SendPort;
  final rx = ReceivePort();
  reply.send({'type': 'control', 'port': rx.sendPort});

  Pointer<Void> handle = nullptr;
  final nativeHandleStateAddr = (init['nativeHandleStateAddr'] as int?) ?? 0;
  final nativeHandleState = nativeHandleStateAddr != 0 ? Pointer<Int64>.fromAddress(nativeHandleStateAddr) : nullptr;
  _PlGenerateDart? generateFn;
  _PlResetCacheDart? resetCacheFn;
  _PlFreeDart? freeFn;
  var disposed = false;

  void cleanup() {
    if (disposed) return;
    disposed = true;
    var freeOk = true;
    try {
      final free = freeFn;
      if (handle != nullptr && free != null) {
        if (nativeHandleState != nullptr) nativeHandleState[1] = 1;
        final toFree = handle;
        handle = nullptr;
        free(toFree);
      }
    } on Object {
      freeOk = false;
    }
    reply.send({'type': 'disposed', 'freeOk': freeOk});
    rx.close();
  }

  rx.listen((msg) {
    if (msg is! Map) return;
    final cmd = msg['cmd'] as String?;
    if (cmd == 'dispose') {
      cleanup();
      return;
    }
    if (cmd == 'reset_cache') {
      final reset = resetCacheFn;
      if (handle != nullptr && reset != null) reset(handle);
      return;
    }
    if (cmd == 'generate') {
      final reqId = (msg['reqId'] as int?) ?? 0;
      final generate = generateFn;
      if (handle == nullptr || generate == null) {
        reply.send({'type': 'done', 'reqId': reqId, 'rc': -1, 'text': '', 'ttftMs': -1, 'totalMs': 0});
        return;
      }
      final promptStr = (msg['prompt'] as String?) ?? '';
      final maxTokens = (msg['maxTokens'] as int?) ?? 128;
      final cancelAddr = (msg['cancelFlagAddr'] as int?) ?? 0;
      final cancelPtr = cancelAddr != 0 ? Pointer<Int32>.fromAddress(cancelAddr) : nullptr;
      final promptPtr = promptStr.toNativeUtf8();
      const outCap = 4096;
      final outBuf = calloc<Uint8>(outCap);
      final accumulated = StringBuffer();
      final sw = Stopwatch()..start();
      var ttftMs = -1;
      var lastEmitLen = 0;

      void onToken(Pointer<Utf8> chunkPtr, int byteLen, Pointer<Void> _) {
        if (chunkPtr == nullptr || byteLen <= 0) return;
        try {
          final bytes = chunkPtr.cast<Uint8>().asTypedList(byteLen);
          final chunk = utf8.decode(bytes, allowMalformed: true);
          if (chunk.isEmpty) return;
          if (ttftMs < 0) ttftMs = sw.elapsedMilliseconds;
          accumulated.write(chunk);
          final cur = accumulated.toString().trimLeft();
          // Emit incremental partial updates smoothly without flooding the port per byte.
          if (cur.length >= lastEmitLen + 2 || lastEmitLen == 0) {
            lastEmitLen = cur.length;
            reply.send({'type': 'partial', 'reqId': reqId, 'text': cur, 'ttftMs': ttftMs});
          }
        } on Object {
          // Ignore malformed chunk cleanly.
        }
      }

      final cb = NativeCallable<_PlTokenCbNative>.isolateLocal(onToken);
      var rc = -1;
      var finalStr = '';
      try {
        rc = generate(handle, promptPtr, maxTokens, cancelPtr, cb.nativeFunction, nullptr, outBuf.cast<Utf8>(), outCap);
        if (rc > 0) {
          final safeLen = rc < outCap ? rc : outCap - 1;
          finalStr = utf8.decode(outBuf.asTypedList(safeLen), allowMalformed: true);
        }
      } finally {
        cb.close();
        calloc
          ..free(promptPtr)
          ..free(outBuf);
      }
      sw.stop();
      reply.send({
        'type': 'done',
        'reqId': reqId,
        'rc': rc,
        'text': finalStr,
        'ttftMs': ttftMs,
        'totalMs': sw.elapsedMilliseconds,
      });
    }
  });

  try {
    final lib = DynamicLibrary.open('libpurelive_llama.so');
    final initFn = lib.lookupFunction<_PlInitNative, _PlInitDart>('pl_llama_init');
    generateFn = lib.lookupFunction<_PlGenerateNative, _PlGenerateDart>('pl_llama_generate_stream');
    resetCacheFn = lib.lookupFunction<_PlResetCacheNative, _PlResetCacheDart>('pl_llama_reset_cache');
    freeFn = lib.lookupFunction<_PlFreeNative, _PlFreeDart>('pl_llama_free');

    final pathPtr = (init['modelPath']! as String).toNativeUtf8();
    final errBuf = calloc<Uint8>(256);
    try {
      handle = initFn(pathPtr, init['threads']! as int, init['nCtx']! as int, errBuf.cast<Utf8>(), 256);
      if (handle == nullptr) {
        final msg = errBuf.cast<Utf8>().toDartString();
        reply.send({'type': 'init_error', 'message': msg.isEmpty ? 'pl_llama_init returned NULL' : msg});
        cleanup();
        return;
      }
      if (nativeHandleState != nullptr) nativeHandleState[0] = handle.address;
    } finally {
      calloc
        ..free(pathPtr)
        ..free(errBuf);
    }
    if (disposed) {
      cleanup();
      return;
    }
    reply.send({'type': 'ready'});
  } on Object catch (e) {
    reply.send({'type': 'init_error', 'message': '加载 libpurelive_llama.so 失败：$e'});
    cleanup();
  }
}
