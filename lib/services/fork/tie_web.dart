import 'story_guide_cut.dart';
import 'story_guide_model.dart';
import 'story_guide_tie_types.dart';

/// The group of a tie type the guide's list doesn't know.
const String kTieOtherGroup = 'other';
const String kTieOtherLabel = 'Other';

/// Most names the Ties web draws around one person; more crowds the labels.
const int kTieWebMax = 12;

/// One person tied to the centre: how many visible quotes back the ties,
/// the group most of them carry, and the earliest one.
typedef TieNeighbour = ({
  GuideEntityView other,
  String group,
  int count,
  GuideAnchor first,
});

/// Who [centre] is tied to so far, most quoted first. The cut already drops
/// ties whose first quote is still ahead, so nothing here is a spoiler.
List<TieNeighbour> tieNeighbours(
  GuideView view,
  String centre, {
  int max = kTieWebMax,
}) {
  final byOther = <String, List<GuideTieView>>{};
  for (final tie in view.tiesByEntity[centre] ?? const <GuideTieView>[]) {
    byOther.putIfAbsent(tie.a == centre ? tie.b : tie.a, () => []).add(tie);
  }
  final rows = <TieNeighbour>[];
  for (final MapEntry(key: otherKey, value: ties) in byOther.entries) {
    final other = view.byKey[otherKey];
    if (other == null) continue;
    final perGroup = <String, int>{};
    GuideAnchor? first;
    var count = 0;
    for (final tie in ties) {
      final group = guideTieType(tie.tie.type)?.group ?? kTieOtherGroup;
      perGroup[group] = (perGroup[group] ?? 0) + tie.visibleQuotes.length;
      count += tie.visibleQuotes.length;
      for (final quote in tie.visibleQuotes) {
        if (first == null || quote.compareTo(first) < 0) first = quote;
      }
    }
    if (first == null) continue;
    rows.add((
      other: other,
      group: _topGroup(perGroup),
      count: count,
      first: first,
    ));
  }
  rows.sort((x, y) {
    final byCount = y.count.compareTo(x.count);
    return byCount != 0 ? byCount : x.first.compareTo(y.first);
  });
  return rows.length > max ? rows.sublist(0, max) : rows;
}

/// The most quoted group; a tie goes to the one listed first in the guide's
/// groups, so the colour never flips between runs.
String _topGroup(Map<String, int> perGroup) {
  final order = [for (final g in kGuideTieGroups) g.group, kTieOtherGroup];
  var best = kTieOtherGroup;
  var bestCount = -1;
  for (final group in order) {
    final n = perGroup[group] ?? 0;
    if (n > bestCount) {
      best = group;
      bestCount = n;
    }
  }
  return best;
}

String tieGroupLabel(String group) {
  for (final known in kGuideTieGroups) {
    if (known.group == group) return known.label;
  }
  return kTieOtherLabel;
}

/// People the web can centre on, in the order the picker shows them: who is
/// on the page, then the rest of the chapter, then the most important.
/// Only people with a visible tie; the first is the default centre.
List<GuideEntityView> tieCentres(
  GuideView view, {
  required List<GuideEntityView> onPage,
  required List<GuideEntityView> chapter,
  required List<GuideEntityView> ranked,
  int max = 20,
}) {
  final people = {
    for (final e
        in view.entitiesByTab[GuideTab.people] ?? const <GuideEntityView>[])
      e.key,
  };
  final seen = <String>{};
  final out = <GuideEntityView>[];
  for (final e in [...onPage, ...chapter, ...ranked]) {
    if (out.length >= max) break;
    if (!people.contains(e.key) || !seen.add(e.key)) continue;
    if ((view.tiesByEntity[e.key] ?? const []).isEmpty) continue;
    out.add(e);
  }
  return out;
}
