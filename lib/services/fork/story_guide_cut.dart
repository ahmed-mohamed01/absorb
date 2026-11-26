/// The story guide cut at the reader's position: nothing anchored after the
/// cut is shown, and when in doubt an item stays hidden.
library;

import 'story_guide_model.dart';

/// Where the reader is: spine index [s] and the UTF-16 offset [o] of the page
/// end in the section's raw text. A null [o] cuts at the end of the previous
/// section. [matches] says whether the section's text matches the guide's,
/// so anchors in it compare by offset; otherwise [placedQuotes] holds the
/// quotes whose every occurrence ends at or before the page end.
typedef ReaderCut = ({int s, int? o, Set<String> placedQuotes, bool matches});

/// A guide with the cut taken against it. The two only make sense together.
typedef GuideCut = ({StoryGuide guide, ReaderCut cut});

bool anchorVisible(GuideAnchor a, ReaderCut cut) {
  if (a.s < cut.s) return true;
  if (a.s > cut.s) return false;
  final pageEnd = cut.o;
  if (pageEnd == null) return false;
  return switch (a) {
    GuideSectionEnd() => false,
    GuideQuote(:final o, :final q) =>
      cut.matches ? o + q.length <= pageEnd : cut.placedQuotes.contains(q),
  };
}

/// An entity, or a join not yet merged into its entity, as far as the cut
/// shows it.
class GuideEntityView {
  const GuideEntityView({
    required this.key,
    required this.displayName,
    required this.kind,
    required this.shownNames,
    required this.latestLine,
    required this.earlierLines,
    required this.firstSeen,
  });

  final String key;

  /// The guide's name when it has been shown, else the first shown name.
  final String displayName;
  final String kind;

  /// In reading order.
  final List<GuideName> shownNames;
  final GuideLine? latestLine;

  /// Newest first.
  final List<GuideLine> earlierLines;
  final GuideAnchor firstSeen;

  GuideTab get tab => tabOf(kind);
}

class GuideTieView {
  const GuideTieView({
    required this.tie,
    required this.a,
    required this.b,
    required this.visibleQuotes,
  });

  final GuideTie tie;

  /// Keys of the shown entries at both ends, joins resolved to their entity
  /// once merged.
  final String a;
  final String b;
  final List<GuideAnchor> visibleQuotes;

  int get count => visibleQuotes.length;
}

class GuideLinkView {
  const GuideLinkView({required this.link, required this.a, required this.b});

  final GuideLink link;
  final String a;
  final String b;
}

class GuideView {
  const GuideView({
    required this.byKey,
    required this.entitiesByTab,
    required this.tiesByEntity,
    required this.linksByEntity,
    required this.summaries,
    required this.inThisSection,
    required this.newInThisSection,
    this.keyOf = const {},
  });

  final Map<String, GuideEntityView> byKey;

  /// Every tab is present; entries in reading order of their first name.
  final Map<GuideTab, List<GuideEntityView>> entitiesByTab;
  final Map<String, List<GuideTieView>> tiesByEntity;
  final Map<String, List<GuideLinkView>> linksByEntity;

  /// In reading order.
  final List<GuideLine> summaries;
  final List<GuideEntityView> inThisSection;
  final List<GuideEntityView> newInThisSection;

  /// Entity and join keys to the key of the shown entry that holds them;
  /// a join maps to its entity only once merged. Absent when not shown.
  final Map<String, String> keyOf;
}

