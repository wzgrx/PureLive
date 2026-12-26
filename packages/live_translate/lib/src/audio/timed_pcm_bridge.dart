import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/audio/bounded_audio_queue.dart';
import 'package:live_translate/src/audio/flv_byte_buffer.dart';
import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Bridges raw PCM (e.g., FFmpeg 16 kHz mono S16LE pipe/loopback output) into
/// [TimedAudioFrame] units with exact integer-microsecond sample counting and
/// explicit discontinuity tracking.
final class TimedPcmBridge {
  /// Creates a timed PCM bridge anchored at [initialAnchor].
  new({
    required this._epoch,
    required TimelineAnchor initialAnchor,
    this.format = AudioFormat.pcm16kMono,
    this.frameDurationMs = 20,
    BoundedAudioQueue? queue,
    int Function()? monotonicClockUs,
  }) : _anchor = initialAnchor,
       _queue = queue ?? BoundedAudioQueue(),
       _monotonicClockUs = monotonicClockUs ?? TranslationClock.nowUs {
    if (format.encoding != AudioEncoding.pcmS16le && format.encoding != AudioEncoding.pcmF32) {
      throw ArgumentError.value(
        format.encoding,
        'format.encoding',
        'TimedPcmBridge requires uncompressed PCM encoding',
      );
    }
    if (format.sampleRate <= 0) throw ArgumentError.value(format.sampleRate, 'format.sampleRate', 'must be > 0');
    if (format.channels <= 0) throw ArgumentError.value(format.channels, 'format.channels', 'must be > 0');
    if (frameDurationMs <= 0) throw ArgumentError.value(frameDurationMs, 'frameDurationMs', 'must be > 0');

    _samplesPerFrame = (format.sampleRate * frameDurationMs) ~/ 1000;
    _bytesPerSampleFrame = format.bytesPerSample * format.channels;
    _bytesPerChunk = _samplesPerFrame * _bytesPerSampleFrame;
    if (_samplesPerFrame <= 0 || _bytesPerSampleFrame <= 0 || _bytesPerChunk <= 0) {
      throw ArgumentError(
        'Invalid PCM chunk configuration: samplesPerFrame=$_samplesPerFrame, bytesPerChunk=$_bytesPerChunk',
      );
    }
    _queue.offerAnchor(_anchor);
  }

  /// Uncompressed PCM format.
  final AudioFormat format;

  /// Target frame duration in milliseconds.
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

  final SlidingByteBuffer _remainder = SlidingByteBuffer();

  /// Underlying bounded audio queue.
  BoundedAudioQueue get queue => _queue;

  /// Active generation epoch.
  TranslationEpoch get epoch => _epoch;

  /// Active timeline anchor.
  TimelineAnchor get anchor => _anchor;

  /// Total samples emitted across all anchors.
  int get totalSamplesEmitted => _totalSamplesEmitted;

  /// Exact bytes per full frame chunk.
  int get bytesPerChunk => _bytesPerChunk;

  /// Exact samples per channel per frame chunk.
  int get samplesPerFrame => _samplesPerFrame;

  /// Exact normalized [MediaTimeUs] corresponding to the next sample to emit.
  MediaTimeUs get nextMediaTimeUs =>
      MediaTimeUs(_anchor.mediaTimeUs.us + (_samplesSinceAnchor * 1000000) ~/ format.sampleRate);

  /// Updates the epoch and re-anchors sample counting cleanly.
  void resetEpoch({required TranslationEpoch epoch, required TimelineAnchor anchor}) {
    _epoch = epoch;
    _anchor = anchor;
    _samplesSinceAnchor = 0;
    _pendingDiscontinuity = true;
    _remainder.clear();
    _queue
      ..clear()
      ..offerAnchor(anchor);
  }

  /// Replays the current anchor explicitly.
  void replayAnchor() {
    if (_closed) return;
    _queue.offerAnchor(_anchor);
  }

