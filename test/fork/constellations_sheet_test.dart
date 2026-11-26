import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/corner_style.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/services/fork/theme/corners.dart';
import 'package:absorb/widgets/fork/constellations_entity.dart';
import 'package:absorb/widgets/fork/constellations_list.dart';
import 'package:absorb/widgets/fork/constellations_session.dart';
import 'package:absorb/widgets/fork/constellations_sheet.dart';
import 'package:absorb/widgets/fork/constellations_sky.dart';
import 'package:absorb/widgets/fork/constellations_story.dart';
import 'package:absorb/widgets/fork/story_cut_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _fixtureJson() =>
    jsonDecode(
          File(
            'test/fork/fixtures/story_guide_payload.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

StoryGuide _fixture() => StoryGuide.fromJson(_fixtureJson());

StoryGuide _bob() => StoryGuide.fromJson(
  jsonDecode(File('test/fork/fixtures/bob_guide.json').readAsStringSync())
      as Map<String, dynamic>,
);

StoryGuide _untitled() {
  final json = _fixtureJson();
  for (final section in json['sections'] as List) {
    (section as Map)['title'] = null;
  }
  return StoryGuide.fromJson(json);
}

ReaderCut _cut(int s, int? o) =>
    (s: s, o: o, placedQuotes: const {}, matches: true);

ValueNotifier<GuideCut> _state(StoryGuide guide, int s, int? o) =>
    ValueNotifier((guide: guide, cut: _cut(s, o)));

Widget _entityFake(ConstellationsEntityArgs a) => Text('entity:${a.entityKey}');

Widget _skyFake(ConstellationsSkyArgs a) => const Text('sky');

Future<void> _pump(
  WidgetTester tester,
  ValueListenable<GuideCut> state, {
  DateTime? offlineSavedAt,
  void Function(BuildContext, GuideAnchor)? onAskJump,
}) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ConstellationsSheet(
          state: state,
          progress: 0.41,
          offlineSavedAt: offlineSavedAt,
          onAskJump: onAskJump ?? (_, _) {},
          entityPageBuilder: _entityFake,
          skyBuilder: _skyFake,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Opens the sheet the way the reader does, from a button under the app.
Future<void> _open(
  WidgetTester tester,
  ValueListenable<GuideCut> state, {
  ConstellationsAskJump? onAskJump,
}) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showConstellationsSheet(
              context,
              state: state,
              progress: 0.41,
              onAskJump: onAskJump ?? (_, _) async => false,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

ScrollController _sheetController(WidgetTester tester) => tester
    .widget<ConstellationsSheet>(find.byType(ConstellationsSheet))
    .scrollController!;

Finder _rowNamed(String name) => find.descendant(
  of: find.byType(ConstellationsRow),
  matching: find.text(name),
);

class _FakeBridge implements StoryCutBridge {
  _FakeBridge(this.guide, this.next);

  @override
  final StoryGuide guide;
  ReaderCut? next;
  int calls = 0;

  @override
  Future<ReaderCut?> cut() async {
    calls++;
    return next;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('chapter labels', () {
    test('an untitled section takes the chapter it continues', () {
      final bob = _bob();
      expect(constellationsSectionLabel(bob, 7), 'Chapter 3: Harrak.');
      expect(
        constellationsCutLabel(bob, _cut(7, 500), 0.15),
        'Up to Ch 3 · 15%',
      );
    });

    test('the chip shortens numbered chapter titles only', () {
      expect(constellationsChipSection('Chapter 13: The Cleansing'), 'Ch 13');
      expect(constellationsChipSection('Chap. XIV'), 'Ch XIV');
      expect(constellationsChipSection('CHAPTER IX - Home'), 'Ch IX');
      expect(constellationsChipSection('Ch. 4'), 'Ch 4');
      expect(constellationsChipSection('Ch7'), 'Ch 7');
      expect(constellationsChipSection('Prologue'), 'Prologue');
      expect(constellationsChipSection('Chapter Mix'), 'Chapter Mix');
      expect(constellationsChipSection('Charles 2'), 'Charles 2');
    });

    testWidgets('a narrow chip cuts the chapter, never the percentage', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 200,
                child: ConstellationsCutText(
                  'Up to A Very Long Untitled Section Name · 55%',
                ),
              ),
            ),
          ),
        ),
      );
      final pct = find.text(' · 55%');
      expect(pct, findsOneWidget);
      expect(tester.getTopRight(pct).dx, lessThanOrEqualTo(200));
      expect(tester.takeException(), isNull);
    });

    test('a guide without titles shows no chapter number', () {
      final guide = _untitled();
      expect(constellationsSectionLabel(guide, 4), isNull);
      expect(constellationsCutLabel(guide, _cut(4, 10), 0.15), 'Up to 15%');
      expect(constellationsCutLabel(guide, _cut(4, 10), null), '');
    });
  });

  late StoryGuide guide;

  setUp(() => guide = _fixture());

  group('lists', () {
    testWidgets('rows per tab match the cut at mid-book', (tester) async {
      final view = cutGuide(guide, _cut(3, 70));
      await _pump(tester, _state(guide, 3, 70));

      final people = view.entitiesByTab[GuideTab.people]!;
      expect(people, isNotEmpty);
      expect(find.text('People ${people.length}'), findsOneWidget);
      expect(find.text('Places 0'), findsOneWidget);
      expect(find.text('Terms 0'), findsOneWidget);
      expect(find.byType(ConstellationsRow), findsNWidgets(people.length));
      for (final entry in people) {
        expect(_rowNamed(entry.displayName), findsOneWidget);
      }
      expect(_rowNamed('Tom'), findsNothing);
      expect(find.text('Up to Ch 1'), findsOneWidget);
      expect(find.text(' · 41%'), findsOneWidget);
    });

    testWidgets('rows follow the cut as the reader moves', (tester) async {
      final state = _state(guide, 3, 50);
      await _pump(tester, state);
      expect(_rowNamed('Violetta'), findsNothing);

      state.value = (guide: guide, cut: _cut(3, 70));
      await tester.pumpAndSettle();
      expect(_rowNamed('Violetta'), findsOneWidget);
    });

    testWidgets('a new guide replaces the old one together with its cut', (
      tester,
    ) async {
      final json = _fixtureJson();
      (json['entities'] as List).removeWhere(
        (e) => e['key'] == 'lord-leverance',
      );
      final without = StoryGuide.fromJson(json);
      final state = _state(guide, 3, 70);
      await _pump(tester, state);
      expect(_rowNamed('Lord Leverance'), findsOneWidget);

      state.value = (guide: without, cut: constellationsNoCut);
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsRow), findsNothing);

      state.value = (guide: without, cut: _cut(3, 70));
      await tester.pumpAndSettle();
      expect(_rowNamed('Lord Leverance'), findsNothing);
      expect(find.byType(ConstellationsRow), findsWidgets);
    });

    testWidgets('search filters by any shown name', (tester) async {
      await _pump(tester, _state(guide, 4, 39));
      await tester.enterText(find.byType(TextField), 'masked');
      await tester.pumpAndSettle();

      expect(find.byType(ConstellationsRow), findsOneWidget);
      expect(_rowNamed('Violetta'), findsOneWidget);
      expect(find.text('People 1'), findsOneWidget);
    });

    testWidgets('a later-named alias is not searchable before its anchor', (
      tester,
    ) async {
      await _pump(tester, _state(guide, 3, 50));
      await tester.enterText(find.byType(TextField), 'violetta');
      await tester.pumpAndSettle();

      expect(find.byType(ConstellationsRow), findsNothing);
      expect(find.text('No names match.'), findsOneWidget);
    });

    testWidgets('a row opens its character page inside the sheet', (
      tester,
    ) async {
      await _pump(tester, _state(guide, 3, 70));
      await tester.tap(_rowNamed('Lord Leverance'));
      await tester.pumpAndSettle();

      expect(find.text('entity:lord-leverance'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(_rowNamed('Lord Leverance'), findsOneWidget);
    });

    testWidgets(
      'the entity page gets its chronicle, rank and jumps to quotes and '
      'section ends that reach the reader',
      (tester) async {
        ConstellationsEntityArgs? args;
        final jumped = <GuideAnchor>[];
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ConstellationsSheet(
                state: _state(guide, 4, null),
                onAskJump: (_, at) => jumped.add(at),
                entityPageBuilder: (a) {
                  args = a;
                  return Text('entity:${a.entityKey}');
                },
                skyBuilder: _skyFake,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(_rowNamed('Violetta'));
        await tester.pumpAndSettle();

        final a = args!;
        expect(a.chronicle, isNotNull);
        expect(a.chronicle!.about, 'The daughter of Lord Leverance.');
        expect(a.rank, isNotNull);
        expect(a.currentUnit, isNull);
        const quote = GuideQuote(
          3,
          11,
          'The masked girl took the egg from Lord',
        );
        const end = GuideSectionEnd(3);
        a.onAskJump(quote);
        a.onAskJump(end);
        expect(jumped, [quote, end]);
      },
    );

    testWidgets('the People page labels rank from visible timeline rows', (
      tester,
    ) async {
      final json =
          jsonDecode(
                File('test/fork/fixtures/bob_guide.json').readAsStringSync(),
              )
              as Map<String, dynamic>;
      json['chronicle'] = jsonDecode(
        File('test/fork/fixtures/bob_chronicle.json').readAsStringSync(),
      );
      (json['entities'] as List).firstWhere(
        (e) => e['key'] == 'viv',
      )['importance'] = 1;
      final bob = StoryGuide.fromJson(json);
      final state = _state(bob, 5, null);
      await _open(tester, state);
      await tester.tap(_rowNamed('Viv'));
      await tester.pumpAndSettle();
      expect(find.text('Character · Mentioned'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();

      state.value = (guide: bob, cut: _cut(22, null));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Viv');
      await tester.pumpAndSettle();
      final row = find.byWidgetPredicate(
        (widget) => widget is ConstellationsRow && widget.entry.key == 'viv',
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Character · Main'), findsOneWidget);
    });

    testWidgets('an open entity page follows the cut and guide', (
      tester,
    ) async {
      final raw = _fixtureJson();
      final entity =
          (raw['entities'] as List).firstWhere(
                (entity) => entity['key'] == 'lord-leverance',
              )
              as Map;
      entity['profiles'] = [
        {
          'through': {'s': 3, 'o': 0, 'q': 'A'},
          'text': 'Earlier profile',
        },
        {
          'through': {'s': 4, 'o': 0, 'q': 'B'},
          'text': 'Later profile',
        },
      ];
      final book = StoryGuide.fromJson(raw);
      final state = _state(book, 3, 70);
      await _open(tester, state);
      await tester.tap(_rowNamed('Lord Leverance'));
      await tester.pumpAndSettle();
      expect(find.text('Earlier profile'), findsOneWidget);
      expect(find.text('Later profile'), findsNothing);

      state.value = (guide: book, cut: _cut(4, 70));
      await tester.pumpAndSettle();
      expect(find.text('Later profile'), findsOneWidget);

      state.value = (
        guide: StoryGuide.fromJson(const {}),
        cut: constellationsNoCut,
      );
      await tester.pumpAndSettle();
      expect(find.text('Not met yet'), findsOneWidget);
      expect(find.text('Later profile'), findsNothing);
    });

    testWidgets('the Sky opens from the header', (tester) async {
      await _pump(tester, _state(guide, 3, 70));
      await tester.tap(find.byTooltip('Sky'));
      await tester.pumpAndSettle();
      expect(find.text('sky'), findsOneWidget);
    });
  });

  group('story', () {
    testWidgets('shows only summaries whose end is visible', (tester) async {
      await _pump(tester, _state(guide, 4, 20));
      await tester.tap(find.text('Story'));
      await tester.pumpAndSettle();

      expect(find.text(guide.summaries[0].text), findsOneWidget);
      expect(find.text(guide.summaries[1].text), findsNothing);
      expect(find.text('You are here · Chapter 2'), findsOneWidget);
      expect(find.textContaining('ahead'), findsNothing);
      expect(
        find.text("This chapter's summary shows once you finish it."),
        findsOneWidget,
      );
    });

    testWidgets('nothing before the first section ends', (tester) async {
      await _pump(tester, _state(guide, 3, 70));
      await tester.tap(find.text('Story'));
      await tester.pumpAndSettle();

      for (final summary in guide.summaries) {
        expect(find.text(summary.text), findsNothing);
      }
      expect(
        find.text("This chapter's summary shows once you finish it."),
        findsOneWidget,
      );
      expect(find.textContaining('ahead'), findsNothing);
    });
  });

  group('story fold', () {
    StoryGuide chapters({required bool titled}) => StoryGuide.fromJson({
      'sections': [
        for (var s = 0; s < 5; s++)
          {'s': s, 'title': titled ? 'Part $s' : null, 'chars': 10, 'h': '$s'},
      ],
      'summaries': [
        for (var s = 0; s < 5; s++)
          {
            'through': {'s': s, 'end': true},
            'text': 'Summary $s',
          },
      ],
    });

    testWidgets('names the last folded section', (tester) async {
      await _pump(tester, _state(chapters(titled: true), 5, null));
      await tester.tap(find.text('Story'));
      await tester.pumpAndSettle();
      expect(find.text('Show up to Part 1'), findsOneWidget);
      expect(find.text('Summary 1'), findsNothing);
      expect(find.text('Summary 2'), findsOneWidget);
    });

    testWidgets(
      'unfolding 300 summaries builds rows lazily through the last row',
      (tester) async {
        final book = StoryGuide.fromJson({
          'summaries': [
            for (var s = 0; s < 300; s++)
              {
                'through': {'s': s, 'end': true},
                'text': 'Summary $s',
              },
          ],
        });
        final cut = _cut(300, null);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ConstellationsStory(
                guide: book,
                view: cutGuide(book, cut),
                cut: cut,
              ),
            ),
          ),
        );
        await tester.tap(find.text('Show 297 earlier'));
        await tester.pumpAndSettle();

        final list = tester.widget<ListView>(find.byType(ListView));
        expect(list.childrenDelegate, isA<SliverChildBuilderDelegate>());
        final timeline = find.byWidgetPredicate(
          (widget) => widget.runtimeType.toString() == '_TimelineEntry',
        );
        expect(timeline.evaluate().length, lessThan(300));

        await tester.scrollUntilVisible(
          find.text('You are here'),
          450,
          maxScrolls: 80,
        );
        expect(find.text('You are here'), findsOneWidget);
        expect(find.text('Summary 299'), findsOneWidget);
      },
    );

    testWidgets('counts the folded summaries without titles', (tester) async {
      await _pump(tester, _state(chapters(titled: false), 5, null));
      await tester.tap(find.text('Story'));
      await tester.pumpAndSettle();
      expect(find.text('Show 2 earlier'), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('offline with a cached copy says when it was saved', (
      tester,
    ) async {
      final saved = DateTime(2026, 11, 20);
      await _pump(tester, _state(guide, 3, 70), offlineSavedAt: saved);
      expect(find.text(constellationsOfflineLabel(saved)), findsOneWidget);
      expect(
        constellationsOfflineLabel(saved),
        'Offline. Showing the guide saved on Nov 20, 2026.',
      );
    });

    testWidgets('online shows no offline line', (tester) async {
      await _pump(tester, _state(guide, 3, 70));
      expect(find.textContaining('Offline.'), findsNothing);
    });

    test('no guide keeps the bar button hidden', () async {
      final guides = StreamController<StoryGuide?>();
      final session = ConstellationsSession(
        guides: guides.stream,
        bridgeFor: (g) => _FakeBridge(g, null),
      );
      addTearDown(session.dispose);
      expect(session.shown, isFalse);

      guides.add(null);
      await pumpEventQueue();
      expect(session.shown, isFalse);

      guides.add(guide);
      await pumpEventQueue();
      expect(session.shown, isTrue);

      guides.add(null);
      await pumpEventQueue();
      expect(session.shown, isFalse);
      expect(session.state.value.cut, constellationsNoCut);
    });

    test('a guide change publishes the new guide with no cut', () async {
      final guides = StreamController<StoryGuide?>();
      final bridges = <_FakeBridge>[];
      final session = ConstellationsSession(
        guides: guides.stream,
        bridgeFor: (g) {
          final bridge = _FakeBridge(g, _cut(3, 70));
          bridges.add(bridge);
          return bridge;
        },
      );
      addTearDown(session.dispose);
      final seen = <GuideCut>[];
      session.state.addListener(() => seen.add(session.state.value));

      guides.add(guide);
      await pumpEventQueue();
      final next = _fixture();
      guides.add(next);
      await pumpEventQueue();

      expect(seen.map((v) => (identical(v.guide, next), v.cut)), [
        (false, constellationsNoCut),
        (false, _cut(3, 70)),
        (true, constellationsNoCut),
        (true, _cut(3, 70)),
      ]);
    });

    test('the cut runs once after the pages stop moving', () async {
      final guides = StreamController<StoryGuide?>();
      late _FakeBridge bridge;
      final session = ConstellationsSession(
        guides: guides.stream,
        bridgeFor: (g) => bridge = _FakeBridge(g, _cut(3, 70)),
        debounce: const Duration(milliseconds: 20),
      );
      addTearDown(session.dispose);
      guides.add(guide);
      await pumpEventQueue();
      expect(bridge.calls, 1);
      expect(session.state.value.cut, _cut(3, 70));

      bridge.next = _cut(4, 5);
      for (var i = 0; i < 5; i++) {
        session.relocated();
      }
      await pumpEventQueue();
      expect(bridge.calls, 1);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await pumpEventQueue();
      expect(bridge.calls, 2);
      expect(session.state.value.cut, _cut(4, 5));
    });
  });

  group('opening', () {
    final guide = _fixture();

    testWidgets('opens in the shared stackable sheet', (tester) async {
      await _open(tester, _state(guide, 3, 70));
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      expect(find.text(kConstellationsTitle), findsOneWidget);
    });

    testWidgets('the top corner follows the Corners setting', (tester) async {
      final before = ForkCorners.style.value;
      addTearDown(() => ForkCorners.style.value = before);
      Radius corner() =>
          ((tester
                              .widget<Container>(
                                find.byKey(kConstellationsFrameKey),
                              )
                              .decoration!
                          as BoxDecoration)
                      .borderRadius!
                  as BorderRadius)
              .topLeft;

      ForkCorners.style.value = ForkCornerStyle.theme;
      await _open(tester, _state(guide, 3, 70));
      expect(ForkCorners.sheet, isNotNull);
      expect(corner(), Radius.circular(ForkCorners.sheet!));

      Navigator.of(tester.element(find.byType(ConstellationsSheet))).pop();
      await tester.pumpAndSettle();
      ForkCorners.style.value = ForkCornerStyle.absorb;
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(corner(), const Radius.circular(28));
    });

    testWidgets('the sheet controller is on one scroll view at a time', (
      tester,
    ) async {
      await _open(tester, _state(guide, 3, 70));
      final controller = _sheetController(tester);
      expect(controller.positions, hasLength(1));

      await tester.tap(find.textContaining('Places'));
      await tester.pumpAndSettle();
      expect(controller.positions, hasLength(1));

      await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(controller.positions, hasLength(1));

      await tester.tap(find.text('Story'));
      await tester.pumpAndSettle();
      expect(controller.positions, hasLength(1));

      await tester.tap(find.textContaining('People'));
      await tester.pumpAndSettle();
      await tester.tap(_rowNamed('Lord Leverance'));
      await tester.pumpAndSettle();
      expect(controller.positions, hasLength(1));
      final page = find.byType(ConstellationsEntityPage);
      expect(
        tester.widget<ConstellationsEntityPage>(page).controller,
        same(controller),
      );
      expect(
        find.descendant(of: page, matching: find.byType(Scrollable)),
        findsWidgets,
      );

      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(controller.positions, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Sky takes no scroll controller', (tester) async {
      await _open(tester, _state(guide, 3, 70));
      final controller = _sheetController(tester);
      await tester.tap(find.byTooltip('Sky'));
      // The real Sky keeps animating, so it never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ConstellationsSky), findsOneWidget);
      expect(controller.positions, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging the list down closes the sheet', (tester) async {
      await _open(tester, _state(guide, 3, 70));
      await tester.drag(_rowNamed('Lord Leverance'), const Offset(0, 800));
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsSheet), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('system back leaves a page before the sheet', (tester) async {
      await _open(tester, _state(guide, 3, 70));
      await tester.tap(_rowNamed('Lord Leverance'));
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsEntityPage), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsEntityPage), findsNothing);
      expect(find.byType(ConstellationsSheet), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsSheet), findsNothing);
    });

    testWidgets('Go closes the whole sheet from a page, Cancel keeps it', (
      tester,
    ) async {
      var go = false;
      await _open(tester, _state(guide, 3, 70), onAskJump: (_, _) async => go);
      await tester.tap(_rowNamed('Lord Leverance'));
      await tester.pumpAndSettle();
      ConstellationsEntityPage page() =>
          tester.widget(find.byType(ConstellationsEntityPage));

      page().onAskJump(const GuideSectionEnd(3));
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsEntityPage), findsOneWidget);

      go = true;
      page().onAskJump(const GuideSectionEnd(3));
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsSheet), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  });

  test('initials skip leading articles', () {
    expect(constellationsInitials('the masked girl'), 'MG');
    expect(constellationsInitials('Lord Leverance'), 'LL');
    expect(constellationsInitials('Tom'), 'T');
  });
}
