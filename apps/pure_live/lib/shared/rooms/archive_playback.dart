import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_player/live_player.dart';
import 'package:live_vod/live_vod.dart';

/// The common control surface of official replay players. Platform resolution
/// and progress stores remain independent; live playback is never reused as VOD.
abstract class ArchivePlaybackController extends ChangeNotifier {
  double _rate = 1;
  bool _released = false;

  /// Selected speed; restricted to the native player's supported range.
  double get rate => _rate;

  /// Applies a preset or a 0.05 increment without reopening/starting playback.
  Future<bool> setRate(double value) async {
    if (!value.isFinite || value < 0.25 || value > 4 || (value * 20 - (value * 20).round()).abs() > 0.000001) {
      return false;
    }
    try {
      if (_released) return false;
      if (!await session.setRate(value) || _released) return false;
      _rate = value;
      notifyListeners();
      return true;
    } on Object {
      return false;
    }
  }

  /// Restores the selected rate after a quality/part change.
  Future<void> restoreRate() async {
    await session.setRate(_rate);
  }

  /// Completes after asynchronous native disposal, so another decoder can resume.
  Future<void> get retirement;

  /// Page-owned native playback session.
  PlaybackSession get session;

  /// Current metadata without media credentials.
  ArchiveVideo? get video;

  /// Current input position, including a pending seek.
  Duration get position;

  /// The room supplies its PTS-corrected clock for progress and input changes.
  /// Standalone players continue to use their own input clock.
  Duration Function()? roomClock;

  /// Position to persist or carry across a rendition change.
  Duration get resumePosition => roomClock?.call() ?? position;

  /// Public recording clock, which may span a segment-anchored native input.
  Duration get duration =>
      session.state.duration > Duration.zero ? session.state.duration : video?.duration ?? Duration.zero;

  /// Server-offered renditions.
  List<ArchiveQuality> get qualities;

  /// Selected rendition id.
  String? get qualityId;

  /// Related segments, when the platform provides them.
  List<ArchiveVideo> get segments => const [];

  /// Resolution or quality change in progress.
  bool get busy;

  /// Failure translated by the shared player.
  Object? get error;

  /// Whether this source exposes a verified comment timeline.
  bool get supportsDanmaku => false;

  /// A single external player URL would omit the separate DASH audio.
  bool get requiresExternalAudio => false;

  /// Current comment visibility.
  bool get danmakuVisible => false;

  /// Timeline messages, not live-room comments from a different broadcast.
  Stream<LiveMessage> get messages => const Stream.empty();

  /// Timeline clears after seeking.
  Stream<LiveRetraction> get retractions => const Stream.empty();

  /// Opens an official video id and optional position.
  Future<void> open(String id, {Duration? start});

  /// Selects a permitted quality without losing position.
  Future<void> selectQuality(String id);

  /// Optional, transient actual thumbnail index of the current recording part.
  ///
  /// Unsupported sources return null. Loading this metadata never changes
  /// playback, saves progress or exposes credentials to image requests.
  Future<VodStoryboard?> loadStoryboard({CancelToken? cancel}) async => null;

  /// Seeks within the current recording.
  Future<void> seek(Duration position);

  /// Saves metadata and position only.
  Future<void> record();

  /// Toggles a supported comment timeline.
  void toggleDanmaku() {}

  @override
  void dispose() {
    _released = true;
    roomClock = null;
    super.dispose();
  }
}
