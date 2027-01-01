import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:live_translate/live_translate.dart';

/// Uses the model ID when available, otherwise identifies the loaded GGUF by its canonical path.
String hyMtCacheModelKey(String? modelId, String? modelPath) {
  final id = modelId?.trim() ?? '';
  if (id.isNotEmpty) return id;

  final path = modelPath?.trim() ?? '';
  if (path.isEmpty) return '';
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return Uri.file(path).normalizePath().toFilePath();
  }
}

/// In descending dispatch priority.
enum OfflineHyMtLane {
  /// Committed captions.
  speechFinal,

  /// Paid messages.
  superChat,

  /// Ordinary danmaku.
  chat,
}

/// Indices match pl_llama_finish_reason in purelive_llama.h.
enum OfflineHyMtFinishReason {
  /// End of generation.
  stop,

  /// Token budget exhausted.
  length,

  /// Native output buffer filled.
  bufferClipped,

  /// Cooperative cancellation.
  cancelled,

  /// Generation failed.
  error,
}

/// Rejects incomplete native output even when generation returned text.
String? hyMtFinishReasonError(OfflineHyMtFinishReason? reason, int rc) {
  if (reason == OfflineHyMtFinishReason.bufferClipped) return 'HY-MT output clipped by the native buffer';
  if (reason == OfflineHyMtFinishReason.length) return 'HY-MT output truncated at the token limit';
  if (reason == OfflineHyMtFinishReason.error || (rc < 0 && rc != -2)) {
    return 'HY-MT generation failed (rc=$rc)';
  }
  return null;
}

/// Independent FIFO queues for jobs that have not yet reached the worker.
final class OfflineHyMtLaneQueue<T extends Object> {
  final Map<OfflineHyMtLane, Queue<T>> _lanes = {for (final lane in OfflineHyMtLane.values) lane: Queue<T>()};

  /// Whether any lane has work.
  bool get isNotEmpty => _lanes.values.any((q) => q.isNotEmpty);

  /// Whether captions or paid messages are waiting for the worker.
  bool get hasPendingUrgentWork =>
      _lanes[OfflineHyMtLane.speechFinal]!.isNotEmpty || _lanes[OfflineHyMtLane.superChat]!.isNotEmpty;

  /// Enqueues a job and returns the oldest job displaced in the same lane.
  T? enqueue(OfflineHyMtLane lane, T job) {
    final capacity = switch (lane) {
      OfflineHyMtLane.superChat => 8,
      OfflineHyMtLane.speechFinal => 2,
      OfflineHyMtLane.chat => 6,
    };
    final queue = _lanes[lane]!..addLast(job);
    return queue.length > capacity ? queue.removeFirst() : null;
  }

  /// Removes a cancelled job.
  bool remove(T job) => _lanes.values.any((q) => q.remove(job));

  /// Dequeues the highest priority waiting job.
  T? takeNext() {
    for (final queue in _lanes.values) {
      if (queue.isNotEmpty) return queue.removeFirst();
    }
    return null;
  }
}

/// Serializes worker load, unload and disposal across concurrent callers.
final class HyMtLifecycle {
  final Queue<Future<void> Function()> _lifecycleQueue = Queue();
  bool _lifecycleDraining = false;

  /// Runs one lifecycle operation after its predecessors finish.
  Future<T> run<T>(Future<T> Function() action) {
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
}

/// A queued or running generation and its cancellation resources.
final class PendingHyMtJob {
  /// Creates an unstarted job.
  new({
    required this.reqId,
    required this.requestId,
    required this.itemId,
    required this.prompt,
    required this.maxTokens,
    required this.stopOnDoubleNewline,
    required this.cleanSingleOutput,
    required this.cancelFlagPtr,
    required this.controller,
    this.lane = OfflineHyMtLane.speechFinal,
    this.cancelToken,
  });

  /// Dispatch priority for this generation.
  final OfflineHyMtLane lane;

  /// Worker sequence number.
  final int reqId;

  /// Batch identifier.
  final String requestId;

  /// Item identifier.
  final String itemId;

  /// Formatted input.
  final String prompt;

  /// Generation limit.
  final int maxTokens;

  /// Whether to stop on blank lines.
  final bool stopOnDoubleNewline;

  /// Whether to strip single-output markers.
  final bool cleanSingleOutput;

  /// Shared cancellation flag.
  final Pointer<Int32> cancelFlagPtr;

  /// Receives partial and terminal events.
  final StreamController<TranslationEvent> controller;

  /// Caller cancellation signal.
  final TranslationCancelToken? cancelToken;

  /// Listener removed on close.
  void Function()? cancelListener;

  /// Whether the stream has terminated.
  bool streamClosed = false;

  /// Whether the worker has released the flag.
  bool nativeFreed = false;

  /// Signals cancellation without freeing a flag the worker may still read.
  void cancel() {
    if (streamClosed) return;
    if (!nativeFreed) cancelFlagPtr.value = 1;
    close(cancelled: true);
  }

  /// Completes with a result, protocol failure or silent cancellation.
  void close({String? result, bool cancelled = false, String? errorMessage}) {
    if (streamClosed) return;
    streamClosed = true;
    final listener = cancelListener;
    if (listener != null) {
      cancelToken?.removeListener(listener);
      cancelListener = null;
    }
    if (!controller.isClosed) {
      if (!cancelled) {
        if (result != null && result.isNotEmpty) {
          controller.add(TranslationResult(requestId: requestId, itemId: itemId, translatedText: result));
        } else {
          controller.add(
            TranslationFailure(
              requestId: requestId,
              error: TranslationError(TranslationErrorKind.protocol, errorMessage ?? 'Hy-MT3 返回空译文'),
            ),
          );
        }
      }
      unawaited(controller.close());
    }
  }

  /// Retires an unstarted job or a job whose worker has exited.
  void retire([String? reason]) {
    close(cancelled: reason == null, errorMessage: reason);
    freeNative();
  }

  /// Releases the flag once the worker can no longer access it.
  void freeNative() {
    if (nativeFreed) return;
    nativeFreed = true;
    calloc.free(cancelFlagPtr);
  }
}
