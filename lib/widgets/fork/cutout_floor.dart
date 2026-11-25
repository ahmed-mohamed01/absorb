// Fork-owned: how much room each screen edge gives the camera cutouts
// (FORK_NOTES.md). Pure geometry, so it can be tested without a phone.

import 'dart:math';
import 'dart:ui';

/// The room each edge of a [size] screen must leave for [cutouts], as
/// (left, top, right, bottom). Each cutout belongs to the edge it sits
/// nearest, whatever its shape: a punch hole reported as a band from the
/// edge, a small notch, or a corner camera. A corner camera touches two
/// edges; it goes to a short edge, where cameras sit, so a portrait phone
/// pads its top, not its side.
({double left, double top, double right, double bottom}) forkCutoutFloor(
  Size size,
  Iterable<Rect> cutouts,
) {
  var left = 0.0, top = 0.0, right = 0.0, bottom = 0.0;
  final portrait = size.height >= size.width;
  for (final r in cutouts) {
    if (r.isEmpty) continue;
    final toTop = r.top, toBottom = size.height - r.bottom;
    final toLeft = r.left, toRight = size.width - r.right;
    final nearestShort = min(
      portrait ? toTop : toLeft,
      portrait ? toBottom : toRight,
    );
    final nearestLong = min(
      portrait ? toLeft : toTop,
      portrait ? toRight : toBottom,
    );
    final onShort = nearestShort <= nearestLong;
    if (onShort == portrait) {
      if (toTop <= toBottom) {
        top = max(top, r.bottom);
      } else {
        bottom = max(bottom, size.height - r.top);
      }
    } else {
      if (toLeft <= toRight) {
        left = max(left, r.right);
      } else {
        right = max(right, size.width - r.left);
      }
    }
  }
  return (left: left, top: top, right: right, bottom: bottom);
}
