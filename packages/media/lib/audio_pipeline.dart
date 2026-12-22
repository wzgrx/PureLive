import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';

/// Shared monotonic microsecond clock delegating to the contracts-level
/// [TranslationClock] singleton so media adapters and `TranslationSessionController`
/// share the exact same `Stopwatch` origin (P1-24).
final class TranslationMonotonicClock {
  TranslationMonotonicClock._();

  static int nowUs() => TranslationClock.nowUs();
}

/// Optional decoder/resampler callback turning compressed FLV/HLS audio into PCM.
typedef AudioPayloadDecoder = Uint8List? Function(
  Uint8List encoded,
  AudioFormat inputFormat,
  AudioFormat targetFormat,
);

/// Authoritative single bounded audio queue protecting playback from downstream
/// ASR/network stalls (P0-3, P2-11).
///
/// Key invariants:
/// - `_frames` is the **sole** authoritative buffer (<= `maxDurationUs` and <= `maxBytes`).
/// - Delivery uses a single-subscription stream that drains `_frames` ONLY when a
///   listener is attached and NOT paused (`!isPaused`).
/// - Healthy consumers pop frames immediately -> **0 false overflow gaps**.
/// - Paused consumers stop draining -> `_frames` caps strictly at budget, evicts
///   oldest **complete** frames, coalesces contiguous [AudioGap]s, and delivers
///   them cleanly on resume without unbounded Dart StreamController backlog.
/// - Diagnostic event history stores ONLY lightweight metadata (gaps/anchors),
///   NEVER audio payload copies, and is cleared on `clear()` / `close()`.
final class BoundedAudioQueue {
  BoundedAudioQueue({
    this.maxDurationUs = defaultMaxDurationUs,
    this.maxBytes = defaultMaxBytes,
    void Function()? onListen,
    void Function()? onCancel,
    void Function(TimedAudioFrame frame)? onFrameDelivered,
  }) : _onListenCallback = onListen,
       _onCancelCallback = onCancel,
       _onFrameDelivered = onFrameDelivered {
    if (maxDurationUs <= 0) {
      throw ArgumentError.value(maxDurationUs, 'maxDurationUs', 'must be > 0');
    }
    if (maxBytes <= 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must be > 0');
    }
    _events = _createController();
  }

  static const int defaultMaxDurationUs = 3000000; // 3 seconds
  static const int defaultMaxBytes = 256 * 1024; // 256 KiB
  static const int _maxDiagnosticHistory = 64;

  final int maxDurationUs;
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

  int get bufferedBytes => _bufferedBytes;
  int get bufferedDurationUs => _bufferedDurationUs;
  int get length => _frames.length;
  bool get isEmpty => _frames.isEmpty;
  int get droppedFramesTotal => _droppedFramesTotal;
  int get gapCount => _gapCount;
  bool get isClosed => _closed;
  bool get hasActiveConsumer => _events.hasListener && !_events.isPaused;

  /// Single-subscription event stream driven strictly by downstream demand.
  Stream<AudioEvent> get events => _events.stream;

