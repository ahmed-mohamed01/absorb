/// An entry's Plus card cut at the reader's spot, ported from BookOrbit's
/// `story-guide-card.ts` so both show the same facts: the opening and role,
/// the fact sections, Now, then any other texts.
library;

import 'story_guide_model.dart';

typedef GuideVisible = bool Function(GuideAnchor anchor);

/// Facts a section shows before "Show all".
const int profileShownFacts = 6;
const int _nowUnits = 4;
const int _nowEventCount = 3;

/// A colon this far in ends the name of a named fact; later colons sit
/// inside the sentence.
const int _nameLimit = 60;
const _listSections = {'looks', 'nature'};

enum ProfileStyle {
  /// Plain point-form lines (Appearance, Personality).
  list,

  /// Named rows that may link to an entry (Bonds, Location).
  rows,

  /// The abilities status box: one line each, tap for detail.
  status,
}

class ProfileFact {
  const ProfileFact({
    required this.name,
    required this.detail,
    required this.s,
    this.stage,
    this.link,
    this.at,
  });

  /// The text before the colon, when the fact names something.
  final String? name;
  final String detail;
  final int s;

  /// The strand's stage label for a flashback fact.
  final String? stage;

  /// The entry [name] (or a row's whole text) names, other than this one.
  final String? link;

  /// Where the book states the fact, for a peek there.
  final GuideAnchor? at;
}

class ProfileSection {
  const ProfileSection({
    required this.id,
    required this.label,
    required this.style,
    required this.facts,
  });

  final String id;
  final String label;
  final ProfileStyle style;

  /// Facts still true at the cut, newest first; ended ones drop out.
  final List<ProfileFact> facts;
}

typedef ProfileText = ({String id, String label, String text, int s});

class ProfileNow {
  const ProfileNow({
    required this.text,
    required this.s,
    required this.events,
    required this.more,
  });

  final String? text;
  final int s;
  final List<({int id, String text, int s})> events;

  /// Matching recent events left for the timeline.
  final int more;
}

class ProfileCard {
  const ProfileCard({
    required this.brief,
    required this.intro,
    required this.role,
    required this.sections,
    required this.now,
    required this.texts,
    this.hasIntro = false,
  });

  final bool brief;
  final ({String text, int s})? intro;

  /// The card has an intro section, so its [intro] (null once every
  /// version has ended) stands in for the entity's own lines, which the
  /// server holds back for it.
  final bool hasIntro;
  final String? role;
  final List<ProfileSection> sections;
  final ProfileNow? now;
  final List<ProfileText> texts;
}

class ProfileCardSource {
  const ProfileCardSource({
    required this.keys,
    required this.card,
    required this.lines,
    required this.joinLine,
  });

  /// The entry's key and the keys of the joins merged into it at the cut.
  final List<String> keys;
  final GuideCard card;
  final List<GuideLine> lines;

  /// Full fiction characters open with their newest line before the intro.
  final bool joinLine;
}

({String? name, String detail}) splitFactName(String text) {
  final colon = text.indexOf(':');
  if (colon <= 0 || colon > _nameLimit)
    return (name: null, detail: text.trim());
  return (
    name: text.substring(0, colon).trim(),
    detail: text.substring(colon + 1).trim(),
  );
}

const _kAbilities = 'Abilities';

/// The chronicle's group order; Level is left out, as levels are not shown.
const _abilityOrder = [
  'path',
  'class',
  'spell',
  'skill',
  'trait',
  'stat',
  'gear',
  'other',
];

