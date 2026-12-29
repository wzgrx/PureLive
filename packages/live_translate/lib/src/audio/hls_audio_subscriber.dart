import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/audio/bounded_audio_queue.dart';
import 'package:live_translate/src/audio/fmp4_audio_demuxer.dart';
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
    this.initUri,
    this.contentType,
    this.discontinuity = false,
    this.isInitSegment = false,
    this.skipLeadingUs = 0,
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

  /// Optional upstream `#EXT-X-MAP` URI governing this CMAF media segment.
  final Uri? initUri;

  /// Optional HTTP Content-Type header.
  final String? contentType;

  /// Whether an `#EXT-X-DISCONTINUITY` preceded this segment.
  final bool discontinuity;

  /// Whether this record carries a CMAF `#EXT-X-MAP` initialization segment (`ftyp` + `moov`).
  final bool isInitSegment;

  /// Leading audio duration in microseconds already emitted by earlier LL-HLS parts
  /// of the same parent segment, skipped during demuxing to avoid replaying audio twice.
  final int skipLeadingUs;

  /// Nominal audio format hint.
  final AudioFormat format;
}

/// Non-destructive HLS segment ring buffer owned by playback.
final class HlsSegmentFeed {
  /// Creates a bounded ring buffer retaining up to [maxRetainedSegments], [maxRetainedBytes], and [maxRetainedDurationUs].
  new({
    this.maxRetainedSegments = 32,
    this.maxRetainedBytes = 24 * 1024 * 1024,
    this.maxRetainedDurationUs = 30 * 1000000,
  }) {
    if (maxRetainedSegments <= 0) {
      throw ArgumentError.value(maxRetainedSegments, 'maxRetainedSegments', 'must be > 0');
    }
    if (maxRetainedBytes <= 0) {
      throw ArgumentError.value(maxRetainedBytes, 'maxRetainedBytes', 'must be > 0');
    }
    if (maxRetainedDurationUs <= 0) {
      throw ArgumentError.value(maxRetainedDurationUs, 'maxRetainedDurationUs', 'must be > 0');
    }
  }

  /// Maximum segments retained in the non-destructive ring.
  final int maxRetainedSegments;

  /// Hard total byte ceiling for retained segment payloads to bound live RAM usage.
  final int maxRetainedBytes;

  /// Hard retained total media duration ceiling in microseconds.
  final int maxRetainedDurationUs;

  final ListQueue<HlsSegmentRecord> _window = ListQueue<HlsSegmentRecord>();
  final List<HlsSegmentRecord> _initSegments = [];
  final Set<Uri> _nonAudioInitUris = <Uri>{};
  static const int _maxRetainedInitSegments = 16;
  int _retainedBytes = 0;
  int _retainedDurationUs = 0;
  int _resetGeneration = 0;
  int? _lastPublishedSequence;
  int _rejectedOversizedCount = 0;
  final StreamController<int> _notify = StreamController<int>.broadcast();
  bool _closed = false;

  /// Number of segments currently retained.
  int get retainedCount => _window.length;

  /// Total payload bytes currently retained in the ring.
  int get retainedBytes => _retainedBytes;

  /// Total media duration in microseconds currently retained in the ring.
  int get retainedDurationUs => _retainedDurationUs;

  /// Monotonically incremented whenever the sequence timeline resets (e.g. lease renewal rollback).
  int get resetGeneration => _resetGeneration;

  /// Count of single segments rejected for exceeding [maxRetainedBytes].
  int get rejectedOversizedCount => _rejectedOversizedCount;

  /// Earliest retained sequence number, or null when empty.
  int? get earliestSequence => _window.isEmpty ? null : _window.first.sequence;

  /// Latest retained sequence number, or null when empty.
  int? get latestSequence => _window.isEmpty ? null : _window.last.sequence;

  /// Whether this feed has been closed.
  bool get isClosed => _closed;