  /// Resets the delivery stream so a reusable [AudioSource] can be re-opened
  /// after an earlier consumer cancelled its subscription (P1-7).
  Stream<AudioEvent> reopenStream({
    void Function()? onListen,
    void Function()? onResume,
    void Function()? onCancel,
  }) {
    if (_closed) {
      return const Stream<AudioEvent>.empty();
    }
    if (_events.hasListener) {
      final old = _events;
      _events = _createController(
        onListen: onListen,
        onResume: onResume,
        onCancel: onCancel,
      );
      unawaited(old.close());
    } else if (_events.isClosed) {
      _events = _createController(
        onListen: onListen,
        onResume: onResume,
        onCancel: onCancel,
      );
    } else {
      // Recreate cleanly with fresh callbacks when previously listened/cancelled.
      _events = _createController(
        onListen: onListen,
        onResume: onResume,
        onCancel: onCancel,
      );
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
    // Synchronous controller prevents Dart's hidden unbounded async event queue
    // (P0-3): every `_events.add()` runs the listener immediately, so a `pause()`
    // inside the listener halts draining before the next frame is popped and
    // keeps all undelivered bytes strictly within `_frames` budget.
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
          final endEvent =
              _pendingEndEvent ??
              const AudioSourceEnded(
                epoch: TranslationEpoch(),
                reason: 'cancelled',
              );
          unawaited(_finalizeClose(endEvent));
        }
      },
    );
  }

  /// Whether [frame] fits in the bounded queue right now without evicting any
  /// buffered frame or exceeding the single-frame budget (P1-1).
  bool canAcceptWithoutDrop(TimedAudioFrame frame) {
    if (_closed || _endPending) return false;
    final frameBytes = frame.data.length;
    final frameDurationUs = math.max<int>(0, frame.durationUs);
    if (frameBytes > maxBytes || frameDurationUs > maxDurationUs) {
      return false;
    }
    return _bufferedBytes + frameBytes <= maxBytes &&
        _bufferedDurationUs + frameDurationUs <= maxDurationUs;
  }

  /// Non-blocking offer called by playback/relay producers.
  ///
  /// Returns `true` if [frame] was admitted to the bounded queue, or `false` if
  /// closed or [frame] alone exceeds the queue budget (emitting a coalesced
  /// [AudioGap] without ever blocking the producer).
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
        (_bufferedBytes + frameBytes > maxBytes ||
            _bufferedDurationUs + frameDurationUs > maxDurationUs)) {
      final oldest = _frames.removeFirst();
      _bufferedBytes -= oldest.data.length;
      _bufferedDurationUs -= math.max<int>(0, oldest.durationUs);
      droppedCount++;
      _droppedFramesTotal++;
      droppedEpoch ??= oldest.epoch;
      missedFromUs ??= oldest.mediaStartUs;
      final endUs =
          oldest.mediaStartUs.us + math.max<int>(0, oldest.durationUs);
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

  /// Pulls the oldest buffered frame directly (decrements buffered bytes/duration).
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

  /// Clears all buffered frames, control events, and diagnostic history (P2-11).
  void clear() {
    _frames.clear();
    _pendingControl.clear();
    _diagnosticHistory.clear();
    _bufferedBytes = 0;
    _bufferedDurationUs = 0;
  }

  Future<void> close({
    TranslationEpoch epoch = const TranslationEpoch(),
    String reason = 'closed',
    bool unexpected = false,
    bool flushQueued = false,
  }) async {
    if (_closed) return;
    final endEvent = AudioSourceEnded(
      epoch: epoch,
      reason: reason,
      unexpected: unexpected,
    );
    if (flushQueued && _events.hasListener) {
      if (!_events.isPaused) {
        _pump();
      }
      // If the consumer is paused with remaining queued items, retain them and
      // defer EOF until `resume()` drains the queue (or `cancel()` / hard close) (P1-5).
      if (_events.hasListener &&
          _events.isPaused &&
          (_frames.isNotEmpty || _pendingControl.isNotEmpty)) {
        _endPending = true;
        _pendingEndEvent = endEvent;
        _closeCompleter ??= Completer<void>();
        return _closeCompleter!.future;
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
        // Avoid hanging on unsubscribed single-subscription StreamController.close() (P1-2).
        unawaited(_events.close());
      }
    }
    final completer = _closeCompleter;
    _closeCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _recordGap(AudioGap gap) {
    _gapCount++;
    // Coalesce contiguous pending gaps with the same epoch and reason to avoid gap storms.
    if (_pendingControl.isNotEmpty && _pendingControl.last is AudioGap) {
      final prev = _pendingControl.last as AudioGap;
      if (prev.epoch == gap.epoch && prev.reason == gap.reason) {
        _pendingControl.removeLast();
        final merged = AudioGap(
          epoch: gap.epoch,
          missedFromUs: MediaTimeUs(
            math.min<int>(prev.missedFromUs.us, gap.missedFromUs.us),
          ),
          missedToUs: MediaTimeUs(
            math.max<int>(prev.missedToUs.us, gap.missedToUs.us),
          ),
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
    if (_pendingControl.length >= _maxDiagnosticHistory) {
      _pendingControl.removeFirst();
    }
    _pendingControl.addLast(event);
  }

  void _recordDiagnostic(AudioEvent event) {
    // Only lightweight control events (gaps/anchors) are ever stored here — 0 payload copies.
    if (_diagnosticHistory.length >= _maxDiagnosticHistory) {
      _diagnosticHistory.removeFirst();
    }
    _diagnosticHistory.addLast(event);
  }

  void _schedulePump() {
    if (_closed || _pumpScheduled || !_events.hasListener || _events.isPaused) {
      return;
    }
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
          final ctrl = _pendingControl.removeFirst();
          _events.add(ctrl);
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
    if (_endPending &&
        !_closed &&
        !_events.isPaused &&
        _frames.isEmpty &&
        _pendingControl.isEmpty) {
      final endEvent =
          _pendingEndEvent ??
          const AudioSourceEnded(epoch: TranslationEpoch(), reason: 'closed');
      unawaited(_finalizeClose(endEvent));
    }
  }
}

/// Parsed FLV audio tag emitted by an existing FLV Splicer / Relay output.
final class FlvAudioTag {
  const FlvAudioTag({
    required this.timestampMs,
    required this.payload,
    this.discontinuity = false,
  });

  final int timestampMs;
  final Uint8List payload;
  final bool discontinuity;
}

/// Passive fan-out host mounted inside/after an FLV Splicer output path (P1-27).
///
/// Allows a single-subscription playback stream to pass through with intact
/// playback backpressure while passively feeding zero or more attached
/// [FlvAudioTagTap]s with **0 additional upstream HTTP connections**.
final class FlvSplicerTapHost {
  final Set<FlvAudioTagTap> _taps = <FlvAudioTagTap>{};
  bool _closed = false;

  int get activeTapCount => _taps.where((t) => t.isCapturing).length;
  int get registeredTapCount => _taps.length;

  /// Registers a passive [FlvAudioTagTap] observer.
  void attachTap(FlvAudioTagTap tap) {
    if (_closed) return;
    _taps.add(tap);
  }

  /// Detaches a passive [FlvAudioTagTap] observer.
  void detachTap(FlvAudioTagTap tap) {
    _taps.remove(tap);
  }

  /// Wraps a single-subscription playback FLV byte stream in a pass-through
  /// transformer that preserves playback backpressure while passively tapping
  /// bytes to active [FlvAudioTagTap] observers (0 cost when no tap is capturing).
  /// Every tap failure is strictly isolated and NEVER disrupts playback (P1-22).
  Stream<List<int>> tapPlaybackStream(Stream<List<int>> splicedPlaybackStream) {
    return splicedPlaybackStream.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          sink.add(chunk);
          if (!_closed && chunk.isNotEmpty && _taps.isNotEmpty) {
            Uint8List? view;
            for (final tap in _taps.toList(growable: false)) {
              if (!tap.isCapturing) continue;
              view ??= chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
              try {
                tap.addFlvBytes(view);
              } catch (_) {
                // Never propagate translation tap failures into playback (P1-22).
              }
            }
          }
        },
        handleError: (error, stackTrace, sink) {
          sink.addError(error, stackTrace);
        },
        handleDone: (sink) {
          sink.close();
        },
      ),
    );
  }

  /// Directly fans out already-spliced FLV bytes synchronously without blocking.
  /// Tap exceptions are isolated and never disrupt the playback caller (P1-22).
  void onSplicedBytes(Uint8List chunk) {
    if (_closed || chunk.isEmpty || _taps.isEmpty) return;
    for (final tap in _taps.toList(growable: false)) {
      if (!tap.isCapturing) continue;
      try {
        tap.addFlvBytes(chunk);
      } catch (_) {}
    }
  }

  /// Directly fans out a pre-parsed FLV audio tag without blocking (preferred
  /// zero-resync splicer tag boundary interface, P1-23).
  void onSplicedTag(FlvAudioTag tag) {
    if (_closed || _taps.isEmpty) return;
    for (final tap in _taps.toList(growable: false)) {
      if (!tap.isCapturing) continue;
      try {
        tap.offerAudioTag(tag);
      } catch (_) {}
    }
  }

  void close() {
    _closed = true;
    _taps.clear();
  }
}

/// Passive non-blocking FLV audio tag tap attached AFTER the existing FLV Splicer
/// output stream (P0-4, P1-7, P1-27, P1-28, P1-29, P1-30).
///
/// Guarantees:
/// - **0 additional upstream HTTP connections** (ADR-04 / ADR-06);
/// - Honest format advertisement: advertises `pcmS16le` ONLY when a [pcmDecoder]
///   actually decodes/resamples frames to PCM16, otherwise advertises native `aac`;
/// - Strict FLV audio codec & sample-size validation (never labels MP3 as AAC
///   or 8-bit PCM as S16LE);
/// - Cancelling the subscription returned by [open] immediately stops parsing,
///   copying, and queueing without permanently closing the tap (reusable capture).
final class FlvAudioTagTap implements AudioSource {
  FlvAudioTagTap({
    int maxQueueDurationUs = BoundedAudioQueue.defaultMaxDurationUs,
    int maxQueueBytes = BoundedAudioQueue.defaultMaxBytes,
    this.wrapAacWithAdts = false,
    this.discontinuityJumpThresholdUs = 5000000,
    this.pcmDecoder,
    this.decodedPcmFormat = AudioFormat.pcm16kMono,
    FlvSplicerTapHost? tapHost,
    int Function()? monotonicClockUs,
  }) : _tapHost = tapHost,
       _queue = BoundedAudioQueue(
         maxDurationUs: maxQueueDurationUs,
         maxBytes: maxQueueBytes,
       ),
       _monotonicClockUs = monotonicClockUs ?? TranslationMonotonicClock.nowUs {
    _tapHost?.attachTap(this);
  }

  static const List<int> _aacSampleRates = [
    96000,
    88200,
    64000,
    48000,
    44100,
    32000,
    24000,
    22050,
    16000,
    12000,
    11025,
    8000,
    7350,
  ];

  final FlvSplicerTapHost? _tapHost;
  final BoundedAudioQueue _queue;
  final bool wrapAacWithAdts;
  final int discontinuityJumpThresholdUs;
  final AudioPayloadDecoder? pcmDecoder;
  final AudioFormat decodedPcmFormat;
  final int Function() _monotonicClockUs;

  TranslationEpoch _epoch = const TranslationEpoch();
  TimelineAnchor? _anchor;
  int _sequence = 0;
  int? _lastSourcePtsUs;
  int _sampleRate = 48000;
  int _channels = 2;
  AudioEncoding _detectedEncoding = AudioEncoding.aac;
  int _aacAudioObjectType = 2; // AAC-LC
  int _aacSampleRateIndex = 3; // 48000 Hz
  Uint8List? _aacSequenceHeader;
  int _unsupportedCodecCount = 0;
  bool _reportedUnsupportedInEpoch = false;
  bool _capturing = false;
  bool _closed = false;

  // Incremental FLV parser state with bounded mid-stream tag resync (P1-23)
  static const int _maxResyncWindowBytes = 64 * 1024;
  static const int _maxPlausibleFlvTagBytes = 4 * 1024 * 1024;
  final _FlvByteBuffer _parserBuffer = _FlvByteBuffer();
  bool _headerParsed = false;
  bool _needsResync = false;

  StreamSubscription<List<int>>? _tapSub;

  /// Explicitly tracks upstream connections initiated by this tap (always 0).
  int get upstreamConnectionCount => 0;

  bool get isCapturing => _capturing && !_closed;
  BoundedAudioQueue get queue => _queue;
  Uint8List? get aacSequenceHeader => _aacSequenceHeader;
  int get sampleRate => _sampleRate;
  int get channels => _channels;
  int get unsupportedCodecCount => _unsupportedCodecCount;

  @override
  AudioSourceCapabilities get capabilities => AudioSourceCapabilities(
    kind: AudioSourceKind.flvAudioTap,
    supportedFormats: pcmDecoder != null
        ? [decodedPcmFormat]
        : [
            AudioFormat(
              encoding: _detectedEncoding,
              sampleRate: _sampleRate,
              channels: _channels,
            ),
          ],
    hasReliableMediaPts: true,
    requiresZeroExtraUpstream: true,
    supportsTimeshift: false,
    supportsSeparatedDashAudio: false,
  );

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed) {
      return Stream<AudioEvent>.value(
        AudioSourceEnded(epoch: request.epoch, reason: 'already_closed'),
      );
    }
    _resetForEpoch(request.epoch, resetParser: true);
    _capturing = true;
    return _queue.reopenStream(
      onListen: () {
        if (!_closed) _capturing = true;
      },
      onCancel: stopCapture,
    );
  }

  /// Stops active parsing/queueing immediately without permanently disposing
  /// this tap so translation OFF incurs 0 CPU/memory overhead (P1-7).
  /// Marks `_needsResync` so mid-stream reactivation safely locks onto a
  /// validated FLV tag boundary instead of assuming byte 0 is a tag start (P1-23).
  void stopCapture() {
    _capturing = false;
    _parserBuffer.clear(release: true);
    _headerParsed = false;
    _needsResync = true;
    _queue.clear();
  }

  /// Updates the active [TranslationEpoch], resetting parser fragments, AAC
  /// sequence headers (on session/source changes), and timeline anchors (P1-29).
  void updateEpoch(TranslationEpoch epoch) {
    final resetCodecConfig =
        epoch.sessionGeneration != _epoch.sessionGeneration ||
        epoch.sourceGeneration != _epoch.sourceGeneration ||
        epoch.audioTrackEpoch != _epoch.audioTrackEpoch;
    _resetForEpoch(
      epoch,
      resetParser: resetCodecConfig,
      clearAacConfig: resetCodecConfig,
    );
  }

  void _resetForEpoch(
    TranslationEpoch epoch, {
    bool resetParser = false,
    bool clearAacConfig = false,
  }) {
    _epoch = epoch;
    _anchor = null;
    _lastSourcePtsUs = null;
    _reportedUnsupportedInEpoch = false;
    if (resetParser) {
      _parserBuffer.clear();
      _headerParsed = false;
      _needsResync = true;
    }
    if (clearAacConfig) {
      _aacSequenceHeader = null;
    }
    _queue.clear();
  }

  /// Sets an explicit [TimelineAnchor] mapping FLV source PTS to normalized `MediaTimeUs`.
  void reanchor(TimelineAnchor anchor) {
    if (_closed) return;
    _anchor = anchor;
    _queue.offerAnchor(anchor);
  }

  /// Attaches passively to a shared/broadcast FLV byte stream (for single-subscription
  /// playback streams, prefer [FlvSplicerTapHost.tapPlaybackStream] to preserve
  /// playback ownership & backpressure).
  void attachFlvByteStream(Stream<List<int>> splicedFlvOutput) {
    if (_closed) return;
    _tapSub?.cancel();
    _tapSub = splicedFlvOutput.listen(
      (chunk) {
        if (!_capturing || chunk.isEmpty || _closed) return;
        addFlvBytes(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
      },
      onError: (Object _) {
        // Never disrupt playback on tap parse error.
      },
      onDone: () {
        if (!_closed) {
          unawaited(close());
        }
      },
      cancelOnError: false,
    );
  }

  /// Feeds raw FLV container bytes from the FLV Splicer output synchronously.
  /// Zero-cost no-op when capture is inactive; non-blocking when active.
  /// Supports both fresh FLV headers and bounded mid-stream tag resynchronization (P1-23).
  void addFlvBytes(Uint8List chunk) {
    if (_closed || !_capturing || chunk.isEmpty) return;
    _readTags(chunk);
  }

  /// Inspect the stream header before a speech lease exists. Only the AAC
  /// AudioSpecificConfig and the first access unit's timestamp survive.
  /// No capture, PCM conversion, queue or timeline event is started here.
  int? inspectAacStart(Uint8List chunk) {
    if (_closed || _capturing || chunk.isEmpty) return null;
    int? origin;
    _readTags(chunk, onStart: (time) => origin = time);
    return origin;
  }

  void _readTags(Uint8List chunk, {void Function(int)? onStart}) {
    _parserBuffer.append(chunk);

    if (!_headerParsed) {
      if (_parserBuffer.length < 13) return;
      final header = _parserBuffer.peek(9);
      if (header[0] == 0x46 && header[1] == 0x4C && header[2] == 0x56) {
        final dataOffset =
            (header[5] << 24) |
            (header[6] << 16) |
            (header[7] << 8) |
            header[8];
        // A corrupt DataOffset must not retain an entire live stream.
        if (dataOffset > _maxResyncWindowBytes) {
          _parserBuffer.clear();
          _needsResync = true;
          return;
        }
        final skipBytes = math.max<int>(9, dataOffset) + 4;
        if (_parserBuffer.length < skipBytes) return;
        _parserBuffer.consume(skipBytes);
        _headerParsed = true;
        _needsResync = false;
      } else if (_needsResync) {
        if (!_tryResyncFlvTag()) return;
      } else {
        _headerParsed = true;
      }
    }

    while ((_capturing || onStart != null) && _parserBuffer.length >= 11) {
      final tagHeader = _parserBuffer.peek(11);
      final rawType = tagHeader[0];
      final tagType = rawType & 0x1F;
      final dataSize =
          (tagHeader[1] << 16) | (tagHeader[2] << 8) | tagHeader[3];
      final streamId =
          (tagHeader[8] << 16) | (tagHeader[9] << 8) | tagHeader[10];

      // Validate FLV tag header invariants; resync cleanly if alignment was lost.
      if ((rawType & 0xE0) != 0 ||
          (tagType != 0x08 && tagType != 0x09 && tagType != 0x12) ||
          streamId != 0 ||
          dataSize > _maxPlausibleFlvTagBytes) {
        _headerParsed = false;
        _needsResync = true;
        _parserBuffer.consume(1);
        if (!_tryResyncFlvTag()) break;
        continue;
      }

      final totalTagBytes = 11 + dataSize + 4;
      if (_parserBuffer.length < totalTagBytes) break;

      final timestampLower =
          (tagHeader[4] << 16) | (tagHeader[5] << 8) | tagHeader[6];
      final timestampExt = tagHeader[7];
      final timestampMs = (timestampExt << 24) | timestampLower;

      _parserBuffer.consume(11);
      // Video dominates the input. Skip its payload without allocating
      // another frame while keeping PreviousTagSize validation intact.
      final audio = tagType == 0x08 && dataSize > 0;
      final payload = audio ? _parserBuffer.peek(dataSize) : null;
      _parserBuffer.consume(dataSize);
      final prevBytes = _parserBuffer.take(4);
      final prevTagSize =
          (prevBytes[0] << 24) |
          (prevBytes[1] << 16) |
          (prevBytes[2] << 8) |
          prevBytes[3];
      if (prevTagSize != 11 + dataSize) {
        // Misaligned tag boundary: discard and resync safely.
        _headerParsed = false;
        _needsResync = true;
        if (!_tryResyncFlvTag()) break;
        continue;
      }

      if (payload == null) continue;
      if (onStart == null) {
        // A queued frame must not alias the reusable parser buffer.
        offerAudioTag(FlvAudioTag(timestampMs: timestampMs, payload: Uint8List.fromList(payload)));
      } else if (payload.length > 2 && payload.first >> 4 == 10) {
        if (payload[1] == 0 && payload.length >= 4 && payload.length <= 66) {
          _parseAudioSpecificConfig(Uint8List.sublistView(payload, 2));
        } else if (payload[1] == 1 && _aacSequenceHeader != null) {
          onStart(timestampMs * 1000);
          return;
        }
      }
    }
  }

  /// Scans forward in `_parserBuffer` (bounded to `_maxResyncWindowBytes`) for a
  /// mathematically verified FLV tag boundary (`tagType in {8,9,18}`, `streamId == 0`,
  /// and trailing `PreviousTagSize == 11 + dataSize`) so mid-stream resume never
  /// misparses mid-payload bytes as a tag header (P1-23).
  bool _tryResyncFlvTag() {
    final available = _parserBuffer.length;
    if (available < 15) return false;
    final buf = _parserBuffer.peek(available);
    final scanLimit = math.min<int>(available - 15, _maxResyncWindowBytes);

    for (var i = 0; i <= scanLimit; i++) {
      final rawType = buf[i];
      if ((rawType & 0xE0) != 0) continue;
      final tagType = rawType & 0x1F;
      if (tagType != 0x08 && tagType != 0x09 && tagType != 0x12) continue;
      if (buf[i + 8] != 0 || buf[i + 9] != 0 || buf[i + 10] != 0) continue;
      final dataSize = (buf[i + 1] << 16) | (buf[i + 2] << 8) | buf[i + 3];
      if (dataSize <= 0 || dataSize > _maxPlausibleFlvTagBytes) continue;
      final endOffset = i + 11 + dataSize + 4;
      if (endOffset > available) continue;
      final prevSize =
          (buf[i + 11 + dataSize] << 24) |
          (buf[i + 11 + dataSize + 1] << 16) |
          (buf[i + 11 + dataSize + 2] << 8) |
          buf[i + 11 + dataSize + 3];
      if (prevSize == 11 + dataSize) {
        if (i > 0) _parserBuffer.consume(i);
        _headerParsed = true;
        _needsResync = false;
        return true;
      }
    }

    // Keep resync buffer strictly bounded if no valid boundary was found yet.
    if (available > _maxResyncWindowBytes) {
      _parserBuffer.consume(available - _maxResyncWindowBytes);
    }
    return false;
  }

  /// Directly offers a pre-parsed FLV audio tag from the FLV Splicer output.
  /// Returns `true` if a validated audio frame was enqueued.
  bool offerAudioTag(FlvAudioTag tag) {
    if (_closed || !_capturing || tag.payload.isEmpty) return false;

    final headerByte = tag.payload[0];
    final soundFormat = (headerByte >> 4) & 0x0F;
    final soundRateBits = (headerByte >> 2) & 0x03;
    final soundSizeBit = (headerByte >> 1) & 0x01; // 0 = 8-bit, 1 = 16-bit
    final soundTypeBit = headerByte & 0x01; // 0 = mono, 1 = stereo

    final fallbackRate = switch (soundRateBits) {
      0 => 5512,
      1 => 11025,
      2 => 22050,
      _ => 44100,
    };
    final fallbackChannels = soundTypeBit == 1 ? 2 : 1;

    AudioFormat nativeFormat;
    Uint8List nativeBytes;
    int durationUs;

    if (soundFormat == 10) {
      // AAC: byte[1] = 0 (AudioSpecificConfig) or 1 (raw AAC access unit)
      if (tag.payload.length < 2) return false;
      final aacPacketType = tag.payload[1];
      if (aacPacketType == 0) {
        if (tag.payload.length > 2) {
          _parseAudioSpecificConfig(Uint8List.sublistView(tag.payload, 2));
        }
        return false;
      }
      if (aacPacketType != 1 || tag.payload.length <= 2) return false;
      _detectedEncoding = AudioEncoding.aac;
      final rawAac = Uint8List.sublistView(tag.payload, 2);
      nativeBytes = wrapAacWithAdts ? _prependAdtsHeader(rawAac) : rawAac;
      nativeFormat = AudioFormat(
        encoding: AudioEncoding.aac,
        sampleRate: _sampleRate,
        channels: _channels,
      );
      durationUs = (1024 * 1000000) ~/ math.max<int>(8000, _sampleRate);
    } else if (soundFormat == 3 && soundSizeBit == 1) {
      // Linear PCM, little-endian, strictly 16-bit (P1-28: reject 8-bit/big-endian PCM)
      _detectedEncoding = AudioEncoding.pcmS16le;
      _sampleRate = fallbackRate;
      _channels = fallbackChannels;
      nativeBytes = Uint8List.sublistView(tag.payload, 1);
      final bytesPerSampleFrame = 2 * _channels;
      if (nativeBytes.length < bytesPerSampleFrame ||
          nativeBytes.length % bytesPerSampleFrame != 0) {
        return false;
      }
      nativeFormat = AudioFormat(
        encoding: AudioEncoding.pcmS16le,
        sampleRate: _sampleRate,
        channels: _channels,
      );
      final bytesPerSec = 2 * _sampleRate * _channels;
      durationUs = bytesPerSec > 0
          ? math.max<int>(1, (nativeBytes.length * 1000000) ~/ bytesPerSec)
          : 20000;
    } else {
      // Reject unsupported codecs (MP3=2, 8-bit PCM, big-endian PCM=0, Speex=11, etc.)
      _unsupportedCodecCount++;
      if (!_reportedUnsupportedInEpoch) {
        _reportedUnsupportedInEpoch = true;
        final tsUs = MediaTimeUs(tag.timestampMs * 1000);
        _queue.offerGap(
          AudioGap(
            epoch: _epoch,
            missedFromUs: tsUs,
            missedToUs: tsUs,
            droppedFrames: 1,
            reason:
                'unsupported_flv_audio_codec:${soundFormat}_size:${soundSizeBit == 1 ? 16 : 8}',
          ),
        );
      }
      return false;
    }

    if (nativeBytes.isEmpty) return false;

    // Decode to PCM only when a real decoder is configured (P0-4); isolate decoder
    // failures onto the translation audio channel so playback is never disrupted (P1-22).
    AudioFormat emittedFormat = nativeFormat;
    Uint8List emittedBytes = nativeBytes;
    if (pcmDecoder != null && nativeFormat != decodedPcmFormat) {
      Uint8List? decoded;
      try {
        decoded = pcmDecoder!(nativeBytes, nativeFormat, decodedPcmFormat);
      } catch (_) {
        final tsUs = MediaTimeUs(tag.timestampMs * 1000);
        _queue.offerGap(
          AudioGap(
            epoch: _epoch,
            missedFromUs: tsUs,
            missedToUs: MediaTimeUs(tsUs.us + durationUs),
            droppedFrames: 1,
            reason: 'flv_decoder_error',
          ),
        );
        return false;
      }
      if (decoded == null || decoded.isEmpty) return false;
      emittedBytes = decoded;
      emittedFormat = decodedPcmFormat;
      if (decodedPcmFormat.bytesPerSecond > 0) {
        durationUs = math.max<int>(
          1,
          (decoded.length * 1000000) ~/ decodedPcmFormat.bytesPerSecond,
        );
      }
    }

    final sourcePtsUs = SourceTimeUs(tag.timestampMs * 1000);
    var discontinuity = tag.discontinuity;

    if (_anchor == null) {
      final initialAnchor = TimelineAnchor(
        epoch: _epoch,
        sourceTimeUs: sourcePtsUs,
        mediaTimeUs: MediaTimeUs(sourcePtsUs.us),
        monotonicTimeUs: MonotonicTimeUs(_monotonicClockUs()),
      );
      _anchor = initialAnchor;
      _queue.offerAnchor(initialAnchor);
    } else if (_lastSourcePtsUs != null) {
      final deltaUs = sourcePtsUs.us - _lastSourcePtsUs!;
      if (deltaUs < 0 || deltaUs > discontinuityJumpThresholdUs) {
        discontinuity = true;
        final prevMediaUs = _anchor!.mapSourceToMedia(
          SourceTimeUs(_lastSourcePtsUs!),
        );
        final nextMediaUs = MediaTimeUs(prevMediaUs.us + durationUs);
        final refreshed = TimelineAnchor(
          epoch: _epoch,
          sourceTimeUs: sourcePtsUs,
          mediaTimeUs: nextMediaUs,
          monotonicTimeUs: MonotonicTimeUs(_monotonicClockUs()),
        );
        _anchor = refreshed;
        _queue.offerAnchor(refreshed);
      }
    }

    _lastSourcePtsUs = sourcePtsUs.us;
    final mediaStartUs = _anchor!.mapSourceToMedia(sourcePtsUs);
    final frame = TimedAudioFrame(
      epoch: _epoch,
      sequence: ++_sequence,
      mediaStartUs: mediaStartUs,
      durationUs: durationUs,
      format: emittedFormat,
      data: emittedBytes,
      discontinuity: discontinuity,
      anchor: _anchor,
    );
    return _queue.tryOffer(frame);
  }

  void _parseAudioSpecificConfig(Uint8List asc) {
    _aacSequenceHeader = Uint8List.fromList(asc);
    if (asc.length < 2) return;
    final audioObjectType = (asc[0] >> 3) & 0x1F;
    final freqIndex = ((asc[0] & 0x07) << 1) | ((asc[1] >> 7) & 0x01);
    final channelConfig = (asc[1] >> 3) & 0x0F;

    if (audioObjectType > 0) _aacAudioObjectType = audioObjectType;
    if (freqIndex >= 0 && freqIndex < _aacSampleRates.length) {
      _aacSampleRateIndex = freqIndex;
      _sampleRate = _aacSampleRates[freqIndex];
    }
    if (channelConfig >= 1 && channelConfig <= 7) {
      _channels = channelConfig == 7 ? 8 : channelConfig;
    }
  }

  Uint8List _prependAdtsHeader(Uint8List rawAac) {
    final frameLength = rawAac.length + 7;
    final profile = (_aacAudioObjectType - 1).clamp(0, 3);
    final freqIdx = _aacSampleRateIndex.clamp(0, 12);
    final chanCfg = _channels.clamp(1, 7);

    final out = Uint8List(frameLength);
    out[0] = 0xFF;
    out[1] = 0xF1; // MPEG-4, Layer 0, no CRC
    out[2] =
        ((profile & 0x03) << 6) |
        ((freqIdx & 0x0F) << 2) |
        ((chanCfg >> 2) & 0x01);
    out[3] = ((chanCfg & 0x03) << 6) | ((frameLength >> 11) & 0x03);
    out[4] = (frameLength >> 3) & 0xFF;
    out[5] = ((frameLength & 0x07) << 5) | 0x1F;
    out[6] = 0xFC;
    out.setRange(7, frameLength, rawAac);
    return out;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _capturing = false;
    _tapHost?.detachTap(this);
    await _tapSub?.cancel();
    _tapSub = null;
    _parserBuffer.clear();
    await _queue.close(epoch: _epoch, reason: 'flv_tap_closed');
  }
}

