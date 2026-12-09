part of 'session.dart';

/// Lease prefetch, failure recovery, retry rounds, and offline probing phase
/// of [PlaybackSession].
extension _SessionRecovery on PlaybackSession {
  // Lease prefetch.

  /// For a lease that does not cut the connection: fetch fresh credentials
  /// at `refreshAt` without touching the healthy transport, for the next
  /// reconnect to use (3.x's credential prefetch). Relayed leases that cut
  /// the connection are renewed by the relay instead.
  void _schedulePrefetch(int session, {DateTime? at}) {
    _timers.cancel(_TimerSlot.prefetch);
    final input = _transport.active;
    final lease = input?.line?.lease;
    if (_request?.refresh == null || input == null || lease == null) return;
    final relayRenews = switch (input.route) {
      MediaRoute.flvSplice => true,
      MediaRoute.hlsRelay => lease.cutsConnection,
      _ => false,
    };
    if (relayRenews) return;
    final remaining = (at ?? lease.refreshAt).difference(clock.now());
    final delay = remaining > const Duration(seconds: 1) ? remaining : const Duration(seconds: 1);
    _timers.arm(_TimerSlot.prefetch, delay, () => unawaited(_prefetch(session)));
  }

  Future<void> _prefetch(int session) async {
    final refresh = _request?.refresh;
    if (!_current(session) || !_wantPlaying || refresh == null) return;
    try {
      final plan = await refresh().timeout(timings.sourceRefresh);
      if (!_current(session)) return;
      _prefetched = plan;
      final next = _matching(plan, _source)?.line.lease?.refreshAt;
      final now = clock.now();
      _schedulePrefetch(session, at: next != null && next.isAfter(now) ? next : now.add(timings.refreshRetry));
    } on Object {
      if (!_current(session)) return;
      _schedulePrefetch(session, at: clock.now().add(timings.refreshRetry));
    }
  }

  /// The prefetched plan while its matching line has not expired.
  PlaybackPlan? _takePrefetched() {
    final plan = _prefetched;
    _prefetched = null;
    if (plan == null || plan.isEmpty) return null;
    final expiresAt = _matching(plan, _source)?.line.lease?.expiresAt;
    if (expiresAt != null && !expiresAt.isAfter(clock.now())) return null;
    return plan;
  }

  /// The line of [plan] that continues [source]: same CDN code, else same
  /// URL.
  LineSource? _matching(PlaybackPlan plan, PlaybackSource? source) {
    if (source is! LineSource) return null;
    final key = lineKey(source.line);
    for (final candidate in plan.sources) {
      if (candidate is LineSource && (lineKey(candidate.line) == key || candidate.url == source.url)) return candidate;
    }
    return null;
  }

  // Recovery.

  void _handleError(PlayerException error, int session, {bool fenced = true}) {
    // While the network is gone, the dead source's failures say nothing new.
    if (!_current(session) || _offline) return;
    // The engine may repeat a failure after its recovery was queued.
    if (fenced && !_errorSignatures.add('${error.type.name}:${error.code ?? '-'}:${error.message}')) return;
    _cancelWatchdogs();
    if (_recoveringSession == session) {
      // A replacement can fail while the previous step is on the stack:
      // keep the newest failure and drain it when that step returns.
      _pendingError = error;
      return;
    }
    unawaited(_drain(error, session));
  }

  Future<void> _drain(PlayerException error, int session) async {
    _recoveringSession = session;
    try {
      PlayerException? current = error;
      while (current != null && _current(session)) {
        _pendingError = null;
        await _recover(current, session);
        current = _pendingError;
      }
    } finally {
      if (_recoveringSession == session) {
        _recoveringSession = null;
        _pendingError = null;
      }
    }
  }

