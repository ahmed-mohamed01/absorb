import 'package:flutter/material.dart';

import '../../services/player_settings.dart';
import 'motion.dart';

/// The thin progress bar along the bottom of a grid cover. A new position
/// eases in instead of jumping; in e-ink mode it jumps, since a panel that
/// redraws slowly smears an animation.
///
/// Give it a key naming whose progress it shows: grids reorder tiles in place,
/// and without one a reused bar would sweep from another book's position.
class EasedCoverProgress extends StatelessWidget {
  final double value;
  final Color color;

  const EasedCoverProgress({super.key, required this.value, required this.color});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0.0, 1.0)),
        duration: PlayerSettings.einkMode ? Duration.zero : Motion.long,
        curve: Motion.standard,
        builder: (_, v, __) => LinearProgressIndicator(
          value: v,
          minHeight: 3,
          backgroundColor: Colors.black38,
          valueColor: AlwaysStoppedAnimation(color),
        ),
      );
}
