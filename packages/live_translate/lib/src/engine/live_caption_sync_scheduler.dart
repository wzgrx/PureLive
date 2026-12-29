import 'dart:async';
import 'dart:math' as math;

import 'package:live_translate/src/contracts/subtitle_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/engine/translation_timeline.dart';

typedef _Pending = ({LiveCaptionEntry entry, int due, int order, bool immediate});

/// Presents speech revisions against the player clock without changing their PTS.
final class LiveCaptionSyncScheduler {
  /// Creates a scheduler with an optional deterministic timer source.
  new({
    required TranslationTimeline timeline,
    required MonotonicTimeUs Function() nowMonotonic,
    required void Function(LiveCaptionEntry entry) onRelease,
    required int Function() speechOffsetMs,
    Timer Function(Duration, void Function())? timerFactory,
  }) : _timeline = timeline,
       _now = nowMonotonic,
       _release = onRelease,
       _offset = speechOffsetMs,
       _timerFactory = timerFactory ?? Timer.new,
       _lastTick = timeline.lastPlaybackClockMonotonicUs,
       _epoch = timeline.epoch;

  /// Maximum number of outstanding revisions.
  static const maxPending = 128;

  // Live and HLS buffers can legitimately lead playback by tens of seconds.
  static const int _crossDomainMismatchThresholdUs = 120000000;

  final TranslationTimeline _timeline;
  final MonotonicTimeUs Function() _now;
  final void Function(LiveCaptionEntry) _release;
  final int Function() _offset;
  final Timer Function(Duration, void Function()) _timerFactory;
  final _pending = <_Pending>[];
  final _utteranceOrderMap = <String, int>{};
  TranslationEpoch _epoch;
  int _lastReleasedUtteranceOrder = 0;
  LiveCaptionEntry? _lastReleased;
  String? get _lastReleasedUtteranceId => _lastReleased?.identity.utteranceId;
  int _domainOffsetUs = 0;
  MonotonicTimeUs? _lastTick;
  int _nextOrder = 0;
  Timer? _timer;
  bool _paused = false;
  bool _awaitingPostResumeClock = false;
  bool _awaitingClockResync = false;
  bool _disposed = false;

  /// Number of revisions awaiting presentation.
  int get pendingCount => _pending.length;

  // Streaming MT can emit several tokens and a final with identical revision numbers.
  bool _newer(LiveCaptionEntry next, LiveCaptionEntry prior) {
    final a = next.identity;
    final b = prior.identity;
    if (next.phase != prior.phase) return next.phase.index > prior.phase.index;
    if (a.translationRevision != b.translationRevision) return a.translationRevision > b.translationRevision;
    if (a.sourceRevision != b.sourceRevision) return a.sourceRevision > b.sourceRevision;
    if (prior.translationStatus == CaptionTranslationStatus.ready) return false;
    return next.translationStatus != prior.translationStatus ||
        next.translatedText != prior.translatedText ||
        next.sourceText != prior.sourceText;
  }

  int _due(LiveCaptionEntry entry, {required bool displayed}) {
    final start = entry.identity.mediaStartUs.us;
    final end = entry.identity.mediaEndUs?.us ?? start;
    if (entry.phase != CaptionPhase.committed) return end - 120000;
    if (displayed) return math.max(end - 120000, start);
    return start + math.min(400000, math.max(0, end - start) ~/ 2);
  }

  /// Coalesces superseded revisions while retaining earlier incremental speech.
  void enqueue(LiveCaptionEntry entry) {
    if (_disposed || !_timeline.isCurrentEpoch(entry.identity.epoch)) return;
    if (_epoch != _timeline.epoch) clear();
    if (!_timeline.hasPlaybackClock && !_paused && !_awaitingPostResumeClock && !_awaitingClockResync) {
      _release(entry);
      return;
    }
    final id = entry.identity.utteranceId;
    // Keep recent IDs for late MT without retaining the entire live session.
    if (_utteranceOrderMap.length >= maxPending * 2 && !_utteranceOrderMap.containsKey(id)) {
      final oldest = _utteranceOrderMap.keys.firstWhere(
        (key) => key != _lastReleasedUtteranceId && !_pending.any((p) => p.entry.identity.utteranceId == key),
      );
      _utteranceOrderMap.remove(oldest);
    }
    // A correction can arrive after the ID itself aged out of the recent map.
    if (_lastReleased != null &&
        !_utteranceOrderMap.containsKey(id) &&
        entry.identity.mediaStartUs.us < _lastReleased!.identity.mediaStartUs.us) {
      return;
    }
    final order = _utteranceOrderMap.putIfAbsent(id, () => ++_nextOrder);
    final displayed = id == _lastReleasedUtteranceId;
    if (order < _lastReleasedUtteranceOrder || (displayed && !_newer(entry, _lastReleased!))) return;
    final due = _due(entry, displayed: displayed);
    final committed = entry.phase == CaptionPhase.committed;
    for (final old in _pending) {
      if (old.order != order) continue;
      if (old.entry.phase == CaptionPhase.committed && !committed && due < old.due) continue;
      if (!_newer(entry, old.entry)) return;
    }
    final now = _effectiveNow();

    // Same-span translations can upgrade the displayed text immediately.
    // For new audio, only a fresh clock can confirm that its deadline has passed.
    final prevEndUs = _lastReleased?.identity.mediaEndUs?.us ?? _lastReleased?.identity.mediaStartUs.us;
    final nextEndUs = entry.identity.mediaEndUs?.us ?? entry.identity.mediaStartUs.us;
    final extendsFutureAudio = prevEndUs != null && nextEndUs > prevEndUs && (now == null || due > now);
    final immediate = displayed && !extendsFutureAudio;
    final ready = committed && entry.translationStatus == CaptionTranslationStatus.ready && now != null && due <= now;
    _pending.removeWhere(
      (old) =>
          old.order == order &&
          (old.entry.phase == CaptionPhase.committed ? committed : displayed || ready || old.due >= due),
    );
    _pending.add((entry: entry, due: due, order: order, immediate: immediate));
    _pending.sort((a, b) => a.due == b.due ? a.order.compareTo(b.order) : a.due.compareTo(b.due));
    if (_pending.length > maxPending) _pending.removeAt(0);
    _flush();
  }

