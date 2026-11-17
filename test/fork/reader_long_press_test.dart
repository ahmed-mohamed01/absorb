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

  group('a held press', () {
    test('that selected nothing still turns the page', () {
      expect(
        forkHeldPressTaps(flutterSelection: false, pageSelection: false),
        isTrue,
      );
    });

    test('that selected a word on the page does not', () {
      expect(
        forkHeldPressTaps(flutterSelection: false, pageSelection: true),
        isFalse,
      );
    });

    test('with the selection bar already up does not', () {
      expect(
        forkHeldPressTaps(flutterSelection: true, pageSelection: false),
        isFalse,
      );
    });

    test('whose page could not be asked keeps the page where it is', () {
      expect(
        forkHeldPressTaps(flutterSelection: false, pageSelection: null),
        isFalse,
      );
    });
  });
}
