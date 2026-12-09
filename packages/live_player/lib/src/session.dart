import 'dart:async';

import 'package:clock/clock.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/src/engine.dart';
import 'package:live_player/src/state.dart';
import 'package:live_player/src/timing.dart';
import 'package:meta/meta.dart';

const _playbackStallCode = 'playback_stall_timeout';

/// Resolves the playing quality again (3.x's `PlaybackSourceResolver`): a
/// fresh plan with renewed signatures. The room page builds it from the
/// platform's `resolvePlayUrlsForRecovery`.
typedef PlanRefresher = Future<PlaybackPlan> Function();

/// What to play (3.x's `playSource` arguments).
@immutable
final class PlaybackRequest {
  /// Creates a request.
  const new({
    required this.site,
    required this.plan,
    this.refresh,
    this.audioOnly = false,
    this.volume = 1,
    this.volumeGainDb,
    this.startup,
    this.onTiming,
    this.audio,
  });

  /// The platform id: the proxy route key and the relay's site.
  final String site;

  /// The sources of the chosen quality.
  final PlaybackPlan plan;

  /// Renews signed lines: relays splice renewals in, leases that do not cut
  /// the connection are prefetched at `refreshAt`, and a transport failure
  /// refreshes before walking the lines. Without it the plan is played as is.
  final PlanRefresher? refresh;

  /// Start without video output.
  final bool audioOnly;

  /// Volume, 0 to 1 (3.x restored the room's saved volume on desktop).
  final double volume;

  /// Optional room gain in dB; null uses the engine's global default.
  final int? volumeGainDb;

  /// G03.1: the room's marks before this open (T0 to T3), for [onTiming].
  final StartupMarks? startup;

  /// G03.1: receives this open's timing once it plays for the first time or
  /// fails; an open replaced before that (a new open, another line, a stop)
  /// reports nothing. Without it the open is not timed.
  final PlaybackTimingSink? onTiming;

  /// The external audio of each source of a split stream (DASH video on
  /// demand, A17.6): asked on every open, so a refreshed plan or another
  /// line gets its own audio. Null for sources that carry their sound.
  final ExternalAudioFor? audio;
}

/// Selects a fresh URL for an existing relay without changing its bitstream
/// codec. Failure lets the owning session recover by opening a new input.
@visibleForTesting
LivePlayLine selectRelayRenewal(LivePlayLine current, List<LivePlayLine> lines, {required int previousIndex}) {
  bool compatible(LivePlayLine line) => current.codec == null || current.codec == line.codec;
  final exact = lines.where((line) => current.lineId != null && line.lineId == current.lineId && compatible(line));
  if (exact.isNotEmpty) return exact.first;
  if (previousIndex >= 0 && previousIndex < lines.length && compatible(lines[previousIndex])) {
    return lines[previousIndex];
  }
  final sameCodec = lines.where(compatible).firstOrNull;
  if (sameCodec == null) throw StateError('No compatible codec for the current relay');
  return sameCodec;
}

/// The session's deadlines, 3.x's PlayerManager defaults.
@immutable
final class SessionTimings {
  /// Creates the timings.
  const new({
    this.sourceOpen = const Duration(seconds: 18),
    this.sourceRefresh = const Duration(seconds: 12),
    this.unexpectedPauseGrace = const Duration(milliseconds: 350),
    this.unexpectedPauseFailure = const Duration(seconds: 5),
    this.bufferingStall = const Duration(seconds: 12),
    this.stallNotice = const Duration(seconds: 4),
    this.frameStall = const Duration(seconds: 10),
    this.recoveryBudgetReset = const Duration(seconds: 30),
    this.liveRetryDelays = const [Duration(milliseconds: 750), Duration(seconds: 2)],
    this.idleRelease = const Duration(seconds: 45),
    this.engineRelease = const Duration(seconds: 5),
    this.refreshRetry = const Duration(seconds: 10),
    this.offlineGrace = const Duration(seconds: 20),
    this.networkProbe = const Duration(seconds: 2),
    this.networkProbeTimeout = const Duration(seconds: 5),
  });

  /// Longest wait for an input plus the engine's open.
  final Duration sourceOpen;

  /// Longest wait for a refreshed plan.
  final Duration sourceRefresh;

  /// How long an unrequested pause of a live source may last before the
  /// session asks the engine to play again.
  final Duration unexpectedPauseGrace;

  /// How long after that the pause counts as a failure.
  final Duration unexpectedPauseFailure;

  /// How long buffering may last before it counts as a failure; for a live
  /// source whose position moves (mpv's `time-pos`), also how long it may
  /// go without moving, whatever the engine's flags say (G02.3).
  final Duration bufferingStall;

