import 'package:live_core/live_core.dart';
import 'package:live_translate/live_translate.dart';

/// Lightweight live room binding exposed to `TranslationHost` without
/// cross-feature imports into `live_play/logic/`.
abstract interface class TranslationRoomBinding {
  /// Active room metadata (`identityKey`, `nick`, `title`).
  LiveRoom get room;

  /// Passive subtitle track source, if the active playback session exposes one.
  SubtitleTrackSource? get translationSubtitleSource;

  /// Active media input used to attach passive read-only FLV/HLS audio observers.
  Object? get translationMediaInput;

  /// Broadcast stream firing deterministically whenever [translationMediaInput] commits or clears.
  Stream<Object?> get translationMediaInputChanges;

  /// Whether live playback is currently paused by the user.
  bool get isPlaybackPaused;

  /// Reads the live video decode mode from the active player (`true` = hardware,
  /// `false` = software / fallback to software, `null` = not yet reported).
  Future<bool?> readHardwareVideoDecodeActive();

  /// Re-opens the active live stream once when translation turns ON over a direct-route stream
  /// so the loopback relay exposes passive zero-copy audio observation without leaving the room.
  Future<void> reopenForAudioObservation();
}

/// Optional playback-clock telemetry exposed by live rooms and MultiView cells
/// for PTS-aligned caption scheduling.
abstract interface class TranslationPlaybackClockBinding {
  /// Latest player media position (`time-pos`), or `null` before first tick.
  Duration? get playbackPosition;

  /// Broadcast stream of player media position updates (`time-pos`).
  Stream<Duration> get playbackPositionChanges;

  /// Active playback speed multiplier (`1.0` for normal live streams).
  double get playbackRate;

  /// Reads `demuxer-start-time` in seconds for the active input, or `null`.
  Future<double?> readDemuxerStartTimeSeconds();
}

/// Lightweight MultiView cell snapshot passed to `TranslationHost` without
/// cross-feature imports into `multiview/logic/`.
final class TranslationMultiviewState {
  /// Creates a MultiView lease snapshot.
  const new({
    required this.cells,
    required this.audioIndex,
    required this.mixAudio,
    required this.allMuted,
    this.focusedCellId,
  });

  /// Visible cells paired with their optional room identity keys.
  final List<({int id, String? roomKey})> cells;

  /// Index of the cell currently owning single-cell audio.
  final int audioIndex;

  /// Whether MultiView audio mixing is enabled.
  final bool mixAudio;

  /// Whether all MultiView cells are muted.
  final bool allMuted;

  /// Optional currently selected or focused cell ID.
  final int? focusedCellId;
}
