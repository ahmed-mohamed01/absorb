import 'dart:async';

import 'package:absorb/services/fork/tts_engines.dart';
import 'package:absorb/services/fork/tts_session.dart';
import 'package:absorb/services/fork/tts_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads each sentence by naming its words, then finishes, unless held.
class _FakeEngine implements ForkTtsEngine {
  final spoken = <String>[];
  final upcoming = <List<String>>[];
  Completer<bool>? current;
  bool autoFinish = true;
  int stops = 0;

  @override
  Future<bool> speak(
    String text, {
    required ForkTtsWordCallback onWord,
    List<String> upcoming = const [],
  }) async {
    spoken.add(text);
    this.upcoming.add(upcoming);
    final c = current = Completer<bool>();
    for (final (a, b) in forkWordSpans(text)) {
      onWord(a, b);
    }
    if (autoFinish) c.complete(true);
    return c.future;
  }

  @override
  Future<void> stop() async {
    stops++;
    final c = current;
    if (c != null && !c.isCompleted) c.complete(false);
  }

  @override
  double get pace => 0;
  @override
  bool get canPause => false;
  @override
  Future<void> pause() => stop();
  @override
  Future<void> resume() async {}
  @override
  Future<void> setVoice(ForkTtsVoice? voice) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<List<ForkTtsVoice>> voices() async => const [];
  @override
  Future<void> preview(ForkTtsVoice voice, String sample) async {}
  bool disposed = false;
  @override
  Future<void> dispose() async => disposed = true;
}

/// Holds a sentence on pause, like BookOrbit's voices, and can fail a clip.
class _HoldingEngine extends _FakeEngine {
  int resumes = 0;
  bool fail = false;

  @override
  Future<bool> speak(
    String text, {
    required ForkTtsWordCallback onWord,
    List<String> upcoming = const [],
  }) {
    if (fail) {
      spoken.add(text);
      return Future.error(const ForkTtsUnavailable('no clip'));
    }
    return super.speak(text, onWord: onWord, upcoming: upcoming);
  }

  @override
  bool get canPause => true;
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async => resumes++;
  @override
  Future<void> preview(ForkTtsVoice voice, String sample) => stop();
}

/// Holds its sentence until [gate] says how it went.
class _GateEngine extends _HoldingEngine {
  _GateEngine(this.gate);
  final Completer<bool> gate;

  @override
  Future<bool> speak(
    String text, {
    required ForkTtsWordCallback onWord,
    List<String> upcoming = const [],
  }) {
    spoken.add(text);
    return gate.future;
  }
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test('words are placed by their share of the letters', () {
    const text = 'One two three';
    final words = forkWordSpans(text);
    expect(words, [(0, 3), (4, 7), (8, 13)]);
    expect(forkTtsWordAt(words, text.length, 0), 0);
    expect(forkTtsWordAt(words, text.length, 0.35), 1);
    expect(forkTtsWordAt(words, text.length, 1), 2);
  });

  test(
    'a server voice is checked often enough to light every word at full speed',
    () {
      // About 14 letters a second at 1x, read at the fastest speed allowed.
      const text = 'I sat by a window as a cat ran up to me and it was so hot.';
      final words = forkWordSpans(text);
      final ms = text.length / 14 * 1000 / ForkTtsSettings.maxSpeed;
      final tick = kForkTtsWordTick.inMicroseconds / 1000;
      final lit = <int>{};
      for (var t = 0.0; t <= ms; t += tick) {
        lit.add(forkTtsWordAt(words, text.length, t / ms));
      }
      expect(lit.length, words.length);
    },
  );

  test('a halt goes quiet until a jump says where to go on', () async {
    final engine = _FakeEngine()..autoFinish = false;
    final marks = <int>[];
    final s = ForkTtsSession(
      engine: engine,
      onMark: (i, _, __) => marks.add(i),
      onSectionEnd: () async => false,
    )..load(['First one.', 'Second one.', 'Third one.'], 0);
    s.play();
    await _settle();
    await s.halt();
    await _settle();
    // The cut sentence is not followed by the next one: nothing is heard.
    expect(engine.spoken, ['First one.']);
    expect(s.playing, isTrue);
    marks.clear();
    await s.jumpTo(2);
    await _settle();
    expect(engine.spoken, ['First one.', 'Third one.']);
    expect(marks.first, 2);
  });

