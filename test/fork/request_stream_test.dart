import 'dart:async';
import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/bookorbit_admin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The streamed release search behind the picker's per-source pills.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  setUp(forkPerfTestReset);

  var servers = 0;
  const json = {'content-type': 'application/json'};

  /// A server whose stream route answers with [body]'s lines as they come.
  ({BookOrbitApiService api, List<String> paths}) server(Stream<String> body, {bool manager = true, int status = 200}) {
    final paths = <String>[];
    final client = MockClient.streaming((req, _) async {
      if (req.url.path.endsWith('/auth/me')) {
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(
              jsonEncode({
                'permissions': manager ? ['manage_book_requests'] : [],
              }),
            ),
          ),
          200,
          headers: json,
        );
      }
      paths.add(req.url.path);
      return http.StreamedResponse(body.map(utf8.encode), status, headers: {'content-type': 'text/event-stream'});
    });
    return (
      api: BookOrbitApiService(baseUrl: 'https://stream-${servers++}.test', token: 't', httpClient: client),
      paths: paths,
    );
  }

  String event(String name, Object data) => 'event: $name\ndata: ${jsonEncode(data)}\n\n';
  const progress = {
    'releases': [],
    'indexers': [
      {'indexerId': 1, 'indexerName': 'MyAnonaMouse', 'ok': true, 'count': 0},
    ],
    'pending': [
      {'indexerId': 2, 'indexerName': 'Nyaa'},
    ],
  };

  test('reports each step, then the result, from the manager route', () async {
    final s = server(
      Stream.fromIterable([
        event('progress', progress),
        event('result', {'releases': []}),
      ]),
    );
    final got = await s.api.forkStreamReleases(7).toList();
    expect(got.map((p) => p.done), [false, true]);
    expect(got.first.sources.map((x) => x.name), ['MyAnonaMouse', 'Nyaa']);
    expect(s.paths.single, endsWith('/admin/book-requests/7/releases/stream'));
  });

  test('a self-fulfiller searches through the fulfilment route', () async {
    final s = server(Stream.value(event('result', {'releases': []})), manager: false);
    await s.api.forkStreamReleases(7).toList();
    expect(s.paths.single, endsWith('/book-request-fulfilment/7/releases/stream'));
  });

  test('an error event fails the search with its message', () async {
    final s = server(Stream.value(event('error', {'message': 'No indexers'})));
    await expectLater(
      s.api.forkStreamReleases(7).toList(),
      throwsA(isA<BookOrbitAdminError>().having((e) => e.message, 'message', 'No indexers')),
    );
  });

  test('a stream that ends before its result is an error, not a finished search', () async {
    final s = server(Stream.value(event('progress', progress)));
    final seen = <bool>[];
    await expectLater(
      s.api.forkStreamReleases(7).map((p) => seen.add(p.done)).drain<void>(),
      throwsA(isA<BookOrbitAdminError>()),
    );
    expect(seen, [false]);
  });

  test('cancelling closes the connection at once, not at the next event', () async {
    var closed = false;
    final body = StreamController<String>(onCancel: () => closed = true);
    final s = server(body.stream);
    final first = Completer<void>();
    final sub = s.api.forkStreamReleases(7).listen((_) {
      if (!first.isCompleted) first.complete();
    });
    body.add(event('progress', progress));
    await first.future;
    // The server goes quiet; cancel must not wait for it.
    await sub.cancel().timeout(const Duration(seconds: 1));
    expect(closed, isTrue);
  });
}
