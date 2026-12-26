part of 'room_controller.dart';

/// Monotonically protected replay timeline tracker (#360).
///
/// Long HLS recordings occasionally cross segment boundaries whose internal PTS
/// resets to an earlier epoch without an `#EXT-X-DISCONTINUITY` tag. When the
/// player's raw `position` suddenly drops backwards during continuous playback
/// (without an explicit user seek), this tracker records the PTS baseline offset
/// so displayed time, scrubbing, and `±10s` steps stay anchored to the real
/// elapsed timeline. Explicit user seeks immediately clear the old offset and
/// anchor to the user's target.
final class ReplayPositionTracker {
  /// Creates a tracker.
  new({this.backwardResetThreshold = const Duration(seconds: 5), this.seekAckTolerance = const Duration(seconds: 5)});

  /// Backward raw-PTS drop larger than this during continuous playback is
  /// treated as an unannounced PTS epoch reset rather than decoder jitter.
  final Duration backwardResetThreshold;

  /// Distance within which a player position acknowledges an explicit seek.
  final Duration seekAckTolerance;

  String? _partId;
  bool _hasSample = false;
  Duration _ptsOffset = Duration.zero;
  Duration _lastRaw = Duration.zero;
  Duration _lastTracked = Duration.zero;
  Duration? _pendingSeek;
  Duration? _seekProgressAnchor;

  /// Current PTS baseline offset applied after an unannounced PTS reset.
  Duration get ptsOffset => _ptsOffset;

  /// Whether an explicit user seek target is currently settling.
  bool get seeking => _pendingSeek != null;

  /// Current monotonically protected replay position.
  Duration get position => _pendingSeek ?? _lastTracked;

  /// Resets all tracking state (new recording, part switch, or leaving archive).
  void reset([String? partId]) {
    _partId = partId;
    _hasSample = false;
    _ptsOffset = Duration.zero;
    _lastRaw = Duration.zero;
    _lastTracked = Duration.zero;
    _pendingSeek = null;
    _seekProgressAnchor = null;
  }

  /// Records an explicit user seek/scrub target, clearing any stale PTS offset.
  Duration beginSeek(Duration target, {Duration duration = Duration.zero}) {
    final bounded = _clamp(target, duration);
    _ptsOffset = Duration.zero;
    _pendingSeek = bounded;
    _seekProgressAnchor = null;
    _lastTracked = bounded;
    _hasSample = false;
    return bounded;
  }

  /// Feeds a raw position reading from the active archive controller / player.
  Duration observe({
    required Duration rawPosition,
    required Duration duration,
    required PlaybackStatus status,
    String? partId,
    bool busy = false,
  }) {
    if (partId != null && _partId != null && partId != _partId) {
      reset(partId);
    } else if (partId != null) {
      _partId = partId;
    }
    final raw = rawPosition.isNegative ? Duration.zero : rawPosition;
    if (busy || status == PlaybackStatus.opening || status == PlaybackStatus.idle) {
      return position;
    }

    if (_pendingSeek case final target?) {
      if (status == PlaybackStatus.completed || (raw - target).abs() <= seekAckTolerance) {
        _pendingSeek = null;
        _seekProgressAnchor = null;
        _ptsOffset = Duration.zero;
        _hasSample = true;
        _lastRaw = raw;
        return _lastTracked = _clamp(raw, duration);
      }
      // If the player resumed forward playback inside a reset-PTS segment after
      // seeking, re-anchor the PTS offset cleanly to the requested seek target.
      if (status == PlaybackStatus.playing) {
        final anchor = _seekProgressAnchor;
        if (anchor == null || raw < anchor) {
          _seekProgressAnchor = raw;
        } else if (raw - anchor >= const Duration(seconds: 1)) {
          final delta = raw - anchor;
          _ptsOffset = target - anchor;
          _lastRaw = raw;
          _lastTracked = _clamp(target + delta, duration);
          _pendingSeek = null;
          _seekProgressAnchor = null;
          _hasSample = true;
          return _lastTracked;
        }
      }
      return target;
    }

    if (!_hasSample) {
      _hasSample = true;
      _lastRaw = raw;
      return _lastTracked = _clamp(raw, duration);
    }

    if (raw + backwardResetThreshold < _lastRaw) {
      // Unannounced HLS PTS reset/wrap: preserve the real elapsed position
      // continuously across the discontinuity.
      _ptsOffset = _lastTracked - raw;
      _lastRaw = raw;
      return _lastTracked = _clamp(_ptsOffset + raw, duration);
    }

    final candidate = _ptsOffset + raw;
    if (candidate < _lastTracked) {
      // Ignore small decoder backward jitter (<= backwardResetThreshold).
      if (raw > _lastRaw) _lastRaw = raw;
      return _lastTracked;
    }

    _lastRaw = raw;
    return _lastTracked = _clamp(candidate, duration);
  }

  static Duration _clamp(Duration value, Duration duration) {
    if (value.isNegative) return Duration.zero;
    if (duration > Duration.zero && value > duration) return duration;
    return value;
  }
}