  /// How long a live source that was moving may stand still before the
  /// session says it reconnects ([PlaybackState.recovery]), ahead of
  /// [bufferingStall] (G02.3: "正在重连" within ten seconds of a cut; a
  /// shorter stall is a buffering, B02).
  final Duration stallNotice;

  /// How long without a presented frame counts as a failure (engines that
  /// report frames, video shown).
  final Duration frameStall;

  /// Sustained playback that restores the refresh and retry budgets.
  final Duration recoveryBudgetReset;

  /// Delays of the bounded retry rounds after immediate recovery is
  /// exhausted on a live source.
  final List<Duration> liveRetryDelays;

  /// How long a stopped session keeps its engine for the next room.
  final Duration idleRelease;

  /// Grace for a retired engine to release. A stuck native operation must
  /// not prevent a replacement from starting; outstanding retirements remain
  /// tracked and cap allocation instead of leaking an unbounded set of players.
  final Duration engineRelease;

  /// Delay before trying a failed lease prefetch again.
  final Duration refreshRetry;

  /// How long the session keeps saying it reconnects after it found the
  /// network gone, before it publishes [networkLostCode] (and keeps
  /// looking).
  final Duration offlineGrace;

  /// The pause between two looks at the network while it is gone.
  final Duration networkProbe;

  /// Longest wait for one look at the network.
  final Duration networkProbeTimeout;
}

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

/// The playback session of one player (the session and recovery half of
/// 3.x's `PlayerManager`): open a plan, follow the engine, recover, stop.
///
/// Recovery after a failure of the current source, in 3.x's order:
/// 1. network or source failure with a refresher: refresh the plan (a
///    prefetched one first) and reopen the same line, the next one on the
///    second try (at most two refreshes per budget);
/// 2. network or source failure: the next line that has not failed
///    ([LineFallback], keyed by CDN code);
/// 3. a presented-frame stall: recreate the engine once;
/// 4. a decoder-class failure that is not about audio: software decoding
///    ([DecoderFallback]);
/// 5. a live source: bounded retry rounds after [SessionTimings.liveRetryDelays]
///    with fresh budgets;
/// 6. otherwise the error is published and playback stops.
///
/// The platform saying the stream cannot be played (offline, login, region)
/// is published at once without walking the lines. An on-demand source
/// (replay) ends as [PlaybackStatus.completed] and seeks.
///
/// G02.3, a live source and the network:
/// - a source is judged by its position moving, where the engine reports
///   one, not by the engine's flags (mpv's `playing` only means "not
///   paused", and its buffering flag flips while nothing arrives): standing
///   still for [SessionTimings.stallNotice] after it moved is the first
///   attempt of a recovery, for [SessionTimings.bufferingStall] a failure;
///   a reopened source ends its recovery once it moves;
/// - a refresh that fails because nothing answered means the network is
///   gone: no line or decoder is tried; the session looks at the network
///   every [SessionTimings.networkProbe] (each look another attempt), after
///   [SessionTimings.offlineGrace] publishes [networkLostCode] and keeps
///   looking, and reopens the stream once the platform answers.
///
/// G02.2, a buffering flag that never clears: while the user wants playback,
/// the engine says it plays and the session shows buffering, media moving
/// ends the buffering as if the engine had said so: the position (live or
/// on demand) at least [bufferingProgress] past the first one seen in this
/// buffering, by no more than the wall clock plus [bufferingProgressSlack]
/// (a seek or a timestamp jump is no progress), or
/// [bufferingProgressFrames] presented frames within a second (engines that
/// report frames, video shown). It only ends a buffering, never starts one
/// or a pause; the buffering deadline checks the same before it fails.
final class PlaybackSession {
  /// Creates a session. The opener is the caller's (it may share a relay
  /// with other players); [engine] creates the engine on first open.
  new({
    required EngineFactory engine,
    required this._opener,
    DecoderFallback? decoders,
    this.timings = const SessionTimings(),
  }) : _createEngine = engine,
       _decoders = decoders ?? DecoderFallback();

  /// Deadlines.
  final SessionTimings timings;

  /// How far the position has to move to end a buffering (G02.2).
  static const bufferingProgress = Duration(seconds: 1);

  /// How much further than the wall clock the position may move and still
  /// count as progress (G02.2).
  static const bufferingProgressSlack = Duration(seconds: 2);

  /// Presented frames within a second that end a buffering (G02.2).
  static const bufferingProgressFrames = 10;

  final EngineFactory _createEngine;
  final MediaOpener _opener;
  final DecoderFallback _decoders;
  final LineFallback _lines = LineFallback();
  final SourceEventFence _fence = SourceEventFence();
  final StreamController<PlaybackState> _states = StreamController.broadcast(sync: true);

