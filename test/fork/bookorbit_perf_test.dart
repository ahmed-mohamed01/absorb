import 'dart:async';
import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/perf_caches.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A BookOrbit server with one book on the continue-listening scroller that
/// counts every request it gets.
class _Server {
  final Map<String, int> hits = {};

  /// Holds the first `GET /books/1` until it completes, as a slow network would.
  Completer<void>? holdFirstDetail;
  var listening = [
    {'id': 1, 'title': 'Anathem', 'libraryId': 3, 'authors': ['Neal Stephenson'], 'durationSeconds': 100, 'progress': 10},
  ];

  http.Client get client => MockClient((req) async {
        final path = '${req.method} ${req.url.path}';
        hits[path] = (hits[path] ?? 0) + 1;
        // The Dashboard reads the user's shelf config first; none synced here.
        if (req.url.path.endsWith('/auth/me')) {
          return http.Response(jsonEncode({'settings': {}}), 200, headers: {'content-type': 'application/json'});
        }
        if (req.url.path.endsWith('/dashboard/scrollers/continue-listening')) {
          return http.Response(jsonEncode({'books': listening}), 200, headers: {'content-type': 'application/json'});
        }
        if (req.url.path.endsWith('/dashboard/scrollers/continue-reading')) {
          return http.Response(jsonEncode({'books': []}), 200, headers: {'content-type': 'application/json'});
        }
        if (req.method == 'PATCH' && req.url.path.endsWith('/books/1/status')) {
          listening = [];
          return http.Response('{}', 200, headers: {'content-type': 'application/json'});
        }
        if (req.method == 'GET' && req.url.path.endsWith('/books/1')) {
          final hold = holdFirstDetail;
          holdFirstDetail = null;
          if (hold != null) await hold.future;
          return http.Response(
              jsonEncode({'id': 1, 'title': 'Anathem', 'libraryId': 3, 'authors': [{'id': 1, 'name': 'Neal Stephenson'}], 'files': []}),
              200, headers: {'content-type': 'application/json'});
        }
        if (req.method == 'GET' && req.url.path.endsWith('/books/1/progress')) {
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }
        if (req.url.path.endsWith('/read-aloud-jobs/j1')) {
          return http.Response(
              jsonEncode({'id': 'j1', 'bookId': 1, 'status': 'processing', 'progress': 40}), 200,
              headers: {'content-type': 'application/json'});
        }
        return http.Response('{"message":"not found"}', 404);
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  setUp(forkPerfTestReset);

  BookOrbitApiService api(_Server s) => BookOrbitApiService(baseUrl: 'https://bookorbit.test', token: 't', httpClient: s.client);

  group('shelf cards', () {
    test('six shelves at once cost one scroller request each, and a write drops them', () async {
      final s = _Server();
      final a = api(s);
      final shelves = await Future.wait([
        for (var i = 0; i < 6; i++)
          a.getPersonalizedView(BookOrbitApiService.dashboardLibraryId, shelves: ['continue-listening'], limit: 5 + i),
      ]);
      expect(shelves.every((v) => v != null && v.length == 1), isTrue);
      expect(s.hits['GET /api/v1/dashboard/scrollers/continue-listening'], 1);
      expect(s.hits['GET /api/v1/dashboard/scrollers/continue-reading'], 1);

      // Marking the book read must show on the next Home load, not 20 s later.
      expect(await a.setReadStatus('1', 'read'), isTrue);
      final after = await a.getPersonalizedView(BookOrbitApiService.dashboardLibraryId, shelves: ['continue-listening'], limit: 5);
      expect(after, isEmpty);
      expect(s.hits['GET /api/v1/dashboard/scrollers/continue-listening'], 2);
    });
  });

  group('a book sheet opening', () {
    test('getting ready and opening read the book once', () async {
      final s = _Server();
      final a = api(s);
      // Tapped: the sheet's reads start at once...
      forkWarmBookSheet(a, '1');
      // ...the sync data reads the book while the sheet gets ready...
      await a.positionSyncBookInfo(1);
      await a.positionSyncProgress(1);
      // ...and the sheet's own load, a moment later, takes the same answers.
      final item = await a.getLibraryItem('1');
      expect((item!['media'] as Map)['metadata']['title'], 'Anathem');
      expect(s.hits['GET /api/v1/books/1'], 1);
      expect(s.hits['GET /api/v1/books/1/progress'], 1);
    });

    test('a write in between makes the next read ask again', () async {
      final s = _Server();
      final a = api(s);
      forkWarmBookSheet(a, '1');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await a.setReadStatus('1', 'read'), isTrue);
      await a.getLibraryItem('1');
      expect(s.hits['GET /api/v1/books/1'], 2);
    });

    test('a read after a write does not join a read started before it', () async {
      final s = _Server()..holdFirstDetail = Completer<void>();
      final a = api(s);
      final hold = s.holdFirstDetail!;
      final before = a.getLibraryItem('1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await a.setReadStatus('1', 'read'), isTrue);
      final after = a.getLibraryItem('1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      hold.complete();
      await Future.wait([before, after]);
      expect(s.hits['GET /api/v1/books/1'], 2);
    });

    test('watchlist and Book Dock books start nothing', () async {
      final s = _Server();
      final a = api(s);
      forkWarmBookSheet(a, 'watch-1');
      forkWarmBookSheet(a, 'dock-1');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(s.hits, isEmpty);
    });
  });

  group('read-aloud job polls', () {
    test('two watchers polling one job share one request, and each answer is broadcast', () async {
      final s = _Server();
      final a = api(s);
      final heard = <Map<String, dynamic>>[];
      final sub = ForkReadAloudJobs.updates.listen(heard.add);
      // The page's position sync, then upstream's File info panel a moment later.
      final fork = await a.readAloudJob('j1');
      final upstream = await a.readAlongJob('j1');
      expect(fork?.progress, 40);
      expect(upstream.job?.id, 'j1');
      expect(s.hits['GET /api/v1/read-aloud-jobs/j1'], 1);
      // The shared answer is taken once; the next poll asks again.
      await a.readAloudJob('j1');
      expect(s.hits['GET /api/v1/read-aloud-jobs/j1'], 2);
      await Future<void>.delayed(Duration.zero);
      expect(heard.length, 2);
      expect(heard.first['bookId'], 1);
      await sub.cancel();
    });

    test('a poll after a write asks again instead of taking the answer from before', () async {
      final s = _Server();
      final a = api(s);
      await a.readAloudJob('j1');
      expect(await a.setReadStatus('1', 'read'), isTrue);
      await a.readAlongJob('j1');
      expect(s.hits['GET /api/v1/read-aloud-jobs/j1'], 2);
    });
  });

  group('forkCachedBookOrbitItem', () {
    test('nothing cached, nothing seeded', () {
      expect(forkCachedBookOrbitItem('9'), isNull);
    });

    test('the last card seeds the sheet when no detail was fetched', () {
      forkPerfTestRemember({'id': '9', 'media': {'metadata': {'title': 'Card'}}, 'userMediaProgress': {'progress': 0.4}});
      final seed = forkCachedBookOrbitItem('9')!;
      expect((seed['media'] as Map)['metadata']['title'], 'Card');
    });

    test('a fetched detail seeds the full item and keeps the card\'s progress', () {
      forkPerfTestRemember({'id': '9', 'media': {'metadata': {'title': 'Card'}}, 'userMediaProgress': {'progress': 0.4}});
      forkPerfTestSeedDetail('9', {
        'id': 9,
        'title': 'Detail',
        'libraryId': 3,
        'authors': [{'id': 1, 'name': 'A'}],
        'description': 'Full',
        'files': [],
      });
      final seed = forkCachedBookOrbitItem('9')!;
      expect((seed['media'] as Map)['metadata']['title'], 'Detail');
      expect((seed['media'] as Map)['metadata']['description'], 'Full');
      expect((seed['userMediaProgress'] as Map)['progress'], 0.4);
    });
  });

  group('one cover URL per single-cover book', () {
    const t = '2026-11-04T23:10:28.764Z';
    test('a book with only its face cover asks for that slot', () {
      expect(forkPerfTestOnlyCoverSlot('audio:$t:-'), 'audio');
      expect(forkPerfTestOnlyCoverSlot('ebook:$t:-'), 'ebook');
    });
    test('a book with only its other cover asks for the other slot', () {
      expect(forkPerfTestOnlyCoverSlot('audio:-:$t'), 'ebook');
      expect(forkPerfTestOnlyCoverSlot('ebook:-:$t'), 'audio');
    });
    test('two covers, none, or a legacy version leave the choice to the caller', () {
      expect(forkPerfTestOnlyCoverSlot('audio:$t:$t'), isNull);
      expect(forkPerfTestOnlyCoverSlot('audio:-:-'), isNull);
      expect(forkPerfTestOnlyCoverSlot('legacy:$t'), isNull);
      expect(forkPerfTestOnlyCoverSlot(null), isNull);
    });
  });
}