  /// Latest CMAF `#EXT-X-MAP` init segment retained independently of ring eviction.
  HlsSegmentRecord? get latestInitSegment => _initSegments.isEmpty ? null : _initSegments.last;

  /// Whether [uri] was observed as a video-only (non-audio) CMAF `#EXT-X-MAP` init segment.
  bool isNonAudioInitUri(Uri uri) => _nonAudioInitUris.contains(uri);

  /// Returns the latest retained `#EXT-X-MAP` init segment with `sequence <= targetSequence`,
  /// preferring an exact [initUri] match when provided and ensuring lapped/evicted readers never
  /// skip an intermediate init switch (`A1 -> B2 -> A9`).
  HlsSegmentRecord? latestInitSegmentAtOrBefore(int targetSequence, {Uri? initUri}) {
    if (initUri != null) {
      for (var i = _initSegments.length - 1; i >= 0; i--) {
        final rec = _initSegments[i];
        if (rec.sequence <= targetSequence && rec.uri == initUri) return rec;
      }
      return null;
    }
    for (var i = _initSegments.length - 1; i >= 0; i--) {
      if (_initSegments[i].sequence <= targetSequence) return _initSegments[i];
    }
    return null;
  }

  /// Broadcast stream firing each newly published sequence number.
  Stream<int> get onPublished => _notify.stream;

  /// Publishes a playback-owned segment into the ring without blocking.
  /// Returns `true` if the segment was admitted into the ring (false if duplicate, closed, or oversized).
  bool publish(HlsSegmentRecord segment) {
    if (_closed) return false;
    if (segment.bytes.length > maxRetainedBytes || segment.durationUs > maxRetainedDurationUs) {
      _rejectedOversizedCount++;
      return false;
    }
    if (_lastPublishedSequence != null && segment.sequence <= _lastPublishedSequence!) {
      // Handle HLS playlist lease renewals that reset media sequence counters,
      // even when evictConsumedSegments already emptied `_window`.
      if (!segment.discontinuity && _lastPublishedSequence! - segment.sequence < 4) return false;
      _window.clear();
      _initSegments.clear();
      _nonAudioInitUris.clear();
      _retainedBytes = 0;
      _retainedDurationUs = 0;
      _resetGeneration++;
    }
    if (segment.isInitSegment) {
      // Never let a video-only #EXT-X-MAP (separate audio/video CMAF renditions) shadow an audio init segment.
      final hasMoov = Fmp4AudioDemuxer.hasMoovBox(segment.bytes);
      final hasAudioOrOpaque = !hasMoov || Fmp4AudioDemuxer.parseInitSegment(segment.bytes) != null;
      if (hasAudioOrOpaque) {
        if (segment.uri != null) _nonAudioInitUris.remove(segment.uri);
        _initSegments.add(segment);
        while (_initSegments.length > _maxRetainedInitSegments) {
          _initSegments.removeAt(0);
        }
      } else if (segment.uri != null) {
        _nonAudioInitUris.add(segment.uri!);
      }
    }
    _lastPublishedSequence = segment.sequence;
    _window.addLast(segment);
    _retainedBytes += segment.bytes.length;
    _retainedDurationUs += math.max<int>(0, segment.durationUs);
    while (_window.length > maxRetainedSegments ||
        _retainedBytes > maxRetainedBytes ||
        _retainedDurationUs > maxRetainedDurationUs) {
      final removed = _window.removeFirst();
      _retainedBytes -= removed.bytes.length;
      _retainedDurationUs -= math.max<int>(0, removed.durationUs);
    }
    if (!_notify.isClosed) _notify.add(segment.sequence);
    return true;
  }

