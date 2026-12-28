import 'dart:async';
import 'dart:collection';

import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/provider_contracts.dart';

/// Bounded serial audio sender guaranteeing strictly ordered `send()` / `finishInput()`
/// bounded by both duration (`<= 10s`) and bytes (`<= 512 KiB`), propagating upstream
/// pause/resume backpressure and never dropping the trailing EOF/final-utterance barrier.
final class SerialAudioSender {
  /// Creates a bounded serial audio sender for [session].
  new({
    required this.session,
    required this.onFrameDispatched,
    required this.onDropGap,
    required this.onError,
    this.onBackpressureChanged,
  });

  /// Maximum queued audio duration in microseconds (10 seconds).
  static const int maxDurationUs = 10000000;

  /// Maximum queued audio payload bytes (512 KiB).
  static const int maxBytes = 512 * 1024;
  static const int _highWaterDurationUs = 8000000;
  static const int _lowWaterDurationUs = 5000000;
  static const int _highWaterBytes = 400 * 1024;
  static const int _lowWaterBytes = 256 * 1024;

  /// Maximum retained pending `finishInput` control barriers.
  static const int maxPendingControlTasks = 4;

  /// Target speech session receiving frames and commit barriers.
  final SpeechSession session;

  /// Invoked after each frame finishes dispatching to [session].
  final void Function(TimedAudioFrame frame) onFrameDispatched;

  /// Invoked when overflow evicts oldest frames.
  final void Function(int droppedFrames) onDropGap;

  /// Invoked when `session.send` or `session.finishInput` throws.
  final void Function(Object error) onError;

  /// Invoked when high/low water backpressure state changes.
  final void Function(bool paused)? onBackpressureChanged;

  final Queue<_AudioSendTask> _queue = Queue();
  int _queuedDurationUs = 0;
  int _queuedBytes = 0;
  int _pendingControlTasks = 0;
  bool _backpressured = false;
  bool _draining = false;
  bool _closed = false;

  void _updateBackpressure() {
    if (_closed) return;
    if (!_backpressured && (_queuedDurationUs >= _highWaterDurationUs || _queuedBytes >= _highWaterBytes)) {
      _backpressured = true;
      onBackpressureChanged?.call(true);
    } else if (_backpressured && _queuedDurationUs <= _lowWaterDurationUs && _queuedBytes <= _lowWaterBytes) {
      _backpressured = false;
      onBackpressureChanged?.call(false);
    }
  }

  /// Enqueues [frame], evicting oldest audio frames (never control barriers) if needed.
  void enqueueFrame(TimedAudioFrame frame) {
    if (_closed) return;
    final frameBytes = frame.data.length;
    final frameDurUs = frame.durationUs > 0 ? frame.durationUs : 0;

    var dropped = 0;
    while (_queue.isNotEmpty &&
        (_queuedDurationUs + frameDurUs > maxDurationUs || _queuedBytes + frameBytes > maxBytes)) {
      _AudioSendTask? oldestFrame;
      for (final t in _queue) {
        if (t.frame != null) {
          oldestFrame = t;
          break;
        }
      }
      if (oldestFrame == null) break;
      _queue.remove(oldestFrame);
      _queuedDurationUs -= oldestFrame.frame!.durationUs > 0 ? oldestFrame.frame!.durationUs : 0;
      _queuedBytes -= oldestFrame.frame!.data.length;
      dropped++;
    }
    if (dropped > 0) onDropGap(dropped);

    _queue.add(_AudioSendTask.frame(frame));
    _queuedDurationUs += frameDurUs;
    _queuedBytes += frameBytes;
    _updateBackpressure();
    _pump();
  }

  /// Enqueues an ordered stream reset barrier on [ResettableSpeechSession] instances.
  Future<void> enqueueReset() {
    if (_closed) return Future.value();
    if (_queue.isNotEmpty && _queue.last.kind == _AudioSendTaskKind.reset) {
      return _queue.last.done!.future;
    }
    final done = Completer<void>();
    _queue.add(_AudioSendTask.reset(done));
    _pendingControlTasks++;
    _pump();
    return done.future;
  }

  /// Coalesces consecutive trailing `finishInput` barriers; always preserves the trailing barrier.
  Future<void> enqueueFinishInput() {
    if (_closed) return Future.value();
    if (_queue.isNotEmpty && _queue.last.kind == _AudioSendTaskKind.finish) {
      return _queue.last.done!.future;
    }
    while (_pendingControlTasks >= maxPendingControlTasks) {
      _AudioSendTask? oldestBarrier;
      for (final t in _queue) {
        if (t.kind != _AudioSendTaskKind.frame) {
          oldestBarrier = t;
          break;
        }
      }
      if (oldestBarrier == null) break;
      _queue.remove(oldestBarrier);
      _pendingControlTasks--;
      if (oldestBarrier.done != null && !oldestBarrier.done!.isCompleted) {
        oldestBarrier.done!.complete();
      }
    }
    final done = Completer<void>();
    _queue.add(_AudioSendTask.finish(done));
    _pendingControlTasks++;
    _pump();
    return done.future;
  }

  /// Closes the queue and completes all pending barrier futures immediately.
  void close() {
    _closed = true;
    _queuedDurationUs = 0;
    _queuedBytes = 0;
    _pendingControlTasks = 0;
    if (_backpressured) {
      _backpressured = false;
      onBackpressureChanged?.call(false);
    }
    while (_queue.isNotEmpty) {
      final task = _queue.removeFirst();
      if (task.done != null && !task.done!.isCompleted) {
        task.done!.complete();
      }
    }
  }

  void _pump() {
    if (_draining || _closed) return;
    _draining = true;
    unawaited(_drainLoop());
  }

  Future<void> _drainLoop() async {
    try {
      while (!_closed && _queue.isNotEmpty) {
        final task = _queue.removeFirst();
        if (task.frame != null) {
          _queuedDurationUs -= task.frame!.durationUs > 0 ? task.frame!.durationUs : 0;
          _queuedBytes -= task.frame!.data.length;
          _updateBackpressure();
        } else if (_pendingControlTasks > 0) {
          _pendingControlTasks--;
        }
        try {
          switch (task.kind) {
            case _AudioSendTaskKind.frame:
              await session.send(task.frame!);
              onFrameDispatched(task.frame!);
            case _AudioSendTaskKind.reset:
              if (session is ResettableSpeechSession) {
                await (session as ResettableSpeechSession).reset();
              }
            case _AudioSendTaskKind.finish:
              await session.finishInput();
          }
        } on Object catch (e) {
          if (!_closed) onError(e);
        } finally {
          if (task.done != null && !task.done!.isCompleted) {
            task.done!.complete();
          }
        }
      }
    } finally {
      _draining = false;
      if (!_closed && _queue.isNotEmpty) _pump();
    }
  }
}

enum _AudioSendTaskKind { frame, reset, finish }

final class _AudioSendTask {
  const new frame(this.frame) : kind = _AudioSendTaskKind.frame, done = null;
  const new reset(this.done) : kind = _AudioSendTaskKind.reset, frame = null;
  const new finish(this.done) : kind = _AudioSendTaskKind.finish, frame = null;
  final _AudioSendTaskKind kind;
  final TimedAudioFrame? frame;
  final Completer<void>? done;
}
