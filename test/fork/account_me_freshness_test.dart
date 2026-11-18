import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A BookOrbit server whose account settings change between reads, as when
/// they are changed on the web or the iOS app.
class _Server {
  var settings = <String, Object>{'syncThemePreferences': false};
  var username = 'a';
  var meCalls = 0;

  http.Client get client => MockClient((req) async {
    final path = req.url.path.replaceFirst('/api/v1', '');
    if (path == '/auth/me') {
      meCalls++;
      return http.Response(
        jsonEncode({
          'id': 1,
          'username': username,
          'permissions': ['notification_access'],
          'settings': settings,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path == '/user-preferences/theme') {
      return http.Response(
        jsonEncode({'settings': null}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('{"message":"not found"}', 404);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late _Server server;
  late BookOrbitApiService api;

  setUp(() {
    forkPerfTestReset();
    server = _Server();
    api = BookOrbitApiService(
      baseUrl: 'https://me-freshness.test',
      token: 't',
      httpClient: server.client,
    );
  });

  test(
    'settings changed elsewhere are seen once the read is 30 seconds old',
    () async {
      expect((await api.forkReadTheme())!.accountSync, isFalse);
      server.settings = {'syncThemePreferences': true};
      expect(
        (await api.forkReadTheme())!.accountSync,
        isFalse,
        reason: 'a recent read is reused',
      );
      forkPerfTestAge('auth-me', const Duration(seconds: 31));
      expect((await api.forkReadTheme())!.accountSync, isTrue);
    },
  );

  test('the user read is as fresh as the settings read', () async {
    expect((await api.getMe())!['username'], 'a');
    server.username = 'b';
    forkPerfTestAge('auth-me', const Duration(seconds: 31));
    expect((await api.getMe())!['username'], 'b');
  });

  test('a permission check reuses a recent account read', () async {
    await api.forkReadTheme();
    final before = server.meCalls;
    forkPerfTestAge('auth-me', const Duration(minutes: 5));
    await api.hasServerNotifications();
    expect(server.meCalls, before);
  });
}
