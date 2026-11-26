import 'package:absorb/services/fork/narration_words.dart';
import 'package:absorb/services/fork/timing_index_script.dart';
import 'package:absorb/services/media_overlay.dart';
import 'package:absorb/services/narration_script.dart';
import 'package:absorb/services/lyrics_service.dart';
import 'package:absorb/services/player_settings.dart';
import 'package:absorb/widgets/fork/read_along_style_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpSettings(
  WidgetTester tester, {
  required bool narrated,
  bool eink = false,
  VoidCallback? onChanged,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 330,
          child: StatefulBuilder(
            builder: (context, setState) => ForkReadAlongSettings(
              narrated: narrated,
              eink: eink,
              colors: const ColorScheme.dark(),
              page: Colors.black,
              ink: Colors.white,
              accent: Colors.orange,
              section: (label) => Text(label),
              onChanged: () => setState(() => onChanged?.call()),
            ),
          ),
        ),
      ),
    ),
  ),
);

void _setReadAlong({required String style, String mode = 'word'}) {
  SharedPreferences.setMockInitialValues({'readAlongMode': mode});
  final lyrics = LyricsService.instance;
  final previousMode = lyrics.readAlongMode;
  final previousStyle = ForkReadAlongStyle.current;
  addTearDown(() {
    lyrics.readAlongMode = previousMode;
    ForkReadAlongStyle.current = previousStyle;
  });
  lyrics.readAlongMode = mode;
  ForkReadAlongStyle.current = style;
}

