import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';

import 'bilingual_srt_exporter.dart';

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
    this.onChanged,
    this.maxEntries = 2000,
    this.maxEstimatedBytes = 8 * 1024 * 1024,
  });

  final void Function()? onChanged;
  final int maxEntries;
  final int maxEstimatedBytes;

  final Map<String, _RoomTranscript> _rooms = {};

  List<LiveCaptionEntry> entriesFor(String roomKey) =>
      _rooms[roomKey]?.entries ?? const [];

  bool wasEvicted(String roomKey) => _rooms[roomKey]?.evicted ?? false;

  int estimatedBytesFor(String roomKey) => _rooms[roomKey]?.estimatedBytes ?? 0;

  int countFor(String roomKey) => _rooms[roomKey]?.slots.length ?? 0;

  LiveCaptionEntry? entryFor(String roomKey, String utteranceId) {
    final bucket = _rooms[roomKey];
    if (bucket == null) return null;
    final slot = bucket.slots[utteranceId];
    if (slot == null) return null;
    return bucket.pages[slot ~/ _CaptionPages.size]![slot % _CaptionPages.size];
  }

  /// Idempotently upserts a committed caption by `utteranceId`.
  /// Truncates individually oversized entries so even a single caption can never
  /// violate [maxEstimatedBytes] (P2-3).
  void upsertCommitted(String roomKey, LiveCaptionEntry entry) {
    if (roomKey.isEmpty || entry.phase != CaptionPhase.committed) return;
    final bounded = _clampSingleEntry(entry);
    if (maxEntries <= 0 || _estimateEntryBytes(bounded) > maxEstimatedBytes) return;
    final bucket = _rooms.putIfAbsent(roomKey, _RoomTranscript.new);
    bucket.upsert(bounded);
    while (bucket.slots.isNotEmpty &&
        (bucket.slots.length > maxEntries || bucket.estimatedBytes > maxEstimatedBytes)) {
      bucket.evictFirst();
    }
    onChanged?.call();
  }

  static bool _timed(LiveCaptionEntry entry) {
    final id = entry.identity;
    final start = id.mediaStartUs.us;
    final end = id.mediaEndUs?.us;
    return entry.phase == CaptionPhase.committed && id.hasMediaTiming &&
        start >= 0 && end != null && end ~/ 1000 > start ~/ 1000;
  }

  static bool canExportSrt(List<LiveCaptionEntry> entries) {
    if (entries is _CaptionPages) return entries.canExport;
    return entries.isNotEmpty && entries.every(
      (e) => _timed(e) && e.identity.epoch == entries.first.identity.epoch,
    );
  }

  String? exportSrt(String roomKey, {required bool targetOnTop}) {
    final entries = entriesFor(roomKey);
    if (!canExportSrt(entries)) return null;
    final result = BilingualSrtExporter.formatSrt([
      for (final entry in entries)
        SrtCue(
          startUs: entry.identity.mediaStartUs.us,
          endUs: entry.identity.mediaEndUs!.us,
          sourceText: entry.sourceText,
          translatedText: entry.translatedText ?? '',
        ),
    ], SubtitleExportVariant.bilingual, targetOnTop: targetOnTop);
    return result.cueCount == 0 ? null : result.content;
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
    TranslationEpoch? playbackEpoch,
  }) {
    final bucket = _rooms[roomKey];
    if (bucket == null || bucket.slots.isEmpty) return null;
    final subtitleUs = mediaTimeUs.us - (subtitleOffsetMs ?? userOffsetMs) * 1000;
    final speechUs = mediaTimeUs.us - (speechOffsetMs ?? userOffsetMs) * 1000;
    // Newest insertion wins for overlapping cues. A late translation can
    // move a cue in either direction, so do not assume sorted timestamps.
    final firstPage = bucket.first ~/ _CaptionPages.size;
    final lastPage = (bucket.first + bucket.slots.length - 1) ~/ _CaptionPages.size;
    for (var key = lastPage; key >= firstPage; key--) {
      final page = bucket.pages[key]!;
      final bounds = bucket.windows[key] ??= _CaptionWindow(page);
      if (!bounds.contains(subtitleUs, defaultWindowUs) &&
          !bounds.contains(speechUs, defaultWindowUs)) continue;
      for (var i = page.length - 1; i >= 0; i--) {
        final cue = page[i];
        if (cue == null) continue;
        final id = cue.identity;
        if (playbackEpoch != null && !playbackEpoch.sharesPlaybackClock(id.epoch)) continue;
        final time = cue.isFromExistingSubtitle ? subtitleUs : speechUs;
        final start = id.mediaStartUs.us;
        if (time >= start && time < (id.mediaEndUs?.us ?? start + defaultWindowUs)) {
          return cue;
        }
      }
    }
    return null;
  }

  void clearRoom(String roomKey) {
    if (_rooms.remove(roomKey) != null) onChanged?.call();
  }

  void clearAll() {
    if (_rooms.isEmpty) return;
    _rooms.clear();
    onChanged?.call();
  }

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

