import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Taking back a request nobody picked a release for: cancel, then delete
/// (managers, hiding when that fails) or hide (everyone else), and say how
/// far it got.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  setUp(forkPerfTestReset);

  var servers = 0;
  ({BookOrbitApiService api, List<String> calls}) server({required bool manager, int failOn = 0}) {
    final calls = <String>[];
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/me')) {
        return http.Response(
          jsonEncode({
            'permissions': manager ? ['manage_book_requests'] : [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      calls.add('${req.method} ${req.url.path.replaceFirst(RegExp(r'^.*?/(?=(admin/)?book-requests)'), '')}');
      if (failOn > 0 && calls.length == failOn) return http.Response('{"message":"nope"}', 500);
      return http.Response('{}', 200, headers: {'content-type': 'application/json'});
    });
    return (
      api: BookOrbitApiService(baseUrl: 'https://drop-${servers++}.test', token: 't', httpClient: client),
      calls: calls,
    );
  }

  test('a manager cancels then deletes', () async {
    final s = server(manager: true);
    expect(await s.api.forkDropUnpickedRequest(7), (cancelled: true, gone: true));
    expect(s.calls, ['POST book-requests/7/cancel', 'DELETE admin/book-requests/7']);
  });

  test('anyone else cancels then hides', () async {
    final s = server(manager: false);
    expect(await s.api.forkDropUnpickedRequest(7), (cancelled: true, gone: true));
    expect(s.calls, ['POST book-requests/7/cancel', 'POST book-requests/7/dismiss']);
  });

  test('a refused cancel leaves the request standing and stops', () async {
    final s = server(manager: true, failOn: 1);
    expect(await s.api.forkDropUnpickedRequest(7), (cancelled: false, gone: false));
    expect(s.calls, hasLength(1));
  });

  test('a manager whose delete fails hides it instead', () async {
    final s = server(manager: true, failOn: 2);
    expect(await s.api.forkDropUnpickedRequest(7), (cancelled: true, gone: true));
    expect(s.calls, ['POST book-requests/7/cancel', 'DELETE admin/book-requests/7', 'POST book-requests/7/dismiss']);
  });

  test('cancelled but still listed when hiding fails too', () async {
    final s = server(manager: false, failOn: 2);
    expect(await s.api.forkDropUnpickedRequest(7), (cancelled: true, gone: false));
  });
}
