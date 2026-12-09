import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Tracks whether any visible Android native `SurfaceView` underlay is
/// currently mounted in the Flutter widget tree.
///
/// While [active] is `true`, full-screen app chrome behind the player (such as
/// `TvAppFrame` background layers and `TvLivePlayPage`'s `Scaffold`) should
/// stay transparent so the hardware video plane behind `FlutterSurfaceView`
/// remains visible.
abstract final class AndroidSurfaceViewOverlay {
  static final ValueNotifier<bool> _active = ValueNotifier<bool>(false);
  static int _count = 0;
  static bool _syncScheduled = false;

  /// Whether at least one visible native `SurfaceView` video slot is mounted.
  static ValueListenable<bool> get active => _active;

  /// Marks one native `SurfaceView` video slot as visible.
  static void acquire() {
    _count++;
    _publish();
  }

  /// Releases one previously acquired native `SurfaceView` video slot.
  static void release() {
    if (_count > 0) _count--;
    _publish();
  }

  static SchedulerBinding? _maybeBinding() {
    try {
      return SchedulerBinding.instance;
    } on Object {
      return null;
    }
  }

  static void _publish() {
    final desired = _count > 0;
    if (_active.value == desired) return;
    final binding = _maybeBinding();
    // Never notify ancestor ValueListenableBuilders synchronously during a
    // build/layout/finalizeTree pass (e.g. didChangeDependencies / dispose):
    // doing so drops or throws on ancestor markNeedsBuild() and leaves the
    // route Scaffold opaque black until an unrelated setState occurs.
    if (binding == null ||
        binding.schedulerPhase == SchedulerPhase.idle ||
        binding.schedulerPhase == SchedulerPhase.postFrameCallbacks) {
      _active.value = desired;
      return;
    }
    if (_syncScheduled) return;
    _syncScheduled = true;
    binding.addPostFrameCallback((_) {
      _syncScheduled = false;
      final latest = _count > 0;
      if (_active.value != latest) {
        _active.value = latest;
      }
    });
  }
}
