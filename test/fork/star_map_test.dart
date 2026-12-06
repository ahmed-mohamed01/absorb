import 'dart:math' as math;

import 'package:absorb/services/fork/chronicle_cut.dart';
import 'package:absorb/services/fork/guide_rank.dart';
import 'package:absorb/services/fork/star_map.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _entity(String key, int o, {String kind = 'character'}) =>
    {
      'key': key,
      'name': key,
      'kind': kind,
      'names': [
        {
          'text': key,
          'at': {'s': 0, 'o': o, 'q': 'x'},
        },
      ],
      'joins': <Object>[],
      'lines': <Object>[],
    };

Map<String, dynamic> _tie(String a, String b, List<int> quotes) => {
  'key': '$a-$b-${quotes.first}',
  'a': a,
  'type': 'friend_of',
  'b': b,
  'at': {'s': 0, 'o': quotes.first, 'q': 'x'},
  'quotes': [
    for (final o in quotes) {'s': 0, 'o': o, 'q': 'x'},
  ],
};

GuideCutViews _at(StoryGuide g, int o) => cutAll((
  guide: g,
  cut: (s: 0, o: o, placedQuotes: const {}, matches: true),
));

void main() {
  final guide = StoryGuide.fromJson({
    'sections': [
      {'s': 0, 'title': 'Ch', 'chars': 100000, 'h': '0'},
    ],
    'entities': [
      for (var i = 0; i < 100; i++) _entity('p$i', 1 + i),
      _entity('town', 200, kind: 'place'),
      _entity('late', 5000),
    ],
    'ties': [
      _tie('p0', 'p1', [300, 301]),
      _tie('p1', 'p0', [302]),
      _tie('p0', 'town', [303]),
      // Still ahead of the reader at the cut used below.
      _tie('p0', 'p2', [4000]),
    ],
  }).withProvenance(null);

  test('at most 80 stars, all already met', () {
    final map = buildStarMap(_at(guide, 1000));
    expect(map.stars, hasLength(kStarMapMax));
    expect(map.byKey.containsKey('late'), isFalse);
  });

  test('tied people make the cut before untied ones', () {
    final map = buildStarMap(_at(guide, 1000));
    expect(map.byKey.keys, containsAll(['p0', 'p1', 'town']));
  });

  test('ties join both ways into one weighted line, none ahead', () {
    final map = buildStarMap(_at(guide, 1000));
    final pair = map.ties.where(
      (e) => {e.a.entity.key, e.b.entity.key}.containsAll(['p0', 'p1']),
    );
    expect(pair, hasLength(1));
    expect(pair.single.weight, 3);
    expect(map.ties, hasLength(2));
  });

  test('stars sit inside the unit square, first in the middle', () {
    final map = buildStarMap(_at(guide, 1000));
    for (final star in map.stars) {
      expect(star.x, inInclusiveRange(0, 1));
      expect(star.y, inInclusiveRange(0, 1));
    }
    final first = map.stars.first;
    expect(
      math.sqrt(math.pow(first.x - 0.5, 2) + math.pow(first.y - 0.5, 2)),
      lessThan(0.05),
    );
  });

  test('the map is the same every time', () {
    final a = buildStarMap(_at(guide, 1000));
    final b = buildStarMap(_at(guide, 1000));
    expect(
      [for (final s in a.stars) (s.entity.key, s.x, s.y)],
      [for (final s in b.stars) (s.entity.key, s.x, s.y)],
    );
  });

  test('ranks size the stars', () {
    final map = buildStarMap(_at(guide, 1000));
    for (final star in map.stars) {
      expect(star.radius, starRadius(star.rank));
    }
    expect(
      starRadius(GuideRank.main),
      greaterThan(starRadius(GuideRank.mentioned)),
    );
  });

  group('second-order ties', () {
    // a-b, b-c (3 quotes), b-d (2), b-e (1), a-f, f-g.
    final web = StoryGuide.fromJson({
      'sections': [
        {'s': 0, 'title': 'Ch', 'chars': 100000, 'h': '0'},
      ],
      'entities': [
        for (final k in ['a', 'b', 'c', 'd', 'e', 'f', 'g']) _entity(k, 1),
      ],
      'ties': [
        _tie('a', 'b', [10]),
        _tie('b', 'c', [11, 12, 13]),
        _tie('b', 'd', [14, 15]),
        _tie('b', 'e', [16]),
        _tie('a', 'f', [17]),
        _tie('f', 'g', [18]),
        _tie('f', 'b', [19]),
      ],
    }).withProvenance(null);
    final map = buildStarMap(_at(web, 1000));
    String pair(MapEdge e) => '${e.a.entity.key}-${e.b.entity.key}';

    test('each tie\'s two strongest onward ties, from the tie\'s side', () {
      expect(secondTies(map, 'a').map(pair), ['b-c', 'b-d', 'f-g']);
    });

    test('a star already tied to the picked one is not repeated', () {
      // f-b joins two of a's own ties; neither is a new star.
      expect(secondTies(map, 'a').map(pair), isNot(contains('f-b')));
    });

    test('capped in all, strongest first', () {
      expect(secondTies(map, 'a', max: 2).map(pair), ['b-c', 'b-d']);
    });

    test('nothing picked or a star without ties gives nothing', () {
      expect(secondTies(map, 'zzz'), isEmpty);
    });
  });

  group('spreading a picked web', () {
    final map = buildStarMap(_at(guide, 1000));
    final centre = map.stars.first.entity.key;
    final lit = {for (final s in map.stars.take(12)) s.entity.key};

    double gapBetween(MapPoint a, MapPoint b) =>
        math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

    test('lit stars end at least the gap apart', () {
      final spread = spreadWeb(map, centre, lit);
      final points = spread.values.toList();
      for (var i = 0; i < points.length; i++) {
        for (var j = i + 1; j < points.length; j++) {
          expect(
            gapBetween(points[i], points[j]),
            greaterThan(kSpreadGap * 0.9),
          );
        }
      }
    });

    test('the picked star stays put, only lit stars move', () {
      final spread = spreadWeb(map, centre, lit);
      final star = map.byKey[centre]!;
      expect(spread[centre], (x: star.x, y: star.y));
      expect(spread.keys.toSet(), lit);
    });

    test('everything stays on the map', () {
      for (final p in spreadWeb(map, centre, lit).values) {
        expect(p.x, inInclusiveRange(0, 1));
        expect(p.y, inInclusiveRange(0, 1));
      }
    });

    test('ties fan out in a ring around the picked star', () {
      final ties = lit.difference({centre});
      final spread = spreadWeb(map, centre, lit);
      final c = spread[centre]!;
      for (final k in ties) {
        expect(gapBetween(spread[k]!, c), closeTo(kFanRadius, 0.06));
      }
    });

    test('a star one tie further sits beyond the tie it comes through', () {
      final via = lit.firstWhere((k) => k != centre);
      final far = map.stars.last.entity.key;
      final spread = spreadWeb(map, centre, {...lit, far}, via: {far: via});
      final c = spread[centre]!;
      expect(
        gapBetween(spread[far]!, c),
        greaterThan(gapBetween(spread[via]!, c) + 0.05),
      );
    });

    test('the same pick spreads the same way', () {
      expect(spreadWeb(map, centre, lit), spreadWeb(map, centre, lit));
    });
  });
}
