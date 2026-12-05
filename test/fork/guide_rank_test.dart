import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/chronicle_cut.dart';
import 'package:absorb/services/fork/guide_rank.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/constellations_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('test/fork/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

StoryGuide _bob({Map<String, int>? importance, bool chronicle = true}) {
  final json = _json('bob_guide.json');
  if (chronicle) json['chronicle'] = _json('bob_chronicle.json');
  if (importance != null) {
    for (final e in json['entities'] as List) {
      final rank = importance[(e as Map)['key']];
      if (rank != null) e['importance'] = rank;
    }
  }
  return StoryGuide.fromJson(json).withProvenance(null);
}

// Chapter 14 is section 21; the start of Chapter 15 is its end.
GuideCutViews _endCh14(StoryGuide g) => cutAll((
  guide: g,
  cut: (s: 22, o: null, placedQuotes: const {}, matches: true),
));

Map<GuideRank, List<String>> _groups(
  List<(GuideRank, List<GuideEntityView>)> ranked,
) => {
  for (final (rank, rows) in ranked) rank: [for (final r in rows) r.key],
};

void main() {
  test('whole-book importance does not change the visible rank', () {
    final g = _bob(importance: {'viv': 1});
    final early = cutAll((
      guide: g,
      cut: (s: 5, o: null, placedQuotes: const {}, matches: true),
    ));
    final late = _endCh14(g);
    Map<GuideRank, List<String>> groups(GuideCutViews views) => _groups(
      rankPeople(
        views.view.entitiesByTab[GuideTab.people]!,
        views.chronicle,
        views.view.tiesByEntity,
      ),
    );
    expect(groups(early)[GuideRank.mentioned], contains('viv'));
    expect(groups(late)[GuideRank.main], contains('viv'));
  });

  test('Bob at end of Ch 14 without importance groups Viv Solfis Arthur '
      'Cernit as main', () {
    final g = _bob();
    final v = _endCh14(g);
    final ranked = rankPeople(
      v.view.entitiesByTab[GuideTab.people]!,
      v.chronicle,
      v.view.tiesByEntity,
    );
    final groups = _groups(ranked);
    expect(groups[GuideRank.main]!.toSet(), {
      'viv',
      'solfis',
      'arthur',
      'cernit',
    });
    expect(ranked.first.$1, GuideRank.main);
    expect(groups.keys.toList(), [
      for (final r in GuideRank.values)
        if (groups.containsKey(r)) r,
    ]);
  });

  test('no chronicle and no importance ranks by visible tie count', () {
    final g = _bob(chronicle: false);
    final v = _endCh14(g);
    final people = v.view.entitiesByTab[GuideTab.people]!;
    final ranked = rankPeople(people, const {}, v.view.tiesByEntity);
    expect(ranked.single.$1, GuideRank.supporting);
    final keys = [for (final (_, rows) in ranked) ...rows.map((r) => r.key)];
    int ties(String k) => v.view.tiesByEntity[k]?.length ?? 0;
    expect(keys.length, people.length);
    for (var i = 1; i < keys.length; i++) {
      expect(ties(keys[i - 1]), greaterThanOrEqualTo(ties(keys[i])));
    }
  });

  test('rank thresholds and ties use the distinct chapter rows at the cut', () {
    const chapters = {
      'exact': [0, 1],
      'earlier': [0, 1],
      'other': [2, 3, 4, 5, 6, 7, 8],
      'single': [0],
      'none': <int>[],
    };
    final guide = StoryGuide.fromJson({
      'builtAt': 'build',
      'entities': [
        for (final (index, key) in chapters.keys.indexed)
          {
            'key': key,
            'kind': 'character',
            'name': key,
            'names': [
              {
                'text': key,
                'at': {'s': 0, 'o': key == 'earlier' ? 0 : index + 1, 'q': key},
              },
            ],
          },
      ],
      'chronicle': {
        'version': 1,
        'basis': 'build',
        'entities': {
          for (final entry in chapters.entries)
            entry.key: {
              'timeline': [
                for (final chapter in entry.value)
                  {
                    'chapter': 'Chapter $chapter',
                    'through': {'s': chapter, 'end': true},
                    'at': {'s': chapter, 'end': true},
                  },
              ],
            },
        },
      },
    });
    Map<GuideRank, List<String>> rankAt(int section) {
      final views = cutAll((
        guide: guide,
        cut: (s: section, o: null, placedQuotes: const {}, matches: false),
      ));
      return _groups(
        rankPeople(
          views.view.entitiesByTab[GuideTab.people]!.reversed.toList(),
          views.chronicle,
          views.view.tiesByEntity,
        ),
      );
    }

    expect(rankAt(8)[GuideRank.main], ['other', 'earlier', 'exact']);
    expect(rankAt(9)[GuideRank.supporting], ['earlier', 'exact']);
    expect(rankAt(9)[GuideRank.mentioned], ['single', 'none']);
  });

  test('empty groups are left out', () {
    final ranked = rankPeople(const [], const {}, const {});
    expect(ranked, isEmpty);
  });

  test('orderByWeight orders by timeline entries, then ties', () {
    final g = _bob();
    final v = _endCh14(g);
    final people = v.view.entitiesByTab[GuideTab.people]!;
    final ordered = orderByWeight(
      people.reversed.toList(),
      v.chronicle,
      v.view.tiesByEntity,
    );
    int w(String k) => v.chronicle[k]?.timeline.length ?? 0;
    expect(ordered.length, people.length);
    for (var i = 1; i < ordered.length; i++) {
      expect(w(ordered[i - 1].key), greaterThanOrEqualTo(w(ordered[i].key)));
    }
  });

  testWidgets('the People list shows a header per non-empty group', (
    tester,
  ) async {
    final g = _bob();
    final v = _endCh14(g);
    final people = v.view.entitiesByTab[GuideTab.people]!;
    final ranked = rankPeople(people, v.chronicle, v.view.tiesByEntity);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConstellationsList(
            entries: people,
            groups: ranked,
            chronicle: v.chronicle,
            view: v.view,
            newKeys: const {},
            searching: false,
            onOpen: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Main'), findsOneWidget);
    expect(find.text('Mentioned'), findsOneWidget);
    expect(find.text('Supporting'), findsNothing);
  });
}
