import 'package:absorb/widgets/fork/sheet_fling_carry_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sheetAtMax', () {
    test('matches Flutter: only an exact max counts', () {
      expect(sheetAtMax(0.9, 0.9), isTrue);
      expect(sheetAtMax(0.9 - 1e-4, 0.9), isFalse);
    });
  });

  group('sheetCarryVelocity', () {
    double? carry({
      double speed = 3000,
      bool grew = true,
      bool atMax = false,
      bool multi = false,
    }) => sheetCarryVelocity(
      upwardSpeed: speed,
      grewSheet: grew,
      atMax: atMax,
      multiTouch: multi,
    );

    test('carries a fast single-finger flick that grew the sheet', () {
      expect(carry(), 3000);
    });
    test('ignores slow, downward, multi-finger and already-full flicks', () {
      expect(carry(speed: kSheetCarryMinVelocity - 1), isNull);
      expect(carry(speed: -3000), isNull);
      expect(carry(multi: true), isNull);
      expect(carry(atMax: true), isNull);
      expect(carry(grew: false), isNull);
    });
  });
}
