import 'package:absorb/services/fork/chronicle_cut.dart';
import 'package:absorb/services/fork/profile_card.dart';
import 'package:absorb/services/fork/profile_prefs.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/constellations_entity.dart';
import 'package:absorb/widgets/fork/constellations_profile.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _end(int s) => {'s': s, 'end': true};

Map<String, Object?> _fact(String text, int from, {int? until}) => {
  'from': _end(from),
  'text': text,
  'until': ?(until == null ? null : _end(until)),
};

Map<String, Object?> _name(String text, int s) => {
  'text': text,
  'at': {'s': s, 'o': 0, 'q': text},
};

StoryGuide _guide({String kind = 'character', bool ties = true}) =>
    StoryGuide.fromJson({
      'sections': [
        for (var s = 0; s < 12; s++)
          {'s': s, 'title': 'Chapter ${s + 1}', 'chars': 100, 'h': 'h$s'},
      ],
      'entities': [
        {
          'key': 'eldest',
          'name': 'Eldest',
          'kind': kind,
          'names': [_name('Eldest', 1)],
          'lines': [
            {'through': _end(1), 'text': 'A battle-hungry ant.'},
          ],
          'card': {
            'v': 1,
            'tier': 'full',
            'sections': [
              {
                'id': 'intro',
                'label': '',
                'type': 'text',
                'versions': [
                  {'through': _end(1), 'text': 'He leads the colony.'},
                ],
              },
              {
                'id': 'lately',
                'label': 'Now',
                'type': 'text',
                'versions': [
                  {'through': _end(9), 'text': 'Imprisoned in the pit.'},
                ],
              },
              {
                'id': 'looks',
                'label': 'Appearance',
                'type': 'facts',
                'facts': [
                  _fact('Tough armoured carapace', 3),
                  _fact('Antennae that blaze', 2, until: 8),
                ],
              },
              {
                'id': 'skills',
                'label': 'Abilities',
                'type': 'facts',
                'facts': [
                  _fact('Carapace: hard armour', 2, until: 6),
                  _fact('Carapace: diamond +25', 6),
                  for (var i = 0; i < 7; i++) _fact('Skill $i: does $i', 4),
                ],
              },
              {
                'id': 'bonds',
                'label': 'Bonds',
                'type': 'facts',
                'facts': [_fact('Tiny: pet', 3)],
              },
            ],
          },
        },
        {
          'key': 'tiny',
          'name': 'Tiny',
          'kind': 'character',
          'names': [_name('Tiny', 2)],
        },
      ],
      'ties': [
        if (ties)
          {
            'key': 't1',
            'a': 'eldest',
            'type': 'friend_of',
            'b': 'tiny',
            'label': 'friend of',
            'at': {'s': 2, 'o': 0, 'q': 'Tiny'},
            'quotes': [
              {'s': 2, 'o': 0, 'q': 'Tiny'},
            ],
          },
      ],
    }).withProvenance(null);

