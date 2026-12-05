import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/services/fork/story_guide_tie_types.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('test/fork/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

ReaderCut _cut(
  int s,
  int? o, {
  bool matches = true,
  Set<String> placed = const {},
}) => (s: s, o: o, placedQuotes: placed, matches: matches);

GuideView _view(StoryGuide g, int s, int? o) => cutGuide(g, _cut(s, o));

List<String> _keys(Iterable<GuideEntityView> views) =>
    views.map((v) => v.key).toList();

void main() {
  late StoryGuide edge;
  late StoryGuide real;

  setUp(() {
    edge = StoryGuide.fromJson(
      _json('story_guide_edge.json'),
    ).withProvenance(null);
    real = StoryGuide.fromJson(
      _json('story_guide_payload.json'),
    ).withProvenance(null);
  });

  test('unknown, copied and imported ties require an intact cutoff anchor', () {
    final normal = _view(edge, 3, null);
    expect(
      normal.tiesByEntity.values
          .expand((ties) => ties)
          .where((tie) => tie.tie.until == null),
      isNotEmpty,
    );
    for (final restricted in [
      StoryGuide.fromJson(_json('story_guide_edge.json')),
      edge.withProvenance('Copied guide'),
      edge.withProvenance('Imported guide'),
    ]) {
      expect(
        _view(restricted, 3, null).tiesByEntity.values
            .expand((ties) => ties)
            .where((tie) => tie.tie.until == null),
        isEmpty,
      );
    }
  });

  group('anchorVisible', () {
    const quote = GuideQuote(3, 10, 'x');

    test('an anchor in an earlier section is visible', () {
      expect(anchorVisible(quote, _cut(4, null)), isTrue);
    });

    test('a matching quote shows once its whole text is before the end', () {
      expect(anchorVisible(quote, _cut(3, 11)), isTrue);
      expect(anchorVisible(quote, _cut(3, 10)), isFalse);
      const knife = GuideQuote(3, 10, 'He drew the knife');
      expect(anchorVisible(knife, _cut(3, 27)), isTrue);
      expect(anchorVisible(knife, _cut(3, 26)), isFalse);
    });

    test('a section end is visible only from the next section', () {
      const end = GuideSectionEnd(3);
      expect(anchorVisible(end, _cut(3, 999999)), isFalse);
      expect(anchorVisible(end, _cut(4, 0)), isTrue);
    });

    test('a whole-section cut hides the whole section', () {
      expect(anchorVisible(quote, _cut(3, null)), isFalse);
      expect(
        anchorVisible(
          const GuideQuote(3, 0, 'y'),
          _cut(3, null, matches: false),
        ),
        isFalse,
      );
    });

    test('a later section is hidden', () {
      expect(anchorVisible(const GuideQuote(5, 0, 'z'), _cut(4, 999)), isFalse);
    });

    test('a section that does not match places anchors by quote only', () {
      final cut = _cut(3, 50, matches: false, placed: {'He drew the knife'});
      expect(
        anchorVisible(const GuideQuote(3, 5, 'He drew the knife'), cut),
        isTrue,
      );
      expect(
        anchorVisible(const GuideQuote(3, 1, 'Other words'), cut),
        isFalse,
      );
    });
  });

  group('entities', () {
    test('hidden before the first name', () {
      expect(_view(edge, 1, 13).byKey.containsKey('anna'), isFalse);
      expect(_view(edge, 1, 14).byKey.containsKey('anna'), isTrue);
    });

    test('a second name is hidden before its own anchor', () {
      final before = _view(edge, 2, 44).byKey['anna']!;
      expect(before.shownNames.map((n) => n.text), ['Anna']);
      final after = _view(edge, 2, 45).byKey['anna']!;
      expect(after.shownNames.map((n) => n.text), ['Anna', 'Annie']);
    });

    test('the display name is never a name not yet shown', () {
      final json = _json('story_guide_edge.json');
      final anna = (json['entities'] as List).first as Map<String, dynamic>;
      anna['name'] = 'Annie';
      final g = StoryGuide.fromJson(json).withProvenance(null);
      expect(_view(g, 2, 44).byKey['anna']!.displayName, 'Anna');
      expect(_view(g, 2, 45).byKey['anna']!.displayName, 'Annie');
    });

    test('a join is its own entry before its anchor and merged after', () {
      final before = _view(edge, 2, 40);
      expect(before.byKey.containsKey('the-stranger'), isTrue);
      expect(before.byKey['the-stranger']!.displayName, 'the stranger');
      expect(before.byKey['the-stranger']!.kind, 'character');
      expect(before.byKey['bert']!.shownNames.map((n) => n.text), ['Bert']);

      final after = _view(edge, 2, 41);
      expect(after.byKey.containsKey('the-stranger'), isFalse);
      expect(after.byKey['bert']!.shownNames.map((n) => n.text), [
        'the stranger',
        'Bert',
      ]);
      expect(
        _keys(after.entitiesByTab[GuideTab.people]!),
        isNot(contains('the-stranger')),
      );
    });

    test('a join stays apart while its entity is still hidden', () {
      final view = _view(edge, 1, 99);
      expect(view.byKey.containsKey('bert'), isFalse);
      expect(view.byKey.containsKey('the-stranger'), isTrue);
    });

    test('tabs follow the kind, unknown kinds under terms', () {
      final view = _view(edge, 3, null);
      expect(_keys(view.entitiesByTab[GuideTab.people]!), [
        'anna',
        'bert',
        'cid',
      ]);
      expect(_keys(view.entitiesByTab[GuideTab.places]!), ['dover']);
      expect(_keys(view.entitiesByTab[GuideTab.terms]!), ['car']);
      expect(tabOf('character'), GuideTab.people);
      expect(tabOf('place'), GuideTab.places);
      expect(tabOf('group'), GuideTab.terms);
      expect(tabOf('vehicle'), GuideTab.terms);
    });
  });

  group('ties', () {
    test('hidden while one end is hidden, even when its anchor is visible', () {
      final view = _view(edge, 2, 59);
      expect(view.byKey.containsKey('cid'), isFalse);
      expect(
        (view.tiesByEntity['anna'] ?? []).map((t) => t.tie.key),
        isNot(contains('anna|sibling_of|cid')),
      );
    });

    test('shown once both ends are shown, with only visible quotes', () {
      final view = _view(edge, 2, 65);
      final tie = view.tiesByEntity['anna']!.firstWhere(
        (t) => t.tie.key == 'anna|sibling_of|cid',
      );
      expect(tie.visibleQuotes.map((q) => (q as GuideQuote).q), [
        "Anna's brother",
      ]);
      expect(tie.count, 1);
      expect(
        view.tiesByEntity['cid']!.map((t) => t.tie.key),
        contains('anna|sibling_of|cid'),
      );

      final later = _view(edge, 2, 82).tiesByEntity['cid']!.single;
      expect(later.count, 2);
    });

    test('a tie ends once its until is read', () {
      final json = _json('story_guide_edge.json');
      for (final tie in json['ties'] as List) {
        if (tie['key'] == 'anna|friend_of|the-stranger') {
          tie['until'] = {'s': 3, 'end': true};
        }
      }
      final g = StoryGuide.fromJson(json).withProvenance(null);
      final key = 'anna|friend_of|the-stranger';
      Iterable<String> ties(int s) =>
          (_view(g, s, null).tiesByEntity['anna'] ?? []).map((t) => t.tie.key);
      expect(ties(3), contains(key));
      expect(ties(4), isNot(contains(key)));
      expect(g.ties.firstWhere((t) => t.key == key).until, isNotNull);
    });

    test('the count is the visible quote count, never the total', () {
      final tie = _view(edge, 3, null).tiesByEntity['anna']!.firstWhere(
        (t) => t.tie.key == 'anna|friend_of|the-stranger',
      );
      expect(tie.count, 2);
    });

    test('a tie to a join follows the join into its entity', () {
      final before = _view(edge, 2, 19);
      final apart = before.tiesByEntity['the-stranger']!.single;
      expect((apart.a, apart.b), ('anna', 'the-stranger'));
      expect(before.tiesByEntity['bert'], isNull);

      final after = _view(edge, 2, 44);
      final merged = after.tiesByEntity['bert']!.single;
      expect((merged.a, merged.b), ('anna', 'bert'));
      expect(merged.count, 2);
    });

    test('an unknown tie type keeps its label', () {
      final tie = _view(edge, 2, 0).tiesByEntity['car']!.single;
      expect(tie.tie.type, 'rides');
      expect(tie.tie.label, 'rides in');
      expect(guideTieType('rides'), isNull);
      expect(guideTieType('parent_of')!.group, 'family');
      expect(guideTieType('sibling_of')!.symmetric, isTrue);
      expect(kGuideTieGroups.first.group, 'family');
      expect(kGuideTieGroups.map((g) => g.group), contains('lives-at'));
    });
  });

  test('the tie registry equals BookOrbit\'s JSON copy', () {
    final json = _json('story_guide_tie_types.json');
    expect(kGuideTieGroups.map((g) => [g.group, g.label]).toList(), [
      for (final g in json['groups'] as List) [g['group'], g['label']],
    ]);
    expect(
      kGuideTieTypes
          .map((t) => [t.type, t.group, t.label, t.symmetric])
          .toList(),
      [
        for (final t in json['types'] as List)
          [t['type'], t['group'], t['label'], t['symmetric']],
      ],
    );
  });

  group('lines', () {
    test('the newest visible line leads', () {
      expect(_view(edge, 1, 99).byKey['anna']!.latestLine, isNull);

      final mid = _view(edge, 2, 0).byKey['anna']!;
      expect(mid.latestLine!.text, 'A girl');

      final last = _view(edge, 3, null).byKey['anna']!;
      expect(last.latestLine!.text, 'A girl who ran');
    });

    test('profiles are preferred over lines', () {
      final violetta = _view(real, 4, 96).byKey['violetta']!;
      expect(violetta.latestLine!.text, 'The daughter of Lord Leverance.');
    });

    test('a join keeps its own lines while apart', () {
      final stranger = _view(edge, 2, 10).byKey['the-stranger']!;
      expect(stranger.latestLine!.text, 'A man in grey');
    });
  });

  group('summaries and this section', () {
    test('summaries appear from their end on', () {
      expect(_view(real, 3, 112).summaries, isEmpty);
      expect(_view(real, 4, 0).summaries.map((l) => l.text), [
        'A masked girl takes the egg from Lord Leverance while his '
            'daughter Violetta sleeps.',
      ]);
      expect(_view(real, 5, null).summaries, hasLength(2));
    });

    test('in this section and new in this section', () {
      final view = _view(edge, 2, 65);
      expect(_keys(view.inThisSection), containsAll(['anna', 'bert', 'cid']));
      expect(_keys(view.inThisSection), isNot(contains('dover')));
      expect(_keys(view.newInThisSection), ['bert', 'cid']);
    });
  });

  group('story so far', () {
    StoryGuide withSoFar() {
      final json = _json('story_guide_payload.json');
      json['soFar'] = [
        {
          'through': {'s': 3, 'end': true},
          'text': 'Lord Leverance has lost the egg.',
        },
        {
          'through': {'s': 4, 'end': true},
          'text': 'Violetta has the egg and loves Tom.',
        },
      ];
      return StoryGuide.fromJson(json);
    }

    test('the newest line whose end is behind the reader', () {
      final g = withSoFar();
      expect(_view(g, 4, 999).soFar, 'Lord Leverance has lost the egg.');
      expect(_view(g, 5, 0).soFar, 'Violetta has the egg and loves Tom.');
    });

    test('nothing before the first line, or when the guide has none', () {
      expect(_view(withSoFar(), 3, 999).soFar, isNull);
      expect(_view(real, 5, 0).soFar, isNull);
    });
  });

  group('in this chapter from the chronicle', () {
    StoryGuide withTimeline() {
      final json = _json('story_guide_edge.json');
      json['builtAt'] = 'b';
      json['chronicle'] = {
        'version': 1,
        'basis': 'b',
        'entities': {
          'dover': {
            'timeline': [
              {
                'through': {'s': 2, 'end': true},
                'at': {'s': 2, 'o': 30, 'q': 'Dover'},
              },
            ],
          },
        },
      };
      return StoryGuide.fromJson(json);
    }

    test('someone met earlier counts once their spot here is behind', () {
      final guide = withTimeline();
      expect(_keys(_view(guide, 2, 65).inThisSection), contains('dover'));
      expect(
        _keys(_view(guide, 2, 20).inThisSection),
        isNot(contains('dover')),
      );
      expect(
        _keys(_view(guide, 2, 65).newInThisSection),
        isNot(contains('dover')),
      );
    });
  });

  group('sections that do not match', () {
    ReaderCut placed(Set<String> quotes) =>
        _cut(2, 50, matches: false, placed: quotes);

    test('names are placed by quote', () {
      final view = cutGuide(edge, placed({'Bert'}));
      expect(view.byKey.containsKey('bert'), isTrue);
      expect(view.byKey['anna']!.shownNames.map((n) => n.text), ['Anna']);
      expect(view.byKey.containsKey('cid'), isFalse);
    });

    test('a placed quote shows every anchor that carries it', () {
      final json = _json('story_guide_edge.json');
      (json['entities'] as List).add({
        'key': 'dan',
        'name': 'Dan',
        'kind': 'character',
        'names': [
          {
            'text': 'Dan',
            'at': {'s': 2, 'o': 80, 'q': 'Bert'},
          },
        ],
      });
      final g = StoryGuide.fromJson(json).withProvenance(null);
      expect(cutGuide(g, placed({})).byKey.containsKey('dan'), isFalse);
      final view = cutGuide(g, placed({'Bert'}));
      expect(view.byKey.containsKey('bert'), isTrue);
      expect(view.byKey.containsKey('dan'), isTrue);
    });
  });

  group('links', () {
    test('shown when their anchor and both ends are shown', () {
      final json = _json('story_guide_edge.json');
      json['links'] = [
        {
          'a': 'dover',
          'b': 'the-stranger',
          'score': 0.5,
          'count': 3,
          'at': {'s': 2, 'o': 61, 'q': 'Cid', 'n': 4},
        },
      ];
      final g = StoryGuide.fromJson(json).withProvenance(null);
      expect(g.links.single.score, 0.5);
      expect(_view(g, 2, 63).linksByEntity['dover'], isNull);
      final link = _view(g, 2, 64).linksByEntity['dover']!.single;
      expect((link.a, link.b), ('dover', 'bert'));
      expect(_view(g, 2, 64).linksByEntity['bert'], hasLength(1));
    });

    test('a link past its until is hidden, before it shown', () {
      final json = _json('story_guide_edge.json');
      json['links'] = [
        {
          'a': 'anna',
          'b': 'dover',
          'score': 0.5,
          'count': 3,
          'at': {'s': 1, 'o': 60, 'q': 'Dover'},
          'until': {'s': 2, 'o': 61, 'q': 'Cid'},
        },
      ];
      final g = StoryGuide.fromJson(json).withProvenance(null);
      final until = g.links.single.until as GuideQuote;
      expect((until.s, until.o, until.q), (2, 61, 'Cid'));
      expect(_view(g, 2, 63).linksByEntity['anna'], hasLength(1));
      expect(_view(g, 2, 64).linksByEntity['anna'], isNull);
      expect(_view(g, 2, 64).linksByEntity['dover'], isNull);
    });

    test('strongest first, tied entities left out, at most '
        '$guideLinksPerEntity', () {
      final json = _json('story_guide_edge.json');
      const scores = [0.1, 0.5, 0.3, 0.5, 0.9, 0.2, 0.05, 0.7, 0.6, 0.4];
      for (var i = 0; i < scores.length; i++) {
        (json['entities'] as List).add({
          'key': 'x$i',
          'name': 'X$i',
          'kind': 'character',
          'names': [
            {
              'text': 'X$i',
              'at': {'s': 1, 'end': true},
            },
          ],
        });
      }
      json['links'] = [
        {
          'a': 'anna',
          'b': 'car',
          'score': 0.99,
          'count': 9,
          'at': {'s': 1, 'end': true},
        },
        for (var i = 0; i < scores.length; i++)
          {
            'a': 'anna',
            'b': 'x$i',
            'score': scores[i],
            'count': 1,
            'at': {'s': 1, 'end': true},
          },
      ];
      final g = StoryGuide.fromJson(json).withProvenance(null);
      final links = _view(g, 2, 0).linksByEntity['anna']!;
      expect(links, hasLength(guideLinksPerEntity));
      expect(links.map((l) => l.b), [
        'x4',
        'x7',
        'x8',
        'x1',
        'x3',
        'x9',
        'x2',
        'x5',
      ]);
      expect(_view(g, 2, 0).linksByEntity['car'], isNull);
    });
  });

  group('parsing', () {
    test('a payload without profiles, summaries or links parses', () {
      expect(edge.links, isEmpty);
      expect(edge.summaries, isEmpty);
      expect(edge.entities.first.profiles, isEmpty);
      expect(edge.sections[1].title, isNull);
      expect(edge.entities.firstWhere((e) => e.key == 'car').kind, 'vehicle');
    });

    test('malformed anchors are never visible', () {
      final json = _json('story_guide_edge.json');
      final anna = (json['entities'] as List).first as Map<String, dynamic>;
      (anna['names'] as List).first['at'] = {'s': 1};
      final g = StoryGuide.fromJson(json).withProvenance(null);
      expect(_view(g, 9, null).byKey['anna']!.shownNames.map((n) => n.text), [
        'Annie',
      ]);
    });

    test('the real fixture shows every entity at the last section', () {
      expect(real.sections.map((s) => s.s), [3, 4]);
      expect(real.sections.first.chars, 112);
      expect(real.sections.first.h, '2cf20119');
      final view = _view(real, 4, 96);
      expect(view.byKey.keys.toSet(), {
        'violetta',
        'lord-leverance',
        'tom',
        'tom-2',
      });
      expect(view.tiesByEntity['violetta']!.map((t) => t.tie.key).toSet(), {
        'lord-leverance|enemy_of|the-masked-girl',
        'lord-leverance|parent_of|violetta',
        'violetta|loves|tom',
      });
    });
  });
}
