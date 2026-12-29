import 'package:live_translate/src/contracts/subtitle_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Four-domain integer-microsecond timeline mapper and epoch fence.
///
/// Separates the immutable PTS mapping anchor from the moving playback clock
/// state so telemetry updates never corrupt source-to-media PTS mapping.
final class TranslationTimeline {
  /// Creates a timeline initialized at [initialEpoch].
  new({TranslationEpoch initialEpoch = const TranslationEpoch()}) : _epoch = initialEpoch;

  TranslationEpoch _epoch;
  TimelineAnchor? _ptsAnchor;

  MediaTimeUs _clockMediaUs = const MediaTimeUs(0);
  MonotonicTimeUs? _clockMonotonicUs;
  bool _hasPlaybackClock = false;
  int _playbackClockGeneration = 0;
  double _playbackRate = 1;
  bool _paused = false;
  bool _isLiveEdge = true;

  /// Current active epoch coordinate.
  TranslationEpoch get epoch => _epoch;

  /// Active immutable PTS-to-media anchor, if established.
  TimelineAnchor? get anchor => _ptsAnchor;

  /// Whether the player has reported a position since the last invalidation.
  bool get hasPlaybackClock => _hasPlaybackClock;

  /// Advances on every player position update and clock invalidation.
  int get playbackClockGeneration => _playbackClockGeneration;

  /// Monotonic origin of the current media estimate, including seek targets.
  MonotonicTimeUs? get lastPlaybackClockMonotonicUs => _clockMonotonicUs;

  /// Current playback rate.
  double get playbackRate => _playbackRate;

  /// Whether playback progression is currently paused.
  bool get paused => _paused;

  /// Whether playback is currently tracking the live edge.
  bool get isLiveEdge => _isLiveEdge;

  /// Establishes or refreshes the immutable PTS-to-media mapping anchor and
  /// synchronizes the moving playback clock origin.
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
    if (isLiveEdge != null) _isLiveEdge = isLiveEdge;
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

  /// Maps ingest timestamps without moving the player's playback clock.
  TimelineAnchor establishSourceAnchor({
    required SourceTimeUs sourceTimeUs,
    required MediaTimeUs mediaTimeUs,
    required MonotonicTimeUs monotonicTimeUs,
  }) {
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

  /// Updates the moving playback position without mutating the immutable PTS anchor.
  void updatePlaybackPosition({
    required MediaTimeUs mediaTimeUs,
    required MonotonicTimeUs monotonicTimeUs,
    double? playbackRate,
    bool? isLiveEdge,
  }) {
    _clockMediaUs = mediaTimeUs;
    _clockMonotonicUs = monotonicTimeUs;
    _hasPlaybackClock = true;
    _playbackClockGeneration++;
    if (playbackRate != null && playbackRate > 0 && playbackRate.isFinite) {
      _playbackRate = playbackRate;
    }
    if (isLiveEdge != null) _isLiveEdge = isLiveEdge;
  }

  /// Stops extrapolating until a fresh player tick, preserving the PTS mapping.
  void invalidatePlaybackClock() {
    _hasPlaybackClock = false;
    _clockMonotonicUs = null;
    _playbackClockGeneration++;
  }

  /// Freezes or unfreezes media progression without corrupting the PTS anchor.
  void setPaused({required bool paused, required MonotonicTimeUs monotonicTimeUs}) {
    if (_paused == paused) return;
    if (paused) {
      _clockMediaUs = currentMediaUs(monotonicTimeUs);
    } else {
      _hasPlaybackClock = false;
      _playbackClockGeneration++;
    }
    _clockMonotonicUs = monotonicTimeUs;
    _paused = paused;
  }

  /// Updates playback speed without altering the immutable PTS anchor.
  void setPlaybackRate(double rate, MonotonicTimeUs monotonicTimeUs) {
    if (rate <= 0 || !rate.isFinite) return;
    _clockMediaUs = currentMediaUs(monotonicTimeUs);
    _clockMonotonicUs = monotonicTimeUs;
    _playbackRate = rate;
  }

  /// Computes effective relay lead under arbitrary playback rate (`L / r`).
  int effectiveLeadUs(int rawLeadUs) {
    if (rawLeadUs <= 0) return 0;
    final r = _playbackRate > 0 ? _playbackRate : 1.0;
    return (rawLeadUs / r).round();
  }

  /// Maps a raw [sourceTimeUs] to [MediaTimeUs] if [frameEpoch] matches the active epoch.
  MediaTimeUs? mapSourceToMedia(SourceTimeUs sourceTimeUs, TranslationEpoch frameEpoch) {
    if (!isCurrentEpoch(frameEpoch)) return null;
    final current = _ptsAnchor;
    if (current == null || current.epoch != _epoch) return null;
    return current.mapSourceToMedia(sourceTimeUs);
  }

  /// Estimates the current [MediaTimeUs] at [monotonicTimeUs] (freezes while paused).
  MediaTimeUs currentMediaUs(MonotonicTimeUs monotonicTimeUs) {
    if (_paused) return _clockMediaUs;
    final origin = _clockMonotonicUs;
    if (origin == null) return _clockMediaUs;
    final deltaUs = monotonicTimeUs.us - origin.us;
    if (deltaUs <= 0) return _clockMediaUs;
    return MediaTimeUs(_clockMediaUs.us + (deltaUs * _playbackRate).round());
  }

  /// Applies the signed speech offset to the estimated player position.
  MediaTimeUs effectivePresentationMediaUs(MonotonicTimeUs monotonicTimeUs, {int speechOffsetMs = 0}) =>
      MediaTimeUs(currentMediaUs(monotonicTimeUs).us + speechOffsetMs * 1000);

  /// Checks whether [candidate] matches the live active epoch.
  bool isCurrentEpoch(TranslationEpoch candidate) => candidate == _epoch;

  /// Room switch: bumps `sessionGeneration` and resets both PTS and clock origins.
  TranslationEpoch onRoomChanged({MonotonicTimeUs? monotonicTimeUs}) {
    _epoch = _epoch.nextSession();
    _ptsAnchor = null;
    _clockMediaUs = const MediaTimeUs(0);
    invalidatePlaybackClock();
    _paused = false;
    _isLiveEdge = true;
    return _epoch;
  }

  /// Source or line switch: bumps `sourceGeneration`.
  TranslationEpoch onSourceChanged() {
    _epoch = _epoch.nextSource();
    _ptsAnchor = null;
    invalidatePlaybackClock();
    return _epoch;
  }

  /// Seek or live-rewind move: bumps `seekEpoch` and moves clock origin to [targetMediaUs].
  TranslationEpoch onSeek(MediaTimeUs targetMediaUs, MonotonicTimeUs monotonicTimeUs, {bool isLiveEdge = false}) {
    _epoch = _epoch.nextSeek();
    _ptsAnchor = null;
    _clockMediaUs = targetMediaUs;
    _clockMonotonicUs = monotonicTimeUs;
    _hasPlaybackClock = false;
    _playbackClockGeneration++;
    _isLiveEdge = isLiveEdge;
    return _epoch;
  }

  /// Audio track switch: bumps `audioTrackEpoch`.
  TranslationEpoch onAudioTrackChanged() {
    invalidatePlaybackClock();
    return _epoch = _epoch.nextAudioTrack();
  }

  /// Provider, model, or language switch: bumps `providerEpoch`.
  TranslationEpoch onProviderChanged() => _epoch = _epoch.nextProvider();
}

/// Dual-threshold bounded transcript store isolated per room key.
///
/// Enforces max `2,000` entries AND `8 MiB` estimated memory (FIFO eviction plus
/// single-entry truncation) so long sessions never exceed memory bounds.
final class CaptionTranscriptStore {
  /// Creates a bounded transcript store.
  new({this.maxEntries = 2000, this.maxEstimatedBytes = 8 * 1024 * 1024});

