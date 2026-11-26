import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/sky_layout.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

StoryGuide _guide() => StoryGuide.fromJson(
  jsonDecode(
        File('test/fork/fixtures/story_guide_payload.json').readAsStringSync(),
      )
      as Map<String, dynamic>,
);

List<SkyNode> _star(int count) => [
  for (var i = 0; i < count; i++) SkyNode('n$i', i),
];

List<SkyEdge> _chain(int count) => [
  for (var i = 1; i < count; i++) SkyEdge('n${i - 1}', 'n$i', 'family'),
];

void main() {
  group('layoutSky', () {
    test('the same seed gives the same layout', () {
      final nodes = _star(30);
      final edges = _chain(30);
      final first = layoutSky(nodes, edges, seed: 7);
      final second = layoutSky(
        nodes.reversed.toList(),
        edges.reversed.toList(),
        seed: 7,
      );
      for (final node in nodes) {
        expect(second.positions[node.key]!.x, first.positions[node.key]!.x);
        expect(second.positions[node.key]!.y, first.positions[node.key]!.y);
      }
    });

    test('keeps at most 80 nodes, the most connected ones', () {
      final nodes = _star(120);
      final edges = _chain(120);
      final layout = layoutSky(nodes, edges);
      expect(layout.positions, hasLength(kSkyMaxNodes));
      expect(layout.dropped, 40);
      for (var i = 40; i < 120; i++) {
        expect(layout.positions.containsKey('n$i'), isTrue);
      }
      for (final edge in layout.edges) {
        expect(layout.positions.containsKey(edge.a), isTrue);
        expect(layout.positions.containsKey(edge.b), isTrue);
      }
    });

    test('places every node inside the unit square', () {
      final nodes = _star(60);
      final edges = [
        ..._chain(60),
        for (var i = 2; i < 60; i += 3) SkyEdge('n0', 'n$i', 'bonds'),
      ];
      final layout = layoutSky(nodes, edges, iterations: 50);
      for (final point in layout.positions.values) {
        expect(point.x, inInclusiveRange(0, 1));
        expect(point.y, inInclusiveRange(0, 1));
      }
    });

    test('a single node sits in the middle', () {
      final layout = layoutSky([const SkyNode('only', 1)], const []);
      expect(layout.positions['only']!.x, 0.5);
      expect(layout.positions['only']!.y, 0.5);
    });
  });

  group('sky stops and graph', () {
    late StoryGuide guide;
    const ReaderCut live = (
      s: 4,
      o: 100,
      placedQuotes: <String>{},
      matches: true,
    );

    setUp(() => guide = _guide());

    test('stops run from earlier section ends up to the live cut', () {
      final stops = skyStops(guide, live);
      expect(stops, hasLength(2));
      expect(stops.first.cut.s, 4);
      expect(stops.first.cut.o, isNull);
      expect(stops.first.label, 'End of Chapter 1');
      expect(identical(stops.last.cut, live) || stops.last.cut == live, isTrue);
      expect(stops.last.label, kSkyThisPage);
    });

    test('a live cut on a section start has no duplicate stop', () {
      const ReaderCut start = (
        s: 4,
        o: null,
        placedQuotes: <String>{},
        matches: true,
      );
      final stops = skyStops(guide, start);
      expect(stops, hasLength(1));
      expect(stops.single.label, kSkyThisPage);
    });

    test('moving back removes ties and nodes anchored after the stop', () {
      final stops = skyStops(guide, live);
      final now = skyGraph(cutGuide(guide, stops.last.cut));
      final back = skyGraph(cutGuide(guide, stops.first.cut));

      expect(now.edges.map((e) => e.tieKey), contains('violetta|loves|tom'));
      expect(now.edges.map((e) => e.tieKey), contains('tom|friend_of|tom-2'));
      expect(now.nodes.map((n) => n.key), contains('tom-2'));

      expect(
        back.edges.map((e) => e.tieKey),
        isNot(contains('violetta|loves|tom')),
      );
      expect(
        back.edges.map((e) => e.tieKey),
        isNot(contains('tom|friend_of|tom-2')),
      );
      expect(back.nodes.map((n) => n.key), isNot(contains('tom-2')));
      expect(
        back.edges.map((e) => e.tieKey),
        contains('lord-leverance|parent_of|violetta'),
      );
    });

    test('weights count visible ties and groups follow the registry', () {
      final graph = skyGraph(cutGuide(guide, skyStops(guide, live).last.cut));
      final weights = {for (final n in graph.nodes) n.key: n.weight};
      final ties = <String, int>{};
      for (final edge in graph.edges) {
        ties[edge.a] = (ties[edge.a] ?? 0) + 1;
        ties[edge.b] = (ties[edge.b] ?? 0) + 1;
      }
      expect(weights, ties);
      final groups = {for (final e in graph.edges) e.tieKey: e.group};
      expect(groups['lord-leverance|parent_of|violetta'], 'family');
      expect(groups['violetta|loves|tom'], 'love');
    });

    test('an unknown tie type falls in the other group', () {
      final g = StoryGuide.fromJson({
        'entities': [
          for (final k in ['a', 'b'])
            {
              'key': k,
              'name': k,
              'kind': 'character',
              'names': [
                {
                  'text': k,
                  'at': {'s': 0, 'o': 0, 'q': k},
                },
              ],
            },
        ],
        'ties': [
          {
            'key': 'a|haunts|b',
            'a': 'a',
            'type': 'haunts',
            'b': 'b',
            'at': {'s': 0, 'o': 0, 'q': 'a'},
            'quotes': [
              {'s': 0, 'o': 0, 'q': 'a'},
            ],
          },
        ],
      });
      final graph = skyGraph(
        cutGuide(g, (s: 1, o: null, placedQuotes: {}, matches: true)),
      );
      expect(graph.edges.single.group, kSkyOtherGroup);
    });
  });
}
