/// The Sky: the story guide's ties as a graph, cut at a slider stop, laid out
/// by a seeded force-directed pass that is safe to run in `compute()`.
library;

import 'dart:math' as math;

import 'story_guide_cut.dart';
import 'story_guide_model.dart';
import 'story_guide_tie_types.dart';

const int kSkyMaxNodes = 80;
const String kSkyOtherGroup = 'other';
const String kSkyOtherLabel = 'Other';
const String kSkyThisPage = 'This page';

class SkyNode {
  const SkyNode(this.key, this.weight);

  final String key;

  /// Visible tie count.
  final int weight;
}

class SkyEdge {
  const SkyEdge(this.a, this.b, this.group, {this.tieKey = ''});

  final String a;
  final String b;
  final String group;
  final String tieKey;
}

class SkyPoint {
  const SkyPoint(this.x, this.y);

  final double x;
  final double y;
}

class SkyLayout {
  const SkyLayout({
    required this.positions,
    required this.weights,
    required this.edges,
    required this.dropped,
  });

  /// In the unit square.
  final Map<String, SkyPoint> positions;
  final Map<String, int> weights;

  /// Only edges between kept nodes.
  final List<SkyEdge> edges;

  /// Nodes left out past [kSkyMaxNodes].
  final int dropped;
}

class SkyGraph {
  const SkyGraph(this.nodes, this.edges);

  final List<SkyNode> nodes;
  final List<SkyEdge> edges;
}

typedef SkyFrame = ({Map<String, String> names, SkyLayout layout});

SkyFrame layoutSkyFrame((StoryGuide, ReaderCut) input) {
  final view = cutGuide(input.$1, input.$2);
  final graph = skyGraph(view);
  final layout = layoutSky(graph.nodes, graph.edges);
  return (
    names: {
      for (final key in layout.positions.keys)
        if (view.byKey[key] case final entity?) key: entity.displayName,
    },
    layout: layout,
  );
}

/// A place the slider can rest: the end of an earlier guide section, or the
/// live cut last.
class SkyStop {
  const SkyStop(this.cut, this.label);

  final ReaderCut cut;
  final String label;
}

List<SkyStop> skyStops(StoryGuide guide, ReaderCut live) {
  final sections = [...guide.sections]..sort((x, y) => x.s.compareTo(y.s));
  final stops = <SkyStop>[];
  for (var i = 0; i < sections.length; i++) {
    final section = sections[i];
    final k = section.s + 1;
    if (k > live.s || (k == live.s && live.o == null)) continue;
    final title = section.title ?? 'section ${i + 1}';
    stops.add(
      SkyStop((
        s: k,
        o: null,
        placedQuotes: const {},
        matches: false,
      ), 'End of $title'),
    );
  }
  stops.add(SkyStop(live, kSkyThisPage));
  return stops;
}

String skyGroupOf(String tieType) =>
    guideTieType(tieType)?.group ?? kSkyOtherGroup;

SkyGraph skyGraph(GuideView view) {
  final edges = <SkyEdge>[];
  final seen = <String>{};
  for (final ties in view.tiesByEntity.values) {
    for (final tie in ties) {
      if (!seen.add(tie.tie.key)) continue;
      edges.add(
        SkyEdge(tie.a, tie.b, skyGroupOf(tie.tie.type), tieKey: tie.tie.key),
      );
    }
  }
  final weights = <String, int>{};
  for (final edge in edges) {
    weights[edge.a] = (weights[edge.a] ?? 0) + 1;
    weights[edge.b] = (weights[edge.b] ?? 0) + 1;
  }
  return SkyGraph([
    for (final entry in weights.entries) SkyNode(entry.key, entry.value),
  ], edges);
}

