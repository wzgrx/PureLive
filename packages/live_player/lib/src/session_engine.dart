part of 'session.dart';

final class _EngineCreation {
  new(EngineFactory create) : future = Future<PlayerEngine>.sync(create);

  final Future<PlayerEngine> future;
  bool retired = false;
  Future<void>? retirement;
}

final class _StoppingEngine {
  new(this.engine, this.inputRelease, {this.nativeStopStarted = false});

  final PlayerEngine engine;
  final Future<void> inputRelease;
  bool nativeStopStarted;
}

/// Engine lifecycle, source opening, teardown, and idle retirement phase of
/// [PlaybackSession].
extension _SessionEngineLifecycle on PlaybackSession {
  Future<void> _stop({bool forInterruption = false}) async {
    if (_disposed) return;
    if (interruptionHeld && !forInterruption) _interruptionResumeAllowed = false;
    final session = _begin();
    _wantPlaying = false;
    _fence.clear();
    final transport = _swapTransport();
    _source = null;
    _emit(_state.copyWith(status: PlaybackStatus.stopped, clearVideoSize: true, recovery: 0));
    final engine = _engine;
    final closing = Future<void>.sync(transport.close);
    final previous = _stoppingEngine;
    final inputRelease = previous != null && identical(previous.engine, engine)
        ? Future.wait<void>([previous.inputRelease, closing]).then<void>((_) {})
        : closing;
    final stopping = engine == null
        ? null
        : _StoppingEngine(
            engine,
            inputRelease,
            nativeStopStarted: previous != null && identical(previous.engine, engine) && previous.nativeStopStarted,
          );
    if (stopping != null) _stoppingEngine = stopping;
    try {
      // Publish the stopping owner before awaiting input/native cleanup. A new
      // room must not enqueue volume/open behind this engine's unfinished stop.
      await inputRelease.timeout(timings.engineRelease);
      if (!_current(session)) return;
      if (engine != null) {
        stopping!.nativeStopStarted = true;
        await engine.stop().timeout(timings.engineRelease);
      }
      if (!_current(session) || !identical(engine, _engine)) return;
      if (engine != null) {
        _timers.arm(_TimerSlot.idle, timings.idleRelease, () {
          if (_current(session) && _state.status == PlaybackStatus.stopped) unawaited(_releaseEngine());
        });
      }
    } on Object {
      if (identical(engine, _engine) && (_current(session) || (stopping?.nativeStopStarted ?? false))) {
        // A native stop remains unsafe after its caller was superseded too.
        // Input-only cleanup cannot retire a newer open on a healthy engine.
        // Detach synchronously; cleanup remains counted until it really ends.
        unawaited(_releaseEngine(inputRelease: inputRelease));
      }
    } finally {
      if (identical(_stoppingEngine, stopping)) _stoppingEngine = null;
    }
  }

  Future<void> _dispose() async {
    if (_disposed) return;
    _begin();
    _wantPlaying = false;
    _fence.clear();
    final transport = _swapTransport();
    _source = null;
    _emit(_state.copyWith(status: PlaybackStatus.stopped, clearVideoSize: true, recovery: 0));
    _disposed = true;
    unawaited(_transportInputSub?.cancel());
    _transportInputSub = null;
    _timers.close();
    final creating = _engineCreating;
    final creationRelease = creating == null ? null : _retireCreation(creating);
    final stopping = _stoppingEngine;
    final closing = Future.wait<void>([Future<void>.sync(transport.close), if (stopping != null) stopping.inputRelease])
        .then<void>((_) {});
    try {
      await Future.wait<void>([_releaseEngine(inputRelease: closing), ?creationRelease])
          .timeout(timings.engineRelease, onTimeout: () => <void>[]);
    } on Object {
      // A failed retirement remains owned by its tracker.
    }
    await _states.close();
    await _inputChanges.close();
  }