/// Immutable media segment published by playback's HLS pipeline into [HlsSegmentFeed].
final class HlsSegmentRecord {
  const HlsSegmentRecord({
    required this.sequence,
    required this.bytes,
    required this.mediaStartUs,
    required this.durationUs,
    this.uri,
    this.contentType,
    this.discontinuity = false,
    this.format = const AudioFormat(
      encoding: AudioEncoding.aac,
      sampleRate: 48000,
      channels: 2,
    ),
  });

  final int sequence;
  final Uint8List bytes;
  final MediaTimeUs mediaStartUs;
  final int durationUs;
  final Uri? uri;
  final String? contentType;
  final bool discontinuity;
  final AudioFormat format;
}

/// Non-destructive HLS segment ring buffer owned by playback (ADR-05).
///
/// Subscribers read by independent sequence cursor and NEVER consume, mutate,
/// or prematurely evict cached playback segments.
final class HlsSegmentFeed {
  HlsSegmentFeed({this.maxRetainedSegments = 32}) {
    if (maxRetainedSegments <= 0) {
      throw ArgumentError.value(
        maxRetainedSegments,
        'maxRetainedSegments',
        'must be > 0',
      );
    }
  }

  final int maxRetainedSegments;
  final ListQueue<HlsSegmentRecord> _window = ListQueue<HlsSegmentRecord>();
  final StreamController<int> _notify = StreamController<int>.broadcast();
  bool _closed = false;

  int get retainedCount => _window.length;
  int? get earliestSequence => _window.isEmpty ? null : _window.first.sequence;
  int? get latestSequence => _window.isEmpty ? null : _window.last.sequence;
  bool get isClosed => _closed;

  Stream<int> get onPublished => _notify.stream;

  /// Publishes a playback-owned segment into the ring without blocking.
  void publish(HlsSegmentRecord segment) {
    if (_closed) return;
    if (_window.isNotEmpty && segment.sequence <= _window.last.sequence) {
      return;
    }
    _window.addLast(segment);
    while (_window.length > maxRetainedSegments) {
      _window.removeFirst();
    }
    if (!_notify.isClosed) {
      _notify.add(segment.sequence);
    }
  }

  /// Non-destructive read of all retained segments with `sequence >= fromSequence`.
  ({List<HlsSegmentRecord> segments, int skippedBefore}) readFrom(
    int fromSequence,
  ) {
    if (_window.isEmpty) {
      return (segments: const [], skippedBefore: 0);
    }
    final earliest = _window.first.sequence;
    final skipped = fromSequence < earliest ? earliest - fromSequence : 0;
    final result = <HlsSegmentRecord>[
      for (final seg in _window)
        if (seg.sequence >= fromSequence) seg,
    ];
    return (segments: result, skippedBefore: skipped);
  }

  HlsSegmentRecord? peekSequence(int sequence) {
    for (final seg in _window) {
      if (seg.sequence == sequence) return seg;
    }
    return null;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // Keep `_window` readable until broadcast close delivers pending publish
    // notifications and `onDone` handlers so the final segment is never lost (P1-5).
    if (!_notify.isClosed) {
      await _notify.close();
    }
    _window.clear();
  }
}

/// Optional callback transforming raw HLS TS/fMP4/AAC segment bytes into audio frames.
typedef HlsSegmentAudioExtractor = List<TimedAudioFrame> Function(
  HlsSegmentRecord segment,
  TranslationEpoch epoch,
  TimelineAnchor anchor,
);

/// One demuxed audio access unit extracted from an MPEG-TS or raw ADTS HLS segment.
final class DemuxedAudioUnit {
  const DemuxedAudioUnit({
    required this.data,
    required this.format,
    required this.durationUs,
    this.ptsUs,
  });

