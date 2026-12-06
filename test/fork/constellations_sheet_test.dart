import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/corner_style.dart';
import 'package:absorb/services/fork/page_names.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/services/fork/theme/corners.dart';
import 'package:absorb/widgets/fork/constellations_entity.dart';
import 'package:absorb/widgets/fork/constellations_from_page.dart';
import 'package:absorb/widgets/fork/constellations_list.dart';
import 'package:absorb/widgets/fork/constellations_session.dart';
import 'package:absorb/widgets/fork/constellations_sheet.dart';
import 'package:absorb/widgets/fork/constellations_star_map.dart';
import 'package:absorb/widgets/fork/constellations_story.dart';
import 'package:absorb/widgets/fork/constellations_tie_web.dart';
import 'package:absorb/widgets/fork/story_cut_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _fixtureJson() =>
    jsonDecode(
          File(
            'test/fork/fixtures/story_guide_payload.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

StoryGuide _fixture() =>
    StoryGuide.fromJson(_fixtureJson()).withProvenance(null);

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

Future<void> _pump(
  WidgetTester tester,
  ValueListenable<GuideCut> state, {
  DateTime? offlineSavedAt,
  void Function(BuildContext, GuideAnchor)? onAskJump,
  bool people = true,
  ValueListenable<ReaderPage?>? page,
}) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ConstellationsSheet(
          state: state,
          page: page,
          progress: 0.41,
          offlineSavedAt: offlineSavedAt,
          onAskJump: onAskJump ?? (_, _) {},
          entityPageBuilder: _entityFake,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (people) await _toPeople(tester);
}

/// The sheet opens on Story; most tests here are about the lists.
Future<void> _toPeople(WidgetTester tester) async {
  await tester.tap(find.textContaining(RegExp(r'^People \d')));
  await tester.pumpAndSettle();
}

/// Opens the sheet the way the reader does, from a button under the app.
Future<void> _open(
  WidgetTester tester,
  ValueListenable<GuideCut> state, {
  ConstellationsAskJump? onAskJump,
  bool people = true,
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
  if (people) await _toPeople(tester);
}

ScrollController _sheetController(WidgetTester tester) => tester
    .widget<ConstellationsSheet>(find.byType(ConstellationsSheet))
    .scrollController!;

Finder _rowNamed(String name) => find.descendant(
  of: find.byType(ConstellationsRow),
  matching: find.text(name),
);

class _FakeBridge implements StoryCutBridge {
  _FakeBridge(this.guide, this.next, {this.text});

  @override
  final StoryGuide guide;
  ReaderCut? next;
  ReaderPage? text;
  int calls = 0;
  int pageCalls = 0;

  @override
  Future<ReaderPage?> page() async {
    pageCalls++;
    if (text == null) throw StateError('no page');
    return text;
  }

  @override
  Future<ReaderCut?> cut() async {
    calls++;
    return next;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('recap access denial empties the open book-page guide', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    // Open from the mocked HTTP response without native directory lookups.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) => SynchronousFuture<Object?>(null),
    );
    final recap = Completer<http.Response>();
    var recapRequested = false;
    var openFinished = false;
    final content = jsonEncode(_fixtureJson());
    final api = BookOrbitApiService(
      baseUrl: 'https://book-page-denial.test',
      token: '',
      isLegacyToken: true,
      httpClient: MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/app-info':
            return http.Response('{"features":[]}', 200);
          case '/api/v1/story-guide-content/files/42':
            return http.Response(content, 200, headers: {'etag': '"guide"'});
          case '/api/v1/story-guide-content/files/42/recap':
            recapRequested = true;
            return recap.future;
          default:
            return http.Response('', 503);
        }
      }),
    );
    late BuildContext host;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              host = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final opened =
        openConstellationsFromPage(
          host,
          api: api,
          serverKey: 'book-page-denial-test',
          fileId: '42',
          bookId: '7',
          offline: false,
          savedCfi: null,
          savedProgress: 0,
          openReader: () => fail('The reader should stay closed'),
        ).then<void>((_) {
          openFinished = true;
        });
    final navigator = Navigator.of(host);
    final guideSheet = find.byType(ConstellationsSheet);
    const sheetTransition = Duration(milliseconds: 500);
    try {
      await tester.pump();
      await tester.pump();
      await tester.pump(sheetTransition);
      expect(recapRequested, isTrue);
      expect(guideSheet, findsOneWidget);
      final sheet = tester.widget<ConstellationsSheet>(guideSheet);
      expect(sheet.state.value.guide.sections, isNotEmpty);

      recap.complete(http.Response('', 403));
      await tester.pump();
      await tester.pump();
      expect(guideSheet, findsOneWidget);
      expect(sheet.state.value.guide.sections, isEmpty);
    } finally {
      if (!recap.isCompleted) recap.complete(http.Response('', 403));
      if (navigator.canPop()) navigator.pop();
      await tester.pump();
      await tester.pump(sheetTransition);
      // A broadcast subscription's cancel future completes on the root zone,
      // which fake time never drains.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    expect(guideSheet, findsNothing);
    expect(
      openFinished,
      isTrue,
      reason: 'Closing should finish the guide watch',
    );
    await opened;
  });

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
        expect(_rowNamed(entry.label), findsOneWidget);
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

    testWidgets('a link opens straight on its entry; back leaves the sheet', (
      tester,
    ) async {
      var left = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConstellationsSheet(
              state: _state(guide, 3, 70),
              onAskJump: (_, _) {},
              openEntity: 'lord-leverance',
              onEntityLeft: () => left++,
              entityPageBuilder: (a) => Text('entity:${a.entityKey}'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('entity:lord-leverance'), findsOneWidget);

      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).last,
      );
      await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(left, 1);
      expect(find.text('entity:lord-leverance'), findsOneWidget);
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
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _toPeople(tester);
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
      expect(find.text('Earlier profile.'), findsOneWidget);
      expect(find.text('Later profile.'), findsNothing);

      state.value = (guide: book, cut: _cut(4, 70));
      await tester.pumpAndSettle();
      expect(find.text('Later profile.'), findsOneWidget);

      state.value = (
        guide: StoryGuide.fromJson(const {}),
        cut: constellationsNoCut,
      );
      await tester.pumpAndSettle();
      expect(find.text('Not met yet'), findsOneWidget);
      expect(find.text('Later profile.'), findsNothing);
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

  group('story first', () {
    testWidgets('opens on Story with the newest summary above the reader', (
      tester,
    ) async {
      await _pump(tester, _state(guide, 4, 20), people: false);
      final here = find.text('You are here · Chapter 2');
      expect(here, findsOneWidget);
      final summary = find.text(guide.summaries[0].text);
      expect(summary, findsOneWidget);
      expect(
        tester.getTopLeft(summary).dy,
        lessThan(tester.getTopLeft(here).dy),
      );
      expect(
        find.textContaining('Scroll up for older chapters'),
        findsOneWidget,
      );
    });

    testWidgets('typing a name moves to People', (tester) async {
      await _pump(tester, _state(guide, 3, 70), people: false);
      await tester.enterText(find.byType(TextField), 'vio');
      await tester.pumpAndSettle();
      expect(_rowNamed('Violetta'), findsOneWidget);
    });
  });

  group('on this page', () {
    testWidgets('names on the page show above the chapter\'s others', (
      tester,
    ) async {
      final page = ValueNotifier<ReaderPage?>((
        s: 4,
        before: '',
        page: 'Violetta looked up.',
      ));
      await _pump(tester, _state(guide, 4, 20), people: false, page: page);
      expect(find.text('In this chapter'), findsOneWidget);
      expect(find.text('On this page'), findsOneWidget);
      expect(find.text('Earlier in this chapter'), findsNothing);
      final chips = tester
          .widgetList<ActionChip>(find.byType(ActionChip))
          .map((c) => (c.label as Text).data)
          .toList();
      expect(chips.first, 'Violetta');
    });

    testWidgets('a page from another chapter falls back to the chapter', (
      tester,
    ) async {
      final page = ValueNotifier<ReaderPage?>((
        s: 1,
        before: '',
        page: 'Violetta looked up.',
      ));
      await _pump(tester, _state(guide, 4, 20), people: false, page: page);
      expect(find.text('On this page'), findsNothing);
    });

    testWidgets('a page read later replaces the chapter row', (tester) async {
      final page = ValueNotifier<ReaderPage?>(null);
      await _pump(tester, _state(guide, 4, 20), people: false, page: page);
      expect(find.text('On this page'), findsNothing);
      page.value = (s: 4, before: '', page: 'Violetta looked up.');
      await tester.pumpAndSettle();
      expect(find.text('On this page'), findsOneWidget);
    });
  });

  group('story so far', () {
    testWidgets('shows the newest line behind the cut', (tester) async {
      final json = _fixtureJson();
      json['soFar'] = [
        {
          'through': {'s': 3, 'end': true},
          'text': 'Lord Leverance has lost the egg.',
        },
      ];
      await _pump(
        tester,
        _state(StoryGuide.fromJson(json), 4, 20),
        people: false,
      );
      expect(find.text('THE STORY SO FAR'), findsOneWidget);
      expect(find.text('Lord Leverance has lost the egg.'), findsOneWidget);
    });

    testWidgets('a guide without it shows no box', (tester) async {
      await _pump(tester, _state(guide, 4, 20), people: false);
      expect(find.text('THE STORY SO FAR'), findsNothing);
    });
  });

  testWidgets('landscape with large text leaves the tabs room', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final page = ValueNotifier<ReaderPage?>((
      s: 4,
      before: '',
      page: 'Violetta smiled.',
    ));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 360),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: ConstellationsSheet(
              state: _state(guide, 4, 100),
              page: page,
              progress: 0.41,
              offlineSavedAt: DateTime(2026, 11, 1),
              onAskJump: (_, _) {},
              entityPageBuilder: _entityFake,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(TabBarView)).height,
      greaterThanOrEqualTo(120),
    );
  });

  group('ties', () {
    Future<void> toTies(WidgetTester tester, {bool one = true}) async {
      await tester.tap(find.text('Ties'));
      await tester.pumpAndSettle();
      if (!one) return;
      await tester.tap(find.text('One'));
      await tester.pumpAndSettle();
    }

    bool picked(WidgetTester tester, String name) => tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, name))
        .selected;

    testWidgets('centres on the person on the page', (tester) async {
      final page = ValueNotifier<ReaderPage?>((
        s: 4,
        before: '',
        page: 'Violetta smiled.',
      ));
      await _pump(tester, _state(guide, 4, 100), people: false, page: page);
      await toTies(tester);
      expect(picked(tester, 'Violetta'), isTrue);
      expect(find.byType(ConstellationsTieWeb), findsOneWidget);
    });

    testWidgets('a name on the web recentres it', (tester) async {
      final page = ValueNotifier<ReaderPage?>((
        s: 4,
        before: '',
        page: 'Violetta smiled.',
      ));
      await _pump(tester, _state(guide, 4, 100), people: false, page: page);
      await toTies(tester);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Lord Leverance, ')));
      await tester.pumpAndSettle();
      expect(picked(tester, 'Lord Leverance'), isTrue);
      expect(picked(tester, 'Violetta'), isFalse);
    });

    testWidgets('opens on the All map; a tapped star shows its card', (
      tester,
    ) async {
      await _pump(tester, _state(guide, 4, 100), people: false);
      await toTies(tester, one: false);
      final map = find.byType(InteractiveViewer);
      expect(find.text('Show ties'), findsNothing);
      expect(find.text('Through a tie'), findsOneWidget);
      // The most important star sits in the middle of the map.
      await tester.tapAt(tester.getCenter(map.first));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Show ties'), findsOneWidget);

      await tester.tap(find.text('Show ties'));
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsTieWeb), findsOneWidget);
    });

    testWidgets('a two-finger pinch zooms the All map', (tester) async {
      await _open(tester, _state(guide, 4, 100), people: false);
      await tester.tap(find.text('Ties'));
      await tester.pumpAndSettle();
      final viewer = find.byType(InteractiveViewer);
      final mid = tester.getCenter(viewer);
      final a = await tester.startGesture(mid - const Offset(20, 0));
      final b = await tester.startGesture(mid + const Offset(20, 0));
      for (var i = 1; i <= 10; i++) {
        await a.moveTo(mid - Offset(20.0 + i * 8, 0));
        await b.moveTo(mid + Offset(20.0 + i * 8, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      final zoom = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!
          .value
          .getMaxScaleOnAxis();
      expect(zoom, greaterThan(1.5));
    });

    testWidgets('the zoom buttons zoom in and back out', (tester) async {
      await _pump(tester, _state(guide, 4, 100), people: false);
      await tester.tap(find.text('Ties'));
      await tester.pumpAndSettle();
      double zoom() => tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value
          .getMaxScaleOnAxis();
      final zoomOut = find.byTooltip('Zoom out');
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(of: zoomOut, matching: find.byType(IconButton)),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expect(zoom(), greaterThan(1.2));

      await tester.tap(zoomOut);
      await tester.pumpAndSettle();
      expect(zoom(), closeTo(1, 0.01));
    });

    testWidgets('a picked star\'s whole card is reached by scrolling up', (
      tester,
    ) async {
      final page = ValueNotifier<ReaderPage?>((
        s: 4,
        before: '',
        page: 'Violetta smiled.',
      ));
      await _pump(tester, _state(guide, 4, 100), people: false, page: page);
      tester.view.physicalSize = const Size(420, 640);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ties'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ActionChip),
          matching: find.text('Violetta'),
        ),
      );
      await tester.pumpAndSettle();
      final about = find.descendant(
        of: find.byType(ConstellationsStarMap),
        matching: find.text('The daughter of Lord Leverance.'),
      );
      expect(tester.widget<Text>(about).maxLines, isNull);
      double mapTop() => tester.getTopLeft(find.byType(InteractiveViewer)).dy;

      // A drag on the map pans it; the page stays where it is.
      final before = mapTop();
      await tester.drag(find.byType(InteractiveViewer), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(mapTop(), before);

      // A drag below it scrolls the map up and the whole card into view.
      await tester.drag(find.text('Through a tie'), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(mapTop(), lessThan(before - 20));
      expect(tester.getBottomLeft(find.text('Open')).dy, lessThan(640));
      expect(tester.getBottomLeft(about).dy, lessThan(640));
    });

    testWidgets('the map stays on its place when a shorter card is picked', (
      tester,
    ) async {
      final page = ValueNotifier<ReaderPage?>((
        s: 4,
        before: '',
        page: 'Violetta smiled.',
      ));
      await _pump(tester, _state(guide, 4, 100), people: false, page: page);
      tester.view.physicalSize = const Size(420, 640);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ties'));
      await tester.pumpAndSettle();
      final content = find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Column),
          )
          .first;
      // How far the map sits below the top of what it scrolls with.
      double gap() =>
          tester.getTopLeft(find.byType(InteractiveViewer)).dy -
          tester.getTopLeft(content).dy;
      final rest = gap();
      await tester.tap(
        find.descendant(
          of: find.byType(ActionChip),
          matching: find.text('Violetta'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.text('Through a tie'), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(gap(), closeTo(rest, 0.5));

      // Clear leaves a short card, so the page can't stay scrolled as far.
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(gap(), closeTo(rest, 0.5));
    });

    testWidgets('Clear zooms back out to the whole map', (tester) async {
      final page = ValueNotifier<ReaderPage?>((
        s: 4,
        before: '',
        page: 'Violetta smiled.',
      ));
      await _pump(tester, _state(guide, 4, 100), people: false, page: page);
      await tester.tap(find.text('Ties'));
      await tester.pumpAndSettle();
      Matrix4 zoom() => tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value;
      await tester.tap(
        find.descendant(
          of: find.byType(ActionChip),
          matching: find.text('Violetta'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expect(zoom().getMaxScaleOnAxis(), greaterThan(1.2));

      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(zoom(), Matrix4.identity());
    });

    testWidgets('on Ties the search hides, and a page name picks its star', (
      tester,
    ) async {
      final page = ValueNotifier<ReaderPage?>((
        s: 4,
        before: '',
        page: 'Violetta smiled.',
      ));
      await _pump(tester, _state(guide, 4, 100), people: false, page: page);
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(find.text('Ties'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(ActionChip),
          matching: find.text('Violetta'),
        ),
      );
      await tester.pumpAndSettle();
      // The map's card, not the character page.
      expect(find.byType(ConstellationsEntityPage), findsNothing);
      expect(find.text('Show ties'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ConstellationsStarMap),
          matching: find.text('Violetta'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('One'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ActionChip),
          matching: find.text('Violetta'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Violetta'))
            .selected,
        isTrue,
      );
    });

    testWidgets('before any tie, says so', (tester) async {
      await _pump(tester, _state(guide, 0, 0), people: false);
      await toTies(tester);
      expect(find.text('No ties yet up to this point.'), findsOneWidget);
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

    testWidgets('every summary scrolls, with no fold', (tester) async {
      await _pump(tester, _state(chapters(titled: true), 5, null));
      await tester.tap(find.text('Story'));
      await tester.pumpAndSettle();
      expect(find.textContaining('earlier'), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Summary 0'),
        200,
        scrollable: find.descendant(
          of: find.byType(ConstellationsStory),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Summary 0'), findsOneWidget);
    });

    testWidgets('300 summaries build lazily through the oldest', (
      tester,
    ) async {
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
      final timeline = find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_TimelineEntry',
      );
      expect(timeline.evaluate().length, lessThan(300));

      await tester.scrollUntilVisible(
        find.text('Summary 0'),
        450,
        maxScrolls: 80,
      );
      expect(find.text('Summary 0'), findsOneWidget);
    });

    testWidgets('older chapters sit above; You are here starts mid-screen, '
        'then rests on the bottom edge', (tester) async {
      final book = StoryGuide.fromJson({
        'sections': [
          for (var s = 0; s < 4; s++)
            {'s': s, 'title': '${s + 13}. Crunch time', 'chars': 10, 'h': '$s'},
        ],
        'summaries': [
          for (var s = 0; s < 3; s++)
            {
              'through': {'s': s, 'end': true},
              'text': 'Summary $s ${'and more ' * 30}',
            },
        ],
      });
      final cut = _cut(3, null);
      await tester.binding.setSurfaceSize(const Size(400, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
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
      final here = find.text('You are here · 16. Crunch time');
      final hereY = tester.getTopLeft(here).dy;
      expect(hereY, inInclusiveRange(200, 320));
      // The line ends at You are here's dot, not the bottom of the screen.
      final line = find.byType(Container).first;
      expect(tester.getBottomLeft(line).dy, lessThan(hereY + 20));
      expect(find.text('You are on Chapter 16'), findsNothing);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 1500));
      await tester.pumpAndSettle();
      final pinned = find.text('You are on Chapter 16');
      expect(pinned, findsOneWidget);
      expect(here, findsNothing);
      expect(tester.getBottomLeft(pinned).dy, greaterThan(500));
      expect(
        tester.getTopLeft(find.textContaining('Summary 0')).dy,
        lessThan(tester.getTopLeft(find.textContaining('Summary 2')).dy),
      );
      expect(tester.getTopLeft(line).dy, 0);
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

    test('the page is read only while the sheet watches it, and a failed read '
        'is null', () async {
      final guides = StreamController<StoryGuide?>();
      late _FakeBridge bridge;
      final session = ConstellationsSession(
        guides: guides.stream,
        bridgeFor: (g) => bridge = _FakeBridge(
          g,
          _cut(3, 70),
          text: (s: 3, before: '', page: 'Violetta'),
        ),
        debounce: const Duration(milliseconds: 20),
      );
      addTearDown(session.dispose);
      guides.add(guide);
      await pumpEventQueue();
      // Closed: page turns cut but read no page text.
      expect(bridge.calls, 1);
      expect(bridge.pageCalls, 0);
      expect(session.page.value, isNull);

      await session.watchPage();
      expect(session.page.value?.page, 'Violetta');
      expect(bridge.pageCalls, 1);

      bridge.text = null;
      session.relocated();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await pumpEventQueue();
      expect(session.page.value, isNull);
      expect(bridge.pageCalls, 2);

      session.unwatchPage();
      bridge.text = (s: 3, before: '', page: 'Bob');
      session.relocated();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await pumpEventQueue();
      expect(bridge.pageCalls, 2);
      expect(session.page.value, isNull);
    });
  });

  group('opening', () {
    final guide = _fixture();

    testWidgets('opens in the shared stackable sheet', (tester) async {
      await _open(tester, _state(guide, 3, 70));
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      expect(find.text(kConstellationsTitle), findsOneWidget);
    });

    testWidgets('opens and grows like the reader Settings sheet', (
      tester,
    ) async {
      await _open(tester, _state(guide, 3, 70));
      final sheet = tester.widget<DraggableScrollableSheet>(
        find.byType(DraggableScrollableSheet),
      );
      expect(sheet.initialChildSize, 0.85);
      expect(sheet.maxChildSize, 0.95);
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

      // Story scrolls up for older chapters on its own controller: on the
      // sheet's, a drag down to older ones would grow the sheet first.
      await tester.tap(find.text('Story'));
      await tester.pumpAndSettle();
      expect(controller.positions, isEmpty);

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

    testWidgets('on the Ties map, dragging the card grows the sheet', (
      tester,
    ) async {
      await _open(tester, _state(guide, 3, 70), people: false);
      await tester.tap(find.text('Ties'));
      await tester.pumpAndSettle();
      expect(_sheetController(tester).positions, hasLength(1));
      final top = tester.getTopLeft(find.byType(ConstellationsSheet)).dy;

      await tester.drag(
        find.textContaining('Tap a star'),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ConstellationsSheet), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(ConstellationsSheet)).dy,
        lessThan(top - 20),
      );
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
