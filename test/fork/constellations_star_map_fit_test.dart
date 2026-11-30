import 'package:absorb/widgets/fork/constellations_star_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const view = Size(400, 400);

  test('a small web is zoomed to fill the view, centred', () {
    final m = fitWeb(const Rect.fromLTWH(100, 100, 100, 50), view);
    expect(m.getMaxScaleOnAxis(), greaterThan(1.5));
    final centre = MatrixUtils.transformPoint(m, const Offset(150, 125));
    expect(centre.dx, closeTo(200, 0.01));
    expect(centre.dy, closeTo(200, 0.01));
  });

  test('a web as big as the map shows the whole map', () {
    final m = fitWeb(const Rect.fromLTWH(-10, 0, 420, 400), view);
    expect(m.getMaxScaleOnAxis(), 1);
    expect(MatrixUtils.transformPoint(m, Offset.zero), Offset.zero);
  });

  test('a lone star keeps some map around it', () {
    final m = fitWeb(const Rect.fromLTWH(200, 200, 0, 0), view);
    expect(m.getMaxScaleOnAxis(), lessThan(2));
    expect(m.getMaxScaleOnAxis(), greaterThan(1));
  });

  test('room for names on the right moves the web left, not smaller', () {
    const box = Rect.fromLTWH(100, 100, 100, 100);
    final plain = fitWeb(box, view);
    final named = fitWeb(box, view, labelRoom: 80);
    final mid = MatrixUtils.transformPoint(named, box.center);
    expect(mid.dx, closeTo(160, 0.01));
    expect(named.getMaxScaleOnAxis(), lessThan(plain.getMaxScaleOnAxis()));
    // The names' room is on screen, so it does not shrink as the zoom grows.
    final right = MatrixUtils.transformPoint(named, box.centerRight);
    expect(right.dx + 80, lessThanOrEqualTo(400 - 20));
  });
}