  PlaybackTransport _transport = PlaybackTransport();
  PlayerEngine? _engine;
  Duration? _rewindPosition;
  _EngineCreation? _engineCreating;
  _StoppingEngine? _stoppingEngine;
  Future<void>? _disposing;
  final Map<Object, Future<void>> _retiringEngines = {};
  StreamSubscription<EngineEvent>? _events;

  PlaybackState _state = const PlaybackState();
  PlaybackRequest? _request;
  PlaybackPlan? _plan;
  PlaybackSource? _source;
  DecoderMode _decoder = DecoderMode.hardware;
  PlaybackPlan? _prefetched;

  int _session = 0;
  bool _disposed = false;
  Object? _frameCapture;
  Object? _interruptionToken;
  bool _interruptionResumeAllowed = true;
  bool _wantPlaying = false;
  int _playIntentRevision = 0;

  /// Explicit playback intent, independent from native buffering or pause events.
  bool get wantsPlayback => _wantPlaying;

  /// Synchronous user/control intent stamp. Presentation owners use it to avoid
  /// resuming after a later manual pause, stop, seek or source replacement.
  int get playIntentRevision => _playIntentRevision;

  /// Identity of the current input generation. A delayed presentation command
  /// may quiesce its own input, never a newer load on the same session object.
  ({int session, int source}) get inputGeneration => (session: _session, source: _fence.generation);

  bool _playing = false;
  int? _volumeGainDb;
  bool _buffering = false;
  PlayerException? _openingError;

  /// G03.1: the timing of the open in progress (null when not timed or
  /// already reported); a new generation ([_begin]) drops it.
  OpenTiming? _timing;
  bool _timingPlaying = false;
  Duration? _timingFirstPosition;

  final Set<String> _errorSignatures = {};
  int? _recoveringSession;
  PlayerException? _pendingError;
  int _refreshAttempts = 0;
  int _retryRounds = 0;
  bool _engineRecreated = false;
  bool _presentationVisible = true;

  /// Recovery attempts in a row ([PlaybackState.recovery]): counted by
  /// [_recover] and every retry round, reset by the user's reopenings and
  /// by sustained playback ([_armBudgetReset]).
  int _recoveries = 0;

  /// The engine's positions moved on a live source at least once: from
  /// then on a source is judged by moving, not by the engine's flags.
  bool _engineMoves = false;

  /// The last position of the current source (null: none since it opened).
  Duration? _lastPosition;

  /// When the current source last moved, or started waiting to.
  DateTime? _lastMove;

  /// The current source moved since it opened or resumed.
  bool _moved = false;
  bool _finiteVodStarted = false;

  /// A finite TS playlist can need multiple origin requests before its
  /// first position. Subsequent stalls use the ordinary session limits.
  static const Duration segmentedStartupAllowance = Duration(seconds: 30);

  bool get _waitingForSegmentedVod =>
      !_finiteVodStarted &&
      (_plan?.onDemand ?? false) &&
      _source is LineSource &&
      (_source! as LineSource).vodPlaylist != null;

  Duration _startupBudget(Duration normal) =>
      _waitingForSegmentedVod && normal < segmentedStartupAllowance ? segmentedStartupAllowance : normal;

  /// A reopened source of a recovery: the engine's flags do not end the
  /// recovery, moving does.
  bool _awaitingMove = false;

  /// The source stood still for [SessionTimings.stallNotice]: the
  /// recovery's attempt is shown before the recovery acts.
  bool _stallNoticed = false;

  /// The code of the failure the current recovery is about
  /// ([PlaybackState.recoveryCause]).
  String? _recoveryCause;

  /// G02.2: the first position seen in the current buffering, when it was
  /// seen, and the latest one.
  Duration? _progressFrom;
  DateTime? _progressAt;
  Duration? _progressTo;

  /// G02.2: frames presented in the current buffering since
  /// [_progressFramesAt].
  int _progressFrames = 0;
  DateTime? _progressFramesAt;

  /// The network is gone: [_probe] owns the recovery.
  bool _offline = false;
  DateTime? _offlineSince;
  Object? _offlineError;

  Timer? _bufferingTimer;
  Timer? _moveTimer;
  Timer? _probeTimer;
  Timer? _pauseTimer;
  Timer? _frameTimer;
  DateTime? _lastFrame;
  Timer? _budgetTimer;
  Timer? _retryTimer;
  Timer? _prefetchTimer;
  Timer? _idleTimer;

  /// The current snapshot.
  PlaybackState get state => _state;

  /// Every new snapshot, synchronously.
  Stream<PlaybackState> get states => _states.stream;

