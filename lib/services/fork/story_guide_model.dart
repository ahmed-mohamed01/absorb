/// BookOrbit's story guide payload, format 1 (`StoryGuidePayloadV1`), plus
/// Book Knowledge's optional `links` and `chronicle`. Unknown fields are
/// ignored; a malformed anchor parses as one that is never visible.
library;

import 'story_guide_card.dart';

export 'story_guide_card.dart';

part 'story_guide_chronicle.dart';

/// A place in the book: spine index [s] and either a quote or the section end.
sealed class GuideAnchor {
  const GuideAnchor();

  int get s;

  /// Reading order: quotes by offset, a section's end after all its quotes.
  int compareTo(GuideAnchor other) {
    if (s != other.s) return s.compareTo(other.s);
    return _rank.compareTo(other._rank);
  }

  int get _rank => switch (this) {
    GuideQuote(:final o) => o,
    GuideSectionEnd() => _sectionEndRank,
  };

  static GuideAnchor fromJson(Object? json) {
    if (json is! Map) return guideNever;
    final s = json['s'];
    if (s is! int || s < 0) return guideNever;
    if (json['end'] == true) return GuideSectionEnd(s);
    final o = json['o'];
    final q = json['q'];
    if (o is! int || o < 0 || q is! String || q.isEmpty) return guideNever;
    return GuideQuote(s, o, q);
  }
}

final class GuideQuote extends GuideAnchor {
  const GuideQuote(this.s, this.o, this.q);

  @override
  final int s;

  /// The UTF-16 offset in the server's raw section text, a hint only.
  final int o;

  final String q;
}

final class GuideSectionEnd extends GuideAnchor {
  const GuideSectionEnd(this.s);

  @override
  final int s;
}

const int _sectionEndRank = 0x7fffffffffff;

/// Stands in for an anchor that could not be read, so its item stays hidden.
const GuideAnchor guideNever = GuideSectionEnd(0x7fffffffffff);

class GuideName {
  const GuideName(this.text, this.at);

  final String text;
  final GuideAnchor at;
}

class GuideLine {
  const GuideLine({required this.through, required this.text});

  final GuideAnchor through;
  final String text;
}

class GuideJoin {
  GuideJoin({
    required this.key,
    required this.name,
    required this.names,
    required this.lines,
    required this.profiles,
    required this.at,
    this.card,
  });

  final String key;
  final String name;
  final List<GuideName> names;
  final List<GuideLine> lines;
  final List<GuideLine> profiles;

  /// From here on the join is part of its entity.
  final GuideAnchor at;

  /// Plus's entry card; null for other builds.
  final GuideCard? card;

  late final GuideAnchor firstSeen = _earliest(names);
}

class GuideEntity {
  GuideEntity({
    required this.key,
    required this.name,
    required this.kind,
    required this.names,
    required this.joins,
    required this.lines,
    required this.profiles,
    this.card,
  });

  final String key;
  final String name;
  final String kind;
  final List<GuideName> names;
  final List<GuideJoin> joins;
  final List<GuideLine> lines;

  /// Empty for guides built before profiles.
  final List<GuideLine> profiles;

  /// Plus's entry card; null for other builds.
  final GuideCard? card;

  late final GuideAnchor firstSeen = _earliest(names);
}

GuideAnchor _earliest(List<GuideName> names) {
  var first = guideNever;
  for (final name in names) {
    if (name.at.compareTo(first) < 0) first = name.at;
  }
  return first;
}

class GuideTie {
  const GuideTie({
    required this.key,
    required this.a,
    required this.type,
    required this.b,
    required this.label,
    required this.at,
    required this.quotes,
    this.until,
  });

  final String key;

  /// Entity or join keys.
  final String a;
  final String type;
  final String b;

  /// English fallback, read as "a <label> b".
  final String label;
  final GuideAnchor at;

  /// The first few quotes in reading order.
  final List<GuideAnchor> quotes;

  /// Where the tie stops holding (a new employer, a move); null when it
  /// holds to the end.
  final GuideAnchor? until;
}

class GuideSection {
  const GuideSection({
    required this.s,
    required this.title,
    required this.chars,
    required this.h,
  });

  final int s;
  final String? title;
  final int chars;
  final String h;
}

/// An untyped connection from Book Knowledge (co-occurrence and dialogue).
class GuideLink {
  const GuideLink({
    required this.a,
    required this.b,
    required this.score,
    required this.at,
    this.until,
  });

  final String a;
  final String b;
  final double score;
  final GuideAnchor at;

  /// Where the link stops holding; null when it holds to the end.
  final GuideAnchor? until;
}

class StoryGuide {
  StoryGuide({
    required this.entities,
    required this.ties,
    required this.summaries,
    required this.sections,
    required this.links,
    this.soFar = const [],
    this.builtAt = '',
    this.chronicle,
    this.events = const [],
    this.strands = const [],
    this.nonfiction = false,
    this.provenance,
    this.provenanceKnown = false,
  });