/// A chronicle's abilities snapshot (older guides, or a Plus card without
/// Abilities) as the same plain status box the card's Abilities use.
ProfileSection abilitiesSection(AbilitiesSnapshot snapshot) {
  final byGroup = <String, List<AbilityItem>>{};
  for (final item in snapshot.items) {
    final group = _abilityOrder.contains(item.group) || item.group == 'level'
        ? item.group
        : 'other';
    byGroup.putIfAbsent(group, () => []).add(item);
  }
  return ProfileSection(
    id: 'skills',
    label: _kAbilities,
    style: ProfileStyle.status,
    facts: [
      for (final group in _abilityOrder)
        for (final item in byGroup[group] ?? const <AbilityItem>[])
          switch (item.detail) {
            final detail? when detail.isNotEmpty => ProfileFact(
              name: item.name,
              detail: detail,
              s: item.since.s,
              at: item.since,
            ),
            _ => ProfileFact(
              name: null,
              detail: item.name,
              s: item.since.s,
              at: item.since,
            ),
          },
    ],
  );
}

bool _sameAnchor(GuideAnchor a, GuideAnchor b) => switch ((a, b)) {
  (GuideQuote x, GuideQuote y) => x.s == y.s && x.o == y.o && x.q == y.q,
  (GuideSectionEnd x, GuideSectionEnd y) => x.s == y.s,
  _ => false,
};

GuideCardText? _newest(List<GuideCardText> items, GuideVisible visible) {
  GuideCardText? found;
  for (final item in items) {
    if (!visible(item.through)) continue;
    if (found == null || item.through.compareTo(found.through) >= 0) {
      found = item;
    }
  }
  return found;
}

/// With [fallBack], an ended version gives way to the newest earlier one
/// still open, as BookOrbit's `newestText` does.
({String text, int s})? _newestText(
  List<GuideCardText> versions,
  GuideVisible visible, {
  bool fallBack = false,
}) {
  bool open(GuideCardText version) {
    final until = version.until;
    return until == null || !visible(until);
  }

  final version = _newest(
    fallBack ? versions.where(open).toList() : versions,
    visible,
  );
  if (version == null || !open(version)) return null;
  return (text: version.text, s: version.through.s);
}

ProfileStyle _style(GuideCardSection section) {
  if (section.id == 'skills') return ProfileStyle.status;
  return _listSections.contains(section.id)
      ? ProfileStyle.list
      : ProfileStyle.rows;
}

/// The card's own stage label for [strand], else the guide's strand name
/// once it has been given.
String? _stageLabel(
  GuideCard card,
  List<GuideStrand> strands,
  String? strand,
  GuideVisible visible,
) {
  if (strand == null) return null;
  final stage = _newest([
    for (final stage in card.stages)
      if (stage.strand == strand)
        GuideCardText(through: stage.from, text: stage.text),
  ], visible);
  if (stage != null) return stage.text;
  for (final s in strands) {
    if (s.id != strand) continue;
    final from = s.labelFrom;
    if (s.label != null && (from == null || visible(from))) return s.label;
  }
  return null;
}

List<ProfileFact> _facts(
  GuideCardSection section,
  GuideCard card,
  List<GuideStrand> strands,
  GuideVisible visible,
  String? Function(String name) linkOf,
) {
  final style = _style(section);
  final current = <(GuideCardFact, ProfileFact)>[];
  for (final fact in section.facts) {
    if (!visible(fact.from)) continue;
    final until = fact.until;
    if (until != null && visible(until)) continue;
    final (:name, :detail) = splitFactName(fact.text);
    final linkName = name ?? (style == ProfileStyle.rows ? detail : null);
    current.add((
      fact,
      ProfileFact(
        name: name,
        detail: detail,
        s: fact.from.s,
        stage: fact.earlier
            ? _stageLabel(card, strands, fact.strand, visible)
            : null,
        link: linkName == null ? null : linkOf(linkName),
        at: fact.from,
      ),
    ));
  }
  _stableSort(current, (a, b) => b.$1.from.compareTo(a.$1.from));
  return [for (final (_, view) in current) view];
}