  /// The engine, once created; the video view renders it.
  PlayerEngine? get engine => _engine;

  /// Current native source can supply a video frame without reopening playback.
  bool get canCaptureVideoFrame =>
      !_disposed &&
      _interruptionToken == null &&
      _frameCapture == null &&
      _engine is VideoFrameCapture &&
      _source != null &&
      !_state.audioOnly &&
      const {PlaybackStatus.playing, PlaybackStatus.paused, PlaybackStatus.buffering}.contains(_state.status);

  /// Captures once from this exact session/engine/source generation. Late frames
  /// from a room, line, decoder or ownership replacement cannot be exported.
  Future<VideoFrame?> captureVideoFrame({Duration timeout = const Duration(seconds: 5)}) async {
    if (!canCaptureVideoFrame) return null;
    final engine = _engine;
    final capture = switch (engine) {
      final VideoFrameCapture value => value,
      _ => null,
    };
    if (capture == null) return null;
    final generation = _session;
    final source = _source;
    final token = Object();
    _frameCapture = token;
    final pending = Future.sync(capture.captureVideoFrame);
    void completed() {
      if (!identical(_frameCapture, token)) return;
      _frameCapture = null;
      // A timed-out UI waiter has already rebuilt while this native slot was
      // busy. Notify its newly available capability, never a terminal replay.
      if (canCaptureVideoFrame) _emit(_state);
    }

    // UI waiting is bounded, but a timeout cannot authorize another native
    // command while the original capture/encoding Future still owns its slot.
    unawaited(pending.then<void>((_) => completed(), onError: (Object _, StackTrace _) => completed()));
    final bytes = await pending.timeout(timeout);
    if (!_current(generation) ||
        !identical(_engine, engine) ||
        !identical(_source, source) ||
        _interruptionToken != null ||
        _state.audioOnly ||
        bytes == null) {
      return null;
    }
    return VideoFrame.fromPng(bytes);
  }

  /// The input the engine plays.
  MediaInput? get input => _transport.active;

  /// Conservative external-handoff gate: a configured audio callback may attach
  /// a separate track. This getter never invokes it or exposes the request.
  bool get hasExternalAudioConfiguration => _request?.audio != null;

  /// The plan being played (after refreshes, the refreshed one).
  PlaybackPlan? get plan => _plan;

  bool _current(int session) => !_disposed && session == _session;

  void _emit(PlaybackState next) {
    if (_disposed) return;
    _state = next;
    if (_timing != null) _reportTiming(next);
    _states.add(next);
  }

  /// G03.1: the open being timed ends with its failure, or once it plays
  /// and shows a picture (T8 after T7). mpv says "playing" as soon as it
  /// loads (`MpvEngine.open`), before any frame: the K90's first lines read
  /// `firstFrame=- playing=0`. A source without a picture (audio only) ends
  /// at its first move instead ([_timingMoved]).
  void _reportTiming(PlaybackState state) {
    final timing = _timing!;
    final String? error;
    switch (state.status) {
      case PlaybackStatus.playing:
        _timingPlaying = true;
        if (!timing.has(OpenTiming.firstFrame)) return;
        timing.mark(OpenTiming.playing);
        error = null;
      case PlaybackStatus.error:
        error = switch (state.error) {
          PlayerException(:final code?) => code,
          PlayerException(:final type) => type.name,
          null => 'unknown',
          final Object other => other.runtimeType.toString(),
        };
      case PlaybackStatus.idle ||
          PlaybackStatus.opening ||
          PlaybackStatus.buffering ||
          PlaybackStatus.paused ||
          PlaybackStatus.completed ||
          PlaybackStatus.stopped:
        return;
    }
    _finishTiming(timing, error);
  }

  void _finishTiming(OpenTiming timing, String? error) {
    _timing = null;
    _timingPlaying = false;
    _timingFirstPosition = null;
    try {
      timing.sink(timing.finish(error: error));
    } on Object {
      // Timing never changes playback.
    }
  }

  /// G03.1: a source playing without a picture ends its timing when its
  /// position first moves.
  void _timingMoved(Duration position) {
    final timing = _timing;
    if (timing == null || !_timingPlaying) return;
    final first = _timingFirstPosition ??= position;
    if (position <= first) return;
    timing.mark(OpenTiming.playing);
    _finishTiming(timing, null);
  }

