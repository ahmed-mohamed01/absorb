import 'dart:math';
import 'dart:ui' show DisplayFeatureType;

import 'package:flutter/widgets.dart';

import 'cutout_floor.dart';

/// Fork: never let [padding] fall short of the camera cutout.
///
/// The reader freezes its safe-area padding at the smallest value seen, so a
/// single frame that reports no padding (a resume or a recents swipe while
/// immersive) locks the page under the camera. The cutout itself is reported
/// separately as a display feature and does not flicker, so it sets a floor.
EdgeInsets forkAtLeastCutout(EdgeInsets padding, BuildContext context) {
  final floor = forkCutoutFloor(MediaQuery.sizeOf(context), [
    for (final f in MediaQuery.displayFeaturesOf(context))
      if (f.type == DisplayFeatureType.cutout) f.bounds,
  ]);
  return EdgeInsets.only(
    left: max(padding.left, floor.left),
    top: max(padding.top, floor.top),
    right: max(padding.right, floor.right),
    bottom: max(padding.bottom, floor.bottom),
  );
}
