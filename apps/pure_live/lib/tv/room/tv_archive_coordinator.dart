import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/archive/bilibili_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive_playback.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';

/// Uncommitted TV remote scrub preview anchored to the protected replay clock.
@immutable
final class TvArchiveScrubPreview {
  /// Creates an uncommitted preview between [origin] and [target].
  const new({required this.origin, required this.target, required this.duration});

  /// Protected timeline position where this scrub interaction began.
  final Duration origin;

  /// Bounded preview clock; only sent to the player on release/commit.
  final Duration target;

  /// Active recording duration.
  final Duration duration;
}

/// Coordinates archive playback lifecycle, HLS PTS-reset-protected scrubbing,
/// and TV remote key dispatch for `TvLivePlayPage`.
final class TvArchiveCoordinator extends ChangeNotifier {
  /// Creates the coordinator bound to page callbacks.
  new({
    required this._controller,
    required this._onInteract,
    required this._onHoldingChanged,
    required this._onShowControls,
    required this._onOpenEpisodes,
    required this._onOpenSettings,
    required this._onHide,
  });

  final LiveRoomController? Function() _controller;
  final VoidCallback _onInteract;
  final ValueChanged<bool> _onHoldingChanged;
  final VoidCallback _onShowControls;
  final VoidCallback _onOpenEpisodes;
  final VoidCallback _onOpenSettings;
  final VoidCallback _onHide;

  /// Focus target attached to the primary Play/Pause button in archive mode.
  final FocusNode playFocus = FocusNode(debugLabel: 'tv replay play');

  ArchiveRoomArguments? _args;
  TvArchiveScrubPreview? _preview;
  Timer? _commitTimer;
  (LiveRoomController, ArchivePlaybackController, String)? _scrubOwner;
  (String, int?, Duration)? _progress;
  ({double volume, double rate, bool paused})? _resume;
  int _repeats = 0;
  int _direction = 0;
  bool _holdsBackChannel = false;
  bool _disposed = false;

  /// Current uncommitted scrub preview, or null when idle.
  TvArchiveScrubPreview? get preview => _preview;

  /// Whether a remote scrub preview is currently active.
  bool get holding => _preview != null;

  /// Extracts initial archive arguments, wires `onRetire`, and takes Android
  /// `RoomBackChannel` only when no parent route (such as `TvHomePage`) holds it.
  ArchiveSelection? bindArguments(
    Object? arguments, {
    required Future<void> retired,
    required bool android,
    required Future<void> Function() onNativeBack,
  }) {
    if (arguments case final ArchiveRoomArguments args) {
      _args = args;
      args.onRetire?.call(retired);
      if (android && !RoomBackChannel.instance.held) {
        _holdsBackChannel = true;
        unawaited(RoomBackChannel.instance.hold(this, onNativeBack));
      }
      return args.selection;
    }
    return null;
  }

  /// Capture the requested input even if the previous reopen is still resolving.
  (LiveRoom, ArchiveSelection?) reopenTarget(LiveRoom fallback) {
    final controller = _controller();
    final selection = controller?.archiveResumeSelection;
    if (selection == null) {
      _resume = null;
    } else if (controller != null && !controller.archiveChanging) {
      _resume = (
        volume: controller.volume,
        rate: controller.archive!.rate,
        paused: controller.session.state.status == PlaybackStatus.paused,
      );
    }
    return (selection?.presenter ?? controller?.archiveSelection?.room ?? fallback, selection);
  }

  /// A paused decoder must stay silent until the replacement is paused too.
  double firstVolume(SettingsStore settings) {
    if (settings.get(Settings.globalVolumeMute) || _resume?.paused == true) return 0;
    final mobile = defaultTargetPlatform == TargetPlatform.android;
    return _resume?.volume ?? settings.get(mobile ? Settings.defaultMobileVolume : Settings.defaultDesktopVolume);
  }

