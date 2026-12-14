import 'package:astra_contracts/astra_contracts.dart';

/// Four-domain integer-microsecond timeline mapper and epoch fence.
///
/// Strictly isolates:
/// - [SourceTimeUs]: raw stream/container PTS
/// - [MediaTimeUs]: normalized playback position driving live captions & seek history
/// - [MonotonicTimeUs]: timeout, debounce, and RTF sampling clock
/// - [RecordTimeUs]: decoupled recording `SegmentClock`
///
/// Separates the immutable PTS mapping anchor ([_ptsAnchor]) from the moving
/// playback clock anchor ([_clockMediaUs] / [_clockMonotonicUs]) so telemetry
/// updates never corrupt source-to-media PTS mapping (P1-32).
final class TranslationTimeline {
  TranslationTimeline({
    TranslationEpoch initialEpoch = const TranslationEpoch(),
  }) : _epoch = initialEpoch;

  TranslationEpoch _epoch;

  /// Immutable PTS mapping anchor established from stream/audio alignment.
  /// Never overwritten by playback position/pause/rate telemetry!
  TimelineAnchor? _ptsAnchor;

  /// Moving playback clock state used to estimate current `MediaTimeUs`.
  MediaTimeUs _clockMediaUs = const MediaTimeUs(0);
  MonotonicTimeUs? _clockMonotonicUs;
  double _playbackRate = 1.0;
  bool _paused = false;
  bool _isLiveEdge = true;

  TranslationEpoch get epoch => _epoch;
  TimelineAnchor? get anchor => _ptsAnchor;
  double get playbackRate => _playbackRate;
  bool get paused => _paused;
  bool get isLiveEdge => _isLiveEdge;

  /// Establishes or refreshes the immutable PTS-to-Media mapping anchor AND synchronizes
  /// the moving playback clock origin.
  TimelineAnchor establishAnchor({
    required SourceTimeUs sourceTimeUs,
    required MediaTimeUs mediaTimeUs,
    required MonotonicTimeUs monotonicTimeUs,
    double? playbackRate,
    bool? isLiveEdge,
  }) {
    if (playbackRate != null && playbackRate > 0 && playbackRate.isFinite) {
      _playbackRate = playbackRate;
    }
    if (isLiveEdge != null) {
      _isLiveEdge = isLiveEdge;
    }
    _clockMediaUs = mediaTimeUs;
    _clockMonotonicUs = monotonicTimeUs;
    final next = TimelineAnchor(
      epoch: _epoch,
      sourceTimeUs: sourceTimeUs,
      mediaTimeUs: mediaTimeUs,
      monotonicTimeUs: monotonicTimeUs,
      playbackRate: _playbackRate,
      isLiveEdge: _isLiveEdge,
    );
    _ptsAnchor = next;
    return next;
  }

  /// Updates the moving playback position without mutating the immutable PTS anchor (P1-32).
  void updatePlaybackPosition({
    required MediaTimeUs mediaTimeUs,
    required MonotonicTimeUs monotonicTimeUs,
    double? playbackRate,
    bool? isLiveEdge,
  }) {
    _clockMediaUs = mediaTimeUs;
    _clockMonotonicUs = monotonicTimeUs;
    if (playbackRate != null && playbackRate > 0 && playbackRate.isFinite) {
      _playbackRate = playbackRate;
    }
    if (isLiveEdge != null) {
      _isLiveEdge = isLiveEdge;
    }
  }

  /// Freezes or unfreezes media progression without corrupting the PTS anchor.
  void setPaused(bool paused, MonotonicTimeUs monotonicTimeUs) {
    if (_paused == paused) return;
    if (paused) {
      _clockMediaUs = currentMediaUs(monotonicTimeUs);
    }
    _clockMonotonicUs = monotonicTimeUs;
    _paused = paused;
  }

  void setPlaybackRate(double rate, MonotonicTimeUs monotonicTimeUs) {
    if (rate <= 0 || !rate.isFinite) return;
    _clockMediaUs = currentMediaUs(monotonicTimeUs);
    _clockMonotonicUs = monotonicTimeUs;
    _playbackRate = rate;
  }

  /// Computes effective relay lead under arbitrary playback rate `r`: `L / r`.
  int effectiveLeadUs(int rawLeadUs) {
    if (rawLeadUs <= 0) return 0;
    final r = _playbackRate > 0 ? _playbackRate : 1.0;
    return (rawLeadUs / r).round();
  }

