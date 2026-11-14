import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'motion.dart';

/// The app's page transition: the iOS-style slide it has always used, a bit
/// quicker, and moved by Android's back gesture.
///
/// On Android 14 and later a back swipe from either edge slides the page off
/// under the finger and shows the screen behind it; letting go part way
/// either finishes the slide or puts the page back. Flutter only does this
/// for its own Android-style transitions, so without this the gesture did
/// nothing until it was released and the page then left on its own.
class ForkPageTransitionsBuilder extends PageTransitionsBuilder {
  const ForkPageTransitionsBuilder();

  static const _slide = CupertinoPageTransitionsBuilder();

  @override
  Duration get transitionDuration => Motion.page;

  @override
  Duration get reverseTransitionDuration => Motion.long;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return BackGestureFollower(
      route: route,
      child: _slide.buildTransitions(
          route, context, animation, secondaryAnimation, child),
    );
  }
}

/// Moves [route]'s transition with Android's predictive back gesture.
///
/// While the gesture is held the navigator reports a user gesture, which the
/// slide (and [ExpandedCardRoute]) take as a cue to follow the finger
/// linearly. Letting go pops the route from where the finger left it.
class BackGestureFollower extends StatefulWidget {
  final ModalRoute<dynamic> route;
  final Widget child;

  const BackGestureFollower({super.key, required this.route, required this.child});

  @override
  State<BackGestureFollower> createState() => _BackGestureFollowerState();
}

class _BackGestureFollowerState extends State<BackGestureFollower>
    with WidgetsBindingObserver {
  bool _following = false;

  /// Set from a released swipe until the page has finished leaving: the
  /// navigator that still reports the gesture, and the listener that ends it.
  NavigatorState? _settling;
  VoidCallback? _stopSettling;

  ModalRoute<dynamic> get _route => widget.route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_following) _route.navigator?.didStopUserGesture();
    // The page went before its exit finished (removed rather than popped):
    // the gesture still has to end, or every later swipe acts as if one
    // were held.
    _stopSettling?.call();
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    // A route below the top one, the first route, and a route that refuses
    // to pop (unsaved edits) all leave the gesture to the system.
    if (backEvent.isButtonEvent ||
        !_route.isCurrent ||
        !_route.popGestureEnabled) {
      return false;
    }
    _following = true;
    _route.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_following) return;
    _route.handleUpdateBackGestureProgress(progress: 1 - backEvent.progress);
  }

  @override
  void handleCancelBackGesture() {
    if (!_following) return;
    _following = false;
    // Animates the page back into place, then ends the gesture.
    _route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!_following) return;
    _following = false;
    final navigator = _route.navigator;
    final animation = _route.animation;
    if (navigator == null || animation == null || !_route.isCurrent) {
      navigator?.didStopUserGesture();
      return;
    }
    // Flutter's own commit restarts the exit from the fully shown page; pop
    // instead, so the page carries on from under the finger. The gesture
    // stays reported until it has gone, keeping the slide linear.
    _settling = navigator;
    late final void Function(AnimationStatus) done;
    void stop() {
      animation.removeStatusListener(done);
      _stopSettling = null;
      final nav = _settling;
      _settling = null;
      if (nav != null && nav.mounted) nav.didStopUserGesture();
    }

    done = (status) {
      if (!status.isAnimating) stop();
    };
    _stopSettling = stop;
    animation.addStatusListener(done);
    navigator.pop();
    if (!animation.isAnimating) done(animation.status);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Spring physics for a route a finger let go of: [velocity] in route
/// values a second, towards 1 (open) or 0 (gone).
SpringSimulation routeSpring(double from, double to, double velocity) =>
    SpringSimulation(Motion.fling, from, to, velocity);