  Future<PlayerEngine> _engineNow() async {
    _timers.cancel(_TimerSlot.idle);
    final stopping = _stoppingEngine;
    if (stopping != null && stopping.nativeStopStarted && identical(stopping.engine, _engine)) {
      // The stop has already claimed this player. Retire it before returning
      // an engine to another room, without waiting for the old native reply.
      unawaited(_releaseEngine(inputRelease: stopping.inputRelease));
    }
    final engine = _engine;
    if (engine != null) return engine;
    if (_retiringEngines.length >= 2) {
      throw const PlayerException(
        message: 'Previous native players have not finished releasing',
        type: PlayerErrorType.initialization,
        code: 'engine_release_pending',
      );
    }
    final creating = _engineCreating ??= _EngineCreation(_createEngine);
    try {
      final created = await creating.future.timeout(
        timings.sourceOpen,
        onTimeout: () {
          unawaited(_retireCreation(creating));
          throw const PlayerException(
            message: 'The native player did not initialize before the deadline',
            type: PlayerErrorType.initialization,
            code: 'engine_create_timeout',
          );
        },
      );
      _checkAlive();
      if (creating.retired) {
        throw const PlayerException(
          message: 'The native player creation was superseded',
          type: PlayerErrorType.initialization,
          code: 'engine_create_timeout',
        );
      }
      if (_engine == null) {
        _engine = created;
        _replaceEvents(created.events);
      }
      return _engine!;
    } on PlayerException {
      rethrow;
    } on Object catch (error, stack) {
      throw PlayerException(
        message: 'Engine creation failed: $error',
        type: PlayerErrorType.initialization,
        error: error,
        stackTrace: stack,
      );
    } finally {
      if (identical(_engineCreating, creating)) _engineCreating = null;
    }
  }

  Future<void> _retireCreation(_EngineCreation creating) {
    if (creating.retirement case final retirement?) return retirement;
    creating.retired = true;
    if (identical(_engineCreating, creating)) _engineCreating = null;
    final releasing = creating.future.then<void>(
      (created) => created.dispose(),
      // A factory owns cleanup of an initialization that throws before it
      // returns a PlayerEngine. There is no returned engine to dispose here.
      onError: (Object _, StackTrace _) {},
    );
    creating.retirement = releasing;
    _trackRetirement(creating, releasing);
    return releasing;
  }

  void _trackRetirement(Object owner, Future<void> releasing) {
    _retiringEngines[owner] = releasing;
    unawaited(
      releasing.then<void>(
        (_) => _retiringEngines.remove(owner),
        onError: (Object _, StackTrace _) {
          // A failed disposal is not proof that native resources were freed.
          // Keep the allocation guard until a release is actually confirmed.
        },
      ),
    );
  }

  Future<void> _releaseEngine({Future<void>? inputRelease}) async {
    final engine = _engine;
    _engine = null;
    _engineMoves = false;
    if (identical(_stoppingEngine?.engine, engine)) _stoppingEngine = null;
    _replaceEvents(null);
    if (engine == null && inputRelease == null) return;
    final releasing = Future.wait<void>([if (engine != null) Future<void>.sync(engine.dispose), ?inputRelease])
        .then<void>((_) {});
    _trackRetirement(engine ?? Object(), releasing);
    try {
      await releasing.timeout(timings.engineRelease, onTimeout: () {});
    } on Object {
      // Failure stays counted without blocking the current session.
    }
  }

