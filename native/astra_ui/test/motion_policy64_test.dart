import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/src/design64/motion_64.dart';
import 'package:purelive_astra_ui/src/design64/motion_policy64.dart';

void main() {
  const spring = MotionPolicy64(profile: MotionProfile64.spring);
  const crisp = MotionPolicy64(profile: MotionProfile64.crisp);
  const duration = Duration(milliseconds: 220);

  test('all policy combinations share the same gate and reason priority', () {
    const flags = [false, true];
    for (final profile in MotionProfile64.values) {
      for (final reduced in flags) {
        for (final ticker in flags) {
          for (final active in flags) {
            final policy = MotionPolicy64(
              profile: profile,
              reducedMotion: reduced,
              tickerEnabled: ticker,
              appActive: active,
            );
            final reasons = [
              if (profile == MotionProfile64.ink) MotionSnapReason64.inkProfile,
              if (reduced) MotionSnapReason64.reducedMotion,
              if (!ticker) MotionSnapReason64.tickerDisabled,
              if (!active) MotionSnapReason64.appInactive,
            ];
            expect(
              MotionPolicy64.shouldAnimate(
                profile: profile,
                reducedMotion: reduced,
                tickerEnabled: ticker,
                appActive: active,
              ),
              reasons.isEmpty,
            );
            expect(policy.animates, reasons.isEmpty);
            expect(policy.snaps, reasons.isNotEmpty);
            expect(
              policy.snapReason,
              reasons.firstOrNull ?? MotionSnapReason64.none,
            );
            if (reasons.isNotEmpty) {
              expect(policy.resolveDuration(duration), Duration.zero);
              expect(policy.resolveSpring(), isNull);
              expect(policy.resolveSpring(spatial: MotionTokens64.morph), isNull);
            }
          }
        }
      }
    }
  });

  test('profiles select preset durations, springs and overrides', () {
    expect(spring.copyWith(profile: MotionProfile64.crisp), crisp);
    expect(crisp.copyWith().hashCode, crisp.hashCode);
    expect(spring.menuDuration().inMilliseconds, 145);
    expect(spring.panelDuration().inMilliseconds, 215);
    expect(crisp.menuDuration().inMilliseconds, 95);
    expect(crisp.panelDuration().inMilliseconds, 145);
    expect(spring.resolveDuration(duration), duration);
    expect(crisp.resolveDuration(duration).inMilliseconds, 147);
    expect(spring.resolveSpring(), same(MotionTokens64.spatial));
    expect(crisp.resolveSpring(), same(MotionTokens64.snappy));
    final override = MotionTokens64.effects;
    expect(spring.resolveSpring(spatial: override), same(override));
    expect(crisp.resolveSpring(snappy: override), same(override));
  });

  for (final paused in [
    spring.copyWith(appActive: false),
    spring.copyWith(tickerEnabled: false),
  ]) {
    test('resume after ${paused.snapReason} keeps only the latest target', () {
      final gate = MotionResumeGate64(value: 1, policy: spring);
      final active = gate.setTarget(2, spring);
      expect(active.shouldAnimate, isTrue);
      expect(active.duration, duration);
      expect(gate.isCurrentGeneration(active.generation), isTrue);
      final cancel = gate.setPolicy(paused);
      expect(cancel.shouldCancelActive, isTrue);
      expect(cancel.shouldAnimate, isFalse);
      expect(gate.isCurrentGeneration(active.generation), isFalse);
      for (final target in [3, 4]) {
        final token = gate.generation;
        final snap = gate.setTarget(target, paused);
        expect(snap.generation, token + 1);
        expect((snap.from, snap.to), (target, target));
        expect(snap.shouldCancelActive, isTrue);
        expect(snap.shouldAnimate, isFalse);
        expect(snap.duration, Duration.zero);
        expect(snap.spring, isNull);
        expect(gate.value, target);
      }
      final latest = gate.generation;
      final resume = gate.setPolicy(spring);
      expect(gate.policy, spring);
      expect((resume.from, resume.to), (4, 4));
      expect(resume.shouldAnimate, isFalse);
      expect(resume.shouldCancelActive, isFalse);
      expect(resume.duration, Duration.zero);
      expect(resume.spring, isNull);
      expect(gate.setTarget(4, spring).shouldAnimate, isFalse);
      expect(gate.isCurrentGeneration(latest), isTrue);
      const fast = Duration(milliseconds: 80);
      final next = gate.setTarget(5, crisp, crispDuration: fast);
      expect(next.generation, latest + 1);
      expect((next.from, next.to), (4, 5));
      expect(next.shouldAnimate, isTrue);
      expect(next.shouldCancelActive, isFalse);
      expect(next.duration, fast);
      expect(next.spring, same(MotionTokens64.snappy));
    });
  }
}