/// Public replay timeline helpers exposed on [LiveRoomController] (#360).
extension RoomArchiveTimelineOps on LiveRoomController {
  /// Monotonically protected position of the active replay, resilient to
  /// unannounced HLS PTS resets.
  Duration get archivePosition {
    final archive = _archive;
    if (archive == null) return Duration.zero;
    return _archiveTracker.observe(
      rawPosition: archive.position,
      duration: archive.duration,
      status: archive.session.state.status,
      partId: archive.video?.id,
      busy: archive.busy,
    );
  }

  /// Seeks the active replay to [target], clearing any accumulated PTS offset
  /// and anchoring the tracker to the requested destination.
  Future<void> seekArchive(Duration target) async {
    final archive = _archive;
    if (archive == null || archive.busy) return;
    final bounded = _archiveTracker.beginSeek(target, duration: archive.duration);
    _notify();
    await archive.seek(bounded);
  }

  /// Steps the active replay by [delta] (e.g. `+10s` / `-10s`) relative to the
  /// protected [archivePosition], never relative to a corrupted reset PTS.
  Future<void> seekArchiveBy(Duration delta) => seekArchive(archivePosition + delta);
}

extension _RoomArchiveOps on LiveRoomController {
  void _handleArchiveChanged() {
    if (_disposed || _interrupted || _archive == null) return;
    final archive = _archive!;
    _archiveTracker.observe(
      rawPosition: archive.position,
      duration: archive.duration,
      status: archive.session.state.status,
      partId: archive.video?.id,
      busy: archive.busy,
    );
    _failure = archive.error;
    _stage = archive.error != null
        ? RoomStage.unplayable
        : archive.video == null
        ? RoomStage.loading
        : RoomStage.playing;
    _qualities = [
      for (final q in archive.qualities)
        if (q.playable) LivePlayQuality(quality: q.label, id: q.id),
    ];
    _qualityIndex = _qualities
        .indexWhere((q) => '${q.id}' == archive.qualityId)
        .clamp(0, _qualities.isEmpty ? 0 : _qualities.length - 1);
    _switching = archive.busy;
    _watchJournal.observeCurrent();
    _notify();
  }

  Future<void> _releaseArchive() async {
    final archive = _archive;
    _archive = null;
    _archiveTracker.reset();
    archive?.removeListener(_archiveChanged);
    // Dispose fences the archive's own URL resolver synchronously, before any
    // stream-cancellation await can let a late source through.
    if (archive != null) {
      archive.dispose();
      _archiveRetirement = archive.retirement;
    }
    final messages = _archiveMessages;
    final clears = _archiveClears;
    _archiveMessages = null;
    _archiveClears = null;
    await Future.wait<void>([
      if (messages != null) messages.cancel(),
      if (clears != null) clears.cancel(),
      if (archive != null) _archiveRetirement,
    ]);
  }

  Future<void> _playArchive(ArchiveSelection selection, {String? partId, Duration? start}) {
    if (_interrupted) return Future.value();
    _watchJournal.end(WatchStopReason.closed);
    final generation = ++_archiveGeneration;
    _archiveSelection = selection;
    _filter.shapeOf = chatTextShaper(emotes, selection.recording.platform);
    _opens++;
    _epoch++;
    _cancelRefreshTimer();
    _superChatTimer?.cancel();
    _superChatTimer = null;
    _stage = RoomStage.loading;
    _notify();
    return _archiveTransition = _archiveTransition.catchError((Object _) {}).then((_) async {
      if (_disposed || generation != _archiveGeneration) return;
      await _syncDanmaku();
      await _releaseArchive();
      await session.stop();
      if (_disposed || generation != _archiveGeneration) return;
      chat.clear();
      _clearSuperChats();
      _retractions.add(const LiveRetraction.all());
      _setChat(ChatConnection.unsupported);
      final factory = archiveFactory;
      if (factory == null) throw StateError('Replay factory unavailable');
      final archive = factory(selection.recording)..addListener(_archiveChanged);
      _archive = archive;
      _archiveTracker.reset(partId ?? selection.recording.id);
      if (start != null && start > Duration.zero) {
        _archiveTracker.beginSeek(start, duration: selection.recording.duration);
      }
      _setChat(archive.supportsDanmaku ? ChatConnection.connected : ChatConnection.unsupported);
      _archiveMessages = archive.messages.listen(_onMessage);
      _archiveClears = archive.retractions.listen((event) {
        if (_disposed) return;
        chat.clear();
        _retractions.add(event);
      });
      await archive.open(partId ?? selection.recording.id, start: start);
      if (_disposed || generation != _archiveGeneration) return;
      if (_audioOnly) await session.setAudioOnly(enabled: true);
      _archiveChanged();
    });
  }

  Future<void> _leaveArchive() async {
    if (!isArchive || _disposed) return;
    _watchJournal.end(WatchStopReason.closed);
    final generation = ++_archiveGeneration;
    await _archiveTransition.catchError((Object _) {});
    if (_disposed || generation != _archiveGeneration) return;
    await _releaseArchive();
    await session.stop();
    if (_disposed || generation != _archiveGeneration) return;
    _archiveSelection = null;
    _filter.shapeOf = chatTextShaper(emotes, _room.platform);
    await session.setRate(1);
    chat.clear();
    _retractions.add(const LiveRetraction.all());
    _armRefresh();
    await load();
  }
}
