import 'package:flutter/animation.dart';

/// Named Flutter [Cubic] curves for non-spring fades, scrims and decels.
/// Uses Flutter's native [Cubic] solver directly (no custom Cardano solver).
abstract final class Curves64 {
  /// Apple CoreAnimation default ease-in-out standard curve.
  static const Cubic appleStandard = Cubic(0.25, 0.1, 0.25, 1.0);

  /// Emphasized decelerate curve for panels, sheets and expanding elements.
  static const Cubic emphasizedDecel = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Fast-in, smooth-settle curve for backdrop scrims and overlay fades.
  static const Cubic scrimFade = Cubic(0.2, 0.0, 0.0, 1.0);
}

/// Motion rhythm profile (NF-Motion / NF-Spring).
enum MotionProfile64 {
  spring('spring', '灵动弹簧', '二阶阻尼速度继承过渡'),
  crisp('crisp', '利落轻快', '更高刚度，快速落位'),
  ink('ink', '瞬切无动画', '0ms 零过渡，适合低配或偏好零动画');

  const MotionProfile64(this.key, this.label, this.description);
  final String key;
  final String label;
  final String description;

  static MotionProfile64 parse(Object? raw) => switch (raw) {
    'crisp' => MotionProfile64.crisp,
    'ink' => MotionProfile64.ink,
    _ => MotionProfile64.spring,
  };
}

/// NF-Spring exact second-order Hooke damping parameters (mass = 1.0).
abstract final class MotionTokens64 {
  static final SpringDescription spatial =
      SpringDescription.withDampingRatio(mass: 1.0, stiffness: 430, ratio: 0.88);

  static final SpringDescription snappy =
      SpringDescription.withDampingRatio(mass: 1.0, stiffness: 590, ratio: 0.92);

  static final SpringDescription effects =
      SpringDescription.withDampingRatio(mass: 1.0, stiffness: 540, ratio: 1.00);

  static final SpringDescription morph =
      SpringDescription.withDampingRatio(mass: 1.0, stiffness: 395, ratio: 0.90);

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

  /// Returns a [SpringDescription] when motion is permitted, or `null` when
  /// [profile] is [MotionProfile64.ink], [reducedMotion] is true, ticker is
  /// inactive, or the app is not active (caller must snap immediately).
  static SpringDescription? maybeSpringFor(
    MotionProfile64 profile, {
    bool reducedMotion = false,
    bool tickerEnabled = true,
    bool appActive = true,
    SpringDescription? springOverride,
  }) {
    if (!shouldAnimate(
      profile: profile,
      reducedMotion: reducedMotion,
      tickerEnabled: tickerEnabled,
      appActive: appActive,
    )) {
      return null;
    }
    if (springOverride != null) return springOverride;
    return profile == MotionProfile64.crisp ? snappy : spatial;
  }

  /// Legacy non-null spring lookup for callers that already gate on
  /// [shouldAnimate] / [MotionProfile64.ink]. Prefer [maybeSpringFor].
  static SpringDescription springFor(MotionProfile64 profile) =>
      profile == MotionProfile64.crisp ? snappy : spatial;

  static Duration menuDuration(
    MotionProfile64 profile,
    bool reducedMotion, {
    bool tickerEnabled = true,
    bool appActive = true,
  }) {
    if (!shouldAnimate(
      profile: profile,
      reducedMotion: reducedMotion,
      tickerEnabled: tickerEnabled,
      appActive: appActive,
    )) {
      return Duration.zero;
    }
    return profile == MotionProfile64.crisp
        ? const Duration(milliseconds: 95)
        : const Duration(milliseconds: 145);
  }

  static Duration panelDuration(
    MotionProfile64 profile,
    bool reducedMotion, {
    bool tickerEnabled = true,
    bool appActive = true,
  }) {
    if (!shouldAnimate(
      profile: profile,
      reducedMotion: reducedMotion,
      tickerEnabled: tickerEnabled,
      appActive: appActive,
    )) {
      return Duration.zero;
    }
    return profile == MotionProfile64.crisp
        ? const Duration(milliseconds: 145)
        : const Duration(milliseconds: 215);
  }
}
