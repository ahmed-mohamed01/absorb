import 'package:absorb/utils/app_icon_palette.dart';
import 'package:absorb/utils/fork/lectern_glyph.dart';
import 'package:absorb/widgets/app_icon_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the outline is closed loops inside the 1024 icon with room to spare',
    () {
      expect(forkLecternLoops, isNotEmpty);
      for (final l in forkLecternLoops) {
        expect(l.length, greaterThanOrEqualTo(3));
        for (final p in l) {
          expect(p.x, inInclusiveRange(150, 874));
          expect(p.y, inInclusiveRange(150, 874));
        }
      }
    },
  );

  test('the stand is centered in the icon', () {
    final xs = [for (final l in forkLecternLoops) ...l.map((p) => p.x)];
    final ys = [for (final l in forkLecternLoops) ...l.map((p) => p.y)];
    double mid(List<double> v) =>
        (v.reduce((a, b) => a < b ? a : b) +
            v.reduce((a, b) => a > b ? a : b)) /
        2;
    expect(mid(xs), closeTo(512, 2));
    expect(mid(ys), closeTo(512, 2));
  });

  test('each option draws in its own ink; Aurora in violet', () {
    expect(forkLecternInk(appIconOptions.first), appIconOptions.first.ink);
    expect(forkLecternInk(appIconAurora), appIconAurora.bars![4]);
  });

  testWidgets('the icon picker preview draws the stand', (tester) async {
    await tester.pumpWidget(
      Center(child: AppIconPreview(option: appIconOptions.first)),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(AppIconPreview), findsOneWidget);
  });
}