GuideView cutGuide(StoryGuide g, ReaderCut cut) {
  bool visible(GuideAnchor a) => anchorVisible(a, cut);
  final earlyJoins = g.chronicle?.joins ?? const <String, GuideAnchor>{};

  final views = <GuideEntityView>[];
  final byKey = <String, GuideEntityView>{};
  final resolve = <String, String>{};

  void add(GuideEntityView view) {
    if (byKey.containsKey(view.key)) return;
    byKey[view.key] = view;
    views.add(view);
  }

  for (final entity in g.entities) {
    final shown = visible(entity.firstSeen);
    final merged = <GuideJoin>[];
    for (final join in entity.joins) {
      final early = earlyJoins[join.key];
      if (shown && (visible(join.at) || (early != null && visible(early)))) {
        merged.add(join);
      } else if (visible(join.firstSeen)) {
        add(
          _entityView(
            key: join.key,
            name: join.name,
            kind: entity.kind,
            names: join.names,
            sources: [(join.lines, join.profiles)],
            firstSeen: join.firstSeen,
            visible: visible,
          ),
        );
        resolve.putIfAbsent(join.key, () => join.key);
      }
    }
    if (!shown) continue;
    add(
      _entityView(
        key: entity.key,
        name: entity.name,
        kind: entity.kind,
        names: [...entity.names, for (final join in merged) ...join.names],
        sources: [
          (entity.lines, entity.profiles),
          for (final join in merged) (join.lines, join.profiles),
        ],
        firstSeen: entity.firstSeen,
        visible: visible,
      ),
    );
    resolve.putIfAbsent(entity.key, () => entity.key);
    for (final join in merged) {
      resolve.putIfAbsent(join.key, () => entity.key);
    }
  }

  _sortByFirstSeen(views);

  final inSection = <String>{
    for (final view in views)
      if (view.shownNames.any((n) => n.at.s == cut.s)) view.key,
  };

  final tiesByEntity = <String, List<GuideTieView>>{};
  for (final tie in g.ties) {
    if (!visible(tie.at)) continue;
    final a = resolve[tie.a];
    final b = resolve[tie.b];
    if (a == null || b == null || a == b) continue;
    final quotes = [
      for (final quote in tie.quotes)
        if (visible(quote)) quote,
    ];
    if (quotes.isEmpty) continue;
    final view = GuideTieView(tie: tie, a: a, b: b, visibleQuotes: quotes);
    tiesByEntity.putIfAbsent(a, () => []).add(view);
    tiesByEntity.putIfAbsent(b, () => []).add(view);
    if (quotes.any((q) => q.s == cut.s)) inSection.addAll([a, b]);
  }

  final allLinks = <String, List<GuideLinkView>>{};
  for (final link in g.links) {
    if (!visible(link.at)) continue;
    final until = link.until;
    if (until != null && visible(until)) continue;
    final a = resolve[link.a];
    final b = resolve[link.b];
    if (a == null || b == null || a == b) continue;
    final view = GuideLinkView(link: link, a: a, b: b);
    allLinks.putIfAbsent(a, () => []).add(view);
    allLinks.putIfAbsent(b, () => []).add(view);
  }
  final linksByEntity = <String, List<GuideLinkView>>{};
  for (final MapEntry(:key, :value) in allLinks.entries) {
    final shown = _topLinks(key, value, tiesByEntity[key] ?? const []);
    if (shown.isNotEmpty) linksByEntity[key] = shown;
  }

  return GuideView(
    byKey: byKey,
    entitiesByTab: {
      for (final tab in GuideTab.values)
        tab: [
          for (final view in views)
            if (view.tab == tab) view,
        ],
    },
    tiesByEntity: tiesByEntity,
    linksByEntity: linksByEntity,
    summaries: [
      for (final summary in g.summaries)
        if (visible(summary.through)) summary,
    ],
    inThisSection: [
      for (final view in views)
        if (inSection.contains(view.key)) view,
    ],
    newInThisSection: [
      for (final view in views)
        if (view.firstSeen.s == cut.s) view,
    ],
    keyOf: resolve,
  );
}

/// The most Book Knowledge links an entity page lists.
const int guideLinksPerEntity = 8;

/// [key]'s links strongest first, payload order on equal scores, without
/// entities its ties already name, at most [guideLinksPerEntity].
List<GuideLinkView> _topLinks(
  String key,
  List<GuideLinkView> links,
  List<GuideTieView> ties,
) {
  final tied = {for (final tie in ties) tie.a == key ? tie.b : tie.a};
  final kept = [
    for (final link in links)
      if (!tied.contains(link.a == key ? link.b : link.a)) link,
  ];
  final order = {for (var i = 0; i < kept.length; i++) kept[i]: i};
  kept.sort((x, y) {
    final byScore = y.link.score.compareTo(x.link.score);
    return byScore != 0 ? byScore : order[x]!.compareTo(order[y]!);
  });
  return kept.take(guideLinksPerEntity).toList();
}

typedef _LineSource = (List<GuideLine> lines, List<GuideLine> profiles);

GuideEntityView _entityView({
  required String key,
  required String name,
  required String kind,
  required List<GuideName> names,
  required List<_LineSource> sources,
  required GuideAnchor firstSeen,
  required bool Function(GuideAnchor) visible,
}) {
  final shownNames = [
    for (final n in names)
      if (visible(n.at)) n,
  ]..sort((x, y) => x.at.compareTo(y.at));

  final lines = <(GuideLine, int)>[];
  var order = 0;
  for (var i = 0; i < sources.length; i++) {
    final (plain, profiles) = sources[i];
    final shownProfiles = [
      for (final line in profiles)
        if (visible(line.through)) line,
    ];
    final chosen = shownProfiles.isNotEmpty
        ? shownProfiles
        : [
            for (final line in plain)
              if (visible(line.through)) line,
          ];
    for (final line in chosen) {
      lines.add((line, order++));
    }
  }
  lines.sort((x, y) {
    final byPlace = y.$1.through.compareTo(x.$1.through);
    return byPlace != 0 ? byPlace : x.$2.compareTo(y.$2);
  });

  final shownName = shownNames.any((n) => n.text == name);
  return GuideEntityView(
    key: key,
    displayName: shownName
        ? name
        : (shownNames.isEmpty ? '' : shownNames.first.text),
    kind: kind,
    shownNames: shownNames,
    latestLine: lines.isEmpty ? null : lines.first.$1,
    earlierLines: [for (final line in lines.skip(1)) line.$1],
    firstSeen: firstSeen,
  );
}

void _sortByFirstSeen(List<GuideEntityView> views) {
  final order = {for (var i = 0; i < views.length; i++) views[i]: i};
  views.sort((x, y) {
    final byPlace = x.firstSeen.compareTo(y.firstSeen);
    return byPlace != 0 ? byPlace : order[x]!.compareTo(order[y]!);
  });
}
