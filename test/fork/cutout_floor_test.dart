import 'dart:ui';

import 'package:absorb/widgets/fork/cutout_floor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const portrait = Size(412, 915);
  const landscape = Size(915, 412);

  test('no cutout gives no room', () {
    expect(forkCutoutFloor(portrait, const []), (
      left: 0.0,
      top: 0.0,
      right: 0.0,
      bottom: 0.0,
    ));
  });

  test('a centred punch hole in portrait pads the top', () {
    final f = forkCutoutFloor(portrait, const [Rect.fromLTRB(190, 0, 222, 48)]);
    expect(f, (left: 0.0, top: 48.0, right: 0.0, bottom: 0.0));
  });

  test('the same hole in landscape pads its side, though wider than tall', () {
    // Reported as a band from the edge to the far side of the hole.
    final f = forkCutoutFloor(landscape, const [
      Rect.fromLTRB(0, 190, 48, 222),
    ]);
    expect(f, (left: 48.0, top: 0.0, right: 0.0, bottom: 0.0));
    final g = forkCutoutFloor(landscape, const [
      Rect.fromLTRB(0, 196, 60, 216),
    ]);
    expect(g.left, 60);
    expect(g.top, 0);
  });

  test('landscape the other way pads the right', () {
    final f = forkCutoutFloor(landscape, const [
      Rect.fromLTRB(867, 190, 915, 222),
    ]);
    expect(f, (left: 0.0, top: 0.0, right: 48.0, bottom: 0.0));
  });

  test('a corner camera pads the short edge only', () {
    expect(forkCutoutFloor(portrait, const [Rect.fromLTRB(0, 0, 60, 40)]), (
      left: 0.0,
      top: 40.0,
      right: 0.0,
      bottom: 0.0,
    ));
    expect(forkCutoutFloor(landscape, const [Rect.fromLTRB(0, 0, 40, 60)]), (
      left: 40.0,
      top: 0.0,
      right: 0.0,
      bottom: 0.0,
    ));
  });

  test('a hole that is not at the edge still goes to its nearest edge', () {
    final f = forkCutoutFloor(portrait, const [
      Rect.fromLTRB(190, 12, 222, 44),
    ]);
    expect(f.top, 44);
  });
}
