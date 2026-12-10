import 'package:absorb/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  BookOrbitApiService api() => BookOrbitApiService(
    baseUrl: 'https://bookorbit.test',
    token: 't',
    httpClient: MockClient((_) async => http.Response('{}', 404)),
  );

  test('a saved cover version makes the cover URL the cached one', () {
    final a = api();
    const id = '987654321';
    expect(a.getCoverUrl(id), isNot(contains('t=v1')));
    a.forkRememberCovers([
      {
        'id': id,
        'libraryId': 'L',
        'bookOrbit': {'coverVersion': 'v1'},
      },
    ]);
    expect(a.getCoverUrl(id), contains('t=v1'));
  });

  test('a saved version never replaces a fetched one', () {
    final a = api();
    const id = '987654322';
    a.forkRememberCovers([
      {
        'id': id,
        'bookOrbit': {'coverVersion': 'fetched'},
      },
    ]);
    a.forkRememberCovers([
      {
        'id': id,
        'bookOrbit': {'coverVersion': 'old'},
      },
    ]);
    expect(a.getCoverUrl(id), contains('t=fetched'));
  });
}