  final Uint8List data;
  final AudioFormat format;
  final int durationUs;
  final int? ptsUs;
}

/// Real MPEG-TS (PID-tracked, multi-packet PES reassembly + PAT/PMT parsing) and
/// raw ADTS AAC demuxer & frame splitter (P1-22, P1-23).
///
/// Guarantees:
/// - Tracks audio PID across ALL continuation TS packets (never truncates multi-packet PES);
/// - Splits demuxed ADTS AAC elementary streams into individual/short timestamped
///   access units (<= `maxUnitDurationUs`, well under the 3s queue budget);
/// - Explicitly rejects unsupported containers (e.g., fMP4 `ftyp`/`moof`, encrypted
///   payloads, video-only TS) instead of passing raw container bytes as audio!
final class MpegTsAudioDemuxer {
  const MpegTsAudioDemuxer({this.maxUnitDurationUs = 200000});

  static const List<int> _adtsSampleRates = [
    96000,
    88200,
    64000,
    48000,
    44100,
    32000,
    24000,
    22050,
    16000,
    12000,
    11025,
    8000,
    7350,
  ];

  /// Maximum duration per emitted access-unit chunk (default 200 ms, strictly <= 3s).
  final int maxUnitDurationUs;

  /// Demuxes [segmentBytes] into short timestamped audio units.
  /// Returns `supported: false` when the container or audio codec is unsupported.
  ({List<DemuxedAudioUnit> units, bool supported, String reason}) demux(
    Uint8List segmentBytes, {
    int fallbackSampleRate = 48000,
    int fallbackChannels = 2,
  }) {
    if (segmentBytes.isEmpty) {
      return (units: const [], supported: false, reason: 'empty_segment');
    }

    // Reject ISO BMFF / fMP4 containers explicitly when no native/FFmpeg extractor is wired.
    if (segmentBytes.length >= 8 && _looksLikeIsoBmff(segmentBytes)) {
      return (
        units: const [],
        supported: false,
        reason: 'unsupported_hls_container:fmp4',
      );
    }

    // 1. Raw ADTS AAC segment (syncword 0xFFF)
    if (segmentBytes.length >= 7 &&
        segmentBytes[0] == 0xFF &&
        (segmentBytes[1] & 0xF0) == 0xF0) {
      final adtsUnits = _splitAdtsFrames(segmentBytes);
      if (adtsUnits.isEmpty) {
        return (
          units: const [],
          supported: false,
          reason: 'invalid_adts_stream',
        );
      }
      return (units: adtsUnits, supported: true, reason: '');
    }

    // 2. MPEG-TS container (`0x47` sync byte at 188-byte intervals)
    if (segmentBytes.length >= 188 && segmentBytes[0] == 0x47) {
      return _demuxMpegTs(
        segmentBytes,
        fallbackSampleRate: fallbackSampleRate,
        fallbackChannels: fallbackChannels,
      );
    }

    return (
      units: const [],
      supported: false,
      reason: 'unsupported_hls_container:unknown',
    );
  }

  static bool _looksLikeIsoBmff(Uint8List data) {
    final box = String.fromCharCodes(data.sublist(4, 8));
    return const {'ftyp', 'styp', 'moof', 'moov', 'mdat', 'sidx'}.contains(box);
  }

  ({List<DemuxedAudioUnit> units, bool supported, String reason}) _demuxMpegTs(
    Uint8List ts, {
    required int fallbackSampleRate,
    required int fallbackChannels,
  }) {
    int? pmtPid;
    int? audioPid;
    int? audioStreamType;
    var foundUnsupportedAudioType = false;

    final pesPackets = <({Uint8List es, int? ptsUs})>[];
    final currentPes = BytesBuilder(copy: false);
    var collectingPes = false;

    void flushPes() {
      if (!collectingPes || currentPes.isEmpty) {
        currentPes.clear();
        collectingPes = false;
        return;
      }
      final rawPes = currentPes.takeBytes();
      collectingPes = false;
      final parsed = _extractPesElementaryStream(rawPes);
      if (parsed != null && parsed.es.isNotEmpty) {
        pesPackets.add(parsed);
      }
    }

    for (var offset = 0; offset + 188 <= ts.length; offset += 188) {
      if (ts[offset] != 0x47) continue;
      final pusi = (ts[offset + 1] & 0x40) != 0;
      final pid = ((ts[offset + 1] & 0x1F) << 8) | ts[offset + 2];
      final afc = (ts[offset + 3] >> 4) & 0x03;
      if (afc == 0 || afc == 2) continue; // no payload
      var payloadStart = offset + 4;
      if (afc == 3) {
        final adaptLen = ts[offset + 4];
        payloadStart = offset + 5 + adaptLen;
      }
      final packetEnd = offset + 188;
      if (payloadStart >= packetEnd) continue;

      // PAT (PID 0x0000) -> discover PMT PID
      if (pid == 0x0000 && pusi) {
        final parsedPmt = _parsePatForPmtPid(ts, payloadStart, packetEnd);
        if (parsedPmt != null) pmtPid = parsedPmt;
        continue;
      }

      // PMT -> discover supported ADTS AAC PID (stream_type 0x0F)
      if (pmtPid != null && pid == pmtPid && pusi) {
        final pmt = _parsePmtForAudioPid(ts, payloadStart, packetEnd);
        if (pmt != null) {
          if (pmt.streamType == 0x0F) {
            audioPid = pmt.pid;
            audioStreamType = pmt.streamType;
          } else {
            foundUnsupportedAudioType = true;
          }
        }
        continue;
      }

      if (pid == 0x0001 || pid == 0x1FFF) continue;

      // Fallback PID discovery when PAT/PMT omitted in segment: detect audio PES start (0xC0..0xDF)
      if (audioPid == null &&
          !foundUnsupportedAudioType &&
          pusi &&
          payloadStart + 4 <= packetEnd &&
          ts[payloadStart] == 0x00 &&
          ts[payloadStart + 1] == 0x00 &&
          ts[payloadStart + 2] == 0x01 &&
          ts[payloadStart + 3] >= 0xC0 &&
          ts[payloadStart + 3] <= 0xDF) {
        audioPid = pid;
        audioStreamType = 0x0F;
      }

      if (audioPid != null && pid == audioPid) {
        if (pusi) {
          flushPes();
          collectingPes = true;
        }
        if (collectingPes) {
          currentPes.add(Uint8List.sublistView(ts, payloadStart, packetEnd));
        }
      }
    }
    flushPes();

    if (audioPid == null) {
      return (
        units: const [],
        supported: false,
        reason: foundUnsupportedAudioType
            ? 'unsupported_ts_audio_codec'
            : 'no_audio_track_in_ts',
      );
    }
    if (audioStreamType != null && audioStreamType != 0x0F) {
      return (
        units: const [],
        supported: false,
        reason: 'unsupported_ts_audio_codec:$audioStreamType',
      );
    }

    final units = <DemuxedAudioUnit>[];
    for (final pes in pesPackets) {
      final split = _splitAdtsFrames(pes.es, basePtsUs: pes.ptsUs);
      if (split.isNotEmpty) {
        units.addAll(split);
      }
    }

    if (units.isEmpty) {
      return (
        units: const [],
        supported: false,
        reason: 'no_adts_frames_in_ts',
      );
    }
    return (units: units, supported: true, reason: '');
  }

  static int? _parsePatForPmtPid(Uint8List ts, int start, int end) {
    if (start >= end) return null;
    final pointer = ts[start];
    final secStart = start + 1 + pointer;
    if (secStart + 12 > end || ts[secStart] != 0x00) return null;
    final sectionLen = ((ts[secStart + 1] & 0x0F) << 8) | ts[secStart + 2];
    final secEnd = math.min<int>(end, secStart + 3 + sectionLen - 4);
    for (var pos = secStart + 8; pos + 4 <= secEnd; pos += 4) {
      final programNumber = (ts[pos] << 8) | ts[pos + 1];
      final pid = ((ts[pos + 2] & 0x1F) << 8) | ts[pos + 3];
      if (programNumber != 0) return pid;
    }
    return null;
  }

  static ({int pid, int streamType})? _parsePmtForAudioPid(
    Uint8List ts,
    int start,
    int end,
  ) {
    if (start >= end) return null;
    final pointer = ts[start];
    final secStart = start + 1 + pointer;
    if (secStart + 12 > end || ts[secStart] != 0x02) return null;
    final sectionLen = ((ts[secStart + 1] & 0x0F) << 8) | ts[secStart + 2];
    final programInfoLen =
        ((ts[secStart + 10] & 0x0F) << 8) | ts[secStart + 11];
    final secEnd = math.min<int>(end, secStart + 3 + sectionLen - 4);
    var pos = secStart + 12 + programInfoLen;
    ({int pid, int streamType})? fallback;
    while (pos + 5 <= secEnd) {
      final streamType = ts[pos];
      final elemPid = ((ts[pos + 1] & 0x1F) << 8) | ts[pos + 2];
      final esInfoLen = ((ts[pos + 3] & 0x0F) << 8) | ts[pos + 4];
      if (streamType == 0x0F) {
        return (pid: elemPid, streamType: streamType);
      }
      if (const {0x03, 0x04, 0x11, 0x81, 0x87}.contains(streamType)) {
        fallback ??= (pid: elemPid, streamType: streamType);
      }
      pos += 5 + esInfoLen;
    }
    return fallback;
  }

  static ({Uint8List es, int? ptsUs})? _extractPesElementaryStream(
    Uint8List pes,
  ) {
    if (pes.length < 9) return null;
    if (pes[0] != 0x00 || pes[1] != 0x00 || pes[2] != 0x01) return null;
    final streamId = pes[3];
    if (streamId < 0xC0 || streamId > 0xDF) return null;
    final flags = pes[7];
    final headerDataLen = pes[8];
    final esStart = 9 + headerDataLen;
    if (esStart >= pes.length) return null;

    int? ptsUs;
    if ((flags & 0x80) != 0 && headerDataLen >= 5 && pes.length >= 14) {
      final p0 = (pes[9] >> 1) & 0x07;
      final p1 = (pes[10] << 7) | ((pes[11] >> 1) & 0x7F);
      final p2 = (pes[12] << 7) | ((pes[13] >> 1) & 0x7F);
      final pts90k = (p0 << 30) | (p1 << 15) | p2;
      ptsUs = (pts90k * 1000000) ~/ 90000;
    }
    return (es: Uint8List.sublistView(pes, esStart), ptsUs: ptsUs);
  }

  List<DemuxedAudioUnit> _splitAdtsFrames(Uint8List es, {int? basePtsUs}) {
    final frames = <DemuxedAudioUnit>[];
    var offset = 0;
    var elapsedUs = 0;

    // Group individual ADTS frames up to `maxUnitDurationUs` (always <= 200ms << 3s).
    final chunkBuilder = BytesBuilder(copy: false);
    var chunkDurationUs = 0;
    int? chunkStartPtsUs;
    AudioFormat? chunkFormat;

    void flushChunk() {
      final fmt = chunkFormat;
      if (chunkBuilder.isEmpty || fmt == null || chunkDurationUs <= 0) {
        chunkBuilder.clear();
        chunkFormat = null;
        chunkDurationUs = 0;
        chunkStartPtsUs = null;
        return;
      }
      frames.add(
        DemuxedAudioUnit(
          data: chunkBuilder.takeBytes(),
          format: fmt,
          durationUs: chunkDurationUs,
          ptsUs: chunkStartPtsUs,
        ),
      );
      chunkFormat = null;
      chunkDurationUs = 0;
      chunkStartPtsUs = null;
    }

    while (offset + 7 <= es.length) {
      if (es[offset] != 0xFF || (es[offset + 1] & 0xF0) != 0xF0) {
        offset++;
        continue;
      }
      final freqIdx = (es[offset + 2] >> 2) & 0x0F;
      final chanCfg =
          ((es[offset + 2] & 0x01) << 2) | ((es[offset + 3] >> 6) & 0x03);
      final frameLen =
          ((es[offset + 3] & 0x03) << 11) |
          (es[offset + 4] << 3) |
          ((es[offset + 5] >> 5) & 0x07);
      if (frameLen < 7 || offset + frameLen > es.length) break;

      final sampleRate = freqIdx < _adtsSampleRates.length
          ? _adtsSampleRates[freqIdx]
          : 48000;
      final channels = chanCfg >= 1 && chanCfg <= 7
          ? (chanCfg == 7 ? 8 : chanCfg)
          : 2;
      final format = AudioFormat(
        encoding: AudioEncoding.aac,
        sampleRate: sampleRate,
        channels: channels,
      );
      final frameDurationUs =
          (1024 * 1000000) ~/ math.max<int>(8000, sampleRate);

      if (chunkFormat != null &&
          (chunkFormat != format ||
              chunkDurationUs + frameDurationUs > maxUnitDurationUs)) {
        flushChunk();
      }
      chunkFormat ??= format;
      chunkStartPtsUs ??= basePtsUs != null ? basePtsUs + elapsedUs : null;
      chunkBuilder.add(Uint8List.sublistView(es, offset, offset + frameLen));
      chunkDurationUs += frameDurationUs;
      elapsedUs += frameDurationUs;
      offset += frameLen;
    }
    flushChunk();
    return frames;
  }
}

