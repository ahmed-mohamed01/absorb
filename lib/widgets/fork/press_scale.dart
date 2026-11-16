import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../../services/fork/haptics.dart';
import '../../services/player_settings.dart';

/// A [GestureDetector] for cover tiles that dips the tile slightly under
/// the finger and springs it back on release, so a tap is felt before the
/// sheet it opens arrives.
///
/// The dip waits for the tap to be recognised (a tenth of a second, the
/// same wait a ripple has), so tiles don't flinch as a scroll starts. A tap
/// quicker than that still dips and springs back once. Nothing is created
/// until the first press, so a grid of these costs no more than plain
/// detectors. In e-ink mode it doesn't dip at all.
class PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final HitTestBehavior? behavior;

  /// How much the tile shrinks at the bottom of the dip.
  final double depth;

  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.behavior,
    this.depth = 0.035,
  });

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  AnimationController? _press; // 0 at rest, 1 fully pressed
  Animation<double>? _scale;

  static final _springBack = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 520,
    ratio: 0.55,
  );

  AnimationController _controller() {
    final existing = _press;
    if (existing != null) return existing;
    final c = AnimationController.unbounded(vsync: this);
    setState(() {
      _press = c;
      _scale = c.drive(Tween(begin: 1.0, end: 1 - widget.depth));
    });
    return c;
  }

  void _down() {
    _controller().animateTo(
      1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
    );
  }

  void _release() {
    final c = _press;
    if (c == null) return;
    // A tap too quick to have dipped still gets a press and a bounce back.
    if (c.value < 0.6 && c.isAnimating) {
      c
          .animateTo(
            1,
            duration: const Duration(milliseconds: 60),
            curve: Curves.easeOut,
          )
          .whenComplete(() {
            if (mounted)
              c.animateWith(SpringSimulation(_springBack, c.value, 0, 0));
          });
      return;
    }
    c.animateWith(SpringSimulation(_springBack, c.value, 0, 0));
  }

  @override
  void dispose() {
    _press?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        (widget.onTap != null || widget.onLongPress != null) &&
        !PlayerSettings.einkMode;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: enabled ? (_) => _down() : null,
      onTapUp: enabled ? (_) => _release() : null,
      onTapCancel: enabled ? _release : null,
      onTap: widget.onTap == null
          ? null
          : () {
              ForkHaptics.tap();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _release();
              ForkHaptics.play(ForkHapticKind.longPress);
              widget.onLongPress!();
            },
      child: ScaleTransition(
        scale: _scale ?? const AlwaysStoppedAnimation(1.0),
        child: widget.child,
      ),
    );
  }
}