  /// Plays [request] (3.x's `playSource`), replacing whatever plays.
  Future<void> open(PlaybackRequest request) async {
    _checkAlive();
    if (interruptionHeld) return;
    _playIntentRevision++;
    final session = _begin();
    if (request.onTiming case final sink?) {
      _timing = OpenTiming(site: request.site, startup: request.startup, sink: sink);
    }
    _request = request;
    _volumeGainDb = request.volumeGainDb;
    _plan = request.plan;
    _prefetched = null;
    _lines.reset();
    _decoders.resetAll();
    _decoder = _decoders.preferred;
    _refreshAttempts = 0;
    _retryRounds = 0;
    _recoveries = 0;
    _engineRecreated = false;
    _wantPlaying = true;
    _emit(
      PlaybackState(
        status: PlaybackStatus.opening,
        lineCount: request.plan.sources.length,
        decoder: _decoder,
        audioOnly: request.audioOnly,
        volume: request.volume.clamp(0, 1).toDouble(),
        onDemand: request.plan.onDemand,
        appliedQualityData: request.plan.appliedQualityData,
      ),
    );
    if (request.plan.isEmpty) {
      _publishError(
        const PlayerException(message: 'The plan has no source', type: PlayerErrorType.source, code: 'no_source'),
        SourceFailureKind.terminal,
      );
      return;
    }
    await _openSource(request.plan.sources.first, session);
  }

  /// Opens the source at [index] of the plan (a manual line switch).
  Future<void> selectLine(int index) async {
    _checkAlive();
    if (interruptionHeld) return;
    final plan = _plan;
    if (plan == null || index < 0 || index >= plan.sources.length) return;
    _playIntentRevision++;
    final session = _begin();
    _refreshAttempts = 0;
    _retryRounds = 0;
    _recoveries = 0;
    _wantPlaying = true;
    await _openSource(plan.sources[index], session);
  }

  /// Opens the current source again with fresh budgets (the retry button
  /// after an error).
  Future<void> retry() async {
    _checkAlive();
    if (interruptionHeld) return;
    final plan = _plan;
    if (plan == null || plan.isEmpty) return;
    _playIntentRevision++;
    final session = _begin();
    _lines.reset();
    _decoders.resetAll();
    _decoder = _decoders.preferred;
    _refreshAttempts = 0;
    _retryRounds = 0;
    _recoveries = 0;
    _engineRecreated = false;
    _wantPlaying = true;
    final source = _source;
    await _openSource(source != null && plan.sources.contains(source) ? source : plan.sources.first, session);
  }

  /// Pauses (a user pause: no watchdog reverses it).
  Future<void> pause() async {
    if (_disposed) return;
    final intent = ++_playIntentRevision;
    final input = inputGeneration;
    if (interruptionHeld) _interruptionResumeAllowed = false;
    _wantPlaying = false;
    _cancelWatchdogs();
    _retryTimer?.cancel();
    // A pause while the network is gone stops looking for it; resume
    // reopens a failed stream.
    _leaveOffline();
    _stallNoticed = false;
    _awaitingMove = false;
    final engine = _engine;
    if (engine != null && _transport.active != null) await engine.pause();
    if (_disposed || inputGeneration != input || !identical(engine, _engine) || _playIntentRevision != intent) return;
    if (_state.status != PlaybackStatus.error && _state.status != PlaybackStatus.stopped) {
      _emit(_state.copyWith(status: PlaybackStatus.paused, recovery: 0));
    }
  }

  /// Resumes after [pause]; reopens when the input is gone (a closed grant,
  /// an error) or an on-demand source ended.
  Future<void> resume() async {
    if (_disposed || interruptionHeld || _plan == null) return;
    _playIntentRevision++;
    final engine = _engine;
    if (engine == null || !_transport.activeInputIsUsable || _state.status == PlaybackStatus.error) {
      await retry();
      return;
    }
    _wantPlaying = true;
    // A resume that waits is no drop (B02) until the source moved again.
    _moved = false;
    _lastMove = null;
    _emit(_state.copyWith(status: PlaybackStatus.buffering));
    await engine.play();
    _settle(_session);
  }

  /// Pauses or resumes.
  Future<void> togglePlayPause() => _wantPlaying ? pause() : resume();

  /// Seeks an on-demand source; ignored for live ones.
  Future<void> seek(Duration position) async {
    final engine = _engine;
    if (_disposed || interruptionHeld || engine == null || !(_plan?.onDemand ?? false)) return;
    final intent = ++_playIntentRevision;
    final input = inputGeneration;
    await engine.seek(position);
    if (_disposed || inputGeneration != input || !identical(engine, _engine) || _playIntentRevision != intent) return;
    if (_state.status == PlaybackStatus.completed) {
      _wantPlaying = true;
      _emit(_state.copyWith(status: PlaybackStatus.buffering, position: position));
      await engine.play();
    }
  }

