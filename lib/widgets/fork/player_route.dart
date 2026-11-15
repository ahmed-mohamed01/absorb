import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../services/player_settings.dart';

import 'back_gesture.dart';
import 'motion.dart';

/// The full-screen player's route with the fork's motion, pushed in place
/// of upstream's `ExpandedCardRoute`, which stays as upstream has it.
class ForkExpandedCardRoute extends ForkPlayerRoute {
  ForkExpandedCardRoute({required this.child, super.collapseOrigin});

  final Widget child;

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  bool get opaque => true;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => child;
}

/// The full-screen player's route motion.
///
/// It opens with a short spring. A swipe down plays the old close (the
/// player dropping a little and fading, showing the Now Playing card behind)
/// in step with the finger, and on release it springs back or finishes the
/// close at the finger's speed. Android's back gesture moves it the same
/// way. Before, a swipe did nothing until it was released fast enough, and
/// then ran a fixed exit.
abstract class ForkPlayerRoute extends PageRoute<void> {
  ForkPlayerRoute({this.collapseOrigin});

  /// Where the player grows from and shrinks back into, when it was opened
  /// from a spot it belongs to (the nav bar's player button), as an
  /// alignment on the screen. Null keeps the drop-and-fade.
  final Alignment? collapseOrigin;

  /// How small the player gets on its way into [collapseOrigin].
  static const _collapsedScale = 0.1;

  /// How far the player drops as it closes, as a share of the screen.
  static const _drop = 0.15;

  /// How far a finger travels to close the player: the drop itself, so the
  /// player stays under the finger.
  static double _dragSpan(Size screen) => screen.height * _drop;

  @override
  Duration get transitionDuration => Motion.long;
  @override
  Duration get reverseTransitionDuration => Motion.longExit;

  /// Set when a swipe let the player go: its speed in route values a
  /// second, which the exit then carries on from.
  double? _releaseVelocity;
  bool _dragging = false;

  /// The navigator this route told a gesture had started, kept so the
  /// gesture can still be ended after the route has left it.
  NavigatorState? _heldBy;

  /// Counts springs, so one that a new drag interrupted doesn't end the
  /// gesture the new drag holds.
  int _spring = 0;

  bool get _gesture => navigator?.userGestureInProgress ?? false;

  void _holdGesture() {
    if (_heldBy != null) return;
    _heldBy = navigator;
    _heldBy?.didStartUserGesture();
  }

  void _releaseGesture() {
    final nav = _heldBy;
    _heldBy = null;
    if (nav != null && nav.mounted) nav.didStopUserGesture();
  }

  void _dragStart() {
    final c = controller;
    if (_dragging || !isCurrent || !isActive || c == null || PlayerSettings.einkMode) return;
    // Grabbing the player while it is still opening would swap its opening
    // motion for the finger's in one frame; only a settled player, or one
    // springing back from an earlier swipe, can be caught.
    if (!c.isCompleted && _heldBy == null) return;
    _dragging = true;
    _spring++;
    c.stop();
    _holdGesture();
  }

  /// [fraction] of the drag span the finger moved, down positive.
  void _dragUpdate(double fraction) {
    if (!_dragging) return;
    // Kept a hair above 0: at 0 the route would report itself dismissed while
    // still on the navigator, and could then never finish leaving.
    controller!.value = (controller!.value - fraction).clamp(0.001, 1.0);
  }

  /// Lets go of a drag moving [flick] screen heights a second and
  /// [velocity] drag spans a second, down positive. Returns whether the
  /// player should close; the caller then pops it and the exit carries on
  /// from the finger's speed.
  bool _dragEnd(double flick, double velocity, {bool cancelled = false}) {
    if (!_dragging) return false;
    _dragging = false;
    final dismiss = !cancelled &&
        (flick > 0.35 || (flick > -0.35 && controller!.value < 0.5));
    if (!dismiss) {
      _springBack(-velocity);
      return false;
    }
    _releaseVelocity = -velocity;
    // The caller may decide not to pop after all; then the player goes back.
    scheduleMicrotask(() {
      final v = _releaseVelocity;
      if (v == null || !isActive) return;
      _releaseVelocity = null;
      _springBack(v);
    });
    return true;
  }

