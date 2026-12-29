part of 'session.dart';

/// Playback/buffering event handling, G02.2 buffering reconciliation, and
/// stall watchdogs of [PlaybackSession].
extension _SessionWatchdogs on PlaybackSession {
  // Engine events.

  bool get _accepting => _fence.accepts(_fence.generation);

  void _onEvent(EngineEvent event) {
    if (_disposed) return;
    final session = _session;
    switch (event) {
      case EnginePlaying(:final playing):
        _playing = playing;
        if (_accepting) _onPlaying(playing, session);
      case EngineBuffering(:final buffering):
        if (buffering != _buffering) _resetProgress();
        _buffering = buffering;
        if (_accepting) _onBuffering(buffering, session);
      case EngineCompleted():
        if (_accepting) _onCompleted(session);
      case EngineVideoSize(:final width, :final height):
        if (_accepting && width > 0 && height > 0) {
          final timing = _timing;
          timing?.mark(OpenTiming.firstFrame);
          _emit(_state.copyWith(videoWidth: width, videoHeight: height));
          if (timing != null && identical(_timing, timing) && _timingPlaying) {
            timing.mark(OpenTiming.playing);
            _finishTiming(timing, null);
          }
        }
      case EngineFrameRate(:final fps):
        if (_accepting && fps > 0) _emit(_state.copyWith(frameRate: fps));
      case EnginePosition(:final position):
        if (_accepting) _timingMoved(position);
        if (_accepting && _state.onDemand) {
          if (position > Duration.zero && _waitingForSegmentedVod) _finiteVodStarted = true;
          _emit(_state.copyWith(position: position));
        }
        if (_accepting && !_state.onDemand) _rewindPosition = position;
        if (_accepting && !_disposed && !_livePositionChanges.isClosed) {
          _livePositionChanges.add(position);
        }
        if (_accepting) {
          _onPosition(position, session);
          if (_buffering) _onBufferingPosition(position, session);
        }
      case EngineDuration(:final duration):
        if (_accepting && _state.onDemand) _emit(_state.copyWith(duration: duration));
      case EngineFrame():
        if (_accepting) _onFrame(session);
      case EngineError(:final error):
        if (_fence.isOpening) {
          // Held until the open settles: a frame or playing state that
          // follows refutes it (3.x's opening diagnostic).
          _openingError = error;
        } else if (_accepting) {
          _handleError(error, session);
        }
    }
  }

  /// Publishes the state the engine's flags imply and arms the matching
  /// watchdog.
  void _settle(int session) {
    if (!_current(session) || !_accepting) return;
    if (!_wantPlaying) {
      if (_state.status != PlaybackStatus.error && _state.status != PlaybackStatus.completed) {
        _emit(_state.copyWith(status: PlaybackStatus.paused, recovery: 0));
      }
      return;
    }
    if (_buffering) {
      _emit(_state.copyWith(status: PlaybackStatus.buffering));
      _armBufferingWatchdog(session);
    } else if (_playing) {
      _onPlaying(true, session);
    } else {
      _armUnexpectedPause(session);
    }
  }

  void _onPlaying(bool playing, int session) {
    if (playing) {
      _timers.cancel(_TimerSlot.pause);
      if (_awaitingMove || _stallNoticed || _offline) {
        // The flag is no proof anything arrived (G02.3): the recovery goes
        // on until the source moves.
        if (_wantPlaying) {
          _emit(_state.copyWith(status: PlaybackStatus.buffering));
          if (_buffering) _armBufferingWatchdog(session);
          _armMoveWatchdog(session);
        }
        return;
      }
      if (_source case LineSource(:final line)) _lines.markSuccess(line);
      _decoders.reset(_decoder);
      if (!_wantPlaying) return;
      if (_buffering) {
        _emit(_state.copyWith(status: PlaybackStatus.buffering));
        _armBufferingWatchdog(session);
        _armMoveWatchdog(session);
      } else {
        _timers.cancel(_TimerSlot.buffering);
        // Playing again ends a recovery (its count runs on, see
        // [_armBudgetReset]).
        _emit(_state.copyWith(status: PlaybackStatus.playing, recovery: 0));
        _armFrameWatchdog(session);
        _armMoveWatchdog(session);
        _armBudgetReset(session);
      }
      return;
    }
    _cancelFrameWatchdog();
    _timers.cancel(_TimerSlot.budget);
    if (!_wantPlaying) {
      // A published failure stays: the engine stopping is no user pause.
      if (_state.status != PlaybackStatus.completed && _state.status != PlaybackStatus.error) {
        _emit(_state.copyWith(status: PlaybackStatus.paused, recovery: 0));
      }
    } else if (_buffering) {
      _armBufferingWatchdog(session);
    } else {
      // A live source the user did not pause: transport state, not intent.
      _armUnexpectedPause(session);
    }
  }

