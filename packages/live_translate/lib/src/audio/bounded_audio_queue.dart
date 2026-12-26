import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Optional decoder/resampler callback turning compressed FLV/HLS audio into PCM.
typedef AudioPayloadDecoder = Uint8List? Function(Uint8List encoded, AudioFormat inputFormat, AudioFormat targetFormat);

/// Authoritative single bounded audio queue protecting playback from downstream
/// ASR/network stalls.
///
/// `_frames` is the sole authoritative buffer (`<= maxDurationUs` and `<= maxBytes`).
/// Delivery uses a synchronous single-subscription stream that drains `_frames`
/// strictly on demand, coalesces contiguous [AudioGap] events, and prevents
/// unbounded Dart StreamController backlog.
final class BoundedAudioQueue {
  /// Creates a bounded audio queue.
  new({
    this.maxDurationUs = defaultMaxDurationUs,
    this.maxBytes = defaultMaxBytes,
    void Function()? onListen,
    void Function()? onCancel,
    this._onFrameDelivered,
  }) : _onListenCallback = onListen,
       _onCancelCallback = onCancel {
    if (maxDurationUs <= 0) {
      throw ArgumentError.value(maxDurationUs, 'maxDurationUs', 'must be > 0');
    }
    if (maxBytes <= 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must be > 0');
    }
    _events = _createController();
  }

  /// Default queue time budget (3 seconds).
  static const int defaultMaxDurationUs = 3000000;

  /// Default queue byte budget (256 KiB).
  static const int defaultMaxBytes = 256 * 1024;
  static const int _maxDiagnosticHistory = 64;

  /// Maximum buffered audio duration in microseconds.
  final int maxDurationUs;

  /// Maximum buffered audio bytes.
  final int maxBytes;
  final void Function()? _onListenCallback;
  final void Function()? _onCancelCallback;
  final void Function(TimedAudioFrame frame)? _onFrameDelivered;

  late StreamController<AudioEvent> _events;
  final Queue<TimedAudioFrame> _frames = Queue<TimedAudioFrame>();
  final Queue<AudioEvent> _pendingControl = Queue<AudioEvent>();
  final Queue<AudioEvent> _diagnosticHistory = Queue<AudioEvent>();

  int _bufferedBytes = 0;
  int _bufferedDurationUs = 0;
  int _droppedFramesTotal = 0;
  int _gapCount = 0;
  bool _pumpScheduled = false;
  bool _pumping = false;
  bool _endPending = false;
  AudioSourceEnded? _pendingEndEvent;
  Completer<void>? _closeCompleter;
  bool _closed = false;

  /// Currently queued audio payload bytes.
  int get bufferedBytes => _bufferedBytes;

  /// Currently queued audio duration in microseconds.
  int get bufferedDurationUs => _bufferedDurationUs;

  /// Number of buffered frames waiting in the queue.
  int get length => _frames.length;

  /// Whether no frames are currently buffered.
  bool get isEmpty => _frames.isEmpty;

  /// Cumulative frames dropped due to overflow or single-frame oversizing.
  int get droppedFramesTotal => _droppedFramesTotal;

  /// Total gaps recorded by this queue.
  int get gapCount => _gapCount;

  /// Whether this queue has been permanently closed.
  bool get isClosed => _closed;

  /// Whether a live unpaused consumer is currently draining events.
  bool get hasActiveConsumer => _events.hasListener && !_events.isPaused;

  /// Single-subscription event stream driven strictly by downstream demand.
  Stream<AudioEvent> get events => _events.stream;

  /// Resets the delivery stream so a reusable [AudioSource] can be re-opened
  /// after an earlier consumer cancelled its subscription.
  Stream<AudioEvent> reopenStream({void Function()? onListen, void Function()? onResume, void Function()? onCancel}) {
    if (_closed) return const Stream<AudioEvent>.empty();
    final old = _events;
    _events = _createController(onListen: onListen, onResume: onResume, onCancel: onCancel);
    if (old.hasListener && !old.isClosed) {
      unawaited(old.close());
    }
    _endPending = false;
    _pendingEndEvent = null;
    return _events.stream;
  }

