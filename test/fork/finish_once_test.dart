import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _ok(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// One audiobook, 1000 s long, [status] on the server with its audio at [percent].
class _Server {
  _Server(this.status, this.percent);

  final String status;
  final double? percent;
  final List<String> calls = [];

  http.Client get client => MockClient((req) async {
        final path = req.url.path.replaceFirst('/api/v1', '');
        final call = '${req.method} $path';
        calls.add(call);
        switch (call) {
          case 'GET /app-info':
            return _ok({'version': '3.7.0', 'features': ['reading-progress']});
          case 'GET /books/1':
            return _ok({'id': 1, 'title': 'Columbus Day', 'readStatus': {'status': status}});
          case 'GET /audiobooks/1/manifest':
            return _ok({
              'revision': 1,
              'totalDurationMs': 1000000,
              'assets': [
                {'assetId': 'a1', 'fileId': 5, 'durationMs': 1000000},
              ],
            });
          case 'GET /audiobooks/1/playback-state':
            final p = percent;
            return p == null ? _ok({'message': 'none'}, 404) : _ok({'percentage': p, 'revision': 3, 'capturedAt': '2026-01-01T00:00:00.000Z'});
          case 'PUT /audiobooks/1/playback-state':
            return _ok({'revision': 4});
          case 'PATCH /books/1/status':
            return _ok({'status': 'read'});
        }
        return _ok({'message': 'not found'}, 404);
      });

  bool get sentPosition => calls.contains('PUT /audiobooks/1/playback-state');
  bool get sentStatus => calls.contains('PATCH /books/1/status');
}

var _servers = 0;

Future<_Server> _finish(String status, double? percent) async {
  final s = _Server(status, percent);
  final api = BookOrbitApiService(baseUrl: 'https://finish-once-${_servers++}.test', token: 't', httpClient: s.client);
  await api.updateProgress('1', currentTime: 1000, duration: 1000, isFinished: true);
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BookOrbitApiService.clearCaches();
  });

  test('a finish the server already holds is not sent again', () async {
    final s = await _finish('read', 100);
    expect(s.sentPosition, isFalse, reason: s.calls.join('\n'));
    expect(s.sentStatus, isFalse, reason: s.calls.join('\n'));
  });

  test('a reread still sends its finish', () async {
    final s = await _finish('rereading', 100);
    expect(s.sentPosition, isTrue, reason: s.calls.join('\n'));
    expect(s.sentStatus, isTrue, reason: s.calls.join('\n'));
  });

  test('a book still being read sends its finish', () async {
    final s = await _finish('reading', 62);
    expect(s.sentPosition, isTrue, reason: s.calls.join('\n'));
    expect(s.sentStatus, isTrue, reason: s.calls.join('\n'));
  });

  test('a read book whose audio sits mid-book is moved to the end', () async {
    final s = await _finish('read', 40);
    expect(s.sentPosition, isTrue, reason: s.calls.join('\n'));
  });
}