  /// Disk resource state is diagnostic only: seek permission always comes
  /// from the current native demuxer's real intervals.
  LiveRewindStorage? get liveRewindStorage => _engine is LiveRewindStorage ? _engine! as LiveRewindStorage : null;

  /// A verified, contiguous rewind window for the current live source.
  /// An absent, discontinuous or stale native cache is never seekable here.
  Future<({LiveRewindRange range, Duration position})?> liveRewindWindow() async {
    final engine = _engine;
    if (_disposed ||
        engine is! LiveRewindCache ||
        (_plan?.onDemand ?? true) ||
        _state.audioOnly ||
        _state.recovery != 0 ||
        !const {PlaybackStatus.playing, PlaybackStatus.paused}.contains(_state.status)) {
      return null;
    }
    final epoch = _session;
    final open = _fence.generation;
    final ranges = await (engine! as LiveRewindCache).readLiveSeekRanges();
    if (!_current(epoch) || _fence.generation != open || !identical(engine, _engine) || _state.recovery != 0) {
      return null;
    }
    final position = _rewindPosition;
    if (position == null) return null;
    LiveRewindRange? selected;
    for (final range in ranges) {
      if (range.end - range.start < const Duration(seconds: 3) || !range.contains(position)) continue;
      if (selected == null || range.end > selected.end) selected = range;
    }
    return selected == null ? null : (range: selected, position: position);
  }

  /// Seeks within confirmed cache only, independently of normal VOD seek.
  Future<bool> seekLiveCache(Duration target) async {
    if (interruptionHeld) return false;
    final engine = _engine;
    final epoch = _session;
    final open = _fence.generation;
    final window = await liveRewindWindow();
    if (engine == null ||
        window == null ||
        !window.range.contains(target) ||
        !_current(epoch) ||
        _fence.generation != open ||
        !identical(engine, _engine)) {
      return false;
    }
    try {
      await engine.seek(target);
    } on Exception {
      // The native cache may evict the target while a seek is pending.
      return false;
    }
    return _current(epoch) && _fence.generation == open;
  }

  /// Plays an on-demand source at [rate] (1 = normal) where the engine can
  /// (V01.8); false when it cannot or the source is live.
  Future<bool> setRate(double rate) async {
    final engine = _engine;
    if (_disposed || engine is! PlaybackRate || !(_plan?.onDemand ?? false)) return false;
    await (engine! as PlaybackRate).setRate(rate);
    return true;
  }

  /// Turns video output off or on without reopening (3.x's audio-only mode).
  Future<void> setAudioOnly({required bool enabled}) async {
    if (_disposed) return;
    _emit(_state.copyWith(audioOnly: enabled));
    if (enabled) _cancelFrameWatchdog();
    await _engine?.setAudioOnly(enabled: enabled);
  }

  /// Whether the picture is on screen (default true). A picture nobody can
  /// see (a multiview cell scrolled away, a hidden window) presents no
  /// frames on some platforms, so the stalled-picture watchdog is off until
  /// it is visible again; then it starts afresh. Playback is not touched.
  bool get presentationVisible => _presentationVisible;

  /// Tells the session whether its picture is on screen; see
  /// [presentationVisible].
  void setPresentationVisible({required bool visible}) {
    if (_disposed || visible == _presentationVisible) return;
    _presentationVisible = visible;
    _cancelFrameWatchdog();
    if (visible && _playing && !_buffering && _state.status == PlaybackStatus.playing) _armFrameWatchdog(_session);
  }

  /// Updates a room's gain without changing its volume or restarting playback.
  Future<void> setVolumeGainDb(int? decibels) async {
    _checkAlive();
    _volumeGainDb = decibels?.clamp(-12, 12);
    if (_engine case final VolumeGainControl gain) await gain.setVolumeGainDb(_volumeGainDb);
  }

  /// Sets the volume, 0 to 1.
  Future<void> setVolume(double volume) async {
    if (_disposed) return;
    final value = volume.isFinite ? volume.clamp(0, 1).toDouble() : 1.0;
    _emit(_state.copyWith(volume: value));
    await _engine?.setVolume(value);
  }

  /// Stops and releases the input but keeps the engine for
  /// [SessionTimings.idleRelease] (3.x's `close`/`softStop`). Only the
  /// latest stop arms that release, and only while nothing was opened since;
  /// it checks again that the session is still idle when it fires.
  Future<void> stop() {
    if (!_disposed) _playIntentRevision++;
    return _stop();
  }

  /// A hard gate for a retained playback owner; all old input is retired.
  bool get interruptionHeld => _interruptionToken != null;

