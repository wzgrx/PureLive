import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/audio/bounded_audio_queue.dart';
import 'package:live_translate/src/audio/mpeg_ts_audio_demuxer.dart';
import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Immutable media segment published by playback's HLS pipeline into [HlsSegmentFeed].
final class HlsSegmentRecord {
  /// Creates an HLS segment record.
  const new({
    required this.sequence,
    required this.bytes,
    required this.mediaStartUs,
    required this.durationUs,
    this.uri,
    this.contentType,
    this.discontinuity = false,
    this.format = const AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2),
  });

  /// Monotonic HLS media sequence number.
  final int sequence;

  /// Raw TS/ADTS/segment bytes.
  final Uint8List bytes;

  /// Normalized start media timestamp.
  final MediaTimeUs mediaStartUs;

  /// Segment duration in microseconds.
  final int durationUs;

  /// Optional segment source URI.
  final Uri? uri;

  /// Optional HTTP Content-Type header.
  final String? contentType;

  /// Whether an `#EXT-X-DISCONTINUITY` preceded this segment.
  final bool discontinuity;

  /// Nominal audio format hint.
  final AudioFormat format;
}

/// Non-destructive HLS segment ring buffer owned by playback.
final class HlsSegmentFeed {
  /// Creates a bounded ring buffer retaining up to [maxRetainedSegments].
  new({this.maxRetainedSegments = 32}) {
    if (maxRetainedSegments <= 0) {
      throw ArgumentError.value(maxRetainedSegments, 'maxRetainedSegments', 'must be > 0');
    }
  }

  /// Maximum segments retained in the non-destructive ring.
  final int maxRetainedSegments;
  final ListQueue<HlsSegmentRecord> _window = ListQueue<HlsSegmentRecord>();
  final StreamController<int> _notify = StreamController<int>.broadcast();
  bool _closed = false;

  /// Number of segments currently retained.
  int get retainedCount => _window.length;

  /// Earliest retained sequence number, or null when empty.
  int? get earliestSequence => _window.isEmpty ? null : _window.first.sequence;

  /// Latest retained sequence number, or null when empty.
  int? get latestSequence => _window.isEmpty ? null : _window.last.sequence;

  /// Whether this feed has been closed.
  bool get isClosed => _closed;

  /// Broadcast stream firing each newly published sequence number.
  Stream<int> get onPublished => _notify.stream;

  /// Publishes a playback-owned segment into the ring without blocking.
  void publish(HlsSegmentRecord segment) {
    if (_closed) return;
    if (_window.isNotEmpty && segment.sequence <= _window.last.sequence) return;
    _window.addLast(segment);
    while (_window.length > maxRetainedSegments) {
      _window.removeFirst();
    }
    if (!_notify.isClosed) _notify.add(segment.sequence);
  }

  /// Non-destructive read of all retained segments with `sequence >= fromSequence`.
  ({List<HlsSegmentRecord> segments, int skippedBefore}) readFrom(int fromSequence) {
    if (_window.isEmpty) return (segments: const [], skippedBefore: 0);
    final earliest = _window.first.sequence;
    final skipped = fromSequence < earliest ? earliest - fromSequence : 0;
    return (
      segments: [
        for (final seg in _window)
          if (seg.sequence >= fromSequence) seg,
      ],
      skippedBefore: skipped,
    );
  }

  /// Peeks the retained segment for [sequence], or null if evicted/absent.
  HlsSegmentRecord? peekSequence(int sequence) {
    for (final seg in _window) {
      if (seg.sequence == sequence) return seg;
    }
    return null;
  }

  /// Closes the feed while delivering pending publish notifications first.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (!_notify.isClosed) await _notify.close();
    _window.clear();
  }
}

/// Optional callback transforming raw HLS TS/fMP4/AAC segment bytes into audio frames.
typedef HlsSegmentAudioExtractor = List<TimedAudioFrame> Function(
  HlsSegmentRecord segment,
  TranslationEpoch epoch,
  TimelineAnchor anchor,
);

/// Non-destructive independent-cursor HLS audio subscriber.
///
/// Uses deterministic media timestamps (`_highestDeliveredMediaStartUs` watermark)
/// so seek/live-edge catch-up never replays already-delivered prefixes or drops
/// undelivered suffixes of the live-edge segment.
final class HlsAudioSubscriber implements AudioSource {
  /// Creates an HLS audio subscriber over [feed].
  new(
    this.feed, {
    int? initialSequence,
    this._extractor,
    this._extractorOutputFormats,
    this._pcmDecoder,
    this.decodedPcmFormat = AudioFormat.pcm16kMono,
    this._demuxer = const MpegTsAudioDemuxer(),
    int maxQueueDurationUs = BoundedAudioQueue.defaultMaxDurationUs,
    int maxQueueBytes = BoundedAudioQueue.defaultMaxBytes,
    int Function()? monotonicClockUs,
  }) : _initialSequence = initialSequence,
       _nextSequence = initialSequence ?? (feed.earliestSequence ?? 0),
       _monotonicClockUs = monotonicClockUs ?? TranslationClock.nowUs {
    _queue = BoundedAudioQueue(
      maxDurationUs: maxQueueDurationUs,
      maxBytes: maxQueueBytes,
      onFrameDelivered: _onFrameDelivered,
    );
  }

