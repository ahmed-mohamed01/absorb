import 'package:absorb/widgets/fork/reader_long_press.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final down = DateTime(2026, 11, 16, 12);

  test('a quick tap is not a long press', () {
    expect(
      forkIsLongPress(down, down.add(const Duration(milliseconds: 120))),
      isFalse,
    );
  });

  test('a finger held to select a word is a long press', () {
    expect(
      forkIsLongPress(down, down.add(const Duration(milliseconds: 650))),
      isTrue,
    );
  });

  test('exactly the limit still counts as a tap', () {
    expect(forkIsLongPress(down, down.add(kForkLongPress)), isFalse);
  });

  test('without a down time it counts as a tap', () {
    expect(forkIsLongPress(null, down), isFalse);
  });
}
