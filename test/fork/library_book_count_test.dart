import 'package:absorb/services/fork/library_book_count.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _series(Object? numBooks) => {
  'id': 's',
  'collapsedSeries': {'id': '1', 'numBooks': numBooks},
};

void main() {
  group('forkBooksBehind', () {
    test('a series tile counts its books and a book counts once', () {
      expect(
        forkBooksBehind([
          {'id': 'a'},
          _series(6),
          {'id': 'b'},
          _series(3),
        ]),
        11,
      );
    });

    test('a series tile with no usable count still counts once', () {
      expect(forkBooksBehind([_series(0), _series(null), _series('4')]), 3);
    });
  });

  group('forkCollapsedBookCount', () {
    test('counts books, not tiles, while pages are still loading', () {
      final count = forkCollapsedBookCount(
        bookTotal: 1800,
        tileTotal: 931,
        loadedBooks: 57,
        hasMore: true,
      );
      expect(count, (loaded: 57, total: 1800));
    });

    test('keeps upstream text until the book total is known', () {
      expect(
        forkCollapsedBookCount(
          bookTotal: null,
          tileTotal: 931,
          loadedBooks: 57,
          hasMore: true,
        ),
        isNull,
      );
    });

    test('a fully loaded listing needs no answer from the server', () {
      final count = forkCollapsedBookCount(
        bookTotal: null,
        tileTotal: 931,
        loadedBooks: 1800,
        hasMore: false,
      );
      expect(count, (loaded: 1800, total: 1800));
    });

    test('keeps upstream text when no series is folded', () {
      expect(
        forkCollapsedBookCount(
          bookTotal: 931,
          tileTotal: 931,
          loadedBooks: 80,
          hasMore: true,
        ),
        isNull,
      );
    });

    test('never shows more loaded than there are', () {
      final count = forkCollapsedBookCount(
        bookTotal: 1800,
        tileTotal: 931,
        loadedBooks: 1803,
        hasMore: false,
      );
      expect(count, (loaded: 1800, total: 1800));
    });
  });

  group('ForkBookTotals', () {
    test('keeps the answer and says when it changed', () async {
      final totals = ForkBookTotals();
      expect(totals['6|null'], isNull);
      expect(await totals.refresh('6|null', () async => 1800), isTrue);
      expect(totals['6|null'], 1800);
      expect(await totals.refresh('6|null', () async => 1800), isFalse);
      expect(await totals.refresh('6|null', () async => 1801), isTrue);
      expect(totals['6|null'], 1801);
      expect(totals['3|null'], isNull, reason: 'each listing has its own');
    });

    test('counts the loaded books once per load', () {
      final totals = ForkBookTotals();
      final items = [_series(6), {'id': 'a'}];
      expect(totals.loadedBooks(items, 1), 7);
      items[0] = _series(2);
      expect(totals.loadedBooks(items, 1), 7, reason: 'same load and length');
      expect(totals.loadedBooks(items, 2), 3, reason: 'a new load recounts');
      items.add({'id': 'b'});
      expect(totals.loadedBooks(items, 2), 4, reason: 'a new length recounts');
    });

    test('a failed ask keeps the last answer', () async {
      final totals = ForkBookTotals();
      await totals.refresh('6|null', () async => 1800);
      expect(await totals.refresh('6|null', () async => null), isFalse);
      expect(totals['6|null'], 1800);
    });
  });
}
