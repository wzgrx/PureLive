import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/offline_hymt_cpu_guard.dart';
import 'package:pure_live/platform/offline_hymt_scheduler.dart';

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

typedef _PlGenerateExNative = Int32 Function(
  Pointer<Void> handle,
  Pointer<Utf8> promptUtf8,
  Int32 maxTokens,
  Pointer<Int32> cancelFlag,
  Pointer<NativeFunction<_PlTokenCbNative>> tokenCb,
  Pointer<Void> userData,
  Pointer<Utf8> outBuf,
  Int32 outBufLen,
  Int32 stopOnDoubleNewline,
  Pointer<Int32> finishReason,
);
typedef _PlGenerateExDart = int Function(
  Pointer<Void> handle,
  Pointer<Utf8> promptUtf8,
  int maxTokens,
  Pointer<Int32> cancelFlag,
  Pointer<NativeFunction<_PlTokenCbNative>> tokenCb,
  Pointer<Void> userData,
  Pointer<Utf8> outBuf,
  int outBufLen,
  int stopOnDoubleNewline,
  Pointer<Int32> finishReason,
);

typedef _PlResetCacheNative = Void Function(Pointer<Void> handle);
typedef _PlResetCacheDart = void Function(Pointer<Void> handle);

typedef _PlSetShutdownNative = Void Function();
typedef _PlSetShutdownDart = void Function();

typedef _PlFreeNative = Void Function(Pointer<Void> handle);
typedef _PlFreeDart = void Function(Pointer<Void> handle);

/// Resident on-device `Tencent Hy-MT3 1.8B Q4_K_M` neural translation engine
/// backed by `libpurelive_llama.so` running in a dedicated background [Isolate].
///
/// Guarantees:
/// - Serialized load/unload lifecycle with monotonic worker generation fencing
///   so concurrent callers can never orphan isolates or let stale callbacks mutate active state.
/// - Zero use-after-free on `cancelFlagPtr`: native flag pointers are freed ONLY after
///   the worker reports `done` for that request OR the isolate's OS-confirmed `onExit` fires.
/// - Strictly honors `OfflineGuardrailSpec.maxSharedThreads` (`<= 2` threads).
final class OfflineHyMtEngine {
  /// Creates an idle Hy-MT3 1.8B engine manager. Call [ensureLoaded] to initialize.
  new() : _workerEntry = _hyMtWorkerEntry {
    _activeInstances.add(this);
  }

  /// Uses a substitute isolate entry point for tests without a native library.
  @visibleForTesting
  new forTesting(this._workerEntry) {
    _activeInstances.add(this);
  }

  final void Function(Map<String, Object?>) _workerEntry;
  static final Set<OfflineHyMtEngine> _activeInstances = {};
  static DynamicLibrary? _loadedNativeLib;

  /// Cancels any active native generations and cleanly tears down all resident
  /// Hy-MT3 1.8B worker isolates before desktop window/VM shutdown so no FFI token
  /// callback can ever fire after Dart VM shutdown (`GetFfiCallbackMetadata`).
  static Future<void> disposeAllActive() async {
    final instances = List<OfflineHyMtEngine>.of(_activeInstances);
    final hasActiveWorker = instances.any((inst) => inst._isolate != null || inst._nativeHandleState != null);
    if (hasActiveWorker || _loadedNativeLib != null) {
      _signalNativeShutdownBestEffort();
    }
    for (final inst in instances) {
      final active = inst._activeJob;
      if (active != null && !active.nativeFreed) {
        active.cancelFlagPtr.value = 1;
      }
    }
    await Future.wait([for (final inst in instances) inst.dispose().catchError((Object _) {})]);
  }

  static void _signalNativeShutdownBestEffort() {
    if (!_isSupportedPlatform) return;
    try {
      // Reuse the cached handle or resolve strictly from the app binary dir (never CWD).
      final lib = _loadedNativeLib ?? _openNativeLibrary();
      final fn = lib.lookupFunction<_PlSetShutdownNative, _PlSetShutdownDart>('pl_llama_set_shutdown');
      fn();
    } on Object {
      // Compatible with older native binaries that do not export pl_llama_set_shutdown yet.
    }
  }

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
  Future<void>? _disposeFuture;
  Completer<bool>? _disposedAck;
  Completer<void>? _exitedAck;

  final _lifecycle = HyMtLifecycle();
  String? _loadedModelId;
  int _modelGen = 0;
  int? _loadedThreads;
  int? _loadedNCtx;
  OfflineHyMtFinishReason? _lastFinishReason;

  /// Model identifier used for prompt selection.
  String? get loadedModelId => isReady ? _loadedModelId : null;

