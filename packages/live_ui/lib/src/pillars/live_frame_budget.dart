import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// 120Hz frame budget in microseconds (`8.333 ms`).
const int kLive120HzBudgetMicros = 8333;

/// Default room-entry quiet window duration (`220 ms`).
const Duration kLiveRoomQuietWindow = Duration(milliseconds: 220);

/// Immutable telemetry snapshot of recent Flutter UI & GPU raster frame timings.
@immutable
final class LiveFrameSnapshot {
  /// Creates a frame-timing snapshot.
  const new({
    required this.sampleCount,
    required this.uiP50Ms,
    required this.uiP95Ms,
    required this.gpuP50Ms,
    required this.gpuP95Ms,
    required this.pass120HzPct,
  });

  /// Empty baseline before any frames are recorded.
  static const LiveFrameSnapshot empty = LiveFrameSnapshot(
    sampleCount: 0,
    uiP50Ms: 0,
    uiP95Ms: 0,
    gpuP50Ms: 0,
    gpuP95Ms: 0,
    pass120HzPct: 100,
  );

  /// Target 120Hz per-frame ceiling in milliseconds (`8.33 ms`).
  static const double budget120HzMs = 8.33;

  /// Number of recent frames inside the ring buffer.
  final int sampleCount;

  /// Median UI build duration in milliseconds.
  final double uiP50Ms;

  /// 95th-percentile UI build duration in milliseconds.
  final double uiP95Ms;

  /// Median GPU raster duration in milliseconds.
  final double gpuP50Ms;

  /// 95th-percentile GPU raster duration in milliseconds.
  final double gpuP95Ms;

  /// Percentage of frames where BOTH UI and GPU stayed `<= 8.33 ms`.
  final double pass120HzPct;

  /// True when every recorded percentile meets the 120Hz `8.33 ms` ceiling.
  bool get meets120HzBudget => sampleCount == 0 || (uiP95Ms <= budget120HzMs && gpuP95Ms <= budget120HzMs);
}

/// Room-entry `0–220 ms` transition quiet gate and covered-shell freeze coordinator.
abstract final class LiveTransitionQuietGate {
  static final ValueNotifier<int> _flightDepth = ValueNotifier<int>(0);
  static final ValueNotifier<int> _coveredRouteDepth = ValueNotifier<int>(0);
  static final ValueNotifier<int> _quietTokens = ValueNotifier<int>(0);
  static final ValueNotifier<int> _freezeRevision = ValueNotifier<int>(0);

  /// Observable count of active in-flight route transitions.
  static ValueNotifier<int> get flightDepthListenable => _flightDepth;

  /// Observable count of settled full-screen routes covering the base shell.
  static ValueNotifier<int> get coveredRouteListenable => _coveredRouteDepth;

  /// Observable count of active room-entry `0–220 ms` quiet windows.
  static ValueNotifier<int> get quietWindowListenable => _quietTokens;

  /// Increments whenever [isShellFrozen] flips state.
  static ValueNotifier<int> get shellFreezeListenable => _freezeRevision;

  /// True while any route transition is animating.
  static bool get isTransitionInFlight => _flightDepth.value > 0;

  /// True while a full-screen route covers the base shell.
  static bool get isCoveredBySettledRoute => _coveredRouteDepth.value > 0;

  /// True while a room-entry `0–220 ms` quiet gate is active.
  static bool get isQuietWindowActive => _quietTokens.value > 0;

  /// True whenever background list rebuilds should coalesce until quiet.
  static bool get isShellFrozen => _flightDepth.value > 0 || _coveredRouteDepth.value > 0 || _quietTokens.value > 0;

  static void _bumpFreeze(bool wasFrozen) {
    if (wasFrozen != isShellFrozen) _freezeRevision.value = _freezeRevision.value + 1;
  }

  /// Marks a route transition as in-flight.
  static void beginFlight() {
    final wasFrozen = isShellFrozen;
    _flightDepth.value = _flightDepth.value + 1;
    _bumpFreeze(wasFrozen);
  }

  /// Marks a route transition as settled.
  static void endFlight() {
    final wasFrozen = isShellFrozen;
    _flightDepth.value = (_flightDepth.value - 1).clamp(0, 999);
    _bumpFreeze(wasFrozen);
  }

  /// Marks the base shell as covered by a settled route.
  static void beginCoveredRoute() {
    final wasFrozen = isShellFrozen;
    _coveredRouteDepth.value = _coveredRouteDepth.value + 1;
    _bumpFreeze(wasFrozen);
  }

