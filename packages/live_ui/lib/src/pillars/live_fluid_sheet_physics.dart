import 'package:live_ui/src/pillars/live_spring_physics.dart';
import 'package:material_ui/material_ui.dart';

/// Mini detent fraction (`34%`).
const double kLiveSheetDetentMini = 0.34;

/// Half-screen live-preview detent fraction (`58%`).
const double kLiveSheetDetentHalf = 0.58;

/// Full workbench detent fraction (`90%`).
const double kLiveSheetDetentFull = 0.90;

/// Minimum free-stop suspension height (`24%`).
const double kLiveSheetMinPark = 0.24;

/// Maximum free-stop suspension height (`94%`).
const double kLiveSheetMaxPark = 0.94;

/// Below this fraction releasing the drag dismisses the sheet (`20%`).
const double kLiveSheetDismissThreshold = 0.20;

/// Magnetic pull radius (`±4.5%`) around the three golden detents.
const double kLiveSheetMagnetRadius = 0.045;

/// Half-screen clear-scrim ceiling (`60%`): at or below `60%` backdrop alpha is `0`
/// so upper live video and danmaku remain unobstructed in true color.
const double kLiveSheetClearScrimThreshold = 0.60;

/// Canonical three golden magnetic detents (`34% / 58% / 90%`).
const List<double> kLiveSheetGoldenDetents = [kLiveSheetDetentMini, kLiveSheetDetentHalf, kLiveSheetDetentFull];

/// Deterministic release outcome computed by [resolveLiveSheetReleaseTarget].
@immutable
final class LiveSheetReleaseTarget {
  /// Creates a sheet release physics outcome.
  const new({required this.shouldDismiss, required this.targetFraction, this.snappedToDetent = false});

  /// True when the sheet should close cleanly.
  final bool shouldDismiss;

  /// Target height fraction in `0.0..0.94`.
  final double targetFraction;

  /// True when magnetic snap engaged a golden detent.
  final bool snappedToDetent;
}

/// Pure A+B hybrid free-stop + `34% / 58% / 90%` magnetic detent solver.
LiveSheetReleaseTarget resolveLiveSheetReleaseTarget({
  required double fraction,
  required double velocityPxPerSec,
  required LiveSheetPhysicsMode mode,
}) {
  if (fraction < kLiveSheetDismissThreshold || (velocityPxPerSec > 1750 && fraction < 0.62)) {
    return const LiveSheetReleaseTarget(shouldDismiss: true, targetFraction: 0);
  }
  if (velocityPxPerSec > 900) {
    if (fraction > 0.68) {
      return const LiveSheetReleaseTarget(
        shouldDismiss: false,
        targetFraction: kLiveSheetDetentHalf,
        snappedToDetent: true,
      );
    }
    if (fraction > 0.40) {
      return const LiveSheetReleaseTarget(
        shouldDismiss: false,
        targetFraction: kLiveSheetDetentMini,
        snappedToDetent: true,
      );
    }
    return const LiveSheetReleaseTarget(shouldDismiss: true, targetFraction: 0);
  }
  if (velocityPxPerSec < -850) {
    final target = fraction < 0.46 ? kLiveSheetDetentHalf : kLiveSheetDetentFull;
    return LiveSheetReleaseTarget(shouldDismiss: false, targetFraction: target, snappedToDetent: true);
  }
  final clamped = fraction.clamp(kLiveSheetMinPark, kLiveSheetMaxPark);
  return switch (mode) {
    LiveSheetPhysicsMode.freeStop => LiveSheetReleaseTarget(shouldDismiss: false, targetFraction: clamped),
    LiveSheetPhysicsMode.snapThree => () {
      var best = kLiveSheetDetentHalf;
      var bestDist = 999.0;
      for (final d in kLiveSheetGoldenDetents) {
        final dist = (clamped - d).abs();
        if (dist < bestDist) {
          bestDist = dist;
          best = d;
        }
      }
      return LiveSheetReleaseTarget(shouldDismiss: false, targetFraction: best, snappedToDetent: true);
    }(),
    LiveSheetPhysicsMode.hybridAB => () {
      for (final d in kLiveSheetGoldenDetents) {
        if ((clamped - d).abs() <= kLiveSheetMagnetRadius) {
          return LiveSheetReleaseTarget(shouldDismiss: false, targetFraction: d, snappedToDetent: true);
        }
      }
      return LiveSheetReleaseTarget(shouldDismiss: false, targetFraction: clamped);
    }(),
  };
}

/// Computes upper-screen scrim alpha (`0..78`).
///
/// When [clearHalfScrim] is true and `fraction <= 0.60`, returns `0` so live
/// video and danmaku play in unobstructed true color above the sheet.
int computeLiveSheetScrimAlpha({required double fraction, required bool clearHalfScrim}) {
  if (!clearHalfScrim) return (fraction * 90).round().clamp(18, 84);
  if (fraction <= kLiveSheetClearScrimThreshold) return 0;
  final t = ((fraction - kLiveSheetClearScrimThreshold) / (kLiveSheetDetentFull - kLiveSheetClearScrimThreshold)).clamp(
    0.0,
    1.0,
  );
  return (t * 78).round().clamp(0, 78);
}