  /// Marks an upstream discontinuity and re-anchors sample counting without PTS drift.
  void markDiscontinuity({
    required MediaTimeUs newMediaStartUs,
    SourceTimeUs? newSourceTimeUs,
    String reason = 'pcm_discontinuity',
  }) {
    if (_closed) return;
    final expectedUs = nextMediaTimeUs;
    _remainder.clear();
    if (newMediaStartUs.us != expectedUs.us) {
      _queue.offerGap(AudioGap(epoch: _epoch, missedFromUs: expectedUs, missedToUs: newMediaStartUs, reason: reason));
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

  /// Slices arbitrary raw [pcmBytes] into aligned [TimedAudioFrame] chunks.
  int pushPcmBytes(Uint8List pcmBytes) {
    if (_closed || pcmBytes.isEmpty) return 0;
    _remainder.append(pcmBytes);

    var emitted = 0;
    while (_remainder.length >= _bytesPerChunk) {
      final chunk = _remainder.take(_bytesPerChunk);
      final startUs = nextMediaTimeUs;
      final endSamples = _samplesSinceAnchor + _samplesPerFrame;
      final endUs = _anchor.mediaTimeUs.us + (endSamples * 1000000) ~/ format.sampleRate;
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

  /// Flushes any remaining whole PCM samples at end-of-stream.
  bool flushPartial({bool padToFullFrame = false}) {
    if (_closed || _remainder.length < _bytesPerSampleFrame) return false;
    final alignedBytes = (_remainder.length ~/ _bytesPerSampleFrame) * _bytesPerSampleFrame;
    if (alignedBytes <= 0) return false;
    final raw = _remainder.take(alignedBytes);
    _remainder.clear();

    final sampleCount = alignedBytes ~/ _bytesPerSampleFrame;
    final Uint8List payload;
    final int frameSamples;
    if (padToFullFrame && alignedBytes < _bytesPerChunk) {
      payload = Uint8List(_bytesPerChunk)..setRange(0, alignedBytes, raw);
      frameSamples = _samplesPerFrame;
    } else {
      payload = raw;
      frameSamples = sampleCount;
    }

    final startUs = nextMediaTimeUs;
    final endSamples = _samplesSinceAnchor + frameSamples;
    final endUs = _anchor.mediaTimeUs.us + (endSamples * 1000000) ~/ format.sampleRate;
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

  /// Gracefully finalizes input, flushing remaining aligned PCM samples before EOF.
  Future<void> finishInput({String reason = 'pcm_eof'}) async {
    if (_closed) return;
    flushPartial();
    _queue.pumpNow();
    await close(reason: reason, flushRemaining: true);
  }

  /// Closes the bridge, optionally flushing remaining aligned PCM samples.
  Future<void> close({String reason = 'pcm_bridge_closed', bool flushRemaining = false}) async {
    if (_closed) return;
    if (flushRemaining) flushPartial();
    _closed = true;
    _remainder.clear();
    await _queue.close(epoch: _epoch, reason: reason, flushQueued: flushRemaining);
  }
}

/// Local media / VOD / FFmpeg PCM-backed [AudioSource] built atop [TimedPcmBridge].
final class LocalMediaAudioSource implements AudioSource {
  /// Creates a local PCM audio source.
  new({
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
  }) : _queue = BoundedAudioQueue(maxDurationUs: maxQueueDurationUs, maxBytes: maxQueueBytes),
       _monotonicClockUs = monotonicClockUs ?? TranslationClock.nowUs;

  /// Emitted PCM format.
  final AudioFormat format;

  /// Default frame chunk duration in milliseconds.
  final int frameDurationMs;

  /// Reported [AudioSourceKind].
  final AudioSourceKind sourceKind;

  /// Whether emitted media PTS is reliable.
  final bool hasReliableMediaPts;

  /// Whether off-live-edge seek/timeshift capture is supported.
  final bool supportsTimeshift;

  /// Whether separated DASH audio streams are supported.
  final bool supportsSeparatedDashAudio;

  /// Optional callback fired when capture stops.
  final void Function()? onCaptureStopped;
  final BoundedAudioQueue _queue;
  final int Function() _monotonicClockUs;

  TimedPcmBridge? _bridge;
  MediaTimeUs _currentMediaPositionUs = const MediaTimeUs(0);
  bool _capturing = false;
  bool _closed = false;

  /// Active PCM bridge, if opened.
  TimedPcmBridge? get bridge => _bridge;

  /// Whether capture is currently active.
  bool get isCapturing => _capturing && !_closed;

  /// Current tracked media position in microseconds.
  MediaTimeUs get currentMediaPositionUs => _currentMediaPositionUs;

  /// Updates the media seek position so reopening anchors at the actual playback position.
  // ignore: use_setters_to_change_properties
  void setMediaPosition(MediaTimeUs positionUs) => _currentMediaPositionUs = positionUs;

  @override
  AudioSourceCapabilities get capabilities => AudioSourceCapabilities(
    kind: sourceKind,
    supportedFormats: [format],
    hasReliableMediaPts: hasReliableMediaPts,
    supportsTimeshift: supportsTimeshift,
    supportsSeparatedDashAudio: supportsSeparatedDashAudio,
  );

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed) {
      return Stream<AudioEvent>.value(AudioSourceEnded(epoch: request.epoch, reason: 'already_closed'));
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
      frameDurationMs: request.frameDurationMs > 0 ? request.frameDurationMs : frameDurationMs,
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

  /// Deactivates capture immediately when translation turns OFF.
  void stopCapture() {
    _capturing = false;
    _queue.clear();
    onCaptureStopped?.call();
  }

  /// Pushes decoded PCM bytes into the active [TimedPcmBridge].
  int pushPcm(Uint8List pcmBytes) {
    if (!_capturing || _closed) return 0;
    final count = _bridge?.pushPcmBytes(pcmBytes) ?? 0;
    if (_bridge != null) _currentMediaPositionUs = _bridge!.nextMediaTimeUs;
    return count;
  }

  /// Signals graceful end-of-input, flushing trailing aligned PCM samples.
  Future<void> finishInput({String reason = 'local_media_eof'}) async {
    if (_closed) return;
    _closed = true;
    _capturing = false;
    await _bridge?.finishInput(reason: reason);
    if (!_queue.isClosed) await _queue.close(reason: reason, flushQueued: true);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _capturing = false;
    await _bridge?.close();
    if (!_queue.isClosed) await _queue.close(reason: 'local_media_closed');
  }
}

/// Sentinel [AudioSource] returned when synchronized audio is unavailable.
final class UnavailableAudioSource implements AudioSource {
  /// Creates an unavailable sentinel audio source.
  const new({this.reason = 'no_audio_source'});

  /// Diagnostic unavailability reason.
  final String reason;

  @override
  AudioSourceCapabilities get capabilities => AudioSourceCapabilities.unavailable;

  @override
  Stream<AudioEvent> open(AudioRequest request) =>
      Stream<AudioEvent>.value(AudioSourceEnded(epoch: request.epoch, reason: reason));

  @override
  Future<void> close() async {}
}
