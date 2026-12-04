import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A looping 0..1 phase for slow decorative motion, stepped 30 times a second
/// from a timer.
///
/// An `AnimationController` ticks on every screen refresh. A wave that takes
/// two seconds to cross made the app draw 120 frames a second for as long as
/// audio played, which also held the screen at its top refresh rate. Stepping
/// from a timer draws nothing between steps, so the screen can slow down.
class ForkSlowPhase extends ChangeNotifier implements ValueListenable<double> {
  ForkSlowPhase({required this.period});

  /// The time between steps.
  static const step = Duration(milliseconds: 33);

  /// How long one loop takes.
  final Duration period;

  Timer? _timer;
  int _elapsedUs = 0;

  @override
  double get value => _elapsedUs / period.inMicroseconds;

  bool get running => _timer != null;

  /// Steps while true. The phase keeps its place while stopped.
  set running(bool on) {
    if (on == running) return;
    if (on) {
      _timer = Timer.periodic(step, (_) => advance());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// One step on. The timer calls this.
  @visibleForTesting
  void advance() {
    _elapsedUs = (_elapsedUs + step.inMicroseconds) % period.inMicroseconds;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}

/// Gives [builder] a [ForkSlowPhase] that runs while [active] and the widget
/// can be seen: not on a hidden tab or under another route (`TickerMode`),
/// not while the app is in the background, and not with animations reduced.
/// A timer has none of the stops a ticker gets for free, so they are here.
class ForkSlowMotion extends StatefulWidget {
  const ForkSlowMotion({
    super.key,
    required this.period,
    required this.active,
    required this.builder,
  });

  final Duration period;
  final bool active;
  final Widget Function(BuildContext context, ValueListenable<double> phase)
      builder;

  @override
  State<ForkSlowMotion> createState() => _ForkSlowMotionState();
}

class _ForkSlowMotionState extends State<ForkSlowMotion> {
  late final ForkSlowPhase _phase = ForkSlowPhase(period: widget.period);
  late final AppLifecycleListener _lifecycle =
      AppLifecycleListener(onStateChange: (_) => _sync());
  bool _shown = true;
  bool _reduce = false;

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.of(context);
    _reduce = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(ForkSlowMotion old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync();
  }

  void _sync() {
    _phase.running = widget.active &&
        _shown &&
        !_reduce &&
        SchedulerBinding.instance.framesEnabled;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _phase);
}
