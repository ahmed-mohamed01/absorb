import 'package:absorb/services/api_service.dart' show forkPerfTestReset;
import 'package:absorb/services/fork/connection_warmer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<Uri> sent;
  late DateTime now;

  setUp(() {
    ForkConnectionWarmer.reset();
    sent = [];
    now = DateTime(2026, 1, 1);
    ForkConnectionWarmer.now = () => now;
    ForkConnectionWarmer.client = MockClient((req) async {
      sent.add(req.url);
      return http.Response('{"status":"ok"}', 200);
    });
  });
  tearDown(ForkConnectionWarmer.reset);

  test('the API root comes from BookOrbit URLs only', () {
    expect(ForkConnectionWarmer.apiRootOf(Uri.parse('https://bo.example/api/v1/books/1?x=1')), 'https://bo.example/api/v1');
    expect(ForkConnectionWarmer.apiRootOf(Uri.parse('https://h.example:8443/bo/api/v1/books')), 'https://h.example:8443/bo/api/v1');
    expect(ForkConnectionWarmer.apiRootOf(Uri.parse('https://abs.example/api/items/1')), isNull);
    expect(ForkConnectionWarmer.apiRootOf(Uri.parse('http://127.0.0.1:39379/abc/api/v1/books/1/cover')), isNull);
  });

  test('a touch after a quiet spell opens connections to the health check', () async {
    ForkConnectionWarmer.noteRequest(Uri.parse('https://bo.example/api/v1/books/1'));
    now = now.add(const Duration(seconds: 3));
    ForkConnectionWarmer.warm();
    await Future<void>.delayed(Duration.zero);
    expect(sent, List.filled(ForkConnectionWarmer.connections, Uri.parse('https://bo.example/api/v1/health')));
  });

  test('touches while the app is busy, or soon after a warm-up, send nothing', () async {
    ForkConnectionWarmer.noteRequest(Uri.parse('https://bo.example/api/v1/books/1'));
    now = now.add(const Duration(seconds: 1));
    ForkConnectionWarmer.warm();
    now = now.add(const Duration(seconds: 2));
    ForkConnectionWarmer.warm();
    now = now.add(const Duration(seconds: 1));
    ForkConnectionWarmer.warm();
    await Future<void>.delayed(Duration.zero);
    expect(sent, hasLength(ForkConnectionWarmer.connections), reason: 'one warm-up, at 3 s');
  });

  test('nothing is sent before the app has talked to a BookOrbit server', () async {
    ForkConnectionWarmer.noteRequest(Uri.parse('https://abs.example/api/items/1'));
    now = now.add(const Duration(seconds: 10));
    ForkConnectionWarmer.warm();
    await Future<void>.delayed(Duration.zero);
    expect(sent, isEmpty);
  });

  test('after sign-out or an account switch the old server is not warmed', () async {
    ForkConnectionWarmer.noteRequest(Uri.parse('https://bo.example/api/v1/books/1'));
    forkPerfTestReset();
    now = now.add(const Duration(seconds: 10));
    ForkConnectionWarmer.warm();
    await Future<void>.delayed(Duration.zero);
    expect(sent, isEmpty);
  });
}
