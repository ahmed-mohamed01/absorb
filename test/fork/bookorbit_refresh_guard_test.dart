import 'dart:async';
import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/refresh_retry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// BookOrbit's refresh as `auth-session.repository.ts` runs it: each refresh
/// swaps the token; the old one is taken back for 30 s (handing over the same
/// new pair), and after that its reuse ends the session. Time is a fake clock
/// that each request moves on by [step].
class _Server {
  var now = DateTime(2026, 12, 9);
  var step = const Duration(seconds: 2);
  var current = 'r0';
  String? previous;
  DateTime? swappedAt;
  var revoked = false;
  final sentAt = <Duration>[];

  /// What happens on the wire per request, in order: null lets it through.
  final faults = <Object? Function()>[];

  http.Response _refuse() => http.Response(
    jsonEncode({
      'statusCode': 401,
      'message': 'Unauthorized',
      'path': '/api/v1/auth/refresh',
    }),
    401,
    headers: {'content-type': 'application/json'},
  );

  /// Browser-style sessions carry the token in a cookie, both ways.
  var cookies = false;

  http.Response _pair(String refresh) => http.Response(
    jsonEncode({
      'accessToken': 'a-$refresh',
      if (!cookies) 'refreshToken': refresh,
    }),
    200,
    headers: {
      'content-type': 'application/json',
      if (cookies) 'set-cookie': 'refresh_token=$refresh; Path=/; HttpOnly',
    },
  );

  /// Any other route: [other] answers it.
  http.Response Function(http.BaseRequest req)? other;

  http.Response answer(String token) {
    if (revoked) return _refuse();
    if (token == current) {
      previous = current;
      current = 'r${int.parse(current.substring(1)) + 1}';
      swappedAt = now;
      return _pair(current);
    }
    if (token == previous &&
        now.difference(swappedAt!) <= const Duration(seconds: 30)) {
      return _pair(current);
    }
    revoked = true;
    return _refuse();
  }

  http.Client client(DateTime start) => MockClient((req) async {
    if (!req.url.path.endsWith('/auth/refresh')) return other!(req);
    sentAt.add(now.difference(start));
    final token = cookies
        ? RegExp(
            r'refresh_token=([^;]+)',
          ).firstMatch(req.headers['Cookie'] ?? '')!.group(1)!
        : (jsonDecode(req.body) as Map)['refreshToken'] as String;
    final fault = faults.isEmpty ? null : faults.removeAt(0)();
    now = now.add(step);
    if (fault is _Hang) return Completer<http.Response>().future;
    if (fault is _Late) {
      now = now.add(const Duration(seconds: 20));
      return answer(token);
    }
    if (fault is _Lost) {
      answer(token);
      throw http.ClientException('Software caused connection abort', req.url);
    }
    if (fault is Exception) throw fault;
    if (fault is http.Response) return fault;
    return answer(token);
  });
}

class _Lost {}

/// The connection goes quiet: no answer, no error.
class _Hang {}

/// The answer comes, but 20 s on: its caller has stopped waiting by then.
class _Late {}

http.Response _proxy(int status) =>
    http.Response('<html>Bad gateway</html>', status);