  StreamController<AudioEvent> _createController({
    void Function()? onListen,
    void Function()? onResume,
    void Function()? onCancel,
  }) {
    final listenCb = onListen ?? _onListenCallback;
    final cancelCb = onCancel ?? _onCancelCallback;
    return StreamController<AudioEvent>(
      sync: true,
      onListen: () {
        listenCb?.call();
        _schedulePump();
      },
      onResume: () {
        _schedulePump();
        onResume?.call();
      },
      onCancel: () {
        cancelCb?.call();
        if (_endPending && !_closed) {
          final endEvent = _pendingEndEvent ?? const AudioSourceEnded(epoch: TranslationEpoch(), reason: 'cancelled');
          unawaited(_finalizeClose(endEvent));
        }
      },
    );
  }

  /// Whether [frame] fits without evicting any buffered frame or exceeding limits.
  bool canAcceptWithoutDrop(TimedAudioFrame frame) {
    if (_closed || _endPending) return false;
    final frameBytes = frame.data.length;
    final frameDurationUs = math.max<int>(0, frame.durationUs);
    if (frameBytes > maxBytes || frameDurationUs > maxDurationUs) return false;
    return _bufferedBytes + frameBytes <= maxBytes && _bufferedDurationUs + frameDurationUs <= maxDurationUs;
  }

  /// Non-blocking offer called by playback/relay producers.
  bool tryOffer(TimedAudioFrame frame) {
    if (_closed || _endPending) return false;
    final frameBytes = frame.data.length;
    final frameDurationUs = math.max<int>(0, frame.durationUs);

    if (frameBytes > maxBytes || frameDurationUs > maxDurationUs) {
      _droppedFramesTotal++;
      _recordGap(
        AudioGap(
          epoch: frame.epoch,
          missedFromUs: frame.mediaStartUs,
          missedToUs: MediaTimeUs(frame.mediaStartUs.us + frameDurationUs),
          droppedFrames: 1,
          reason: 'frame_exceeds_queue_budget',
        ),
      );
      _schedulePump();
      return false;
    }

    var droppedCount = 0;
    MediaTimeUs? missedFromUs;
    MediaTimeUs? missedToUs;
    TranslationEpoch? droppedEpoch;

    while (_frames.isNotEmpty &&
        (_bufferedBytes + frameBytes > maxBytes || _bufferedDurationUs + frameDurationUs > maxDurationUs)) {
      final oldest = _frames.removeFirst();
      _bufferedBytes -= oldest.data.length;
      _bufferedDurationUs -= math.max<int>(0, oldest.durationUs);
      droppedCount++;
      _droppedFramesTotal++;
      droppedEpoch ??= oldest.epoch;
      missedFromUs ??= oldest.mediaStartUs;
      final endUs = oldest.mediaStartUs.us + math.max<int>(0, oldest.durationUs);
      if (missedToUs == null || endUs > missedToUs.us) {
        missedToUs = MediaTimeUs(endUs);
      }
    }

    if (droppedCount > 0 && missedFromUs != null && missedToUs != null) {
      _recordGap(
        AudioGap(
          epoch: droppedEpoch ?? frame.epoch,
          missedFromUs: missedFromUs,
          missedToUs: missedToUs,
          droppedFrames: droppedCount,
          reason: 'queue_overflow',
        ),
      );
    }

    _frames.addLast(frame);
    _bufferedBytes += frameBytes;
    _bufferedDurationUs += frameDurationUs;
    _schedulePump();
    return true;
  }

  /// Enqueues an explicit lightweight [AudioGap] (coalesced with adjacent same-reason gaps).
  void offerGap(AudioGap gap) {
    if (_closed) return;
    _recordGap(gap);
    _schedulePump();
  }

  /// Enqueues a lightweight [TimelineAnchor] update to downstream consumers.
  void offerAnchor(TimelineAnchor anchor) {
    if (_closed) return;
    final event = AudioAnchorEvent(anchor);
    _enqueueControl(event);
    _recordDiagnostic(event);
    _schedulePump();
  }

  /// Pulls the oldest buffered frame directly.
  TimedAudioFrame? takeNext() {
    if (_frames.isEmpty) return null;
    final frame = _frames.removeFirst();
    _bufferedBytes -= frame.data.length;
    _bufferedDurationUs -= math.max<int>(0, frame.durationUs);
    return frame;
  }

