import 'package:absorb/services/fork/recap_cut.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const ok = {
    'state': 'ok',
    'position': {
      'chapterIndex': 12,
      'percentage': 42.5,
      'cfi': 'epubcfi(/6/26!/4/2)',
      'chapterTitle': 'The Wax Seal',
    },
    'cut': {
      's': 12,
      'placedQuotes': ['the letter', 'a seal'],
    },
  };

  test('reads the cut and the place from a recap', () {
    final place = recapPlace(ok)!;
    expect(place.cut.s, 12);
    expect(place.cut.placedQuotes, {'the letter', 'a seal'});
    expect(place.cfi, 'epubcfi(/6/26!/4/2)');
    expect(place.progress, closeTo(0.425, 1e-9));
  });

  test('the cut shows placed quotes in its section and nothing after', () {
    final cut = recapPlace(ok)!.cut;
    expect(anchorVisible(const GuideQuote(11, 0, 'x'), cut), isTrue);
    expect(anchorVisible(const GuideQuote(12, 5, 'the letter'), cut), isTrue);
    expect(anchorVisible(const GuideQuote(12, 5, 'later'), cut), isFalse);
    expect(anchorVisible(const GuideSectionEnd(12), cut), isFalse);
    expect(anchorVisible(const GuideQuote(13, 0, 'a seal'), cut), isFalse);
  });

  test('a server without the cut is cut at its chapter start', () {
    final place = recapPlace({...ok, 'cut': null})!;
    expect(place.cut.s, 12);
    expect(place.cut.o, isNull);
    expect(anchorVisible(const GuideQuote(11, 0, 'x'), place.cut), isTrue);
    expect(anchorVisible(const GuideQuote(12, 0, 'x'), place.cut), isFalse);
  });

  test('no position gives nothing', () {
    expect(recapPlace({'state': 'no-position', 'cut': null}), isNull);
    expect(recapPlace({...ok, 'position': null}), isNull);
    expect(
      recapPlace({
        ...ok,
        'cut': {'s': 'x'},
      }),
      isNull,
    );
  });

  test('stray quote values are skipped and progress is clamped', () {
    final place = recapPlace({
      ...ok,
      'position': {'cfi': 'c', 'percentage': 140},
      'cut': {
        's': 2,
        'placedQuotes': ['a', 3, null],
      },
    })!;
    expect(place.cut.placedQuotes, {'a'});
    expect(place.progress, 1.0);
  });

  test('a saved CFI is cut at a chapter start it cannot be before', () {
    final place = cfiPlace('epubcfi(/6/26[ch12]!/4/2/1:30)', 0.42)!;
    // Spine item 12, cut two back for the drift the reader allows.
    expect(place.cut.s, 10);
    expect(place.cut.o, isNull);
    expect(place.cfi, 'epubcfi(/6/26[ch12]!/4/2/1:30)');
    expect(place.progress, 0.42);
  });

  test('a CFI without a spine step gives nothing', () {
    expect(cfiPlace('', 0.5), isNull);
    expect(cfiPlace('epubcfi(/4/2/1:3)', 0.5), isNull);
    expect(cfiPlace('epubcfi(/6/1!/4)', 0.5), isNull);
    expect(cfiPlace('not a cfi', 0.5), isNull);
  });

  test('a CFI near the start never cuts before the book', () {
    expect(cfiPlace('epubcfi(/6/4!/4/2)', 0.01)!.cut.s, 0);
  });

  group('openPlace', () {
    RecapPlace served(String cfi, int s, double progress) => (
      cut: (s: s, o: 0, placedQuotes: const {'q'}, matches: false),
      cfi: cfi,
      progress: progress,
    );
    const ch12 = 'epubcfi(/6/26[ch12]!/4/2/1:30)';
    const ch12Later = 'epubcfi(/6/26[ch12]!/4/40/1:3)';
    const ch9 = 'epubcfi(/6/20[ch9]!/4/2/1:3)';
    const ch14 = 'epubcfi(/6/30[ch14]!/4/2/1:3)';

    test('the server place stands when this device agrees', () {
      final recap = served(ch12, 13, 0.4);
      expect(
        openPlace(recap: recap, savedCfi: ch12, savedProgress: 0.4),
        same(recap),
      );
      expect(
        openPlace(recap: recap, savedCfi: null, savedProgress: 0),
        same(recap),
      );
    });

    test('a local rewind to an earlier chapter wins', () {
      final place = openPlace(
        recap: served(ch12, 13, 0.4),
        savedCfi: ch9,
        savedProgress: 0.3,
      )!;
      // Three spine items back from the server's placed section 13.
      expect(place.cut.s, 10);
      expect(place.cut.o, isNull);
      expect(place.cfi, ch9);
      expect(place.progress, 0.3);
    });

    test('a local rewind in the same chapter cuts at its start', () {
      final place = openPlace(
        recap: served(ch12Later, 13, 0.42),
        savedCfi: ch12,
        savedProgress: 0.4,
      )!;
      expect(place.cut.s, 13);
      expect(place.cut.o, isNull);
    });

    test('a device ahead of the server keeps the server place', () {
      final recap = served(ch12, 13, 0.4);
      expect(
        openPlace(recap: recap, savedCfi: ch14, savedProgress: 0.5),
        same(recap),
      );
    });

    test('offline cuts from the saved CFI alone', () {
      expect(
        openPlace(recap: null, savedCfi: ch12, savedProgress: 0.4)!.cut.s,
        10,
      );
      expect(openPlace(recap: null, savedCfi: null, savedProgress: 0), isNull);
    });
  });
}