  /// Restore only the input started by this reopen. Never reopen it a second time.
  Future<void> restorePlayback(LiveRoomController controller) async {
    final resume = _resume;
    if (resume == null || !identical(controller, _active) || controller.archiveChanging) return;
    final archive = controller.archive!;
    final session = controller.session;
    final input = session.inputGeneration;
    bool current() =>
        identical(controller, _active) &&
        !controller.archiveChanging &&
        identical(archive, controller.archive) &&
        session.inputGeneration == input;
    if (resume.paused) {
      await session.pause();
      if (!current()) return;
      final muted = controller.store.settings.get(Settings.globalVolumeMute);
      if (controller.volumeIntentRevision == 0) await session.setVolume(muted ? 0 : resume.volume);
    }
    if (current() && archive.rate != resume.rate) await archive.setRate(resume.rate);
    if (current()) _resume = null;
  }

  void _captureProgress() {
    if (_args?.onProgress == null) return;
    final controller = _active;
    final archive = controller?.archive;
    final selection = controller?.archiveSelection;
    final video = archive?.video;
    if (controller == null || controller.archiveChanging || archive == null || archive.busy) return;
    if (selection == null || video == null || archive.error != null) return;
    final status = controller.session.state.status;
    if (status == PlaybackStatus.idle || status == PlaybackStatus.stopped || status == PlaybackStatus.opening) return;
    _progress = (
      selection.recording.id,
      video is BilibiliArchivePart ? video.part.page : null,
      controller.archivePosition,
    );
  }

  /// Synchronously cancel pending seeks before the room or session is replaced.
  void onRoomClosing() {
    if (_disposed) return;
    cancelScrub(notify: false);
    _captureProgress();
  }

  LiveRoomController? get _active {
    if (_disposed) return null;
    final controller = _controller();
    if (controller == null || controller.isDisposed || !controller.isArchive) return null;
    return controller;
  }

  (LiveRoomController, ArchivePlaybackController, String)? get _seekOwner {
    final controller = _active;
    final archive = controller?.archive;
    final id = archive?.video?.id;
    if (controller == null || controller.archiveChanging || archive == null || archive.busy || id == null) return null;
    if (archive.duration <= Duration.zero || archive.error != null) return null;
    return (controller, archive, id);
  }

  /// Drop stale previews even for transitions initiated outside the TV controls.
  void syncOwner() {
    if (_disposed) return;
    _captureProgress();
    if (holding && _scrubOwner != _seekOwner) cancelScrub();
  }

  /// Accumulates a bounded remote scrub preview anchored to [RoomArchiveTimelineOps.archivePosition].
  bool stepScrub(int direction) {
    if (_disposed || (direction != -1 && direction != 1)) return false;
    final owner = _seekOwner;
    if (owner == null) return false;
    final (controller, archive, _) = owner;
    final duration = archive.duration;
    final wasHolding = _preview != null;
    if (!wasHolding || _scrubOwner != owner) {
      _repeats = 0;
      _direction = direction;
      _scrubOwner = owner;
      final origin = _clamp(controller.archivePosition, duration);
      _preview = TvArchiveScrubPreview(origin: origin, target: origin, duration: duration);
    }
    if (_direction != direction) {
      _direction = direction;
      _repeats = 0;
    }
    const steps = [10, 20, 30, 60];
    final seconds = steps[(_repeats++ ~/ 4).clamp(0, steps.length - 1)];
    final current = _preview!;
    final nextTarget = _clamp(current.target + Duration(seconds: seconds * direction), duration);
    _preview = TvArchiveScrubPreview(origin: current.origin, target: nextTarget, duration: duration);
    _commitTimer?.cancel();
    _commitTimer = Timer(const Duration(seconds: 1), () => unawaited(commitScrub()));
    if (!wasHolding) _onHoldingChanged(true);
    _onInteract();
    notifyListeners();
    return true;
  }

  /// Commits the pending preview via [RoomArchiveTimelineOps.seekArchive] once.
  Future<void> commitScrub() async {
    if (_disposed) return;
    final target = _preview?.target;
    final owner = _scrubOwner;
    cancelScrub();
    if (target == null || owner == null || owner != _seekOwner) return;
    await owner.$1.seekArchive(target);
  }

  /// Discards any active scrub preview and cancels its fallback commit timer.
  void cancelScrub({bool notify = true}) {
    _commitTimer?.cancel();
    _commitTimer = null;
    _repeats = 0;
    _direction = 0;
    _scrubOwner = null;
    final hadPreview = _preview != null;
    _preview = null;
    if (hadPreview && notify && !_disposed) {
      _onHoldingChanged(false);
      _onInteract();
      notifyListeners();
    }
  }