  /// Shared playback-owned HLS segment ring buffer.
  final HlsSegmentFeed feed;
  final int? _initialSequence;
  final HlsSegmentAudioExtractor? _extractor;
  final List<AudioFormat>? _extractorOutputFormats;
  final AudioPayloadDecoder? _pcmDecoder;

  /// Target PCM format when `_pcmDecoder` is configured.
  final AudioFormat decodedPcmFormat;
  final MpegTsAudioDemuxer _demuxer;
  late final BoundedAudioQueue _queue;
  final int Function() _monotonicClockUs;

  int _nextSequence;
  int _highestEmittedSequence = -1;
  int _highestDeliveredMediaStartUs = -1;
  bool _highestDeliveredSegmentComplete = false;
  final Map<int, ({int segmentSeq, bool isLastFrame})> _frameToSegmentMeta = {};
  int _frameSequence = 0;
  int _consumedSegmentCount = 0;
  int _lappedGapCount = 0;
  int _unsupportedSegmentCount = 0;
  AudioFormat _detectedFormat = const AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2);
  TranslationEpoch _epoch = const TranslationEpoch();
  TimelineAnchor? _anchor;
  MediaTimeUs _lastEmittedEndUs = const MediaTimeUs(0);
  StreamSubscription<int>? _feedSub;
  final Queue<({TimedAudioFrame frame, bool isLastFrame})> _activeSegmentFrames = Queue();
  int? _activeSegmentSequence;
  MediaTimeUs? _activeSegmentEndUs;
  bool _polling = false;
  bool _resumeDrainScheduled = false;
  bool _feedEnded = false;
  bool _capturing = false;
  bool _closed = false;

  /// Next HLS segment sequence cursor to read.
  int get nextSequence => _nextSequence;

  /// Count of fully processed HLS segments.
  int get consumedSegmentCount => _consumedSegmentCount;

  /// Count of cursor lap events where slow consumption fell behind the ring.
  int get lappedGapCount => _lappedGapCount;

  /// Count of rejected unsupported container/codec segments.
  int get unsupportedSegmentCount => _unsupportedSegmentCount;

  /// Always `0`: zero extra upstream HTTP connections.
  int get upstreamConnectionCount => 0;

  /// Whether capture is currently active.
  bool get isCapturing => _capturing && !_closed;

  /// Underlying bounded audio queue.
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
    return AudioSourceCapabilities(kind: AudioSourceKind.hlsSegment, supportedFormats: formats);
  }

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed) {
      return Stream<AudioEvent>.value(AudioSourceEnded(epoch: request.epoch, reason: 'already_closed'));
    }
    _resetForEpoch(request.epoch);
    _feedEnded = false;
    _capturing = true;
    return _queue.reopenStream(
      onListen: () {
        if (_closed) return;
        _capturing = true;
        unawaited(_feedSub?.cancel());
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
      if (!_closed && _capturing) pollAvailable();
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
      if (meta.isLastFrame) _highestDeliveredSegmentComplete = true;
    }
  }

  void _clearActiveSegment() {
    _activeSegmentFrames.clear();
    _activeSegmentSequence = null;
    _activeSegmentEndUs = null;
  }

  /// Stops active segment polling/demuxing immediately when translation turns OFF.
  void stopCapture() {
    _capturing = false;
    unawaited(_feedSub?.cancel());
    _feedSub = null;
    _clearActiveSegment();
    _frameToSegmentMeta.clear();
    _queue.clear();
  }

  /// Resets anchor, queue, and cursor cleanly on epoch changes.
  void updateEpoch(TranslationEpoch epoch) => _resetForEpoch(epoch);

  void _resetForEpoch(TranslationEpoch epoch) {
    final changedSourceOrTrack =
        epoch.sourceGeneration != _epoch.sourceGeneration || epoch.audioTrackEpoch != _epoch.audioTrackEpoch;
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
      final liveEdgeSeq = feed.latestSequence;
      if (_highestEmittedSequence >= 0) {
        final minSeq = _highestDeliveredSegmentComplete ? _highestEmittedSequence + 1 : _highestEmittedSequence;
        _nextSequence = liveEdgeSeq != null ? math.max<int>(minSeq, liveEdgeSeq) : minSeq;
      } else if (liveEdgeSeq != null) {
        _nextSequence = liveEdgeSeq;
      }
      _lastEmittedEndUs = const MediaTimeUs(0);
    } else if (changedSession) {
      if (_highestEmittedSequence < 0) {
        _nextSequence = _initialSequence ?? (feed.earliestSequence ?? 0);
      } else {
        final minSeq = _highestDeliveredSegmentComplete ? _highestEmittedSequence + 1 : _highestEmittedSequence;
        final liveEdgeSeq = feed.latestSequence;
        _nextSequence = liveEdgeSeq != null ? math.max<int>(minSeq, liveEdgeSeq) : minSeq;
      }
      _lastEmittedEndUs = const MediaTimeUs(0);
    } else if (_nextSequence == 0 && feed.earliestSequence != null) {
      _nextSequence = feed.earliestSequence!;
    }
  }

  bool _drainActiveSegment() {
    while (!_closed && _capturing && _activeSegmentFrames.isNotEmpty) {
      final item = _activeSegmentFrames.first;
      final next = item.frame;
      final frameTooBigAlone =
          next.data.length > _queue.maxBytes || math.max<int>(0, next.durationUs) > _queue.maxDurationUs;
      if (!frameTooBigAlone && !_queue.hasActiveConsumer && !_queue.canAcceptWithoutDrop(next)) {
        return false;
      }
      _activeSegmentFrames.removeFirst();
      final segSeq = _activeSegmentSequence;
      if (segSeq != null) {
        _frameToSegmentMeta[next.sequence] = (segmentSeq: segSeq, isLastFrame: item.isLastFrame);
      }
      final admitted = _queue.tryOffer(next);
      if (!admitted) _frameToSegmentMeta.remove(next.sequence);
      if (_queue.hasActiveConsumer) _queue.pumpNow();
    }
    if (_activeSegmentFrames.isEmpty && _activeSegmentSequence != null) {
      final completedSeq = _activeSegmentSequence!;
      final completedEnd = _activeSegmentEndUs;
      _activeSegmentSequence = null;
      _activeSegmentEndUs = null;
      if (completedEnd != null) _lastEmittedEndUs = completedEnd;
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
          if (!_drainActiveSegment()) return 0;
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

        final segmentEndUs = MediaTimeUs(segment.mediaStartUs.us + math.max<int>(0, segment.durationUs));
        final preparedFrames = <TimedAudioFrame>[];

        if (_extractor != null) {
          preparedFrames.addAll(_extractor(segment, _epoch, _anchor!));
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
                reason: demuxed.reason.isEmpty ? 'unsupported_hls_container' : demuxed.reason,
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
            var emittedFormat = unit.format;
            var emittedBytes = unit.data;
            final nominalUnitDurationUs = unit.durationUs;
            var frameDurationUs = nominalUnitDurationUs;
            if (_pcmDecoder != null && unit.format != decodedPcmFormat) {
              Uint8List? decoded;
              try {
                decoded = _pcmDecoder(unit.data, unit.format, decodedPcmFormat);
              } on Object {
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
                frameDurationUs = math.max<int>(1, (decoded.length * 1000000) ~/ decodedPcmFormat.bytesPerSecond);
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
          if (segment.sequence == _highestEmittedSequence && frame.mediaStartUs.us <= _highestDeliveredMediaStartUs) {
            continue;
          }
          suffixItems.add((frame: frame, isLastFrame: i == totalFrames - 1));
        }

        if (suffixItems.isEmpty) {
          _lastEmittedEndUs = segmentEndUs;
          _nextSequence = segment.sequence + 1;
          if (segment.sequence == _highestEmittedSequence) _highestDeliveredSegmentComplete = true;
          continue;
        }

        _activeSegmentSequence = segment.sequence;
        _activeSegmentEndUs = segmentEndUs;
        _activeSegmentFrames.addAll(suffixItems);
        if (!_drainActiveSegment()) break;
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

  /// Convenience helper exposing MPEG-TS / ADTS demuxing directly.
  static ({List<DemuxedAudioUnit> units, bool supported, String reason}) demuxHlsSegment(Uint8List segmentBytes) =>
      const MpegTsAudioDemuxer().demux(segmentBytes);

  @override
  Future<void> close({bool flushQueued = false}) async {
    if (_closed) {
      if (!flushQueued && !_queue.isClosed) {
        await _queue.close(epoch: _epoch, reason: 'hls_subscriber_closed');
      }
      return;
    }
    _closed = true;
    _capturing = false;
    await _feedSub?.cancel();
    _feedSub = null;
    _clearActiveSegment();
    _frameToSegmentMeta.clear();
    await _queue.close(epoch: _epoch, reason: 'hls_subscriber_closed', flushQueued: flushQueued);
  }
}
