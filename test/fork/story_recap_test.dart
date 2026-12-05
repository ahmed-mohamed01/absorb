import 'dart:async';
import 'dart:io';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/story_recap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _reply({
  String cfi = 'epubcfi(/6/28!/4/2/1:0)',
  List<String> summaries = const ['Ch 12', 'Ch 13'],
  Map<String, dynamic> stop = const {
    'state': 'ok',
    'text': 'Bob reaches the outpost.',
    'cached': false,
  },
}) => {
  'state': 'ok',
  'position': {
    'chapterIndex': 13,
    'percentage': 42.5,
    'cfi': cfi,
    'chapterTitle': 'Chapter 14',
  },
  'previously': [
    for (final s in summaries) {'title': s, 'text': 'Summary of $s'},
  ],
  'stop': stop,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  const here = 'epubcfi(/6/28!/4/2/1:0)';
  const moved = 'epubcfi(/6/30!/4/2/1:0)';

  late Directory directory;
  late BookOrbitApiService api;
  late List<StoryRecapFetch> replies;
  late List<bool> sentStops;
  late StoryRecapStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('story-recap-store-');
    replies = [];
    sentStops = [];
    api = BookOrbitApiService(
      baseUrl: 'https://bookorbit.test',
      token: '',
      httpClient: MockClient((_) async => throw StateError('Unexpected HTTP')),
    );
    store = StoryRecapStore(
      directory: directory,
      fetcher: (_, fileId, {required stop}) async {
        expect(fileId, '42');
        sentStops.add(stop);
        return replies.removeAt(0);
      },
    );
  });

  tearDown(() async => directory.delete(recursive: true));

  Future<List<StoryRecap>> watch(
    String cfi, {
    bool offline = false,
    bool full = false,
  }) => store
      .watch(api, 'server-a', '42', cfi, offline: offline, full: full)
      .toList();

  Future<StoryRecap?> stored([String serverKey = 'server-a']) async =>
      (await store.watch(api, serverKey, '42', here, offline: true).toList())
          .firstOrNull;

  test('a moved watch emits only the fresh summaries', () async {
    replies.add(RecapFresh(_reply(summaries: ['Ch 12'])));
    final first = await watch(here);
    expect(first.single.previously.map((s) => s.title), ['Ch 12']);

    replies.add(RecapFresh(_reply(cfi: moved)));
    final second = await watch(moved);
    expect(second, hasLength(1));
    expect(second.last.previously.map((s) => s.title), ['Ch 12', 'Ch 13']);
    expect(second.last.stop.text, 'Bob reaches the outpost.');
    expect(second.last.forCfi, moved);
  });

  test('same CFI as stored sends stop=0 and keeps the stored answer', () async {
    replies.addAll([
      RecapFresh(_reply()),
      RecapFresh(_reply(stop: const {'state': 'skipped'})),
    ]);
    await watch(here);
    final again = await watch(here);

    expect(sentStops, [true, false]);
    expect(again, hasLength(2));
    expect(again.first.stop.text, 'Bob reaches the outpost.');
    expect(again.last.stop.state, 'ok');
    expect(again.last.stop.text, 'Bob reaches the outpost.');
    expect((await stored())?.stop.text, 'Bob reaches the outpost.');
  });

  test(
    'a replacement guide skips the old recap cache at the same position',
    () async {
      replies.addAll([
        RecapFresh(_reply(summaries: ['Old'])),
        RecapFresh(_reply(summaries: ['New'])),
      ]);
      await watch(here);
      await store.invalidate('server-a', '42');
      final updated = await watch(here);
      expect(updated.single.previously.single.title, 'New');
      expect(sentStops, [true, true]);
      expect((await stored())?.previously.single.title, 'New');
    },
  );

  test(
    'two open recaps both receive the replacement at the same position',
    () async {
      replies.addAll([
        RecapFresh(_reply(summaries: ['Old'])),
        RecapFresh(_reply(summaries: ['New'])),
        RecapFresh(_reply(summaries: ['New'])),
      ]);
      await watch(here);
      await store.invalidate('server-a', '42');
      final updates = await Future.wait([
        store.watch(api, 'server-a', '42', here).single,
        store.watch(api, 'server-a', '42', here).single,
      ]);
      expect(updates.map((recap) => recap.previously.single.title), [
        'New',
        'New',
      ]);
      expect((await stored())?.previously.single.title, 'New');
    },
  );

  test(
    'a skipped reply for another position requests and stores its answer',
    () async {
      replies.addAll([
        RecapFresh(_reply()),
        RecapFresh(_reply(cfi: moved, stop: const {'state': 'skipped'})),
        RecapFresh(
          _reply(
            cfi: moved,
            stop: const {'state': 'ok', 'text': 'Answer at B'},
          ),
        ),
      ]);
      await watch(here);
      final updated = await watch(here);
      expect(sentStops, [true, false, true]);
      expect(updated.last.forCfi, moved);
      expect(updated.last.stop.text, 'Answer at B');
      expect(
        (await watch(moved, offline: true)).single.stop.text,
        'Answer at B',
      );
    },
  );

  test('a skipped full reply is never cached', () async {
    final skipped = RecapFresh(_reply(stop: const {'state': 'skipped'}));
    replies.addAll([skipped, skipped]);
    await watch(here);
    expect(await stored(), isNull);
  });

  test('moved CFI sends a full request', () async {
    replies.addAll([RecapFresh(_reply()), RecapFresh(_reply(cfi: moved))]);
    await watch(here);
    await watch(moved);
    expect(sentStops, [true, true]);
  });

  test(
    'a stored failure at the same CFI sends stop=0 and keeps Try again',
    () async {
      replies.addAll([
        RecapFresh(_reply(stop: const {'state': 'failed', 'code': 'x'})),
        RecapFresh(_reply(stop: const {'state': 'skipped'})),
      ]);
      await watch(here);
      final again = await watch(here);
      expect(sentStops, [true, false]);
      expect(again.map((r) => r.stop.state), ['failed', 'failed']);
      expect(again.last.previously, hasLength(2));
    },
  );

  test('a stored off at the same CFI also sends stop=0', () async {
    replies.addAll([
      RecapFresh(
        _reply(stop: const {'state': 'off', 'code': 'READING_HELP_OFF'}),
      ),
      RecapFresh(_reply(stop: const {'state': 'skipped'})),
    ]);
    await watch(here);
    final again = await watch(here);
    expect(sentStops, [true, false]);
    expect(again.map((r) => r.stop.state), ['off', 'off']);
  });

  test('Try again sends a full request at the same CFI', () async {
    replies.addAll([
      RecapFresh(_reply(stop: const {'state': 'failed'})),
      RecapFresh(_reply()),
    ]);
    await watch(here);
    final retried = await watch(here, full: true);
    expect(sentStops, [true, true]);
    expect(retried.map((r) => r.stop.state), ['loading', 'ok']);
  });

  test('a stop=0 reply of no-position hides the card', () async {
    replies.addAll([
      RecapFresh(_reply()),
      RecapFresh(const {
        'state': 'no-position',
        'previously': [],
        'stop': {'state': 'skipped'},
      }),
    ]);
    await watch(here);
    final again = await watch(here);
    expect(sentStops, [true, false]);
    expect(again.last.previously, isEmpty);
    expect(again.last.stop.answered, isFalse);
    expect(await stored(), isNull);
  });

  test(
    'a stop=0 reply without position does not resurrect the stored answer',
    () async {
      replies.addAll([
        RecapFresh(_reply()),
        for (var i = 0; i < 2; i++)
          RecapFresh(const {
            'state': 'ok',
            'previously': [],
            'stop': {'state': 'skipped'},
          }),
      ]);
      await watch(here);
      final again = await watch(here);
      expect(sentStops, [true, false, true]);
      expect(again.last.stop.answered, isFalse);
      expect(again.last.previously, isEmpty);
      final kept = await stored();
      expect(kept?.stop.text, 'Bob reaches the outpost.');
      expect(kept?.chapterIndex, 13);
    },
  );

  test('offline emits the stored copy only', () async {
    replies.add(RecapFresh(_reply()));
    await watch(here);

    final offline = await watch(here, offline: true);
    expect(sentStops, [true]);
    expect(offline.single.stop.text, 'Bob reaches the outpost.');
    expect(await watch(moved, offline: true), isEmpty);
    expect(sentStops, [true]);
  });

  test('offline with nothing stored emits nothing', () async {
    expect(await watch(here, offline: true), isEmpty);
    expect(sentStops, isEmpty);
  });

  test(
    'unreachable never exposes the stored recap at another position',
    () async {
      replies.addAll([RecapFresh(_reply()), const RecapUnreachable()]);
      await watch(here);
      final again = await watch(moved);
      expect(again, isEmpty);
      expect((await stored())?.stop.state, 'ok');
    },
  );

  test('a superseded watch neither writes nor emits its response', () async {
    final requested = Completer<void>();
    final pending = Completer<StoryRecapFetch>();
    store = StoryRecapStore(
      directory: directory,
      fetcher: (_, __, {required stop}) async {
        if (!requested.isCompleted) {
          requested.complete();
          return pending.future;
        }
        return RecapFresh(_reply(cfi: moved));
      },
    );
    final older = watch(here);
    await requested.future;
    expect((await watch(moved)).single.forCfi, moved);
    pending.complete(RecapFresh(_reply()));
    expect(await older, isEmpty);
    expect(await stored(), isNull);
    expect((await watch(moved, offline: true)).single.forCfi, moved);
  });

  test('denied clears the stored copy and empties the card', () async {
    replies.addAll([RecapFresh(_reply()), const RecapDenied()]);
    await watch(here);
    final again = await watch(here);
    expect(again.last.previously, isEmpty);
    expect(again.last.stop.answered, isFalse);
    expect(await stored(), isNull);
  });

  test('stored copies are kept per server', () async {
    replies.add(RecapFresh(_reply()));
    await watch(here);
    expect(await stored('server-b'), isNull);
  });

  test('no-position parses to an empty recap', () {
    final recap = StoryRecap.fromJson({
      'state': 'no-position',
      'previously': [],
      'stop': {'state': 'skipped'},
    }, fallbackCfi: here);
    expect(recap.previously, isEmpty);
    expect(recap.stop.answered, isFalse);
    expect(recap.chapterIndex, isNull);
  });
}
