import 'dart:convert';

import 'package:absorb/services/fork/dashboard_widgets_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// Through JSON text, as the file on disk holds it.
ForkDashboardWidgets? roundTrip(ForkDashboardWidgets w) =>
    forkWidgetsFromJson(jsonDecode(jsonEncode(forkWidgetsToJson(w))));

void main() {
  test('every widget survives the saved copy, in order', () {
    final saved = ForkDashboardWidgets([
      ForkDashboardWidget(
        forkWidgetReadingGoal,
        const ForkReadingGoal(goalBooks: 24, completedBooks: 7, year: 2026),
      ),
      ForkDashboardWidget(
        forkWidgetCurrentlyReading,
        const ForkCurrentlyReading([
          ForkWidgetBook(
            bookId: 'b1',
            title: 'Dune',
            authors: ['Frank Herbert'],
            progress: 0.3,
            hasCover: true,
          ),
          ForkWidgetBook(
            bookId: 'b2',
            title: 'Epub only',
            progress: 1,
            portraitCover: true,
          ),
        ]),
      ),
      ForkDashboardWidget(
        forkWidgetReadingStreak,
        const ForkReadingStreak(
          currentStreak: 3,
          longestStreak: 12,
          lastSevenDays: [true, false, true, true, false, false, true],
        ),
      ),
      ForkDashboardWidget(
        forkWidgetReadingRhythm,
        ForkReadingRhythm(
          days: [
            ForkRhythmDay(DateTime(2026, 12, 8), 1800),
            ForkRhythmDay(DateTime(2026, 12, 9), 0),
          ],
          consistencyPercent: 50,
          avgSecondsPerDay: 900,
          activeDays: 1,
          totalDays: 2,
        ),
      ),
    ]);
    final back = roundTrip(saved)!;
    expect(
      [for (final w in back.widgets) w.type],
      [
        forkWidgetReadingGoal,
        forkWidgetCurrentlyReading,
        forkWidgetReadingStreak,
        forkWidgetReadingRhythm,
      ],
    );

    final goal = back.widgets[0].data as ForkReadingGoal;
    expect((goal.goalBooks, goal.completedBooks, goal.year), (24, 7, 2026));

    final reading = back.widgets[1].data as ForkCurrentlyReading;
    final b1 = reading.books[0];
    expect((b1.bookId, b1.title), ('b1', 'Dune'));
    expect(b1.authors, ['Frank Herbert']);
    expect(b1.progress, closeTo(0.3, 1e-9));
    expect((b1.hasCover, b1.portraitCover), (true, false));
    final b2 = reading.books[1];
    expect((b2.progress, b2.hasCover, b2.portraitCover), (1.0, false, true));
    expect(b2.authors, isEmpty);

    final streak = back.widgets[2].data as ForkReadingStreak;
    expect((streak.currentStreak, streak.longestStreak), (3, 12));
    expect(streak.lastSevenDays, [true, false, true, true, false, false, true]);

    final rhythm = back.widgets[3].data as ForkReadingRhythm;
    expect(
      [for (final d in rhythm.days) (d.date, d.readingSeconds)],
      [(DateTime(2026, 12, 8), 1800), (DateTime(2026, 12, 9), 0)],
    );
    expect(
      (
        rhythm.consistencyPercent,
        rhythm.avgSecondsPerDay,
        rhythm.activeDays,
        rhythm.totalDays,
      ),
      (50, 900, 1, 2),
    );
  });

  test('a goal not set and a failed widget stay so', () {
    final back = roundTrip(
      const ForkDashboardWidgets([
        ForkDashboardWidget(
          forkWidgetReadingGoal,
          ForkReadingGoal(goalBooks: null, completedBooks: 0, year: 2026),
        ),
        ForkDashboardWidget(forkWidgetReadingStreak, null),
      ]),
    )!;
    expect((back.widgets[0].data as ForkReadingGoal).goalBooks, isNull);
    expect(back.widgets[1].type, forkWidgetReadingStreak);
    expect(back.widgets[1].data, isNull);
  });

  test('no widgets (all turned off) is kept as none', () {
    final back = roundTrip(const ForkDashboardWidgets([]))!;
    expect(back.widgets, isEmpty);
  });

  test('anything else is no saved copy', () {
    expect(forkWidgetsFromJson(null), isNull);
    expect(forkWidgetsFromJson('x'), isNull);
    expect(forkWidgetsFromJson({'items': []}), isNull);
  });
}
