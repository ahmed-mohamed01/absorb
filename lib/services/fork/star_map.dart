/// The All map on the Ties tab, laid out as BookOrbit's web Constellation
/// lays out its stars: the most important first, on a sunflower spiral, so
/// the map is the same every time and costs no physics.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'chronicle_cut.dart';
import 'guide_rank.dart';
import 'story_guide_cut.dart';

/// Stars drawn at most; more stops being readable on a phone.
const int kStarMapMax = 80;

/// Often-together lines drawn at most, strongest first.
const int kStarMapMaxLinks = 120;

/// [x] and [y] are in a unit square; the widget stretches it to its size.
typedef MapStar = ({
  GuideEntityView entity,
  GuideRank rank,
  double x,
  double y,
  double radius,
});

typedef MapEdge = ({String key, MapStar a, MapStar b, double weight});

/// Whether [e] has [key] at either end.
bool edgeTouches(MapEdge e, String key) =>
    e.a.entity.key == key || e.b.entity.key == key;

/// Heaviest edge first, by key on equal weights, so the order is stable.
int strongestFirst(MapEdge x, MapEdge y) {
  final byWeight = y.weight.compareTo(x.weight);
  return byWeight != 0 ? byWeight : x.key.compareTo(y.key);
}

typedef StarMap = ({
  List<MapStar> stars,
  Map<String, MapStar> byKey,
  List<MapEdge> ties,
  List<MapEdge> links,
});

/// BookOrbit's star sizes, in logical pixels.
double starRadius(GuideRank rank) => switch (rank) {
  GuideRank.main => 9,
  GuideRank.supporting => 5.5,
  GuideRank.mentioned => 4,
};

/// Everything the reader has met, ranked as People are, up to
/// [kStarMapMax]. Ties count their visible quotes, both directions as one
/// line; often-together links skip pairs a tie already joins.
StarMap buildStarMap(GuideCutViews views) {
  final view = views.view;
  final everyone = [
    for (final entries in view.entitiesByTab.values) ...entries,
  ];
  final ranked = rankPeople(everyone, views.chronicle, view.tiesByEntity);
  final chosen = [
    for (final (rank, rows) in ranked)
      for (final row in rows) (rank, row),
  ].take(kStarMapMax).toList();

  final golden = math.pi * (3 - math.sqrt(5));
  final stars = <MapStar>[
    for (var i = 0; i < chosen.length; i++)
      _star(chosen[i].$2, chosen[i].$1, i, chosen.length, golden),
  ];
  final byKey = {for (final star in stars) star.entity.key: star};

  final ties = <String, MapEdge>{};
  final seenTies = <String>{};
  for (final list in view.tiesByEntity.values) {
    for (final tie in list) {
      if (!seenTies.add(tie.tie.key)) continue;
      _add(ties, byKey, tie.a, tie.b, tie.visibleQuotes.length.toDouble());
    }
  }
  final links = <String, MapEdge>{};
  final seenLinks = <GuideLinkView>{};
  for (final list in view.linksByEntity.values) {
    for (final link in list) {
      if (!seenLinks.add(link)) continue;
      _add(links, byKey, link.a, link.b, link.link.score);
    }
  }
  final strongest = [
    for (final edge in links.values)
      if (!ties.containsKey(edge.key)) edge,
  ]..sort(strongestFirst);
  return (
    stars: stars,
    byKey: byKey,
    ties: ties.values.toList(),
    links: strongest.take(kStarMapMaxLinks).toList(),
  );
}

MapStar _star(
  GuideEntityView entity,
  GuideRank rank,
  int index,
  int count,
  double golden,
) {
  final angle = index * golden;
  final distance = math.sqrt(index / math.max(1, count - 1));
  return (
    entity: entity,
    rank: rank,
    x: 0.5 + math.cos(angle) * distance * 0.46,
    y: 0.5 + math.sin(angle) * distance * 0.46,
    radius: starRadius(rank),
  );
}

void _add(
  Map<String, MapEdge> edges,
  Map<String, MapStar> byKey,
  String a,
  String b,
  double weight,
) {
  final start = byKey[a];
  final end = byKey[b];
  if (start == null || end == null || a == b) return;
  final key = jsonEncode(([a, b]..sort()));
  final edge = edges[key];
  edges[key] = edge == null
      ? (key: key, a: start, b: end, weight: weight)
      : (key: key, a: edge.a, b: edge.b, weight: edge.weight + weight);
}

/// Onward ties kept per tie of the picked star.
const int kSecondTiesPerTie = 2;

/// New stars a pick may light through its ties, so a busy one does not
/// light half the map.
const int kSecondTiesMax = 8;

