/// Constellations' People ranking from the timeline visible at the cut.
library;

import 'chronicle_cut.dart';
import 'story_guide_cut.dart';

enum GuideRank { main, supporting, mentioned }

const kMainShareOfUnits = 0.25;
const kMentionedMaxEntries = 1;

/// The distinct timeline rows any entity shows at the cut, counted as
/// [_weight] counts them.
int _visibleUnits(Map<String, ChronicleView> chronicle) => {
  for (final view in chronicle.values)
    for (final entry in view.timeline) chronicleRowKey(entry),
}.length;

int _weight(Map<String, ChronicleView> chronicle, GuideEntityView e) =>
    chronicle[e.key]?.timeline.map(chronicleRowKey).toSet().length ?? 0;

int _tieCount(Map<String, List<GuideTieView>> ties, GuideEntityView e) =>
    ties[e.key]?.length ?? 0;

/// Heaviest first, then most ties and earliest visible names.
List<GuideEntityView> orderByWeight(
  List<GuideEntityView> entries,
  Map<String, ChronicleView> chronicle,
  Map<String, List<GuideTieView>> ties,
) {
  final order = {for (var i = 0; i < entries.length; i++) entries[i]: i};
  final weights = {
    for (final entry in entries) entry: _weight(chronicle, entry),
  };
  return [...entries]..sort((x, y) {
    final byWeight = weights[y]!.compareTo(weights[x]!);
    if (byWeight != 0) return byWeight;
    final byTies = _tieCount(ties, y).compareTo(_tieCount(ties, x));
    if (byTies != 0) return byTies;
    final firstX = x.shownNames.firstOrNull?.at ?? x.firstSeen;
    final firstY = y.shownNames.firstOrNull?.at ?? y.firstSeen;
    final byName = firstX.compareTo(firstY);
    return byName != 0 ? byName : order[x]!.compareTo(order[y]!);
  });
}

/// The non-empty groups in rank order, each ordered by visible activity.
List<(GuideRank, List<GuideEntityView>)> rankPeople(
  List<GuideEntityView> people,
  Map<String, ChronicleView> chronicle,
  Map<String, List<GuideTieView>> ties,
) {
  final units = _visibleUnits(chronicle);
  final groups = {for (final r in GuideRank.values) r: <GuideEntityView>[]};
  for (final person in people) {
    final weight = _weight(chronicle, person);
    final rank = units == 0
        ? GuideRank.supporting
        : weight >= units * kMainShareOfUnits && weight > kMentionedMaxEntries
        ? GuideRank.main
        : weight <= kMentionedMaxEntries
        ? GuideRank.mentioned
        : GuideRank.supporting;
    groups[rank]!.add(person);
  }
  return [
    for (final rank in GuideRank.values)
      if (groups[rank]!.isNotEmpty)
        (rank, orderByWeight(groups[rank]!, chronicle, ties)),
  ];
}
