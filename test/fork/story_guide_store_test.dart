import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/story_guide_store.dart';
import 'package:absorb/services/fork/story_recap.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late Directory directory;
  late BookOrbitApiService api;
  late StoryGuideStore store;
  late List<StoryGuideFetch> replies;
  late List<String?> sentEtags;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('story-guide-store-');
    replies = [];
    sentEtags = [];
    api = BookOrbitApiService(
      baseUrl: 'https://bookorbit.test',
      token: '',
      httpClient: MockClient((_) async => throw StateError('Unexpected HTTP')),
    );
    store = StoryGuideStore(
      directory: directory,
      fetcher: (_, fileId, {etag}) async {
        expect(fileId, '42');
        sentEtags.add(etag);
        return replies.removeAt(0);
      },
    );
  });

  tearDown(() async => directory.delete(recursive: true));

  Future<List<String?>> watch([String server = 'server-a']) =>
      store.watch(api, server, '42').map((guide) => guide?.builtAt).toList();

  final first = GuideFresh(utf8.encode('{"builtAt":"b1"}'), '"first"');
  final second = GuideFresh(utf8.encode('{"builtAt":"b2"}'), '"second"');

  BookOrbitApiService statusApi(Future<http.Response> Function() status) =>
      BookOrbitApiService(
        baseUrl: 'https://bookorbit.test',
        token: '',
        isLegacyToken: true,
        httpClient: MockClient((request) {
          expect(request.url.path, endsWith('/books/7/story-guide'));
          expect(request.url.queryParameters['fileId'], '42');
          return status();
        }),
      );

  http.Response nativeStatus() => http.Response(
    '{"canManage":true,"build":{"allowed":true},"guide":{}}',
    200,
  );

  test(
    'the cached guide arrives while provenance status is still pending',
    () async {
      replies.add(first);
      await watch();
      final pending = Completer<http.Response>();
      final service = statusApi(() => pending.future);
      replies.addAll([const GuideNotModified(), const GuideNotModified()]);
      final guides = StreamIterator(
        store.watch(service, 'server-a', '42', bookId: 7),
      );
      addTearDown(guides.cancel);

      expect(await guides.moveNext(), isTrue);
      expect(guides.current?.builtAt, 'b1');
      expect(guides.current?.provenanceKnown, isFalse);
      pending.complete(nativeStatus());
      expect(await guides.moveNext(), isTrue);
      expect(guides.current?.provenanceKnown, isTrue);
      expect(guides.current?.provenance, isNull);
      expect(await guides.moveNext(), isFalse);
    },
  );

  test(
    'a different content ETag never inherits cached native provenance',
    () async {
      var response = nativeStatus();
      final service = statusApi(() async => response);
      replies.addAll([first, const GuideNotModified()]);
      final initial = await store
          .watch(service, 'server-a', '42', bookId: 7)
          .toList();
      expect(initial.last?.provenanceKnown, isTrue);
      response = http.Response('', 503);
      final replaced = GuideFresh(
        utf8.encode('{"builtAt":"b1","entities":[]}'),
        '"replacement"',
      );
      replies.add(replaced);
      final next = await store
          .watch(service, 'server-a', '42', bookId: 7)
          .toList();
      expect(next.first?.provenanceKnown, isTrue);
      expect(next.last?.provenanceKnown, isFalse);
      final offline = await store
          .watch(service, 'server-a', '42', bookId: 7, offline: true)
          .single;
      expect(offline?.provenanceKnown, isFalse);
    },
  );

  test(
    'a replacement during verification waits for its own provenance',
    () async {
      var statuses = 0;
      final service = statusApi(
        () async => ++statuses == 1
            ? nativeStatus()
            : http.Response(
                '{"canManage":true,"build":{"allowed":true},"guide":{"origin":"import"}}',
                200,
              ),
      );
      replies.addAll([first, second, const GuideNotModified()]);
      final seen = await store
          .watch(service, 'server-a', '42', bookId: 7)
          .toList();
      expect(seen.map((g) => g?.builtAt), ['b1', 'b2', 'b2']);
      expect(seen.map((g) => g?.provenanceKnown), [false, false, true]);
      expect(seen.last?.provenance, 'Imported guide');
    },
  );

  test(
    'open watchers receive updated and removed content without reopening',
    () async {
      final liveReady = Completer<void>();
      var calls = 0;
      final liveStore = StoryGuideStore(
        directory: directory,
        fetcher: (_, fileId, {etag}) async {
          final result = replies.removeAt(0);
          if (++calls == 2) liveReady.complete();
          return result;
        },
      );
      var reloads = 0;
      final changes = liveStore
          .contentChanges('server-a', '42')
          .listen((_) => reloads++);
      addTearDown(changes.cancel);
      replies.add(first);
      await liveStore.watch(api, 'server-a', '42').drain<void>();
      replies.add(const GuideNotModified());
      final seen = <StoryGuide?>[];
      final subscription = liveStore
          .watch(api, 'server-a', '42', live: true)
          .listen(seen.add);
      addTearDown(subscription.cancel);
      await liveReady.future;
      await Future<void>.delayed(Duration.zero);
      replies.add(second);
      await liveStore.watch(api, 'server-a', '42').drain<void>();
      replies.add(const GuideMissing('none'));
      await liveStore.watch(api, 'server-a', '42').drain<void>();
      expect(seen.map((g) => g?.builtAt), ['b1', 'b2', null]);
      expect(reloads, 2);
    },
  );

  test(
    'replacement clears the recap cache without a mounted recap card',
    () async {
      const cfi = 'same position';
      final recapStore = StoryRecapStore(
        directory: directory,
        fetcher: (_, _, {required stop}) async => RecapFresh({
          'previously': [
            {'text': 'Old recap'},
          ],
          'stop': {'state': 'ok', 'text': 'Old answer'},
        }),
      );
      final guideStore = StoryGuideStore(
        directory: directory,
        recapStore: recapStore,
        fetcher: (_, _, {etag}) async => replies.removeAt(0),
      );
      final recap = recapStore.watch(api, 'server-a', '42', cfi);
      await recap.drain<void>();

      replies.addAll([first, second]);
      await guideStore.watch(api, 'server-a', '42').drain<void>();
      Stream<StoryRecap> offline() =>
          recapStore.watch(api, 'server-a', '42', cfi, offline: true);
      expect((await offline().single).previously.single.text, 'Old recap');

      await guideStore.watch(api, 'server-a', '42').drain<void>();
      expect(await offline().toList(), isEmpty);
    },
  );

  test('200 is cached and 304 emits the cached copy once', () async {
    replies.addAll([first, const GuideNotModified()]);

    expect(await watch(), ['b1']);
    expect(await watch(), ['b1']);
    expect(sentEtags, [null, '"first"']);
    final reopened = StoryGuideStore(directory: directory);
    expect((await reopened.cached('server-a', '42'))?.builtAt, 'b1');
  });

  test('a fresh 200 follows the cached copy and replaces it', () async {
    replies.addAll([first, second, const GuideNotModified()]);

    expect(await watch(), ['b1']);
    expect(await watch(), ['b1', 'b2']);
    expect(await watch(), ['b2']);
    expect(sentEtags, [null, '"first"', '"second"']);
  });

  test('404 emits null after the cached guide and deletes it', () async {
    replies.addAll([
      first,
      const GuideMissing('none'),
      const GuideUnreachable(),
    ]);

    expect(await watch(), ['b1']);
    expect(await watch(), ['b1', null]);
    expect(await store.cached('server-a', '42'), isNull);
    expect(await watch(), [null]);
    expect(sentEtags, [null, '"first"', null]);
  });

  test('a 404 without a server reason keeps the cached guide', () async {
    replies.addAll([first, const GuideMissing('unknown')]);

    expect(await watch(), ['b1']);
    expect(await watch(), ['b1']);
    expect((await store.cached('server-a', '42'))?.builtAt, 'b1');
  });

  test('unreachable with a cached guide emits it once', () async {
    replies.addAll([first, const GuideUnreachable()]);

    expect(await watch(), ['b1']);
    expect(await watch(), ['b1']);
    expect((await store.cached('server-a', '42'))?.builtAt, 'b1');
  });

  test('unreachable without a cached guide emits null', () async {
    replies.add(const GuideUnreachable());

    expect(await watch(), [null]);
    expect(await store.cached('server-a', '42'), isNull);
  });

  test(
    'savedAt is when the cached copy was written, null without one',
    () async {
      expect(await store.savedAt('server-a', '42'), isNull);
      replies.add(first);
      final before = DateTime.now().subtract(const Duration(seconds: 2));

      await watch();

      final saved = await store.savedAt('server-a', '42');
      expect(saved, isNotNull);
      expect(saved!.isAfter(before), isTrue);
      expect(await store.savedAt('server-b', '42'), isNull);
    },
  );

  test('two servers with the same file id have independent caches', () async {
    replies.addAll([first, second, const GuideNotModified()]);

    expect(await watch(), ['b1']);
    expect(await watch('server-b'), ['b2']);
    expect(await watch(), ['b1']);
    expect(sentEtags, [null, null, '"first"']);
    expect((await store.cached('server-b', '42'))?.builtAt, 'b2');
  });

  test('a bodyless 304 uses the native route and conditional header', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(
        request.url.path,
        '/bookshelf/api/v1/story-guide-content/files/42',
      );
      expect(request.url.queryParameters, {'format': '1'});
      expect(request.headers['authorization'], 'Bearer test-token');
      expect(request.headers['if-none-match'], '"first"');
      return http.Response('', 304);
    });
    addTearDown(client.close);
    final service = BookOrbitApiService(
      baseUrl: 'https://bookorbit.test/bookshelf',
      token: 'test-token',
      isLegacyToken: true,
      httpClient: client,
    );

    expect(
      await service.storyGuide('42', etag: '"first"'),
      isA<GuideNotModified>(),
    );
  });

  test(
    'a native 403 emits null after the cached guide and deletes it',
    () async {
      replies.add(first);
      await watch();
      final client = MockClient((request) async {
        expect(request.headers['if-none-match'], '"first"');
        return http.Response('', 403);
      });
      addTearDown(client.close);
      final service = BookOrbitApiService(
        baseUrl: 'https://bookorbit.test',
        token: '',
        isLegacyToken: true,
        httpClient: client,
      );
      final reopened = StoryGuideStore(directory: directory);
      final seen = await reopened.watch(service, 'server-a', '42').toList();
      expect(seen, [isNotNull, isNull]);
      expect(await reopened.cached('server-a', '42'), isNull);
      expect(
        await Directory('${directory.path}/story_guides').list().toList(),
        isEmpty,
      );
    },
  );

  test(
    'the API distinguishes fresh, missing and forbidden responses',
    () async {
      final responses = [
        http.Response('{"builtAt":"b1"}', 200, headers: {'etag': '"first"'}),
        http.Response('{"reason":"none"}', 404),
        http.Response('', 403),
      ];
      final client = MockClient((_) async => responses.removeAt(0));
      addTearDown(client.close);
      final service = BookOrbitApiService(
        baseUrl: 'https://bookorbit.test',
        token: '',
        httpClient: client,
      );

      final fresh = await service.storyGuide('42') as GuideFresh;
      expect(fresh.etag, '"first"');
      expect(utf8.decode(fresh.bytes), '{"builtAt":"b1"}');
      final missing = await service.storyGuide('42') as GuideMissing;
      expect(missing.reason, 'none');
      final forbidden = await service.storyGuide('42') as GuideMissing;
      expect(forbidden.reason, 'forbidden');
    },
  );

  test(
    "the server's own 404 (a deleted file) is a miss, a proxy's is unknown",
    () async {
      final responses = [
        http.Response(
          '{"statusCode":404,"message":"Book file 42 not found",'
          '"path":"/api/v1/x","timestamp":"t","requestId":"r"}',
          404,
        ),
        http.Response('<html>Not Found</html>', 404),
      ];
      final client = MockClient((_) async => responses.removeAt(0));
      addTearDown(client.close);
      final service = BookOrbitApiService(
        baseUrl: 'https://bookorbit.test',
        token: '',
        httpClient: client,
      );

      final deleted = await service.storyGuide('42') as GuideMissing;
      expect(deleted.reason, isNot('unknown'));
      final proxy = await service.storyGuide('42') as GuideMissing;
      expect(proxy.reason, 'unknown');
    },
  );

  test(
    'a large fresh guide and its validator round-trip through the cache',
    () async {
      final summary = List.filled(110 * 1024, 'x').join();
      final bytes = utf8.encode(
        jsonEncode({
          'builtAt': 'large',
          'summaries': [
            {
              'through': {'s': 1, 'end': true},
              'text': summary,
            },
          ],
        }),
      );
      expect(bytes.length, greaterThan(100 * 1024));
      replies.addAll([GuideFresh(bytes, '"large"'), const GuideNotModified()]);

      final firstWatch = await store.watch(api, 'server-a', '42').single;
      final secondWatch = await store.watch(api, 'server-a', '42').single;
      expect(firstWatch?.summaries.single.text, summary);
      expect(secondWatch?.summaries.single.text, summary);
      expect(sentEtags, [null, '"large"']);
    },
  );

  group('chronicle override', () {
    late Directory documents;

    setUp(() async {
      documents = await Directory.systemTemp.createTemp('story-guide-docs-');
    });
    tearDown(() async => documents.delete(recursive: true));

    StoryGuideStore overrideStore({bool debug = true}) => StoryGuideStore(
      directory: directory,
      documentsDirectory: documents,
      debugOverride: debug,
      fetcher: (_, fileId, {etag}) async {
        sentEtags.add(etag);
        return replies.removeAt(0);
      },
    );

    Future<void> writeOverride(String text) async {
      final dir = Directory('${documents.path}/constellations');
      await dir.create(recursive: true);
      await File('${dir.path}/chronicle-42.json').writeAsString(text);
    }

    Future<bool> hasChronicle(StoryGuideStore s) async {
      final guides = await s.watch(api, 'server-a', '42').toList();
      return guides.last?.chronicle != null;
    }

    test('debug override adds the chronicle from the documents file', () async {
      await writeOverride('{"version":1,"basis":"b1"}');
      replies.add(first);

      expect(await hasChronicle(overrideStore()), isTrue);
    });

    test('the stored copy and its ETag are not touched', () async {
      await writeOverride('{"version":1,"basis":"b1"}');
      replies.addAll([first, const GuideNotModified()]);

      await hasChronicle(overrideStore());
      await hasChronicle(overrideStore());
      expect(sentEtags, [null, '"first"']);
      final plain = StoryGuideStore(directory: directory, debugOverride: false);
      expect((await plain.cached('server-a', '42'))?.chronicle, isNull);
    });

    test('override ignored when the file is absent', () async {
      replies.add(first);

      expect(await hasChronicle(overrideStore()), isFalse);
    });

    test('override ignored outside debug builds', () async {
      await writeOverride('{"version":1,"basis":"b1"}');
      replies.add(first);

      expect(await hasChronicle(overrideStore(debug: false)), isFalse);
    });

    test('a file with a stale basis is ignored', () async {
      await writeOverride('{"version":1,"basis":"old"}');
      replies.add(first);

      expect(await hasChronicle(overrideStore()), isFalse);
    });

    test('malformed files are ignored and the guide still loads', () async {
      for (final text in ['{not json', '[1,2]']) {
        await writeOverride(text);
        replies.add(first);
        final guides = await overrideStore()
            .watch(api, 'server-$text', '42')
            .toList();
        expect(guides.last?.builtAt, 'b1');
        expect(guides.last?.chronicle, isNull);
      }
    });
  });
}
