import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/shared/rooms/archive_playback.dart';

/// The interaction currently previewing a replay clock.
enum ReplayScrubInput {
  /// A horizontal drag on the picture.
  picture,

  /// The existing replay slider.
  slider,

  /// A remote direction held over the video surface.
  remote,

  /// A mouse over that slider, without a pending seek.
  hover,
}

/// An uncommitted public clock and an optional real platform snapshot.
@immutable
final class ReplayScrubPreview {
  /// Keeps the origin stable for the duration of one interaction.
  const new({required this.origin, required this.target, required this.duration, required this.input, this.frame});

  /// Recording clock at the start of the interaction.
  final Duration origin;

  /// Bounded target clock; this has not been sent to the player.
  final Duration target;

  /// The current recording's duration.
  final Duration duration;

  /// The input owning this preview.
  final ReplayScrubInput input;

  /// Only an actual indexed snapshot, never the recording cover.
  final VodStoryboardFrame? frame;
}

/// Shared picture/slider preview with one seek on release and none on cancel.
///
/// Only the current archive controller may seek. Metadata and its cancellation
/// are fenced by both owner identity and part id; no second player is created.
final class ReplayScrubController extends ChangeNotifier {
  /// Callbacks reuse the room's existing control-layer hold policy.
  new({required this.archive, required this.onInteract, required this.onHolding, this.positionOf, this.seekTo}) {
    syncOwner();
  }

  /// The room's current replay owner; null for live playback.
  final ArchivePlaybackController? Function() archive;

  /// Reveals the existing controls and resets their idle delay.
  final VoidCallback onInteract;

  /// Balanced true/false transitions, shared with menus and seek sliders.
  final ValueChanged<bool> onHolding;

  /// Optional protected timeline reader (defaults to `archive.position`).
  final Duration Function()? positionOf;

  /// Optional seek dispatcher (defaults to `archive.seek`).
  final Future<void> Function(Duration target)? seekTo;

  ArchivePlaybackController? _owner;
  String? _part;
  ReplayScrubPreview? _preview;
  VodStoryboard? _board;
  CancelToken? _loading;
  int _epoch = 0;
  bool _loaded = false;
  bool _held = false;
  bool _dragging = false;
  bool _disposed = false;
  bool _lastAvailable = false;
  Timer? _remoteCommit;
  int _remoteRepeats = 0;
  int _remoteDirection = 0;

  /// The visible, uncommitted target or null when no interaction owns it.
  ReplayScrubPreview? get preview => _preview;

  /// Hover alone never authorizes a seek on release.
  bool get dragging => _dragging;

  /// Known-duration replay only; live, busy and unavailable sources stay inert.
  bool get available {
    final owner = archive();
    return !_disposed &&
        owner != null &&
        identical(owner, _owner) &&
        owner.video != null &&
        !owner.busy &&
        owner.duration > Duration.zero;
  }

  /// Called when the room enters/leaves replay, or a part/quality changes.
  void syncOwner() {
    if (_disposed) return;
    final owner = archive();
    final part = owner?.video?.id;
    if (!identical(owner, _owner) || part != _part) {
      _owner?.removeListener(syncOwner);
      _loading?.cancel();
      _loading = null;
      _epoch++;
      _board = null;
      _loaded = false;
      _owner = owner;
      _part = part;
      owner?.addListener(syncOwner);
      _clear();
    }
    final canSeek = available;
    if (!canSeek && _preview != null) _clear();
    if (canSeek != _lastAvailable) {
      _lastAvailable = canSeek;
      notifyListeners();
    }
  }

  Duration _bounded(Duration target) {
    final duration = _owner!.duration;
    return target < Duration.zero
        ? Duration.zero
        : target > duration
        ? duration
        : target;
  }

  void _hold(bool held) {
    if (_held == held) return;
    _held = held;
    onHolding(held);
  }

  Duration get _currentPosition => positionOf?.call() ?? _owner!.position;

  void _publish(Duration target, ReplayScrubInput input, {Duration? origin}) {
    final previous = _preview;
    _preview = ReplayScrubPreview(
      origin: origin ?? previous?.origin ?? _currentPosition,
      target: _bounded(target),
      duration: _owner!.duration,
      input: input,
      frame: _board?.frameAt(_bounded(target)),
    );
    notifyListeners();
  }