/// Non-destructive independent-cursor HLS audio subscriber (Phase 2A / ADR-05,
/// P0-4, P1-7, P1-22, P1-23, P1-29, P1-30).
///
/// Guarantees:
/// - Independent cursor (`nextSequence`) per subscriber;
/// - NEVER consumes or prematurely releases playback's [HlsSegmentFeed] cache;
/// - Uses [MpegTsAudioDemuxer] (PID-tracked multi-packet PES + ADTS splitting <= 200ms)
///   so >3s HLS segments are split into short timestamped units and NEVER dropped wholesale;
/// - Rejects unsupported containers cleanly (never emits raw fMP4/TS bytes as audio);
/// - Advertises ONLY its true output [AudioFormat] (never claims PCM16 when emitting AAC);
/// - Cancelling the stream immediately stops feed subscription & extraction (P1-7).
final class HlsAudioSubscriber implements AudioSource {
  HlsAudioSubscriber(
    this.feed, {
    int? initialSequence,
    HlsSegmentAudioExtractor? extractor,
    List<AudioFormat>? extractorOutputFormats,
    AudioPayloadDecoder? pcmDecoder,
    this.decodedPcmFormat = AudioFormat.pcm16kMono,
    MpegTsAudioDemuxer demuxer = const MpegTsAudioDemuxer(),
    int maxQueueDurationUs = BoundedAudioQueue.defaultMaxDurationUs,
    int maxQueueBytes = BoundedAudioQueue.defaultMaxBytes,
    int Function()? monotonicClockUs,
  }) : _initialSequence = initialSequence,
       _nextSequence = initialSequence ?? (feed.earliestSequence ?? 0),
       _extractor = extractor,
       _extractorOutputFormats = extractorOutputFormats,
       _pcmDecoder = pcmDecoder,
       _demuxer = demuxer,
       _monotonicClockUs = monotonicClockUs ?? TranslationMonotonicClock.nowUs {
    _queue = BoundedAudioQueue(
      maxDurationUs: maxQueueDurationUs,
      maxBytes: maxQueueBytes,
      onFrameDelivered: _onFrameDelivered,
    );
  }

  final HlsSegmentFeed feed;
  final int? _initialSequence;
  final HlsSegmentAudioExtractor? _extractor;
  final List<AudioFormat>? _extractorOutputFormats;
  final AudioPayloadDecoder? _pcmDecoder;
  final AudioFormat decodedPcmFormat;
  final MpegTsAudioDemuxer _demuxer;
  late final BoundedAudioQueue _queue;
  final int Function() _monotonicClockUs;

  int _nextSequence;
  int _highestEmittedSequence = -1;
  int _highestDeliveredMediaStartUs = -1;
  bool _highestDeliveredSegmentComplete = false;
  final Map<int, ({int segmentSeq, bool isLastFrame})> _frameToSegmentMeta =
      <int, ({int segmentSeq, bool isLastFrame})>{};
  int _frameSequence = 0;
  int _consumedSegmentCount = 0;
  int _lappedGapCount = 0;
  int _unsupportedSegmentCount = 0;
  AudioFormat _detectedFormat = const AudioFormat(
    encoding: AudioEncoding.aac,
    sampleRate: 48000,
    channels: 2,
  );
  TranslationEpoch _epoch = const TranslationEpoch();
  TimelineAnchor? _anchor;
  MediaTimeUs _lastEmittedEndUs = const MediaTimeUs(0);
  StreamSubscription<int>? _feedSub;
  final Queue<({TimedAudioFrame frame, bool isLastFrame})>
  _activeSegmentFrames = Queue<({TimedAudioFrame frame, bool isLastFrame})>();
  int? _activeSegmentSequence;
  MediaTimeUs? _activeSegmentEndUs;
  bool _polling = false;
  bool _resumeDrainScheduled = false;
  bool _feedEnded = false;
  bool _capturing = false;
  bool _closed = false;

  int get nextSequence => _nextSequence;
  int get consumedSegmentCount => _consumedSegmentCount;
  int get lappedGapCount => _lappedGapCount;
  int get unsupportedSegmentCount => _unsupportedSegmentCount;
  int get upstreamConnectionCount => 0;
  bool get isCapturing => _capturing && !_closed;
  BoundedAudioQueue get queue => _queue;

  @override
  AudioSourceCapabilities get capabilities {
    final List<AudioFormat> formats;
    if (_extractor != null) {
      formats = _extractorOutputFormats ?? const [AudioFormat.pcm16kMono];
    } else if (_pcmDecoder != null) {
      formats = [decodedPcmFormat];
    } else {
      formats = [_detectedFormat];
    }
    return AudioSourceCapabilities(
      kind: AudioSourceKind.hlsSegment,
      supportedFormats: formats,
      hasReliableMediaPts: true,
      requiresZeroExtraUpstream: true,
      supportsTimeshift: false,
      supportsSeparatedDashAudio: false,
    );
  }

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed) {
      return Stream<AudioEvent>.value(
        AudioSourceEnded(epoch: request.epoch, reason: 'already_closed'),
      );
    }
    _resetForEpoch(request.epoch);
    _feedEnded = false;
    _capturing = true;
    return _queue.reopenStream(
      onListen: () {
        if (_closed) return;
        _capturing = true;
        _feedSub?.cancel();
        _feedSub = feed.onPublished.listen(
          (_) => pollAvailable(),
          onDone: () {
            _feedEnded = true;
            if (!_closed) {
              pollAvailable();
              if (_activeSegmentFrames.isEmpty && !_closed) {
                unawaited(close(flushQueued: true));
              }
            }
          },
        );
        scheduleMicrotask(pollAvailable);
      },
      onResume: _scheduleResumeDrain,
      onCancel: stopCapture,
    );
  }

  void _scheduleResumeDrain() {
    if (_closed || !_capturing || _resumeDrainScheduled) return;
    _resumeDrainScheduled = true;
    scheduleMicrotask(() {
      _resumeDrainScheduled = false;
      if (!_closed && _capturing) {
        pollAvailable();
      }
    });
  }

  void _onFrameDelivered(TimedAudioFrame frame) {
    final meta = _frameToSegmentMeta.remove(frame.sequence);
    if (meta == null) return;
    if (meta.segmentSeq > _highestEmittedSequence) {
      _highestEmittedSequence = meta.segmentSeq;
      _highestDeliveredMediaStartUs = frame.mediaStartUs.us;
      _highestDeliveredSegmentComplete = meta.isLastFrame;
    } else if (meta.segmentSeq == _highestEmittedSequence) {
      if (frame.mediaStartUs.us > _highestDeliveredMediaStartUs) {
        _highestDeliveredMediaStartUs = frame.mediaStartUs.us;
      }
      if (meta.isLastFrame) {
        _highestDeliveredSegmentComplete = true;
      }
    }
  }

  void _clearActiveSegment() {
    _activeSegmentFrames.clear();
    _activeSegmentSequence = null;
    _activeSegmentEndUs = null;
  }

  /// Stops active segment polling/demuxing immediately when translation turns OFF (P1-7).
  void stopCapture() {
    _capturing = false;
    _feedSub?.cancel();
    _feedSub = null;
    _clearActiveSegment();
    _frameToSegmentMeta.clear();
    _queue.clear();
  }

  /// Resets anchor, queue, and cursor cleanly on epoch changes (P1-29).
  void updateEpoch(TranslationEpoch epoch) {
    _resetForEpoch(epoch);
  }

  void _resetForEpoch(TranslationEpoch epoch) {
    final changedSourceOrTrack =
        epoch.sourceGeneration != _epoch.sourceGeneration ||
        epoch.audioTrackEpoch != _epoch.audioTrackEpoch;
    final changedSession = epoch.sessionGeneration != _epoch.sessionGeneration;
    final changedSeek = epoch.seekEpoch != _epoch.seekEpoch;
    _epoch = epoch;
    _anchor = null;
    _clearActiveSegment();
    _frameToSegmentMeta.clear();
    _queue.clear();
    if (changedSourceOrTrack) {
      _highestEmittedSequence = -1;
      _highestDeliveredMediaStartUs = -1;
      _highestDeliveredSegmentComplete = false;
      _nextSequence = _initialSequence ?? (feed.earliestSequence ?? 0);
      _lastEmittedEndUs = const MediaTimeUs(0);
    } else if (changedSeek) {
      // Catching up to the live edge must NEVER replay already-delivered
      // prefixes, nor lose undelivered suffixes of the live-edge segment (P1-6).
      final liveEdgeSeq = feed.latestSequence;
      if (_highestEmittedSequence >= 0) {
        final minSeq = _highestDeliveredSegmentComplete
            ? _highestEmittedSequence + 1
            : _highestEmittedSequence;
        _nextSequence = liveEdgeSeq != null
            ? math.max<int>(minSeq, liveEdgeSeq)
            : minSeq;
      } else if (liveEdgeSeq != null) {
        _nextSequence = liveEdgeSeq;
      }
      _lastEmittedEndUs = const MediaTimeUs(0);
    } else if (changedSession) {
      if (_highestEmittedSequence < 0) {
        _nextSequence = _initialSequence ?? (feed.earliestSequence ?? 0);
      } else {
        final minSeq = _highestDeliveredSegmentComplete
            ? _highestEmittedSequence + 1
            : _highestEmittedSequence;
        final liveEdgeSeq = feed.latestSequence;
        _nextSequence = liveEdgeSeq != null
            ? math.max<int>(minSeq, liveEdgeSeq)
            : minSeq;
      }
      _lastEmittedEndUs = const MediaTimeUs(0);
    } else if (_nextSequence == 0 && feed.earliestSequence != null) {
      _nextSequence = feed.earliestSequence!;
    }
  }

  /// Drains pending frames of the currently demuxed segment into [_queue] while
  /// respecting downstream pause/backpressure so healthy async consumers never
  /// lose frames on 6s+ HLS segments (P1-1). Returns `true` when the active
  /// segment finished draining and the subscriber can advance to the next one.
  bool _drainActiveSegment() {
    while (!_closed && _capturing && _activeSegmentFrames.isNotEmpty) {
      final item = _activeSegmentFrames.first;
      final next = item.frame;
      final frameTooBigAlone =
          next.data.length > _queue.maxBytes ||
          math.max<int>(0, next.durationUs) > _queue.maxDurationUs;
      if (!frameTooBigAlone &&
          !_queue.hasActiveConsumer &&
          !_queue.canAcceptWithoutDrop(next)) {
        // Downstream is paused and bounded queue is full up to 3s/256KiB cap:
        // yield and wait for `onResume` instead of self-overflowing this segment.
        return false;
      }
      _activeSegmentFrames.removeFirst();
      final segSeq = _activeSegmentSequence;
      if (segSeq != null) {
        _frameToSegmentMeta[next.sequence] = (
          segmentSeq: segSeq,
          isLastFrame: item.isLastFrame,
        );
      }
      final admitted = _queue.tryOffer(next);
      if (!admitted) {
        _frameToSegmentMeta.remove(next.sequence);
      }
      if (_queue.hasActiveConsumer) {
        _queue.pumpNow();
      }
    }
    if (_activeSegmentFrames.isEmpty && _activeSegmentSequence != null) {
      final completedSeq = _activeSegmentSequence!;
      final completedEnd = _activeSegmentEndUs;
      _activeSegmentSequence = null;
      _activeSegmentEndUs = null;
      if (completedEnd != null) {
        _lastEmittedEndUs = completedEnd;
      }
      _nextSequence = completedSeq + 1;
      _consumedSegmentCount++;
    }
    return _activeSegmentFrames.isEmpty;
  }

  /// Synchronously reads new segments at or after [nextSequence] without mutating [feed].
  int pollAvailable() {
    if (_closed || !_capturing || _polling) return 0;
    _polling = true;
    try {
      var processed = 0;

      // If a paused consumer fell behind the entire feed window while an older
      // segment was half-drained, drop the expired segment and report a lap gap.
      if (_activeSegmentSequence != null) {
        final earliest = feed.earliestSequence;
        if (earliest != null && _activeSegmentSequence! < earliest) {
          final expiredEnd = _activeSegmentEndUs ?? _lastEmittedEndUs;
          final droppedFrames = _activeSegmentFrames.length;
          final firstAvailable = feed.peekSequence(earliest);
          _clearActiveSegment();
          _lappedGapCount++;
          _queue.offerGap(
            AudioGap(
              epoch: _epoch,
              missedFromUs: expiredEnd,
              missedToUs: firstAvailable?.mediaStartUs ?? expiredEnd,
              droppedFrames: math.max<int>(1, droppedFrames),
              reason: 'hls_cursor_lapped',
            ),
          );
          _nextSequence = earliest;
        } else {
          final hadActive = _activeSegmentSequence != null;
          if (!_drainActiveSegment()) {
            return 0;
          }
          if (hadActive) processed++;
        }
      }

      final snapshot = feed.readFrom(_nextSequence);
      if (snapshot.skippedBefore > 0 && snapshot.segments.isNotEmpty) {
        _lappedGapCount++;
        final firstAvailable = snapshot.segments.first;
        _queue.offerGap(
          AudioGap(
            epoch: _epoch,
            missedFromUs: _lastEmittedEndUs,
            missedToUs: firstAvailable.mediaStartUs,
            droppedFrames: snapshot.skippedBefore,
            reason: 'hls_cursor_lapped',
          ),
        );
        _nextSequence = firstAvailable.sequence;
      }

      for (final segment in snapshot.segments) {
        if (_closed || !_capturing) break;
        if (segment.sequence < _nextSequence) continue;

        if (_anchor == null || segment.discontinuity) {
          final anchor = TimelineAnchor(
            epoch: _epoch,
            sourceTimeUs: SourceTimeUs(segment.mediaStartUs.us),
            mediaTimeUs: segment.mediaStartUs,
            monotonicTimeUs: MonotonicTimeUs(_monotonicClockUs()),
          );
          _anchor = anchor;
          _queue.offerAnchor(anchor);
        }

        final segmentEndUs = MediaTimeUs(
          segment.mediaStartUs.us + math.max<int>(0, segment.durationUs),
        );
        final preparedFrames = <TimedAudioFrame>[];

        if (_extractor != null) {
          final extracted = _extractor(segment, _epoch, _anchor!);
          preparedFrames.addAll(extracted);
        } else {
          final demuxed = _demuxer.demux(
            segment.bytes,
            fallbackSampleRate: segment.format.sampleRate,
            fallbackChannels: segment.format.channels,
          );
          if (!demuxed.supported || demuxed.units.isEmpty) {
            _unsupportedSegmentCount++;
            _queue.offerGap(
              AudioGap(
                epoch: _epoch,
                missedFromUs: segment.mediaStartUs,
                missedToUs: segmentEndUs,
                droppedFrames: 1,
                reason: demuxed.reason.isEmpty
                    ? 'unsupported_hls_container'
                    : demuxed.reason,
              ),
            );
            _lastEmittedEndUs = segmentEndUs;
            _nextSequence = segment.sequence + 1;
            _consumedSegmentCount++;
            processed++;
            continue;
          }
          var cursorUs = segment.mediaStartUs.us;
          var firstUnit = true;
          for (final unit in demuxed.units) {
            if (!_capturing) break;
            _detectedFormat = unit.format;
            AudioFormat emittedFormat = unit.format;
            Uint8List emittedBytes = unit.data;
            final nominalUnitDurationUs = unit.durationUs;
            var frameDurationUs = nominalUnitDurationUs;
            if (_pcmDecoder != null && unit.format != decodedPcmFormat) {
              Uint8List? decoded;
              try {
                decoded = _pcmDecoder(unit.data, unit.format, decodedPcmFormat);
              } catch (_) {
                _queue.offerGap(
                  AudioGap(
                    epoch: _epoch,
                    missedFromUs: MediaTimeUs(cursorUs),
                    missedToUs: MediaTimeUs(cursorUs + nominalUnitDurationUs),
                    droppedFrames: 1,
                    reason: 'hls_decoder_error',
                  ),
                );
                cursorUs += nominalUnitDurationUs;
                firstUnit = false;
                continue;
              }
              if (decoded == null || decoded.isEmpty) {
                cursorUs += nominalUnitDurationUs;
                firstUnit = false;
                continue;
              }
              emittedBytes = decoded;
              emittedFormat = decodedPcmFormat;
              if (decodedPcmFormat.bytesPerSecond > 0) {
                frameDurationUs = math.max<int>(
                  1,
                  (decoded.length * 1000000) ~/ decodedPcmFormat.bytesPerSecond,
                );
              }
            }
            preparedFrames.add(
              TimedAudioFrame(
                epoch: _epoch,
                sequence: ++_frameSequence,
                mediaStartUs: MediaTimeUs(cursorUs),
                durationUs: frameDurationUs,
                format: emittedFormat,
                data: emittedBytes,
                discontinuity: firstUnit && segment.discontinuity,
                anchor: _anchor,
              ),
            );
            // Advance cursor strictly by deterministic nominal ADTS/container duration
            // so re-demuxing after seekEpoch never drifts across watermarks (P1-6).
            cursorUs += nominalUnitDurationUs;
            firstUnit = false;
          }
        }

        if (preparedFrames.isEmpty) {
          _lastEmittedEndUs = segmentEndUs;
          _nextSequence = segment.sequence + 1;
          _consumedSegmentCount++;
          processed++;
          continue;
        }

        final totalFrames = preparedFrames.length;
        final suffixItems = <({TimedAudioFrame frame, bool isLastFrame})>[];
        for (var i = 0; i < totalFrames; i++) {
          final frame = preparedFrames[i];
          if (segment.sequence == _highestEmittedSequence &&
              frame.mediaStartUs.us <= _highestDeliveredMediaStartUs) {
            continue;
          }
          suffixItems.add((frame: frame, isLastFrame: i == totalFrames - 1));
        }

        if (suffixItems.isEmpty) {
          _lastEmittedEndUs = segmentEndUs;
          _nextSequence = segment.sequence + 1;
          if (segment.sequence == _highestEmittedSequence) {
            _highestDeliveredSegmentComplete = true;
          }
          continue;
        }

        _activeSegmentSequence = segment.sequence;
        _activeSegmentEndUs = segmentEndUs;
        _activeSegmentFrames.addAll(suffixItems);

        if (!_drainActiveSegment()) {
          // Consumer paused under backpressure; wait for `onResume` before
          // advancing to later segments.
          break;
        }
        processed++;
      }
      if (_feedEnded && _activeSegmentFrames.isEmpty && !_closed) {
        unawaited(close(flushQueued: true));
      }
      return processed;
    } finally {
      _polling = false;
    }
  }

  /// Convenience helper exposing MPEG-TS / ADTS demuxing directly for tests & diagnostics.
  static ({List<DemuxedAudioUnit> units, bool supported, String reason})
  demuxHlsSegment(Uint8List segmentBytes) =>
      const MpegTsAudioDemuxer().demux(segmentBytes);

  @override
  Future<void> close({bool flushQueued = false}) async {
    if (_closed) {
      if (!flushQueued && !_queue.isClosed) {
        await _queue.close(
          epoch: _epoch,
          reason: 'hls_subscriber_closed',
          flushQueued: false,
        );
      }
      return;
    }
    _closed = true;
    _capturing = false;
    await _feedSub?.cancel();
    _feedSub = null;
    _clearActiveSegment();
    _frameToSegmentMeta.clear();
    await _queue.close(
      epoch: _epoch,
      reason: 'hls_subscriber_closed',
      flushQueued: flushQueued,
    );
  }
}