  /// Maximum committed entries retained per room.
  final int maxEntries;

  /// Maximum estimated memory budget retained per room in bytes.
  final int maxEstimatedBytes;

  final Map<String, _RoomTranscript> _rooms = {};

  /// Returns an unmodifiable snapshot of committed captions for [roomKey].
  List<LiveCaptionEntry> entriesFor(String roomKey) => List.unmodifiable(_rooms[roomKey]?.entries ?? const []);

  /// Whether older entries were evicted for [roomKey].
  bool wasEvicted(String roomKey) => _rooms[roomKey]?.evicted ?? false;

  /// Estimated resident byte size for [roomKey].
  int estimatedBytesFor(String roomKey) => _rooms[roomKey]?.estimatedBytes ?? 0;

  /// Number of committed entries stored for [roomKey].
  int countFor(String roomKey) => _rooms[roomKey]?.entries.length ?? 0;

  /// Idempotently upserts a committed caption by `utteranceId`.
  void upsertCommitted(String roomKey, LiveCaptionEntry entry) {
    if (roomKey.isEmpty || entry.phase != CaptionPhase.committed) return;
    final bounded = _clampSingleEntry(entry);
    final bucket = _rooms.putIfAbsent(roomKey, _RoomTranscript.new);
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

  /// Migrates stored transcript entries when a room's canonical identity key
  /// resolves after initial entry without discarding already-committed captions.
  void migrateRoom(String fromRoomKey, String toRoomKey) {
    if (fromRoomKey.isEmpty || toRoomKey.isEmpty || fromRoomKey == toRoomKey) return;
    final moved = _rooms.remove(fromRoomKey);
    if (moved == null || moved.entries.isEmpty) return;
    final existing = _rooms[toRoomKey];
    if (existing == null) {
      _rooms[toRoomKey] = moved;
      return;
    }
    for (final entry in moved.entries) {
      if (!existing.indexByUtteranceId.containsKey(entry.identity.utteranceId)) {
        upsertCommitted(toRoomKey, entry);
      }
    }
  }

  /// Clears stored transcript entries for [roomKey].
  void clearRoom(String roomKey) => _rooms.remove(roomKey);

  /// Clears stored transcript entries across all rooms.
  void clearAll() => _rooms.clear();

  LiveCaptionEntry _clampSingleEntry(LiveCaptionEntry entry) {
    if (_estimateEntryBytes(entry) <= maxEstimatedBytes) return entry;
    final budgetChars = ((maxEstimatedBytes - 256) ~/ 8).clamp(64, 16384);
    String clip(String s) => s.length <= budgetChars ? s : s.substring(0, budgetChars);
    return entry.copyWith(
      sourceText: clip(entry.sourceText),
      stableSourcePrefix: clip(entry.stableSourcePrefix),
      unstableSourceTail: clip(entry.unstableSourceTail),
      translatedText: entry.translatedText == null ? null : clip(entry.translatedText!),
    );
  }

  void _enforceBounds(_RoomTranscript bucket) {
    var removed = false;
    while (bucket.entries.length > maxEntries ||
        (bucket.estimatedBytes > maxEstimatedBytes && bucket.entries.isNotEmpty)) {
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
          for (var i = 0; i < bucket.entries.length; i++) MapEntry(bucket.entries[i].identity.utteranceId, i),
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