  /// Releases raw segment bytes strictly before [sequence] to reclaim video payload RAM.
  void evictBefore(int sequence) {
    while (_window.isNotEmpty && _window.first.sequence < sequence) {
      final removed = _window.removeFirst();
      _retainedBytes -= removed.bytes.length;
      _retainedDurationUs -= math.max<int>(0, removed.durationUs);
    }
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
    _initSegments.clear();
    _nonAudioInitUris.clear();
    _window.clear();
    _retainedBytes = 0;
    _retainedDurationUs = 0;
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
    this.evictConsumedSegments = false,
    int Function()? monotonicClockUs,
  }) : _initialSequence = initialSequence,
       _nextSequence = initialSequence ?? (feed.earliestSequence ?? 0),
       _observedResetGeneration = feed.resetGeneration,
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

  /// Whether to evict raw video/audio segment payloads from [feed] as soon as demuxed.
  final bool evictConsumedSegments;
  final MpegTsAudioDemuxer _demuxer;
  final Fmp4AudioDemuxer _fmp4Demuxer = const Fmp4AudioDemuxer();
  Fmp4AudioTrackConfig? _fmp4Track;
  int _appliedInitSequence = -1;
  Uri? _appliedInitUri;
  late final BoundedAudioQueue _queue;
  final int Function() _monotonicClockUs;

  int _nextSequence;
  int _observedResetGeneration;
  bool _pendingResetDiscontinuity = false;
  static const int _tsPtsWrapUs = 95443717689; // 2^33 / 90000 s in us (~26.51h)
  static const int _ptsJumpThresholdUs = 30 * 1000000;
  bool _usingContainerPts = false;
  int? _ptsOriginUs;
  int _ptsMediaOriginUs = 0;
  int? _lastRawPtsUs;
  int _ptsWrapOffsetUs = 0;
  int? _lastUnwrappedPtsUs;
  final MpegTsDemuxState _demuxState = MpegTsDemuxState();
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

  void _resetPtsTracking() {
    _usingContainerPts = false;
    _anchor = null;
    _ptsOriginUs = null;
    _ptsMediaOriginUs = 0;
    _lastRawPtsUs = null;
    _ptsWrapOffsetUs = 0;
    _lastUnwrappedPtsUs = null;
    _demuxState.reset();
  }

  void _publishAnchor(int timeUs) {
    _anchor = TimelineAnchor(
      epoch: _epoch,
      sourceTimeUs: SourceTimeUs(timeUs),
      mediaTimeUs: MediaTimeUs(timeUs),
      monotonicTimeUs: MonotonicTimeUs(_monotonicClockUs()),
    );
    _queue.offerAnchor(_anchor!);
  }

  int _containerFrameStartUs(int rawPts, {required bool isFmp4}) {
    // Only MPEG-TS has a 33-bit clock. A backward tfdt jump starts a new timeline.
    if (!isFmp4) {
      if (_lastRawPtsUs != null && rawPts - _lastRawPtsUs! < -(_tsPtsWrapUs ~/ 2)) {
        _ptsWrapOffsetUs += _tsPtsWrapUs;
      }
      _lastRawPtsUs = rawPts;
    }
    final unwrappedPts = isFmp4 ? rawPts : rawPts + _ptsWrapOffsetUs;
    final previous = _lastUnwrappedPtsUs;
    if (_ptsOriginUs == null || (previous != null && (unwrappedPts - previous).abs() > _ptsJumpThresholdUs)) {
      // Match mpv's demuxer-start-time + time-pos, including after a PTS discontinuity.
      _usingContainerPts = true;
      _ptsOriginUs = unwrappedPts;
      _ptsMediaOriginUs = unwrappedPts;
      _publishAnchor(unwrappedPts);
    }
    _lastUnwrappedPtsUs = unwrappedPts;
    return _ptsMediaOriginUs + (unwrappedPts - _ptsOriginUs!);
  }

  void _resetForEpoch(TranslationEpoch epoch) {
    final changedSourceOrTrack =
        epoch.sourceGeneration != _epoch.sourceGeneration || epoch.audioTrackEpoch != _epoch.audioTrackEpoch;
    final changedSession = epoch.sessionGeneration != _epoch.sessionGeneration;
    final changedSeek = epoch.seekEpoch != _epoch.seekEpoch;
    _epoch = epoch;
    _resetPtsTracking();
    final feedResetWhileStopped = feed.resetGeneration != _observedResetGeneration;
    _observedResetGeneration = feed.resetGeneration;
    _pendingResetDiscontinuity = feedResetWhileStopped;
    _clearActiveSegment();
    _frameToSegmentMeta.clear();
    _queue.clear();
    if (changedSourceOrTrack || feedResetWhileStopped) {
      _fmp4Track = null;
      _appliedInitSequence = -1;
      _appliedInitUri = null;
      _highestEmittedSequence = -1;
      _highestDeliveredMediaStartUs = -1;
      _highestDeliveredSegmentComplete = false;
      _nextSequence = _initialSequence ?? (feed.earliestSequence ?? 0);
      if (feedResetWhileStopped && feed.earliestSequence != null) {
        _nextSequence = feed.earliestSequence!;
      }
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
      if (evictConsumedSegments) feed.evictBefore(_nextSequence);
    }
    return _activeSegmentFrames.isEmpty;
  }

  void _syncFeedResetIfNeeded() {
    if (feed.resetGeneration == _observedResetGeneration) return;
    _observedResetGeneration = feed.resetGeneration;
    _clearActiveSegment();
    _frameToSegmentMeta.clear();
    _highestEmittedSequence = -1;
    _highestDeliveredMediaStartUs = -1;
    _highestDeliveredSegmentComplete = false;
    _resetPtsTracking();
    _fmp4Track = null;
    _appliedInitSequence = -1;
    _appliedInitUri = null;
    _nextSequence = feed.earliestSequence ?? 0;
    _pendingResetDiscontinuity = true;
  }

  /// Synchronously reads new segments at or after [nextSequence] without mutating [feed].
  int pollAvailable() {
    if (_closed || !_capturing || _polling) return 0;
    _polling = true;
    try {
      var processed = 0;
      _syncFeedResetIfNeeded();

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

        final effectiveDiscontinuity = segment.discontinuity || _pendingResetDiscontinuity;
        _pendingResetDiscontinuity = false;

        if (effectiveDiscontinuity) _resetPtsTracking();
        final segmentBaseUs = _usingContainerPts ? _lastEmittedEndUs.us : segment.mediaStartUs.us;
        final segmentEndUs = MediaTimeUs(segmentBaseUs + math.max<int>(0, segment.durationUs));
        var completedEndUs = segmentEndUs;
        final preparedFrames = <TimedAudioFrame>[];

        if (_extractor != null) {
          if (_anchor == null) _publishAnchor(segmentBaseUs);
          preparedFrames.addAll(_extractor(segment, _epoch, _anchor!));
        } else {
          if (!segment.isInitSegment && segment.initUri != null && feed.isNonAudioInitUri(segment.initUri!)) {
            _lastEmittedEndUs = segmentEndUs;
            _nextSequence = segment.sequence + 1;
            _consumedSegmentCount++;
            if (evictConsumedSegments) feed.evictBefore(_nextSequence);
            processed++;
            continue;
          }
          var parsedInlineInit = false;
          if (segment.isInitSegment || Fmp4AudioDemuxer.hasMoovBox(segment.bytes)) {
            final parsedTrack = Fmp4AudioDemuxer.parseInitSegment(segment.bytes);
            if (parsedTrack != null) {
              _fmp4Track = parsedTrack;
              _detectedFormat = parsedTrack.format;
              _appliedInitSequence = segment.sequence;
              _appliedInitUri = segment.isInitSegment ? segment.uri : null;
              parsedInlineInit = true;
            } else if (Fmp4AudioDemuxer.hasMoovBox(segment.bytes)) {
              // Self-contained video-only moov (with or without moof): never reuse a prior audio track.
              _lastEmittedEndUs = segmentEndUs;
              _nextSequence = segment.sequence + 1;
              _consumedSegmentCount++;
              if (evictConsumedSegments) feed.evictBefore(_nextSequence);
              processed++;
              continue;
            }
            if (segment.isInitSegment || !Fmp4AudioDemuxer.hasMoofBox(segment.bytes)) {
              if (parsedTrack != null || segment.isInitSegment) {
                _lastEmittedEndUs = segmentEndUs;
                _nextSequence = segment.sequence + 1;
                _consumedSegmentCount++;
                if (evictConsumedSegments) feed.evictBefore(_nextSequence);
                processed++;
                continue;
              }
            }
          }
          if (!parsedInlineInit) {
            final matchingInit = feed.latestInitSegmentAtOrBefore(segment.sequence, initUri: segment.initUri);
            if (segment.initUri != null && matchingInit == null) {
              // Segment explicitly binds to an #EXT-X-MAP that is not a verified audio init (e.g. video-only).
              _lastEmittedEndUs = segmentEndUs;
              _nextSequence = segment.sequence + 1;
              _consumedSegmentCount++;
              if (evictConsumedSegments) feed.evictBefore(_nextSequence);
              processed++;
              continue;
            }
            final explicitMapSwitch =
                segment.initUri != null &&
                matchingInit != null &&
                matchingInit.uri == segment.initUri &&
                _appliedInitUri != segment.initUri;
            if (matchingInit != null &&
                matchingInit.sequence < segment.sequence &&
                (_fmp4Track == null || matchingInit.sequence > _appliedInitSequence || explicitMapSwitch)) {
              final initTrack = Fmp4AudioDemuxer.parseInitSegment(matchingInit.bytes);
              if (initTrack != null) {
                _fmp4Track = initTrack;
                _detectedFormat = initTrack.format;
                _appliedInitSequence = matchingInit.sequence;
                _appliedInitUri = matchingInit.uri;
              }
            }
          }
          final ({List<DemuxedAudioUnit> units, bool supported, String reason}) demuxed;
          var fmp4HandledSkip = false;
          var fmp4SkippedUs = 0;
          final isFmp4 = Fmp4AudioDemuxer.looksLikeFmp4(segment.bytes);
          if (isFmp4) {
            final activeTrack = _fmp4Track;
            if (activeTrack == null) {
              demuxed = (units: const [], supported: false, reason: 'unsupported_hls_container:fmp4');
            } else {
              fmp4HandledSkip = segment.skipLeadingUs > 0;
              final fRes = _fmp4Demuxer.demuxMediaSegment(
                segment.bytes,
                track: activeTrack,
                skipLeadingUs: segment.skipLeadingUs,
              );
              fmp4SkippedUs = fRes.skippedUs;
              demuxed = (units: fRes.units, supported: fRes.supported, reason: fRes.reason);
            }
          } else {
            final tsRes = _demuxer.demuxStateful(
              segment.bytes,
              fallbackSampleRate: segment.format.sampleRate,
              fallbackChannels: segment.format.channels,
              state: _demuxState,
            );
            demuxed = (units: tsRes.units, supported: tsRes.supported, reason: tsRes.reason);
          }
          if (!demuxed.supported) {
            _unsupportedSegmentCount++;
            _queue.offerGap(
              AudioGap(
                epoch: _epoch,
                missedFromUs: MediaTimeUs(segmentBaseUs),
                missedToUs: segmentEndUs,
                droppedFrames: 1,
                reason: demuxed.reason.isEmpty ? 'unsupported_hls_container' : demuxed.reason,
              ),
            );
            _lastEmittedEndUs = segmentEndUs;
            _nextSequence = segment.sequence + 1;
            _consumedSegmentCount++;
            if (evictConsumedSegments) feed.evictBefore(_nextSequence);
            processed++;
            continue;
          }
          if (demuxed.units.isEmpty) {
            // Valid partial frame/PES carried across segment boundary; advance without error gap.
            _lastEmittedEndUs = segmentEndUs;
            _nextSequence = segment.sequence + 1;
            _consumedSegmentCount++;
            if (evictConsumedSegments) feed.evictBefore(_nextSequence);
            processed++;
            continue;
          }
          var cursorUs = segmentBaseUs + (fmp4HandledSkip ? fmp4SkippedUs : 0);
          var skippingLeading = !fmp4HandledSkip && segment.skipLeadingUs > 0;
          var skippedSoFarUs = 0;
          var firstUnit = true;
          for (final unit in demuxed.units) {
            if (!_capturing) break;
            _detectedFormat = unit.format;
            var emittedFormat = unit.format;
            var emittedBytes = unit.data;
            final nominalUnitDurationUs = unit.durationUs;
            if (skippingLeading) {
              if (skippedSoFarUs + nominalUnitDurationUs <= segment.skipLeadingUs) {
                skippedSoFarUs += nominalUnitDurationUs;
                cursorUs += nominalUnitDurationUs;
                continue;
              }
              skippingLeading = false;
            }
            var frameDurationUs = nominalUnitDurationUs;
            var frameStartUs = cursorUs;
            if (unit.ptsUs case final rawPts?) {
              frameStartUs = _containerFrameStartUs(rawPts, isFmp4: isFmp4);
            }
            if (_pcmDecoder != null && unit.format != decodedPcmFormat) {
              Uint8List? decoded;
              try {
                decoded = _pcmDecoder(unit.data, unit.format, decodedPcmFormat);
              } on Object {
                _queue.offerGap(
                  AudioGap(
                    epoch: _epoch,
                    missedFromUs: MediaTimeUs(frameStartUs),
                    missedToUs: MediaTimeUs(frameStartUs + nominalUnitDurationUs),
                    droppedFrames: 1,
                    reason: 'hls_decoder_error',
                  ),
                );
                cursorUs = frameStartUs + nominalUnitDurationUs;
                firstUnit = false;
                continue;
              }
              if (decoded == null || decoded.isEmpty) {
                cursorUs = frameStartUs + nominalUnitDurationUs;
                firstUnit = false;
                continue;
              }
              emittedBytes = decoded;
              emittedFormat = decodedPcmFormat;
              if (decodedPcmFormat.bytesPerSecond > 0) {
                frameDurationUs = math.max<int>(1, (decoded.length * 1000000) ~/ decodedPcmFormat.bytesPerSecond);
              }
            }
            if (_anchor == null) _publishAnchor(frameStartUs);
            preparedFrames.add(
              TimedAudioFrame(
                epoch: _epoch,
                sequence: ++_frameSequence,
                mediaStartUs: MediaTimeUs(frameStartUs),
                durationUs: frameDurationUs,
                format: emittedFormat,
                data: emittedBytes,
                discontinuity: firstUnit && effectiveDiscontinuity,
                anchor: _anchor,
                audioSpecificConfig: _pcmDecoder == null ? unit.audioSpecificConfig : null,
                audioObjectType: unit.audioObjectType,
              ),
            );
            cursorUs = frameStartUs + nominalUnitDurationUs;
            firstUnit = false;
          }
          completedEndUs = preparedFrames.isNotEmpty ? MediaTimeUs(cursorUs) : segmentEndUs;
          // A decoder can reject every unit, including the first one carrying a container PTS.
          if (preparedFrames.isEmpty && _usingContainerPts && !firstUnit) {
            completedEndUs = MediaTimeUs(cursorUs);
          }
        }

        if (preparedFrames.isEmpty) {
          _lastEmittedEndUs = completedEndUs;
          _nextSequence = segment.sequence + 1;
          _consumedSegmentCount++;
          if (evictConsumedSegments) feed.evictBefore(_nextSequence);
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
          _lastEmittedEndUs = completedEndUs;
          _nextSequence = segment.sequence + 1;
          if (segment.sequence == _highestEmittedSequence) _highestDeliveredSegmentComplete = true;
          continue;
        }

        _activeSegmentSequence = segment.sequence;
        _activeSegmentEndUs = completedEndUs;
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
