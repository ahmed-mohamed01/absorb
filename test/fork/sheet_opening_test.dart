import 'package:absorb/services/fork/sheet_opening.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseForkSheetOpening', () {
    test('missing or unknown values slide', () {
      expect(parseForkSheetOpening(null), ForkSheetOpening.slide);
      expect(parseForkSheetOpening(''), ForkSheetOpening.slide);
      expect(parseForkSheetOpening('fade'), ForkSheetOpening.slide);
    });

    test('stored names round-trip', () {
      for (final o in ForkSheetOpening.values) {
        expect(parseForkSheetOpening(o.name), o);
      }
    });
  });

  group('forkSheetGrows', () {
    test('slide never grows', () {
      expect(forkSheetGrows(ForkSheetOpening.slide, eink: false), isFalse);
    });

    test('grow grows', () {
      expect(forkSheetGrows(ForkSheetOpening.grow, eink: false), isTrue);
    });

    test('e-ink always slides', () {
      expect(forkSheetGrows(ForkSheetOpening.grow, eink: true), isFalse);
    });
  });

  group('forkSheetSprings', () {
    test('a sliding sheet springs', () {
      expect(forkSheetSprings(eink: false, growing: false), isTrue);
    });

    test('a growing sheet keeps upstream timing', () {
      expect(forkSheetSprings(eink: false, growing: true), isFalse);
    });

    test('e-ink keeps the default', () {
      expect(forkSheetSprings(eink: true, growing: false), isFalse);
    });
  });

  test('every choice has a label', () {
    expect(forkSheetOpeningLabels.keys, ForkSheetOpening.values);
    expect(forkSheetOpeningLabels[ForkSheetOpening.slide], 'Slide');
    expect(forkSheetOpeningLabels[ForkSheetOpening.grow], 'Grow from cover');
  });

  test('the key carries the fork prefix', () {
    expect(forkSheetOpenKey, 'fork_sheet_open');
  });
}
