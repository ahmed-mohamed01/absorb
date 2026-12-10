import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/offline_library_cache_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  BookOrbitApiService api([MockClientHandler? handler]) => BookOrbitApiService(
    baseUrl: 'https://bookorbit.test',
    token: 't',
    httpClient: MockClient(handler ?? (_) async => http.Response('{}', 404)),
  );

  // The offline cache builds cover URLs with the saved list's cover
  // version; the grid and the sheet build them with `getCoverUrl` from the
  // version registered off that same list. They must be the same string, or
  // the cached covers are never found.
  test('cover URLs are the ones the grid and the sheet ask for', () {
    final a = api();
    const id = '555001';
    const cv = 'audio:2026-01-01T00:00:00Z:2026-01-02T00:00:00Z';
    a.forkRememberCovers([
      {
        'id': id,
        'bookOrbit': {'coverVersion': cv},
      },
    ]);
    for (final slot in ['audio', 'ebook']) {
      expect(
        a.forkThumbnailUrl(id, slot, cv),
        a.getCoverUrl(id, width: 400, coverSlot: slot),
      );
    }
    expect(
      a.forkThumbnailUrl(id, 'audio', cv),
      a.getCoverUrl(id, coverRatio: 1),
    );
    expect(
      a.forkThumbnailUrl(id, 'ebook', cv),
      a.getCoverUrl(id, coverRatio: 2 / 3),
    );
  });

  test('a single-cover book is asked for in its one slot', () {
    final a = api();
    expect(a.forkOnlyCoverSlotOf('audio:2026-01-01:-'), 'audio');
    expect(a.forkOnlyCoverSlotOf('ebook:-:2026-01-01'), 'audio');
    expect(a.forkOnlyCoverSlotOf('audio:a:b'), isNull);
    expect(
      forkOfflineCoverSlots(
        onlySlot: a.forkOnlyCoverSlotOf('audio:2026-01-01:-'),
        both: false,
        frame: 2 / 3,
        listSlot: () => 'ebook',
      ),
      ['audio'],
    );
  });

  test('a book gone from the server reads as null, not an error', () async {
    final a = api((_) async => http.Response('{"message":"nope"}', 404));
    expect(await a.forkOfflineDetail('404404'), isNull);
  });

  test('a detail is mapped as the sheet reads it', () async {
    final a = api((req) async {
      if (req.url.path.endsWith('/books/777')) {
        return http.Response(
          jsonEncode({
            'id': 777,
            'title': 'Offline Book',
            'description': 'Kept for later',
            'files': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    });
    final item = await a.forkOfflineDetail('777');
    expect(item?['id'], '777');
    final metadata = (item?['media'] as Map)['metadata'] as Map;
    expect(metadata['title'], 'Offline Book');
    expect(metadata['description'], 'Kept for later');
  });

  // A run passes every book of the account through here: none may land in
  // the sheet seeds (2,000 at most), or Home's cards with their progress
  // would be pushed out.
  test('a run keeps nothing in memory', () async {
    final a = api((req) async {
      if (req.url.path.endsWith('/books/888')) {
        return http.Response(
          jsonEncode({
            'id': 888,
            'title': 'Not Kept',
            'coverAspectRatio': '1/1',
            'files': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    });
    final item = await a.forkOfflineDetail('888');
    expect((item?['media'] as Map)['coverAspectRatio'], 1.0);
    expect(forkCachedBookOrbitItem('888'), isNull);
  });

  group('covers', () {
    const url = 'https://bookorbit.test/api/v1/books/1/thumbnail?medium=audio';
    BookOrbitApiService answering(int status, {String type = 'image/jpeg'}) =>
        api(
          (_) async => http.Response.bytes(
            status == 200 ? [1, 2, 3] : const [],
            status,
            headers: {'content-type': type},
          ),
        );

    test('an image is handed back', () async {
      final got = await answering(200).forkOfflineCoverBytes(url);
      expect(got?.bytes, [1, 2, 3]);
      expect(got?.type, 'image/jpeg');
    });

    test('no cover answers null, to wait a day', () async {
      expect(await answering(404).forkOfflineCoverBytes(url), isNull);
      expect(
        await answering(200, type: 'text/html').forkOfflineCoverBytes(url),
        isNull,
      );
    });

    test('the server in trouble throws, to be tried next run', () async {
      for (final status in [401, 403, 500, 503]) {
        await expectLater(
          answering(status).forkOfflineCoverBytes(url),
          throwsA(isA<Exception>()),
          reason: '$status',
        );
      }
    });
  });
}