  /// Opens [source]; [recovering] keeps the state's [PlaybackState.recovery]
  /// (a recovery step), otherwise it is the user's reopening.
  Future<void> _openSource(PlaybackSource source, int session, {bool recovering = false}) async {
    if (!_current(session) || (recovering && !_wantPlaying)) return;
    final request = _request!;
    final plan = _plan!;
    _cancelWatchdogs();
    _source = source;
    _finiteVodStarted = false;
    if (source case LineSource(:final line)) _lines.select(line);
    final generation = _fence.begin(source.url);
    _rewindPosition = null;
    _errorSignatures.clear();
    _openingError = null;
    _playing = false;
    _buffering = true;
    _resetProgress();
    _lastPosition = null;
    _lastMove = null;
    _moved = false;
    _stallNoticed = false;
    // mpv says it plays as soon as a load starts: a recovery's source has
    // to move before the recovery ends.
    _awaitingMove = recovering && _engineMoves && !plan.onDemand;
    final opened = _state.status == PlaybackStatus.playing || _state.status == PlaybackStatus.buffering;
    _emit(
      _state.copyWith(
        status: opened ? PlaybackStatus.buffering : PlaybackStatus.opening,
        source: source,
        line: switch (source) {
          LineSource(:final line) => line,
          RecipeSource() => null,
        },
        lineIndex: plan.sources.indexOf(source).clamp(0, plan.sources.length),
        lineCount: plan.sources.length,
        decoder: _decoder,
        clearVideoSize: true,
        appliedQualityData: plan.appliedQualityData,
        recovery: recovering ? _recoveries : 0,
        recoveryCause: recovering ? _recoveryCause : null,
      ),
    );
    try {
      final stopping = _stoppingEngine;
      final reused =
          _engine != null && !(stopping != null && stopping.nativeStopStarted && identical(stopping.engine, _engine));
      final engine = await _engineNow();
      if (!_current(session) || _fence.generation != generation || !_wantPlaying) return;
      _timing?.engineReadyAt(reused: reused);
      final refresh = request.refresh;
      final transport = _transport;
      await transport
          .open(
            (cancel) => _opener.open(
              source,
              site: request.site,
              renew: refresh == null ? null : _renewer(session, refresh),
              queryPolicy: plan.queryPolicyFor(source),
              variantSelector: plan.variantSelectorFor(source),
              onRenewed: (line) {
                if (_current(session)) _emit(_state.copyWith(line: line));
              },
              onDemand: plan.onDemand,
              start: plan.start,
              cancel: cancel,
            ),
            (input) async {
              if (!_current(session) || _fence.generation != generation) return;
              _timing?.inputOpened(input.route);
              // Native control commands share the player's queue. Keep this
              // room's volume inside the source deadline too: an immediate
              // A -> broken B -> A switch must not hang before open is timed.
              await engine.setVolume(_state.volume);
              if (!_current(session) || _fence.generation != generation) return;
              if (!_wantPlaying) throw StateError('The pending source was paused before loading');
              // Native players preserve speed across loads. A previous VOD
              // may have been slowed down or accelerated; live inputs always
              // enter at normal speed, inside the same source deadline/fence.
              if (!plan.onDemand && engine is PlaybackRate) {
                await (engine as PlaybackRate).setRate(1);
                if (!_current(session) || _fence.generation != generation) return;
                if (!_wantPlaying) throw StateError('The pending source was paused before loading');
              }
              await engine.open(
                EngineMedia.of(
                  input,
                  decoder: _decoder,
                  audioOnly: _state.audioOnly,
                  audio: request.audio?.call(source),
                  volumeGainDb: _volumeGainDb,
                ),
              );
              if (_current(session) && _fence.generation == generation && !_wantPlaying) await engine.pause();
              if (_current(session)) _timing?.mark(OpenTiming.loaded);
            },
          )
          .timeout(
            _startupBudget(timings.sourceOpen),
            onTimeout: () {
              // A later open may reuse this transport. Only this source
              // transaction's deadline can cancel its pending input.
              if (_fence.generation == generation) unawaited(transport.cancelPending());
              throw const PlayerException(
                message: 'The source did not open before the deadline',
                type: PlayerErrorType.source,
                code: 'source_open_timeout',
              );
            },
          );
      if (!_current(session) || _fence.generation != generation) return;
      _fence.finishOpen(const [], authorizeSuccessfulOpen: true);
      final input = _transport.active;
      if (input?.line case final line?) _emit(_state.copyWith(line: line));
      _schedulePrefetch(session);
      final openingError = _openingError;
      _openingError = null;
      if (openingError != null && !_playing) {
        _handleError(openingError, session);
        return;
      }
      _settle(session);
    } on Object catch (error, stack) {
      if (!_current(session) || _fence.generation != generation) return;
      _fence.finishOpen(const [], authorizeSuccessfulOpen: false);
      final kind = classifySourceFailure(error);
      if (kind == SourceFailureKind.cancelled) return;
      if (kind == SourceFailureKind.terminal) {
        _publishError(error, kind);
        return;
      }
      _handleError(
        error is PlayerException
            ? error
            : PlayerException(
                message: 'Source open failed: $error',
                type: PlayerErrorType.source,
                code: 'source_open',
                error: error,
                stackTrace: stack,
              ),
        session,
        fenced: false,
      );
    }
  }

  /// A renewer for the relays: the refreshed line with the same CDN code,
  /// else the one at the same place, else the first.
  LineRenewer _renewer(int session, PlanRefresher refresh) => (current) async {
    if (!_current(session)) throw StateError('Playback session moved on');
    final lines = (await refresh().timeout(timings.sourceRefresh)).lines;
    if (lines.isEmpty) throw StateError('The refreshed plan has no lines');
    final previous = _plan?.lines ?? const <LivePlayLine>[];
    final index = previous.indexWhere((line) => line.url == current.url);
    return selectRelayRenewal(current, lines, previousIndex: index);
  };

  Future<void> _recreateAfterStall(PlaybackSource source, int session) async {
    await _retireAfterStall(session);
    if (!_current(session)) return;
    await _openSource(source, session, recovering: true);
  }

  Future<void> _retireAfterStall(int session) async {
    _engineRecreated = true;
    final transport = _swapTransport();
    // Detach this exact engine before waiting on old input/native cleanup.
    // A new room may start during either wait and must not adopt this engine
    // or have its replacement disposed by a late continuation.
    await _releaseEngine(inputRelease: transport.close());
  }
}