SkyLayout layoutSky(
  List<SkyNode> nodes,
  List<SkyEdge> edges, {
  int seed = 1,
  int iterations = 300,
}) {
  final ranked = [...nodes]
    ..sort((x, y) {
      final byWeight = y.weight.compareTo(x.weight);
      return byWeight != 0 ? byWeight : x.key.compareTo(y.key);
    });
  final kept = ranked.take(kSkyMaxNodes).toList();
  final index = {for (var i = 0; i < kept.length; i++) kept[i].key: i};
  final keptEdges =
      [
        for (final edge in edges)
          if (index.containsKey(edge.a) &&
              index.containsKey(edge.b) &&
              edge.a != edge.b)
            edge,
      ]..sort((x, y) {
        final byA = x.a.compareTo(y.a);
        if (byA != 0) return byA;
        final byB = x.b.compareTo(y.b);
        if (byB != 0) return byB;
        final byGroup = x.group.compareTo(y.group);
        return byGroup != 0 ? byGroup : x.tieKey.compareTo(y.tieKey);
      });

  final n = kept.length;
  final xs = List<double>.filled(n, 0.5);
  final ys = List<double>.filled(n, 0.5);
  for (var i = 0; i < n; i++) {
    final random = math.Random(_hash(kept[i].key) ^ seed);
    xs[i] = random.nextDouble();
    ys[i] = random.nextDouble();
  }

  if (n > 1) {
    _relax(xs, ys, [
      for (final edge in keptEdges) (index[edge.a]!, index[edge.b]!),
    ], iterations);
    _normalize(xs);
    _normalize(ys);
  } else if (n == 1) {
    xs[0] = 0.5;
    ys[0] = 0.5;
  }

  return SkyLayout(
    positions: {
      for (var i = 0; i < n; i++) kept[i].key: SkyPoint(xs[i], ys[i]),
    },
    weights: {for (final node in kept) node.key: node.weight},
    edges: keptEdges,
    dropped: ranked.length - kept.length,
  );
}

/// Fruchterman and Reingold, with a light pull to the centre so loose
/// clusters stay on screen.
void _relax(
  List<double> xs,
  List<double> ys,
  List<(int, int)> springs,
  int iterations,
) {
  final n = xs.length;
  final k = math.sqrt(1 / n);
  final dx = List<double>.filled(n, 0);
  final dy = List<double>.filled(n, 0);
  for (var step = 0; step < iterations; step++) {
    final temperature = 0.1 * (1 - step / iterations) + 0.002;
    dx.fillRange(0, n, 0);
    dy.fillRange(0, n, 0);
    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        var ex = xs[i] - xs[j];
        var ey = ys[i] - ys[j];
        var d2 = ex * ex + ey * ey;
        if (d2 < 1e-9) {
          ex = 1e-3 * (i - j);
          ey = 1e-3;
          d2 = ex * ex + ey * ey;
        }
        final f = k * k / d2;
        dx[i] += ex * f;
        dy[i] += ey * f;
        dx[j] -= ex * f;
        dy[j] -= ey * f;
      }
    }
    for (final (a, b) in springs) {
      final ex = xs[a] - xs[b];
      final ey = ys[a] - ys[b];
      final d = math.sqrt(ex * ex + ey * ey);
      final f = d / k;
      dx[a] -= ex * f;
      dy[a] -= ey * f;
      dx[b] += ex * f;
      dy[b] += ey * f;
    }
    for (var i = 0; i < n; i++) {
      dx[i] += (0.5 - xs[i]) * k * 0.5;
      dy[i] += (0.5 - ys[i]) * k * 0.5;
      final len = math.sqrt(dx[i] * dx[i] + dy[i] * dy[i]);
      if (len == 0) continue;
      final move = math.min(len, temperature);
      xs[i] += dx[i] / len * move;
      ys[i] += dy[i] / len * move;
    }
  }
}

void _normalize(List<double> values) {
  var low = values.first;
  var high = values.first;
  for (final v in values) {
    low = math.min(low, v);
    high = math.max(high, v);
  }
  final span = high - low;
  for (var i = 0; i < values.length; i++) {
    values[i] = span < 1e-9 ? 0.5 : (values[i] - low) / span;
  }
}

/// FNV-1a, so a node starts in the same place on every run and platform.
int _hash(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}
