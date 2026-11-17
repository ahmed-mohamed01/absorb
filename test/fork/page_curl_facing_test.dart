import 'package:absorb/widgets/fork/page_curl.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const axis = Offset(300, 500);
  const normal = Offset(0.8, 0.6);

  test('a book bound on the left keeps the fold as worked out', () {
    expect(forkFoldFacing(axis, normal, 400, rightToLeft: false), (
      axis,
      normal,
    ));
  });

  test('a book bound on the right mirrors the fold across the page', () {
    final (a, n) = forkFoldFacing(axis, normal, 400, rightToLeft: true);
    expect(a, const Offset(100, 500));
    expect(n, const Offset(-0.8, 0.6));
  });

  test('mirroring twice gives the fold back', () {
    final (a, n) = forkFoldFacing(axis, normal, 400, rightToLeft: true);
    expect(forkFoldFacing(a, n, 400, rightToLeft: true), (axis, normal));
  });
}