  factory StoryGuide.fromJson(Map<String, dynamic> json) {
    final builtAt = _string(json['builtAt']) ?? '';
    return StoryGuide(
      entities: _list(json['entities'], _entity),
      ties: _list(json['ties'], _tie),
      summaries: _list(json['summaries'], _line),
      sections: _list(json['sections'], _section),
      links: _list(json['links'], _link),
      soFar: _list(json['soFar'], _line),
      builtAt: builtAt,
      chronicle: GuideChronicle.fromJson(json['chronicle'], builtAt: builtAt),
      events: _list(json['events'], GuideEvent.fromJson),
      strands: _list(json['strands'], GuideStrand.fromJson),
      nonfiction: json['mode'] == 'nonfiction',
    );
  }

  final List<GuideEntity> entities;
  final List<GuideTie> ties;
  final List<GuideLine> summaries;
  final List<GuideSection> sections;
  final List<GuideLink> links;

  /// The story up to each line's end in a sentence or two, in reading order.
  /// Builds before the field existed have none.
  final List<GuideLine> soFar;
  final String builtAt;

  /// Absent, or made for another build of the guide.
  final GuideChronicle? chronicle;

  /// Plus's dated story events, for the events under an entry's Now.
  final List<GuideEvent> events;
  final List<GuideStrand> strands;
  final bool nonfiction;
  final String? provenance;
  final bool provenanceKnown;

  StoryGuide withProvenance(String? value) {
    if (provenanceKnown && value == provenance) return this;
    return StoryGuide(
      entities: entities,
      ties: ties,
      summaries: summaries,
      sections: sections,
      links: links,
      soFar: soFar,
      builtAt: builtAt,
      chronicle: chronicle,
      events: events,
      strands: strands,
      nonfiction: nonfiction,
      provenance: value,
      provenanceKnown: true,
    );
  }

  late final Map<int, GuideSection> _sectionsByS = {
    for (final section in sections) section.s: section,
  };

  GuideSection? section(int s) => _sectionsByS[s];
}

enum GuideTab { people, places, terms }

GuideTab tabOf(String kind) => switch (kind) {
  'character' => GuideTab.people,
  'place' => GuideTab.places,
  _ => GuideTab.terms,
};

List<T> _list<T>(Object? json, T? Function(Map) parse) {
  if (json is! List) return const [];
  final out = <T>[];
  for (final item in json) {
    if (item is! Map) continue;
    final parsed = parse(item);
    if (parsed != null) out.add(parsed);
  }
  return out;
}

String? _string(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

GuideName? _name(Map json) {
  final text = _string(json['text']);
  if (text == null) return null;
  return GuideName(text, GuideAnchor.fromJson(json['at']));
}

GuideLine? _line(Map json) {
  final text = _string(json['text']);
  if (text == null) return null;
  return GuideLine(through: GuideAnchor.fromJson(json['through']), text: text);
}

GuideJoin? _join(Map json) {
  final key = _string(json['key']);
  if (key == null) return null;
  return GuideJoin(
    key: key,
    name: _string(json['name']) ?? key,
    names: _list(json['names'], _name),
    lines: _list(json['lines'], _line),
    profiles: _list(json['profiles'], _line),
    at: GuideAnchor.fromJson(json['at']),
    card: GuideCard.fromJson(json['card']),
  );
}

GuideEntity? _entity(Map json) {
  final key = _string(json['key']);
  if (key == null) return null;
  return GuideEntity(
    key: key,
    name: _string(json['name']) ?? key,
    kind: _string(json['kind']) ?? '',
    names: _list(json['names'], _name),
    joins: _list(json['joins'], _join),
    lines: _list(json['lines'], _line),
    profiles: _list(json['profiles'], _line),
    card: GuideCard.fromJson(json['card']),
  );
}

GuideTie? _tie(Map json) {
  final key = _string(json['key']);
  final a = _string(json['a']);
  final b = _string(json['b']);
  final type = _string(json['type']);
  if (key == null || a == null || b == null || type == null) return null;
  return GuideTie(
    key: key,
    a: a,
    type: type,
    b: b,
    label: _string(json['label']) ?? type.replaceAll('_', ' '),
    at: GuideAnchor.fromJson(json['at']),
    quotes: [
      if (json['quotes'] is List)
        for (final q in json['quotes'] as List) GuideAnchor.fromJson(q),
    ],
    until: json['until'] == null ? null : GuideAnchor.fromJson(json['until']),
  );
}

GuideSection? _section(Map json) {
  final s = json['s'];
  final chars = json['chars'];
  final h = json['h'];
  if (s is! int || chars is! int || h is! String) return null;
  return GuideSection(s: s, title: _string(json['title']), chars: chars, h: h);
}

GuideLink? _link(Map json) {
  final a = _string(json['a']);
  final b = _string(json['b']);
  if (a == null || b == null) return null;
  final score = json['score'];
  return GuideLink(
    a: a,
    b: b,
    score: score is num ? score.toDouble() : 0,
    at: GuideAnchor.fromJson(json['at']),
    until: json['until'] == null ? null : GuideAnchor.fromJson(json['until']),
  );
}