  /// Maps a raw `SourceTimeUs` to `MediaTimeUs` using the immutable PTS anchor
  /// if [frameEpoch] matches the active epoch. Returns `null` if stale or unanchored.
  MediaTimeUs? mapSourceToMedia(
    SourceTimeUs sourceTimeUs,
    TranslationEpoch frameEpoch,
  ) {
    if (!isCurrentEpoch(frameEpoch)) return null;
    final current = _ptsAnchor;
    if (current == null || current.epoch != _epoch) return null;
    return current.mapSourceToMedia(sourceTimeUs);
  }

  /// Estimates the current `MediaTimeUs` at [monotonicTimeUs] (freezes while paused).
  MediaTimeUs currentMediaUs(MonotonicTimeUs monotonicTimeUs) {
    if (_paused) return _clockMediaUs;
    final origin = _clockMonotonicUs;
    if (origin == null) return _clockMediaUs;
    final deltaUs = monotonicTimeUs.us - origin.us;
    if (deltaUs <= 0) return _clockMediaUs;
    return MediaTimeUs(_clockMediaUs.us + (deltaUs * _playbackRate).round());
  }

  /// Checks whether an incoming async result belongs to the live active epoch.
  bool isCurrentEpoch(TranslationEpoch candidate) => candidate == _epoch;

  /// Room switch: bumps `sessionGeneration`, resets BOTH PTS and clock origins (P1-32).
  TranslationEpoch onRoomChanged({MonotonicTimeUs? monotonicTimeUs}) {
    _epoch = _epoch.nextSession();
    _ptsAnchor = null;
    _clockMediaUs = const MediaTimeUs(0);
    _clockMonotonicUs = monotonicTimeUs;
    _paused = false;
    _isLiveEdge = true;
    return _epoch;
  }

  /// Stream/line switch or upstream discontinuity: bumps `sourceGeneration`.
  TranslationEpoch onSourceChanged() {
    _epoch = _epoch.nextSource();
    _ptsAnchor = null;
    return _epoch;
  }

  /// Seek or live-rewind move: bumps `seekEpoch` so stale async results are dropped.
  TranslationEpoch onSeek(
    MediaTimeUs targetMediaUs,
    MonotonicTimeUs monotonicTimeUs, {
    bool isLiveEdge = false,
  }) {
    _epoch = _epoch.nextSeek();
    _ptsAnchor = null;
    _clockMediaUs = targetMediaUs;
    _clockMonotonicUs = monotonicTimeUs;
    _isLiveEdge = isLiveEdge;
    return _epoch;
  }

  /// Audio track switch: bumps `audioTrackEpoch`.
  TranslationEpoch onAudioTrackChanged() {
    _epoch = _epoch.nextAudioTrack();
    return _epoch;
  }

  /// Provider or model switch: bumps `providerEpoch`.
  TranslationEpoch onProviderChanged() {
    _epoch = _epoch.nextProvider();
    return _epoch;
  }
}

/// Dual-threshold bounded transcript store isolated per `roomId` (§2.3 A).
/// Enforces max `2,000` entries AND `8 MiB` estimated memory (FIFO eviction + single-entry cap)
/// so 8-hour sessions never exceed memory bounds (P2-3).
final class CaptionTranscriptStore {
  CaptionTranscriptStore({
    this.maxEntries = 2000,
    this.maxEstimatedBytes = 8 * 1024 * 1024,
  });

  final int maxEntries;
  final int maxEstimatedBytes;

  final Map<String, _RoomTranscript> _rooms = {};

  List<LiveCaptionEntry> entriesFor(String roomKey) =>
      List.unmodifiable(_rooms[roomKey]?.entries ?? const []);

  bool wasEvicted(String roomKey) => _rooms[roomKey]?.evicted ?? false;

  int estimatedBytesFor(String roomKey) => _rooms[roomKey]?.estimatedBytes ?? 0;

  int countFor(String roomKey) => _rooms[roomKey]?.entries.length ?? 0;