  /// Cache identity even when the model has no explicit ID.
  String? get cacheModelKey => isReady ? hyMtCacheModelKey(_loadedModelId, _loadedModelPath) : null;

  /// Changes on intentional model transitions so unexpected exits can still report failures.
  int get modelGeneration => _modelGen;

  /// Effective worker thread count.
  int? get loadedThreads => isReady ? _loadedThreads : null;

  /// Effective context window.
  int? get loadedNCtx => isReady ? _loadedNCtx : null;

  /// Native finish reason if supported by the library.
  OfflineHyMtFinishReason? get lastFinishReason => _lastFinishReason;

  int _reqSeq = 0;
  final _queue = OfflineHyMtLaneQueue<PendingHyMtJob>();
  PendingHyMtJob? _activeJob;
  int? _lastTtftMs;
  int? _lastTotalMs;

  /// Whether the resident Hy-MT3 1.8B model is loaded and ready for inference.
  bool get isReady => _ready && !_disposed && _workerPort != null;

  /// Whether a model load is currently in progress.
  bool get isLoading => _loading;

  /// Absolute path of the currently loaded `.gguf` file, if any.
  String? get loadedModelPath => _loadedModelPath;

  /// Most recent Hy-MT3 1.8B time-to-first-token in milliseconds.
  int? get lastTtftMs => _lastTtftMs;

  /// Most recent Hy-MT3 1.8B full-sentence inference time in milliseconds.
  int? get lastTotalMs => _lastTotalMs;

  /// Whether another request is currently occupying the worker isolate.
  bool get isBusy => _activeJob != null || _queue.isNotEmpty;

  /// Whether ordinary chat should yield to queued work or an active caption.
  bool get hasPendingUrgentWork => _queue.hasPendingUrgentWork || _activeJob?.lane == OfflineHyMtLane.speechFinal;

  static bool get _isSupportedPlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.windows;

  static DynamicLibrary _openNativeLibrary() {
    ensureNativeLlamaCpuSupported();
    final cached = _loadedNativeLib;
    if (cached != null) return cached;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;
    // On Windows, resolve strictly from the application directory (never bare
    // DLL names that allow current-working-directory DLL planting).
    final candidates = Platform.isWindows
        ? <String>['$exeDir${sep}purelive_llama.dll']
        : Platform.isLinux
        ? <String>['$exeDir${sep}lib${sep}libpurelive_llama.so', '$exeDir${sep}libpurelive_llama.so']
        : const <String>['libpurelive_llama.so'];
    Object? lastError;
    for (final path in candidates) {
      try {
        final lib = DynamicLibrary.open(path);
        _loadedNativeLib = lib;
        return lib;
      } on Object catch (e) {
        lastError = e;
      }
    }
    throw StateError('Unable to load purelive_llama native library: $lastError');
  }

  /// Loads [modelPath] into the background worker isolate (no-op if already loaded).
  /// Defaults to one thread on Android and two or four on desktop to limit contention with ASR and video decoding.
  Future<bool> ensureLoaded(String modelPath, {String? modelId, int? threads, int nCtx = 1024}) {
    final defaultDesktopThreads = Platform.numberOfProcessors >= 8 ? 4 : 2;
    final resolvedThreads = threads ?? (defaultTargetPlatform == TargetPlatform.android ? 1 : defaultDesktopThreads);
    return _lifecycle.run(
      () => _ensureLoadedSerialized(modelPath, modelId: modelId, threads: resolvedThreads, nCtx: nCtx),
    );
  }

