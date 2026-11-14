import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

/// One set of timings and curves for the app's motion, so screens, sheets
/// and small changes move alike. At 120 Hz long fixed animations read as
/// slow; these keep everyday changes short and save the longer ones for
/// things that cross the screen.
abstract final class Motion {
  /// Something crossing the screen: a sheet, the full player.
  static const long = Duration(milliseconds: 380);

  /// A full page sliding in, which travels the screen's whole width.
  static const page = Duration(milliseconds: 420);

  /// Leaving is quicker than arriving, so dismissing never feels sticky.
  static const longExit = Duration(milliseconds: 280);

  /// Arrivals: quick to start, a long gentle settle.
  static const enter = Cubic(0.05, 0.7, 0.1, 1);

  /// Things that move on screen and stay.
  static const standard = Cubic(0.2, 0, 0, 1);

  /// A spring with no bounce for things that slide in from an edge, where
  /// an overshoot would show a gap behind them.
  static const slide = SpringCurve();

  /// The physical spring for motion that picks up a finger's speed.
  static final SpringDescription fling = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 380,
    ratio: 1,
  );

  /// Sheets: spring in; on the way out [enter] runs backwards, so the sheet
  /// gathers speed as it leaves.
  static const sheet = AnimationStyle(
    curve: slide,
    duration: long,
    reverseCurve: enter,
    reverseDuration: longExit,
  );
}

/// A spring as a [Curve], so anything that takes a curve can move like one.
///
/// [bounce] 0 settles without overshooting (critically damped); higher values
/// overshoot and settle back. The spring is scaled so it has settled by the
/// end of the animation's duration.
class SpringCurve extends Curve {
  final double bounce;

  const SpringCurve({this.bounce = 0}) : assert(bounce >= 0 && bounce < 1);

  @override
  double transformInternal(double t) {
    final zeta = 1 - bounce;
    if (zeta >= 1) {
      // Critically damped: 1 - (1 + wt)e^-wt, settled to 0.1% at t = 1.
      const w = 9.2;
      return 1 - (1 + w * t) * math.exp(-w * t);
    }
    final w = 6.9 / zeta; // the envelope e^-(zeta w t) is 0.1% at t = 1
    final wd = w * math.sqrt(1 - zeta * zeta);
    final envelope = math.exp(-zeta * w * t);
    return 1 -
        envelope * (math.cos(wd * t) + (zeta * w / wd) * math.sin(wd * t));
  }
}
