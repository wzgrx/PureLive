import 'package:flutter/physics.dart';

import 'motion_64.dart';

enum MotionSnapReason64 {
  none,
  inkProfile,
  reducedMotion,
  tickerDisabled,
  appInactive,
}

final class MotionPolicy64 {
  const MotionPolicy64({
    required this.profile,
    this.reducedMotion = false,
    this.tickerEnabled = true,
    this.appActive = true,
  });

  final MotionProfile64 profile;
  final bool reducedMotion;
  final bool tickerEnabled;
  final bool appActive;

  static bool shouldAnimate({
    required MotionProfile64 profile,
    bool reducedMotion = false,
    bool tickerEnabled = true,
    bool appActive = true,
  }) =>
      profile != MotionProfile64.ink &&
      !reducedMotion &&
      tickerEnabled &&
      appActive;

  bool get animates => shouldAnimate(
    profile: profile,
    reducedMotion: reducedMotion,
    tickerEnabled: tickerEnabled,
    appActive: appActive,
  );

  bool get snaps => !animates;

  MotionSnapReason64 get snapReason {
    if (profile == MotionProfile64.ink) return MotionSnapReason64.inkProfile;
    if (reducedMotion) return MotionSnapReason64.reducedMotion;
    if (!tickerEnabled) return MotionSnapReason64.tickerDisabled;
    if (!appActive) return MotionSnapReason64.appInactive;
    return MotionSnapReason64.none;
  }

  Duration resolveDuration(Duration springDuration, {Duration? crispDuration}) {
    if (snaps) return Duration.zero;
    if (profile == MotionProfile64.crisp) {
      return crispDuration ??
          Duration(milliseconds: (springDuration.inMilliseconds * 0.67).round());
    }
    return springDuration;
  }

  Duration menuDuration() => resolveDuration(
    const Duration(milliseconds: 145),
    crispDuration: const Duration(milliseconds: 95),
  );

  Duration panelDuration() => resolveDuration(
    const Duration(milliseconds: 215),
    crispDuration: const Duration(milliseconds: 145),
  );

  SpringDescription? resolveSpring({
    SpringDescription? spatial,
    SpringDescription? snappy,
  }) => MotionTokens64.maybeSpringFor(
    profile,
    reducedMotion: reducedMotion,
    tickerEnabled: tickerEnabled,
    appActive: appActive,
    springOverride: profile == MotionProfile64.crisp ? snappy : spatial,
  );

  MotionPolicy64 copyWith({
    MotionProfile64? profile,
    bool? reducedMotion,
    bool? tickerEnabled,
    bool? appActive,
  }) => MotionPolicy64(
    profile: profile ?? this.profile,
    reducedMotion: reducedMotion ?? this.reducedMotion,
    tickerEnabled: tickerEnabled ?? this.tickerEnabled,
    appActive: appActive ?? this.appActive,
  );

  @override
  bool operator ==(Object other) =>
      other is MotionPolicy64 &&
      profile == other.profile &&
      reducedMotion == other.reducedMotion &&
      tickerEnabled == other.tickerEnabled &&
      appActive == other.appActive;

  @override
  int get hashCode =>
      Object.hash(profile, reducedMotion, tickerEnabled, appActive);
}

final class MotionTransitionPlan64<T> {
  const MotionTransitionPlan64({
    required this.from,
    required this.to,
    required this.shouldAnimate,
    required this.shouldCancelActive,
    required this.duration,
    required this.spring,
    required this.generation,
  });

  final T from;
  final T to;
  final bool shouldAnimate;
  final bool shouldCancelActive;
  final Duration duration;
  final SpringDescription? spring;
  final int generation;
}

final class MotionResumeGate64<T> {
  MotionResumeGate64({required T value, required MotionPolicy64 policy})
    : _value = value,
      _policy = policy;

  T _value;
  MotionPolicy64 _policy;
  int _generation = 0;

  T get value => _value;
  MotionPolicy64 get policy => _policy;
  int get generation => _generation;

  bool isCurrentGeneration(int token) => token == generation;

  MotionTransitionPlan64<T> setTarget(
    T nextValue,
    MotionPolicy64 nextPolicy, {
    Duration springDuration = const Duration(milliseconds: 220),
    Duration? crispDuration,
  }) {
    if (nextPolicy.snaps) {
      _value = nextValue;
      return setPolicy(nextPolicy);
    }
    if (nextValue == value) return setPolicy(nextPolicy);

    final previous = value;
    _value = nextValue;
    _policy = nextPolicy;
    _generation++;
    return MotionTransitionPlan64(
      from: previous,
      to: nextValue,
      shouldAnimate: true,
      shouldCancelActive: false,
      duration: policy.resolveDuration(
        springDuration,
        crispDuration: crispDuration,
      ),
      spring: policy.resolveSpring(),
      generation: generation,
    );
  }

  /// A policy change can cancel motion, but only a new target can start it.
  MotionTransitionPlan64<T> setPolicy(MotionPolicy64 nextPolicy) {
    _policy = nextPolicy;
    final cancel = nextPolicy.snaps;
    if (cancel) _generation++;
    return MotionTransitionPlan64(
      from: value,
      to: value,
      shouldAnimate: false,
      shouldCancelActive: cancel,
      duration: Duration.zero,
      spring: null,
      generation: generation,
    );
  }
}