  Future<bool> _ensureLoadedSerialized(
    String modelPath, {
    required String? modelId,
    required int threads,
    required int nCtx,
  }) async {
    if (_disposed || !_isSupportedPlatform) return false;
    final trimmed = modelPath.trim();
    if (trimmed.isEmpty || !File(trimmed).existsSync()) return false;
    final maxAllowedThreads = defaultTargetPlatform == TargetPlatform.android
        ? OfflineGuardrailSpec.maxSharedThreads
        : (Platform.numberOfProcessors ~/ 2).clamp(4, 8);
    final safeThreads = threads.clamp(1, maxAllowedThreads);
    final safeNCtx = nCtx.clamp(512, 2048);
    if (_ready &&
        _loadedModelPath == trimmed &&
        _loadedThreads == safeThreads &&
        _loadedNCtx == safeNCtx &&
        _workerPort != null) {
      if (_loadedModelId != modelId) {
        _loadedModelId = modelId;
        _modelGen++;
      }
      return true;
    }

    await _unloadSerialized();
    if (_disposed) return false;

    final gen = ++_workerGen;
    _modelGen++;
    _loading = true;
    _loadedModelPath = trimmed;
    _loadedModelId = modelId;
    _loadedThreads = safeThreads;
    _loadedNCtx = safeNCtx;
    final nativeHandleState = _nativeHandleState = calloc<Int64>(2);
    final loadCompleter = Completer<bool>();
    final disposedAck = _disposedAck = Completer<bool>();
    final exitedAck = _exitedAck = Completer<void>();
    final rx = _rx = ReceivePort();
    final exitPort = _exitPort = ReceivePort()
      ..listen((_) {
        if (!exitedAck.isCompleted) exitedAck.complete();
        if (!disposedAck.isCompleted) disposedAck.complete(false);
        _handleWorkerExited(gen, 'Hy-MT3 推理进程已退出');
        if (!loadCompleter.isCompleted) loadCompleter.complete(false);
      });
    final errPort = _errPort = ReceivePort()
      ..listen((err) {
        debugPrint('OfflineHyMtEngine isolate error: $err');
        if (gen == _workerGen) {
          _ready = _loading = false;
          final active = _activeJob;
          if (active != null) active.close(errorMessage: 'Hy-MT3 后台推理异常：$err');
          _drainQueued('Hy-MT3 后台推理异常：$err');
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
            final raw = (msg['text'] as String?) ?? '';
            final text = job.cleanSingleOutput ? HyMtPromptBuilder.cleanOutput(raw) : raw.trim();
            final code = msg['finishReason'] as int?;
            final reason = code == null ? null : OfflineHyMtFinishReason.values.elementAtOrNull(code);
            _lastFinishReason = reason;
            final ttft = msg['ttftMs'] as int?;
            final total = msg['totalMs'] as int?;
            if (ttft != null && ttft >= 0) _lastTtftMs = ttft;
            if (total != null && total >= 0) _lastTotalMs = total;
            debugPrint('OfflineHyMtEngine done rc=$rc ttft=${ttft}ms total=${total}ms len=${text.length}');
            final cancelled =
                rc == -2 || reason == OfflineHyMtFinishReason.cancelled || (job.cancelToken?.isCancelled ?? false);
            final errorMessage = cancelled ? null : hyMtFinishReasonError(reason, rc);
            job
              ..close(
                result: !cancelled && errorMessage == null && rc >= 0 && text.isNotEmpty ? text : null,
                cancelled: cancelled,
                errorMessage: errorMessage,
              )
              ..freeNative();
            _pumpNextJob();
          }
      }
    });