  /// Begins a slider or picture drag without touching the native clock.
  bool begin({required ReplayScrubInput input, Duration? target}) {
    syncOwner();
    if (!available || input == ReplayScrubInput.hover) return false;
    _dragging = true;
    onInteract();
    _hold(true);
    final current = _currentPosition;
    _publish(target ?? current, input, origin: current);
    _loadStoryboard();
    return true;
  }

  /// Accumulates one bounded remote preview, accelerating every four events.
  /// The one-second fallback covers remotes that omit their final key-up.
  bool remoteStep(int direction) {
    if (direction != -1 && direction != 1) return false;
    syncOwner();
    if (_preview?.input != ReplayScrubInput.remote) {
      if (!begin(input: ReplayScrubInput.remote)) return false;
    }
    if (!available || !_dragging) return false;
    if (_remoteDirection != direction) {
      _remoteDirection = direction;
      _remoteRepeats = 0;
    }
    const seconds = [10, 20, 30, 60];
    final step = seconds[(_remoteRepeats++ ~/ 4).clamp(0, seconds.length - 1)];
    update(_preview!.target + Duration(seconds: step * direction));
    _remoteCommit?.cancel();
    _remoteCommit = Timer(const Duration(seconds: 1), () => unawaited(commit()));
    return true;
  }

  /// Previews a mouse position without enabling [commit].
  void hover(Duration target) {
    syncOwner();
    if (!available || _dragging) return;
    onInteract();
    _hold(true);
    _publish(target, ReplayScrubInput.hover);
    _loadStoryboard();
  }

  /// Changes only the active preview; network/player work is not per pixel.
  void update(Duration target) {
    syncOwner();
    final value = _preview;
    if (!_dragging || value == null || !available) return;
    _publish(target, value.input);
  }

  /// A full picture-width drag spans at most two minutes, shorter clips less.
  void updateDelta(double delta, double width) {
    final value = _preview;
    if (value == null || !_dragging || !delta.isFinite || !width.isFinite || width <= 0) return;
    final span = value.duration < const Duration(minutes: 2) ? value.duration : const Duration(minutes: 2);
    final fraction = (delta / width).clamp(-1.0, 1.0);
    update(value.origin + Duration(milliseconds: (span.inMilliseconds * fraction).round()));
  }

  /// Releases once. Hover, invalidated parts and cancellation never seek.
  Future<bool> commit() async {
    syncOwner();
    final value = _preview;
    if (!_dragging || value == null || !available) {
      _clear();
      return false;
    }
    final owner = _owner!;
    final target = value.target;
    _clear();
    onInteract();
    try {
      if (seekTo case final dispatch?) {
        await dispatch(target);
      } else {
        await owner.seek(target);
      }
      return true;
    } on Object {
      // The owning archive reports seek failures through its existing state.
      return false;
    }
  }

  /// Discards the visual target without pausing, seeking or saving playback.
  void cancel() {
    if (!_disposed) _clear();
  }

  void _clear() {
    _remoteCommit?.cancel();
    _remoteCommit = null;
    _remoteRepeats = 0;
    _remoteDirection = 0;
    final changed = _preview != null || _dragging;
    _preview = null;
    _dragging = false;
    _hold(false);
    if (changed && !_disposed) notifyListeners();
  }

  void _loadStoryboard() {
    if (_loaded || _loading != null || _owner == null) return;
    final owner = _owner!;
    final part = _part;
    final epoch = _epoch;
    final cancel = _loading = CancelToken();
    bool current() =>
        !_disposed &&
        epoch == _epoch &&
        identical(owner, _owner) &&
        identical(owner, archive()) &&
        owner.video?.id == part &&
        identical(_loading, cancel);
    unawaited(() async {
      VodStoryboard? value;
      try {
        value = await owner.loadStoryboard(cancel: cancel);
      } on Object {
        // Missing/refused/malformed preview metadata cannot fail playback.
      }
      if (!current()) return;
      _loading = null;
      _loaded = true;
      _board = value;
      final preview = _preview;
      if (preview != null) _publish(preview.target, preview.input);
    }());
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _remoteCommit?.cancel();
    _remoteCommit = null;
    _owner?.removeListener(syncOwner);
    _loading?.cancel();
    _loading = null;
    _epoch++;
    _preview = null;
    _dragging = false;
    _hold(false);
    super.dispose();
  }
}