  Future<void> _recover(PlayerException error, int session) async {
    if (!_current(session) || !_wantPlaying || _offline) return;
    if (error.code == 'engine_create_timeout' || error.code == 'engine_release_pending') {
      // A decoder preference cannot repair an unfinished allocation/teardown.
      // Keep the operation owned and let an explicit later retry observe its
      // eventual completion, instead of spending the CDN/decoder budgets.
      _publishError(error, SourceFailureKind.transient);
      return;
    }
    final plan = _plan!;
    final source = _source;
    // The stream failed on its own: say so, with the attempt (the "正在重连
    // （第 N 次）" of the room; a plain buffering is no recovery). A stall
    // already showed this attempt.
    if (_stallNoticed) {
      _stallNoticed = false;
    } else {
      _recoveries++;
    }
    _recoveryCause = error.code ?? error.type.name;
    _emit(_state.copyWith(status: PlaybackStatus.buffering, recovery: _recoveries, recoveryCause: _recoveryCause));
    final transport = error.type == PlayerErrorType.network || error.type == PlayerErrorType.source;

    final unfinishedOpen = error.code == 'source_open_timeout' && !_engineRecreated && source != null;
    if (unfinishedOpen) {
      // Unlike a failed URL, this native open has not returned. Reusing the
      // same engine can queue every later room behind that unfinished call.
      await _retireAfterStall(session);
      if (!_current(session)) return;
    }

    if (transport && await _tryRefresh(session)) return;
    if (!_current(session)) return;

    if (transport && source is LineSource && plan.sources.length > 1) {
      _lines.markFailed(source.line);
      final next = _lines.next(plan.lines);
      if (next != null && next.url != source.url) {
        await _openSource(LineSource(next), session, recovering: true);
        return;
      }
    }

    if (unfinishedOpen) {
      await _openSource(source, session, recovering: true);
      return;
    }

    if (!_engineRecreated &&
        source != null &&
        const {
          'video_frame_stall_timeout',
          'buffering_stall_timeout',
          'playback_stall_timeout',
          'unexpected_pause_timeout',
        }.contains(error.code)) {
      // Refresh and alternate lines did not recover progress. Try one fresh
      // native player; repeated opens on a damaged decoder/output are not a
      // recovery. Ordinary HTTP errors still take the existing line path.
      await _recreateAfterStall(source, session);
      return;
    }

    if (source != null &&
        !_state.audioOnly &&
        _decoders.shouldFallback(error) &&
        !(error.code?.startsWith('audio_') ?? false)) {
      try {
        final mode = _decoders.fallback(_decoder, error);
        if (mode != _decoder) {
          _decoder = mode;
          await _openSource(source, session, recovering: true);
          return;
        }
      } on PlayerException {
        // Every decoder failed; fall through.
      }
    }
    if (!_current(session)) return;

    if (transport && !plan.onDemand && _scheduleRetryRound(session)) return;
    _publishError(error, SourceFailureKind.transient);
  }

  /// Refreshes the plan and reopens: the same line first, the next one on
  /// the second attempt. Returns whether it handled the failure.
  Future<bool> _tryRefresh(int session) async {
    final refresh = _request?.refresh;
    if (refresh == null || _refreshAttempts >= 2) return false;
    final attempt = _refreshAttempts++;
    final PlaybackPlan plan;
    try {
      plan = (attempt == 0 ? _takePrefetched() : null) ?? await refresh().timeout(timings.sourceRefresh);
    } on Object catch (error) {
      if (!_current(session)) return true;
      if (classifySourceFailure(error) == SourceFailureKind.terminal) {
        _publishError(error, SourceFailureKind.terminal);
        return true;
      }
      if (isNetworkFailure(error) && !(_plan?.onDemand ?? false)) {
        // Neither the stream nor the platform answers: the network is gone.
        // Other lines and decoders go through the same network.
        _enterOffline(error, session);
        return true;
      }
      return false;
    }
    if (!_current(session) || !_wantPlaying) return true;
    if (plan.isEmpty) return false;
    final previous = _source;
    _plan = plan;
    PlaybackSource next;
    if (attempt == 0) {
      next = _matching(plan, previous) ?? plan.sources.first;
    } else {
      if (previous is LineSource) _lines.markFailed(previous.line);
      final line = _lines.next(plan.lines);
      next = line != null ? LineSource(line) : plan.sources.first;
    }
    await _openSource(next, session, recovering: true);
    return true;
  }

  bool _scheduleRetryRound(int session) {
    if (_retryRounds >= timings.liveRetryDelays.length) return false;
    final delay = timings.liveRetryDelays[_retryRounds++];
    _timers.arm(_TimerSlot.retry, delay, () {
      if (!_current(session) || !_wantPlaying) return;
      // A new round gets fresh line, decoder and refresh budgets; the round
      // count itself only resets after sustained playback.
      _refreshAttempts = 0;
      _prefetched = null;
      _lines.reset();
      _decoders.resetAll();
      _decoder = _decoders.preferred;
      unawaited(_retryRound(session));
    });
    return true;
  }

