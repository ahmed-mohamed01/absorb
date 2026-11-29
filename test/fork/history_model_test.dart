import 'package:absorb/services/fork/history_model.dart';
import 'package:absorb/services/fork/open_routes_model.dart';
import 'package:flutter_test/flutter_test.dart';

ForkHistoryRead _read(int id, String? ended, {String? started, int? number}) =>
    ForkHistoryRead(id: id, endedOn: ended, startedOn: started, readNumber: number);

void main() {
  test(
    'an exact rating survives a time edit and toggles against the displayed stars',
    () {
      final read = ForkHistoryRead.fromJson({
        'id': 1,
        'rating': 5,
        'ratingExact': 4.5,
      });
      expect(read.withTime([]).shownRating, 4.5);
      final whole = read.withTappedRating(5);
      expect(whole.rating, 5);
      expect(whole.ratingExact, isNull);
      expect(whole.withTappedRating(5).shownRating, isNull);
    },
  );

  test('rating order puts three and a half stars between four and three', () {
    final reads = [
      const ForkHistoryRead(id: 1, rating: 3),
      const ForkHistoryRead(id: 2, rating: 4),
      ForkHistoryRead.fromJson({'id': 3, 'rating': 4, 'ratingExact': 3.5}),
    ];
    expect(
      forkHistoryYearReads(
        reads,
        ForkYearSort.rating,
        ForkYearFilter.all,
      ).map((r) => r.id),
      [2, 3, 1],
    );
  });

  group('books list', () {
    test('a read comes from the server shape, with what a deleted book lacks', () {
      final read = ForkHistoryRead.fromJson({
        'id': 7,
        'bookId': null,
        'title': 'Armageddon',
        'authors': ['Craig Alanson'],
        'seriesName': 'Expeditionary Force',
        'seriesIndex': '8',
        'format': 'm4b',
        'startedOn': '2026-11-08',
        'endedOn': '2026-11-09',
        'readNumber': 3,
        'sessions': 12,
        'seconds': 32580,
        'sources': ['android'],
      });
      expect(read.bookId, isNull);
      expect(read.subtitle, 'Craig Alanson · Expeditionary Force #8');
    });

    test('the span says how long a read took or why that is unknown', () {
      expect(forkHistorySpan(_read(1, '2026-11-09', started: '2026-11-09')), 'Same day');
      expect(forkHistorySpan(_read(1, '2026-11-09', started: '2026-11-08')), 'Started Nov 8 · 2 days');
      expect(forkHistorySpan(_read(1, '2026-11-09')), 'Finish date only');
      expect(forkHistorySpan(_read(1, null)), 'No dates');
    });

    test('sources use BookOrbit\'s names and count what they leave out', () {
      expect(forkHistorySources(const []), isNull);
      expect(forkHistorySources(['android', 'android']), 'Android app');
      expect(forkHistorySources(['web', 'manual']), 'BookOrbit');
      expect(forkHistorySources(['android', 'ios', 'kobo', 'koreader']), 'Android app, iOS app +2');
    });
  });

  group('text', () {
    test('times', () {
      expect(forkHistoryReadTime(20), '<1m');
      expect(forkHistoryReadTime(32 * 60), '32m');
      expect(forkHistoryReadTime(9 * 3600 + 3 * 60), '9h 03m');
      expect(forkHistoryShortTime(42), '42s');
      expect(forkHistoryShortTime(120), '2m');
      expect(forkHistoryShortTime(3600), '1h');
      expect(forkHistoryShortTime(4200), '1h 10m');
      expect(forkHistoryShortTime(3599), '1h');
    });

    test('ordinals', () {
      expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 112].map(forkHistoryOrdinal), [
        '1st',
        '2nd',
        '3rd',
        '4th',
        '11th',
        '12th',
        '13th',
        '21st',
        '22nd',
        '112th',
      ]);
    });

    test('dates', () {
      expect(forkHistoryDayLabel('2026-11-09'), 'Nov 9');
      expect(forkHistoryWeekday('2026-11-09'), 'Mon');
      expect(forkHistoryDayTitle('2026-11-06', now: DateTime(2026, 11, 9)), 'Friday, November 6');
      expect(forkHistoryDayTitle('2025-11-06', now: DateTime(2026, 11, 9)), 'Thursday, November 6, 2025');
    });

    test('clock follows the phone', () {
      final t = DateTime.utc(2026, 11, 6, 0, 23);
      expect(forkHistoryClock(t, use24Hour: false), '12:23 AM');
      expect(forkHistoryClock(t, use24Hour: true), '00:23');
      expect(forkHistoryHour(t, use24Hour: false), '12 AM');
      expect(forkHistoryHour(t, use24Hour: true), '00');
    });
  });

  group('calendar', () {
    test('heat steps up with time', () {
      expect([null, 0, 60, 3001, 12001].map(forkHistoryHeat), [0, 0, 1, 2, 3]);
    });

    test('heat follows the reader\'s own days once there are enough', () {
      expect(forkHistoryHeatSteps({'a': 100}), forkHistoryFixedSteps);
      final heavy = {for (var d = 1; d <= 9; d++) '2026-11-0$d': d * 10000, '2026-10-01': 0};
      final steps = forkHistoryHeatSteps(heavy);
      expect([10000, 40000, 90000].map((s) => forkHistoryHeat(s, steps)), [1, 2, 3]);
    });

    test('days are calendar dates, so a clock change never skips or repeats one', () {
      expect(forkHistoryDate('2026-11-01').isUtc, isTrue);
      expect(forkDayKey(forkHistoryDate('2026-11-01').add(const Duration(days: 1))), '2026-11-02');
      expect(forkDayKey(forkHistoryDate('2026-03-09').subtract(const Duration(days: 1))), '2026-03-08');
    });

    test('a month leads with blanks to its first weekday', () {
      final sunday = forkHistoryMonthCells(DateTime(2026, 11), 0);
      expect(sunday.first, '2026-11-01');
      expect(sunday.length, 30);
      final monday = forkHistoryMonthCells(DateTime(2026, 11), 1);
      expect(monday.take(7), [null, null, null, null, null, null, '2026-11-01']);
      expect(forkHistoryMonthCells(DateTime(2026, 2), 0).whereType<String>().length, 28);
    });

    test('a week starts on the phone\'s first weekday and can cross months', () {
      expect(forkHistoryWeekDays('2026-11-09', 0), [
        for (var d = 8; d <= 14; d++) '2026-11-${d.toString().padLeft(2, '0')}',
      ]);
      expect(forkHistoryWeekDays('2026-11-01', 1).first, '2026-10-26');
      expect(forkHistoryWeekTitle(forkHistoryWeekDays('2026-11-09', 0), now: DateTime(2026, 11, 9)), 'Nov 8 – 14');
      expect(forkHistoryWeekTitle(forkHistoryWeekDays('2026-11-01', 1), now: DateTime(2026, 11, 9)), 'Oct 26 – Nov 1');
      expect(
        forkHistoryWeekTitle(forkHistoryWeekDays('2025-11-09', 0), now: DateTime(2026, 11, 9)),
        'Nov 9 – 15, 2025',
      );
      expect(forkHistoryMonthRange('2026-02-10'), (from: '2026-02-01', to: '2026-02-28'));
    });

    test('a step moves by week or month and never past today', () {
      expect(forkHistoryStep('2026-11-09', month: false, by: -1, today: '2026-11-09'), '2026-11-02');
      expect(forkHistoryStep('2026-11-02', month: false, by: 1, today: '2026-11-05'), '2026-11-05');
      expect(forkHistoryStep('2026-03-31', month: true, by: -1, today: '2026-11-09'), '2026-02-28');
      expect(forkHistoryStep('2026-10-31', month: true, by: 1, today: '2026-11-09'), '2026-11-09');
    });

    test('a stretch adds up each book once and keeps finished ones out of Reading', () {
      Map<String, dynamic> s(int id, int book, num seconds, {bool listening = true}) => {
        'id': id,
        'bookId': book,
        'bookTitle': 'Book $book',
        'mediaBucket': listening ? 'listening' : 'reading',
        'durationOnDaySeconds': seconds,
      };
      final books = forkHistoryPeriodBooks({
        '2026-11-08': [s(1, 5, 600), s(2, 6, 60, listening: false)],
        '2026-11-09': [s(1, 5, 300), s(3, 5, 3600), s(4, 7, 120)],
      });
      expect(books.map((b) => b.bookId), ['5', '7', '6']);
      expect(books.first.sessions, 2);
      expect(books.first.lastDay, '2026-11-09');
      expect(books.first.facts, '1h 15m · 2 sessions · Listening');
      expect(books.last.facts, '1m · 1 session · Reading');
      final period = ForkHistoryPeriod(
        from: '2026-11-08',
        to: '2026-11-14',
        finished: const [ForkHistoryRead(id: 1, bookId: 7, endedOn: '2026-11-09')],
        books: books,
      );
      expect(period.reading.map((b) => b.bookId), ['5', '6']);
    });

    test('months roll over the year', () {
      expect(forkHistoryMonthTitle(DateTime(2026, 11)), 'November 2026');
    });

    test('day seconds keep only numbers', () {
      expect(
        forkHistoryDaySeconds({
          'days': {'2026-11-01': 60, 'x': 'no'},
        }),
        {'2026-11-01': 60},
      );
      expect(forkHistoryDaySeconds(null), isEmpty);
    });
  });

  group('read details', () {
    test('which read of how many', () {
      const fourth = ForkHistoryRead(id: 1, readNumber: 4, completedReads: 6);
      expect(fourth.readLabel, '4th of 6 reads');
      expect(const ForkHistoryRead(id: 1, readNumber: 1, completedReads: 1).readLabel, isNull);
      expect(fourth.withRating(3).rating, 3);
      expect(fourth.withRating(3).readLabel, '4th of 6 reads');
    });

    test('how long and how much', () {
      expect(forkHistoryHowLong(_read(1, '2026-11-09', started: '2026-11-01')), '9 days');
      expect(forkHistoryHowLong(_read(1, '2026-11-09')), 'Not known');
      expect(forkHistoryTimeFact(const ForkHistoryRead(id: 1, sessions: 12, seconds: 32580)), '9h 03m in 12 sessions');
      expect(forkHistoryTimeFact(_read(1, null)), 'No sessions recorded');
    });

    test('marks join highlights and journal and count the rest', () {
      final marks = ForkHistoryMarks.fromJson({
        'highlights': [
          {'id': 1, 'text': 'A line', 'note': null, 'color': 'yellow', 'chapterTitle': 'One', 'createdAt': ''},
          {'id': 2, 'text': '  ', 'color': 'yellow', 'createdAt': ''},
        ],
        'highlightCount': 5,
        'journal': [
          {'id': 3, 'body': 'A thought', 'chapterTitle': null, 'createdAt': ''},
        ],
        'journalCount': 1,
      });
      expect(marks.items.map((m) => m.highlight), [true, false]);
      expect(marks.more, 4);
    });
  });

  group('usual day', () {
    test('averages active days in the 90 days before, not the day itself', () {
      final usual = forkHistoryUsualSeconds({
        'days': {
          '2026-11-06': 99999,
          '2026-11-07': 99999,
          '2026-11-05': 100,
          '2026-11-04': 200,
          '2026-11-03': 300,
          '2026-11-02': 0,
          '2026-01-01': 99999,
        },
      }, '2026-11-06');
      expect(usual, 200);
    });

    test('too few days is no comparison', () {
      expect(
        forkHistoryUsualSeconds({
          'days': {'2026-11-05': 100, '2026-11-04': 100},
        }, '2026-11-06'),
        isNull,
      );
      expect(forkHistoryCompared(4200, null), isNull);
    });

    test('says how the day compares', () {
      expect(forkHistoryCompared(4200, 3180), '17 minutes more than a usual day.');
      expect(forkHistoryCompared(3000, 3060), '1 minute less than a usual day.');
      expect(forkHistoryCompared(7500, 3600), '1 hour 5 minutes more than a usual day.');
      expect(forkHistoryCompared(3610, 3600), 'About the same as a usual day.');
    });
  });

  group('timeline', () {
    test('sessions run oldest first in the account zone with progress matched by id', () {
      final sessions = forkHistorySessions(
        [
          {
            'id': 2,
            'bookId': 10,
            'bookTitle': 'Later',
            'mediaBucket': 'listening',
            'sourceBucket': 'android',
            'startedAt': '2026-11-06T02:00:00Z',
            'durationOnDaySeconds': 60,
          },
          {
            'id': 1,
            'bookId': 11,
            'bookTitle': 'Sooner',
            'mediaBucket': 'reading',
            'sourceBucket': 'ios',
            'startedAt': '2026-11-06T01:00:00Z',
            'durationOnDaySeconds': 33,
          },
          {'id': 3, 'bookId': 11, 'startedAt': 'not a date'},
        ],
        [
          {'id': 1, 'progressDelta': 2.34},
          {'id': 2, 'progressDelta': 0.01},
        ],
        const Duration(hours: -5),
        details: {
          1: {'id': 'bo-session-1'},
        },
      );
      expect(sessions.map((s) => s.id), [1, 2]);
      expect(sessions.first.startedAt.hour, 20);
      expect(sessions.first.progressLabel, '+2.3%');
      expect(sessions.first.detail, {'id': 'bo-session-1'});
      expect(sessions.first.listening, isFalse);
      expect(sessions.last.progressLabel, isNull);
      expect(sessions.last.listening, isTrue);
    });

    test('a day adds up its sessions and counts each book once', () {
      ForkHistorySession s(int id, String book, bool listening, num seconds) => ForkHistorySession(
        id: id,
        bookId: book,
        listening: listening,
        startedAt: DateTime.utc(2026),
        seconds: seconds,
      );
      final day = ForkHistoryDay(
        day: '2026-01-01',
        sessions: [s(1, 'a', true, 10), s(2, 'a', false, 20), s(3, 'b', false, 5)],
      );
      expect(day.seconds, 35);
      expect(day.listeningSeconds, 10);
      expect(day.readingSeconds, 25);
      expect(day.books, 2);
    });

    test('a falling percent keeps its sign', () {
      expect(
        ForkHistorySession(
          id: 1,
          bookId: 'a',
          listening: false,
          startedAt: DateTime.utc(2026),
          seconds: 1,
          progressDelta: -3.1,
        ).progressLabel,
        '-3.1%',
      );
    });

    test('each book is one row per hour, the night before at midnight', () {
      ForkHistorySession s(int id, String book, int day, int hour) => ForkHistorySession(
        id: id,
        bookId: book,
        listening: id != 3,
        startedAt: DateTime.utc(2026, 11, day, hour, id),
        seconds: 60,
        progressDelta: id == 2 ? null : 1.5,
      );
      final entries = forkHistoryEntries([
        s(0, 'a', 5, 22),
        s(1, 'a', 6, 0),
        s(2, 'a', 6, 1),
        s(3, 'b', 6, 1),
        s(4, 'a', 6, 1),
      ], '2026-11-06');
      expect(entries.map((e) => e.sessions.map((x) => x.id).toList()), [
        [0, 1],
        [2, 4],
        [3],
      ]);
      expect(entries[1].seconds, 120);
      expect(entries[1].progressDelta, 1.5);
      expect(entries[1].summary.id, 2);
      expect(entries[2].listening, isFalse);
    });

    test('marks follow length within bounds', () {
      expect(forkHistoryMarkHeight(1), 6);
      expect(forkHistoryMarkHeight(240), 24);
      expect(forkHistoryMarkHeight(36000), 46);
    });
  });

  group('forkHistoryReadDayGroups', () {
    const read = ForkHistoryRead(
      id: 674,
      bookId: 2601,
      title: 'Paradise',
      startedOn: '2025-05-30',
      endedOn: '2025-05-31',
      sessions: 3,
    );
    Map<String, dynamic> row(int id, String at, {int? attempt = 674, String format = 'm4b'}) => {
      'id': id,
      'startedAt': at,
      'endedAt': at,
      'durationSeconds': 600,
      'progressDelta': 1.5,
      'format': format,
      'source': 'android',
      'attemptId': attempt,
    };

    test('keeps only this read, by account day, newest day first', () {
      final days = forkHistoryReadDayGroups(read, [
        row(1, '2025-05-30T18:10:00Z'),
        row(2, '2025-05-31T03:00:00Z'), // 23:00 on the 30th in UTC-4
        row(3, '2025-05-31T20:00:00Z', format: 'epub'),
        row(4, '2025-05-31T21:00:00Z', attempt: 675),
      ], const Duration(hours: -4));
      expect(days.map((d) => d.day), ['2025-05-31', '2025-05-30']);
      expect(days[1].sessions.map((s) => s['id']), [1, 2]);
      expect(days[0].sessions.single['mediaBucket'], 'reading');
      expect(days[1].sessions.first['mediaBucket'], 'listening');
      expect(days[1].sessions.first['durationOnDaySeconds'], 600);
      expect(days[1].sessions.first['bookTitle'], 'Paradise');
    });

    test('only rows tagged with this read count, and a listened ebook is listening', () {
      final days = forkHistoryReadDayGroups(read, [
        row(1, '2025-05-30T12:00:00Z', attempt: null),
        {...row(2, '2025-05-30T13:00:00Z', format: 'epub'), 'sessionType': 'listen'},
        {...row(3, '2025-05-30T14:00:00Z', format: 'epub'), 'sessionType': 'read'},
      ], Duration.zero);
      expect(days.single.sessions.map((s) => s['id']), [2, 3]);
      expect(days.single.sessions.map((s) => s['mediaBucket']), ['listening', 'reading']);
    });

    test('rows with no read tagged give no days, not the rows dated within the read', () {
      final days = forkHistoryReadDayGroups(read, [
        row(1, '2025-05-30T12:00:00Z', attempt: null),
        row(2, '2025-05-31T12:00:00Z', attempt: null),
      ], Duration.zero);
      expect(days, isEmpty);
    });

    test('after a session change the read counts what its days hold', () {
      final before = ForkHistoryRead(id: 9, sessions: 3, seconds: 900, rating: 4);
      final days = [
        ForkHistoryDay(
          day: '2025-05-31',
          sessions: [
            ForkHistorySession(id: 1, bookId: '5', listening: true, startedAt: DateTime(2025, 5, 31, 9), seconds: 300),
          ],
        ),
        ForkHistoryDay(
          day: '2025-05-30',
          sessions: [
            ForkHistorySession(id: 2, bookId: '5', listening: true, startedAt: DateTime(2025, 5, 30, 9), seconds: 200),
          ],
        ),
      ];
      final after = before.withTime(days);
      expect((after.sessions, after.seconds, after.rating), (2, 500, 4));
    });
  });

  group('year', () {
    test('reads finished the same day keep the newest id first, whatever the sort', () {
      final reads = [for (var i = 1; i <= 60; i++) ForkHistoryRead(id: i, endedOn: '2026-03-0${i % 2 + 1}')];
      final newest = forkHistoryYearReads(reads, ForkYearSort.newest, ForkYearFilter.all);
      expect(newest.take(30).map((r) => r.id), [for (var i = 59; i >= 1; i -= 2) i]);
      expect(newest.skip(30).map((r) => r.id), [for (var i = 60; i >= 2; i -= 2) i]);
      final rating = forkHistoryYearReads(reads, ForkYearSort.rating, ForkYearFilter.all);
      expect(rating.map((r) => r.id), newest.map((r) => r.id));
    });

    test('the sheet always offers this year and the shown one', () {
      final summary = ForkHistoryYearSummary.fromJson(2026, {
        'years': [
          {'year': 2025, 'reads': 43},
          {'year': 2023, 'reads': 71},
        ],
      });
      expect(forkHistoryYearChoices(summary, 2027), [
        (year: 2027, reads: null),
        (year: 2026, reads: null),
        (year: 2025, reads: 43),
        (year: 2023, reads: 71),
      ]);
    });
  });
}