  /// Sets the gate synchronously before stopping, so a caller can retain the
  /// token even when native release is pending. The barrier must be awaited.
  ({Object token, Future<void> barrier}) beginInterruption() {
    _checkAlive();
    final token = Object();
    _interruptionToken = token;
    _interruptionResumeAllowed = true;
    return (token: token, barrier: _stop(forInterruption: true));
  }

  /// Clears a matching hold and its stale plan. Fresh owner resolution is
  /// required, and a real pause/stop during the hold cancels automatic resume.
  bool endInterruption(Object token) {
    if (!identical(_interruptionToken, token)) return false;
    final allowed = _interruptionResumeAllowed;
    _interruptionToken = null;
    _plan = null;
    _request = null;
    _prefetched = null;
    return allowed && !_disposed;
  }

  Future<void> _stop({bool forInterruption = false}) async {
    if (_disposed) return;
    if (interruptionHeld && !forInterruption) _interruptionResumeAllowed = false;
    final session = _begin();
    _wantPlaying = false;
    _fence.clear();
    final transport = _transport;
    _transport = PlaybackTransport();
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
        _idleTimer?.cancel();
        _idleTimer = Timer(timings.idleRelease, () {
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

  /// Releases this session within the cleanup grace. Pending native creations
  /// and releases stay owned and are reclaimed on completion, even after the
  /// public future has returned. A second call shares the same disposal.
  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    if (_disposed) return;
    _begin();
    _wantPlaying = false;
    _fence.clear();
    final transport = _transport;
    _transport = PlaybackTransport();
    _source = null;
    _emit(_state.copyWith(status: PlaybackStatus.stopped, clearVideoSize: true, recovery: 0));
    _disposed = true;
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
  }

  /// Waits for all native resources after disposal, including late creations.
  /// Unlike [dispose]'s bounded grace this waits for actual retirement; callers
  /// deciding whether to allocate another decoder must apply their own deadline.
  Future<void> waitForResourceRelease() async {
    await dispose();
    await Future.wait<void>(_retiringEngines.values.toList());
  }

  void _checkAlive() {
    if (_disposed) throw StateError('Playback session is disposed');
  }

  /// Starts a new session generation: older async work stops at its next
  /// check, and every timer of the older generation is cancelled.
  int _begin() {
    _session++;
    _cancelWatchdogs();
    _retryTimer?.cancel();
    _prefetchTimer?.cancel();
    _idleTimer?.cancel();
    _leaveOffline();
    _pendingError = null;
    _timing = null;
    _timingPlaying = false;
    _timingFirstPosition = null;
    return _session;
  }

  Future<PlayerEngine> _engineNow() async {
    _idleTimer?.cancel();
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
        _events = created.events.listen(_onEvent);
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
    unawaited(_events?.cancel());
    _events = null;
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
  /// (a step of [_recover]), otherwise it is the user's reopening.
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
      _pauseTimer?.cancel();
      _pauseTimer = null;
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
        _bufferingTimer?.cancel();
        _bufferingTimer = null;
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
    _budgetTimer?.cancel();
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
      _budgetTimer?.cancel();
      if (_wantPlaying) {
        _emit(_state.copyWith(status: PlaybackStatus.buffering));
        _armBufferingWatchdog(session);
      }
      return;
    }
    _bufferingTimer?.cancel();
    _bufferingTimer = null;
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
    } else if (++_progressFrames >= bufferingProgressFrames) {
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
    if (position - from < bufferingProgress) return;
    if (!_progressed()) {
      // Further than the clock allows: a seek or a timestamp jump; the
      // next progress counts from here.
      _progressFrom = position;
      _progressAt = clock.now();
      return;
    }
    if (_reconcilable) _reconcile(session);
  }

  /// Whether the position moved on by [bufferingProgress] in this
  /// buffering, and no further than the wall clock allows.
  bool _progressed() {
    final from = _progressFrom;
    final to = _progressTo;
    final at = _progressAt;
    if (from == null || to == null || at == null) return false;
    final moved = to - from;
    return moved >= bufferingProgress && moved <= clock.now().difference(at) + bufferingProgressSlack;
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
    if (_bufferingTimer != null || !_wantPlaying) return;
    _bufferingTimer = Timer(_startupBudget(timings.bufferingStall), () {
      _bufferingTimer = null;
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
    if (_pauseTimer != null || !_wantPlaying) return;
    _pauseTimer = Timer(timings.unexpectedPauseGrace, () {
      if (!_current(session) || !_wantPlaying || _playing || _buffering) {
        _pauseTimer = null;
        return;
      }
      unawaited(_engine?.play().catchError((Object _) {}));
      _pauseTimer = Timer(timings.unexpectedPauseFailure, () {
        _pauseTimer = null;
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
    if (_frameTimer != null ||
        engine == null ||
        !engine.reportsFrames ||
        _state.audioOnly ||
        !_wantPlaying ||
        !_presentationVisible) {
      return;
    }
    _lastFrame ??= clock.now();
    void check() {
      _frameTimer = null;
      if (!_current(session) || !_wantPlaying || _state.audioOnly || _buffering || !_presentationVisible) return;
      final idle = clock.now().difference(_lastFrame ?? clock.now());
      final limit = _startupBudget(timings.frameStall);
      if (idle < limit) {
        _frameTimer = Timer(limit - idle, check);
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

    _frameTimer = Timer(_startupBudget(timings.frameStall), check);
  }

  /// G02.3: a live source that moved, or a recovery's source that has to,
  /// is judged by its position: the engine's flags neither postpone nor end
  /// the wait (one timer, re-armed for the time left, like the frame
  /// watchdog). Standing still for [SessionTimings.stallNotice] after
  /// moving shows the recovery's attempt; for [SessionTimings.bufferingStall]
  /// it is a failure.
  void _armMoveWatchdog(int session) {
    if (_moveTimer != null || !_wantPlaying || _offline || (_plan?.onDemand ?? true)) return;
    if (!_moved && !_awaitingMove) return;
    _lastMove ??= clock.now();
    Duration next(Duration still) {
      final notice = _moved && !_stallNoticed && !_state.recovering && still < timings.stallNotice;
      return (notice ? timings.stallNotice : timings.bufferingStall) - still;
    }

    void check() {
      _moveTimer = null;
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
      _moveTimer = Timer(next(still), check);
    }

    _moveTimer = Timer(next(clock.now().difference(_lastMove!)), check);
  }

  /// The source stands still: the first attempt of the recovery shows now
  /// ([_recover] does not count it again).
  void _noticeStall() {
    _stallNoticed = true;
    _recoveries++;
    _recoveryCause = _playbackStallCode;
    _cancelFrameWatchdog();
    _budgetTimer?.cancel();
    _emit(_state.copyWith(status: PlaybackStatus.buffering, recovery: _recoveries, recoveryCause: _recoveryCause));
  }

  void _cancelMoveWatchdog() {
    _moveTimer?.cancel();
    _moveTimer = null;
  }

  void _cancelFrameWatchdog() {
    _frameTimer?.cancel();
    _frameTimer = null;
    _lastFrame = null;
  }

  /// Sustained playback restores the refresh, retry and recreation budgets.
  void _armBudgetReset(int session) {
    _budgetTimer?.cancel();
    _budgetTimer = Timer(timings.recoveryBudgetReset, () {
      if (!_current(session) || !_playing || _buffering) return;
      _refreshAttempts = 0;
      _retryRounds = 0;
      _recoveries = 0;
      _engineRecreated = false;
    });
  }

  void _cancelWatchdogs() {
    _bufferingTimer?.cancel();
    _bufferingTimer = null;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _budgetTimer?.cancel();
    _cancelFrameWatchdog();
    _cancelMoveWatchdog();
  }

  // Lease prefetch.

  /// For a lease that does not cut the connection: fetch fresh credentials
  /// at `refreshAt` without touching the healthy transport, for the next
  /// reconnect to use (3.x's credential prefetch). Relayed leases that cut
  /// the connection are renewed by the relay instead.
  void _schedulePrefetch(int session, {DateTime? at}) {
    _prefetchTimer?.cancel();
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
    _prefetchTimer = Timer(delay, () => unawaited(_prefetch(session)));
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

  Future<void> _recreateAfterStall(PlaybackSource source, int session) async {
    await _retireAfterStall(session);
    if (!_current(session)) return;
    await _openSource(source, session, recovering: true);
  }

  Future<void> _retireAfterStall(int session) async {
    _engineRecreated = true;
    final transport = _transport;
    _transport = PlaybackTransport();
    // Detach this exact engine before waiting on old input/native cleanup.
    // A new room may start during either wait and must not adopt this engine
    // or have its replacement disposed by a late continuation.
    await _releaseEngine(inputRelease: transport.close());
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
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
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
    _retryTimer?.cancel();
    _prefetchTimer?.cancel();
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
    _retryTimer?.cancel();
    _scheduleProbe(session);
  }

  void _leaveOffline() {
    _offline = false;
    _offlineSince = null;
    _offlineError = null;
    _probeTimer?.cancel();
    _probeTimer = null;
  }

  void _scheduleProbe(int session) {
    _probeTimer?.cancel();
    _probeTimer = Timer(timings.networkProbe, () {
      _probeTimer = null;
      unawaited(_probe(session));
    });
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
    _retryTimer?.cancel();
    _prefetchTimer?.cancel();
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
