import 'dart:async';
import 'dart:developer';

import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/remote/playback_remote.dart';
import 'package:pure_live/shared/remote/playback_target.dart';
import 'package:pure_live/shared/rooms/room_menu.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';
import 'package:pure_live/tv/widgets/tv_room_dialog.dart';

/// Coordinates the TV room's follow state and mutations across the control bar,
/// settings drawer, and LAN remote target.
///
/// Tracks explicit [loaded] and [busy] states so actions cannot fire before the
/// initial [FollowStore.watchContains] emission or overlap in flight, requires
/// an explicit desired state so stale follow actions never unfollow, and routes
/// every unfollow through TV confirmation plus undo restore.
final class TvRoomFollowCoordinator extends ChangeNotifier {
  /// Creates a coordinator backed by [store].
  ///
  /// [watchContains] overrides [FollowStore.watchContains] for deterministic tests.
  new({required LiveStore store, Stream<bool> Function(LiveRoom)? watchContains})
    : _store = store,
      _watchContains = watchContains ?? store.follows.watchContains;

  final LiveStore _store;
  final Stream<bool> Function(LiveRoom) _watchContains;
  StreamSubscription<bool>? _subscription;
  Completer<void>? _cancelConfirm;
  String? _watchedKey;
  int _generation = 0;
  bool _loaded = false;
  bool _followed = false;
  // Remains locked across room switches until an already-started write finishes.
  bool _busy = false;
  bool _disposed = false;

  /// Whether the initial follow state for the active room has arrived.
  bool get loaded => _loaded;

  /// Whether the active room is currently followed.
  bool get followed => _followed;

  /// Whether a follow or unfollow operation is currently running.
  bool get busy => _busy;

  /// Whether the active room accepts a new follow action.
  bool get canToggle => !_disposed && _loaded && !_busy && _watchedKey != null;

  bool _current(int generation) => !_disposed && generation == _generation;

  void _invalidateConfirmation() {
    _cancelConfirm?.complete();
    _cancelConfirm = null;
  }

  void _stopWatching() {
    _generation++;
    _invalidateConfirmation();
    unawaited(_subscription?.cancel().catchError(_logError));
    _subscription = null;
    _watchedKey = null;
    _loaded = false;
    _followed = false;
  }

  static void _logError(Object error, StackTrace stack) {
    log('TV follow operation failed', name: 'TvRoomFollowCoordinator', error: error, stackTrace: stack);
  }

  /// Returns whether the watch changed. A [newVisit] invalidates old commands
  /// even when reopening the same room. Failed reads disable actions until
  /// the next successful emission.
  bool sync(LiveRoom? room, {bool newVisit = false}) {
    if (_disposed || (!newVisit && room?.identityKey == _watchedKey)) return false;
    _stopWatching();
    if (room != null) {
      _watchedKey = room.identityKey;
      final generation = _generation;
      void unavailable() {
        if (!_current(generation)) return;
        _invalidateConfirmation();
        _loaded = false;
        notifyListeners();
      }

      _subscription = _watchContains(room).listen(
        (value) {
          if (!_current(generation)) return;
          if (_loaded && _followed == value) return;
          if (!value) _invalidateConfirmation();
          _loaded = true;
          _followed = value;
          notifyListeners();
        },
        onError: (Object error, StackTrace stack) {
          _logError(error, stack);
          unavailable();
        },
        onDone: unavailable,
      );
    }
    notifyListeners();
    return true;
  }