  /// Toggles play/pause (or restarts a finished archive) and refreshes controls timeout.
  Future<void> togglePlayback() async {
    final controller = _active;
    if (controller == null) return;
    cancelScrub();
    await controller.togglePlayback();
    if (identical(controller, _active)) _onInteract();
  }

  /// Steps playback relative to the PTS-protected [RoomArchiveTimelineOps.archivePosition].
  Future<void> stepBy(Duration delta) async {
    final owner = _seekOwner;
    if (owner == null) return;
    cancelScrub();
    _onInteract();
    await owner.$1.seekArchiveBy(delta);
  }

  /// Switches to another multi-part [part] of the active archive.
  Future<void> selectPart(ArchiveVideo part) async {
    final controller = _active;
    final archive = controller?.archive;
    if (controller == null || controller.archiveChanging || archive == null || archive.busy) return;
    cancelScrub();
    _onHide();
    await controller.openArchivePart(part.id);
  }

  /// Switches to another loaded creator [recording] on the same playback session.
  Future<void> selectRecording(ArchiveRecording recording) async {
    final controller = _active;
    final selection = controller?.archiveSelection;
    if (controller == null || controller.archiveChanging || selection == null || controller.archive!.busy) return;
    cancelScrub();
    _onHide();
    await controller.playArchive(
      ArchiveSelection(recording: recording, room: selection.room, recordings: selection.recordings),
    );
  }

  /// Leaves archive playback and returns to the invoking live room.
  Future<void> leaveArchive() async {
    final controller = _active;
    if (controller == null || controller.archiveChanging || !controller.canReturnToLive) return;
    cancelScrub();
    _onHide();
    await controller.leaveArchive();
  }

  /// Handles TV remote keys while the room is in archive playback mode.
  KeyEventResult handleKey(
    KeyEvent event, {
    required bool controls,
    required bool anyDrawerOpen,
    required bool blocked,
  }) {
    if (_active == null) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (event is KeyUpEvent) {
      if (!anyDrawerOpen &&
          (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) &&
          _preview != null) {
        unawaited(commitScrub());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (anyDrawerOpen) return KeyEventResult.ignored;
    if (_preview != null) {
      final back = RoomBackChannel.instance.handleKeyBack(event, cancelScrub);
      if (back == KeyEventResult.handled) return back;
    }
    if (controls) {
      final back = RoomBackChannel.instance.handleKeyBack(event, _onHide);
      if (back == KeyEventResult.handled) return back;
      _onInteract();
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      if (event is KeyRepeatEvent && !holding) return KeyEventResult.handled;
      stepScrub(key == LogicalKeyboardKey.arrowRight ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      if (event is KeyRepeatEvent) return KeyEventResult.handled;
      _onOpenEpisodes();
      return KeyEventResult.handled;
    }
    if (isTvConfirmKey(key)) {
      if (event is KeyDownEvent) unawaited(handleRemoteKey('ok', blocked: blocked));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.contextMenu || key == LogicalKeyboardKey.info) {
      _onOpenSettings();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Handles LAN remote commands while the video surface is active in archive mode.
  Future<bool> handleRemoteKey(String key, {required bool blocked}) async {
    final controller = _active;
    if (controller == null) return false;
    switch (key) {
      case 'left':
        return stepScrub(-1);
      case 'right':
        return stepScrub(1);
      case 'up':
      case 'down':
      case 'previous':
      case 'next':
        _onOpenEpisodes();
      case 'ok':
        if (blocked) {
          await controller.retry();
        } else {
          unawaited(togglePlayback());
          _onShowControls();
        }
      default:
        return false;
    }
    return true;
  }

  static Duration _clamp(Duration value, Duration duration) {
    if (value.isNegative) return Duration.zero;
    if (duration > Duration.zero && value > duration) return duration;
    return value;
  }

  @override
  void dispose() {
    onRoomClosing();
    _disposed = true;
    if (_holdsBackChannel) {
      _holdsBackChannel = false;
      unawaited(RoomBackChannel.instance.release(this));
    }
    playFocus.dispose();
    super.dispose();
    if (_progress case (final id, final part, final position)) _args?.onProgress?.call(id, part, position);
  }
}
