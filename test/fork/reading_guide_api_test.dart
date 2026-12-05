import 'dart:convert';

import 'package:absorb/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _status = {
  'canManage': true,
  'build': {'allowed': true},
  'job': null,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late List<http.Request> sent;
  late http.Response Function(http.Request) reply;

  BookOrbitApiService api() => BookOrbitApiService(
    baseUrl: 'https://bookorbit.test',
    token: 't',
    httpClient: MockClient((request) async {
      sent.add(request);
      return reply(request);
    }),
  );

  setUp(() {
    sent = [];
    reply = (_) =>
        http.Response(jsonEncode(_status), 200, headers: {'etag': '"e1"'});
  });

  test('status sends If-None-Match and reads 304', () async {
    reply = (_) => http.Response('', 304);
    final r = await api().storyGuideStatus(7, 42, etag: '"abc"');
    expect(sent.single.method, 'GET');
    expect(sent.single.url.path, endsWith('/api/v1/books/7/story-guide'));
    expect(sent.single.url.queryParameters['fileId'], '42');
    expect(sent.single.headers['If-None-Match'], '"abc"');
    expect(r.code, 304);
    expect(r.json, isNull);
    expect(r.etag, '"abc"');
  });

  test('status 200 returns json and etag', () async {
    final r = await api().storyGuideStatus(7, 42);
    expect(sent.single.headers.containsKey('If-None-Match'), isFalse);
    expect(r.code, 200);
    expect((r.json as Map)['canManage'], isTrue);
    expect(r.etag, '"e1"');
  });

  test('start posts kind build for the opened file', () async {
    reply = (_) => http.Response(jsonEncode(_status), 202);
    final r = await api().startStoryGuide(7, 42);
    expect(sent.single.method, 'POST');
    expect(sent.single.url.path, endsWith('/api/v1/books/7/story-guide'));
    expect(jsonDecode(sent.single.body), {'kind': 'build', 'fileId': 42});
    expect(r.code, 202);
    expect(r.json, isA<Map>());
  });

  test('start 409 still returns the status body', () async {
    reply = (_) => http.Response(jsonEncode(_status), 409);
    final r = await api().startStoryGuide(7, 42);
    expect(r.code, 409);
    expect((r.json as Map)['canManage'], isTrue);
  });

  test('retry and cancel hit their paths', () async {
    final client = api();
    await client.retryStoryGuide(7, 42);
    await client.cancelStoryGuide(7, 42);
    expect(sent.map((r) => r.url.path), [
      endsWith('/api/v1/books/7/story-guide/retry'),
      endsWith('/api/v1/books/7/story-guide/cancel'),
    ]);
    expect(sent.map((r) => r.method), ['POST', 'POST']);
    expect(jsonDecode(sent.first.body), {'fileId': 42});
    expect(jsonDecode(sent.last.body), {'fileId': 42});
  });

  test('update and rebuild post their kind for the opened file', () async {
    reply = (_) => http.Response(jsonEncode(_status), 202);
    final client = api();
    await client.startStoryGuide(7, 42, kind: 'update');
    await client.startStoryGuide(7, 42, kind: 'rebuild');
    expect(jsonDecode(sent.first.body), {'kind': 'update', 'fileId': 42});
    expect(jsonDecode(sent.last.body), {'kind': 'rebuild', 'fileId': 42});
  });

  test('delete sends the file and the fixes choice', () async {
    final client = api();
    final r = await client.deleteStoryGuide(7, 42, keepFixes: true);
    await client.deleteStoryGuide(7, 42, keepFixes: false);
    final deletes = sent.where((r) => r.method == 'DELETE').toList();
    expect(deletes, hasLength(2));
    expect(deletes.first.url.path, endsWith('/api/v1/books/7/story-guide'));
    expect(deletes.first.url.queryParameters, {
      'fileId': '42',
      'fixes': 'keep',
    });
    expect(deletes.last.url.queryParameters, {
      'fileId': '42',
      'fixes': 'delete',
    });
    expect(r.code, 200);
    expect((r.json as Map)['canManage'], isTrue);
  });

  test('copies-capable delete is scoped to this copy', () async {
    reply = (request) => request.url.path.endsWith('/app-info')
        ? http.Response(
            jsonEncode({
              'version': '3.11',
              'features': ['story-guides', 'story-guide-copies'],
            }),
            200,
          )
        : http.Response(jsonEncode(_status), 200);
    final result = await api().deleteStoryGuide(7, 42, keepFixes: false);
    expect(result.code, 200);
    expect(sent.last.method, 'DELETE');
    expect(sent.last.url.queryParameters, {
      'fileId': '42',
      'fixes': 'delete',
      'copies': 'this',
    });
  });

  test(
    'a verified copy scope sends the delete without another lookup',
    () async {
      final result = await api().deleteStoryGuide(
        7,
        42,
        keepFixes: true,
        copiesSupported: true,
      );
      expect(result.code, 200);
      expect(sent.single.method, 'DELETE');
      expect(sent.single.url.queryParameters['copies'], 'this');
    },
  );

  test('unknown capabilities do not send an unscoped delete', () async {
    reply = (_) => http.Response('', 503);
    expect((await api().deleteStoryGuide(7, 42, keepFixes: true)).code, 0);
    expect(sent.where((r) => r.method == 'DELETE'), isEmpty);
  });

  test('delete network error gives code 0', () async {
    reply = (_) => throw const SocketLikeError();
    final r = await api().deleteStoryGuide(7, 42, keepFixes: true);
    expect(r.code, 0);
  });

  test('network error gives code 0', () async {
    reply = (_) => throw const SocketLikeError();
    final r = await api().startStoryGuide(7, 42);
    expect(r.code, 0);
    expect(r.json, isNull);
  });

  test('a body that is not JSON reads as null json', () async {
    reply = (_) => http.Response('<html>', 502);
    final r = await api().storyGuideStatus(7, 42);
    expect(r.code, 502);
    expect(r.json, isNull);
  });

  test('storyGuidesAvailable reads the app-info feature', () async {
    reply = (request) => request.url.path.endsWith('/app-info')
        ? http.Response(
            jsonEncode({
              'version': '1.0.0',
              'features': ['story-guides'],
            }),
            200,
          )
        : http.Response('', 404);
    expect(await api().storyGuidesAvailable(), isTrue);
  });

  test('storyGuidesAvailable is unknown when app-info fails', () async {
    reply = (_) => http.Response('', 503);
    final client = BookOrbitApiService(
      baseUrl: 'https://down.test',
      token: 't',
      httpClient: MockClient((request) async => reply(request)),
    );
    expect(await client.storyGuidesAvailable(), isNull);
  });

  test('storyGuidesAvailable is false when the server lacks it', () async {
    reply = (request) => http.Response(
      jsonEncode({'version': '1.0.0', 'features': <String>[]}),
      200,
    );
    final client = BookOrbitApiService(
      baseUrl: 'https://old.test',
      token: 't',
      httpClient: MockClient((request) async => reply(request)),
    );
    expect(await client.storyGuidesAvailable(), isFalse);
  });
}

class SocketLikeError implements Exception {
  const SocketLikeError();
}