  /// Applies the explicit [desired] state for the room shown by the caller.
  /// With [asyncConfirm], accepting a question releases the LAN command slot
  /// immediately. The coordinator stays busy until the question is resolved.
  Future<bool> setFollowed(
    BuildContext context, {
    required LiveRoom room,
    required bool desired,
    VoidCallback? onPauseTimeout,
    VoidCallback? onResumeTimeout,
    bool asyncConfirm = false,
  }) async {
    if (!canToggle || room.identityKey != _watchedKey || !context.mounted) return false;
    if (_followed == desired) return true;
    final generation = _generation;
    final cancel = desired ? null : Completer<void>();
    _cancelConfirm = cancel;
    _busy = true;
    onPauseTimeout?.call();
    notifyListeners();

    Future<bool> mutate() async {
      try {
        if (!_current(generation) || !context.mounted) return false;
        final changed = desired
            ? await followRoom(_store, room)
            : await tvUnfollowRoom(
                context,
                store: _store,
                room: room,
                cancel: cancel?.future,
                stillCurrent: () => _current(generation) && _loaded && _followed && identical(cancel, _cancelConfirm),
              );
        if (changed && _current(generation)) _followed = desired;
        return changed;
      } on Object catch (error, stack) {
        _logError(error, stack);
        return false;
      } finally {
        _cancelConfirm = null;
        _busy = false;
        if (!_disposed) notifyListeners();
        if (_current(generation) && context.mounted) onResumeTimeout?.call();
      }
    }

    if (desired || !asyncConfirm) return await mutate();
    unawaited(mutate());
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _stopWatching();
    super.dispose();
  }
}

/// Builds the TV room's [RemotePlaybackTarget] with follow readiness/state and
/// the `'follow'` command layered over [playbackRemoteTarget].
RemotePlaybackTarget buildTvRoomRemoteTarget({
  required bool Function() available,
  required LiveRoom? Function() room,
  required PlaybackSession? Function() session,
  required Future<void> Function() refresh,
  required Future<void> Function(double) volume,
  required Future<bool> Function(String key) onKey,
  required Future<bool> Function() onToggleDanmaku,
  required TvRoomFollowCoordinator follow,
  required Future<bool> Function({required bool desired, required bool asyncConfirm}) onSetFollow,
}) {
  final base = playbackRemoteTarget(
    available: available,
    room: room,
    session: session,
    refresh: refresh,
    volume: volume,
    navigation: {
      for (final key in ['previous', 'next', 'up', 'down', 'left', 'right', 'ok', 'back']) key: () => onKey(key),
      'danmaku': onToggleDanmaku,
    },
  );
  return RemotePlaybackTarget(
    // Returning to the same room must not revive an earlier visit's commands.
    scope: () => '${base.scope!()}:${follow._generation}',
    suspend: base.suspend,
    available: base.available,
    snapshot: () {
      final state = base.snapshot();
      final commands = state['commands']! as List<String>;
      return {
        ...state,
        'commands': [...commands, 'follow'],
        'followed': follow.followed,
        'followReady': follow.canToggle && room()?.identityKey == follow._watchedKey,
      };
    },
    execute: (command, value) async {
      if (command != 'follow') return await base.execute(command, value);
      if (!base.available() || !follow.canToggle || room()?.identityKey != follow._watchedKey) return false;
      // The existing numeric command field carries the button's intent. Never
      // invert a potentially newer membership snapshot on the receiver.
      if (value != 0 && value != 1) return false;
      return await onSetFollow(desired: value == 1, asyncConfirm: true);
    },
  );
}

/// Dispatches a LAN remote key while a TV room overlay is open.
///
/// Delegates through [PlaybackRemote.applicationTarget] when available so app
/// key synthesis applies; otherwise falls back to direct focus activation and
/// directional traversal.
Future<bool> dispatchTvOverlayRemoteKey(PlaybackRemote? remote, String key) async {
  final appTarget = remote?.applicationTarget;
  if (appTarget != null) return appTarget.available() && await appTarget.execute(key, null);
  final focus = FocusManager.instance.primaryFocus;
  if (key == 'ok') {
    if (focus == null) return false;
    if (TvFocusable.activateFocused(focus)) return true;
    final focusContext = focus.context;
    if (focusContext == null || !focusContext.mounted) return false;
    Actions.maybeInvoke(focusContext, const ActivateIntent());
    return true;
  }
  final direction = switch (key) {
    'up' => TraversalDirection.up,
    'down' => TraversalDirection.down,
    'left' => TraversalDirection.left,
    'right' => TraversalDirection.right,
    _ => null,
  };
  return direction != null && (focus?.focusInDirection(direction) ?? false);
}
