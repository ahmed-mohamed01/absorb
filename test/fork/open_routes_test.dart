import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/open_routes_model.dart';
import 'package:absorb/services/scoped_prefs.dart';
import 'package:absorb/services/user_account_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The routes BookOrbit keeps for its official iOS app that Absorb used to
/// call, each answering as the real server does without an attestation.
final _guarded = RegExp(
  r'/books/files/\d+/progress$'
  r'|/smart-scopes/\d+/books$'
  r'|/user-statistics/activity-'
  r'|/uploads/capabilities$',
);

http.Response _ok(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// The day [utc] falls on at [offset] from UTC.
String _dayAt(DateTime utc, Duration offset) {
  final d = utc.toUtc().add(offset);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class _Server {
  _Server({this.features = const ['reading-progress'], this.guarded = true, this.appInfoFails = false});

  final List<String> features;
  final bool guarded;
  final bool appInfoFails;
  final List<String> calls = [];
  final List<Uri> urls = [];
  final List<Object?> bodies = [];

  /// By call: a body, or a function of the request's query giving one.
  final Map<String, Object> answers = {};

  /// By call: answer with this status instead.
  final Map<String, int> statuses = {};

  /// By call: answer with this status and body instead.
  final Map<String, (int, Object)> errors = {};

  /// By call: run this before answering.
  final Map<String, Future<void> Function()> before = {};

  http.Client get client => MockClient((req) async {
        final path = req.url.path.replaceFirst('/api/v1', '');
        final call = '${req.method} $path';
        calls.add(call);
        urls.add(req.url);
        await before[call]?.call();
        if (req.body.isNotEmpty) bodies.add(jsonDecode(req.body));
        if (path == '/app-info') {
          return appInfoFails ? _ok({'message': 'down'}, 500) : _ok({'version': '3.7.0', 'features': features});
        }
        if (_guarded.hasMatch(path) && guarded) {
          return _ok({'errorCode': 'APP_ATTEST_REQUIRED'}, 403);
        }
        final error = errors[call];
        if (error != null) return _ok(error.$2, error.$1);
        final status = statuses[call];
        if (status != null) return _ok({'message': 'refused'}, status);
        final answer = answers[call];
        if (answer is Object Function(Map<String, String>)) return _ok(answer(req.url.queryParameters));
        if (answer != null) return _ok(answer);
        if (req.method == 'DELETE') return http.Response('', 204);
        return _ok({'message': 'not found'}, 404);
      });

  bool get calledGuarded => calls.any((c) => _guarded.hasMatch(c));

  int count(String call) => calls.where((c) => c == call).length;
}

var _servers = 0;

int _weekNumber(DateTime t) {
  final w = forkIsoWeek(t);
  return w.year * 100 + w.week;
}

BookOrbitApiService _api(_Server s) => BookOrbitApiService(
      baseUrl: 'https://open-routes-${_servers++}.test',
      token: 't',
      httpClient: s.client,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BookOrbitApiService.clearCaches();
  });

  const epubBook = {
    'id': 1,
    'title': 'Anathem',
    'files': [
      {'id': 39, 'format': 'epub', 'fileName': 'a.epub', 'role': 'content'},
    ],
  };

  group('reading progress', () {
    test('an ebook save reaches the server through the open route', () async {
      final s = _Server()
        ..answers['GET /books/1'] = epubBook
        ..answers['PUT /reading-progress'] = {'results': []};
      final ok = await _api(s).updateEbookProgress('1', ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5);
      expect(ok, isTrue, reason: s.calls.join('\n'));
      expect(s.calledGuarded, isFalse);
      final write = ((s.bodies.last as Map)['writes'] as List).single as Map;
      expect(write['fileId'], 39);
      expect(write['percentage'], 50);
      expect(write['text'], {'cfi': 'epubcfi(/6/4)'});
    });

    test('a server without the open route falls back to the older one, and remembers', () async {
      final s = _Server(features: const ['other'], guarded: false)
        ..answers['GET /books/1'] = epubBook
        ..answers['POST /books/files/39/progress'] = const {};
      final api = _api(s);
      final ok = await api.updateEbookProgress('1', ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5);
      expect(ok, isTrue, reason: s.calls.join('\n'));
      expect(s.calls, contains('POST /books/files/39/progress'));
      await api.updateEbookProgress('1', ebookLocation: 'epubcfi(/6/8)', ebookProgress: 0.6);
      expect(s.count('PUT /reading-progress'), 1, reason: 'the second save goes straight to the older route');
    });

    test('a server whose features could not be read and has no open route still saves', () async {
      final s = _Server(appInfoFails: true, guarded: false)
        ..answers['GET /books/1'] = epubBook
        ..answers['POST /books/files/39/progress'] = const {};
      final ok = await _api(s).updateEbookProgress('1', ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5);
      expect(ok, isTrue, reason: s.calls.join('\n'));
      expect(s.calls, contains('POST /books/files/39/progress'));
    });

    test('a server whose features could not be read still gets the open route', () async {
      final s = _Server(appInfoFails: true)
        ..answers['GET /books/1'] = epubBook
        ..answers['PUT /reading-progress'] = {'results': []};
      final ok = await _api(s).updateEbookProgress('1', ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5);
      expect(ok, isTrue, reason: s.calls.join('\n'));
      expect(s.calledGuarded, isFalse);
    });

    test('a queued save says when it was made', () async {
      final s = _Server()
        ..answers['GET /books/1'] = epubBook
        ..answers['PUT /reading-progress'] = {'results': []};
      await _api(s).updateEbookProgress('1',
          ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5, editedAt: DateTime.utc(2026, 11, 8, 10));
      final write = ((s.bodies.last as Map)['writes'] as List).single as Map;
      expect(write['editedAt'], '2026-11-08T10:00:00.000Z');
    });

    test('a position the server kept as newer still clears the queue', () async {
      final s = _Server()
        ..answers['GET /books/1'] = epubBook
        ..answers['PUT /reading-progress'] = {
          'results': [
            {'fileId': 39, 'status': 'superseded'},
          ],
        };
      final api = _api(s);
      final ok = await api.updateEbookProgress('1',
          ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5, editedAt: DateTime.utc(2026, 11, 8, 10));
      expect(ok, isTrue);
      expect(api.lastEbookProgressStatus, 200);
    });

    test('the older route is never sent the time, which it would refuse', () async {
      final s = _Server(features: const ['other'], guarded: false)
        ..answers['GET /books/1'] = epubBook
        ..answers['POST /books/files/39/progress'] = const {};
      await _api(s).updateEbookProgress('1',
          ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5, editedAt: DateTime.utc(2026, 11, 8, 10));
      expect((s.bodies.last as Map).containsKey('editedAt'), isFalse);
    });

    group('a book merged into another', () {
      const merged = (404, {
        'message': 'Book was merged into another book',
        'errorCode': 'BOOK_MERGED',
        'errorMeta': {'targetBookId': 2},
      });
      const kept = {
        'id': 2,
        'title': 'Anathem',
        'files': [
          {'id': 39, 'format': 'epub', 'fileName': 'a.epub', 'role': 'content'},
        ],
      };

      test('a queued save lands on the book it went into, not dropped', () async {
        final s = _Server()
          ..errors['GET /books/1'] = merged
          ..answers['GET /books/2'] = kept
          ..answers['PUT /reading-progress'] = {'results': []};
        final api = _api(s);
        final ok = await api.updateEbookProgress('1', ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5);
        expect(ok, isTrue, reason: s.calls.join('\n'));
        expect(api.lastEbookProgressStatus, 200);
        expect(((s.bodies.last as Map)['writes'] as List).single['fileId'], 39);
      });

      test('a finished book is marked on the book it went into', () async {
        final s = _Server()
          ..errors['GET /books/1'] = merged
          ..answers['GET /books/2'] = kept
          ..answers['PUT /reading-progress'] = {'results': []}
          ..answers['PATCH /books/2/status'] = const {};
        await _api(s).updateEbookProgress('1', ebookLocation: 'epubcfi(/6/4)', ebookProgress: 1.0);
        expect(s.calls, contains('PATCH /books/2/status'));
        expect(s.calls, isNot(contains('PATCH /books/1/status')));
      });

      test('the reader\'s position check reads the book it went into', () async {
        final s = _Server()
          ..errors['GET /books/1'] = merged
          ..answers['GET /books/2'] = kept
          ..answers['GET /books/2/progress'] = [
            {'fileId': 39, 'cfi': 'epubcfi(/6/4)', 'percentage': 50},
          ];
        final position = await _api(s).getEbookPosition('1');
        expect(position?['ebookLocation'], 'epubcfi(/6/4)', reason: s.calls.join('\n'));
      });

      test('a reset clears the book it went into', () async {
        final s = _Server()
          ..errors['GET /books/1'] = merged
          ..answers['GET /books/2'] = {
            ...kept,
            'readStatus': {'status': 'reading'},
          }
          ..answers['GET /books/2/progress'] = [
            {'fileId': 39},
          ]
          ..answers['PATCH /books/2/status'] = const {};
        expect(await _api(s).resetProgress('1', 0), isTrue, reason: s.calls.join('\n'));
        expect(s.calls, containsAll(['DELETE /audiobooks/2/playback-state', 'DELETE /reading-progress/39']));
      });

      test('a book truly gone is still a 404, so the queue can drop it', () async {
        final s = _Server();
        final api = _api(s);
        expect(await api.updateEbookProgress('1', ebookLocation: 'epubcfi(/6/4)', ebookProgress: 0.5), isFalse);
        expect(api.lastEbookProgressStatus, 404);
      });
    });

    test('a reset clears every file and marks the book unread', () async {
      final s = _Server()
        ..answers['GET /books/1/progress'] = [
          {'fileId': 39},
          {'fileId': 40},
        ]
        ..answers['GET /books/1'] = {
          ...epubBook,
          'readStatus': {'status': 'reading'},
        }
        ..answers['PATCH /books/1/status'] = const {};
      expect(await _api(s).resetProgress('1', 0), isTrue, reason: s.calls.join('\n'));
      expect(s.calledGuarded, isFalse);
      expect(s.calls, containsAll(['DELETE /reading-progress/39', 'DELETE /reading-progress/40', 'PATCH /books/1/status']));
    });
  });

  group('Smart Scopes', () {
    test('a page of books comes from the query route', () async {
      final s = _Server()
        ..answers['POST /smart-scopes/5/books/query'] = {
          'items': [
            {'id': 1, 'title': 'Anathem', 'libraryId': 3},
          ],
          'total': 1,
        };
      final page = await _api(s).collectionBooksPage('scope-5', page: 2, size: 100);
      expect(page, hasLength(1));
      expect(s.calledGuarded, isFalse);
      expect(s.bodies.last, {
        'pagination': {'page': 2, 'size': 100},
      });
    });

    test('a whole scope is paged through the query route', () async {
      final s = _Server()
        ..answers['GET /smart-scopes/5'] = {'id': 5, 'name': 'Sci-fi'}
        ..answers['POST /smart-scopes/5/books/query'] = {
          'items': [
            for (var i = 0; i < 100; i++) {'id': i + 1, 'title': 'Book $i', 'libraryId': 3},
          ],
          'total': 150,
        };
      final scope = await _api(s).getCollection('scope-5');
      expect(s.calledGuarded, isFalse);
      expect(scope, isNotNull, reason: s.calls.join('\n'));
      expect(s.count('POST /smart-scopes/5/books/query'), greaterThan(1));
      expect((s.bodies.last as Map)['pagination'], containsPair('page', greaterThan(0)));
    });
  });

  group('Libraries', () {
    test('a new library sends nothing the server refuses', () async {
      final s = _Server()..answers['POST /libraries'] = {'id': 3, 'name': 'Audio', 'folders': <Object>[]};
      await _api(s).adminCreateLibrary(name: 'Audio', icon: 'book', folders: const ['/data'], organizationMode: 'book_per_file');
      expect(s.calls, contains('POST /libraries'));
      expect((s.bodies.last as Map).containsKey('type'), isFalse);
    });
  });

  group('Watchlist', () {
    test('a request that landed re-reads its author, without the removed route', () async {
      Map<String, Object> work(List<String> owned) => {
            'id': 'w1',
            'title': 'Anathem',
            'ownedFormats': owned,
            'requestIds': {'audiobook': 77},
            'requestStatuses': {'audiobook': 'importing'},
          };
      final s = _Server()
        ..answers['GET /monitored/authors/a1'] = {
          'author': {'id': 'a1', 'authorName': 'Neal Stephenson'},
          'works': [work(const [])],
        }
        ..answers['GET /book-requests/77'] = {'status': 'available', 'matchedBookId': 5};
      final api = _api(s);
      // The author sheet's read puts the work in the cache.
      await api.getAuthorById('watch-author-a1');
      final reads = s.count('GET /monitored/authors/a1');
      expect(reads, greaterThan(0), reason: s.calls.join('\n'));

      final first = await api.watchlistRequestStatus(77);
      expect(first?['refreshed'], isTrue, reason: s.calls.join('\n'));
      expect(s.count('GET /monitored/authors/a1'), reads + 1);
      expect(s.calls.where((c) => c.contains('by-book')), isEmpty);

      // The sheet polls while it waits: that doesn't read the author each time.
      final second = await api.watchlistRequestStatus(77);
      expect(second?['refreshed'], isFalse);
      expect(s.count('GET /monitored/authors/a1'), reads + 1);
    });

    test('a failed summary read keeps the Watchlist in the library list', () async {
      var now = DateTime(2026, 11, 15, 12);
      forkWatchNow = () => now;
      addTearDown(() => forkWatchNow = DateTime.now);
      final s = _Server()
        ..answers['GET /libraries'] = const []
        ..answers['GET /monitored'] = {'authors': 3}
        ..answers['GET /monitored/releases'] = {'total': 0};
      final api = _api(s);
      final first = await api.getLibraries();
      expect(first.where((l) => (l as Map)['id'] == ApiService.watchlistLibraryId), hasLength(1),
          reason: s.calls.join('\n'));
      now = now.add(const Duration(minutes: 6));
      s.statuses['GET /monitored'] = 503;
      final second = await api.getLibraries();
      expect(second.where((l) => (l as Map)['id'] == ApiService.watchlistLibraryId), hasLength(1),
          reason: 'a blip must not drop the library');
    });

    group('a request held by two authors', () {
      Map<String, Object> author(String id, String workId) => {
            'author': {'id': id, 'authorName': 'Author $id'},
            'works': [
              {
                'id': workId,
                'title': 'Work $workId',
                'ownedFormats': const <String>[],
                'requestIds': {'audiobook': 77},
                'requestStatuses': {'audiobook': 'importing'},
              },
            ],
          };

      Future<(BookOrbitApiService, _Server)> seeded() async {
        final s = _Server()
          ..answers['GET /monitored/authors/a1'] = author('a1', 'w1')
          ..answers['GET /monitored/authors/a2'] = author('a2', 'w2')
          ..answers['GET /book-requests/77'] = {'status': 'available', 'matchedBookId': 5};
        final api = _api(s);
        await api.getAuthorById('watch-author-a1');
        await api.getAuthorById('watch-author-a2');
        return (api, s);
      }

      test('one failing author re-read does not stop the other', () async {
        final (api, s) = await seeded();
        final reads = s.count('GET /monitored/authors/a2');
        s.statuses['GET /monitored/authors/a1'] = 500;
        final res = await api.watchlistRequestStatus(77);
        expect(res?['refreshed'], isTrue, reason: s.calls.join('\n'));
        expect(s.count('GET /monitored/authors/a2'), reads + 1);
      });

      test('an account switch forgets when the authors were re-read', () async {
        final (api, s) = await seeded();
        expect((await api.watchlistRequestStatus(77))?['refreshed'], isTrue);
        BookOrbitApiService.clearCaches();
        await api.getAuthorById('watch-author-a1');
        expect((await api.watchlistRequestStatus(77))?['refreshed'], isTrue, reason: s.calls.join('\n'));
      });
    });

    group('an account switch while the Watchlist loads', () {
      test('the old account\'s summary is not kept for the new one', () async {
        var switched = false;
        final s = _Server()
          ..answers['GET /libraries'] = const []
          ..answers['GET /monitored'] = {'authors': 3}
          ..answers['GET /monitored/releases'] = {'total': 0};
        s.before['GET /monitored'] = () async {
          if (switched) return;
          switched = true;
          BookOrbitApiService.clearCaches();
        };
        final api = _api(s);
        await api.getLibraries();
        await api.getLibraries();
        expect(s.count('GET /monitored'), 2, reason: s.calls.join('\n'));
      });

      test('the old account\'s shelf items are not kept for the new one', () async {
        var switched = false;
        final s = _Server()
          ..answers['GET /monitored'] = {'authors': 1}
          ..answers['GET /monitored/releases'] = {
            'total': 1,
            'items': [
              {
                'workId': 'w1',
                'format': 'audiobook',
                'status': 'needs_attention',
                'work': {'id': 'w1', 'title': 'Old account work'},
              },
            ],
          };
        s.before['GET /monitored/releases'] = () async {
          // The shelf's own page, not the library badge's count.
          if (switched || s.urls.last.queryParameters['size'] != '20') return;
          switched = true;
          BookOrbitApiService.clearCaches();
        };
        final api = _api(s);
        await api.getPersonalizedView(ApiService.watchlistLibraryId, shelves: ['watch-needs-you'], limit: 20);
        expect(await api.getLibraryItem('watch-w1'), isNull, reason: s.calls.join('\n'));
      });

      test('the old account\'s Dashboard settings are not kept for the new one', () async {
        var switched = false;
        final s = _Server()..answers['GET /auth/me'] = {'settings': <String, Object>{}};
        s.before['GET /auth/me'] = () async {
          if (switched) return;
          switched = true;
          BookOrbitApiService.clearCaches();
        };
        final api = _api(s);
        await api.getPersonalizedView(BookOrbitApiService.dashboardLibraryId, shelves: ['continue-listening'], limit: 5);
        expect(api.forkDashboardConfigured, isNull, reason: s.calls.join('\n'));
      });
    });

    test('the library list keeps the server libraries before the Watchlist', () async {
      final s = _Server()
        ..answers['GET /libraries'] = [
          {'id': 3, 'name': 'Books', 'folders': <Object>[]},
        ]
        ..answers['GET /monitored'] = {'authors': 1}
        ..answers['GET /monitored/releases'] = {'total': 0};
      final libs = await _api(s).getLibraries();
      expect([for (final l in libs) (l as Map)['id']], ['3', ApiService.watchlistLibraryId], reason: s.calls.join('\n'));
    });

    test('a request not matched to a book yet reads no author', () async {
      final s = _Server()..answers['GET /book-requests/88'] = {'status': 'available', 'matchedBookId': null};
      final res = await _api(s).watchlistRequestStatus(88);
      expect(res?['refreshed'], isFalse);
      expect(s.calls.where((c) => c.startsWith('GET /monitored/authors')), isEmpty);
    });
  });

  group('Book Dock', () {
    test('destinations come from the libraries, by folder name', () async {
      final s = _Server()
        ..answers['GET /auth/me'] = {
          'permissions': ['library_upload'],
        }
        ..answers['GET /libraries'] = [
          {
            'id': 3,
            'name': 'Audio',
            'folders': [
              {'id': 8, 'path': '/data/books/audio/'},
            ],
          },
        ];
      final api = _api(s);
      final out = await api.bookDockDestinations();
      expect(out.single.libraryName, 'Audio');
      expect(out.single.folderId, '8');
      expect(out.single.folderName, 'audio');
      // Upstream's flow: the guarded capabilities route is tried once a run.
      await api.bookDockDestinations();
      expect(s.count('GET /uploads/capabilities'), 1);
    });

    test('a folder at a root takes the library name, not a blank', () async {
      final s = _Server()
        ..answers['GET /auth/me'] = {
          'permissions': ['library_upload'],
        }
        ..answers['GET /libraries'] = [
          {
            'id': 3,
            'name': 'Audio',
            'folders': [
              {'id': 8, 'path': '/'},
            ],
          },
        ];
      expect((await _api(s).bookDockDestinations()).single.folderName, 'Audio');
    });

    test('an account that cannot upload has none', () async {
      final s = _Server()..answers['GET /auth/me'] = {'permissions': <String>[]};
      expect(await _api(s).bookDockDestinations(), isEmpty);
      expect(s.calls, isNot(contains('GET /libraries')));
    });
  });

  group('Stats', () {
    _Server statsServer() {
      final now = DateTime.now();
      final day = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      return _Server()
        ..answers['GET /user-statistics/daily-reading'] = [
          {'day': day, 'readingSeconds': 900, 'eventsCount': 2},
        ]
        ..answers['GET /user-statistics/session-timeline'] = {
          'items': [
            {
              'sessionId': 1,
              'bookId': 10,
              'bookTitle': 'Anathem',
              'bookFormat': 'm4b',
              'bookSource': 'android',
              'startedAt': now.toUtc().toIso8601String(),
              'endedAt': now.toUtc().toIso8601String(),
              'durationSeconds': 600,
            },
          ],
        }
        ..answers['GET /user-statistics/peak-hours'] = [
          {
            'hour': 8,
            'byFormat': {'M4B': 600, 'EPUB': 300},
          },
        ]
        ..answers['GET /user-statistics/summary'] = {'startedBooks': 4}
        ..answers['GET /auth/me'] = {
          'settings': <String, Object>{},
        };
    }

    test('the screen loads without a guarded route, and a missing extra costs nothing', () async {
      final s = statsServer();
      final stats = await _api(s).getListeningStats();
      expect(s.calledGuarded, isFalse);
      expect(stats, isNotNull, reason: s.calls.join('\n'));
      expect(stats!['today'], 900);
      expect((stats['days'] as Map).values.single, 900);
      final bo = stats['bookOrbit'] as Map;
      expect((bo['listenDays'] as Map).values.single, 600);
      expect(bo['started'], 4);
      expect(bo['timezone'], 'UTC');
      expect((bo['hours'] as List).single, {'hour': 8, 'listening': 600, 'reading': 300});
    });

    test('stays within a small number of requests', () async {
      final s = statsServer();
      await _api(s).getListeningStats();
      expect(s.calls.length, lessThan(30), reason: s.calls.join('\n'));
    });

    test('a new reading goal shows on the next Stats load', () async {
      var goal = 12;
      final s = statsServer()
        ..answers['POST /dashboard/widgets/batch'] = ((Map<String, String> _) => {
              'items': [
                {
                  'type': 'reading-goal',
                  'data': {'goalBooks': goal},
                },
              ],
            })
        ..answers['PATCH /users/me/settings'] = const {};
      final api = _api(s);
      final before = await api.getListeningStats();
      expect((before!['bookOrbit'] as Map)['goalBooks'], 12, reason: s.calls.join('\n'));
      goal = 20;
      expect(await api.forkSetReadingGoal(20), isTrue);
      final after = await api.getListeningStats();
      expect((after!['bookOrbit'] as Map)['goalBooks'], 20);
    });

    test('with no day totals there are no stats, not zeros', () async {
      final s = _Server();
      expect(await _api(s).getListeningStats(), isNull);
    });

    test('Year in Review reads the year from open routes', () async {
      final s = statsServer();
      final data = await _api(s).getMyYearStats(DateTime.now().year);
      expect(s.calledGuarded, isFalse);
      expect(data, isNotNull, reason: s.calls.join('\n'));
      expect(data!['totalListeningTime'], 600);
      expect(data['bookOrbitReadingTime'], 300);
      expect(data['totalListeningSessions'], 2);
    });

    test('never asks the heatmap, which stops at UTC today', () async {
      final s = statsServer();
      await _api(s).getListeningStats();
      expect(s.calls, isNot(contains('GET /user-statistics/reading-heatmap')));
    });

    group('in an account zone far from the phone', () {
      const kiritimati = Duration(hours: 14);
      tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('com.absorb.time_zone'), null));

      _Server zoned() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('com.absorb.time_zone'),
          (call) async => {'id': 'UTC', 'offsetSeconds': 0, 'otherOffsetSeconds': kiritimati.inSeconds},
        );
        final now = DateTime.now().toUtc();
        return _Server()
          ..answers['GET /auth/me'] = {
            'settings': {'timezone': 'Pacific/Kiritimati'},
          }
          ..answers['GET /user-statistics/daily-reading'] = [
            {'day': _dayAt(now, kiritimati), 'readingSeconds': 900, 'eventsCount': 1},
          ]
          ..answers['GET /user-statistics/session-timeline'] = {
            'items': [
              {
                'sessionId': 1,
                'bookId': 10,
                'bookTitle': 'Anathem',
                'bookFormat': 'm4b',
                'bookSource': 'android',
                'startedAt': now.subtract(const Duration(minutes: 10)).toIso8601String(),
                'endedAt': now.toIso8601String(),
                'durationSeconds': 600,
              },
            ],
          };
      }

      test('today and the day\'s split are the account\'s', () async {
        final stats = await _api(zoned()).getListeningStats();
        expect(stats!['today'], 900);
        final key = _dayAt(DateTime.now(), kiritimati);
        expect(((stats['bookOrbit'] as Map)['listenDays'] as Map).keys, [key]);
        expect((stats['bookOrbit'] as Map)['timezone'], 'Pacific/Kiritimati');
      });

      test('recent sessions find the session on the account\'s day', () async {
        final s = zoned();
        final recent = await _api(s).getListeningSessions(page: 0, itemsPerPage: 10);
        expect(recent, isNotNull, reason: s.calls.join('\n'));
        expect(recent!['sessions'] as List, hasLength(1), reason: s.calls.join('\n'));
      });

      test('a phone that cannot name the zone still gets stats', () async {
        final s = zoned();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('com.absorb.time_zone'), (call) async => throw 'no zone');
        expect(await _api(s).getListeningStats(), isNotNull);
      });
    });

    group('a long history', () {
      /// [weeks] active weeks back from now, each with a book of its own.
      _Server history(int weeks, {String format = 'm4b', int booksPerWeek = 1}) {
        final now = DateTime.now().toUtc();
        final at = [for (var i = 0; i < weeks; i++) now.subtract(Duration(days: 7 * i))];
        return _Server()
          ..answers['GET /auth/me'] = {'settings': <String, Object>{}}
          ..answers['GET /user-statistics/daily-reading'] = [
            for (final t in at) {'day': _dayAt(t, Duration.zero), 'readingSeconds': 600, 'eventsCount': 1},
          ]
          ..answers['GET /user-statistics/session-timeline'] = (Map<String, String> q) {
            final week = int.parse(q['year']!) * 100 + int.parse(q['week']!);
            return {
              'items': [
                for (var b = 0; b < booksPerWeek; b++)
                  for (final t in at)
                    if (_weekNumber(t) == week)
                      {
                        'sessionId': week * 10 + b,
                        'bookId': week * 10 + b,
                        'bookTitle': 'Book',
                        'bookFormat': format,
                        'bookSource': 'android',
                        'startedAt': t.toIso8601String(),
                        'endedAt': t.add(const Duration(seconds: 1)).toIso8601String(),
                        'durationSeconds': 600,
                      },
              ],
            };
          };
      }

      int timelineCalls(_Server s) => s.count('GET /user-statistics/session-timeline');
      num listened(Map<String, dynamic> stats) =>
          ((stats['bookOrbit'] as Map)['listenDays'] as Map).values.cast<num>().fold(0, (a, b) => a + b);

      test('one load reads no more than the cap, and later loads fill in the rest', () async {
        final s = history(20);
        final api = _api(s);
        final first = await api.getListeningStats();
        expect(timelineCalls(s), 8);
        expect(listened(first!), 8 * 600);

        // A later launch: only what was kept survives, and only recent weeks and
        // unread ones are asked for.
        BookOrbitApiService.clearCaches();
        final second = await api.getListeningStats();
        expect(timelineCalls(s), 16);
        expect(listened(second!), 14 * 600);

        BookOrbitApiService.clearCaches();
        final third = await api.getListeningStats();
        expect(listened(third!), 20 * 600);

        BookOrbitApiService.clearCaches();
        final before = timelineCalls(s);
        final settled = await api.getListeningStats();
        expect(timelineCalls(s) - before, 2, reason: 'just this week and last');
        expect(listened(settled!), 20 * 600);
      });

      test('the heaviest load stays modest', () async {
        final s = history(30, format: 'epub', booksPerWeek: 6)..answers['GET /books/0/sessions'] = {'items': <Object>[]};
        await _api(s).getListeningStats();
        expect(s.calls.length, lessThan(90), reason: s.calls.join('\n'));
      });

      test('weeks kept before the double count fix are read again', () async {
        final s = history(3);
        SharedPreferences.setMockInitialValues({
          'fork_stats_weeks': jsonEncode({
            'zone': 'UTC@0',
            'generation': 0,
            'weeks': {
              '2000-1': {
                'l': {'2000-01-03': 99999},
                'r': <String, num>{},
                'b': <String, Object>{},
                'g': 0,
              },
            },
          }),
        });
        final stats = await _api(s).getListeningStats();
        expect(listened(stats!), 3 * 600);
        expect(timelineCalls(s), 3);
      });

      test('a refused week stops further reads, and the result is not held', () async {
        final s = history(20)..statuses['GET /user-statistics/session-timeline'] = 429;
        final api = _api(s);
        final stats = await api.getListeningStats();
        expect(stats, isNotNull);
        expect(timelineCalls(s), 1);
        s.statuses.clear();
        final again = await api.getListeningStats();
        expect(listened(again!), greaterThan(0), reason: 'read again, not five minutes of nothing');
      });

      test('weeks read for one account are not kept for the account switched to meanwhile', () async {
        Future<void> signInAs(String scope) async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('active_account_scope', scope);
          await UserAccountService().init();
        }

        addTearDown(() async {
          await (await SharedPreferences.getInstance()).remove('active_account_scope');
          await UserAccountService().init();
        });
        await signInAs('a@one');
        final s = history(3);
        var switched = false;
        s.before['GET /user-statistics/session-timeline'] = () async {
          if (switched) return;
          switched = true;
          // As AuthProvider.switchToAccount does: caches first, then the scope.
          BookOrbitApiService.clearCaches();
          await signInAs('b@one');
        };
        await _api(s).getListeningStats();
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(ScopedPrefs.keyForScope('b@one', 'fork_stats_weeks')), isNull);
      });

      test('a changed session sends kept weeks back to be read, counting until then', () async {
        final s = history(10)..answers['PATCH /users/me/settings'] = const {};
        final api = _api(s);
        await api.getListeningStats();
        BookOrbitApiService.clearCaches();
        await api.getListeningStats();
        expect(timelineCalls(s), 8 + 4);

        await api.setAccountTimeZone('UTC');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        BookOrbitApiService.clearCaches();
        final before = timelineCalls(s);
        final stats = await api.getListeningStats();
        expect(timelineCalls(s) - before, 8);
        expect(listened(stats!), 10 * 600);
      });
    });

    group('read along on an EPUB', () {
      _Server readAlong() {
        final now = DateTime.now().toUtc();
        return _Server()
          ..answers['GET /auth/me'] = {'settings': <String, Object>{}}
          ..answers['GET /user-statistics/daily-reading'] = [
            {'day': _dayAt(now, Duration.zero), 'readingSeconds': 600, 'eventsCount': 1},
          ]
          ..answers['GET /user-statistics/session-timeline'] = {
            'items': [
              {
                'sessionId': 1,
                'bookId': 10,
                'bookTitle': 'Anathem',
                'bookFormat': 'epub',
                'bookSource': 'android',
                'startedAt': now.toIso8601String(),
                'endedAt': now.add(const Duration(minutes: 10)).toIso8601String(),
                'durationSeconds': 600,
              },
            ],
          };
      }

      test('counts as listening once the session\'s kind is read', () async {
        final s = readAlong()
          ..answers['GET /books/10/sessions'] = {
            'items': [
              {'id': 1, 'bookFileId': 39, 'sessionType': 'listen', 'format': 'EPUB'},
            ],
          };
        final bo = (await _api(s).getListeningStats())!['bookOrbit'] as Map;
        expect((bo['listenDays'] as Map).values.single, 600);
        expect(bo['readDays'], isEmpty);
        final url = s.urls.firstWhere((u) => u.path.endsWith('/books/10/sessions'));
        expect(url.queryParameters.keys, containsAll(['dateFrom', 'dateTo']));
        expect(int.parse(url.queryParameters['pageSize']!), lessThanOrEqualTo(100));
      });

      test('a book the server no longer has counts by format and does not stop the load', () async {
        final s = readAlong();
        final bo = (await _api(s).getListeningStats())!['bookOrbit'] as Map;
        expect((bo['readDays'] as Map).values.single, 600);
      });

      test('an outage on the lookup is not kept for later loads', () async {
        final s = readAlong()..statuses['GET /books/10/sessions'] = 503;
        final api = _api(s);
        await api.getListeningStats();
        s.statuses.clear();
        s.answers['GET /books/10/sessions'] = {
          'items': [
            {'id': 1, 'bookFileId': 39, 'sessionType': 'listen'},
          ],
        };
        final bo = (await api.getListeningStats())!['bookOrbit'] as Map;
        expect((bo['listenDays'] as Map).values.single, 600);
      });
    });

    test('Most listened gets its authors, and a failed lookup costs nothing', () async {
      final s = statsServer()
        ..answers['GET /books/10'] = {
          'id': 10,
          'authors': [
            {'name': 'Neal Stephenson'},
          ],
        };
      final stats = await _api(s).getListeningStats();
      expect(((stats!['items'] as Map)['10']['mediaMetadata'] as Map)['authorName'], 'Neal Stephenson');
      BookOrbitApiService.clearCaches();
      final bare = await _api(statsServer()).getListeningStats();
      expect(((bare!['items'] as Map)['10']['mediaMetadata'] as Map)['authorName'], isNull);
    });

    test('changing a session\'s length logs it again against its own file and kind', () async {
      final start = DateTime.utc(2026, 11, 2, 10);
      final s = _Server()
        ..answers['GET /books/10/sessions'] = {
          'items': [
            {'id': 7, 'bookFileId': 39, 'sessionType': 'read', 'format': 'EPUB'},
          ],
        }
        ..answers['POST /books/files/39/sessions'] = const {};
      final ok = await _api(s).updateListeningSession({
        'id': 'bo-session-7',
        'libraryItemId': '10',
        'startedAt': start.millisecondsSinceEpoch,
        'boEndedAt': start.add(const Duration(minutes: 10)).millisecondsSinceEpoch,
        'boSeconds': 600,
        'updatedAt': start.add(const Duration(minutes: 10)).millisecondsSinceEpoch,
        'timeListening': 1200,
      });
      expect(ok, isTrue, reason: s.calls.join('\n'));
      expect(s.calledGuarded, isFalse);
      expect(s.calls, containsAll(['DELETE /books/10/sessions/7', 'POST /books/files/39/sessions']));
      expect((s.bodies.last as Map)['sessionType'], 'read');
    });

    test(
      'changing a detached listening session length never deletes the session',
      () async {
        final start = DateTime.utc(2026, 11, 2, 10);
        final end = start
            .add(const Duration(minutes: 10))
            .millisecondsSinceEpoch;
        final s = _Server()
          ..answers['GET /books/10/sessions'] = {
            'items': [
              {'id': 7, 'bookFileId': null, 'sessionType': 'listen'},
            ],
          };
        final ok = await _api(s).updateListeningSession({
          'id': 'bo-session-7',
          'libraryItemId': '10',
          'startedAt': start.millisecondsSinceEpoch,
          'boEndedAt': end,
          'boSeconds': 600,
          'updatedAt': end,
          'timeListening': 1200,
        });

        expect(s.calls, contains('GET /books/10/sessions'));
        expect(s.calls.where((call) => call.startsWith('DELETE ')), isEmpty);
        expect(ok, isFalse);
      },
    );

    test('sessions by day come from the week they fall in', () async {
      final s = statsServer();
      final sessions = await _api(s).getListeningSessionsForDay(DateTime.now());
      expect(s.calledGuarded, isFalse);
      expect(sessions, hasLength(1), reason: s.calls.join('\n'));
      expect(sessions!.single['boReading'], isFalse);
      expect(sessions.single['timeListening'], 600);
    });
  });
}