/// One step past the ties of [key]: for each star tied to it, that star's
/// [perTie] strongest ties to stars [key] is not already joined to, each
/// edge running from the tie's side (`a`) out to the new star (`b`).
/// Strongest first, one edge per new star, at most [max].
List<MapEdge> secondTies(
  StarMap map,
  String key, {
  int perTie = kSecondTiesPerTie,
  int max = kSecondTiesMax,
}) {
  String other(MapEdge e, String from) =>
      e.a.entity.key == from ? e.b.entity.key : e.a.entity.key;

  final direct = [
    for (final e in map.ties)
      if (edgeTouches(e, key)) other(e, key),
  ];
  if (direct.isEmpty) return const [];
  final joined = {
    key,
    for (final e in [...map.ties, ...map.links])
      if (edgeTouches(e, key)) other(e, key),
  };
  final found = <MapEdge>[];
  for (final via in direct) {
    final onward = [
      for (final e in map.ties)
        if (edgeTouches(e, via) && !joined.contains(other(e, via))) e,
    ]..sort(strongestFirst);
    for (final e in onward.take(perTie)) {
      found.add((
        key: e.key,
        a: map.byKey[via]!,
        b: map.byKey[other(e, via)]!,
        weight: e.weight,
      ));
    }
  }
  found.sort(strongestFirst);
  final seen = <String>{};
  return [
    for (final e in found)
      if (seen.add(e.b.entity.key)) e,
  ].take(max).toList();
}

/// A place on the map, in the same unit square as [MapStar].
typedef MapPoint = ({double x, double y});

/// How far apart, in the unit square, a picked web's stars are pushed.
const double kSpreadGap = 0.11;

const double _kSpreadEdge = 0.03;

/// How far from a picked star, in the unit square, its ties fan out.
const double kFanRadius = 0.28;

// Stars one tie further sit this much beyond the tie they come through,
// a little apart from each other.
const double _kFanStep = 0.16;
const double _kFanSpread = 0.35;

/// Where the stars in [lit] go while [centre] is picked. Its ties fan out
/// evenly on a ring [kFanRadius] around it, in the order they already lie
/// around it; a star one tie further ([via] maps it to the tie it comes
/// through) sits beyond that tie. Then any two closer than [gap] are pushed
/// apart. [centre] stays where it is; stars not in [lit] are not moved.
/// The same pick always spreads the same way.
Map<String, MapPoint> spreadWeb(
  StarMap map,
  String centre,
  Set<String> lit, {
  Map<String, String> via = const {},
  double gap = kSpreadGap,
}) {
  final keys = [
    for (final star in map.stars)
      if (lit.contains(star.entity.key)) star.entity.key,
  ];
  double clamp(double v) => v.clamp(_kSpreadEdge, 1 - _kSpreadEdge);
  final home = map.byKey[centre];
  final place = <String, MapPoint>{};
  if (home != null) {
    double angleOf(String k) {
      final s = map.byKey[k]!;
      return math.atan2(s.y - home.y, s.x - home.x);
    }

    final ties = [
      for (final k in keys)
        if (k != centre && !via.containsKey(k)) k,
    ]..sort((a, b) => angleOf(a).compareTo(angleOf(b)));
    final angle = <String, double>{};
    for (var i = 0; i < ties.length; i++) {
      final a = angleOf(ties.first) + 2 * math.pi * i / ties.length;
      angle[ties[i]] = a;
      place[ties[i]] = (
        x: clamp(home.x + kFanRadius * math.cos(a)),
        y: clamp(home.y + kFanRadius * math.sin(a)),
      );
    }
    final onward = <String, List<String>>{};
    for (final k in keys) {
      final through = via[k];
      if (through != null && angle.containsKey(through)) {
        onward.putIfAbsent(through, () => []).add(k);
      }
    }
    for (final MapEntry(key: through, value: outer) in onward.entries) {
      for (var i = 0; i < outer.length; i++) {
        final a = angle[through]! + (i - (outer.length - 1) / 2) * _kFanSpread;
        const r = kFanRadius + _kFanStep;
        place[outer[i]] = (
          x: clamp(home.x + r * math.cos(a)),
          y: clamp(home.y + r * math.sin(a)),
        );
      }
    }
  }
  final xs = [for (final k in keys) place[k]?.x ?? map.byKey[k]!.x];
  final ys = [for (final k in keys) place[k]?.y ?? map.byKey[k]!.y];
  for (var round = 0; round < 80; round++) {
    var moved = false;
    for (var i = 0; i < keys.length; i++) {
      for (var j = i + 1; j < keys.length; j++) {
        var dx = xs[j] - xs[i];
        var dy = ys[j] - ys[i];
        var d = math.sqrt(dx * dx + dy * dy);
        if (d >= gap) continue;
        moved = true;
        if (d < 1e-6) {
          // On top of each other: part them along a fixed angle per pair.
          final angle = (i * 7 + j * 13) * 0.7;
          dx = math.cos(angle);
          dy = math.sin(angle);
          d = 0;
        } else {
          dx /= d;
          dy /= d;
        }
        final push = gap - d;
        final iFixed = keys[i] == centre;
        final jFixed = keys[j] == centre;
        final si = iFixed ? 0.0 : (jFixed ? 1.0 : 0.5);
        final sj = jFixed ? 0.0 : (iFixed ? 1.0 : 0.5);
        xs[i] = clamp(xs[i] - dx * push * si);
        ys[i] = clamp(ys[i] - dy * push * si);
        xs[j] = clamp(xs[j] + dx * push * sj);
        ys[j] = clamp(ys[j] + dy * push * sj);
      }
    }
    if (!moved) break;
  }
  return {
    for (var i = 0; i < keys.length; i++)
      keys[i]: keys[i] == centre
          ? (x: map.byKey[centre]!.x, y: map.byKey[centre]!.y)
          : (x: xs[i], y: ys[i]),
  };
}