  /// Marks the covering route as popped.
  static void endCoveredRoute() {
    final wasFrozen = isShellFrozen;
    _coveredRouteDepth.value = (_coveredRouteDepth.value - 1).clamp(0, 999);
    _bumpFreeze(wasFrozen);
  }

  /// Opens a `0–220 ms` room-entry quiet window and returns a cancellation handle.
  static VoidCallback beginQuietWindow({Duration duration = kLiveRoomQuietWindow}) {
    final wasFrozen = isShellFrozen;
    _quietTokens.value = _quietTokens.value + 1;
    _bumpFreeze(wasFrozen);
    var released = false;
    Timer? timer;

    void release() {
      if (released) return;
      released = true;
      timer?.cancel();
      timer = null;
      final before = isShellFrozen;
      _quietTokens.value = (_quietTokens.value - 1).clamp(0, 999);
      _bumpFreeze(before);
    }

    if (duration <= Duration.zero) {
      release();
    } else {
      timer = Timer(duration, release);
    }
    return release;
  }

  /// Resets all quiet-gate counters for isolated tests.
  static void reset() {
    _flightDepth.value = 0;
    _coveredRouteDepth.value = 0;
    _quietTokens.value = 0;
  }

  /// Defers [action] until [context]'s enclosing [ModalRoute] finishes animating.
  static VoidCallback whenSettled(
    BuildContext context,
    VoidCallback action, {
    Duration fallbackTimeout = const Duration(milliseconds: 360),
  }) {
    var cancelled = false;
    var fired = false;
    Timer? safetyTimer;
    Animation<double>? anim;
    AnimationStatusListener? statusListener;

    void cleanup() {
      safetyTimer?.cancel();
      safetyTimer = null;
      if (anim != null && statusListener != null) anim.removeStatusListener(statusListener!);
      statusListener = null;
    }

    void firePostFrame() {
      if (cancelled || fired) return;
      fired = true;
      cleanup();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!cancelled) action();
      });
    }

    anim = ModalRoute.of(context)?.animation;
    if (anim == null ||
        anim.isCompleted ||
        anim.status == AnimationStatus.completed ||
        anim.status == AnimationStatus.dismissed ||
        anim.value >= 0.999) {
      firePostFrame();
      return () {
        cancelled = true;
        cleanup();
      };
    }

    void listener(AnimationStatus status) {
      if (status == AnimationStatus.completed || status == AnimationStatus.dismissed) firePostFrame();
    }

    statusListener = listener;
    anim.addStatusListener(listener);
    safetyTimer = Timer(fallbackTimeout, firePostFrame);
    return () {
      cancelled = true;
      cleanup();
    };
  }
}

/// Passive 120Hz UI/GPU frame-timing collector subscribing to
/// `SchedulerBinding.instance.addTimingsCallback`.
abstract final class LiveFrameTelemetry {
  static bool _attached = false;
  static const int _maxSamples = 120;
  static final List<int> _uiMicros = [];
  static final List<int> _rasterMicros = [];
  static final ValueNotifier<int> _revision = ValueNotifier<int>(0);

  /// Whether the scheduler timings callback is attached.
  static bool get isAttached => _attached;

  /// Revision counter bumped when new frame timings are sampled.
  static ValueNotifier<int> get revisionListenable => _revision;

  /// Attaches once to `SchedulerBinding.instance.addTimingsCallback`.
  static void ensureAttached() {
    if (_attached) return;
    _attached = true;
    try {
      SchedulerBinding.instance.addTimingsCallback(recordTimings);
    } on Object {
      _attached = false;
    }
  }

  /// Detaches the scheduler callback.
  static void detach() {
    if (!_attached) return;
    _attached = false;
    try {
      SchedulerBinding.instance.removeTimingsCallback(recordTimings);
    } on Object {
      // Ignore if binding is already torn down.
    }
  }

  /// Clears all recorded frame samples.
  static void reset() {
    _uiMicros.clear();
    _rasterMicros.clear();
    _revision.value = _revision.value + 1;
  }

  /// Records raw [FrameTiming] batches emitted by Flutter's engine.
  static void recordTimings(List<FrameTiming> timings) {
    if (timings.isEmpty) return;
    for (final timing in timings) {
      _push(timing.buildDuration.inMicroseconds, timing.rasterDuration.inMicroseconds);
    }
    _revision.value = _revision.value + 1;
  }