  void _onBuffering(bool buffering, int session) {
    if (buffering) {
      _cancelFrameWatchdog();
      _timers.cancel(_TimerSlot.budget);
      if (_wantPlaying) {
        _emit(_state.copyWith(status: PlaybackStatus.buffering));
        _armBufferingWatchdog(session);
      }
      return;
    }
    _timers.cancel(_TimerSlot.buffering);
    if (_playing) {
      _onPlaying(true, session);
    } else if (_wantPlaying) {
      _armUnexpectedPause(session);
    }
  }

  void _onCompleted(int session) {
    if (_plan?.onDemand ?? false) {
      _wantPlaying = false;
      _cancelWatchdogs();
      _emit(_state.copyWith(status: PlaybackStatus.completed, recovery: 0));
      return;
    }
    if (!_wantPlaying) return;
    _handleError(
      const PlayerException(
        message: 'Live source ended unexpectedly',
        type: PlayerErrorType.source,
        code: 'live_source_completed',
      ),
      session,
    );
  }

  void _onFrame(int session) {
    final now = _lastFrame = clock.now();
    _armFrameWatchdog(session);
    if (!_buffering || !_reconcilable || _state.audioOnly) return;
    final since = _progressFramesAt;
    if (since == null || now.difference(since) > const Duration(seconds: 1)) {
      _progressFramesAt = now;
      _progressFrames = 1;
    } else if (++_progressFrames >= PlaybackSession.bufferingProgressFrames) {
      _reconcile(session);
    }
  }

  // G02.2: a buffering that the engine never ends.

  /// The session shows a buffering the user wants to end and the engine
  /// says it plays.
  bool get _reconcilable =>
      _wantPlaying &&
      _playing &&
      !_offline &&
      (_state.status == PlaybackStatus.buffering || _state.status == PlaybackStatus.opening);

  void _resetProgress() {
    _progressFrom = null;
    _progressAt = null;
    _progressTo = null;
    _progressFrames = 0;
    _progressFramesAt = null;
  }

  /// A position during a buffering: only comparisons, no snapshot, until it
  /// proves progress.
  void _onBufferingPosition(Duration position, int session) {
    final from = _progressFrom;
    if (from == null || position < from) {
      // The first one of this buffering, or a jump back (a seek).
      _progressFrom = position;
      _progressAt = clock.now();
      _progressTo = position;
      return;
    }
    _progressTo = position;
    if (position - from < PlaybackSession.bufferingProgress) return;
    if (!_progressed()) {
      // Further than the clock allows: a seek or a timestamp jump; the
      // next progress counts from here.
      _progressFrom = position;
      _progressAt = clock.now();
      return;
    }
    if (_reconcilable) _reconcile(session);
  }

  /// Whether the position moved on by [PlaybackSession.bufferingProgress] in
  /// this buffering, and no further than the wall clock allows.
  bool _progressed() {
    final from = _progressFrom;
    final to = _progressTo;
    final at = _progressAt;
    if (from == null || to == null || at == null) return false;
    final moved = to - from;
    return moved >= PlaybackSession.bufferingProgress &&
        moved <= clock.now().difference(at) + PlaybackSession.bufferingProgressSlack;
  }

  /// Ends the buffering the engine did not end, the way its own
  /// notification would.
  void _reconcile(int session) {
    _buffering = false;
    _resetProgress();
    _onBuffering(false, session);
  }

  /// A live source's position: moving on is the proof that it plays.
  void _onPosition(Duration position, int session) {
    if (_plan?.onDemand ?? true) return;
    final last = _lastPosition;
    _lastPosition = position;
    if (last == null || position <= last) return;
    _engineMoves = true;
    _lastMove = clock.now();
    _moved = true;
    final waited = _awaitingMove || _stallNoticed || _offline;
    _awaitingMove = false;
    _stallNoticed = false;
    if (_offline) {
      // The stream came back by itself (an HLS demuxer that kept asking).
      _leaveOffline();
      _wantPlaying = true;
    }
    _armMoveWatchdog(session);
    if (waited && _playing && !_buffering) _onPlaying(true, session);
  }

  // Watchdogs.

  /// Repeated buffering notifications keep the first deadline (3.x).
  void _armBufferingWatchdog(int session) {
    if (!_wantPlaying) return;
    _timers.armIfIdle(_TimerSlot.buffering, _startupBudget(timings.bufferingStall), () {
      if (!_current(session) || !_buffering || !_wantPlaying) return;
      if (_accepting && _reconcilable && _progressed()) {
        _reconcile(session);
        return;
      }
      _handleError(
        const PlayerException(
          message: 'Buffering did not end before the deadline',
          type: PlayerErrorType.source,
          code: 'buffering_stall_timeout',
        ),
        session,
      );
    });
  }