  Future<void> _retryRound(int session) async {
    _recoveringSession = session;
    // Each round is another attempt.
    _recoveries++;
    _emit(_state.copyWith(status: PlaybackStatus.buffering, recovery: _recoveries, recoveryCause: _recoveryCause));
    try {
      if (!await _tryRefresh(session)) {
        final source = _source;
        if (source != null && _current(session)) await _openSource(source, session, recovering: true);
      }
    } finally {
      if (_recoveringSession == session) _recoveringSession = null;
    }
    if (!_current(session)) return;
    final pending = _pendingError;
    _pendingError = null;
    if (pending != null) _handleError(pending, session, fenced: false);
  }

  void _publishError(Object error, SourceFailureKind kind) {
    _cancelWatchdogs();
    _timers
      ..cancel(_TimerSlot.retry)
      ..cancel(_TimerSlot.prefetch);
    _wantPlaying = false;
    _emit(_state.copyWith(status: PlaybackStatus.error, error: error, failure: kind, recovery: 0));
  }

  // The network is gone (G02.3).

  /// [error] said nothing answers: keep the attempt on screen and look at
  /// the network until it answers.
  void _enterOffline(Object error, int session) {
    _offline = true;
    _recoveryCause = networkLostCode;
    _offlineSince = clock.now();
    _offlineError = error;
    _cancelWatchdogs();
    _timers.cancel(_TimerSlot.retry);
    _scheduleProbe(session);
  }

  void _leaveOffline() {
    _offline = false;
    _offlineSince = null;
    _offlineError = null;
    _timers.cancel(_TimerSlot.probe);
  }

  void _scheduleProbe(int session) {
    _timers.arm(_TimerSlot.probe, timings.networkProbe, () => unawaited(_probe(session)));
  }

  /// One look at the network: the plan refresh, which asks the platform.
  /// Nothing answering again is another attempt (after
  /// [SessionTimings.offlineGrace], the published [networkLostCode]); an
  /// answer reopens the stream as the next attempt.
  Future<void> _probe(int session) async {
    final refresh = _request?.refresh;
    if (!_current(session) || !_offline || refresh == null) return;
    final published = _state.status == PlaybackStatus.error;
    if (!published) {
      _recoveries++;
      _emit(_state.copyWith(status: PlaybackStatus.buffering, recovery: _recoveries, recoveryCause: _recoveryCause));
    }
    PlaybackPlan? plan;
    try {
      plan = await refresh().timeout(timings.networkProbeTimeout);
    } on Object catch (error) {
      if (!_current(session) || !_offline) return;
      if (classifySourceFailure(error) == SourceFailureKind.terminal) {
        _leaveOffline();
        _publishError(error, SourceFailureKind.terminal);
        return;
      }
      if (isNetworkFailure(error)) {
        _offlineError = error;
        final since = _offlineSince ?? clock.now();
        if (!published && clock.now().difference(since) >= timings.offlineGrace) _publishOffline();
        _scheduleProbe(session);
        return;
      }
      // Something answered (a refusal for now): the network is back, the
      // plan at hand is played.
    }
    if (!_current(session) || !_offline) return;
    _leaveOffline();
    if (plan != null && !plan.isEmpty) _plan = plan;
    final current = _plan!;
    // Back online: the next attempt, with fresh budgets.
    _refreshAttempts = 0;
    _retryRounds = 0;
    _prefetched = null;
    _lines.reset();
    _decoders.resetAll();
    _decoder = _decoders.preferred;
    _engineRecreated = false;
    _wantPlaying = true;
    if (published) _recoveries++;
    final previous = _source;
    final next =
        _matching(current, previous) ??
        (previous != null && current.sources.contains(previous) ? previous : current.sources.first);
    await _openSource(next, session, recovering: true);
  }

  /// Publishes that the network is gone; [_probe] keeps looking and plays
  /// again once it answers.
  void _publishOffline() {
    _cancelWatchdogs();
    _timers
      ..cancel(_TimerSlot.retry)
      ..cancel(_TimerSlot.prefetch);
    _wantPlaying = false;
    _emit(
      _state.copyWith(
        status: PlaybackStatus.error,
        error: PlayerException(
          message: 'The network is gone',
          type: PlayerErrorType.network,
          code: networkLostCode,
          error: _offlineError,
        ),
        failure: SourceFailureKind.transient,
        recovery: 0,
      ),
    );
  }
}
