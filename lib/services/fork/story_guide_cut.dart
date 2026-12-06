/// The story guide cut at the reader's position: nothing anchored after the
/// cut is shown, and when in doubt an item stays hidden.
library;

import 'display_text.dart';
import 'profile_card.dart';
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
    required this.firstSeen,
  });

  final String key;

  /// The guide's name when it has been shown, else the first shown name.
  final String displayName;

  /// [displayName] as shown on screen, starting with a capital; matching
  /// and search keep [displayName].
  String get label => capitaliseFirst(displayName);
  final String kind;

  /// In reading order.
  final List<GuideName> shownNames;
  final GuideLine? latestLine;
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
    this.soFar,
    this.keyOf = const {},
    this.cards = GuideCards.none,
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

  /// The newest story so far line the reader is past; null before the first
  /// or when the guide has none.
  final String? soFar;

  /// Entity and join keys to the key of the shown entry that holds them;
  /// a join maps to its entity only once merged. Absent when not shown.
  final Map<String, String> keyOf;

  /// Shown entry keys to their Plus card at the cut; null without one.
  final GuideCards cards;
}

/// Plus cards cut on first ask and kept for this cut, so a recut costs
/// nothing until an entry page opens.
class GuideCards {
  const GuideCards._(this._cutCard, this._cache);

  static const none = GuideCards._(null, null);

  final ProfileCard? Function(String key)? _cutCard;
  final Map<String, ProfileCard?>? _cache;

  ProfileCard? operator [](String key) {
    final cutCard = _cutCard;
    if (cutCard == null) return null;
    return _cache!.putIfAbsent(key, () => cutCard(key));
  }
}

GuideView cutGuide(StoryGuide g, ReaderCut cut) {
  bool visible(GuideAnchor a) => anchorVisible(a, cut);
  final earlyJoins = g.chronicle?.joins ?? const <String, GuideAnchor>{};

  final views = <GuideEntityView>[];
  final byKey = <String, GuideEntityView>{};
  final resolve = <String, String>{};
  final cardSources = <String, (List<String>, GuideCard, List<GuideLine>)>{};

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
        if (join.card case final card?) {
          cardSources.putIfAbsent(
            join.key,
            () => ([join.key], card, join.lines),
          );
        }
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
    final keys = [entity.key, for (final join in merged) join.key];
    for (final (card, lines) in [
      (entity.card, entity.lines),
      for (final join in merged) (join.card, join.lines),
    ]) {
      if (card == null) continue;
      cardSources.putIfAbsent(entity.key, () => (keys, card, lines));
      break;
    }
  }

  _sortByFirstSeen(views);

  final inSection = <String>{
    for (final view in views)
      if (view.shownNames.any((n) => n.at.s == cut.s)) view.key,
  };
  // A name has one anchor, where it first shows, so someone met in an
  // earlier chapter is found here through the chronicle's spot for them in
  // this chapter, once the reader is past it.
  for (final MapEntry(:key, :value)
      in g.chronicle?.entities.entries ??
          const <MapEntry<String, ChronicleEntity>>[]) {
    final shownKey = resolve[key];
    if (shownKey == null) continue;
    if (value.timeline.any((e) => e.at.s == cut.s && visible(e.at))) {
      inSection.add(shownKey);
    }
  }

  final tiesByEntity = <String, List<GuideTieView>>{};
  // Carried guides lose cutoff anchors. An unbounded tie may have ended.
  for (final tie in g.ties) {
    if (tie.until == null && (!g.provenanceKnown || g.provenance != null)) {
      continue;
    }
    if (!visible(tie.at)) continue;
    final until = tie.until;
    if (until != null && visible(until)) continue;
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
    soFar: [
      for (final line in g.soFar)
        if (visible(line.through)) line.text,
    ].lastOrNull,
    keyOf: resolve,
    cards: _cutCards(g, views, cardSources, visible),
  );
}

GuideCards _cutCards(
  StoryGuide g,
  List<GuideEntityView> views,
  Map<String, (List<String>, GuideCard, List<GuideLine>)> sources,
  bool Function(GuideAnchor) visible,
) {
  if (sources.isEmpty) return GuideCards.none;
  // Built on the first card asked for, once per cut.
  late final byName = <String, String>{
    for (final view in views.reversed)
      for (final name in [
        view.displayName,
        ...view.shownNames.map((n) => n.text),
      ])
        name.toLowerCase(): view.key,
  };
  late final eventsByWho = () {
    final out = <String, List<int>>{};
    for (var i = 0; i < g.events.length; i++) {
      for (final who in g.events[i].who.toSet()) {
        (out[who] ??= []).add(i);
      }
    }
    return out;
  }();
  // A replacing event can name someone else; Now still needs it to drop
  // the event it replaces.
  late final replacing = [
    for (var i = 0; i < g.events.length; i++)
      if (g.events[i].replaces != null) i,
  ];
  late final kindOf = {for (final view in views) view.key: view.kind};
  return GuideCards._((key) {
    final source = sources[key];
    if (source == null || !kindOf.containsKey(key)) return null;
    final (keys, card, lines) = source;
    // Only the events naming this entry, in payload order.
    final picked = {
      for (final k in keys) ...?eventsByWho[k],
      ...replacing,
    }.toList()..sort();
    return profileCard(
      ProfileCardSource(
        keys: keys,
        card: card,
        lines: lines,
        joinLine: kindOf[key] == 'character' && !g.nonfiction,
      ),
      [for (final i in picked) g.events[i]],
      g.strands,
      visible,
      (name) {
        final found = byName[name.toLowerCase()];
        return found == null || found == key ? null : found;
      },
    );
  }, {});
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