// One lazy interval per 32 captions, built only for a room using DVR.
// Keep open-ended cues separate because the caller sets their duration.
final class _CaptionWindow {
  _CaptionWindow(List<LiveCaptionEntry?> page) {
    for (final cue in page) {
      if (cue == null) continue;
      final start = cue.identity.mediaStartUs.us;
      final end = cue.identity.mediaEndUs?.us;
      if (_first == null || start < _first!) _first = start;
      if (end == null) {
        if (_lastOpen == null || start > _lastOpen!) _lastOpen = start;
      } else if (_end == null || end > _end!) {
        _end = end;
      }
    }
  }

  int? _first, _end, _lastOpen;

  bool contains(int time, int window) =>
      _first != null && time >= _first! &&
      ((_end != null && time < _end!) ||
       (_lastOpen != null && time < _lastOpen! + window));
}

final class _RoomTranscript {
  // Monotonic slots keep revisions and FIFO evictions O(1). Published pages
  // are immutable, so an open reader never sees half of the next update.
  final slots = <String, int>{};
  final pages = <int, List<LiveCaptionEntry?>>{};
  final windows = <int, _CaptionWindow>{};
  final epochs = <TranslationEpoch, int>{};
  int missingTime = 0;
  int first = 0;
  int estimatedBytes = 0;
  bool evicted = false;
  _CaptionPages? _snapshot;

  List<LiveCaptionEntry> get entries => _snapshot ??= _CaptionPages(
    Map.of(pages), first, slots.length, missingTime == 0 && epochs.length == 1,
  );

  void _write(int slot, LiveCaptionEntry? next) {
    final key = slot ~/ _CaptionPages.size;
    windows.remove(key);
    final old = pages[key];
    final page = old == null
        ? List<LiveCaptionEntry?>.filled(_CaptionPages.size, null)
        : old.toList(growable: false);
    final offset = slot % _CaptionPages.size;
    final previous = page[offset];
    if (previous != null) _account(previous, -1);
    if (next != null) _account(next, 1);
    page[offset] = next;
    if (next == null && (offset == _CaptionPages.size - 1 || slots.isEmpty)) {
      pages.remove(key);
    } else {
      pages[key] = page;
    }
    _snapshot = null;
  }

  void _account(LiveCaptionEntry entry, int delta) {
    estimatedBytes += delta * CaptionTranscriptStore._estimateEntryBytes(entry);
    if (!CaptionTranscriptStore._timed(entry)) missingTime += delta;
    final epoch = entry.identity.epoch;
    final count = (epochs[epoch] ?? 0) + delta;
    if (count == 0) {
      epochs.remove(epoch);
    } else {
      epochs[epoch] = count;
    }
  }

  void upsert(LiveCaptionEntry entry) {
    final id = entry.identity.utteranceId;
    final slot = slots[id] ?? (first + slots.length);
    slots[id] = slot;
    _write(slot, entry);
  }

  void evictFirst() {
    final entry = pages[first ~/ _CaptionPages.size]![first % _CaptionPages.size]!;
    slots.remove(entry.identity.utteranceId);
    _write(first++, null);
    evicted = true;
  }
}

final class _CaptionPages extends ListBase<LiveCaptionEntry> {
  _CaptionPages(this._pages, this._first, this._length, this.canExport);
  static const size = 32;
  final Map<int, List<LiveCaptionEntry?>> _pages;
  final int _first;
  final bool canExport;
  final int _length;
  @override
  int get length => _length;

  @override
  LiveCaptionEntry operator [](int index) {
    RangeError.checkValidIndex(index, this);
    final slot = _first + index;
    return _pages[slot ~/ size]![slot % size]!;
  }

  @override
  set length(int value) => throw UnsupportedError('Read-only transcript');
  @override
  void operator []=(int index, LiveCaptionEntry value) =>
      throw UnsupportedError('Read-only transcript');
}
