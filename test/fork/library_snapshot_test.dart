import 'dart:convert';

import 'package:absorb/services/fork/library_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('strip drops heavy keys at any depth and keeps the rest', () {
    final item = {
      'id': 'a',
      'media': {
        'coverPath': '/c.jpg',
        'chapters': [1, 2],
        'metadata': {'title': 'T', 'description': 'long'},
      },
      'books': [
        {
          'id': 'b',
          'media': {'tracks': [], 'duration': 3},
        },
      ],
    };
    expect(ForkLibrarySnapshot.strip(item), {
      'id': 'a',
      'media': {
        'coverPath': '/c.jpg',
        'metadata': {'title': 'T'},
      },
      'books': [
        {
          'id': 'b',
          'media': {'duration': 3},
        },
      ],
    });
  });

  test('headerOf reads the header from the first bytes', () {
    final text = jsonEncode({
      'v': ForkLibrarySnapshot.version,
      'savedAt': 1000,
      'total': 42,
      'kind': 'items',
      'data': List.filled(500, {'id': 'x'}),
    });
    final h = ForkLibrarySnapshot.headerOf(text.substring(0, 160))!;
    expect(h.total, 42);
    expect(h.savedAt.millisecondsSinceEpoch, 1000);
    expect(ForkLibrarySnapshot.headerOf('{"v":0,"savedAt":1}'), isNull);
  });

  test('isStale: missing, total moved, or older than a day', () {
    final now = DateTime(2026, 12, 9, 12);
    SnapshotData at(Duration age, int total) =>
        SnapshotData(savedAt: now.subtract(age), total: total, data: const []);
    expect(ForkLibrarySnapshot.isStale(null, now: now), isTrue);
    expect(
      ForkLibrarySnapshot.isStale(
        at(const Duration(hours: 1), 10),
        serverTotal: 10,
        now: now,
      ),
      isFalse,
    );
    expect(
      ForkLibrarySnapshot.isStale(
        at(const Duration(hours: 1), 10),
        serverTotal: 11,
        now: now,
      ),
      isTrue,
    );
    expect(
      ForkLibrarySnapshot.isStale(
        at(const Duration(hours: 25), 10),
        serverTotal: 10,
        now: now,
      ),
      isTrue,
    );
  });

  group('fillSeriesCovers', () {
    final items = [
      {
        'id': 'b1',
        'libraryId': 'L',
        'bookOrbit': {'coverVersion': 'v9'},
      },
    ];

    test('gives series books the cover version and library of their item', () {
      final out = ForkLibrarySnapshot.fillSeriesCovers([
        {
          'id': 's',
          'books': [
            {'id': 'b1', 'libraryId': '', 'media': {}},
            {'id': 'other', 'media': {}},
          ],
        },
      ], items);
      final books = (out.single as Map)['books'] as List;
      expect(books[0]['bookOrbit'], {'coverVersion': 'v9'});
      expect(books[0]['libraryId'], 'L');
      expect(books[1], {'id': 'other', 'media': {}});
    });

    test('keeps a version the book already has', () {
      final out = ForkLibrarySnapshot.fillSeriesCovers([
        {
          'books': [
            {
              'id': 'b1',
              'libraryId': 'X',
              'bookOrbit': {'coverVersion': 'v1'},
            },
          ],
        },
      ], items);
      final book = ((out.single as Map)['books'] as List).single as Map;
      expect(book['bookOrbit'], {'coverVersion': 'v1'});
      expect(book['libraryId'], 'X');
    });
  });
}
