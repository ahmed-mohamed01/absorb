import 'dart:async';

import 'package:absorb/services/fork/tts_clips.dart';
import 'package:absorb/services/fork/tts_settings.dart';
import 'package:flutter_test/flutter_test.dart';

/// A server stand-in: each fetch waits for the test to answer it.
class _Server {
  final asked = <String>[];
  final _open = <String, List<Completer<String?>>>{};

  ForkTtsClipAsk<String> ask(String text) => (
    key: text,
    fetch: () {
      asked.add(text);
      final c = Completer<String?>();
      (_open[text] ??= []).add(c);
      return c.future;
    },
  );

  List<ForkTtsClipAsk<String>> asks(List<String> texts) => [
    for (final t in texts) ask(t),
  ];

  void answer(String text, [String? clip]) =>
      _open[text]!.removeAt(0).complete(clip);

  /// Answers the newest request for [text], leaving older ones out.
  void answerLast(String text, String? clip) =>
      _open[text]!.removeLast().complete(clip);

  void refuse(String text) =>
      _open[text]!.removeAt(0).completeError(const ForkTtsRefused());
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  late _Server server;
  late List<String> dropped;
  late List<Duration> slept;
  late Completer<void> sleeping;

  ForkTtsClips<String> clips({int kept = 32, Duration? attempt}) =>
      ForkTtsClips<String>(
        drop: dropped.add,
        kept: kept,
        attempt: attempt ?? const Duration(minutes: 1),
        sleep: (d) {
          slept.add(d);
          return sleeping.future;
        },
      );

  setUp(() {
    server = _Server();
    dropped = [];
    slept = [];
    sleeping = Completer<void>();
  });

  group('reading ahead', () {
    test('fetches one sentence at a time, in order', () async {
      final c = clips();
      c.readAhead(server.asks(['a', 'b', 'c']));
      await _flush();
      expect(server.asked, ['a']);
      server.answer('a', 'A');
      await _flush();
      expect(server.asked, ['a', 'b']);
      server.answer('b', 'B');
      await _flush();
      server.answer('c', 'C');
      await _flush();
      expect(server.asked, ['a', 'b', 'c']);
      expect(c.pumping, isFalse);
    });

    test('asks again after a growing wait, then rests', () async {
      final c = clips();
      sleeping.complete();
      c.readAhead(server.asks(['a']));
      for (var i = 0; i < kForkTtsAheadTries; i++) {
        await _flush();
        server.answer('a');
        await _flush();
      }
      expect(server.asked.length, kForkTtsAheadTries);
      expect([for (final d in slept) d.inSeconds], [2, 4, 8, 16]);
      expect(c.pumping, isFalse);
    });

    test('starts over at once on a new list, even mid-wait', () async {
      final c = clips();
      c.readAhead(server.asks(['a']));
      await _flush();
      server.answer('a');
      await _flush();
      expect(slept, hasLength(1));
      c.readAhead(server.asks(['x']));
      await _flush();
      expect(server.asked, ['a', 'x']);
    });

    test('passes by a sentence the server refuses', () async {
      final c = clips();
      c.readAhead(server.asks(['a', 'b']));
      await _flush();
      server.refuse('a');
      await _flush();
      expect(server.asked, ['a', 'b']);
      expect(c.refused('a'), isTrue);
      expect(await c.clip(server.ask('a')), isNull);
      expect(server.asked, ['a', 'b']);
    });

    test('stops when told there is nothing to read ahead', () async {
      final c = clips();
      c.readAhead(server.asks(['a', 'b']));
      await _flush();
      c.readAhead(const []);
      server.answer('a', 'A');
      await _flush();
      expect(server.asked, ['a']);
      expect(c.pumping, isFalse);
    });
  });

  group('a request', () {
    test('that stalls is let go and sent afresh', () async {
      final c = clips(attempt: const Duration(milliseconds: 10));
      expect(await c.clip(server.ask('a')), isNull);
      final again = c.clip(server.ask('a'));
      expect(server.asked, ['a', 'a']);
      server.answerLast('a', 'A2');
      expect(await again, 'A2');
      // The stalled one answering late is let go: a newer one stands.
      server.answer('a', 'A1');
      await _flush();
      expect(dropped, ['A1']);
    });

    test(
      'that answers after its time is kept when nothing newer stands',
      () async {
        final c = clips(attempt: const Duration(milliseconds: 10));
        expect(await c.clip(server.ask('a')), isNull);
        server.answer('a', 'A');
        await _flush();
        expect(dropped, isEmpty);
        expect(await c.clip(server.ask('a')), 'A');
        expect(server.asked, ['a']);
      },
    );

    test('that fails is not kept', () async {
      final c = clips();
      final first = c.clip(server.ask('a'));
      server.answer('a');
      expect(await first, isNull);
      unawaited(c.clip(server.ask('a')));
      expect(server.asked, ['a', 'a']);
    });

    test('already on its way is joined, not sent twice', () async {
      final c = clips();
      final one = c.clip(server.ask('a'));
      final two = c.clip(server.ask('a'));
      server.answer('a', 'A');
      expect(await one, 'A');
      expect(await two, 'A');
      expect(server.asked, ['a']);
    });
  });

  group('clips kept', () {
    Future<void> fetch(ForkTtsClips<String> c, String t) async {
      final f = c.clip(server.ask(t));
      server.answer(t, t.toUpperCase());
      await f;
    }

    test('let go the least recently used first', () async {
      final c = clips(kept: 3);
      for (final t in ['a', 'b', 'c']) {
        await fetch(c, t);
      }
      await c.clip(server.ask('a'));
      await fetch(c, 'd');
      await _flush();
      expect(c.keys, ['c', 'a', 'd']);
      expect(dropped, ['B']);
    });

    test('never let go the one being heard or those wanted ahead', () async {
      final c = clips(kept: 2);
      await fetch(c, 'a');
      c.holding = 'a';
      await fetch(c, 'b');
      c.readAhead(server.asks(['b']));
      await fetch(c, 'c');
      await _flush();
      expect(c.keys, containsAll(['a', 'b']));
      expect(dropped, ['C']);
    });

    test('are all let go when the engine goes', () async {
      final c = clips();
      await fetch(c, 'a');
      await fetch(c, 'b');
      c.dispose();
      await _flush();
      expect(dropped, ['A', 'B']);
      expect(await c.clip(server.ask('c')), isNull);
    });
  });
}
