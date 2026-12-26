import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// Suspension physics mode for `showLiveFluidSheet`.
enum LiveSheetPhysicsMode {
  /// Free-stop parking in `24%..94%` plus magnetic snap near `34% / 58% / 90%`.
  hybridAB('hybrid', '无级+三档磁吸'),

  /// Pure free-stop suspension anywhere inside the safe range.
  freeStop('free', '无级自由悬停'),

  /// Snaps strictly to the nearest golden detent (`34% / 58% / 90%`).
  snapThree('snap3', '三档磁吸悬停');

  new(this.id, this.label);

  /// Persisted storage identifier.
  final String id;

  /// Human-readable label.
  final String label;

  /// Parses [raw] into a [LiveSheetPhysicsMode], defaulting to [hybridAB].
  static LiveSheetPhysicsMode fromId(String? raw) =>
      values.firstWhere((m) => m.id == raw, orElse: () => LiveSheetPhysicsMode.hybridAB);
}

/// Global motion governor gear for PureLive's pillar springs and sheets.
enum LiveMotionProfile {
  /// Default velocity-inheriting damped springs tuned for 120Hz fluidity.
  spring('spring', '灵动弹簧'),

  /// High-stiffness short-stroke motion for ultra-fast high-Hz use.
  crisp('crisp', '极速跟手'),

  /// Zero-delay instant transitions honoring reduced-motion accessibility.
  instant('instant', '零延迟瞬切');

  new(this.id, this.label);

  /// Persisted storage identifier.
  final String id;

  /// Human-readable label.
  final String label;

  /// Whether animations settle immediately with zero duration.
  bool get isInstant => this == LiveMotionProfile.instant;

  /// Stiffness multiplier applied to canonical springs.
  double get stiffnessScale => switch (this) {
    LiveMotionProfile.spring => 1,
    LiveMotionProfile.crisp => 1.9,
    LiveMotionProfile.instant => 100,
  };

  /// Sheet entrance duration.
  Duration get sheetEnterDuration => switch (this) {
    LiveMotionProfile.spring => const Duration(milliseconds: 215),
    LiveMotionProfile.crisp => const Duration(milliseconds: 125),
    LiveMotionProfile.instant => Duration.zero,
  };

  /// Sheet exit duration.
  Duration get sheetExitDuration => switch (this) {
    LiveMotionProfile.spring => const Duration(milliseconds: 160),
    LiveMotionProfile.crisp => const Duration(milliseconds: 92),
    LiveMotionProfile.instant => Duration.zero,
  };

  /// Popover entrance duration.
  Duration get popoverDuration => switch (this) {
    LiveMotionProfile.spring => const Duration(milliseconds: 165),
    LiveMotionProfile.crisp => const Duration(milliseconds: 105),
    LiveMotionProfile.instant => Duration.zero,
  };

  /// Parses [raw] into a [LiveMotionProfile], defaulting to [spring].
  static LiveMotionProfile fromId(String? raw) =>
      values.firstWhere((p) => p.id == raw, orElse: () => LiveMotionProfile.spring);
}

/// Inherited configuration governing PureLive's interaction pillars.
class LivePillarConfig extends InheritedWidget {
  /// Provides pillar motion, sheet physics, scrim, and haptic defaults to [child].
  const new({
    required super.child,
    this.motionProfile = LiveMotionProfile.spring,
    this.sheetMode = LiveSheetPhysicsMode.hybridAB,
    this.clearHalfScrim = true,
    this.hapticsEnabled = true,
    this.leftHandArc = false,
    super.key,
  });

  /// Active spring and transition speed profile.
  final LiveMotionProfile motionProfile;

  /// Fluid sheet suspension physics mode.
  final LiveSheetPhysicsMode sheetMode;

  /// Whether half-screen (`<= 60%`) fluid sheets keep backdrop alpha at `0`.
  final bool clearHalfScrim;

  /// Whether semantic micro-haptics are active.
  final bool hapticsEnabled;

  /// Whether bottom action docks mirror for left-handed thumb reach.
  final bool leftHandArc;

