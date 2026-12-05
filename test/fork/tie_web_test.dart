import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/services/fork/tie_web.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _entity(String key, int s, int o) => {
  'key': key,
  'name': key[0].toUpperCase() + key.substring(1),
  'kind': 'character',
  'names': [
    {
      'text': key[0].toUpperCase() + key.substring(1),
      'at': {'s': s, 'o': o, 'q': 'x'},
    },
  ],
  'joins': <Object>[],
  'lines': <Object>[],
};

Map<String, dynamic> _tie(
  String a,
  String type,
  String b,
  List<(int, int)> quotes,
) => {
  'key': '$a-$type-$b',
  'a': a,
  'type': type,
  'b': b,
  'at': {'s': quotes.first.$1, 'o': quotes.first.$2, 'q': 'x'},
  'quotes': [
    for (final (s, o) in quotes) {'s': s, 'o': o, 'q': 'x'},
  ],
};

GuideView _cutAt(StoryGuide g, int s, int o) =>
    cutGuide(g, (s: s, o: o, placedQuotes: const {}, matches: true));

List<String> _keys(List<TieNeighbour> rows) => [
  for (final r in rows) r.other.key,
];

void main() {
  final guide = StoryGuide.fromJson({
    'sections': [
      for (var s = 0; s < 3; s++)
        {'s': s, 'title': 'Ch $s', 'chars': 1000, 'h': '$s'},
    ],
    'entities': [
      _entity('anna', 0, 1),
      _entity('bert', 0, 2),
      _entity('cid', 0, 3),
      _entity('dora', 0, 4),
      for (var i = 0; i < 15; i++) _entity('extra$i', 0, 10 + i),
    ],
    'ties': [
      _tie('anna', 'parent_of', 'bert', [(0, 5), (1, 5), (1, 6)]),
      _tie('anna', 'friend_of', 'bert', [(1, 7)]),
      _tie('cid', 'friend_of', 'anna', [(0, 8)]),
      // Its first quote is still ahead of the reader.
      _tie('anna', 'friend_of', 'dora', [(2, 500)]),
      for (var i = 0; i < 15; i++)
        _tie('anna', 'friend_of', 'extra$i', [(0, 30 + i)]),
    ],
  }).withProvenance(null);

  group('tieNeighbours', () {
    test('most ties first, at most twelve, none still ahead', () {
      final rows = tieNeighbours(_cutAt(guide, 2, 100), 'anna');
      expect(rows, hasLength(12));
      expect(_keys(rows).first, 'bert');
      expect(rows.first.count, 4);
      expect(_keys(rows), isNot(contains('dora')));
    });

    test('the group is the one most of the visible quotes carry', () {
      final rows = tieNeighbours(_cutAt(guide, 2, 100), 'anna');
      expect(rows.first.group, 'family');
      final cid = rows.firstWhere((r) => r.other.key == 'cid');
      expect(cid.group, 'friends-and-enemies');
    });

    test('a tie shows once its first quote is behind the reader', () {
      expect(
        _keys(tieNeighbours(_cutAt(guide, 2, 499), 'anna')),
        isNot(contains('dora')),
      );
      expect(
        _keys(tieNeighbours(_cutAt(guide, 2, 501), 'anna', max: 50)),
        contains('dora'),
      );
    });
  });

  group('tieCentres', () {
    test('page people first, then the chapter, then the ranked', () {
      final view = _cutAt(guide, 2, 100);
      final by = view.byKey;
      final centres = tieCentres(
        view,
        onPage: [by['cid']!],
        chapter: [by['bert']!, by['cid']!],
        ranked: [by['anna']!, by['bert']!],
      );
      expect([for (final c in centres) c.key].take(3), ['cid', 'bert', 'anna']);
    });

    test('only people with a visible tie can be a centre', () {
      final view = _cutAt(guide, 0, 5);
      final by = view.byKey;
      final centres = tieCentres(
        view,
        onPage: const [],
        chapter: const [],
        ranked: [by['anna']!, by['bert']!],
      );
      expect(centres, isEmpty);
    });
  });
}
