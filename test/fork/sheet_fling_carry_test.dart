import 'package:absorb/widgets/stackable_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ScrollController sheetController;

  Future<void> openSheet(WidgetTester tester, {double initial = 0.5}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showStackableSheet<void>(
                  context: context,
                  initialChildSize: initial,
                  builder: (ctx, sc) {
                    sheetController = sc;
                    return Material(
                      child: ListView.builder(
                        controller: sc,
                        itemCount: 200,
                        itemBuilder: (_, i) =>
                            SizedBox(height: 60, child: Text('Row $i')),
                      ),
                    );
                  },
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a fast upward fling opens the sheet and scrolls the list', (
    tester,
  ) async {
    await openSheet(tester);
    expect(sheetController.offset, 0);
    await tester.fling(find.text('Row 2'), const Offset(0, -150), 3000);
    await tester.pumpAndSettle();
    expect(sheetController.offset, greaterThan(200));
  });

  testWidgets('a slow upward drag only opens the sheet', (tester) async {
    await openSheet(tester);
    await tester.timedDrag(
      find.text('Row 2'),
      const Offset(0, -150),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(sheetController.offset, 0);
  });

  testWidgets('a finger still dragging is not cut off by a carried fling', (
    tester,
  ) async {
    await openSheet(tester);
    var t = Duration.zero;
    const step = Duration(milliseconds: 8);
    // Finger 1 drags the sheet up fast, then finger 2 lands and takes over.
    final first = await tester.startGesture(
      tester.getCenter(find.text('Row 2')),
    );
    for (var i = 0; i < 3; i++) {
      t += step;
      await first.moveBy(const Offset(0, -30), timeStamp: t);
      await tester.pump(step);
    }
    final second = await tester.startGesture(
      tester.getCenter(find.text('Row 4')),
    );
    t += step;
    await first.moveBy(const Offset(0, -30), timeStamp: t);
    await tester.pump(step);
    await first.up(timeStamp: t);
    // Finger 2 drags slowly until the sheet is full height, then holds.
    const slow = Duration(milliseconds: 50);
    for (var i = 0; i < 15; i++) {
      t += slow;
      await second.moveBy(const Offset(0, -20), timeStamp: t);
      await tester.pump(slow);
    }
    final held = sheetController.offset;
    await tester.pump(const Duration(milliseconds: 500));
    expect(sheetController.offset, held);
    await second.up(timeStamp: t);
    await tester.pumpAndSettle();
  });

  testWidgets('a downward fling closes the sheet without scrolling', (
    tester,
  ) async {
    await openSheet(tester);
    await tester.fling(find.text('Row 2'), const Offset(0, 150), 3000);
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sheet already at full height scrolls as before', (
    tester,
  ) async {
    await openSheet(tester, initial: 0.9);
    await tester.fling(find.text('Row 2'), const Offset(0, -150), 3000);
    await tester.pumpAndSettle();
    // Flutter's own fling, not a second one from the carry on top.
    final plain = sheetController.offset;
    expect(plain, greaterThan(200));
    expect(tester.takeException(), isNull);
  });
}
