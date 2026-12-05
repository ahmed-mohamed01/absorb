import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/constellations_jump.dart';
import 'package:absorb/widgets/fork/constellations_session.dart';
import 'package:absorb/widgets/fork/story_cut_bridge.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

StoryGuide _fixture() => StoryGuide.fromJson(
  jsonDecode(
        File('test/fork/fixtures/story_guide_payload.json').readAsStringSync(),
      )
      as Map<String, dynamic>,
);

ReaderCut _cut(int s, int? o) =>
    (s: s, o: o, placedQuotes: const {}, matches: true);

class _FakeBridge implements StoryCutBridge {
  _FakeBridge(this.guide, this.next);

  @override
  final StoryGuide guide;
  ReaderCut? next;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<ReaderCut?> cut() async {
    calls++;
    await gate?.future;
    return next;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _debounce = Duration(milliseconds: 20);

Future<void> _settle() async {
  await Future<void>.delayed(const Duration(milliseconds: 40));
  await pumpEventQueue();
}

/// A session with the fixture guide, cut at (3, 70).
Future<(ConstellationsSession, _FakeBridge)> _session() async {
  final guides = StreamController<StoryGuide?>();
  late _FakeBridge bridge;
  final session = ConstellationsSession(
    guides: guides.stream,
    bridgeFor: (g) => bridge = _FakeBridge(g, _cut(3, 70)),
    debounce: _debounce,
  );
  addTearDown(session.dispose);
  guides.add(_fixture());
  await pumpEventQueue();
  return (session, bridge);
}

const _newer = (
  cfi: 'epubcfi(/6/10!/4/2/1:0)',
  chapter: 'Chapter 3',
  progress: 0.2,
);

const _back = (
  cfi: 'epubcfi(/6/8!/4/2/1:0)',
  chapter: 'Chapter 1',
  progress: 0.41,
);

StoryGuide _bob() => StoryGuide.fromJson(
  jsonDecode(File('test/fork/fixtures/bob_guide.json').readAsStringSync())
      as Map<String, dynamic>,
);

void main() {
  test('a session started offline can reconnect on an unfrozen relocation', () {
    final offline = ConstellationsSession(
      guides: const Stream.empty(),
      bridgeFor: (_) => null,
      startedOffline: true,
    );
    final online = ConstellationsSession(
      guides: const Stream.empty(),
      bridgeFor: (_) => null,
    );
    addTearDown(offline.dispose);
    addTearDown(online.dispose);
    expect(online.shouldReconnect(offline: false), isFalse);
    expect(offline.shouldReconnect(offline: true), isFalse);
    offline.freeze(_back);
    expect(offline.shouldReconnect(offline: false), isFalse);
    offline.release();
    expect(offline.shouldReconnect(offline: false), isTrue);
  });

  test('the way back uses the guide chapter on a shifted spine', () async {
    const text = 'Current chapter';
    final hash = sha256.convert(utf8.encode(text)).toString().substring(0, 8);
    final guide = StoryGuide.fromJson({
      'sections': [
        {'s': 8, 'chars': 3, 'h': 'earlier', 'title': 'Chapter 6'},
        {'s': 10, 'chars': text.length, 'h': hash, 'title': 'Chapter 8'},
      ],
    });
    final session = ConstellationsSession(
      guides: Stream.value(guide),
      bridgeFor: (guide) => StoryCutBridge.withCall(guide, (body, args) async {
        if (args['index'] != 8) return null;
        return {'chars': text.length, 'flat': text};
      }),
    );
    addTearDown(session.dispose);
    await pumpEventQueue();
    final origin = await constellationsReaderOrigin(
      session,
      cfi: 'reader-cfi',
      spineIndex: 8,
      progress: 0.2,
    );
    expect(origin?.chapter, 'Chapter 8');
  });

  test(
    'a failed read clears the cut and the next good read restores it',
    () async {
      final (session, bridge) = await _session();
      expect(session.state.value.cut, _cut(3, 70));
      bridge.next = null;
      session.relocated();
      await _settle();
      expect(session.state.value.cut, constellationsNoCut);
      bridge.next = _cut(4, 20);
      session.relocated();
      await _settle();
      expect(session.state.value.cut, _cut(4, 20));
    },
  );

  test(
    'a relocation invalidates an in-flight cut during the debounce',
    () async {
      final (session, bridge) = await _session();
      final gate = bridge.gate = Completer<void>();
      session.relocated();
      await _settle();
      expect(bridge.calls, 2);
      bridge.next = _cut(4, 20);
      session.relocated();
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(session.state.value.cut, _cut(3, 70));
      bridge.next = _cut(5, 10);
      await _settle();
      expect(session.state.value.cut, _cut(5, 10));
    },
  );

  group('copy', () {
    test('a title never ends in its own punctuation before the ?', () {
      expect(
        constellationsJumpTitle('Chapter 3', 'Chapter 3: Harrak.'),
        'Go to Chapter 3: Harrak?',
      );
      expect(
        constellationsJumpTitle('Chapter 3', 'Who goes there?!'),
        'Go to Chapter 3: Who goes there?',
      );
    });

    test('the dialog title names the chapter and the section title', () {
      expect(
        constellationsJumpTitle('Chapter 3', 'Harrak'),
        'Go to Chapter 3: Harrak?',
      );
      expect(constellationsJumpTitle('Chapter 3', null), 'Go to Chapter 3?');
      expect(constellationsJumpTitle('Chapter 3', '  '), 'Go to Chapter 3?');
    });

    test('a title that is only the chapter label is not repeated', () {
      expect(
        constellationsJumpTitle('Chapter 3', 'Chapter 3'),
        'Go to Chapter 3?',
      );
      expect(
        constellationsJumpTitle('Chapter 3', 'Chapter 3: Harrak'),
        'Go to Chapter 3: Harrak?',
      );
      expect(
        constellationsJumpTitle('Chapter 3', 'Chapter 3 \u2014 Harrak'),
        'Go to Chapter 3: Harrak?',
      );
      expect(
        constellationsJumpTitle('Chapter 3', 'Chapter 30'),
        'Go to Chapter 3: Chapter 30?',
      );
    });

    test('the from line and the chip label', () {
      expect(
        constellationsJumpFrom('Chapter 14', 0.62),
        "You're in Chapter 14 at 62%. A button will bring you back here.",
      );
      expect(constellationsBackLabel('Chapter 14', 0.62), 'Chapter 14 · 62%');
      expect(
        constellationsBackText('Chapter 14 · 62%'),
        'Back to Chapter 14 · 62%',
      );
    });
  });

  group('jump copy', () {
    test('chapters come from the target and the reader sections', () {
      final guide = _fixture();
      final from = constellationsOrigin(
        guide,
        cfi: 'epubcfi(/6/10!/4/2/1:0)',
        s: 4,
        progress: 0.413,
      );
      expect(from.chapter, 'Chapter 2');
      final quote = constellationsJumpCopy(
        guide,
        const GuideQuote(3, 11, 'The masked girl took the egg'),
        from: from,
      );
      expect(quote.title, 'Go to Chapter 1?');
      expect(quote.quote, 'The masked girl took the egg');
      expect(
        quote.from,
        "You're in Chapter 2 at 41%. A button will bring you back here.",
      );
      expect(constellationsBackLabelOf(from), 'Chapter 2 · 41%');
    });

    test('a section end names the section it lands on, without a quote', () {
      expect(constellationsJumpTarget(const GuideSectionEnd(3)), 4);
      expect(constellationsJumpTarget(const GuideQuote(3, 1, 'q')), 3);
      final copy = constellationsJumpCopy(
        _fixture(),
        const GuideSectionEnd(3),
        from: _back,
      );
      expect(copy.title, 'Go to Chapter 2?');
      expect(copy.quote, '');
    });

    test('an untitled section names the chapter it continues', () {
      final bob = _bob();
      // Section 7 has no title and continues "Chapter 3: Harrak." (section 6).
      expect(bob.section(7)?.title, isNull);
      final quote = constellationsJumpCopy(
        bob,
        const GuideQuote(7, 13267, 'x'),
        from: _back,
      );
      expect(quote.title, 'Go to Chapter 3: Harrak?');
      final end = constellationsJumpCopy(
        bob,
        const GuideSectionEnd(6),
        from: _back,
      );
      expect(end.title, 'Go to Chapter 3: Harrak?');
    });

    test('the from line names the stored origin', () {
      final copy = constellationsJumpCopy(
        _fixture(),
        const GuideQuote(4, 1, 'q'),
        from: (cfi: 'x', chapter: 'Chapter 14', progress: 0.62),
      );
      expect(
        copy.from,
        "You're in Chapter 14 at 62%. A button will bring you back here.",
      );
    });
  });

  group('dialog', () {
    Future<Future<bool>> open(WidgetTester tester, {String quote = 'Q'}) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final result = confirmJump(
        ctx,
        title: 'Go to Chapter 3: Harrak?',
        quote: quote,
        from: "You're in Chapter 14 at 62%. A button will bring you back here.",
      );
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('dialog shows Go to Chapter 3: Harrak?, the quote and the '
        'from line; Cancel returns false', (tester) async {
      final result = await open(tester, quote: 'The masked girl took the egg');
      expect(find.text('Go to Chapter 3: Harrak?'), findsOneWidget);
      expect(
        find.textContaining('The masked girl took the egg'),
        findsOneWidget,
      );
      expect(
        find.text(
          "You're in Chapter 14 at 62%. A button will bring you back here.",
        ),
        findsOneWidget,
      );
      expect(find.text('Go'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(find.text('Go to Chapter 3: Harrak?'), findsNothing);
    });

    testWidgets('Go returns true', (tester) async {
      final result = await open(tester);
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(await result, isTrue);
    });

    testWidgets('an empty quote leaves the quote line out', (tester) async {
      final result = await open(tester, quote: '');
      expect(
        find.byKey(const ValueKey('constellations-jump-quote')),
        findsNothing,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await result;
    });
  });

  group('session freeze', () {
    test('session frozen ignores relocations until release', () async {
      final (session, bridge) = await _session();
      expect(session.state.value.cut, _cut(3, 70));

      session.freeze(_back);
      expect(session.frozen, isTrue);
      expect(session.back, _back);
      bridge.next = _cut(4, 5);
      session.relocated();
      await _settle();
      expect(bridge.calls, 1);
      expect(session.state.value.cut, _cut(3, 70));

      session.release();
      expect(session.frozen, isFalse);
      expect(session.back, isNull);
      await _settle();
      expect(session.state.value.cut, _cut(4, 5));
    });

    test('after release, the next relocation moves the cut', () async {
      final (session, bridge) = await _session();
      session.freeze(_back);
      session.release();
      await _settle();
      bridge.next = _cut(4, 40);
      session.relocated();
      await _settle();
      expect(session.state.value.cut, _cut(4, 40));
    });

    test('a second open while one is opening or shown does nothing', () async {
      final (session, _) = await _session();
      final shown = Completer<void>();
      var opens = 0;
      final first = session.showOnce(() {
        opens++;
        return shown.future;
      });
      await session.showOnce(() async => opens++);
      expect(opens, 1);
      shown.complete();
      await first;
      await session.showOnce(() async => opens++);
      expect(opens, 2);
    });

    test('a jump right after the guide arrives keeps the first cut', () async {
      final guides = StreamController<StoryGuide?>();
      late _FakeBridge bridge;
      final session = ConstellationsSession(
        guides: guides.stream,
        bridgeFor: (g) =>
            bridge = _FakeBridge(g, _cut(3, 70))..gate = Completer<void>(),
        debounce: _debounce,
      );
      addTearDown(session.dispose);
      guides.add(_fixture());
      await pumpEventQueue();
      final settled = session.settled().then((_) => session.freeze(_back));
      bridge.gate!.complete();
      await settled;
      expect(session.frozen, isTrue);
      expect(session.state.value.cut, _cut(3, 70));
    });

    test('a cut already running when the jump freezes is dropped', () async {
      final (session, bridge) = await _session();
      bridge
        ..next = _cut(4, 5)
        ..gate = Completer<void>();
      session.relocated();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(bridge.calls, 2);
      session.freeze(_back);
      bridge.gate!.complete();
      await _settle();
      expect(session.state.value.cut, _cut(3, 70));
    });

    test('reading on from the jump target keeps the cut until the chip is '
        'closed', () async {
      final (session, bridge) = await _session();
      session.freeze(_back);
      for (final o in [10, 20, 30]) {
        bridge.next = _cut(4, o);
        session.relocated();
        await _settle();
        expect(session.state.value.cut, _cut(3, 70));
        expect(session.back, _back);
      }
      session.release();
      await _settle();
      expect(session.state.value.cut, _cut(4, 30));
    });

    test('a second jump keeps the cut and the first way back', () async {
      final (session, bridge) = await _session();
      session.freeze(_back);
      bridge.next = _cut(4, 5);
      session.freeze(_newer);
      await _settle();
      expect(session.back, _back);
      expect(constellationsBackLabelOf(session.back!), 'Chapter 1 · 41%');
      expect(session.state.value.cut, _cut(3, 70));
    });

    test('a second ask while one is pending is ignored', () async {
      final (session, _) = await _session();
      final pending = Completer<bool>();
      var asked = 0;
      final first = session.askOnce(() {
        asked++;
        return pending.future;
      });
      final second = await session.askOnce(() async {
        asked++;
        return true;
      });
      expect(second, isFalse);
      expect(asked, 1);
      pending.complete(true);
      expect(await first, isTrue);
      expect(
        await session.askOnce(() async {
          asked++;
          return false;
        }),
        isFalse,
      );
      expect(asked, 2);
    });

    test('a failed ask frees the guard', () async {
      final (session, _) = await _session();
      await expectLater(
        session.askOnce(() async => throw StateError('x')),
        throwsStateError,
      );
      expect(await session.askOnce(() async => true), isTrue);
    });

    test(
      'a frozen cut survives provenance changes but clears on replacement',
      () async {
        final guides = StreamController<StoryGuide?>();
        final bridges = <_FakeBridge>[];
        final session = ConstellationsSession(
          guides: guides.stream,
          bridgeFor: (g) {
            final bridge = _FakeBridge(g, _cut(3, 70));
            bridges.add(bridge);
            return bridge;
          },
          debounce: _debounce,
        );
        addTearDown(guides.close);
        addTearDown(session.dispose);
        final guide = _fixture();
        guides.add(guide);
        await pumpEventQueue();
        session.freeze(_back);

        final relabelled = guide.withProvenance('Imported guide');
        guides.add(relabelled);
        await pumpEventQueue();
        expect(session.state.value.guide, same(relabelled));
        expect(session.state.value.cut, _cut(3, 70));

        final replacement = _bob();
        guides.add(replacement);
        await pumpEventQueue();
        expect(session.state.value.guide, same(replacement));
        expect(session.state.value.cut, constellationsNoCut);
        expect(session.back, _back);
        expect(bridges, hasLength(1));

        session.release();
        await _settle();
        expect(session.state.value.cut, _cut(3, 70));
        expect(bridges, hasLength(2));
      },
    );

    test('release without a freeze does nothing', () async {
      final (session, bridge) = await _session();
      var notified = 0;
      session.addListener(() => notified++);
      session.release();
      await _settle();
      expect(notified, 0);
      expect(bridge.calls, 1);
    });
  });

  group('back chip', () {
    Future<List<String>> pumpLayer(
      WidgetTester tester,
      ConstellationsSession session,
    ) async {
      final shown = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                const SizedBox.expand(),
                ConstellationsBackLayer(session: session, onBack: shown.add),
              ],
            ),
          ),
        ),
      );
      return shown;
    }

    testWidgets('back chip calls onBack and then hides', (tester) async {
      late ConstellationsSession session;
      await tester.runAsync(() async => (session, _) = await _session());
      final shown = await pumpLayer(tester, session);
      expect(find.byType(ConstellationsBackChip), findsNothing);

      session.freeze(_back);
      await tester.pump();
      expect(find.text('Back to Chapter 1 · 41%'), findsOneWidget);

      await tester.tap(find.text('Back to Chapter 1 · 41%'));
      await tester.pump();
      expect(shown, [_back.cfi]);
      expect(session.frozen, isFalse);
      expect(find.byType(ConstellationsBackChip), findsNothing);
      await tester.pump(_debounce * 2);
    });

    testWidgets('Back from a chained jump returns to the first origin with '
        'its cut', (tester) async {
      late ConstellationsSession session;
      late _FakeBridge bridge;
      await tester.runAsync(() async => (session, bridge) = await _session());
      final shown = await pumpLayer(tester, session);
      session.freeze(_back);
      bridge.next = _cut(4, 5);
      session.relocated();
      session.freeze(_newer);
      await tester.pump(_debounce * 2);
      expect(find.text('Back to Chapter 1 · 41%'), findsOneWidget);

      bridge.next = _cut(3, 70);
      await tester.tap(find.text('Back to Chapter 1 · 41%'));
      await tester.pump();
      await tester.pump(_debounce * 2);
      await tester.pump();
      expect(shown, [_back.cfi]);
      expect(session.frozen, isFalse);
      expect(session.state.value.cut, _cut(3, 70));
    });

    testWidgets('close on the chip releases the freeze', (tester) async {
      late ConstellationsSession session;
      await tester.runAsync(() async => (session, _) = await _session());
      final shown = await pumpLayer(tester, session);
      session.freeze(_back);
      await tester.pump();

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(shown, isEmpty);
      expect(session.frozen, isFalse);
      expect(find.byType(ConstellationsBackChip), findsNothing);
      await tester.pump(_debounce * 2);
    });

    testWidgets('the chip calls its callbacks', (tester) async {
      var back = 0, close = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConstellationsBackChip(
              label: 'Chapter 14 · 62%',
              onBack: () => back++,
              onClose: () => close++,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Back to Chapter 14 · 62%'));
      await tester.tap(find.byTooltip('Close'));
      expect((back, close), (1, 1));
    });
  });
}