http.ClientException _offline() => http.ClientException(
  'Failed host lookup: \'reset.example\'',
  Uri.parse('https://reset.example/api/v1/auth/refresh'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late _Server server;
  late BookOrbitApiService api;
  late int signOuts;
  String? saved;
  final gap = forkRefreshRetryGap;
  final retries = forkRefreshRetries;

  BookOrbitApiService service(String refresh) => BookOrbitApiService(
    baseUrl: 'https://reset.example',
    token: 'a-$refresh',
    refreshToken: refresh,
    httpClient: server.client(server.now),
    onAuthExpired: () => signOuts++,
    onTokensRefreshed: (_, r) {
      saved = r;
      return true;
    },
  );

  setUp(() {
    server = _Server();
    signOuts = 0;
    saved = null;
    forkRefreshRetryGap = const Duration(milliseconds: 1);
    forkRefreshRetries = RefreshRetries(clock: () => server.now);
    ApiService.appReady = true;
    api = service('r0');
  });

  tearDown(() {
    forkRefreshRetryGap = gap;
    forkRefreshRetries = retries;
    ApiService.appReady = false;
  });

  test(
    'an answer lost while the network comes back still gets the new pair',
    () async {
      server.faults.addAll([() => _Lost(), _offline, _offline, _offline]);

      expect(await api.refreshAccessTokenNow(), isTrue);
      expect(saved, 'r1');
      expect(server.revoked, isFalse);
      expect(signOuts, 0);
    },
  );

  test('retries stop inside BookOrbit\'s 30 s grace', () async {
    server.step = const Duration(seconds: 4);
    server.faults.addAll([
      () => _Lost(),
      for (var i = 0; i < 20; i++) _offline,
    ]);

    expect(await api.refreshAccessTokenNow(), isFalse);
    expect(server.sentAt.length, greaterThan(2));
    expect(server.sentAt.last, lessThanOrEqualTo(refreshRetryWindow));
    expect(signOuts, 0);

    // The network is back after the grace: the old token is spent for good.
    // Nothing the phone can do then, and BookOrbit is right to refuse it.
    server.faults.clear();
    server.now = server.now.add(const Duration(seconds: 10));
    expect(await api.refreshAccessTokenNow(), isFalse);
    expect(server.revoked, isTrue);
  });

  test(
    'before the app is up a call stops sooner, so the splash isn\'t held',
    () async {
      ApiService.appReady = false;
      server.faults.addAll([
        () => _Lost(),
        for (var i = 0; i < 20; i++) _offline,
      ]);

      expect(await api.refreshAccessTokenNow(), isFalse);
      // Two upstream attempts, each held to about 6 s of 2 s requests.
      expect(server.sentAt.length, lessThanOrEqualTo(8));
    },
  );

  test(
    'a request that never left is not retried, whatever its URL says',
    () async {
      server.faults.addAll([_offline, _offline]);

      expect(await api.refreshAccessTokenNow(), isFalse);
      expect(server.sentAt.length, 2);
      expect(signOuts, 0);
    },
  );

  test(
    'a lost answer for one token does not slow another token\'s refresh',
    () async {
      server.faults.addAll([
        () => _Lost(),
        for (var i = 0; i < 20; i++) _offline,
      ]);
      await api.refreshAccessTokenNow();

      final other = _Server()..now = server.now;
      server = other;
      other.faults.addAll([_offline, _offline]);
      final second = service('x0');
      expect(await second.refreshAccessTokenNow(), isFalse);
      expect(other.sentAt.length, 2);
    },
  );

  test('a 401 or 403 that is not BookOrbit\'s does not sign out', () async {
    server.faults.addAll([
      () => http.Response('<html>Sign in to the Wi-Fi</html>', 403),
      () => http.Response('Unauthorized', 401),
    ]);

    expect(await api.refreshAccessTokenNow(), isFalse);
    expect(signOuts, 0);
    expect(await api.refreshAccessTokenNow(), isTrue);
    expect(saved, 'r1');
  });

  test('BookOrbit refusing the token still signs out', () async {
    server.revoked = true;

    expect(await api.refreshAccessTokenNow(), isFalse);
    expect(signOuts, 1);
  });

  test(
    'a proxy error or block page on a retry does not end the retries',
    () async {
      server.faults.addAll([
        () => _Lost(),
        () => _proxy(502),
        () => _proxy(403),
        () => _proxy(504),
      ]);

      expect(await api.refreshAccessTokenNow(), isTrue);
      expect(saved, 'r1');
      expect(signOuts, 0);
    },
  );

  test(
    'a send that never left does not shorten a later lost answer\'s window',
    () async {
      server.faults.addAll([_offline, _offline]);
      expect(await api.refreshAccessTokenNow(), isFalse);

      server.now = server.now.add(const Duration(seconds: 20));
      server.faults.addAll([
        () => _Lost(),
        for (var i = 0; i < 4; i++) _offline,
      ]);
      expect(await api.refreshAccessTokenNow(), isTrue);
      expect(saved, 'r1');
    },
  );

  test(
    'an answer that comes after its caller gave up counts as lost',
    () async {
      ApiService.appReady = false;
      server.faults.add(() => _Late());

      await api.refreshAccessTokenNow();
      expect(forkRefreshRetries.lostAnswer('r0'), isTrue);
    },
  );

  test(
    'an answer later than the shortest caller waits counts as lost',
    () async {
      // The proactive refresh waits 15 s; this answer comes at 22 s.
      server.faults.add(() => _Late());

      await api.refreshAccessTokenNow();
      expect(forkRefreshRetries.lostAnswer('r0'), isTrue);
    },
  );

  test('a portal\'s 200 page after a lost answer keeps it lost', () async {
    server.faults.addAll([
      () => _Lost(),
      () => http.Response('<html>Sign in to the Wi-Fi</html>', 200),
      for (var i = 0; i < 20; i++) _offline,
    ]);

    expect(await api.refreshAccessTokenNow(), isFalse);
    expect(forkRefreshRetries.lostAnswer('r0'), isTrue);
    expect(signOuts, 0);
  });

  test('a retry that hangs is cut at the call\'s cap', () async {
    server.step = const Duration(milliseconds: 11900);
    server.faults.addAll([() => _Lost(), () => _Hang()]);

    expect(await api.refreshAccessTokenNow(), isTrue);
    expect(saved, 'r1');
  });

  test('BookOrbit\'s own 403 still signs out', () async {
    server.faults.add(
      () => http.Response(
        jsonEncode({'statusCode': 403, 'message': 'Forbidden'}),
        403,
      ),
    );

    expect(await api.refreshAccessTokenNow(), isFalse);
    expect(signOuts, 1);
  });

  test(
    'a browser-style cookie session gets its lost answer back too',
    () async {
      server.cookies = true;
      api = service('web:r0');
      server.faults.addAll([() => _Lost(), _offline]);

      expect(await api.refreshAccessTokenNow(), isTrue);
      expect(saved, 'web:r1');
    },
  );

  test('the kept password sign-in gets its lost answer back too', () async {
    server.other = (req) {
      final auth = req.headers['Authorization'];
      if (auth == 'Bearer key') {
        return http.Response(
          jsonEncode({
            'statusCode': 403,
            'message': 'No',
            'errorCode': 'API_KEY_ROUTE_FORBIDDEN',
          }),
          403,
        );
      }
      if (auth == 'Bearer a-r1') return http.Response('{}', 200);
      return http.Response(
        jsonEncode({'statusCode': 401, 'message': 'Unauthorized'}),
        401,
      );
    };
    final keyed = BookOrbitApiService(
      baseUrl: 'https://reset.example',
      token: 'key',
      isLegacyToken: true,
      httpClient: server.client(server.now),
    );
    await keyed.savePasswordSession(access: 'a-r0', refresh: 'r0');
    server.faults.addAll([() => _Lost(), _offline]);

    await keyed.adminSetUserSuperuser(2, true);
    expect(server.revoked, isFalse);
  });
}