  test(
    'a voice handed over takes the next sentence, the one heard left to finish',
    () async {
      final phone = _FakeEngine()..autoFinish = false;
      final server = _FakeEngine();
      final s = ForkTtsSession(
        engine: phone,
        onMark: (_, __, ___) {},
        onSectionEnd: () async => false,
      )..load(['First one.', 'Second one.', 'Third one.'], 0);
      s.play();
      await _settle();
      s.handOver(server);
      expect(phone.stops, 0);
      phone.current!.complete(true);
      await _settle();
      expect(phone.spoken, ['First one.']);
      expect(server.spoken, ['Second one.', 'Third one.']);
      expect(identical(s.engine, server), isTrue);
      expect(phone.disposed, isTrue);
    },
  );

  group('the sentence due from BookOrbit', () {
    const every = Duration(seconds: 2);
    const within = Duration(seconds: 20);

    testWidgets('is asked for again, and the answer that comes is used', (
      tester,
    ) async {
      var tries = 0;
      String? got;
      unawaited(
        forkTtsRetry<String>(
          () async => ++tries < 3 ? null : 'clip',
          within: within,
          every: every,
        ).then((r) => got = r),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(got, 'clip');
      expect(tries, 3);
    });

    testWidgets('is waited for the whole time, then given up on', (
      tester,
    ) async {
      var tries = 0;
      var done = false;
      unawaited(
        forkTtsRetry<String>(
          () async {
            tries++;
            return null;
          },
          within: within,
          every: every,
        ).then((_) => done = true),
      );
      await tester.pump(const Duration(seconds: 19));
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(done, isTrue);
      expect(tries, 10);
    });

    testWidgets('that never answers is let go when the time is up', (
      tester,
    ) async {
      String? got = 'not yet';
      unawaited(
        forkTtsRetry<String>(
          () => Completer<String?>().future,
          within: within,
          every: every,
        ).then((r) => got = r),
      );
      await tester.pump(within);
      expect(got, isNull);
    });

    testWidgets('stops at once when reading moves on', (tester) async {
      final cut = Completer<bool>();
      var tries = 0;
      var done = false;
      unawaited(
        forkTtsRetry<String>(
          () {
            tries++;
            return Completer<String?>().future;
          },
          within: within,
          every: every,
          cancel: cut.future,
        ).then((_) => done = true),
      );
      await tester.pump(const Duration(seconds: 1));
      cut.complete(false);
      await tester.pump();
      expect(done, isTrue);
      expect(tries, 1);
    });

    testWidgets('is not asked for again once nobody waits for it', (
      tester,
    ) async {
      var tries = 0;
      unawaited(
        forkTtsRetry<String>(
          () async {
            tries++;
            return null;
          },
          within: within,
          every: every,
          gaveUp: () => tries >= 1,
        ),
      );
      await tester.pump(within);
      expect(tries, 1);
    });

    test('is waited for a good while before the phone takes over', () {
      expect(
        kForkTtsWaitForServer,
        greaterThanOrEqualTo(const Duration(seconds: 15)),
      );
      expect(
        kForkTtsServerRecheck,
        lessThanOrEqualTo(const Duration(seconds: 10)),
      );
    });
  });

  test(
    'a clip that fails while paused tells the error it was paused',
    () async {
      final gate = Completer<bool>();
      final engine = _GateEngine(gate);
      late final ForkTtsSession s;
      bool? heldAtError;
      s = ForkTtsSession(
        engine: engine,
        onMark: (_, _, _) {},
        onSectionEnd: () async => false,
        onError: (_) => heldAtError = s.held,
      )..load(['Alpha.'], 0);
      s.play();
      await _settle();
      await s.pause();
      gate.completeError(const ForkTtsUnavailable('no clip'));
      await _settle();
      expect(heldAtError, isTrue);
      s.dispose();
    },
  );

  group('the voice sheet while the phone stands in', () {
    const phone = ForkTtsChoice(engine: ForkTtsEngineKind.device, speed: 1.2);
    const server = ForkTtsChoice(
      engine: ForkTtsEngineKind.server,
      voice: ForkTtsVoice(id: 'af_heart', label: 'Heart', providerId: 'kokoro'),
      speed: 1.2,
    );

    test("shows and saves BookOrbit's voice, not the phone's", () {
      final (c, forBook) = forkTtsSheetChoice(
        current: phone,
        forBook: false,
        standingInFor: server,
        serverForBook: true,
      );
      expect(c.engine, ForkTtsEngineKind.server);
      expect(c.voice?.id, 'af_heart');
      expect(forBook, isTrue);
    });

    const other = ForkTtsVoice(
      id: 'bf_emma',
      label: 'Emma',
      providerId: 'kokoro',
    );

    test('a voice picked as the phone stepped in goes to BookOrbit', () {
      // Opened on BookOrbit's working voice; it failed while open.
      final out = forkTtsSheetOutcome(
        fellBack: true,
        opened: server,
        picked: server.copyWith(voice: other),
      );
      expect(out.toServer, isTrue);
      expect(out.restart, isFalse);
    });

    test('a new speed while the phone stands in is heard at once', () {
      final out = forkTtsSheetOutcome(
        fellBack: true,
        opened: server,
        picked: server.copyWith(speed: 1.5),
      );
      expect(out, (toServer: true, restart: true));
    });

    test('only where it applies changed: nothing is read again', () {
      final out = forkTtsSheetOutcome(
        fellBack: false,
        opened: server,
        picked: server,
      );
      expect(out, (toServer: false, restart: false));
    });

    test('a new voice while BookOrbit reads is heard at once', () {
      final out = forkTtsSheetOutcome(
        fellBack: false,
        opened: server,
        picked: server.copyWith(voice: other),
      );
      expect(out, (toServer: false, restart: true));
    });

    test('is the voice reading when nothing stands in', () {
      final (c, forBook) = forkTtsSheetChoice(current: phone, forBook: false);
      expect(identical(c, phone), isTrue);
      expect(forBook, isFalse);
    });
  });

  group('reading ahead', () {
    test('backs off a failing sentence up to 16 s', () {
      expect(
        [for (var i = 0; i < 6; i++) forkTtsAheadWait(i).inSeconds],
        [2, 4, 8, 16, 16, 16],
      );
    });

    test('hands the engine the sentences ahead in the section', () async {
      final engine = _FakeEngine()..autoFinish = false;
      final s = ForkTtsSession(
        engine: engine,
        onMark: (_, _, _) {},
        onSectionEnd: () async => false,
      );
      final lots = [for (var i = 0; i < 40; i++) 'Sentence $i.'];
      s.load(lots, 0);
      s.play();
      await pumpEventQueue();
      expect(engine.upcoming.first, hasLength(kForkTtsReadAhead));
      expect(engine.upcoming.first.first, 'Sentence 1.');
      s.dispose();
    });
  });

  test('reads every sentence, then asks for the next section', () async {
    final engine = _FakeEngine();
    final marks = <(int, int, int)>[];
    var sections = 0;
    late ForkTtsSession s;
    s = ForkTtsSession(
      engine: engine,
      onMark: (i, a, b) => marks.add((i, a, b)),
      onSectionEnd: () async {
        sections++;
        if (sections > 1) return false;
        s.load(['Next part.'], 0);
        return true;
      },
    )..load(['First one.', 'Second one.'], 0);
    s.play();
    await _settle();
    expect(engine.spoken, ['First one.', 'Second one.', 'Next part.']);
    expect(marks.first, (0, -1, -1));
    expect(marks, contains((1, 7, 11)));
    expect(s.playing, isFalse);
  });

  test('pausing mid-sentence picks up from the word it reached', () async {
    final engine = _FakeEngine()..autoFinish = false;
    final s = ForkTtsSession(
      engine: engine,
      onMark: (_, __, ___) {},
      onSectionEnd: () async => false,
    )..load(['Alpha beta gamma.'], 0);
    s.play();
    await _settle();
    await s.pause();
    s.play();
    await _settle();
    // The last word named was "gamma.", so reading goes on from there.
    expect(engine.spoken.last, 'gamma.');
    s.dispose();
  });

  test('skip moves a sentence and reads from its start', () async {
    final engine = _FakeEngine()..autoFinish = false;
    final s = ForkTtsSession(
      engine: engine,
      onMark: (_, __, ___) {},
      onSectionEnd: () async => false,
    )..load(['A one.', 'B two.', 'C three.'], 0);
    s.play();
    await _settle();
    await s.skip(1);
    await _settle();
    expect(s.index, 1);
    expect(engine.spoken.last, 'B two.');
    await s.skip(-5);
    await _settle();
    expect(s.index, 0);
    s.dispose();
  });

  test('a choice keeps its engine', () {
    const c = ForkTtsChoice(engine: ForkTtsEngineKind.server, speed: 1.5);
    expect(c.copyWith(speed: 2).engine, ForkTtsEngineKind.server);
    expect(ForkTtsSettings.clampSpeed(9), ForkTtsSettings.maxSpeed);
  });

  test('play after a sample over a held sentence reads it again', () async {
    final engine = _HoldingEngine()..autoFinish = false;
    final s = ForkTtsSession(
      engine: engine,
      onMark: (_, __, ___) {},
      onSectionEnd: () async => false,
    )..load(['Alpha beta gamma.'], 0);
    s.play();
    await _settle();
    await s.pause();
    // The voice sheet plays a sample, which stops the held sentence.
    await engine.preview(const ForkTtsVoice(id: 'v', label: 'V'), 'sample');
    await _settle();
    s.play();
    await _settle();
    expect(s.playing, isTrue);
    expect(engine.resumes, 0);
    expect(engine.spoken.length, 2);
    s.dispose();
  });

  test('a held sentence still reading resumes where it was', () async {
    final engine = _HoldingEngine()..autoFinish = false;
    final s = ForkTtsSession(
      engine: engine,
      onMark: (_, __, ___) {},
      onSectionEnd: () async => false,
    )..load(['Alpha beta gamma.'], 0);
    s.play();
    await _settle();
    await s.pause();
    s.play();
    await _settle();
    expect(engine.resumes, 1);
    expect(engine.spoken.length, 1);
    s.dispose();
  });

  test('a clip that fails says so and stops, and play tries again', () async {
    final engine = _HoldingEngine()..fail = true;
    final errors = <String>[];
    final s = ForkTtsSession(
      engine: engine,
      onMark: (_, __, ___) {},
      onSectionEnd: () async => false,
      onError: errors.add,
    )..load(['Alpha.'], 0);
    s.play();
    await _settle();
    expect(errors, ['no clip']);
    expect(s.playing, isFalse);
    engine
      ..fail = false
      ..autoFinish = true;
    s.play();
    await _settle();
    expect(engine.spoken, ['Alpha.', 'Alpha.']);
  });

  test('the server speed only stands in when no speed was set here', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await ForkTtsSettings.hasDefaultSpeed(), isFalse);
    await ForkTtsSettings.setDefaultSpeed(1.0);
    expect(await ForkTtsSettings.hasDefaultSpeed(), isTrue);
  });

  test("a book's own choice only counts for its engine", () async {
    SharedPreferences.setMockInitialValues({});
    const v = ForkTtsVoice(id: 'bm_george', label: 'George', providerId: '1');
    await ForkTtsSettings.setForBook(
      '42',
      const ForkTtsChoice(
        engine: ForkTtsEngineKind.server,
        voice: v,
        speed: 1.5,
      ),
    );
    final server = await ForkTtsSettings.forBook('42', bookOrbit: true);
    expect(server.voice?.id, 'bm_george');
    expect(server.speed, 1.5);
    await ForkTtsSettings.setEngine(ForkTtsEngineKind.device);
    final device = await ForkTtsSettings.forBook('42', bookOrbit: true);
    expect(device.engine, ForkTtsEngineKind.device);
    expect(device.voice, isNull);
    expect(device.speed, 1.0);
  });

  group('the voice sheet opens short', () {
    ForkTtsVoice v(String id) => ForkTtsVoice(id: id, label: id);
    final all = [
      for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) v(id),
    ];

    test('the voice in use, then the recent ones, then the list in order', () {
      final short = forkTtsShortList(all, v('e'), ['g', 'e', 'c']);
      expect(short.map((x) => x.id), ['e', 'g', 'c', 'a', 'b']);
    });

    test('five at most, and none twice', () {
      final short = forkTtsShortList(all, v('a'), [
        'a',
        'b',
        'c',
        'd',
        'e',
        'f',
      ]);
      expect(short.map((x) => x.id), ['a', 'b', 'c', 'd', 'e']);
    });

    test('a recent voice the server no longer has is passed over', () {
      final short = forkTtsShortList(all, null, ['gone', 'h']);
      expect(short.map((x) => x.id), ['h', 'a', 'b', 'c']);
    });

    test('the newest pick goes first and only eight are kept', () {
      final r = forkTtsRecent(['1', '2', '3', '4', '5', '6', '7', '8'], '5');
      expect(r, ['5', '1', '2', '3', '4', '6', '7', '8']);
      expect(forkTtsRecent(r, 'new').length, 8);
      expect(forkTtsRecent(r, 'new').last, '7');
    });
  });
}