  /// Idempotently upserts a committed caption by `utteranceId`.
  /// Truncates individually oversized entries so even a single caption can never
  /// violate [maxEstimatedBytes] (P2-3).
  void upsertCommitted(String roomKey, LiveCaptionEntry entry) {
    if (roomKey.isEmpty || entry.phase != CaptionPhase.committed) return;
    final bounded = _clampSingleEntry(entry);
    final bucket = _rooms.putIfAbsent(roomKey, () => _RoomTranscript());
    final uid = bounded.identity.utteranceId;
    final entryBytes = _estimateEntryBytes(bounded);
    if (entryBytes > maxEstimatedBytes) return;

    final existingIdx = bucket.indexByUtteranceId[uid];
    if (existingIdx != null) {
      final oldBytes = _estimateEntryBytes(bucket.entries[existingIdx]);
      bucket.entries[existingIdx] = bounded;
      bucket.estimatedBytes += entryBytes - oldBytes;
    } else {
      bucket.indexByUtteranceId[uid] = bucket.entries.length;
      bucket.entries.add(bounded);
      bucket.estimatedBytes += entryBytes;
    }

    _enforceBounds(bucket);
  }

  /// Queries committed captions active at [mediaTimeUs] for timeshift/VOD playback.
  /// Applies each candidate entry's own domain offset (`subtitleOffsetMs` vs `speechOffsetMs`, P2-1).
  LiveCaptionEntry? lookupAt({
    required String roomKey,
    required MediaTimeUs mediaTimeUs,
    int userOffsetMs = 0,
    int? subtitleOffsetMs,
    int? speechOffsetMs,
    int defaultWindowUs = 4500000,
  }) {
    final bucket = _rooms[roomKey];
    if (bucket == null || bucket.entries.isEmpty) return null;
    final subOffset = subtitleOffsetMs ?? userOffsetMs;
    final spOffset = speechOffsetMs ?? userOffsetMs;
    for (var i = bucket.entries.length - 1; i >= 0; i--) {
      final cue = bucket.entries[i];
      final offsetMs = cue.isFromExistingSubtitle ? subOffset : spOffset;
      final start = cue.effectiveStartUs(offsetMs).us;
      final end = cue.effectiveEndUs(offsetMs)?.us ?? (start + defaultWindowUs);
      if (mediaTimeUs.us >= start && mediaTimeUs.us < end) {
        return cue;
      }
    }
    return null;
  }

  void clearRoom(String roomKey) => _rooms.remove(roomKey);

  void clearAll() => _rooms.clear();

  LiveCaptionEntry _clampSingleEntry(LiveCaptionEntry entry) {
    if (_estimateEntryBytes(entry) <= maxEstimatedBytes) return entry;
    final budgetChars = ((maxEstimatedBytes - 256) ~/ 8).clamp(64, 16384);
    String clip(String s) =>
        s.length <= budgetChars ? s : s.substring(0, budgetChars);
    return entry.copyWith(
      sourceText: clip(entry.sourceText),
      stableSourcePrefix: clip(entry.stableSourcePrefix),
      unstableSourceTail: clip(entry.unstableSourceTail),
      translatedText: entry.translatedText == null
          ? null
          : clip(entry.translatedText!),
    );
  }

  void _enforceBounds(_RoomTranscript bucket) {
    var removed = false;
    while (bucket.entries.length > maxEntries ||
        (bucket.estimatedBytes > maxEstimatedBytes &&
            bucket.entries.isNotEmpty)) {
      final oldest = bucket.entries.removeAt(0);
      bucket.estimatedBytes -= _estimateEntryBytes(oldest);
      removed = true;
    }
    if (bucket.estimatedBytes < 0) bucket.estimatedBytes = 0;
    if (removed) {
      bucket.evicted = true;
      bucket.indexByUtteranceId
        ..clear()
        ..addEntries([
          for (var i = 0; i < bucket.entries.length; i++)
            MapEntry(bucket.entries[i].identity.utteranceId, i),
        ]);
    }
  }

  static int _estimateEntryBytes(LiveCaptionEntry entry) {
    final textUnits =
        entry.sourceText.length +
        entry.stableSourcePrefix.length +
        entry.unstableSourceTail.length +
        (entry.translatedText?.length ?? 0) +
        entry.identity.utteranceId.length;
    return 192 + textUnits * 2;
  }
}

final class _RoomTranscript {
  final List<LiveCaptionEntry> entries = [];
  final Map<String, int> indexByUtteranceId = {};
  int estimatedBytes = 0;
  bool evicted = false;
}
