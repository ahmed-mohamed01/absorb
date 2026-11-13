import 'package:absorb/widgets/fork/activity_figures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(WidgetTester tester, {required int streak, required int best, VoidCallback? onTap}) =>
      tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ForkActivityFigures(
            streak: streak,
            best: best,
            lastSevenDays: const [true, true, false, true, true, true, false],
            figures: [
              (value: '360', label: 'Books', onTap: null),
              (value: '228', label: 'Books this year', onTap: onTap),
              (value: '807', label: 'Days active', onTap: null),
            ],
          ),
        ),
      ));

  testWidgets('the streak leads, with its best and the figures beneath', (tester) async {
    var opened = 0;
    await pump(tester, streak: 2, best: 49, onTap: () => opened++);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Best: 49 days'), findsOneWidget);
    expect(find.text('807'), findsOneWidget);
    await tester.tap(find.text('Books this year'));
    expect(opened, 1);
  });

  testWidgets('a streak that is the longest says so', (tester) async {
    await pump(tester, streak: 260, best: 260);
    expect(find.text('Your longest yet'), findsOneWidget);
  });

  testWidgets('a goal passed keeps the bar full and marks the goal', (tester) async {
    Future<void> bar(int done) => tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SizedBox(width: 300, child: ForkGoalBar(done: done, goal: 120, color: Colors.teal))),
        ));
    await bar(228);
    expect(find.text('Goal 120'), findsOneWidget);
    await bar(60);
    expect(find.text('Goal 120'), findsNothing);
  });
}