Future<List<String>> _show(
  WidgetTester tester,
  StoryGuide guide, {
  Map<String, Object> prefs = const {},
  List<GuideAnchor>? jumps,
}) async {
  // A fresh page, so it loads the saved state again.
  await tester.pumpWidget(const SizedBox());
  SharedPreferences.setMockInitialValues(prefs);
  ProfilePrefs.reset();
  await tester.binding.setSurfaceSize(const Size(390, 3200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final views = cutAll((
    guide: guide,
    cut: (s: 11, o: null, placedQuotes: const <String>{}, matches: true),
  ));
  final opened = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ConstellationsEntityPage(
          guide: guide,
          view: views.view,
          entityKey: 'eldest',
          cutLabel: '',
          onAskJump: (at) => jumps?.add(at),
          onOpenEntity: opened.add,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

double _top(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;

void main() {
  StoryGuide named(int others) => StoryGuide.fromJson({
    'entities': [
      {
        'key': 'eldest',
        'name': 'Eldest',
        'kind': 'character',
        'names': [
          _name('Eldest', 1),
          for (var i = 1; i <= others; i++) _name('Name$i', 1),
        ],
        'lines': [
          {'through': _end(1), 'text': 'A battle-hungry ant.'},
        ],
      },
    ],
  });

  testWidgets('names in texts and plain facts link once, bonds dotted', (
    tester,
  ) async {
    final guide = StoryGuide.fromJson({
      'entities': [
        {
          'key': 'eldest',
          'name': 'Eldest',
          'kind': 'character',
          'names': [_name('Eldest', 1)],
          'card': {
            'v': 1,
            'tier': 'full',
            'sections': [
              {
                'id': 'history',
                'label': 'History',
                'type': 'text',
                'versions': [
                  {
                    'through': _end(2),
                    'text': 'Raised with Tiny. Tiny stayed. Eldest left.',
                  },
                ],
              },
              {
                'id': 'looks',
                'label': 'Appearance',
                'type': 'facts',
                'facts': [_fact('Guarded by Tiny', 3)],
              },
              {
                'id': 'bonds',
                'label': 'Bonds',
                'type': 'facts',
                'facts': [_fact('Tiny: pet', 3)],
              },
            ],
          },
        },
        {
          'key': 'tiny',
          'name': 'Tiny',
          'kind': 'character',
          'names': [_name('Tiny', 2)],
        },
      ],
    });
    final opened = await _show(tester, guide);

    TextSpan? spanOf(String text, {String? within}) {
      TextSpan? found;
      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        final plain = rich.text.toPlainText();
        if (within != null && !plain.contains(within)) continue;
        rich.text.visitChildren((span) {
          if (span is TextSpan &&
              span.text == text &&
              span.recognizer != null) {
            found ??= span;
          }
          return true;
        });
      }
      return found;
    }

    // One link in the paragraph, and the page's own name stays plain.
    final history = spanOf('Tiny', within: 'Raised with');
    expect(history, isNotNull);
    expect(history!.style?.decorationStyle, TextDecorationStyle.dotted);
    var links = 0;
    final rich = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere((r) => r.text.toPlainText().contains('Raised with'));
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.recognizer != null) links++;
      return true;
    });
    expect(links, 1);
    (history.recognizer! as TapGestureRecognizer).onTap!();
    expect(opened, ['tiny']);

    expect(spanOf('Tiny', within: 'Guarded by'), isNotNull);

    final bond = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere((r) => r.text.toPlainText().startsWith('Tiny: pet'));
    TextStyle? bondName;
    bond.text.visitChildren((span) {
      if (span is TextSpan && span.text == 'Tiny') bondName = span.style;
      return true;
    });
    expect(bondName?.decorationStyle, TextDecorationStyle.dotted);
  });

  testWidgets('a fact keeps its chapter in an info box that peeks there', (
    tester,
  ) async {
    final jumps = <GuideAnchor>[];
    await _show(tester, _guide(), jumps: jumps);
    final row = find.ancestor(
      of: find.textContaining('Tough armoured carapace', findRichText: true),
      matching: find.byType(Row),
    );
    final info = find.descendant(
      of: row.first,
      matching: find.byIcon(Icons.info_outline),
    );
    // Section 3 is Chapter 4.
    expect(
      find.descendant(of: row.first, matching: find.text('Ch 4')),
      findsNothing,
    );
    expect(find.text('From Ch 4'), findsNothing);
    // Right after the text, not out at the row's far edge.
    expect(tester.getTopLeft(info).dx, lessThan(300));
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(find.text('From Ch 4'), findsOneWidget);
    await tester.tap(find.text('From Ch 4'));
    await tester.pumpAndSettle();
    expect(jumps, hasLength(1));
    expect(jumps.single.s, 3);
    expect(find.text('From Ch 4'), findsNothing);
  });

  testWidgets('a long Also folds to four with a +N more toggle', (
    tester,
  ) async {
    await _show(tester, named(6));
    expect(find.text('Also Name1, Name2, Name3, Name4'), findsOneWidget);
    await tester.tap(find.text('+2 more'));
    await tester.pumpAndSettle();
    expect(
      find.text('Also Name1, Name2, Name3, Name4, Name5, Name6'),
      findsOneWidget,
    );
    await tester.tap(find.text('Show fewer'));
    await tester.pumpAndSettle();
    expect(find.text('Also Name1, Name2, Name3, Name4'), findsOneWidget);
  });

  testWidgets('five other names all show, with no toggle', (tester) async {
    await _show(tester, named(5));
    expect(find.text('Also Name1, Name2, Name3, Name4, Name5'), findsOneWidget);
    expect(find.textContaining('more'), findsNothing);
  });

  testWidgets('an ended intro does not bring back the held-back line', (
    tester,
  ) async {
    await _show(
      tester,
      StoryGuide.fromJson({
        'entities': [
          {
            'key': 'eldest',
            'name': 'Eldest',
            'kind': 'place',
            'names': [_name('Eldest', 1)],
            'lines': [
              {'through': _end(1), 'text': 'A held-back line.'},
            ],
            'card': {
              'v': 1,
              'tier': 'full',
              'sections': [
                {
                  'id': 'intro',
                  'label': '',
                  'type': 'text',
                  'versions': [
                    {'through': _end(1), 'text': 'A nest.', 'until': _end(3)},
                  ],
                },
                {
                  'id': 'lately',
                  'label': 'Now',
                  'type': 'text',
                  'versions': [
                    {'through': _end(9), 'text': 'Burned down.'},
                  ],
                },
              ],
            },
          },
        ],
      }),
    );
    expect(find.text('Burned down.'), findsOneWidget);
    expect(find.textContaining('A held-back line.'), findsNothing);
    expect(find.textContaining('A nest.'), findsNothing);
  });

  testWidgets('no Timeline tab, no "more in the timeline"', (tester) async {
    final json = {
      'sections': [
        for (var s = 0; s < 12; s++)
          {'s': s, 'title': 'Chapter ${s + 1}', 'chars': 100, 'h': 'h$s'},
      ],
      'entities': [
        {
          'key': 'eldest',
          'name': 'Eldest',
          'kind': 'character',
          'names': [_name('Eldest', 1)],
          'card': {
            'v': 1,
            'tier': 'full',
            'sections': [
              {
                'id': 'lately',
                'label': 'Now',
                'type': 'text',
                'versions': [
                  {'through': _end(9), 'text': 'Imprisoned in the pit.'},
                ],
              },
            ],
            'appearanceUnits': [_end(9)],
          },
        },
      ],
      'events': [
        for (var i = 1; i <= 6; i++)
          {
            'id': i,
            'through': _end(9),
            'text': 'Event $i.',
            'who': ['eldest'],
          },
      ],
    };
    await _show(tester, StoryGuide.fromJson(json));
    expect(find.text('Event 6.'), findsOneWidget);
    expect(find.text('Timeline'), findsNothing);
    expect(find.textContaining('more in the timeline'), findsNothing);
  });

  testWidgets('Now sits inside the summary card, above the tabs', (
    tester,
  ) async {
    await _show(tester, _guide());

    final summary = find.ancestor(
      of: find.text('A battle-hungry ant. He leads the colony.'),
      matching: find.byType(Card),
    );
    expect(
      find.descendant(
        of: summary,
        matching: find.text('Imprisoned in the pit.'),
      ),
      findsOneWidget,
    );
    expect(find.text('Who they are'), findsOneWidget);
    final callout = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.text('Imprisoned in the pit.'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final tint = (callout.decoration as BoxDecoration).color;
    expect(tint, isNotNull);
    expect(tint!.a, closeTo(0.1, 0.01));
    expect(find.text('Traits'), findsOneWidget);
    expect(
      _top(tester, find.text('Imprisoned in the pit.')),
      lessThan(_top(tester, find.text('Traits'))),
    );
    expect(
      _top(tester, find.text('Appearance')),
      lessThan(_top(tester, find.text('Abilities'))),
    );
  });

  testWidgets('an ability opens to its detail with no old versions', (
    tester,
  ) async {
    await _show(tester, _guide());

    expect(find.text('NEW'), findsNothing);
    expect(find.text('diamond +25'), findsNothing);
    await tester.tap(find.textContaining('Carapace', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Diamond +25'), findsOneWidget);
    expect(find.textContaining('hard armour'), findsNothing);
    expect(find.text('8 abilities'), findsOneWidget);
  });

  testWidgets('long sections show six until Show all', (tester) async {
    await _show(tester, _guide());

    expect(find.textContaining('Skill 6', findRichText: true), findsNothing);
    await tester.tap(find.text('Show all 8'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Skill 6', findRichText: true), findsOneWidget);
    expect(find.text('Show fewer'), findsOneWidget);
  });

  testWidgets('facts no longer true are left out', (tester) async {
    await _show(tester, _guide());

    expect(find.textContaining('No longer true'), findsNothing);
    expect(find.text('Antennae that blaze'), findsNothing);
  });

  testWidgets('a section folds from its header and stays folded', (
    tester,
  ) async {
    await _show(tester, _guide());

    expect(
      find.textContaining('Tough armoured carapace', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Appearance'));

    await tester.pumpAndSettle();
    expect(
      find.textContaining('Tough armoured carapace', findRichText: true),
      findsNothing,
    );
    await tester.pump(const Duration(milliseconds: 10));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('fork_guide_folded_sections'), ['looks']);

    await _show(
      tester,
      _guide(),
      prefs: {
        'fork_guide_folded_sections': ['looks'],
      },
    );
    expect(find.text('Appearance'), findsOneWidget);
    expect(
      find.textContaining('Tough armoured carapace', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('a bond names its entry and opens it', (tester) async {
    final opened = await _show(tester, _guide());

    await tester.tap(find.textContaining('Tiny: pet', findRichText: true));
    expect(opened, ['tiny']);
  });

  testWidgets('the last tab picked opens next time', (tester) async {
    await _show(tester, _guide(), prefs: {'fork_guide_entry_tab': 'ties'});

    expect(find.text('Appearance'), findsNothing);
    expect(find.text('Ties'), findsWidgets);
  });

  testWidgets('a place calls its first tab Details', (tester) async {
    await _show(tester, _guide(kind: 'place'));

    expect(find.text('Details'), findsOneWidget);
    expect(find.text('Traits'), findsNothing);
  });

  testWidgets('with nothing to switch to there is no tab bar', (tester) async {
    await _show(tester, _guide(ties: false));

    expect(find.byType(SegmentedButton<Object>), findsNothing);
    expect(find.text('Traits'), findsNothing);
    expect(find.text('Appearance'), findsOneWidget);
  });

  testWidgets('an open ability stays open when a newer one lands on top', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    ProfilePrefs.reset();
    Widget page(List<ProfileFact> facts) => MaterialApp(
      home: Scaffold(
        body: ConstellationsProfile(
          sections: [
            ProfileSection(
              id: 'skills',
              label: 'Abilities',
              style: ProfileStyle.status,
              facts: facts,
            ),
          ],
          texts: const [],
          chapterOf: (s) => 'Ch $s',
          onOpenEntity: (_) {},
        ),
      ),
    );
    const grip = ProfileFact(name: 'Grip', detail: 'holds fast', s: 2);
    const spray = ProfileFact(name: 'Spray', detail: 'burns', s: 5);

    await tester.pumpWidget(page(const [grip]));
    await tester.tap(find.textContaining('Grip', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Holds fast'), findsOneWidget);

    await tester.pumpWidget(page(const [spray, grip]));
    await tester.pumpAndSettle();
    expect(find.text('Holds fast'), findsOneWidget);
    expect(find.text('Burns'), findsNothing);
  });
}
