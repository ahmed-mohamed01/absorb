import 'dart:async';

import 'package:absorb/services/fork/tts_engines.dart';
import 'package:absorb/services/fork/tts_session.dart';
import 'package:absorb/services/fork/tts_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads each sentence by naming its words, then finishes, unless held.
class _FakeEngine implements ForkTtsEngine {
  final spoken = <String>[];
  Completer<bool>? current;
  bool autoFinish = true;
  int stops = 0;

  @override
  Future<bool> speak(String text,
      {required ForkTtsWordCallback onWord, List<String> upcoming = const []}) async {
    spoken.add(text);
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
  @override
  Future<void> dispose() async {}
}

/// Holds a sentence on pause, like BookOrbit's voices, and can fail a clip.
class _HoldingEngine extends _FakeEngine {
  int resumes = 0;
  bool fail = false;

  @override
  Future<bool> speak(String text,
      {required ForkTtsWordCallback onWord, List<String> upcoming = const []}) {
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

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test('words are placed by their share of the letters', () {
    const text = 'One two three';
    final words = forkWordSpans(text);
    expect(words, [(0, 3), (4, 7), (8, 13)]);
    expect(forkWordAt(words, text.length, 0), 0);
    expect(forkWordAt(words, text.length, 0.35), 1);
    expect(forkWordAt(words, text.length, 1), 2);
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
        '42', const ForkTtsChoice(engine: ForkTtsEngineKind.server, voice: v, speed: 1.5));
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
    final all = [for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) v(id)];

    test('the voice in use, then the recent ones, then the list in order', () {
      final short = forkTtsShortList(all, v('e'), ['g', 'e', 'c']);
      expect(short.map((x) => x.id), ['e', 'g', 'c', 'a', 'b']);
    });

    test('five at most, and none twice', () {
      final short = forkTtsShortList(all, v('a'), ['a', 'b', 'c', 'd', 'e', 'f']);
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