  void _springBack(double velocity) {
    final c = controller!;
    final id = ++_spring;
    c.animateWith(routeSpring(c.value, 1, velocity)).whenCompleteOrCancel(() {
      if (id != _spring || _dragging) return;
      // A spring stops within a hair of its end; land the page exactly.
      if (c.value > 0.99 && !c.isAnimating) c.value = 1;
      _releaseGesture();
    });
  }

  @override
  bool didPop(void result) {
    // Popped by something else mid-swipe: the swipe no longer owns the page.
    final v = _releaseVelocity ?? (_dragging ? 0.0 : null);
    _dragging = false;
    _releaseVelocity = null;
    _spring++;
    final popped = super.didPop(result);
    final c = controller;
    if (c != null && _heldBy != null) {
      if (v != null && c.value > 0) {
        c.animateBackWith(routeSpring(c.value, 0, v)).whenCompleteOrCancel(_releaseGesture);
      } else {
        _releaseGesture();
      }
    }
    return popped;
  }

  @override
  void dispose() {
    // Removed before its exit finished: the gesture still has to end.
    final nav = _heldBy;
    _heldBy = null;
    if (nav != null) {
      scheduleMicrotask(() {
        // Not when the whole navigator went with it (signing out).
        if (nav.mounted) nav.didStopUserGesture();
      });
    }
    super.dispose();
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    return BackGestureFollower(
      route: this,
      child: AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          // Under the finger the close follows it linearly; otherwise it
          // springs in, and on the way out the arrival curve runs backwards.
          final t = _gesture
              ? animation.value
              : animation.status == AnimationStatus.reverse
                  ? Motion.enter.transform(animation.value)
                  : Motion.slide.transform(animation.value);
          final origin = collapseOrigin;
          if (origin != null) {
            // Grows out of the button and shrinks back into it, under the
            // finger too, staying solid until it is nearly button-sized.
            final k = t.clamp(0.0, 1.0);
            final scale = _collapsedScale + (1 - _collapsedScale) * k;
            // The tree keeps one shape at rest and in motion, so the player
            // isn't rebuilt when it settles; settled it paints with no clip
            // and no layer.
            return Transform.scale(
              scale: scale,
              alignment: origin,
              child: Opacity(
                opacity: (k / 0.35).clamp(0.0, 1.0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(80 * (1 - k)),
                  clipBehavior: k >= 1 ? Clip.none : Clip.antiAlias,
                  child: child,
                ),
              ),
            );
          }
          return FractionalTranslation(
            translation: Offset(0, _drop * (1 - t)),
            child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
          );
        },
      ),
    );
  }
}

ForkPlayerRoute? _playerRoute(BuildContext context) {
  final route = ModalRoute.of(context);
  return route is ForkPlayerRoute ? route : null;
}

double _screenHeight(BuildContext context) => MediaQuery.sizeOf(context).height;

void forkPlayerDragStart(BuildContext context) => _playerRoute(context)?._dragStart();

void forkPlayerDragUpdate(BuildContext context, DragUpdateDetails details) {
  final route = _playerRoute(context);
  route?._dragUpdate((details.primaryDelta ?? 0) / ForkPlayerRoute._dragSpan(MediaQuery.sizeOf(context)));
}

/// Whether the released swipe closes the player.
bool forkPlayerDragEnd(BuildContext context, DragEndDetails details) {
  final velocity = (details.primaryVelocity ?? 0) / _screenHeight(context);
  final route = _playerRoute(context);
  // Without a swipe being followed (e-ink, or not this route), a quick flick
  // closes the player as before.
  if (route == null || !route._dragging) return velocity * _screenHeight(context) > 300;
  final span = ForkPlayerRoute._dragSpan(MediaQuery.sizeOf(context));
  return route._dragEnd(velocity, (details.primaryVelocity ?? 0) / span);
}

void forkPlayerDragCancel(BuildContext context) => _playerRoute(context)?._dragEnd(0, 0, cancelled: true);
