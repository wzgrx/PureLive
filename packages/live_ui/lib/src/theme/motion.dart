import 'dart:math' as math;

import 'package:flutter/foundation.dart' show awaitNotRequired;
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

// The springs and fling thresholds of every drag, paged view and panel,
// named once here instead of written at each use. Lengths are logical
// pixels, velocities logical pixels a second.

/// The app's springs, fling thresholds, and reduced-motion helpers.
abstract final class AppMotion {
  // ---- Four canonical v6.0 semantic springs ----

  /// Crisp micro-interactions (switches, chips, toggles).
  static final SpringDescription snappy = controlSpring;

  /// Default sheet, drawer, and panel settling spring (~0.30 s).
  static final SpringDescription standard = panelSpring;

  /// Smooth route push/pop spring (~0.29 s, settles cleanly inside 320 ms).
  static final SpringDescription gentle = pageTransitionSpring;

  /// Expressive spring with slight overshoot for active indicators.
  static final SpringDescription bounce = dropSpring;

  /// Returns [Duration.zero] when the system has reduced/disabled animations
  /// (`MediaQuery.disableAnimationsOf(context)`), otherwise [normal].
  static Duration duration(BuildContext context, Duration normal) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;

  // ---- Domain springs & fling thresholds ----

  /// Tab pages (`TabBarView`): mass 1, stiffness 600, damping ratio 1 (~0.27 s).
  static final SpringDescription pageSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 600);

  /// A page turns by itself only after a release at least this fast.
  static const double pageFlingVelocity = 400;

  /// ...that moved at least this far.
  static const double pageFlingDistance = 25;

  /// Panels (side panel, bottom sheet, details): mass 1, stiffness 500,
  /// damping ratio 1 (~0.30 s).
  static final SpringDescription panelSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 500);

  /// The pull-to-refresh header settling at its height.
  static final SpringDescription refreshSpring = panelSpring;

  /// A drag of a panel ending at least this fast flings it open or shut.
  static const double panelFlingVelocity = 700;

  /// The portrait panel pulled down into portrait fullscreen: velocity.
  static const double panelFullscreenFlingVelocity = 900;

  /// ...after at least this far.
  static const double panelFullscreenFlingDistance = 28;

  /// The portrait fullscreen swiped up back to the panel: velocity.
  static const double panelRestoreFlingVelocity = 850;

  /// ...after at least this far.
  static const double panelRestoreFlingDistance = 24;

  /// The in-app floating window going to a side or tucking in after a drag.
  static final SpringDescription floatingSpring = panelSpring;

  /// Swiping between rooms in portrait fullscreen: mass 1, stiffness 400 (~0.33 s).
  static final SpringDescription roomSwipeSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 400);

  /// A swipe between rooms switches with a fling this fast.
  static const double roomSwipeFlingVelocity = 800;

  /// ...after at least this far.
  static const double roomSwipeFlingDistance = 48;

  /// Something dragged past its edge springing back (period 0.4 s).
  static final SpringDescription overscrollSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 250);

  /// A mobile page pushed or popped: mass 1, stiffness 520, critically damped;
  /// reaches >70 % in the first third and settles cleanly inside 320 ms.
  static final SpringDescription pageTransitionSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 520);

  /// Floating navigation indicator drop spring: slight bounce (ratio 0.72).
  static final SpringDescription dropSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 520, ratio: 0.72);

  /// The liquid-glass drop placement spring.
  static final SpringDescription glassPlaceSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 1000);

  /// The liquid-glass held lens spring.
  static final SpringDescription glassPressSpring = glassPlaceSpring;

  /// The liquid-glass width swell spring.
  static final SpringDescription glassGrowXSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 250,
    ratio: 0.6,
  );

  /// The liquid-glass height swell spring.
  static final SpringDescription glassGrowYSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 250,
    ratio: 0.7,
  );

  /// The liquid-glass squash spring.
  static final SpringDescription glassSquashSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 300,
    ratio: 0.5,
  );

  /// The liquid-glass bar lean recovery spring.
  static final SpringDescription glassLeanSpring = SpringDescription.withDampingRatio(mass: 1, stiffness: 300);

  /// How big a held drop grows: from the bar's 56 to 78 high.
  static const double glassHeldScale = 78 / 56;

  /// Small controls (a switch's knob, a chip): stiffness 1400, ratio 0.9.
  static final SpringDescription controlSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 1400,
    ratio: 0.9,
  );

  /// Rubber-band overscroll formula: `R * (x - x^2 + x^3 / 3)`, capped at `R / 3`.
  static double rubberBand(double overscroll, double extent) {
    if (extent <= 0 || overscroll == 0) return 0;
    final x = math.min<double>(overscroll.abs() / extent, 1);
    return overscroll.sign * extent * (x - x * x + x * x * x / 3);
  }

  /// Stopping tolerance for a drag spring at [devicePixelRatio].
  static Tolerance tolerance(double devicePixelRatio) =>
      Tolerance(distance: 1 / devicePixelRatio, velocity: 1 / (0.050 * devicePixelRatio));
}