/// Bridges raw PCM (e.g., FFmpegKit 16kHz mono S16LE loopback/pipe output) into
/// [TimedAudioFrame] units with exact sample counting, [TimelineAnchor], and
/// explicit discontinuity tracking (Phase 2A / ADR-07, P1-30, P1-31, P1-34, P2-10).
final class TimedPcmBridge {
  TimedPcmBridge({
    required TranslationEpoch epoch,
    required TimelineAnchor initialAnchor,
    this.format = AudioFormat.pcm16kMono,
    this.frameDurationMs = 20,
    BoundedAudioQueue? queue,
    int Function()? monotonicClockUs,
  }) : _epoch = epoch,
       _anchor = initialAnchor,
       _queue = queue ?? BoundedAudioQueue(),
       _monotonicClockUs = monotonicClockUs ?? TranslationMonotonicClock.nowUs {
    // Explicit runtime validation (never assert-only) to prevent `_bytesPerChunk == 0` (P2-10).
    if (format.encoding != AudioEncoding.pcmS16le &&
        format.encoding != AudioEncoding.pcmF32) {
      throw ArgumentError.value(
        format.encoding,
        'format.encoding',
        'TimedPcmBridge requires uncompressed PCM encoding',
      );
    }
    if (format.sampleRate <= 0) {
      throw ArgumentError.value(
        format.sampleRate,
        'format.sampleRate',
        'must be > 0',
      );
    }
    if (format.channels <= 0) {
      throw ArgumentError.value(
        format.channels,
        'format.channels',
        'must be > 0',
      );
    }
    if (frameDurationMs <= 0) {
      throw ArgumentError.value(
        frameDurationMs,
        'frameDurationMs',
        'must be > 0',
      );
    }
    _samplesPerFrame = (format.sampleRate * frameDurationMs) ~/ 1000;
    _bytesPerSampleFrame = format.bytesPerSample * format.channels;
    _bytesPerChunk = _samplesPerFrame * _bytesPerSampleFrame;
    if (_samplesPerFrame <= 0 ||
        _bytesPerSampleFrame <= 0 ||
        _bytesPerChunk <= 0) {
      throw ArgumentError(
        'Invalid PCM chunk configuration: samplesPerFrame=$_samplesPerFrame, '
        'bytesPerChunk=$_bytesPerChunk',
      );
    }
    // Enqueue initial anchor on the authoritative single-subscription queue so
    // it is delivered cleanly on `onListen` / before the first frame (P1-31).
    _queue.offerAnchor(_anchor);
  }

  final AudioFormat format;
  final int frameDurationMs;
  final BoundedAudioQueue _queue;
  final int Function() _monotonicClockUs;

  late final int _samplesPerFrame;
  late final int _bytesPerSampleFrame;
  late final int _bytesPerChunk;

  TranslationEpoch _epoch;
  TimelineAnchor _anchor;
  int _samplesSinceAnchor = 0;
  int _totalSamplesEmitted = 0;
  int _sequence = 0;
  bool _pendingDiscontinuity = false;
  bool _closed = false;

  final _FlvByteBuffer _remainder = _FlvByteBuffer();

  BoundedAudioQueue get queue => _queue;
  TranslationEpoch get epoch => _epoch;
  TimelineAnchor get anchor => _anchor;
  int get totalSamplesEmitted => _totalSamplesEmitted;
  int get bytesPerChunk => _bytesPerChunk;
  int get samplesPerFrame => _samplesPerFrame;

  /// Exact normalized `MediaTimeUs` corresponding to the next sample to emit.
  MediaTimeUs get nextMediaTimeUs => MediaTimeUs(
    _anchor.mediaTimeUs.us +
        (_samplesSinceAnchor * 1000000) ~/ format.sampleRate,
  );

  /// Updates the epoch (e.g., seek or audio track switch) and re-anchors cleanly.
  void resetEpoch({
    required TranslationEpoch epoch,
    required TimelineAnchor anchor,
  }) {
    _epoch = epoch;
    _anchor = anchor;
    _samplesSinceAnchor = 0;
    _pendingDiscontinuity = true;
    _remainder.clear();
    _queue.clear();
    _queue.offerAnchor(anchor);
  }

  /// Replays the current anchor explicitly (e.g., when a new consumer attaches).
  void replayAnchor() {
    if (_closed) return;
    _queue.offerAnchor(_anchor);
  }

  /// Marks an upstream discontinuity (reconnect, packet drop, seek) and re-anchors
  /// sample counting without losing PTS alignment.
  void markDiscontinuity({
    required MediaTimeUs newMediaStartUs,
    SourceTimeUs? newSourceTimeUs,
    String reason = 'pcm_discontinuity',
  }) {
    if (_closed) return;
    final expectedUs = nextMediaTimeUs;
    _remainder.clear();
    if (newMediaStartUs.us != expectedUs.us) {
      _queue.offerGap(
        AudioGap(
          epoch: _epoch,
          missedFromUs: expectedUs,
          missedToUs: newMediaStartUs,
          droppedFrames: 0,
          reason: reason,
        ),
      );
    }
    _anchor = TimelineAnchor(
      epoch: _epoch,
      sourceTimeUs: newSourceTimeUs ?? SourceTimeUs(newMediaStartUs.us),
      mediaTimeUs: newMediaStartUs,
      monotonicTimeUs: MonotonicTimeUs(_monotonicClockUs()),
      playbackRate: _anchor.playbackRate,
      isLiveEdge: _anchor.isLiveEdge,
    );
    _samplesSinceAnchor = 0;
    _pendingDiscontinuity = true;
    _queue.offerAnchor(_anchor);
  }