  /// An unrequested pause of a live source: ask the engine to play once,
  /// then count it as a failure (3.x's continuity supervisor).
  void _armUnexpectedPause(int session) {
    if (!_wantPlaying) return;
    _timers.armIfIdle(_TimerSlot.pause, timings.unexpectedPauseGrace, () {
      if (!_current(session) || !_wantPlaying || _playing || _buffering) return;
      unawaited(_engine?.play().catchError((Object _) {}));
      _timers.arm(_TimerSlot.pause, timings.unexpectedPauseFailure, () {
        if (!_current(session) || !_wantPlaying || _playing || _buffering) return;
        _handleError(
          const PlayerException(
            message: 'The live source stayed paused',
            type: PlayerErrorType.source,
            code: 'unexpected_pause_timeout',
          ),
          session,
        );
      });
    });
  }

  /// One timer for many frames: it re-arms itself for the time left since
  /// the last frame (3.x allocated nothing per frame either).
  void _armFrameWatchdog(int session) {
    final engine = _engine;
    if (_timers.isActive(_TimerSlot.frame) ||
        engine == null ||
        !engine.reportsFrames ||
        _state.audioOnly ||
        !_wantPlaying ||
        !_presentationVisible) {
      return;
    }
    _lastFrame ??= clock.now();
    void check() {
      if (!_current(session) || !_wantPlaying || _state.audioOnly || _buffering || !_presentationVisible) return;
      final idle = clock.now().difference(_lastFrame ?? clock.now());
      final limit = _startupBudget(timings.frameStall);
      if (idle < limit) {
        _timers.arm(_TimerSlot.frame, limit - idle, check);
        return;
      }
      _handleError(
        const PlayerException(
          message: 'No video frame was presented before the deadline',
          type: PlayerErrorType.source,
          code: 'video_frame_stall_timeout',
        ),
        session,
      );
    }

    _timers.arm(_TimerSlot.frame, _startupBudget(timings.frameStall), check);
  }

  /// G02.3: a live source that moved, or a recovery's source that has to,
  /// is judged by its position: the engine's flags neither postpone nor end
  /// the wait (one timer, re-armed for the time left, like the frame
  /// watchdog). Standing still for [SessionTimings.stallNotice] after
  /// moving shows the recovery's attempt; for [SessionTimings.bufferingStall]
  /// it is a failure.
  void _armMoveWatchdog(int session) {
    if (_timers.isActive(_TimerSlot.move) || !_wantPlaying || _offline || (_plan?.onDemand ?? true)) return;
    if (!_moved && !_awaitingMove) return;
    _lastMove ??= clock.now();
    Duration next(Duration still) {
      final notice = _moved && !_stallNoticed && !_state.recovering && still < timings.stallNotice;
      return (notice ? timings.stallNotice : timings.bufferingStall) - still;
    }

    void check() {
      if (!_current(session) || !_wantPlaying || _offline) return;
      final still = clock.now().difference(_lastMove ?? clock.now());
      if (still >= timings.bufferingStall) {
        _handleError(
          const PlayerException(
            message: 'The live source did not move before the deadline',
            type: PlayerErrorType.source,
            code: _playbackStallCode,
          ),
          session,
        );
        return;
      }
      if (_moved && !_stallNoticed && !_state.recovering && still >= timings.stallNotice) _noticeStall();
      _timers.arm(_TimerSlot.move, next(still), check);
    }

    _timers.arm(_TimerSlot.move, next(clock.now().difference(_lastMove!)), check);
  }

  /// The source stands still: the first attempt of the recovery shows now
  /// (subsequent recovery does not count it again).
  void _noticeStall() {
    _stallNoticed = true;
    _recoveries++;
    _recoveryCause = _playbackStallCode;
    _cancelFrameWatchdog();
    _timers.cancel(_TimerSlot.budget);
    _emit(_state.copyWith(status: PlaybackStatus.buffering, recovery: _recoveries, recoveryCause: _recoveryCause));
  }

  void _cancelFrameWatchdog() {
    _timers.cancel(_TimerSlot.frame);
    _lastFrame = null;
  }

  /// Sustained playback restores the refresh, retry and recreation budgets.
  void _armBudgetReset(int session) {
    _timers.arm(_TimerSlot.budget, timings.recoveryBudgetReset, () {
      if (!_current(session) || !_playing || _buffering) return;
      _refreshAttempts = 0;
      _retryRounds = 0;
      _recoveries = 0;
      _engineRecreated = false;
    });
  }

  void _cancelWatchdogs() {
    _timers.cancelWatchdogs();
    _lastFrame = null;
  }
}