  /// Records a single UI/GPU frame sample in microseconds.
  static void recordSample({required int uiMicros, required int rasterMicros}) {
    _push(uiMicros, rasterMicros);
    _revision.value = _revision.value + 1;
  }

  static void _push(int uiMicros, int rasterMicros) {
    _uiMicros.add(uiMicros < 0 ? 0 : uiMicros);
    _rasterMicros.add(rasterMicros < 0 ? 0 : rasterMicros);
    if (_uiMicros.length > _maxSamples) _uiMicros.removeAt(0);
    if (_rasterMicros.length > _maxSamples) _rasterMicros.removeAt(0);
  }

  /// Computes UI/GPU P50, P95, and `<= 8.33 ms` 120Hz pass rate over recorded frames.
  static LiveFrameSnapshot snapshot() {
    if (_uiMicros.isEmpty) return LiveFrameSnapshot.empty;
    final uiSorted = List<int>.from(_uiMicros)..sort();
    final gpuSorted = List<int>.from(_rasterMicros)..sort();
    double percentile(List<int> sorted, double q) =>
        sorted[(sorted.length * q).floor().clamp(0, sorted.length - 1)] / 1000.0;
    var within120Hz = 0;
    for (var i = 0; i < _uiMicros.length; i++) {
      if (_uiMicros[i] <= kLive120HzBudgetMicros && _rasterMicros[i] <= kLive120HzBudgetMicros) within120Hz++;
    }
    return LiveFrameSnapshot(
      sampleCount: _uiMicros.length,
      uiP50Ms: percentile(uiSorted, 0.50),
      uiP95Ms: percentile(uiSorted, 0.95),
      gpuP50Ms: percentile(gpuSorted, 0.50),
      gpuP95Ms: percentile(gpuSorted, 0.95),
      pass120HzPct: within120Hz * 100.0 / _uiMicros.length,
    );
  }
}

/// GPU display-list isolation boundary for high-refresh route transitions.
class LiveRasterIsolation extends StatelessWidget {
  /// Isolates [child] inside a dedicated [RepaintBoundary].
  const new({required this.child, super.key});

  /// Subtree to raster-isolate.
  final Widget child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: child);
}

/// Keeps the base shell warm in VRAM while disabling tickers and hit-testing
/// when covered by a full-screen route.
class LiveShellDormancyScope extends StatelessWidget {
  /// Wraps [child] in VRAM-preserving dormancy bound to [LiveTransitionQuietGate].
  const new({required this.child, super.key});

  /// Underlying shell widget tree.
  final Widget child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ValueListenableBuilder<int>(
      valueListenable: LiveTransitionQuietGate.coveredRouteListenable,
      builder: (ctx, covered, cached) {
        final sleeping = covered > 0;
        return IgnorePointer(
          ignoring: sleeping,
          child: TickerMode(enabled: !sleeping, child: cached!),
        );
      },
      child: child,
    ),
  );
}

/// Touch-down prewarm wrapper that fires [onPrewarm] on `onPointerDown` without
/// intercepting taps, long-presses, or scroll gestures.
class LivePointerPrewarm extends StatefulWidget {
  /// Wraps [child] and invokes [onPrewarm] when a pointer touches down.
  const new({
    required this.child,
    required this.onPrewarm,
    this.cooldown = const Duration(milliseconds: 600),
    this.enabled = true,
    super.key,
  });

  /// Wrapped interactive card or tile.
  final Widget child;

  /// Silent prewarm callback triggered at `onPointerDown`.
  final VoidCallback onPrewarm;

  /// Minimum interval between consecutive prewarm callbacks on the same card.
  final Duration cooldown;

  /// Disables prewarming when false.
  final bool enabled;

  @override
  State<LivePointerPrewarm> createState() => _LivePointerPrewarmState();
}

class _LivePointerPrewarmState extends State<LivePointerPrewarm> {
  DateTime? _lastTrigger;

  void _handlePointerDown(PointerDownEvent event) {
    if (!widget.enabled) return;
    final now = DateTime.now();
    if (_lastTrigger != null && now.difference(_lastTrigger!) < widget.cooldown) return;
    _lastTrigger = now;
    widget.onPrewarm();
  }

  @override
  Widget build(BuildContext context) =>
      Listener(behavior: HitTestBehavior.translucent, onPointerDown: _handlePointerDown, child: widget.child);
}