  /// Accepts raw PCM bytes of arbitrary length, slices them into aligned
  /// [TimedAudioFrame] chunks with exact integer-microsecond timestamps, and
  /// offers them non-blockingly into [queue].
  int pushPcmBytes(Uint8List pcmBytes) {
    if (_closed || pcmBytes.isEmpty) return 0;
    _remainder.append(pcmBytes);

    var emitted = 0;
    while (_remainder.length >= _bytesPerChunk) {
      final chunk = _remainder.take(_bytesPerChunk);
      final startUs = nextMediaTimeUs;
      final endSamples = _samplesSinceAnchor + _samplesPerFrame;
      final endUs =
          _anchor.mediaTimeUs.us + (endSamples * 1000000) ~/ format.sampleRate;
      final durationUs = math.max<int>(1, endUs - startUs.us);

      final frame = TimedAudioFrame(
        epoch: _epoch,
        sequence: ++_sequence,
        mediaStartUs: startUs,
        durationUs: durationUs,
        format: format,
        data: chunk,
        discontinuity: _pendingDiscontinuity,
        sampleIndex: _totalSamplesEmitted,
        anchor: _anchor,
      );

      _pendingDiscontinuity = false;
      _samplesSinceAnchor = endSamples;
      _totalSamplesEmitted += _samplesPerFrame;
      _queue.tryOffer(frame);
      emitted++;
    }
    return emitted;
  }

  /// Flushes any remaining whole samples at end-of-stream (P1-34).
  bool flushPartial({bool padToFullFrame = false}) {
    if (_closed || _remainder.length < _bytesPerSampleFrame) return false;
    final alignedBytes =
        (_remainder.length ~/ _bytesPerSampleFrame) * _bytesPerSampleFrame;
    if (alignedBytes <= 0) return false;
    final raw = _remainder.take(alignedBytes);
    _remainder.clear();

    final sampleCount = alignedBytes ~/ _bytesPerSampleFrame;
    final Uint8List payload;
    final int frameSamples;
    if (padToFullFrame && alignedBytes < _bytesPerChunk) {
      payload = Uint8List(_bytesPerChunk);
      payload.setRange(0, alignedBytes, raw);
      frameSamples = _samplesPerFrame;
    } else {
      payload = raw;
      frameSamples = sampleCount;
    }

    final startUs = nextMediaTimeUs;
    final endSamples = _samplesSinceAnchor + frameSamples;
    final endUs =
        _anchor.mediaTimeUs.us + (endSamples * 1000000) ~/ format.sampleRate;
    final durationUs = math.max<int>(1, endUs - startUs.us);

    final frame = TimedAudioFrame(
      epoch: _epoch,
      sequence: ++_sequence,
      mediaStartUs: startUs,
      durationUs: durationUs,
      format: format,
      data: payload,
      discontinuity: _pendingDiscontinuity,
      sampleIndex: _totalSamplesEmitted,
      anchor: _anchor,
    );
    _pendingDiscontinuity = false;
    _samplesSinceAnchor = endSamples;
    _totalSamplesEmitted += frameSamples;
    return _queue.tryOffer(frame);
  }

  /// Gracefully finalizes input by flushing remaining aligned PCM samples and
  /// delivering them before signalling end-of-stream (P1-34).
  Future<void> finishInput({String reason = 'pcm_eof'}) async {
    if (_closed) return;
    flushPartial();
    _queue.pumpNow();
    await close(reason: reason, flushRemaining: true);
  }

  /// Closes the bridge. When [flushRemaining] is `true`, flushes remaining
  /// aligned PCM samples before closing; when `false` (cancellation), drops them.
  Future<void> close({
    String reason = 'pcm_bridge_closed',
    bool flushRemaining = false,
  }) async {
    if (_closed) return;
    if (flushRemaining) {
      flushPartial();
    }
    _closed = true;
    _remainder.clear();
    await _queue.close(
      epoch: _epoch,
      reason: reason,
      flushQueued: flushRemaining,
    );
  }
}

/// Local media / VOD / FFmpeg PCM-backed [AudioSource] built atop [TimedPcmBridge]
/// (P1-7, P1-29, P1-30, P1-31, P1-34).
final class LocalMediaAudioSource implements AudioSource {
  LocalMediaAudioSource({
    this.format = AudioFormat.pcm16kMono,
    this.frameDurationMs = 20,
    this.sourceKind = AudioSourceKind.localMedia,
    this.hasReliableMediaPts = true,
    this.supportsTimeshift = true,
    this.supportsSeparatedDashAudio = false,
    int maxQueueDurationUs = BoundedAudioQueue.defaultMaxDurationUs,
    int maxQueueBytes = BoundedAudioQueue.defaultMaxBytes,
    this.onCaptureStopped,
    int Function()? monotonicClockUs,
  }) : _queue = BoundedAudioQueue(
         maxDurationUs: maxQueueDurationUs,
         maxBytes: maxQueueBytes,
       ),
       _monotonicClockUs = monotonicClockUs ?? TranslationMonotonicClock.nowUs;

  final AudioFormat format;
  final int frameDurationMs;
  final AudioSourceKind sourceKind;
  final bool hasReliableMediaPts;
  final bool supportsTimeshift;
  final bool supportsSeparatedDashAudio;
  final void Function()? onCaptureStopped;
  final BoundedAudioQueue _queue;
  final int Function() _monotonicClockUs;

  TimedPcmBridge? _bridge;
  MediaTimeUs _currentMediaPositionUs = const MediaTimeUs(0);
  bool _capturing = false;
  bool _closed = false;

  TimedPcmBridge? get bridge => _bridge;
  bool get isCapturing => _capturing && !_closed;
  MediaTimeUs get currentMediaPositionUs => _currentMediaPositionUs;

  /// Updates the media seek position so reopening after a seek anchors at the
  /// actual playback position rather than resetting to 0 (P1-29).
  void setMediaPosition(MediaTimeUs positionUs) {
    _currentMediaPositionUs = positionUs;
  }

  @override
  AudioSourceCapabilities get capabilities => AudioSourceCapabilities(
    kind: sourceKind,
    supportedFormats: [format],
    hasReliableMediaPts: hasReliableMediaPts,
    requiresZeroExtraUpstream: true,
    supportsTimeshift: supportsTimeshift,
    supportsSeparatedDashAudio: supportsSeparatedDashAudio,
  );

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed) {
      return Stream<AudioEvent>.value(
        AudioSourceEnded(epoch: request.epoch, reason: 'already_closed'),
      );
    }
    _queue.clear();
    final anchor = TimelineAnchor(
      epoch: request.epoch,
      sourceTimeUs: SourceTimeUs(_currentMediaPositionUs.us),
      mediaTimeUs: _currentMediaPositionUs,
      monotonicTimeUs: MonotonicTimeUs(_monotonicClockUs()),
      isLiveEdge: sourceKind != AudioSourceKind.localMedia,
    );
    _bridge = TimedPcmBridge(
      epoch: request.epoch,
      initialAnchor: anchor,
      format: format,
      frameDurationMs: request.frameDurationMs > 0
          ? request.frameDurationMs
          : frameDurationMs,
      queue: _queue,
      monotonicClockUs: _monotonicClockUs,
    );
    _capturing = true;
    return _queue.reopenStream(
      onListen: () {
        if (!_closed) _capturing = true;
      },
      onCancel: stopCapture,
    );
  }

  /// Deactivates capture immediately when translation turns OFF (P1-7).
  void stopCapture() {
    _capturing = false;
    _queue.clear();
    onCaptureStopped?.call();
  }

  /// Pushes decoded PCM bytes into the active [TimedPcmBridge] (no-op when OFF).
  int pushPcm(Uint8List pcmBytes) {
    if (!_capturing || _closed) return 0;
    final count = _bridge?.pushPcmBytes(pcmBytes) ?? 0;
    if (_bridge != null) {
      _currentMediaPositionUs = _bridge!.nextMediaTimeUs;
    }
    return count;
  }

  /// Signals graceful end-of-input, flushing any trailing aligned PCM samples (P1-34).
  Future<void> finishInput({
    String reason = 'local_media_eof',
    bool unexpected = false,
  }) async {
    if (_closed) return;
    _closed = true;
    _capturing = false;
    if (unexpected) {
      await _queue.close(epoch: _bridge?.epoch ?? const TranslationEpoch(),
          reason: reason, unexpected: true);
      await _bridge?.close();
      return;
    }
    await _bridge?.finishInput(reason: reason);
    if (!_queue.isClosed) {
      await _queue.close(reason: reason, flushQueued: true);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _capturing = false;
    await _bridge?.close(flushRemaining: false);
    if (!_queue.isClosed) {
      await _queue.close(reason: 'local_media_closed');
    }
  }
}

/// Sentinel [AudioSource] returned when the active playback mode cannot supply
/// synchronized audio (e.g., DLNA cast or standalone mpv without audio tap).
final class UnavailableAudioSource implements AudioSource {
  const UnavailableAudioSource({this.reason = 'no_audio_source'});

  final String reason;

  @override
  AudioSourceCapabilities get capabilities =>
      AudioSourceCapabilities.unavailable;

  @override
  Stream<AudioEvent> open(AudioRequest request) => Stream<AudioEvent>.value(
    AudioSourceEnded(epoch: request.epoch, reason: reason, unexpected: false),
  );

  @override
  Future<void> close() async {}
}

/// Context passed into [AudioSourceResolver.resolve] describing available backends.
final class AudioSourceContext {
  const AudioSourceContext({
    this.streamUri,
    this.streamLabel = '',
    this.isStandaloneWindow = false,
    this.isDlnaCast = false,
    this.isTimeshiftOrRewind = false,
    this.playerPcmSource,
    this.flvTap,
    this.hlsSubscriber,
    this.localMediaSource,
  });

  final Uri? streamUri;
  final String streamLabel;
  final bool isStandaloneWindow;
  final bool isDlnaCast;
  final bool isTimeshiftOrRewind;
  final AudioSource? playerPcmSource;
  final FlvAudioTagTap? flvTap;
  final HlsAudioSubscriber? hlsSubscriber;
  final AudioSource? localMediaSource;
}

/// Result of capability-driven audio source selection.
final class AudioSourceResolution {
  const AudioSourceResolution({
    required this.source,
    required this.kind,
    this.unavailableReason,
  });

  final AudioSource source;
  final AudioSourceKind kind;
  final TranslationStateReason? unavailableReason;

  bool get isAvailable => kind != AudioSourceKind.unavailable;
}

/// Capability-driven audio source resolver enforcing zero-extra-connection priority:
/// `PlayerPcm > FlvAudioTagTap > HlsAudioSubscriber > LocalMedia > Unavailable`.
final class AudioSourceResolver {
  const AudioSourceResolver();

  AudioSourceResolution resolve(AudioSourceContext context) {
    final playerPcm = context.playerPcmSource;
    if (playerPcm != null && playerPcm.capabilities.isAvailable) {
      return AudioSourceResolution(
        source: playerPcm,
        kind: AudioSourceKind.playerPcm,
      );
    }

    if (context.isDlnaCast || context.isStandaloneWindow) {
      return const AudioSourceResolution(
        source: UnavailableAudioSource(reason: 'standalone_or_cast_no_audio'),
        kind: AudioSourceKind.unavailable,
        unavailableReason: TranslationStateReason.standaloneOrCastNoAudio,
      );
    }

    final lowerPath = context.streamUri?.path.toLowerCase() ?? '';
    final lowerLabel = context.streamLabel.toLowerCase();
    final isLocalFile = context.streamUri?.scheme == 'file';
    final isFlv = lowerLabel.contains('flv') || lowerPath.endsWith('.flv');
    final isHls =
        lowerLabel.contains('hls') ||
        lowerLabel == 'ts' ||
        lowerLabel == 'fmp4' ||
        lowerPath.endsWith('.m3u8');

    if (isLocalFile &&
        context.localMediaSource != null &&
        context.localMediaSource!.capabilities.isAvailable) {
      return AudioSourceResolution(
        source: context.localMediaSource!,
        kind: AudioSourceKind.localMedia,
      );
    }

    if (context.isTimeshiftOrRewind) {
      if (context.localMediaSource != null &&
          context.localMediaSource!.capabilities.supportsTimeshift) {
        return AudioSourceResolution(
          source: context.localMediaSource!,
          kind: context.localMediaSource!.capabilities.kind,
        );
      }
      return const AudioSourceResolution(
        source: UnavailableAudioSource(reason: 'timeshift_requires_player_pcm'),
        kind: AudioSourceKind.unavailable,
        unavailableReason: TranslationStateReason.noAudioSource,
      );
    }

    if (context.flvTap != null &&
        context.flvTap!.capabilities.isAvailable &&
        (isFlv || context.hlsSubscriber == null)) {
      return AudioSourceResolution(
        source: context.flvTap!,
        kind: AudioSourceKind.flvAudioTap,
      );
    }

    if (context.hlsSubscriber != null &&
        context.hlsSubscriber!.capabilities.isAvailable &&
        (isHls || context.flvTap == null)) {
      return AudioSourceResolution(
        source: context.hlsSubscriber!,
        kind: AudioSourceKind.hlsSegment,
      );
    }

    if (context.localMediaSource != null &&
        context.localMediaSource!.capabilities.isAvailable) {
      return AudioSourceResolution(
        source: context.localMediaSource!,
        kind: context.localMediaSource!.capabilities.kind,
      );
    }

    return const AudioSourceResolution(
      source: UnavailableAudioSource(reason: 'no_audio_source'),
      kind: AudioSourceKind.unavailable,
      unavailableReason: TranslationStateReason.noAudioSource,
    );
  }
}