  /// Drains lightweight control diagnostic events (gaps/anchors only; never payload frames).
  List<AudioEvent> drainPendingEvents() {
    if (_diagnosticHistory.isEmpty) return const [];
    final out = List<AudioEvent>.of(_diagnosticHistory, growable: false);
    _diagnosticHistory.clear();
    return out;
  }

  /// Synchronously flushes any ready items to an active unpaused listener.
  void pumpNow() {
    _pumpScheduled = false;
    _pump();
  }

  /// Clears all buffered frames, control events, and diagnostic history.
  void clear() {
    _frames.clear();
    _pendingControl.clear();
    _diagnosticHistory.clear();
    _bufferedBytes = 0;
    _bufferedDurationUs = 0;
  }

  /// Closes the queue, optionally waiting for a paused listener to drain queued frames.
  Future<void> close({
    TranslationEpoch epoch = const TranslationEpoch(),
    String reason = 'closed',
    bool unexpected = false,
    bool flushQueued = false,
  }) async {
    if (_closed) return;
    final endEvent = AudioSourceEnded(epoch: epoch, reason: reason, unexpected: unexpected);
    if (flushQueued && _events.hasListener) {
      if (!_events.isPaused) _pump();
      if (_events.hasListener && _events.isPaused && (_frames.isNotEmpty || _pendingControl.isNotEmpty)) {
        _endPending = true;
        _pendingEndEvent = endEvent;
        _closeCompleter ??= Completer<void>();
        await _closeCompleter!.future;
        return;
      }
    }
    await _finalizeClose(endEvent);
  }

  Future<void> _finalizeClose(AudioSourceEnded endEvent) async {
    if (_closed) return;
    _closed = true;
    _endPending = false;
    _pendingEndEvent = null;
    clear();
    if (!_events.isClosed) {
      if (_events.hasListener) {
        _events.add(endEvent);
        await _events.close();
      } else {
        unawaited(_events.close());
      }
    }
    final completer = _closeCompleter;
    _closeCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  void _recordGap(AudioGap gap) {
    _gapCount++;
    if (_pendingControl.isNotEmpty && _pendingControl.last is AudioGap) {
      final prev = _pendingControl.last as AudioGap;
      if (prev.epoch == gap.epoch && prev.reason == gap.reason) {
        _pendingControl.removeLast();
        final merged = AudioGap(
          epoch: gap.epoch,
          missedFromUs: MediaTimeUs(math.min<int>(prev.missedFromUs.us, gap.missedFromUs.us)),
          missedToUs: MediaTimeUs(math.max<int>(prev.missedToUs.us, gap.missedToUs.us)),
          droppedFrames: prev.droppedFrames + gap.droppedFrames,
          reason: gap.reason,
        );
        _pendingControl.addLast(merged);
        _recordDiagnostic(merged);
        return;
      }
    }
    _enqueueControl(gap);
    _recordDiagnostic(gap);
  }

  void _enqueueControl(AudioEvent event) {
    if (_pendingControl.length >= _maxDiagnosticHistory) _pendingControl.removeFirst();
    _pendingControl.addLast(event);
  }

  void _recordDiagnostic(AudioEvent event) {
    if (_diagnosticHistory.length >= _maxDiagnosticHistory) _diagnosticHistory.removeFirst();
    _diagnosticHistory.addLast(event);
  }

  void _schedulePump() {
    if (_closed || _pumpScheduled || !_events.hasListener || _events.isPaused) return;
    _pumpScheduled = true;
    scheduleMicrotask(() {
      _pumpScheduled = false;
      _pump();
    });
  }

  void _pump() {
    if (_closed || _pumping || !_events.hasListener || _events.isPaused) return;
    _pumping = true;
    try {
      while (!_closed && _events.hasListener && !_events.isPaused) {
        if (_pendingControl.isNotEmpty) {
          _events.add(_pendingControl.removeFirst());
          continue;
        }
        if (_frames.isEmpty) break;
        final frame = takeNext()!;
        _onFrameDelivered?.call(frame);
        _events.add(AudioFrameEvent(frame));
      }
    } finally {
      _pumping = false;
    }
    if (_endPending && !_closed && !_events.isPaused && _frames.isEmpty && _pendingControl.isEmpty) {
      final endEvent = _pendingEndEvent ?? const AudioSourceEnded(epoch: TranslationEpoch(), reason: 'closed');
      unawaited(_finalizeClose(endEvent));
    }
  }
}