    try {
      _isolate = await Isolate.spawn(
        _workerEntry,
        {
          'replyPort': rx.sendPort,
          'modelPath': trimmed,
          'threads': safeThreads,
          'nCtx': safeNCtx,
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

  /// Streams a single Hy-MT3 1.8B translation using the resident worker isolate.
  ///
  /// Explicit [lane] overrides the legacy speech/chat [priority] flag.
  Stream<TranslationEvent> translatePrompt({
    required String requestId,
    required String itemId,
    required String prompt,
    int maxTokens = 144,
    bool priority = true,
    OfflineHyMtLane? lane,
    bool stopOnDoubleNewline = true,
    bool cleanSingleOutput = true,
    TranslationCancelToken? cancelToken,
  }) {
    final controller = StreamController<TranslationEvent>();
    if (!isReady) {
      controller.add(
        TranslationFailure(
          requestId: requestId,
          error: const TranslationError(TranslationErrorKind.modelUnavailable, 'Hy-MT3 离线模型尚未就绪'),
        ),
      );
      unawaited(controller.close());
      return controller.stream;
    }
    if (cancelToken?.isCancelled ?? false) {
      unawaited(controller.close());
      return controller.stream;
    }

    final resolvedLane = lane ?? (priority ? OfflineHyMtLane.speechFinal : OfflineHyMtLane.chat);
    final cancelPtr = calloc<Int32>()..value = 0;
    final job = PendingHyMtJob(
      reqId: ++_reqSeq,
      lane: resolvedLane,
      requestId: requestId,
      itemId: itemId,
      prompt: prompt,
      maxTokens: maxTokens.clamp(16, 320),
      stopOnDoubleNewline: stopOnDoubleNewline,
      cleanSingleOutput: cleanSingleOutput,
      cancelFlagPtr: cancelPtr,
      controller: controller,
      cancelToken: cancelToken,
    );

    void onCancel() {
      job.cancel();
      if (_queue.remove(job)) job.freeNative();
    }

    job.cancelListener = onCancel;
    cancelToken?.addListener(onCancel);
    controller.onCancel = onCancel;
    _queue.enqueue(resolvedLane, job)?.retire();
    final active = _activeJob;
    if (resolvedLane == OfflineHyMtLane.speechFinal && active != null && active.lane == OfflineHyMtLane.chat) {
      active.cancel();
    }

    _pumpNextJob();
    return controller.stream;
  }

  void _pumpNextJob() {
    if (_disposed || !_ready || _workerPort == null || _activeJob != null) return;
    while (_queue.isNotEmpty) {
      final next = _queue.takeNext()!;
      if (next.streamClosed || (next.cancelToken?.isCancelled ?? false)) {
        next.retire();
        continue;
      }
      _activeJob = next;
      _workerPort!.send({
        'cmd': 'generate',
        'reqId': next.reqId,
        'prompt': next.prompt,
        'maxTokens': next.maxTokens,
        'stopOnDoubleNewline': next.stopOnDoubleNewline,
        'cancelFlagAddr': next.cancelFlagPtr.address,
      });
      return;
    }
  }

  void _handleWorkerExited(int gen, String reason) {
    if (gen != _workerGen) return;
    _loading = _ready = false;
    _workerPort = null;
    _isolate = null;
    final active = _activeJob;
    _activeJob = null;
    active?.retire(reason);
    _drainQueued(reason);
  }

  void _drainQueued([String? reason]) {
    while (_queue.isNotEmpty) {
      _queue.takeNext()!.retire(reason);
    }
  }

  /// Unloads the resident model and terminates the worker isolate cleanly.
  Future<void> unload() => _lifecycle.run(_unloadSerialized);

  Future<void> _unloadSerialized() async {
    _workerGen++;
    _modelGen++;
    _loading = _ready = false;
    _loadedModelId = null;
    _loadedModelPath = null;
    _lastFinishReason = null;
    _drainQueued();

    // Signal cooperative cancel to active native job and close its Dart stream,
    // retaining `cancelFlagPtr` strictly until worker `done` or OS-confirmed `onExit`.
    final active = _activeJob;
    _activeJob = null;
    if (active != null) {
      if (!active.nativeFreed) active.cancelFlagPtr.value = 1;
      active.close(cancelled: true);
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
      if (active != null) active.freeNative();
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
    if (handleAddr == 0 || !_isSupportedPlatform) return;
    try {
      final lib = _openNativeLibrary();
      final freeFn = lib.lookupFunction<_PlFreeNative, _PlFreeDart>('pl_llama_free');
      freeFn(Pointer<Void>.fromAddress(handleAddr));
    } on Object {
      // Best-effort fallback release after forced isolate termination.
    }
  }

  /// Permanently disposes this engine.
  Future<void> dispose() {
    _disposed = true;
    return _disposeFuture ??= unload().whenComplete(() {
      _activeInstances.remove(this);
    });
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
  _PlGenerateExDart? generateExFn;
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
      final generateEx = generateExFn;
      if (handle == nullptr || (generate == null && generateEx == null)) {
        reply.send({'type': 'done', 'reqId': reqId, 'rc': -1, 'finishReason': OfflineHyMtFinishReason.error.index});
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
      final finishReasonPtr = calloc<Int32>();
      int? finishReason;
      var rc = -1;
      var finalStr = '';
      try {
        if (generateEx != null) {
          rc = generateEx(
            handle,
            promptPtr,
            maxTokens,
            cancelPtr,
            cb.nativeFunction,
            nullptr,
            outBuf.cast<Utf8>(),
            outCap,
            msg['stopOnDoubleNewline'] == true ? 1 : 0,
            finishReasonPtr,
          );
          finishReason = finishReasonPtr.value;
        } else {
          rc = generate!(
            handle,
            promptPtr,
            maxTokens,
            cancelPtr,
            cb.nativeFunction,
            nullptr,
            outBuf.cast<Utf8>(),
            outCap,
          );
        }
        if (rc > 0) {
          final safeLen = rc < outCap ? rc : outCap - 1;
          finalStr = utf8.decode(outBuf.asTypedList(safeLen), allowMalformed: true);
        }
      } finally {
        cb.close();
        calloc
          ..free(finishReasonPtr)
          ..free(promptPtr)
          ..free(outBuf);
      }
      sw.stop();
      reply.send({
        'type': 'done',
        'reqId': reqId,
        'rc': rc,
        'finishReason': finishReason,
        'text': finalStr,
        'ttftMs': ttftMs,
        'totalMs': sw.elapsedMilliseconds,
      });
    }
  });

  try {
    final lib = OfflineHyMtEngine._openNativeLibrary();
    final initFn = lib.lookupFunction<_PlInitNative, _PlInitDart>('pl_llama_init');
    if (lib.providesSymbol('pl_llama_generate_stream_ex')) {
      generateExFn = lib.lookupFunction<_PlGenerateExNative, _PlGenerateExDart>('pl_llama_generate_stream_ex');
    } else {
      generateFn = lib.lookupFunction<_PlGenerateNative, _PlGenerateDart>('pl_llama_generate_stream');
    }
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