void main() {
  SemanticsProperties card(WidgetTester tester, String title) => tester
      .widget<Semantics>(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              (w.properties.label ?? '').startsWith('$title. '),
        ),
      )
      .properties;

  testWidgets('style cards and follow cards save independently', (
    tester,
  ) async {
    _setReadAlong(style: 'marker');
    var changes = 0;
    await _pumpSettings(tester, narrated: true, onChanged: () => changes++);

    expect(find.text('Read along style'), findsOneWidget);
    expect(find.text('Read along mode'), findsOneWidget);
    // One compact row of five styles; Highlighter's two tips below it.
    for (final title in ['Glide', 'Highlighter', 'Lamplight', 'Ink trail']) {
      expect(
        tester.getTopLeft(find.text(title)).dy,
        tester.getTopLeft(find.text('Classic')).dy,
      );
    }
    expect(
      tester.getTopLeft(find.text('Marker')).dy,
      greaterThan(tester.getTopLeft(find.text('Classic')).dy),
    );
    expect(find.text('Strokes each line'), findsOneWidget);
    expect(card(tester, 'Word').selected, isTrue);
    expect(card(tester, 'Highlighter').selected, isTrue);
    expect(card(tester, 'Marker').selected, isTrue);

    await tester.tap(find.text('Sentence'));
    await tester.pumpAndSettle();
    expect(card(tester, 'Sentence').selected, isTrue);
    expect(card(tester, 'Sentence').inMutuallyExclusiveGroup, isTrue);
    expect(await PlayerSettings.getReadAlongMode(), 'sentence');
    expect(changes, 1);

    await tester.tap(find.text('Underline'));
    await tester.pumpAndSettle();
    expect(card(tester, 'Underline').selected, isTrue);
    expect(card(tester, 'Marker').selected, isFalse);
    expect(card(tester, 'Highlighter').selected, isTrue);
    await ForkReadAlongStyle.load();
    expect(ForkReadAlongStyle.current, 'pen');
    expect(changes, 2);

    await tester.tap(find.text('Lamplight'));
    await tester.pumpAndSettle();
    expect(find.text('Marker'), findsNothing);
    expect(card(tester, 'Word').selected, isTrue);
    expect(await PlayerSettings.getReadAlongMode(), 'sentence');

    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();
    expect(card(tester, 'Sentence').selected, isTrue);
  });

  testWidgets('Lamplight locks Sentence and keeps the caption line height', (
    tester,
  ) async {
    _setReadAlong(style: 'classic');
    var changes = 0;
    await _pumpSettings(tester, narrated: true, onChanged: () => changes++);
    final blank = find.text(' ');
    final before = tester.getSize(blank).height;
    expect(before, greaterThan(0));

    await tester.tap(find.text('Lamplight'));
    await tester.pumpAndSettle();
    final caption = find.text('Lamplight always follows words');
    expect(caption, findsOneWidget);
    expect(tester.getSize(caption).height, before);
    expect(card(tester, 'Word').selected, isTrue);
    expect(card(tester, 'Word').enabled, isTrue);
    expect(card(tester, 'Sentence').enabled, isFalse);
    await tester.tap(find.text('Sentence'));
    await tester.pumpAndSettle();
    expect(LyricsService.instance.readAlongMode, 'word');
    expect(await PlayerSettings.getReadAlongMode(), 'word');
    expect(changes, 1);

    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();
    expect(caption, findsNothing);
    expect(tester.getSize(blank).height, before);
    expect(card(tester, 'Sentence').enabled, isTrue);
  });

  testWidgets(
    'books without narration hide styles and can follow by sentence',
    (tester) async {
      _setReadAlong(style: 'lamp');
      await _pumpSettings(tester, narrated: false);
      expect(find.text('Read along style'), findsNothing);
      expect(find.byType(ForkReadAlongStylePicker), findsNothing);
      expect(find.text('Lamplight always follows words'), findsNothing);
      expect(card(tester, 'Sentence').enabled, isTrue);

      await tester.tap(find.text('Sentence'));
      await tester.pumpAndSettle();
      expect(card(tester, 'Sentence').selected, isTrue);
      expect(await PlayerSettings.getReadAlongMode(), 'sentence');
    },
  );

  testWidgets('e-ink hides style and follow controls', (tester) async {
    _setReadAlong(style: 'lamp');
    await _pumpSettings(tester, narrated: true, eink: true);
    expect(find.byType(ForkReadAlongStylePicker), findsNothing);
    expect(find.text('Sentence'), findsNothing);
  });

  testWidgets('page turn cards select their turn', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 330,
            child: ForkCardChoices<String>(
              colors: const ColorScheme.light(),
              selected: 'curl',
              onSelected: (value) => picked = value,
              cards: [
                for (final id in ['none', 'slide', 'curl', 'flip', 'ripple'])
                  ForkCard(
                    value: id,
                    title: id,
                    hint: 'turn',
                    painter: ForkPageTurnPainter(
                      kind: id,
                      page: Colors.white,
                      ink: Colors.black,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(card(tester, 'curl').selected, isTrue);
    await tester.tap(find.text('flip'));
    expect(picked, 'flip');
  });

  // Two audio files; the second starts 100 s into the book. Clip times
  // count from the start of their own file.
  final overlay = MediaOverlay.fromJson({
    'tracks': [
      {'href': 'a.mp3', 'type': 'audio/mpeg', 'duration': 100, 'start': 0},
      {'href': 'b.mp3', 'type': 'audio/mpeg', 'duration': 100, 'start': 100},
    ],
    'clips': [
      [0, 'c1.xhtml', 's1', 0, 10, 20],
      [0, 'c1.xhtml', 's2', 1, 10, 20],
      [0, 'c1.xhtml', 's3', 1, 30, 30],
      [0, 'c1.xhtml', 's4', 1, 40, 39],
    ],
    'sections': [],
  })!;
  final first = overlay.clips[0], second = overlay.clips[1];

  double fill(
    OverlayClip clip,
    double heard, {
    bool on = true,
    double speed = 1,
  }) => forkNarrationWordFill(
    wordMode: on,
    overlay: overlay,
    clip: clip,
    heard: heard,
    speed: speed,
  );

  test('follow by sentence asks for no fill', () {
    expect(fill(first, 15, on: false), -1);
  });

  test('fill is the share of the clip heard, a little ahead', () {
    expect(fill(first, 15), closeTo(0.515, 1e-9));
    expect(fill(first, 9), 0);
    expect(fill(first, 30), 1);
    expect(fill(overlay.clips[2], 130), 1);
  });

  test('the fill lead is scaled by playback speed', () {
    expect(fill(first, 15, speed: 2), closeTo(0.53, 1e-9));
    expect(fill(second, 115, speed: 0.5), closeTo(0.5075, 1e-9));
  });

  test('a clip in a later file is timed from that file', () {
    expect(fill(second, 115), closeTo(0.515, 1e-9));
    expect(fill(second, 105), 0);
  });

  test('the word rate follows playback speed for a positive clip span', () {
    expect(forkNarrationWordRate(clip: first, playing: true, speed: 1.5), 0.15);
    expect(forkNarrationWordRate(clip: first, playing: false, speed: 1.5), 0);
    expect(
      forkNarrationWordRate(clip: overlay.clips[2], playing: true, speed: 1.5),
      0,
    );
    expect(
      forkNarrationWordRate(clip: overlay.clips[3], playing: true, speed: 1.5),
      0,
    );
  });

  test('show source passes the style and falls back to the plain show', () {
    final s = forkNarrationShowSource('ch1.xhtml', 's"1', 0.25, 'glide');
    expect(
      s,
      contains(
        '__absorbMO.showWords("ch1.xhtml", "s\\"1", 0.2500, "glide", 0.00000)',
      ),
    );
    expect(s, contains('__absorbMO.show("ch1.xhtml", "s\\"1")'));
  });

  test(
    'show passes the sentence sentinel or the word fill in the chosen style',
    () {
      final previousStyle = ForkReadAlongStyle.current;
      addTearDown(() => ForkReadAlongStyle.current = previousStyle);
      ForkReadAlongStyle.current = 'glide';

      final sentence = forkNarrationShow(overlay, second, 115, false, false, 1);
      expect(
        sentence,
        contains('showWords("c1.xhtml", "s2", -1.0000, "glide", 0.00000)'),
      );

      final wordFill = fill(second, 115).toStringAsFixed(4);
      final glideWord = forkNarrationShow(overlay, second, 115, true, true, 1);
      expect(
        glideWord,
        contains('showWords("c1.xhtml", "s2", $wordFill, "glide", 0.10000)'),
      );

      ForkReadAlongStyle.current = 'lamp';
      final word = forkNarrationShow(overlay, second, 115, false, true, 1);
      expect(
        word,
        contains('showWords("c1.xhtml", "s2", $wordFill, "lamp", 0.10000)'),
      );
    },
  );

  test('old sentence highlights never pile up in the book frame', () {
    // Timers in the book's iframe can stall on Android WebView, so the
    // fading group must not rely on one to leave: each new sentence drops
    // the ones before, and the timer runs on the reader page.
    expect(
      forkNarrationWordScript,
      contains("layer.querySelectorAll('.absorb-mo-out')"),
    );
    expect(forkNarrationWordScript, isNot(contains('win.setTimeout')));
  });

  test('a sheet over the page stops the mark sliding until it is gone', () {
    expect(forkNarrationCalmSource(true), contains('__absorbMO.calm(true)'));
    expect(forkNarrationCalmSource(false), contains('__absorbMO.calm(false)'));
    // Each tick says whether the reader's menu or a sheet is up, so the
    // mark stops sliding while they animate and slides again after.
    final calm = forkNarrationShow(
      overlay,
      second,
      115,
      true,
      true,
      1,
      calm: true,
    );
    expect(calm, startsWith('${forkNarrationCalmSource(true)};'));
    expect(calm, contains('showWords("c1.xhtml", "s2"'));
    expect(
      forkNarrationShow(overlay, second, 115, true, true, 1),
      startsWith('${forkNarrationCalmSource(false)};'),
    );
    expect(forkNarrationWordScript, contains('MO.calm = function(on)'));
    expect(
      forkNarrationWordScript,
      contains('#absorb-mo-fx.absorb-mo-calm .absorb-mo-pill'),
    );
  });

  test('only the moving pill and glow get a layer of their own', () {
    expect(
      forkNarrationWordScript,
      contains('.absorb-mo-glow { will-change: transform; }'),
    );
    expect(
      forkNarrationWordScript,
      isNot(contains('z-index: 2147483000; will-change')),
    );
  });

  test('the ink fade sets one rule instead of rewriting its sheet', () {
    expect(forkNarrationWordScript, contains('rule.style.color = colour'));
  });

  test('the word script rides in the narration bootstrap', () {
    expect(narrationBootstrap(0xFFFF0000), contains('MO.showWords'));
  });

  test('Lamplight keeps surrounding text at 55% ink', () {
    expect(forkReadAlongDimOpacity, .55);
  });

  testWidgets('read-along demo holds still while the sheet moves', (
    tester,
  ) async {
    addTearDown(ForkPreviewMotion.reset);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: ForkReadAlongDemo(
          sentences: ['A short line.', 'Another one.'],
          style: 'glide',
          byWord: true,
          textStyle: TextStyle(fontSize: 16),
          ink: Colors.black,
          accent: Colors.orange,
          indent: 0,
          gap: 8,
          textAlign: TextAlign.start,
          textDirection: TextDirection.ltr,
        ),
      ),
    );
    // Opening counts as movement: nothing plays until it settles.
    expect(ForkPreviewMotion.busy.value, isTrue);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pump(ForkPreviewMotion.settleDelay);
    expect(ForkPreviewMotion.busy.value, isFalse);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump(const Duration(milliseconds: 100));

    // A scroll pauses it; steady scrolling keeps it paused.
    ForkPreviewMotion.poke();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.binding.hasScheduledFrame, isFalse);
    for (var i = 0; i < 5; i++) {
      ForkPreviewMotion.poke();
      await tester.pump(const Duration(milliseconds: 200));
      expect(ForkPreviewMotion.busy.value, isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
    }

    await tester.pump(ForkPreviewMotion.settleDelay);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  for (final still in [false, true]) {
    testWidgets('read-along demo lays out RTL and disposes (still: $still)', (
      tester,
    ) async {
      const width = 320.0;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: const Directionality(
            textDirection: TextDirection.rtl,
            child: Center(
              child: SizedBox(
                width: width,
                child: ForkReadAlongDemo(
                  sentences: ['هذه جملة قصيرة', 'وهذه جملة أخرى'],
                  style: 'lamp',
                  byWord: true,
                  textStyle: TextStyle(fontSize: 16),
                  ink: Colors.black,
                  accent: Colors.orange,
                  indent: 12,
                  gap: 8,
                  textAlign: TextAlign.start,
                  textDirection: TextDirection.rtl,
                ),
              ),
            ),
          ),
        ),
      );

      final paragraphs = find.descendant(
        of: find.byType(ForkReadAlongDemo),
        matching: find.byType(CustomPaint),
      );
      expect(paragraphs, findsNWidgets(2));
      for (final paragraph in tester.widgetList<CustomPaint>(paragraphs)) {
        expect(paragraph.size.width, width);
      }
      if (still) expect(tester.binding.hasScheduledFrame, isFalse);

      for (final delta in [100, 900, 900, 350, 3500]) {
        await tester.pump(Duration(milliseconds: delta));
        expect(tester.takeException(), isNull);
        if (still) expect(tester.binding.hasScheduledFrame, isFalse);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  // All the scripts share one window.__absorbMO, so a word-script function
  // named like one of the others replaces it. Only the wrapped ones may.
  test('the word script reuses no other script function name', () {
    final defined = RegExp(r'MO\.(\w+) = ');
    Set<String> names(String js) => {
      for (final m in defined.allMatches(js)) m.group(1)!,
    };
    final mine = names(forkNarrationWordScript);
    final upstream = narrationBootstrap(0xFFFF0000)
        .replaceAll(forkNarrationWordScript, '')
        .replaceAll(forkNarrationPositionsScript, '');
    final others = names(upstream)..addAll(names(forkNarrationPositionsScript));
    expect(mine.intersection(others), {'clear', 'css'});
  });

  group('word-level read along', () {
    final words = MediaOverlay.fromJson({
      'tracks': [
        {'href': 'a.mp3', 'type': 'audio/mpeg', 'duration': 100, 'start': 0},
        {'href': 'b.mp3', 'type': 'audio/mpeg', 'duration': 100, 'start': 100},
      ],
      'clips': [
        [0, 'c1.xhtml', 'ch1-s0-w0', 0, 1, 1.5],
        [0, 'c1.xhtml', 'ch1-s0-w1', 0, 1.6, 2],
        [0, 'c1.xhtml', 'ch1-s1-w0', 0, 2.2, 3],
        [0, 'c1.xhtml', 'ch1-s1-w1', 1, 0, 0.5],
        [0, 'c1.xhtml', 'title', 1, 0.5, 4],
      ],
      'sections': [],
    })!;

    test('groups words into their sentences, split where the file changes', () {
      final g = forkSentenceTimedWords(words);
      expect(g.clips.map((c) => c.fragment), [
        'ch1-s0',
        'ch1-s1',
        'ch1-s1',
        'title',
      ]);
      expect(g.clips.first.begin, 1);
      expect(g.clips.first.end, 2);
      expect(forkTimedWords(g.clips.first)!.map((w) => w.id), [
        'ch1-s0-w0',
        'ch1-s0-w1',
      ]);
      expect(forkTimedWords(g.clips[2])!.single.id, 'ch1-s1-w1');
      expect(forkTimedWords(g.clips.last), isNull);
      expect(g.clipAt(1.8)!.fragment, 'ch1-s0');
      expect(g.clipAt(100.2)!.fragment, 'ch1-s1');
    });

    test('a sentence-level read along is left as it is', () {
      expect(identical(forkSentenceTimedWords(overlay), overlay), isTrue);
    });

    test('schedules the words from the one being read, in real seconds', () {
      final w = forkTimedWords(forkSentenceTimedWords(words).clips.first)!;
      final s = forkWordSchedule(w, 1.2, 2);
      expect(s, [
        ['ch1-s0-w0', -0.1, 0.15],
        ['ch1-s0-w1', 0.2, 0.4],
      ]);
      expect(forkWordSchedule(w, 1.7, 1).map((e) => e[0]), ['ch1-s0-w1']);
    });

    test('finds the word being read, and the next one in a pause', () {
      final w = forkTimedWords(forkSentenceTimedWords(words).clips.first)!;
      expect(forkWordAt(w, 1.25)!.word.id, 'ch1-s0-w0');
      expect(forkWordAt(w, 1.25)!.progress, closeTo(.5, 1e-9));
      expect(forkWordAt(w, 1.55)!.word.id, 'ch1-s0-w1');
      expect(forkWordAt(w, 1.55)!.progress, 0);
      expect(forkWordAt(w, 9)!.progress, 1);
    });

    test('word mode marks the timed word', () {
      final g = forkSentenceTimedWords(words);
      final js = forkNarrationShow(g, g.clips.first, 1.2, true, true, 1);
      expect(js, contains('showTimed('));
      expect(js, contains('"ch1-s0-w0"'));
      expect(
        forkNarrationShow(g, g.clips.first, 1.2, false, true, 1),
        isNot(contains('showTimed(')),
      );
    });

    test(
      'word mode moves on by the sentence\'s own pace, and stops when paused',
      () {
        final g = forkSentenceTimedWords(words);
        final clip = g.clips.first;
        final rate = forkNarrationWordRate(clip: clip, playing: true, speed: 2);
        // Where the page can't place a word it falls back to this pace, not
        // to a whole sentence a second.
        expect(rate, closeTo(2 / (clip.end - clip.begin), 1e-9));
        expect(
          forkNarrationShow(g, clip, 1.2, true, true, 2),
          contains(', ${rate.toStringAsFixed(5)}, '),
        );
        expect(
          forkNarrationShow(g, clip, 1.2, true, false, 2),
          contains(', 0.00000, '),
        );
      },
    );
  });
}
