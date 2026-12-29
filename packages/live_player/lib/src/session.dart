import 'dart:async';

import 'package:clock/clock.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/src/engine.dart';
import 'package:live_player/src/playback_stats.dart';
import 'package:live_player/src/state.dart';
import 'package:live_player/src/timing.dart';
import 'package:live_translate/live_translate.dart';
import 'package:meta/meta.dart';

part 'session_engine.dart';
part 'session_recovery.dart';
part 'session_timers.dart';
part 'session_types.dart';
part 'session_watchdogs.dart';

const _playbackStallCode = 'playback_stall_timeout';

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
       _decoders = decoders ?? DecoderFallback() {
    _bindTransport(_transport);
  }

  /// Deadlines.
  final SessionTimings timings;

  /// How far the position has to move to end a buffering (G02.2).
  static const bufferingProgress = Duration(seconds: 1);

  /// How much further than the wall clock the position may move and still
  /// count as progress (G02.2).
  static const bufferingProgressSlack = Duration(seconds: 2);

  /// Presented frames within a second that end a buffering (G02.2).
  static const bufferingProgressFrames = 10;

  /// A finite TS playlist can need multiple origin requests before its
  /// first position. Subsequent stalls use the ordinary session limits.
  static const Duration segmentedStartupAllowance = Duration(seconds: 30);

  // Dependencies and state broadcast.
  final EngineFactory _createEngine;
  final MediaOpener _opener;
  final DecoderFallback _decoders;
  final LineFallback _lines = LineFallback();
  final SourceEventFence _fence = SourceEventFence();
  final StreamController<PlaybackState> _states = StreamController.broadcast(sync: true);
  final StreamController<MediaInput?> _inputChanges = StreamController.broadcast(sync: true);
  final StreamController<Duration> _livePositionChanges = StreamController<Duration>.broadcast(sync: true);
  final _SessionTimers _timers = _SessionTimers();

  // Engine, transport, and teardown ownership.
  PlaybackTransport _transport = PlaybackTransport();
  StreamSubscription<MediaInput?>? _transportInputSub;
  int _inputCommitGeneration = 0;
  PlayerEngine? _engine;
  Duration? _rewindPosition;
  double _playbackRate = 1;
  _EngineCreation? _engineCreating;
  _StoppingEngine? _stoppingEngine;
  Future<void>? _disposing;
  final Map<Object, Future<void>> _retiringEngines = {};
  StreamSubscription<EngineEvent>? _events;

  // Session snapshot, active plan, and user intent.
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

  // Engine-reported flags and startup timing (G03.1).
  bool _playing = false;
  int? _volumeGainDb;
  bool _buffering = false;
  PlayerException? _openingError;

  /// G03.1: the timing of the open in progress (null when not timed or
  /// already reported); a new generation ([_begin]) drops it.
  OpenTiming? _timing;
  bool _timingPlaying = false;
  Duration? _timingFirstPosition;

  // Recovery and retry-round state.
  final Set<String> _errorSignatures = {};
  int? _recoveringSession;
  PlayerException? _pendingError;
  int _refreshAttempts = 0;
  int _retryRounds = 0;
  bool _engineRecreated = false;
  bool _presentationVisible = true;

  /// Recovery attempts in a row ([PlaybackState.recovery]): counted by
  /// `_recover` and every retry round, reset by the user's reopenings and
  /// by sustained playback (`_armBudgetReset`).
  int _recoveries = 0;

  /// The code of the failure the current recovery is about
  /// ([PlaybackState.recoveryCause]).
  String? _recoveryCause;

  // Movement, buffering reconciliation (G02.2), and frame watchdogs.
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

  /// A reopened source of a recovery: the engine's flags do not end the
  /// recovery, moving does.
  bool _awaitingMove = false;

  /// The source stood still for [SessionTimings.stallNotice]: the
  /// recovery's attempt is shown before the recovery acts.
  bool _stallNoticed = false;

  /// G02.2: the first position seen in the current buffering, when it was
  /// seen, and the latest one.
  Duration? _progressFrom;
  DateTime? _progressAt;
  Duration? _progressTo;

  /// G02.2: frames presented in the current buffering since
  /// [_progressFramesAt].
  int _progressFrames = 0;
  DateTime? _progressFramesAt;
  DateTime? _lastFrame;

  // Offline probe state (G02.3).
  /// The network is gone: `_probe` owns the recovery.
  bool _offline = false;
  DateTime? _offlineSince;
  Object? _offlineError;

  // Public state and inspection getters.

  /// The current snapshot.
  PlaybackState get state => _state;

  /// Every new snapshot, synchronously.
  Stream<PlaybackState> get states => _states.stream;

  /// Latest engine position, including live ticks kept out of [state].
  Duration? get livePosition => _state.onDemand ? _state.position : _rewindPosition;

  /// Accepted position ticks for both live and on-demand playback.
  Stream<Duration> get livePositionChanges => _livePositionChanges.stream;

  /// Last rate applied through [setRate] in this session generation.
  double get playbackRate => _playbackRate;

  /// Container PTS origin in seconds, or null if unavailable or the input changed.
  Future<double?> readDemuxerStartTimeSeconds() async {
    if (_disposed) return null;
    final engine = _engine;
    final session = _session;
    final commitGen = _inputCommitGeneration;
    if (engine is! PlaybackClockOriginSource) return null;
    try {
      final value = await (engine! as PlaybackClockOriginSource).readDemuxerStartTimeSeconds();
      if (!_current(session) || commitGen != _inputCommitGeneration || !identical(engine, _engine)) return null;
      return value != null && value.isFinite ? value : null;
    } on Object {
      return null;
    }
  }

  /// The engine, once created; the video view renders it.
  PlayerEngine? get engine => _engine;

  /// Explicit playback intent, independent from native buffering or pause events.
  bool get wantsPlayback => _wantPlaying;

  /// Synchronous user/control intent stamp. Presentation owners use it to avoid
  /// resuming after a later manual pause, stop, seek or source replacement.
  int get playIntentRevision => _playIntentRevision;

  /// Identity of the current input generation. A delayed presentation command
  /// may quiesce its own input, never a newer load on the same session object.
  ({int session, int source}) get inputGeneration => (session: _session, source: _fence.generation);

  /// The input the engine plays.
  MediaInput? get input => _transport.active;

  /// Broadcast stream emitting whenever [input] is committed or cleared.
  Stream<MediaInput?> get inputChanges => _inputChanges.stream;

  /// Monotonically incremented on every committed or cleared input change.
  int get inputCommitGeneration => _inputCommitGeneration;

  /// Conservative external-handoff gate: a configured audio callback may attach
  /// a separate track. This getter never invokes it or exposes the request.
  bool get hasExternalAudioConfiguration => _request?.audio != null;

  /// The plan being played (after refreshes, the refreshed one).
  PlaybackPlan? get plan => _plan;

  /// Disk resource state is diagnostic only: seek permission always comes
  /// from the current native demuxer's real intervals.
  LiveRewindStorage? get liveRewindStorage => _engine is LiveRewindStorage ? _engine! as LiveRewindStorage : null;

  /// Optional subtitle track bridge when the active engine supports subtitles.
  SubtitleTrackSource? get subtitleTrackSource =>
      _engine is SubtitleTrackSource ? _engine! as SubtitleTrackSource : null;

  /// Lazy broadcast stream of subtitle tracks (empty when unsupported or idle).
  Stream<List<SubtitleTrackInfo>> get subtitleTracks =>
      subtitleTrackSource?.subtitleTracks ?? const Stream<List<SubtitleTrackInfo>>.empty();

  /// Lazy broadcast stream of subtitle cues (empty when unsupported or idle).
  Stream<SubtitleCueEvent> get subtitleCues =>
      subtitleTrackSource?.subtitleCues ?? const Stream<SubtitleCueEvent>.empty();

  /// Lists available subtitle tracks on the active engine.
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() =>
      subtitleTrackSource?.listSubtitleTracks() ?? Future.syncValue(const []);

  /// Selects a subtitle track by [trackId] (`null`/`no` disables subtitles).
  Future<bool> selectSubtitleTrack(String? trackId) =>
      subtitleTrackSource?.selectSubtitleTrack(trackId) ?? Future.syncValue(false);

  /// Shows or hides native subtitle rendering without interrupting cue extraction.
  Future<bool> setNativeSubtitleVisible(bool visible) =>
      subtitleTrackSource?.setNativeSubtitleVisible(visible) ?? Future.syncValue(false);

  /// Synchronously updates the generation epoch stamped onto emitted subtitle cues.
  void updateSubtitleEpoch(TranslationEpoch epoch) => subtitleTrackSource?.updateSubtitleEpoch(epoch);

  /// Whether the picture is on screen (default true). A picture nobody can
  /// see (a multiview cell scrolled away, a hidden window) presents no
  /// frames on some platforms, so the stalled-picture watchdog is off until
  /// it is visible again; then it starts afresh. Playback is not touched.
  bool get presentationVisible => _presentationVisible;

  /// A hard gate for a retained playback owner; all old input is retired.
  bool get interruptionHeld => _interruptionToken != null;

  /// Number of currently armed timers in the session timer bank.
  @visibleForTesting
  int get activeTimerCount => _timers.activeCount;

  /// Names of currently armed timer slots in the session timer bank.
  @visibleForTesting
  Set<String> get activeTimerNames => _timers.activeNames;

  /// Current native source can supply a video frame without reopening playback.
  bool get canCaptureVideoFrame =>
      !_disposed &&
      _interruptionToken == null &&
      _frameCapture == null &&
      _engine is VideoFrameCapture &&
      _source != null &&
      !_state.audioOnly &&
      const {PlaybackStatus.playing, PlaybackStatus.paused, PlaybackStatus.buffering}.contains(_state.status);

  // Opening and source selection controls.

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
  /// after an error). When [refreshFirst] is true (or the active source lease
  /// has expired) and a refresh callback was supplied, resolves a fresh signed
  /// [PlaybackPlan] first before falling back to the cached plan.
  Future<void> retry({bool refreshFirst = false}) async {
    _checkAlive();
    if (interruptionHeld) return;
    final initialPlan = _plan;
    if (initialPlan == null || initialPlan.isEmpty) return;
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
    var activePlan = initialPlan;
    final currentLease = _transport.active?.line?.lease;
    final leaseExpired = currentLease != null && !currentLease.refreshAt.isAfter(clock.now());
    final refresh = _request?.refresh;
    if ((refreshFirst || leaseExpired) && refresh != null) {
      try {
        final fresh = await refresh().timeout(timings.sourceRefresh);
        if (!_current(session)) return;
        if (!fresh.isEmpty) {
          _plan = activePlan = fresh;
          _source = fresh.sources.first;
        }
      } on Object {
        if (!_current(session)) return;
        // Fall back cleanly to the cached plan if refresh transiently fails.
      }
    }
    final source = _source;
    await _openSource(
      source != null && activePlan.sources.contains(source) ? source : activePlan.sources.first,
      session,
    );
  }

  // Playback, pause, rate, audio, presentation, and capture controls.

  /// Pauses (a user pause: no watchdog reverses it).
  Future<void> pause() async {
    if (_disposed) return;
    final intent = ++_playIntentRevision;
    final input = inputGeneration;
    if (interruptionHeld) _interruptionResumeAllowed = false;
    _wantPlaying = false;
    _cancelWatchdogs();
    _timers.cancel(_TimerSlot.retry);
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

  /// Plays an on-demand source at [rate] (1 = normal) where the engine can
  /// (V01.8); false when it cannot or the source is live.
  Future<bool> setRate(double rate) async {
    final engine = _engine;
    if (_disposed || engine is! PlaybackRate || !(_plan?.onDemand ?? false)) return false;
    final gen = inputGeneration;
    final commitGen = _inputCommitGeneration;
    await (engine! as PlaybackRate).setRate(rate);
    if (!_disposed && gen == inputGeneration && commitGen == _inputCommitGeneration && identical(engine, _engine)) {
      _playbackRate = rate;
    }
    return true;
  }

  /// Turns video output off or on without reopening (3.x's audio-only mode).
  Future<void> setAudioOnly({required bool enabled}) async {
    if (_disposed) return;
    _emit(_state.copyWith(audioOnly: enabled));
    if (enabled) _cancelFrameWatchdog();
    await _engine?.setAudioOnly(enabled: enabled);
  }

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

  // Rewind and seek controls.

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

  // Teardown, interruption, and disposal controls.

  /// Stops and releases the input but keeps the engine for
  /// [SessionTimings.idleRelease] (3.x's `close`/`softStop`). Only the
  /// latest stop arms that release, and only while nothing was opened since;
  /// it checks again that the session is still idle when it fires.
  Future<void> stop() {
    if (!_disposed) _playIntentRevision++;
    return _stop();
  }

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

  /// Releases this session within the cleanup grace. Pending native creations
  /// and releases stay owned and are reclaimed on completion, even after the
  /// public future has returned. A second call shares the same disposal.
  Future<void> dispose() => _disposing ??= _dispose().whenComplete(() {
    if (!_livePositionChanges.isClosed) unawaited(_livePositionChanges.close());
  });

  /// Waits for all native resources after disposal, including late creations.
  /// Unlike [dispose]'s bounded grace this waits for actual retirement; callers
  /// deciding whether to allocate another decoder must apply their own deadline.
  Future<void> waitForResourceRelease() async {
    await dispose();
    await Future.wait<void>(_retiringEngines.values.toList());
  }

  // Core generation, startup budget, and timing helpers.

  bool get _waitingForSegmentedVod =>
      !_finiteVodStarted &&
      (_plan?.onDemand ?? false) &&
      _source is LineSource &&
      (_source! as LineSource).vodPlaylist != null;

  Duration _startupBudget(Duration normal) =>
      _waitingForSegmentedVod && normal < segmentedStartupAllowance ? segmentedStartupAllowance : normal;

  void _checkAlive() {
    if (_disposed) throw StateError('Playback session is disposed');
  }

  bool _current(int session) => !_disposed && session == _session;

  void _replaceEvents(Stream<EngineEvent>? stream) {
    unawaited(_events?.cancel());
    _events = stream?.listen(_onEvent);
  }

  /// Starts a new session generation: older async work stops at its next
  /// check, and every timer of the older generation is cancelled.
  int _begin() {
    _session++;
    _playbackRate = 1;
    _timers.cancelAll();
    _lastFrame = null;
    _leaveOffline();
    _pendingError = null;
    _timing = null;
    _timingPlaying = false;
    _timingFirstPosition = null;
    return _session;
  }

  void _bindTransport(PlaybackTransport transport) {
    unawaited(_transportInputSub?.cancel());
    _transportInputSub = transport.activeChanges.listen((next) {
      if (_disposed || !identical(_transport, transport)) return;
      _emitInputChange(next);
    });
  }

  PlaybackTransport _swapTransport() {
    final previous = _transport;
    final next = PlaybackTransport();
    _transport = next;
    _bindTransport(next);
    _emitInputChange(null);
    return previous;
  }

  void _emitInputChange(MediaInput? next) {
    if (_disposed || _inputChanges.isClosed) return;
    _inputCommitGeneration++;
    _inputChanges.add(next);
  }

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
}