  /// Returns the enclosing [LivePillarConfig], if any.
  static LivePillarConfig? maybeOf(BuildContext context) {
    if (!context.mounted) return null;
    return context.dependOnInheritedWidgetOfExactType<LivePillarConfig>();
  }

  /// Resolves the effective [LiveMotionProfile], honoring reduced-motion.
  static LiveMotionProfile motionProfileOf(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return LiveMotionProfile.instant;
    return maybeOf(context)?.motionProfile ?? LiveMotionProfile.spring;
  }

  /// Resolves the active [LiveSheetPhysicsMode].
  static LiveSheetPhysicsMode sheetModeOf(BuildContext context) =>
      maybeOf(context)?.sheetMode ?? LiveSheetPhysicsMode.hybridAB;

  /// Resolves whether half-screen sheets omit backdrop dimming.
  static bool clearHalfScrimOf(BuildContext context) => maybeOf(context)?.clearHalfScrim ?? true;

  /// Resolves whether micro-haptics are enabled.
  static bool hapticsOf(BuildContext context) => maybeOf(context)?.hapticsEnabled ?? true;

  /// Resolves whether thumb-arc controls mirror for left-handed operation.
  static bool leftHandArcOf(BuildContext context) => maybeOf(context)?.leftHandArc ?? false;

  @override
  bool updateShouldNotify(LivePillarConfig oldWidget) =>
      motionProfile != oldWidget.motionProfile ||
      sheetMode != oldWidget.sheetMode ||
      clearHalfScrim != oldWidget.clearHalfScrim ||
      hapticsEnabled != oldWidget.hapticsEnabled ||
      leftHandArc != oldWidget.leftHandArc;
}

/// Semantic category for second-order damped springs.
enum LiveSpringKind {
  /// Spatial sliding indicators and detent settling.
  spatial,

  /// Ultra-crisp tactile presses, pills, and micro-popovers.
  snappy,

  /// Critically damped (`ratio = 1.0`) for opacity and elevation without overshoot.
  effects,

  /// Smooth container and sub-tray height morphing.
  morph,
}

/// Factory for PureLive's velocity-inheriting damped spring simulations.
abstract final class LiveSpringTokens {
  /// Resolves a [SpringDescription] scaled by [profile].
  static SpringDescription resolve(LiveSpringKind kind, LiveMotionProfile profile) {
    final scale = profile.stiffnessScale;
    return switch (kind) {
      LiveSpringKind.spatial => SpringDescription.withDampingRatio(mass: 1, stiffness: 430 * scale, ratio: 0.88),
      LiveSpringKind.snappy => SpringDescription.withDampingRatio(mass: 1, stiffness: 590 * scale, ratio: 0.92),
      LiveSpringKind.effects => SpringDescription.withDampingRatio(mass: 1, stiffness: 540 * scale),
      LiveSpringKind.morph => SpringDescription.withDampingRatio(mass: 1, stiffness: 395 * scale, ratio: 0.90),
    };
  }

  /// Creates a [SpringSimulation] carrying [initialVelocity] from [start] to [end].
  static SpringSimulation simulation({
    required LiveSpringKind kind,
    required LiveMotionProfile profile,
    required double start,
    required double end,
    double initialVelocity = 0,
  }) => SpringSimulation(
    resolve(kind, profile),
    start,
    end,
    initialVelocity,
    tolerance: const Tolerance(distance: 0.0008, velocity: 0.004),
  );
}

/// Symmetric spring-sampled curve evaluating identically on enter and exit.
class LiveSymmetricSpringCurve extends Curve {
  /// Builds a normalized symmetric spring curve for [kind] over [duration].
  new({this.kind = LiveSpringKind.effects, this.duration = const Duration(milliseconds: 220)})
    : _sim = SpringSimulation(LiveSpringTokens.resolve(kind, LiveMotionProfile.spring), 0, 1, 0) {
    final end = _sim.x(_seconds);
    _norm = end > 0 ? end : 1;
  }

  /// Semantic spring preset.
  final LiveSpringKind kind;

