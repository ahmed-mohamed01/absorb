import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/widgets/fork/series_tile_items.dart';
import 'package:absorb/widgets/series_books_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BookOrbitApiService.clearCaches();
  });

  test(
    'series tiles pass IDs only when complete and server order is unnecessary',
    () {
      const ids = ['1', '2'];
      expect(forkSeriesTileItemIds(ids, 2, true), isEmpty);
      expect(forkSeriesTileItemIds(ids, 3, false), isEmpty);
      expect(forkSeriesTileItemIds(ids, 2, false), same(ids));
      expect(forkSeriesTileItemIds(ids, 1, false), same(ids));
    },
  );

  for (final features in <List<String>>[
    [],
    ['series-units'],
  ]) {
    test('server order follows cached features $features', () async {
      const baseUrl = 'https://series-order.test';
      final api = BookOrbitApiService(
        baseUrl: baseUrl,
        token: 'test',
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode(switch (request.url.path) {
              '/api/v1/auth/me' => {
                'permissions': ['book_request_access'],
              },
              '/api/v1/app-info' => {'version': '3.10.0', 'features': features},
              _ => throw StateError('Unexpected request ${request.url.path}'),
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      expect(api.forkSeriesNeedsServerOrder, isFalse);
      await api.bookRequestAccess(); // Populates the app-info feature cache.
      expect(api.forkSeriesNeedsServerOrder, features.contains('series-units'));
      expect(
        ApiService(baseUrl: baseUrl, token: 'test').forkSeriesNeedsServerOrder,
        isFalse,
      );
    });
  }

  Future<List<Map<String, dynamic>>> booksFromServer(
    List<Map<String, dynamic>> cards,
  ) async {
    final api = BookOrbitApiService(
      baseUrl: 'https://series-order.test',
      token: 'test',
      httpClient: MockClient((request) async {
        if (request.url.path != '/api/v1/series/10/books')
          return http.Response('{}', 404);
        return http.Response(
          jsonEncode({'items': cards, 'total': cards.length}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final series = await api.getSeries('10', libraryId: '1');
    return (series!['books'] as List).cast<Map<String, dynamic>>();
  }

  Map<String, dynamic> card(
    int id,
    String sequence, {
    String? unit,
    String? run,
    bool stamp = true,
  }) => {
    'id': id,
    'title': 'Book $id',
    'seriesName': 'Series',
    'seriesIndex': sequence,
    if (stamp) 'seriesUnit': unit,
    if (run != null) 'seriesVolumeIndex': run,
  };

  Map seriesFields(Map item) => item['media']['metadata']['series'] as Map;

  test(
    'volumes and chapters with restarted numbering keep their server positions',
    () async {
      final books = await booksFromServer([
        card(1, '1', unit: 'volume'),
        card(2, '2', unit: 'volume'),
        card(3, '3', unit: 'volume'),
        card(4, '1', unit: 'chapter', run: '2'),
        card(5, '2', unit: 'chapter', run: '2'),
        card(6, '1', unit: 'chapter', run: '3'),
      ]);
      expect(seriesFields(books.last), containsPair('run', '3'));
      expect(books.map((book) => seriesFields(book)['forkOrder']), [
        0,
        1,
        2,
        3,
        4,
        5,
      ]);
      final reordered = books.reversed.toList();
      expect(forkSortSeriesBooksByServerOrder(reordered), isTrue);
      expect(reordered.map((book) => book['id']), [
        '1',
        '2',
        '3',
        '4',
        '5',
        '6',
      ]);
    },
  );

  test(
    'unclassified and volume-only books fall through to sequence sorting',
    () async {
      final books = await booksFromServer([
        card(2, '2', unit: 'volume'),
        card(1, '1'),
      ]);
      expect(seriesFields(books.first), containsPair('forkOrder', 0));
      expect(forkSortSeriesBooksByServerOrder(books), isFalse);
      expect(books.map((book) => book['id']), ['2', '1']);
    },
  );

  test(
    'older cards have no server order stamp and fall through to sequence sorting',
    () async {
      final books = await booksFromServer([
        card(2, '2', stamp: false),
        card(1, '1', stamp: false),
      ]);
      expect(seriesFields(books.first), isNot(contains('forkOrder')));
      expect(forkSortSeriesBooksByServerOrder(books), isFalse);
    },
  );
}
