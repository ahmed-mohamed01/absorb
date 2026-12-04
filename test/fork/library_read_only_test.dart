import 'dart:convert';

import 'package:absorb/screens/book_requests_screen.dart';
import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/read_along_jobs.dart';
import 'package:absorb/widgets/fork/file_delete_read_only.dart';
import 'package:absorb/widgets/fork/watchlist_formats_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

BookOrbitApiService _api(
  http.Client client, {
  String baseUrl = 'https://read-only.test',
}) => BookOrbitApiService(baseUrl: baseUrl, token: 't', httpClient: client);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BookOrbitApiService.clearCaches();
  });

  test('the Files sheet checks the cached BookOrbit detail', () {
    expect(forkCachedBookOrbitDetailIsReadOnly('42'), isFalse);
    forkPerfTestSeedDetail('42', {'libraryReadOnly': true});
    expect(forkCachedBookOrbitDetailIsReadOnly('42'), isTrue);
    forkPerfTestSeedDetail('42', {'libraryReadOnly': false});
    expect(forkCachedBookOrbitDetailIsReadOnly('42'), isFalse);
  });

  test(
    'watchlist read-only refusal explains the destination and refreshes the work',
    () async {
      var readOnly = true;
      final api = _api(
        MockClient((request) async {
          expect(
            request.url.path,
            '/api/v1/monitored/works/work/releases/grab',
          );
          return _json(
            readOnly
                ? {'errorCode': 'LIBRARY_READ_ONLY'}
                : {'message': 'Forbidden'},
            403,
          );
        }),
      );
      final before = WatchlistChanges.tick.value;
      expect(
        (await api.watchlistGrabRelease('work', 'ebook', 1, 'release')).error,
        'The destination library is read-only',
      );
      expect(WatchlistChanges.tick.value, before + 1);

      readOnly = false;
      expect(
        (await api.watchlistGrabRelease('work', 'ebook', 1, 'release')).error,
        'You cannot request books on this server',
      );
      expect(WatchlistChanges.tick.value, before + 1);
    },
  );

  const libraries = [
    {'id': 1, 'name': 'Writable'},
    {'id': 2, 'name': 'Protected', 'readOnly': true},
  ];
  const destinations = [(id: 1, name: 'Writable')];

  BookOrbitApiService libraryApi({
    bool remote = false,
    Map<String, dynamic> defaults = const {},
  }) => _api(
    MockClient((request) async {
      return switch (request.url.path) {
        '/api/v1/libraries' when !remote => _json(libraries),
        '/api/v1/auth/me' => _json({
          'permissions': ['book_request_access', 'book_request_auto_approve'],
        }),
        '/api/v1/app-info' => _json({'features': []}),
        '/api/v1/book-requests/default-destinations' => _json(defaults),
        _ => _json({}, 404),
      };
    }),
    baseUrl: remote
        ? 'https://remote-read-only.test'
        : 'https://read-only.test',
  );

  test('watchlist destinations omit read-only libraries', () async {
    expect(await libraryApi().watchlistBookLibraries(), destinations);
  });

  test('book request destinations omit read-only libraries', () async {
    expect((await loadBookRequestSetup(libraryApi())).libraries, destinations);
  });

  test(
    'request setup drops read-only defaults and keeps unknown defaults',
    () async {
      final api = libraryApi(
        defaults: {
          'ebook': {'libraryId': 2},
          'audiobook': {'libraryId': 1},
          'unknown': {'libraryId': 99},
        },
      );
      final setup = await forkPreloadRequests(api, 'read-only-defaults');
      expect(setup.access.autoApprove, isTrue);
      expect(setup.defaults, {'audiobook': 1, 'unknown': 99});
      expect(forkCachedRequestSetup('read-only-defaults'), setup);
    },
  );

  testWidgets('Watchlist labels protected and unknown saved destinations', (
    tester,
  ) async {
    final api = libraryApi();
    final writableLibraries = await tester.runAsync(api.watchlistBookLibraries);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WatchlistFormatsForm(
            values: const {
              'ebook': (mode: 'auto-upcoming', libraryId: 2),
              'audiobook': (mode: 'auto-upcoming', libraryId: 99),
            },
            libraries: writableLibraries!,
            isReadOnlyLibrary: api.forkIsReadOnlyLibrary,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Read-only library'), findsOneWidget);
    expect(find.text('A library you cannot see'), findsOneWidget);
  });

  test(
    'file delete distinguishes read-only from other forbidden responses',
    () async {
      var readOnly = true;
      final api = _api(
        MockClient((request) async {
          expect(request.method, 'DELETE');
          expect(request.url.path, '/api/v1/books/files/7');
          return _json(readOnly ? {'errorCode': 'LIBRARY_READ_ONLY'} : {}, 403);
        }),
      );
      expect(
        await api.deleteLibraryFile('42', '7'),
        forkFileDeleteReadOnlyStatus,
      );
      readOnly = false;
      expect(await api.deleteLibraryFile('42', '7'), 403);
    },
  );

  testWidgets(
    'file delete helper resets and toasts only for read-only status',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox())),
      );
      final context = tester.element(find.byType(Scaffold));
      final toast = find.text('This library is read-only.');
      var resets = 0;
      void reset() => resets++;

      expect(forkFileDeleteReadOnly(context, 403, reset), isFalse);
      await tester.pump();
      expect(resets, 0);
      expect(toast, findsNothing);

      expect(
        forkFileDeleteReadOnly(context, forkFileDeleteReadOnlyStatus, reset),
        isTrue,
      );
      expect(resets, 1);
      await tester.pumpAndSettle();
      expect(toast, findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    },
  );

  test(
    'both destination pickers stay filtered after an address switch',
    () async {
      expect(await libraryApi().watchlistBookLibraries(), destinations);

      final remoteApi = libraryApi(remote: true);
      expect(await remoteApi.watchlistBookLibraries(), destinations);
      expect((await loadBookRequestSetup(remoteApi)).libraries, destinations);

      BookOrbitApiService.clearCaches();
      expect(remoteApi.forkIsReadOnlyLibrary(2), isFalse);
    },
  );

  test('the upstream read-along entry is hidden for a read-only library', () {
    final capability = ReadAlongCapability.fromJson({
      'workerConfigured': true,
      'reason': 'library_read_only',
    });
    expect(capability.entry(null), ReadAlongEntry.hidden);
  });
}
