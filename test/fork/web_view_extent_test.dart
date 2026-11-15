import 'package:absorb/widgets/fork/web_view_extent.dart';
import 'package:flutter_test/flutter_test.dart';

/// What Chrome lays the page out at for a view this many screen pixels wide.
double cssLayout(double logical, double ratio) => ((logical * ratio).truncateToDouble() / ratio - 1e-9).ceilToDouble();

/// How far, in screen pixels across the view, Chrome squeezes the page.
double squeeze(double logical, double ratio) {
  final px = (logical * ratio).truncateToDouble();
  return cssLayout(logical, ratio) * ratio - px;
}

void main() {
  test('at 2.28125 the old 934 px view was squeezed over a pixel; the new one is not', () {
    const ratio = 2.28125;
    const free = 409.86;
    // The old cut: whole pixels only.
    final old = ((free * ratio - 0.02).floorToDouble() + 0.01) / ratio;
    expect(squeeze(old, ratio), greaterThan(1.0));
    final now = forkWebViewExtent(free, ratio);
    expect(squeeze(now, ratio), lessThan(0.1));
    expect(now, lessThanOrEqualTo(free));
  });

  test('lands on a whole screen pixel plus a hair, never under it', () {
    for (final ratio in [1.0, 1.5, 2.0, 2.28125, 2.625, 2.75, 3.0, 3.5]) {
      for (final free in [360.0, 380.19, 409.86, 411.43, 983.23, 1000.0]) {
        final v = forkWebViewExtent(free, ratio);
        final px = v * ratio;
        expect(px - px.floorToDouble(), inInclusiveRange(0.005, 0.02), reason: 'ratio $ratio free $free');
        expect(v, lessThanOrEqualTo(free));
        expect(free - v, lessThan(9.0));
        expect(squeeze(v, ratio), lessThan(0.15), reason: 'ratio $ratio free $free');
      }
    }
  });

  test('leaves a size it cannot measure alone', () {
    expect(forkWebViewExtent(double.infinity, 2.0), double.infinity);
    expect(forkWebViewExtent(300, 0), 300);
  });
}
