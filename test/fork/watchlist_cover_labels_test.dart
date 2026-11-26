import 'package:absorb/services/fork/watchlist_info.dart';
import 'package:absorb/widgets/fork/watchlist_cover_badges.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime fromToday(int days) {
    final now = DateTime.now().toUtc();
    return DateTime.utc(now.year, now.month, now.day).add(Duration(days: days));
  }

  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  group('compact release label', () {
    test('keeps relative days', () {
      expect(
        WatchlistInfo.releaseLabel(fromToday(12), compact: true),
        'in 12 days',
      );
    });

    test('drops the year within a year of today', () {
      final d = fromToday(200);
      expect(
        WatchlistInfo.releaseLabel(d, compact: true),
        '${months[d.month - 1]} ${d.day}',
      );
    });

    test('drops the day further out', () {
      final d = fromToday(500);
      expect(
        WatchlistInfo.releaseLabel(d, compact: true),
        '${months[d.month - 1]} ${d.year}',
      );
    });
  });

  group('series line', () {
    WatchlistInfo info(Map<String, dynamic> work) => WatchlistInfo.of({
      'watchlist': {
        'work': work,
        'formats': ['ebook'],
      },
    })!;

    test('number and name', () {
      expect(
        info({'seriesName': 'Path of Ascension', 'seriesIndex': 13}).seriesLine,
        '#13 · Path of Ascension',
      );
    });

    test('name alone without a number', () {
      expect(info({'seriesName': 'Bobiverse'}).seriesLine, 'Bobiverse');
    });

    test('none outside a series', () {
      expect(info({'seriesName': ' '}).seriesLine, isNull);
      expect(info({}).seriesLine, isNull);
    });
  });

  group('date pill width', () {
    // Next year, so the full date always carries a year the compact one drops.
    final now = DateTime.now().toUtc();
    final d = DateTime.utc(now.year + 1, 12, 15);
    String iso(DateTime t) =>
        '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    final item = {
      'watchlist': {
        'formats': ['ebook'],
        'releases': {
          'ebook': {'releaseDate': iso(d)},
        },
        'work': {'title': 'T'},
      },
    };
    final full = WatchlistInfo.of(item)!.cardBadge!;
    final compact = WatchlistInfo.of(item)!.cardBadgeCompact!;

    Future<void> pump(WidgetTester tester, double width) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            height: 108,
            child: Stack(children: [WatchlistCoverBadges(item: item)]),
          ),
        ),
      ),
    );

    testWidgets('a square cover shows the full date', (tester) async {
      await pump(tester, 140);
      expect(find.text(full), findsOneWidget);
    });

    testWidgets(
      'a narrow cover shows the compact date when the full one does not fit',
      (tester) async {
        await pump(tester, 40);
        expect(find.text(compact), findsOneWidget);
      },
    );
  });
}
