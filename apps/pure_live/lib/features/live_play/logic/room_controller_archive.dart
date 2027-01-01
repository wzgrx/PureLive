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
  ({int session, int source})? _input;
  bool _hasSample = false;
  Duration _ptsOffset = Duration.zero;
  Duration _lastRaw = Duration.zero;
  Duration _lastTracked = Duration.zero;
  Duration? _pendingSeek;
  Duration? _seekProgressAnchor;
  bool _inputHandoff = false;

  /// Current PTS baseline offset applied after an unannounced PTS reset.
  Duration get ptsOffset => _ptsOffset;

  /// Whether a user seek or input handoff is currently settling.
  bool get seeking => _pendingSeek != null;

  /// Current monotonically protected replay position.
  Duration get position => _pendingSeek ?? _lastTracked;

  /// Resets all tracking state (new recording, part switch, or leaving archive).
  void reset([String? partId]) {
    _partId = partId;
    _input = null;
    _hasSample = false;
    _ptsOffset = Duration.zero;
    _lastRaw = Duration.zero;
    _lastTracked = Duration.zero;
    _pendingSeek = null;
    _seekProgressAnchor = null;
    _inputHandoff = false;
  }

  /// Records an explicit user seek/scrub target, clearing any stale PTS offset.
  Duration beginSeek(Duration target, {Duration duration = Duration.zero}) {
    final bounded = _clamp(target, duration);
    _ptsOffset = Duration.zero;
    _pendingSeek = bounded;
    _seekProgressAnchor = null;
    _inputHandoff = false;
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
    ({int session, int source})? input,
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
    // A replacement rendition starts at the protected time. Do not apply the
    // previous input's PTS offset to that same time a second time.
    if (_input != null && input != _input && (_ptsOffset != Duration.zero || position > backwardResetThreshold)) {
      beginSeek(position, duration: duration);
      _inputHandoff = true;
    }
    _input = input;

    if (_pendingSeek case final target?) {
      if (status == PlaybackStatus.completed || (raw - target).abs() <= seekAckTolerance) {
        _inputHandoff = false;
        _pendingSeek = null;
        _seekProgressAnchor = null;
        _ptsOffset = Duration.zero;
        _hasSample = true;
        _lastRaw = raw;
        return _lastTracked = _clamp(raw, duration);
      }
      // A new decoder can play briefly from zero before its startup seek lands.
      // Those samples cannot establish a reset-PTS baseline.
      if (_inputHandoff && raw < backwardResetThreshold && target > backwardResetThreshold + seekAckTolerance) {
        return target;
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
          _inputHandoff = false;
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
  /// The old input is not a valid seek target during an archive handoff.
  bool get archiveChanging => _archiveOpening || _leavingArchive || _interrupted || _archive == null;

  /// A second reopen can arrive before the first resolver has produced a video.
  /// Keep its requested part and start together, including an explicit zero.
  ArchiveSelection? get archiveResumeSelection {
    final selection = _archiveSelection;
    if (selection == null || _leavingArchive) return null;
    final id = _archive?.video?.id;
    if (archiveChanging || id == null) return selection;
    if (_archive?.error != null && selection.partId != null && selection.partId != id) return selection;
    final position = archivePosition;
    final duration = _archive!.duration;
    final ended = session.state.status == PlaybackStatus.completed || duration > Duration.zero && position >= duration;
    return selection.withPlayback(id, ended ? Duration.zero : position);
  }

  /// Monotonically protected position of the active replay, resilient to
  /// unannounced HLS PTS resets.
  Duration get archivePosition {
    final archive = _archive;
    if (archive == null || _archiveOpening) return _archiveSelection?.resumeAt ?? Duration.zero;
    return _observeArchive(archive);
  }

  Duration _observeArchive(ArchivePlaybackController archive) => _archiveTracker.observe(
    rawPosition: archive.position,
    duration: archive.duration,
    status: archive.session.state.status,
    partId: archive.video?.id,
    input: archive.session.inputGeneration,
    busy: archive.busy,
  );

  /// Seeks the active replay to [target], clearing any accumulated PTS offset
  /// and anchoring the tracker to the requested destination.
  Future<void> seekArchive(Duration target) async {
    final archive = _archive;
    if (_disposed || archiveChanging || archive == null || archive.busy) return;
    final bounded = _archiveTracker.beginSeek(target, duration: archive.duration);
    final pending = archive.seek(bounded);
    _notify();
    await pending;
  }

  /// Steps the active replay by [delta] (e.g. `+10s` / `-10s`) relative to the
  /// protected [archivePosition], never relative to a corrupted reset PTS.
  Future<void> seekArchiveBy(Duration delta) => seekArchive(archivePosition + delta);

  /// Reuses the current archive and rate for a part switch, refresh or restart.
  Future<void> openArchivePart(String id, {Duration? start}) async {
    final archive = _archive;
    final selection = _archiveSelection;
    if (_disposed || archiveChanging || archive == null || selection == null || archive.busy) return;
    final generation = _archiveGeneration;
    final previousSelection = selection;
    // The initial selection may omit the part id resolved by the archive.
    final previousId = archive.video?.id ?? previousSelection.partId;
    _archiveSelection = selection.withPlayback(id, start);
    _archiveOpening = true;
    _notify();
    var opened = false;
    try {
      await archive.open(id, start: start);
      opened = true;
    } finally {
      if (!_disposed && generation == _archiveGeneration && identical(archive, _archive)) {
        _archiveOpening = false;
        final activeId = archive.video?.id;
        final switched = opened && activeId == id && archive.error == null;
        if (switched || (activeId != null && activeId != previousId)) {
          _archiveTracker.reset(activeId);
          if (start != null && start > Duration.zero) _archiveTracker.beginSeek(start);
        } else {
          _archiveSelection = previousSelection;
        }
        _archiveChanged();
      }
    }
  }
}

extension _RoomArchiveOps on LiveRoomController {
  void _handleArchiveChanged() {
    if (_disposed || archiveChanging) return;
    final archive = _archive!;
    _observeArchive(archive);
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
    archive?.removeListener(_archiveChanged);
    // Dispose fences the archive's own URL resolver synchronously, before any
    // stream-cancellation await can let a late source through.
    if (archive != null) {
      archive.dispose();
      _archiveRetirement = archive.retirement;
    }
    _archiveTracker.reset();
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

  Future<void> _playArchive(ArchiveSelection selection) {
    if (_disposed || _interrupted || _leavingArchive) return Future.value();
    _watchJournal.end(WatchStopReason.closed);
    final generation = ++_archiveGeneration;
    final partId = selection.partId ?? selection.recording.id;
    final start = selection.resumeAt;
    _archiveSelection = selection;
    _archiveOpening = true;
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
      if (_disposed || generation != _archiveGeneration) return;
      await _releaseArchive();
      if (_disposed || generation != _archiveGeneration) return;
      await session.stop();
      if (_disposed || generation != _archiveGeneration) return;
      chat.clear();
      _clearSuperChats();
      _retractions.add(const LiveRetraction.all());
      _setChat(ChatConnection.unsupported);
      final factory = archiveFactory;
      if (factory == null) throw StateError('Replay factory unavailable');
      final archive = factory(selection.recording)..addListener(_archiveChanged);
      archive.roomClock = () => _observeArchive(archive);
      _archive = archive;
      _archiveTracker.reset(partId);
      if (start != null && start > Duration.zero) {
        _archiveTracker.beginSeek(start);
      }
      _setChat(archive.supportsDanmaku ? ChatConnection.connected : ChatConnection.unsupported);
      _archiveMessages = archive.messages.listen(_onMessage);
      _archiveClears = archive.retractions.listen((event) {
        if (_disposed) return;
        chat.clear();
        _retractions.add(event);
      });
      try {
        await archive.open(partId, start: start);
      } finally {
        if (generation == _archiveGeneration) _archiveOpening = false;
      }
      if (_disposed || generation != _archiveGeneration) return;
      if (_audioOnly) await session.setAudioOnly(enabled: true);
      _archiveChanged();
    });
  }

  Future<void> _leaveArchive() async {
    if (!isArchive || _disposed || _leavingArchive || _interrupted) return;
    _watchJournal.end(WatchStopReason.closed);
    final generation = ++_archiveGeneration;
    _leavingArchive = true;
    _archiveOpening = false;
    _notify();
    try {
      await _archiveTransition.catchError((Object _) {});
      if (_disposed || generation != _archiveGeneration) return;
      await _releaseArchive();
      if (_disposed || generation != _archiveGeneration) return;
      await session.stop();
      if (_disposed || generation != _archiveGeneration) return;
      _archiveSelection = null;
      _leavingArchive = false;
      _filter.shapeOf = chatTextShaper(emotes, _room.platform);
      await session.setRate(1);
      if (_disposed || generation != _archiveGeneration) return;
      chat.clear();
      _retractions.add(const LiveRetraction.all());
      _armRefresh();
      await load();
    } catch (error) {
      if (!_disposed && generation == _archiveGeneration && _leavingArchive) {
        _failure = error;
        _stage = RoomStage.failed;
      }
      rethrow;
    } finally {
      if (generation == _archiveGeneration && _leavingArchive) {
        _leavingArchive = false;
        if (!_disposed) _notify();
      }
    }
  }
}