  /// Reference duration sampled by the curve.
  final Duration duration;

  final SpringSimulation _sim;
  late final double _norm;

  double get _seconds => duration.inMicroseconds / Duration.microsecondsPerSecond;

  @override
  double transformInternal(double t) => (_sim.x(t * _seconds) / _norm).clamp(0, 1);

  @override
  Curve get flipped => this;
}

/// Interruptible velocity-inheriting damped spring controller wrapping an
/// unbounded [AnimationController].
class LiveSpringController {
  /// Creates a spring controller initialized at [initialValue].
  new({required TickerProvider vsync, double initialValue = 0})
    : _controller = AnimationController.unbounded(vsync: vsync, value: initialValue),
      _target = initialValue;

  final AnimationController _controller;
  double _target;

  /// Underlying listenable animation.
  Animation<double> get animation => _controller;

  /// Current scalar position `x(t)`.
  double get value => _controller.value;

  /// Current instantaneous velocity `v(t)` in units per second.
  double get velocity => _controller.velocity;

  /// Most recent target value.
  double get target => _target;

  /// Whether a spring simulation is currently running.
  bool get isAnimating => _controller.isAnimating;

  /// Registers [listener] for spring value updates.
  void addListener(VoidCallback listener) => _controller.addListener(listener);

  /// Unregisters [listener].
  void removeListener(VoidCallback listener) => _controller.removeListener(listener);

  /// Immediately stops motion and sets position to [value].
  void jumpTo(double value) {
    _target = value;
    _controller
      ..stop()
      ..value = value;
  }

  /// Halts the active simulation at its current position.
  void stop() => _controller.stop();

  /// Retargets smoothly to [target], preserving current velocity `v(t)`.
  void animateTo(
    double target, {
    LiveSpringKind kind = LiveSpringKind.spatial,
    LiveMotionProfile profile = LiveMotionProfile.spring,
    double? initialVelocity,
    bool additiveVelocity = false,
  }) {
    _target = target;
    final currentVelocity = _controller.isAnimating ? _controller.velocity : 0.0;
    final startVelocity = initialVelocity == null
        ? currentVelocity
        : (additiveVelocity ? currentVelocity + initialVelocity : initialVelocity);
    if (profile.isInstant || ((_controller.value - target).abs() < 0.0005 && startVelocity.abs() < 0.01)) {
      jumpTo(target);
      return;
    }
    _controller
        .animateWith(
          LiveSpringTokens.simulation(
            kind: kind,
            profile: profile,
            start: _controller.value,
            end: target,
            initialVelocity: startVelocity,
          ),
        )
        .ignore();
  }

  /// Releases the underlying [AnimationController].
  void dispose() => _controller.dispose();
}

/// Reactive widget driving any scalar `double` with velocity-inheriting springs.
class LiveSpringValueBuilder extends StatefulWidget {
  /// Creates a spring builder converging toward [target].
  const new({required this.target, required this.builder, this.kind = LiveSpringKind.spatial, this.child, super.key});

  /// Target scalar value.
  final double target;

  /// Spring preset governing stiffness and damping ratio.
  final LiveSpringKind kind;

  /// Optional static subtree passed through to [builder].
  final Widget? child;

  /// Builder receiving `(context, value, velocity, child)` on each spring tick.
  final Widget Function(BuildContext context, double value, double velocity, Widget? child) builder;

  @override
  State<LiveSpringValueBuilder> createState() => _LiveSpringValueBuilderState();
}

class _LiveSpringValueBuilderState extends State<LiveSpringValueBuilder> with SingleTickerProviderStateMixin {
  late final LiveSpringController _spring = LiveSpringController(vsync: this, initialValue: widget.target);

  @override
  void didUpdateWidget(LiveSpringValueBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.target - _spring.target).abs() > 0.0005) {
      _spring.animateTo(widget.target, kind: widget.kind, profile: LivePillarConfig.motionProfileOf(context));
    }
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _spring.animation,
    child: widget.child,
    builder: (ctx, child) => widget.builder(ctx, _spring.value, _spring.velocity, child),
  );
}
