import 'package:absorb/services/fork/read_along_calm.dart';
import 'package:flutter_test/flutter_test.dart';

Duration ms(int n) => Duration(milliseconds: n);

void main() {
  test('the mark slides while nothing covers the page', () {
    final calm = ReadAlongCalm();
    expect(calm.wanted(covered: false, now: ms(0)), isFalse);
    expect(calm.wanted(covered: false, now: ms(5000)), isFalse);
  });

  test('the mark holds still while the menu or a sheet is up', () {
    final calm = ReadAlongCalm();
    expect(calm.wanted(covered: true, now: ms(0)), isTrue);
    expect(calm.wanted(covered: true, now: ms(10000)), isTrue);
  });

  test('a cover that goes away by any route still gets its settle time', () {
    // The menu's auto-hide timer closes it without a tap; the next check is
    // the first to see it gone, and still waits for it to finish leaving.
    final calm = ReadAlongCalm();
    calm.wanted(covered: true, now: ms(0));
    expect(calm.wanted(covered: false, now: ms(1000)), isTrue);
    expect(calm.wanted(covered: false, now: ms(1449)), isTrue);
    expect(calm.wanted(covered: false, now: ms(1450)), isFalse);
  });

  test('covering again during the settle keeps the mark still', () {
    final calm = ReadAlongCalm();
    calm.wanted(covered: true, now: ms(0));
    calm.wanted(covered: false, now: ms(100));
    expect(calm.wanted(covered: true, now: ms(200)), isTrue);
    expect(calm.wanted(covered: false, now: ms(300)), isTrue);
    expect(calm.wanted(covered: false, now: ms(749)), isTrue);
    expect(calm.wanted(covered: false, now: ms(750)), isFalse);
  });
}
