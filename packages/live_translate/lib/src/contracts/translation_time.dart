import 'package:meta/meta.dart';

/// JSON object map type used across translation contracts and providers.
typedef TranslationJson = Map<String, Object?>;

/// Strictly isolated integer-microsecond raw source/container PTS domain.
extension type const SourceTimeUs(int us) implements int;

/// Strictly isolated integer-microsecond normalized playback media time domain.
extension type const MediaTimeUs(int us) implements int;

/// Strictly isolated integer-microsecond monotonic timeout/debounce/RTF domain.
extension type const MonotonicTimeUs(int us) implements int;

/// Strictly isolated integer-microsecond decoupled recording clock domain.
extension type const RecordTimeUs(int us) implements int;

/// Single shared process-wide monotonic clock shared by contracts, audio
/// pipelines, and session orchestration so all timeline anchors use one origin.
abstract final class TranslationClock {
  static final Stopwatch _stopwatch = Stopwatch()..start();

  /// Current elapsed process-monotonic microseconds.
  static int nowUs() => _stopwatch.elapsedMicroseconds;

  /// Current elapsed time wrapped in [MonotonicTimeUs].
  static MonotonicTimeUs nowMonotonic() => MonotonicTimeUs(_stopwatch.elapsedMicroseconds);
}

/// Multi-dimensional generation fence layered atop player input generation.
///
/// Any room change, source switch, seek, audio track switch, or provider switch
/// increments the matching dimension so stale async results drop with zero
/// caption pollution.
@immutable
final class TranslationEpoch {
  /// Creates an immutable epoch coordinate.
  const new({
    this.sessionGeneration = 0,
    this.sourceGeneration = 0,
    this.seekEpoch = 0,
    this.audioTrackEpoch = 0,
    this.providerEpoch = 0,
  });

  /// Incremented on room switches.
  final int sessionGeneration;

  /// Incremented on line/source renewals or upstream resets.
  final int sourceGeneration;

  /// Incremented on seek or live-rewind jumps.
  final int seekEpoch;

  /// Incremented on audio track switches.
  final int audioTrackEpoch;

  /// Incremented on provider, model, or language switches.
  final int providerEpoch;

  /// Advances [sessionGeneration] and resets inner stream dimensions.
  TranslationEpoch nextSession() =>
      TranslationEpoch(sessionGeneration: sessionGeneration + 1, providerEpoch: providerEpoch);

  /// Advances [sourceGeneration] and resets seek/audio track dimensions.
  TranslationEpoch nextSource() => TranslationEpoch(
    sessionGeneration: sessionGeneration,
    sourceGeneration: sourceGeneration + 1,
    providerEpoch: providerEpoch,
  );

  /// Advances [seekEpoch].
  TranslationEpoch nextSeek() => TranslationEpoch(
    sessionGeneration: sessionGeneration,
    sourceGeneration: sourceGeneration,
    seekEpoch: seekEpoch + 1,
    audioTrackEpoch: audioTrackEpoch,
    providerEpoch: providerEpoch,
  );

  /// Advances [audioTrackEpoch].
  TranslationEpoch nextAudioTrack() => TranslationEpoch(
    sessionGeneration: sessionGeneration,
    sourceGeneration: sourceGeneration,
    seekEpoch: seekEpoch,
    audioTrackEpoch: audioTrackEpoch + 1,
    providerEpoch: providerEpoch,
  );

  /// Advances [providerEpoch].
  TranslationEpoch nextProvider() => TranslationEpoch(
    sessionGeneration: sessionGeneration,
    sourceGeneration: sourceGeneration,
    seekEpoch: seekEpoch,
    audioTrackEpoch: audioTrackEpoch,
    providerEpoch: providerEpoch + 1,
  );

  /// Returns whether [other] equals this epoch coordinate.
  bool matches(TranslationEpoch other) => this == other;

  @override
  bool operator ==(Object other) =>
      other is TranslationEpoch &&
      other.sessionGeneration == sessionGeneration &&
      other.sourceGeneration == sourceGeneration &&
      other.seekEpoch == seekEpoch &&
      other.audioTrackEpoch == audioTrackEpoch &&
      other.providerEpoch == providerEpoch;

  @override
  int get hashCode => Object.hash(sessionGeneration, sourceGeneration, seekEpoch, audioTrackEpoch, providerEpoch);

  @override
  String toString() =>
      'TranslationEpoch(s:$sessionGeneration,src:$sourceGeneration,'
      'seek:$seekEpoch,aud:$audioTrackEpoch,prov:$providerEpoch)';
}

/// Immutable integer-microsecond mapping anchor bridging [SourceTimeUs],
/// [MediaTimeUs], and [MonotonicTimeUs].
final class TimelineAnchor {
  /// Creates an immutable timeline anchor.
  const new({
    required this.epoch,
    required this.sourceTimeUs,
    required this.mediaTimeUs,
    required this.monotonicTimeUs,
    this.playbackRate = 1.0,
    this.isLiveEdge = true,
  });

  /// Generation fence under which this anchor was captured.
  final TranslationEpoch epoch;

  /// Raw source PTS at the anchor point.
  final SourceTimeUs sourceTimeUs;

  /// Normalized playback position at the anchor point.
  final MediaTimeUs mediaTimeUs;

  /// Process-monotonic timestamp when this anchor was captured.
  final MonotonicTimeUs monotonicTimeUs;

  /// Active playback rate at capture time.
  final double playbackRate;

  /// Whether playback was tracking the live edge when captured.
  final bool isLiveEdge;

  /// Maps a raw [sourceUs] PTS into normalized [MediaTimeUs].
  MediaTimeUs mapSourceToMedia(SourceTimeUs sourceUs) => MediaTimeUs(mediaTimeUs.us + (sourceUs.us - sourceTimeUs.us));

  /// Estimates current [MediaTimeUs] from monotonic elapsed time while playing.
  MediaTimeUs estimateMediaAt(MonotonicTimeUs nowMonotonicUs, {bool paused = false}) {
    if (paused || playbackRate <= 0) return mediaTimeUs;
    final elapsedUs = nowMonotonicUs.us - monotonicTimeUs.us;
    if (elapsedUs <= 0) return mediaTimeUs;
    return MediaTimeUs(mediaTimeUs.us + (elapsedUs * playbackRate).round());
  }
}