/// A spring simulation that leaves at the finger's release velocity and stops
/// cleanly at [end] without overshooting.
class ReleaseSpringSimulation extends Simulation {
  /// Creates the simulation.
  new({
    required SpringDescription spring,
    required double start,
    required this.end,
    required double velocity,
    this.beyond = 0,
    super.tolerance,
  }) : _sign = (end - start).sign,
       _spring = SpringSimulation(spring, start, end + (end - start).sign * beyond, velocity, tolerance: tolerance);

  /// Where it stops.
  final double end;

  /// How far past [end] it aims before cutting off at [end].
  final double beyond;

  final double _sign;
  final SpringSimulation _spring;

  bool _arrived(double time) => _sign != 0 && (_spring.x(time) - end) * _sign >= 0;

  @override
  double x(double time) => isDone(time) ? end : _spring.x(time);

  @override
  double dx(double time) => isDone(time) ? 0 : _spring.dx(time);

  @override
  bool isDone(double time) => _arrived(time) || _spring.isDone(time);
}

/// Animations that continue a drag without repeating the lift frame.
extension ReleaseAnimation on AnimationController {
  /// Runs [simulation] timed from the frame currently on screen (capped at one
  /// [refreshRate] frame).
  @awaitNotRequired
  TickerFuture animateRelease(Simulation simulation, {double refreshRate = 60}) => animateWith(
    _FromLastFrame(
      simulation,
      drawn: SchedulerBinding.instance.currentSystemFrameTimeStamp,
      frame: refreshRate > 0 ? 1 / refreshRate : 1 / 60,
    ),
  );
}

class _FromLastFrame extends Simulation {
  new(this._simulation, {required this._drawn, required this._frame}) : super(tolerance: _simulation.tolerance);

  final Simulation _simulation;
  final Duration _drawn;
  final double _frame;
  double? _lead;

  double _shifted(double time) {
    var lead = _lead;
    if (lead == null) {
      final binding = SchedulerBinding.instance;
      if (binding.schedulerPhase != SchedulerPhase.transientCallbacks) return time;
      final since = (binding.currentSystemFrameTimeStamp - _drawn).inMicroseconds / Duration.microsecondsPerSecond;
      lead = _lead = math.max<double>(0, math.min(since / timeDilation, _frame) - time);
    }
    return time + lead;
  }

  @override
  double x(double time) => _simulation.x(_shifted(time));

  @override
  double dx(double time) => _simulation.dx(_shifted(time));

  @override
  bool isDone(double time) => _simulation.isDone(_shifted(time));
}

/// Samples [spring] from 0 to 1 as a [Curve] over [duration].
class SpringCurve extends Curve {
  /// The curve of [spring] over [duration].
  new(this.spring, this.duration) : _simulation = SpringSimulation(spring, 0, 1, 0) {
    _end = _simulation.x(_seconds);
    assert(_end > 0, 'SpringCurve duration must allow the spring to progress');
  }

  /// The spring.
  final SpringDescription spring;

  /// How long the animation runs.
  final Duration duration;

  final SpringSimulation _simulation;
  late final double _end;

  double get _seconds => duration.inMicroseconds / Duration.microsecondsPerSecond;

  @override
  double transformInternal(double t) => _simulation.x(t * _seconds) / _end;
}