  int? _effectiveNow() {
    if (_paused || _awaitingPostResumeClock || _awaitingClockResync || _disposed) return null;
    final now = _now();
    // Rate changes also move the timeline origin, but do not constitute telemetry.
    final last = _lastTick ?? _timeline.lastPlaybackClockMonotonicUs;
    if (_timeline.hasPlaybackClock && last != null && now.us - last.us > 4000000) return null;
    return _timeline.effectivePresentationMediaUs(now, speechOffsetMs: _offset()).us + _domainOffsetUs;
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    if (_epoch != _timeline.epoch) clear();
    final position = _effectiveNow();
    if (position == null || _pending.isEmpty) return;
    var now = position;
    final clock = _timeline.hasPlaybackClock;
    // Check distinct queued utterances here so paused and stalled arrivals
    // are evaluated against the first fresh player position too.
    final first = _pending.first;
    final firstDelta = first.due - now;

    // A source anchor already maps container PTS to playback time. Even a
    // multi-minute gap can be legitimate when the viewer rewinds a live stream.
    if (clock &&
        _timeline.anchor == null &&
        firstDelta.abs() > _crossDomainMismatchThresholdUs &&
        !_pending.any((p) => p.immediate)) {
      final second = _pending.indexWhere((p) => p.order != first.order);
      if (second < 0 && first.due < now) return;
      final delta = second < 0 ? 0 : _pending[second].due - now;
      if (delta.abs() > _crossDomainMismatchThresholdUs &&
          delta.sign == firstDelta.sign &&
          (_pending[second].due - first.due).abs() <= 30000000) {
        _domainOffsetUs += delta + 150000;
        now += delta + 150000;
      }
    }
    if (clock && now - _pending.first.due > 6000000) {
      final latest = _pending.lastIndexWhere((p) => p.due <= now);
      if (_pending[latest].order != _pending.first.order) _pending.removeRange(0, latest);
    }
    while (_pending.isNotEmpty) {
      final upgrade = _pending.indexWhere((p) => p.immediate);
      final index = upgrade < 0 ? 0 : upgrade;
      final item = _pending[index];
      if (clock && upgrade < 0) {
        if (item.due > now) {
          final delay = ((item.due - now) / _timeline.playbackRate).round().clamp(16000, 250000);
          _timer = _timerFactory(Duration(microseconds: delay), _flush);
          return;
        }
      }
      _pending.removeAt(index);
      if (item.order == _lastReleasedUtteranceOrder && !_newer(item.entry, _lastReleased!)) continue;
      _lastReleased = item.entry;
      _lastReleasedUtteranceOrder = item.order;
      _pending.removeWhere((p) => p.order < item.order);
      _release(item.entry);
    }
  }

  /// Freezes presentation until resume and a subsequent player tick.
  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    _awaitingPostResumeClock = !paused;
    _timer?.cancel();
    if (paused) discardPartials();
  }

  /// Removes unfinished speech from a session that has stopped capturing.
  void discardPartials() {
    _pending.removeWhere((p) => p.entry.phase != CaptionPhase.committed);
    if (_pending.isEmpty) _timer?.cancel();
  }

  /// Drops stale speech and holds new captions until the next player tick.
  void onPlaybackClockInvalidated() {
    clear();
    _awaitingClockResync = true;
  }

  /// Accepts fresh position telemetry after the timeline has been updated.
  void onPlaybackClockUpdated() {
    _lastTick = _timeline.lastPlaybackClockMonotonicUs;
    if (_timeline.hasPlaybackClock) {
      _awaitingClockResync = false;
      if (!_paused) _awaitingPostResumeClock = false;
    }
    _flush();
  }

  /// Recomputes deadlines after an offset or speed adjustment.
  void onOffsetOrRateChanged() => _flush();

  /// Discards all pending speech and presentation history.
  void clear() {
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    _utteranceOrderMap.clear();
    _epoch = _timeline.epoch;
    _lastReleased = null;
    _lastReleasedUtteranceOrder = 0;
    _domainOffsetUs = 0;
    _awaitingClockResync = false;
    _nextOrder = 0;
    _lastTick = _timeline.lastPlaybackClockMonotonicUs;
  }

  /// Resets the current presentation domain.
  void reset() => clear();

  /// Stops presentation permanently.
  void dispose() {
    _disposed = true;
    clear();
  }
}