({List<({int id, String text, int s})> events, int more}) _nowEvents(
  ProfileCardSource source,
  List<GuideEvent> events,
  GuideVisible visible,
) {
  final units = [
    for (final unit in source.card.appearanceUnits)
      if (visible(unit)) unit,
  ];
  _stableSort(units, (a, b) => a.compareTo(b));
  final recent = units.length > _nowUnits
      ? units.sublist(units.length - _nowUnits)
      : units;
  if (recent.isEmpty) return (events: const [], more: 0);
  final keys = source.keys.toSet();
  final shown = [
    for (final event in events)
      if (visible(event.through)) event,
  ];
  final replaced = {
    for (final event in shown)
      if (event.replaces != null) event.replaces!,
  };
  final matches = [
    for (final event in shown)
      if (!replaced.contains(event.id) &&
          !event.earlier &&
          event.who.any(keys.contains) &&
          recent.any((unit) => _sameAnchor(unit, event.through)))
        event,
  ];
  int newestFirst(GuideEvent a, GuideEvent b) {
    final byPlace = b.through.compareTo(a.through);
    return byPlace != 0 ? byPlace : b.id.compareTo(a.id);
  }

  _stableSort(matches, newestFirst);
  final picked = matches.take(_nowEventCount).toList();
  _stableSort(picked, (a, b) => newestFirst(b, a));
  return (
    events: [for (final e in picked) (id: e.id, text: e.text, s: e.through.s)],
    more: matches.length - picked.length,
  );
}

/// [source]'s card at the cut [visible] describes; null when nothing on it
/// is visible yet.
ProfileCard? profileCard(
  ProfileCardSource source,
  List<GuideEvent> events,
  List<GuideStrand> strands,
  GuideVisible visible,
  String? Function(String name) linkOf,
) {
  final card = source.card;
  final brief = card.brief;
  final hasIntro = card.sections.any((s) => s.id == 'intro');
  ({String text, int s})? intro;
  String? role;
  ({String text, int s})? nowText;
  final sections = <ProfileSection>[];
  final texts = <ProfileText>[];
  for (final section in card.sections) {
    if (section.id == 'intro') {
      intro = _newestText(section.versions, visible, fallBack: true);
    } else if (section.id == 'role') {
      role = _newestText(section.versions, visible)?.text;
    } else if (brief) {
      continue;
    } else if (section.isFacts) {
      final facts = _facts(section, card, strands, visible, linkOf);
      if (facts.isNotEmpty) {
        sections.add(
          ProfileSection(
            id: section.id,
            label: section.label,
            style: _style(section),
            facts: facts,
          ),
        );
      }
    } else if (section.id == 'lately') {
      nowText = _newestText(section.versions, visible);
    } else if (_newestText(section.versions, visible) case final text?) {
      texts.add((
        id: section.id,
        label: section.label,
        text: text.text,
        s: text.s,
      ));
    }
  }
  if (source.joinLine && !brief) {
    GuideLine? line;
    for (final l in source.lines) {
      if (!visible(l.through)) continue;
      if (line == null || l.through.compareTo(line.through) >= 0) line = l;
    }
    if (line != null) {
      final opening = intro;
      intro = opening == null
          ? (text: line.text, s: line.through.s)
          : (
              text: '${line.text} ${opening.text}',
              s: opening.s > line.through.s ? opening.s : line.through.s,
            );
    }
  }
  ProfileNow? now;
  if (!brief) {
    final recent = _nowEvents(source, events, visible);
    if (nowText != null || recent.events.isNotEmpty) {
      now = ProfileNow(
        text: nowText?.text,
        s:
            nowText?.s ??
            recent.events.map((e) => e.s).reduce((a, b) => a > b ? a : b),
        events: recent.events,
        more: recent.more,
      );
    }
  }
  if (!hasIntro &&
      intro == null &&
      role == null &&
      sections.isEmpty &&
      now == null &&
      texts.isEmpty) {
    return null;
  }
  return ProfileCard(
    brief: brief,
    intro: intro,
    role: role,
    sections: sections,
    now: now,
    texts: texts,
    hasIntro: hasIntro,
  );
}

/// [List.sort] is not stable; ties keep payload order, as in BookOrbit.
void _stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  final order = {for (var i = 0; i < list.length; i++) list[i]: i};
  list.sort((a, b) {
    final c = compare(a, b);
    return c != 0 ? c : order[a]!.compareTo(order[b]!);
  });
}
