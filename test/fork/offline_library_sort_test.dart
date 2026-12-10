import 'dart:convert';

import 'package:absorb/services/fork/library_snapshot.dart';
import 'package:absorb/services/fork/offline_library_sort.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> book(
  String id, {
  String? title,
  String? author,
  num? year,
  num addedAt = 0,
  num? size,
}) => {
  'id': id,
  'addedAt': addedAt,
  'size': ?size,
  'media': {
    'metadata': {
      'title': ?title,
      'authorName': ?author,
      'publishedYear': ?year,
    },
  },
};

List<String> ids(List<Map<String, dynamic>> l) => [
  for (final e in l) e['id'] as String,
];

void main() {
  group('forkSortItems', () {
    test('title sorts ignoring case, both directions', () {
      final items = [book('a', title: 'beta'), book('b', title: 'Alpha')];
      forkSortItems(items, key: 'title', ascending: true);
      expect(ids(items), ['b', 'a']);
      forkSortItems(items, key: 'title', ascending: false);
      expect(ids(items), ['a', 'b']);
    });

    test('ties fall back to newest added first', () {
      final items = [
        book('old', author: 'X', addedAt: 1),
        book('new', author: 'X', addedAt: 9),
      ];
      forkSortItems(items, key: 'authorName', ascending: true);
      expect(ids(items), ['new', 'old']);
      forkSortItems(items, key: 'authorName', ascending: false);
      expect(ids(items), ['new', 'old']);
    });

    test('number keys read item, media or metadata, string or missing', () {
      final items = [
        book('a', year: 2001),
        {
          'id': 'b',
          'media': {
            'metadata': {'publishedYear': '1999'},
          },
        },
        book('c'),
      ];
      forkSortItems(items, key: 'publishedYear', ascending: true);
      expect(ids(items), ['c', 'b', 'a']);
      expect(forkItemNumber(book('s', size: 5), 'size'), 5);
    });

    test('a number function overrides the key', () {
      final items = [book('a'), book('b')];
      final rank = {'a': 2, 'b': 1};
      forkSortItems(
        items,
        key: 'title',
        ascending: true,
        number: (i) => rank[i['id']]!,
      );
      expect(ids(items), ['b', 'a']);
    });
  });

  group('forkSortSeries', () {
    test('name uses nameIgnorePrefix when present', () {
      final series = [
        {'id': '1', 'name': 'The Zebra', 'nameIgnorePrefix': 'Zebra'},
        {'id': '2', 'name': 'Moon'},
      ];
      forkSortSeries(series, byAdded: false, ascending: true);
      expect(ids(series), ['2', '1']);
    });

    test('by added, ties by name', () {
      final series = [
        {'id': '1', 'name': 'b', 'addedAt': 5},
        {'id': '2', 'name': 'a', 'addedAt': 5},
        {'id': '3', 'name': 'c', 'addedAt': 9},
      ];
      forkSortSeries(series, byAdded: true, ascending: false);
      expect(ids(series), ['3', '2', '1']);
    });
  });

  test('series sort as the server: spaces and punctuation break ties only', () {
    final series = [
      {'id': '1', 'name': 'Abhorsen'},
      {'id': '2', 'name': 'A Song of Ice and Fire'},
      {'id': '3', 'name': '77 Shadow Street'},
      {'id': '4', 'name': 'A. Shaw'},
      {'id': '5', 'name': 'Absoliuti galia'},
    ];
    forkSortSeries(series, byAdded: false, ascending: true);
    expect(
      [for (final s in series) s['name']],
      [
        '77 Shadow Street',
        'Abhorsen',
        'Absoliuti galia',
        'A. Shaw',
        'A Song of Ice and Fire',
      ],
    );
  });

  group('forkOnPhoneEntries', () {
    dynamic strip(dynamic v) => ForkLibrarySnapshot.strip(v);

    test('uses the item the download kept, stripped', () {
      final session = jsonEncode({
        'libraryItem': {
          'id': 'a',
          'media': {
            'metadata': {'title': 'Kept'},
            'chapters': [1, 2],
          },
        },
      });
      final out = forkOnPhoneEntries([
        {'id': 'a', 'session': session, 'title': 'T', 'author': 'A'},
      ], strip);
      expect(out.single['media']['metadata']['title'], 'Kept');
      expect((out.single['media'] as Map).containsKey('chapters'), isFalse);
    });

    test('falls back to title and author on another id or bad JSON', () {
      final other = jsonEncode({
        'libraryItem': {'id': 'b'},
      });
      final out = forkOnPhoneEntries([
        {'id': 'a', 'session': other, 'title': 'T', 'author': 'A'},
        {'id': 'c', 'session': '{not json', 'title': null, 'author': null},
      ], strip);
      expect(out[0], {
        'id': 'a',
        'media': {
          'metadata': {'title': 'T', 'authorName': 'A'},
          'duration': 0,
        },
      });
      expect(out[1]['media']['metadata']['title'], '');
    });

    test('keeps a session\'s duration, so an audiobook is not an ebook', () {
      final out = forkOnPhoneEntries([
        {
          'id': 'a',
          'session': jsonEncode({'duration': 3600.5}),
          'title': 'T',
          'author': 'A',
        },
      ], strip);
      expect(out.single['media']['duration'], 3600.5);
    });

    test('runs in another isolate', () async {
      final out = await compute(_parse, [
        {'id': 'a', 'session': null, 'title': 'T', 'author': 'A'},
      ]);
      expect(out.single['id'], 'a');
    });
  });
}

List<Map<String, dynamic>> _parse(List<Map<String, String?>> l) =>
    forkOnPhoneEntries(l, ForkLibrarySnapshot.strip);
