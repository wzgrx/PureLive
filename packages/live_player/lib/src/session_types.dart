part of 'session.dart';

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