/// Output of one [ZeroBloatLocalVad] analysis frame.
final class VadDecision {
  const VadDecision({
    required this.isSpeech,
    required this.rmsEnergy,
    required this.dbfs,
    required this.zeroCrossingRate,
    required this.speechProbability,
    required this.consecutiveSilenceUs,
    required this.isEndOfSpeech,
    this.isEvaluated = true,
  });

  final bool isSpeech;
  final double rmsEnergy;
  final double dbfs;
  final double zeroCrossingRate;
  final double speechProbability;
  final int consecutiveSilenceUs;
  final bool isEndOfSpeech;
  final bool isEvaluated;
}

/// Pure-Dart energy + zero-crossing-rate (ZCR) lightweight VAD for `PureLive Standard`.
///
/// Ships with **0 ONNX / 0 native binary overhead** (ADR-15 / R3).
/// Evaluates ONLY uncompressed PCM frames (`pcmS16le` / `pcmF32`) and resets
/// state cleanly on audio gaps, discontinuities, and epoch transitions (P1-40).
final class ZeroBloatLocalVad {
  ZeroBloatLocalVad({
    this.level = SilenceGateLevel.standard,
    this.onsetFrames = 2,
    this.hangoverUs = 360000, // 360 ms speech hangover
    this.endOfSpeechSilenceUs = 600000, // 600 ms triggers end-of-speech
  });

  final SilenceGateLevel level;
  final int onsetFrames;
  final int hangoverUs;
  final int endOfSpeechSilenceUs;

  double _noiseFloorRms = 0.004;
  int _consecutiveSpeechCandidate = 0;
  int _consecutiveSilenceUs = 0;
  bool _inSpeech = false;
  TranslationEpoch? _lastEpoch;

  double get noiseFloorRms => _noiseFloorRms;
  bool get isInSpeech => _inSpeech;
  int get consecutiveSilenceUs => _consecutiveSilenceUs;

  /// Returns `true` only for uncompressed PCM frames that this VAD can evaluate.
  static bool canEvaluate(TimedAudioFrame frame) =>
      frame.format.encoding == AudioEncoding.pcmS16le ||
      frame.format.encoding == AudioEncoding.pcmF32;

  void reset() {
    _noiseFloorRms = 0.004;
    _consecutiveSpeechCandidate = 0;
    _consecutiveSilenceUs = 0;
    _inSpeech = false;
  }

  /// Resets speech/hangover state on upstream [AudioGap]s (P1-40).
  void onGap(AudioGap gap) {
    _consecutiveSpeechCandidate = 0;
    _consecutiveSilenceUs = 0;
    _inSpeech = false;
    _lastEpoch = gap.epoch;
  }

  /// Analyzes a decoded PCM [TimedAudioFrame].
  ///
  /// Refuses to fabricate RMS=1.0 on compressed AAC/Opus frames: throws
  /// [ArgumentError] unless [canEvaluate] is true. Automatically resets on
  /// epoch change or discontinuity (P1-40).
  VadDecision processFrame(TimedAudioFrame frame) {
    if (!canEvaluate(frame)) {
      throw ArgumentError.value(
        frame.format.encoding,
        'frame.format.encoding',
        'ZeroBloatLocalVad requires decoded PCM (pcmS16le or pcmF32); '
            'never pass compressed ${frame.format.encoding.name} frames',
      );
    }
    if (frame.discontinuity ||
        (_lastEpoch != null && _lastEpoch != frame.epoch)) {
      reset();
    }
    _lastEpoch = frame.epoch;

    if (frame.format.encoding == AudioEncoding.pcmF32) {
      return _processFloat32(
        frame.data,
        sampleRate: frame.format.sampleRate,
        channels: frame.format.channels,
        durationUs: frame.durationUs,
      );
    }
    return processPcm16(
      frame.data,
      sampleRate: frame.format.sampleRate,
      channels: frame.format.channels,
      durationUs: frame.durationUs,
    );
  }

  /// Analyzes raw signed 16-bit little-endian PCM bytes.
  VadDecision processPcm16(
    Uint8List pcmBytes, {
    int sampleRate = 16000,
    int channels = 1,
    int? durationUs,
  }) {
    final stride = math.max<int>(1, channels);
    final totalSamples = pcmBytes.length ~/ 2;
    final frameCount = totalSamples ~/ stride;
    final effectiveDurationUs =
        durationUs ??
        (sampleRate > 0 ? (frameCount * 1000000) ~/ sampleRate : 20000);
    if (frameCount <= 0) {
      return _finalize(rms: 0.0, zcr: 0.0, durationUs: effectiveDurationUs);
    }

    final view = ByteData.sublistView(pcmBytes);
    var sumSquares = 0.0;
    var zeroCrossings = 0;
    var prevSample = 0.0;

    for (var i = 0; i < frameCount; i++) {
      final raw = view.getInt16(i * stride * 2, Endian.little);
      final normalized = raw / 32768.0;
      sumSquares += normalized * normalized;
      if (i > 0 &&
          ((normalized >= 0 && prevSample < 0) ||
              (normalized < 0 && prevSample >= 0))) {
        zeroCrossings++;
      }
      prevSample = normalized;
    }

    final rms = math.sqrt(sumSquares / frameCount);
    final zcr = frameCount > 1 ? zeroCrossings / (frameCount - 1) : 0.0;
    return _finalize(rms: rms, zcr: zcr, durationUs: effectiveDurationUs);
  }

  VadDecision _processFloat32(
    Uint8List pcmBytes, {
    int sampleRate = 16000,
    int channels = 1,
    int? durationUs,
  }) {
    final stride = math.max<int>(1, channels);
    final totalSamples = pcmBytes.length ~/ 4;
    final frameCount = totalSamples ~/ stride;
    final effectiveDurationUs =
        durationUs ??
        (sampleRate > 0 ? (frameCount * 1000000) ~/ sampleRate : 20000);
    if (frameCount <= 0) {
      return _finalize(rms: 0.0, zcr: 0.0, durationUs: effectiveDurationUs);
    }

    final view = ByteData.sublistView(pcmBytes);
    var sumSquares = 0.0;
    var zeroCrossings = 0;
    var prevSample = 0.0;

    for (var i = 0; i < frameCount; i++) {
      final sample = view.getFloat32(i * stride * 4, Endian.little);
      final normalized = sample.isFinite ? sample.clamp(-1.0, 1.0) : 0.0;
      sumSquares += normalized * normalized;
      if (i > 0 &&
          ((normalized >= 0 && prevSample < 0) ||
              (normalized < 0 && prevSample >= 0))) {
        zeroCrossings++;
      }
      prevSample = normalized;
    }

    final rms = math.sqrt(sumSquares / frameCount);
    final zcr = frameCount > 1 ? zeroCrossings / (frameCount - 1) : 0.0;
    return _finalize(rms: rms, zcr: zcr, durationUs: effectiveDurationUs);
  }

  VadDecision _finalize({
    required double rms,
    required double zcr,
    required int durationUs,
  }) {
    final dbfs = rms <= 1e-9 ? -120.0 : 20.0 * (math.log(rms) / math.ln10);
    final minAbsRms = level == SilenceGateLevel.strict ? 0.022 : 0.012;
    final snrMultiplier = level == SilenceGateLevel.strict ? 2.6 : 1.9;
    final minZcr = level == SilenceGateLevel.strict ? 0.015 : 0.008;
    final maxZcr = level == SilenceGateLevel.strict ? 0.42 : 0.55;

    final energyThreshold = math.max(minAbsRms, _noiseFloorRms * snrMultiplier);
    final energyPass = rms >= energyThreshold;
    final zcrPass = zcr >= minZcr && zcr <= maxZcr;
    final rawSpeech = energyPass && zcrPass;

    if (!rawSpeech) {
      _noiseFloorRms = (_noiseFloorRms * 0.96) + (rms * 0.04);
      _noiseFloorRms = _noiseFloorRms.clamp(0.0005, 0.06);
    }

    var isEndOfSpeech = false;
    if (rawSpeech) {
      _consecutiveSpeechCandidate++;
      _consecutiveSilenceUs = 0;
      if (_consecutiveSpeechCandidate >= onsetFrames) {
        _inSpeech = true;
      }
    } else {
      _consecutiveSpeechCandidate = 0;
      _consecutiveSilenceUs += math.max<int>(0, durationUs);
      if (_inSpeech && _consecutiveSilenceUs >= hangoverUs) {
        _inSpeech = false;
        if (_consecutiveSilenceUs >= endOfSpeechSilenceUs) {
          isEndOfSpeech = true;
        }
      } else if (!_inSpeech &&
          _consecutiveSilenceUs >= endOfSpeechSilenceUs &&
          _consecutiveSilenceUs - math.max<int>(0, durationUs) <
              endOfSpeechSilenceUs) {
        isEndOfSpeech = true;
      }
    }

    final snrRatio = energyThreshold > 0 ? (rms / energyThreshold) : 0.0;
    final prob = rawSpeech
        ? (0.55 + (snrRatio - 1.0).clamp(0.0, 2.0) * 0.22).clamp(0.0, 0.99)
        : (_inSpeech ? 0.45 : (snrRatio * 0.35).clamp(0.0, 0.35));

    return VadDecision(
      isSpeech: _inSpeech,
      rmsEnergy: rms,
      dbfs: dbfs,
      zeroCrossingRate: zcr,
      speechProbability: prob,
      consecutiveSilenceUs: _consecutiveSilenceUs,
      isEndOfSpeech: isEndOfSpeech,
    );
  }
}

/// Compact sliding byte buffer avoiding repeated full-array reallocations during streaming parse.
final class _FlvByteBuffer {
  Uint8List _buffer = Uint8List(0);
  int _readOffset = 0;
  int _writeOffset = 0;

  int get length => _writeOffset - _readOffset;

  void append(Uint8List data) {
    if (data.isEmpty) return;
    final needed = length + data.length;
    if (_buffer.length - _writeOffset < data.length) {
      if (_readOffset > 0 && _buffer.length >= needed) {
        _buffer.setRange(0, length, _buffer, _readOffset);
        _writeOffset = length;
        _readOffset = 0;
      } else {
        var nextCapacity = math.max<int>(256, _buffer.length * 2);
        while (nextCapacity < needed) {
          nextCapacity *= 2;
        }
        final next = Uint8List(nextCapacity);
        if (length > 0) {
          next.setRange(0, length, _buffer, _readOffset);
        }
        _writeOffset = length;
        _readOffset = 0;
        _buffer = next;
      }
    }
    _buffer.setRange(_writeOffset, _writeOffset + data.length, data);
    _writeOffset += data.length;
  }

  Uint8List peek(int count) =>
      Uint8List.sublistView(_buffer, _readOffset, _readOffset + count);

  Uint8List take(int count) {
    final slice = Uint8List.fromList(
      Uint8List.sublistView(_buffer, _readOffset, _readOffset + count),
    );
    consume(count);
    return slice;
  }

  void consume(int count) {
    _readOffset += count;
    if (_readOffset >= _writeOffset) {
      _readOffset = 0;
      _writeOffset = 0;
    }
  }

  void clear({bool release = false}) {
    if (release) _buffer = Uint8List(0);
    _readOffset = 0;
    _writeOffset = 0;
  }
}
