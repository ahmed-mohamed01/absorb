import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/chronicle_cut.dart';
import 'package:absorb/services/fork/guide_chapters.dart';
import 'package:absorb/services/fork/guide_rank.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/constellations_entity.dart';
import 'package:absorb/widgets/fork/constellations_family.dart';
import 'package:absorb/widgets/fork/constellations_ties.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:absorb/services/fork/profile_prefs.dart';

const _firstProfile = 'The daughter of Lord Leverance.';
const _secondProfile =
    'The daughter of Lord Leverance, and the masked thief who stole his egg.';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/fork/fixtures/$name.json').readAsStringSync())
        as Map<String, dynamic>;

StoryGuide _bob({
  void Function(Map<String, dynamic> guide, Map<String, dynamic> chronicle)?
  edit,
}) {
  final json = _fixture('bob_guide');
  final chronicle = _fixture('bob_chronicle');
  edit?.call(json, chronicle);
  json['chronicle'] = chronicle;
  return StoryGuide.fromJson(json).withProvenance(null);
}

/// Every chronicle timeline entry whose unit ends at section [s].
Iterable<Map> _entriesEndingAt(Map<String, dynamic> chronicle, int s) sync* {
  for (final entity in (chronicle['entities'] as Map).values) {
    for (final entry in (entity as Map)['timeline'] as List) {
      if (((entry as Map)['through'] as Map)['s'] == s) yield entry;
    }
  }
}

Future<void> _show(
  WidgetTester tester,
  StoryGuide guide,
  String entityKey,
  int s, {
  int? o,
  GuideRank? rank,
  void Function(GuideAnchor at)? onAskJump,
  void Function(String)? onOpenEntity,
  String? tab,
}) async {
  SharedPreferences.setMockInitialValues({});
  ProfilePrefs.reset();
  ProfilePrefs.tab.value = tab;
  await tester.binding.setSurfaceSize(const Size(390, 3200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final views = cutAll((
    guide: guide,
    cut: (s: s, o: o, placedQuotes: const <String>{}, matches: true),
  ));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ConstellationsEntityPage(
          guide: guide,
          view: views.view,
          entityKey: entityKey,
          cutLabel: 'Up to this page',
          chronicle: views.chronicle[entityKey],
          rank: rank,
          currentUnit: views.currentUnit,
          units: guideUnits(guide, views.chronicle),
          onAskJump: onAskJump ?? (_) {},
          onOpenEntity: onOpenEntity ?? (_) {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _familyName(String name) => find.descendant(
  of: find.byType(ConstellationsFamily),
  matching: find.text(name),
);

double _top(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

void main() {
  late StoryGuide guide;
  late StoryGuide edge;
  late StoryGuide bob;

  setUp(() {
    guide = StoryGuide.fromJson(
      _fixture('story_guide_payload'),
    ).withProvenance(null);
    edge = StoryGuide.fromJson(
      _fixture('story_guide_edge'),
    ).withProvenance(null);
    bob = _bob();
  });

  group('round 1 guide', () {
    testWidgets('no chronicle shows the identity line as intro and hides the '
        'timeline and abilities cards', (tester) async {
      await _show(tester, guide, 'violetta', 4);

      expect(find.text('Character'), findsOneWidget);
      expect(find.text('Who they are'), findsOneWidget);
      expect(find.text(_firstProfile), findsOneWidget);
      expect(find.text(_secondProfile), findsNothing);
      expect(find.text('Now'), findsNothing);
      expect(find.text('Abilities and stats'), findsNothing);
      expect(find.text('Story so far'), findsNothing);
      expect(find.text('You are here'), findsNothing);
      expect(find.text('So far in the book'), findsNothing);
      expect(find.textContaining('Also '), findsNothing);
    });

    testWidgets('older identity lines are not listed', (tester) async {
      await _show(tester, guide, 'violetta', 5);

      expect(find.text(_secondProfile), findsOneWidget);
      expect(find.text(_firstProfile), findsNothing);
      expect(find.text('Earlier'), findsNothing);
    });

    testWidgets('a plus profile keeps Now in the summary card and its '
        'labelled sections in Traits below', (tester) async {
      final json = _fixture('story_guide_payload');
      final violetta =
          (json['entities'] as List).firstWhere((e) => e['key'] == 'violetta')
              as Map;
      ((violetta['profiles'] as List).last as Map)['text'] =
          'The daughter of Lord Leverance. Now: Hiding the egg in the tower. '
          'Appearance: A silver mask.';
      await _show(
        tester,
        StoryGuide.fromJson(json).withProvenance(null),
        'violetta',
        5,
      );

      expect(find.text('The daughter of Lord Leverance.'), findsOneWidget);
      expect(find.text('Now'), findsOneWidget);
      expect(find.text('Hiding the egg in the tower.'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('A silver mask.'), findsOneWidget);
      expect(
        _top(tester, find.text('Now')),
        lessThan(_top(tester, find.text('Appearance'))),
      );
    });

    testWidgets('the intro follows the cut and the other names show', (
      tester,
    ) async {
      await _show(tester, guide, 'violetta', 5);

      expect(find.text(_secondProfile), findsOneWidget);
      expect(find.text(_firstProfile), findsNothing);
      expect(find.text('Also the masked girl'), findsOneWidget);
    });

    testWidgets('Family places the parent above the child in both '
        'directions', (tester) async {
      String? opened;
      await _show(
        tester,
        guide,
        'violetta',
        4,
        onOpenEntity: (key) => opened = key,
      );

      final parent = _familyName('Lord Leverance');
      final child = _familyName('Violetta');
      expect(tester.getCenter(parent).dy, lessThan(tester.getCenter(child).dy));
      expect(
        _top(tester, find.byType(ConstellationsFamily)),
        lessThan(_top(tester, find.text('Ties'))),
      );
      await tester.tap(parent);
      expect(opened, 'lord-leverance');

      await _show(tester, guide, 'lord-leverance', 4);
      expect(tester.getCenter(parent).dy, lessThan(tester.getCenter(child).dy));
    });

    testWidgets('Family says what each relative is to this person', (
      tester,
    ) async {
      await _show(tester, guide, 'violetta', 4);
      expect(_familyName('parent'), findsOneWidget);

      await _show(tester, guide, 'lord-leverance', 4);
      expect(_familyName('child'), findsOneWidget);

      await _show(tester, edge, 'anna', 2, o: 63);
      expect(_familyName('sibling'), findsOneWidget);
    });

    testWidgets('a tie disappears when its other end is still hidden', (
      tester,
    ) async {
      await _show(tester, edge, 'anna', 2, o: 59);
      expect(find.textContaining('Sibling of'), findsNothing);
      expect(find.byType(ConstellationsFamily), findsNothing);

      await _show(tester, edge, 'anna', 2, o: 63);
      expect(find.text('Sibling of Anna'), findsOneWidget);
      expect(_familyName('Cid'), findsOneWidget);
    });

    testWidgets('a tie opens to its first visible quote and asks to jump', (
      tester,
    ) async {
      final asked = <GuideAnchor>[];
      await _show(tester, edge, 'anna', 2, o: 42, onAskJump: asked.add);
      final readIn = find.text('Read in One');

      expect(readIn, findsNothing);
      await tester.tap(find.text('Friend of Anna'));
      await tester.pumpAndSettle();

      expect(readIn, findsOneWidget);
      expect(find.text('Anna met the stranger'), findsNothing);
      expect(find.text('Bert smiled at Anna'), findsNothing);
      await tester.tap(readIn);
      final expected = edge.ties
          .singleWhere((candidate) => candidate.type == 'friend_of')
          .quotes
          .first;
      expect(asked.single, same(expected));
    });

    testWidgets('a tie name is exposed as its own button and link', (
      tester,
    ) async {
      await _show(tester, edge, 'anna', 2, o: 42);
      final name = find.descendant(
        of: find.byType(ConstellationsTies),
        matching: find.text('Bert'),
      );
      final node = tester.getSemantics(name);
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.flagsCollection.isLink, isTrue);
    });

    testWidgets('an unknown tie type reads by its own label', (tester) async {
      await _show(tester, edge, 'anna', 3);
      expect(find.text('Anna rides in the car'), findsOneWidget);
    });

    testWidgets('Book Knowledge needs a visible link and two visible ends', (
      tester,
    ) async {
      const heading = 'From Book Knowledge';
      const row = 'Often with Dover';
      await _show(tester, edge, 'anna', 3);
      expect(find.text(heading), findsNothing);

      final json = _fixture('story_guide_edge');
      json['links'] = [
        {
          'a': 'cid',
          'b': 'dover',
          'score': 0.8,
          'count': 3,
          'at': {'s': 2, 'o': 61, 'q': 'Anna and Cid'},
        },
        {
          'a': 'cid',
          'b': 'dover',
          'score': 0.7,
          'count': 2,
          'at': {'s': 1, 'o': 71, 'q': 'Her brother was waiting'},
        },
      ];
      final withLinks = StoryGuide.fromJson(json).withProvenance(null);
      await _show(tester, withLinks, 'cid', 2, o: 59);
      expect(find.text(heading), findsNothing);

      String? opened;
      await _show(
        tester,
        withLinks,
        'cid',
        2,
        o: 63,
        onOpenEntity: (key) => opened = key,
      );
      expect(find.text(heading), findsOneWidget);
      expect(find.text(row), findsOneWidget);
      await tester.tap(find.text(row));
      expect(opened, 'dover');
    });

    testWidgets('a key outside the cut shows the missing entity line', (
      tester,
    ) async {
      await _show(tester, edge, 'cid', 2, o: 59);
      expect(find.text('Not met yet'), findsOneWidget);
    });
  });

  group('chronicle', () {
    testWidgets('the identity card shows Last seen in place of Now', (
      tester,
    ) async {
      final g = _bob(
        edit: (_, chronicle) {
          final viv = (chronicle['entities'] as Map)['viv'] as Map;
          viv['timeline'] = [
            {
              'through': {'s': 7, 'end': true},
              'at': {'s': 7, 'end': true},
              'note': null,
            },
          ];
          viv['now'] = [
            {
              'through': {'s': 7, 'end': true},
              'text': 'Still travelling.',
            },
          ];
        },
      );

      await _show(tester, g, 'viv', 30, o: 50);

      final identity = find.ancestor(
        of: find.text('Who they are'),
        matching: find.byType(Card),
      );
      expect(
        find.descendant(
          of: identity,
          matching: find.text('Last seen in Chapter 3'),
        ),
        findsOneWidget,
      );
      expect(find.text('Now'), findsNothing);
      expect(find.text('Still travelling.', findRichText: true), findsNothing);
    });

    testWidgets('character page shows Who they are and Now, then Traits, '
        'Timeline and Ties tabs', (tester) async {
      await _show(tester, bob, 'viv', 21, o: 5000, rank: GuideRank.main);

      expect(find.text('Character · Main'), findsOneWidget);
      final order = [
        'Who they are',
        'Now',
        'Timeline',
        'Abilities',
      ].map(find.text).toList();
      for (final f in order) {
        expect(f, findsOneWidget);
      }
      for (var i = 1; i < order.length; i++) {
        expect(_top(tester, order[i - 1]), lessThan(_top(tester, order[i])));
      }
      expect(find.text('new'), findsNothing);
      expect(find.text('Story so far'), findsNothing);

      await tester.tap(find.text('Timeline'));
      await tester.pumpAndSettle();
      expect(find.text('Abilities'), findsNothing);
      expect(find.text('Story so far'), findsOneWidget);
      expect(find.text('You are here'), findsOneWidget);
      expect(find.text('Ch 14'), findsOneWidget);
      expect(
        _top(tester, find.text('Ch 13')),
        lessThan(_top(tester, find.text('Ch 14'))),
      );
      expect(
        _top(tester, find.text('Ch 13')),
        lessThan(_top(tester, find.text('You are here'))),
      );

      await tester.tap(find.text('Ties').first);
      await tester.pumpAndSettle();
      expect(find.text('Story so far'), findsNothing);
      expect(find.text('Employs Viv'), findsOneWidget);
      expect(ProfilePrefs.tab.value, 'ties');
    });

    testWidgets('with a chronicle there is no Earlier fold', (tester) async {
      await _show(tester, bob, 'viv', 21, o: 5000);

      expect(bob.chronicle, isNotNull);
      expect(find.text('Earlier'), findsNothing);
    });

    testWidgets('You are here names the reader\'s own unit, never its unread '
        'end section', (tester) async {
      await _show(tester, bob, 'viv', 15, o: 100, tab: 'timeline');

      expect(find.text('You are here'), findsOneWidget);
      expect(find.text('Ch 10'), findsNothing);
      expect(find.text('Ch 9-10'), findsOneWidget);
      for (final section in bob.sections) {
        final title = section.title;
        if (section.s > 15 && title != null) {
          expect(find.textContaining(title), findsNothing, reason: title);
        }
      }
    });

    testWidgets('an unlabelled reader unit falls back to the reader\'s own '
        'section, never a later title', (tester) async {
      const later = 'Interlude: The Betrayal';
      final g = _bob(
        edit: (guide, chronicle) {
          final sections = guide['sections'] as List;
          (sections.firstWhere((x) => (x as Map)['s'] == 16) as Map)['title'] =
              later;
          for (final entry in _entriesEndingAt(chronicle, 16)) {
            entry.remove('chapter');
          }
        },
      );
      await _show(tester, g, 'viv', 15, o: 100, tab: 'timeline');

      expect(find.text('You are here'), findsOneWidget);
      expect(find.text('Ch 9'), findsOneWidget);
      expect(find.textContaining('Interlude'), findsNothing);
      expect(find.textContaining('Betrayal'), findsNothing);
    });

    testWidgets('an entry without a chapter reads its own section title', (
      tester,
    ) async {
      final g = _bob(
        edit: (_, chronicle) {
          for (final entry in _entriesEndingAt(chronicle, 13)) {
            entry.remove('chapter');
          }
        },
      );
      await _show(tester, g, 'viv', 21, o: 5000, tab: 'timeline');

      expect(find.text('Ch 8'), findsOneWidget);
      expect(find.text('Ch 9-10'), findsOneWidget);
    });

    testWidgets('abilities rows follow the group order, plain, no Level', (
      tester,
    ) async {
      await _show(tester, bob, 'viv', 21, o: 5000);

      expect(find.text('new'), findsNothing);
      expect(find.text('Level'), findsNothing);
      expect(find.text('Abilities and stats'), findsNothing);
      expect(find.text('Abilities'), findsOneWidget);
    });

    testWidgets('place page shows What it is and In the story without '
        'abilities', (tester) async {
      await _show(tester, bob, 'fort-stone', 21, o: 5000, tab: 'timeline');

      expect(find.text('Place'), findsOneWidget);
      expect(find.text('What it is'), findsOneWidget);
      expect(find.text('In the story'), findsOneWidget);
      expect(find.text('Who they are'), findsNothing);
      expect(find.text('Story so far'), findsNothing);
      expect(find.text('Abilities and stats'), findsNothing);
      expect(find.text('Ch 11'), findsOneWidget);
      expect(find.text('Ch 13'), findsOneWidget);
    });

    testWidgets('null note row reads No significant changes', (tester) async {
      await _show(tester, bob, 'viv', 21, o: 5000, tab: 'timeline');

      expect(find.text('No significant changes'), findsNWidgets(2));
    });

    testWidgets('a timeline of only no-change rows is left out', (
      tester,
    ) async {
      await _show(tester, bob, 'viv', 5);

      expect(find.text('Story so far'), findsNothing);
      expect(find.text('No significant changes'), findsNothing);
    });

    testWidgets('a timeline with one note keeps its no-change rows', (
      tester,
    ) async {
      await _show(tester, bob, 'viv', 6, tab: 'timeline');

      expect(find.text('Story so far'), findsOneWidget);
      expect(find.text('No significant changes'), findsOneWidget);
      expect(find.text('Ch 2'), findsWidgets);
    });

    testWidgets('a No significant changes row has no jump arrow', (
      tester,
    ) async {
      await _show(tester, bob, 'viv', 21, o: 5000, tab: 'timeline');

      final rows = find.text('No significant changes');
      expect(rows, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final row = find.ancestor(of: rows.at(i), matching: find.byType(Row));
        expect(
          find.descendant(
            of: row.first,
            matching: find.byIcon(Icons.arrow_outward),
          ),
          findsNothing,
        );
      }
      expect(find.byIcon(Icons.arrow_outward), findsWidgets);
    });

    testWidgets('tie rows say what the other one is to the page entity', (
      tester,
    ) async {
      await _show(tester, bob, 'viv', 21, o: 5000, tab: 'ties');

      expect(find.text('Owned by Viv'), findsOneWidget);
      expect(find.text('Employs Viv'), findsOneWidget);
      expect(find.text('Bonded to Viv · teaches Viv'), findsOneWidget);
      expect(find.textContaining('Viv owns'), findsNothing);
      expect(find.textContaining('Viv works for'), findsNothing);
    });

    testWidgets('a timeline row asks to jump to its entry', (tester) async {
      final asked = <GuideAnchor>[];
      await _show(
        tester,
        bob,
        'viv',
        21,
        o: 5000,
        onAskJump: asked.add,
        tab: 'timeline',
      );

      await tester.tap(find.byTooltip('Go to Ch 3'));
      final at = asked.single as GuideQuote;
      expect((at.s, at.o), (7, 13267));
    });

    testWidgets('tapping a tie row opens its info box with Read in Chapter 3', (
      tester,
    ) async {
      final asked = <GuideAnchor>[];
      await _show(
        tester,
        bob,
        'viv',
        21,
        o: 5000,
        onAskJump: asked.add,
        tab: 'ties',
      );
      const pair = 'The golem pledged itself to her in Chapter 3.';

      expect(find.text(pair), findsNothing);
      await tester.tap(find.text('Bonded to Viv · teaches Viv'));
      await tester.pumpAndSettle();
      expect(find.text(pair), findsOneWidget);
      expect(find.text('Read in Chapter 3'), findsOneWidget);

      await tester.tap(find.text('Read in Chapter 3'));
      final at = asked.single as GuideQuote;
      expect((at.s, at.o), (7, 13267));

      await tester.tap(find.text('Employs Viv'));
      await tester.pumpAndSettle();
      expect(find.text(pair), findsNothing);
      expect(find.text('Read in Chapter 3'), findsNothing);
      expect(find.text('Read in Chapter 11'), findsOneWidget);
    });

    testWidgets('tapping a linked name opens that entity page', (tester) async {
      final opened = <String>[];
      await _show(
        tester,
        bob,
        'viv',
        21,
        o: 5000,
        onOpenEntity: opened.add,
        tab: 'timeline',
      );

      await tester.tapOnText(find.textRange.ofSubstring('Cernit').first);
      expect(opened, ['cernit']);

      // Only a paragraph's first mention links, so try each until one opens.
      final solfis = find.textRange.ofSubstring('Solfis');
      for (var i = 0; i < solfis.evaluate().length && opened.length < 2; i++) {
        await tester.tapOnText(solfis.at(i));
      }
      expect(opened, ['cernit', 'solfis']);
    });
  });

  group('Book Knowledge coverage', () {
    testWidgets('past coverage says where Book Knowledge stops', (
      tester,
    ) async {
      await _show(tester, bob, 'viv', 30, o: 100, tab: 'timeline');

      expect(find.text('Book Knowledge covers up to Ch 14'), findsOneWidget);
      expect(find.text('Now'), findsOneWidget);
      expect(
        _top(tester, find.text('Book Knowledge covers up to Ch 14')),
        lessThan(_top(tester, find.text('Ch 14').last)),
      );
    });

    testWidgets('within coverage there is no line', (tester) async {
      await _show(tester, bob, 'viv', 22);

      expect(find.textContaining('Book Knowledge covers'), findsNothing);
    });
  });
}
