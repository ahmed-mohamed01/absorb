/// BookOrbit Plus's entry card (`ForkStoryGuideCard`), its dated events and
/// strands. Each fact and text carries its own anchors, so the card is cut at
/// the reader's spot like the rest of the guide (see `profile_card.dart`).
library;

import 'story_guide_model.dart';

class GuideCardText {
  const GuideCardText({required this.through, required this.text, this.until});

  final GuideAnchor through;
  final String text;

  /// Where the text stops holding; null while it holds.
  final GuideAnchor? until;
}

class GuideCardFact {
  const GuideCardFact({
    required this.from,
    required this.text,
    this.until,
    this.earlier = false,
    this.strand,
  });

  final GuideAnchor from;
  final String text;
  final GuideAnchor? until;

  /// Told in a flashback: true of an earlier time, not of now.
  final bool earlier;
  final String? strand;
}

class GuideCardSection {
  const GuideCardSection({
    required this.id,
    required this.label,
    required this.facts,
    required this.versions,
    required this.isFacts,
  });

  /// `intro`, `role`, `lately` (Now), `looks`, `nature`, `skills`, `bonds`,
  /// `where`, `does`, `works` and others; unknown ids show by [label].
  final String id;
  final String label;
  final bool isFacts;
  final List<GuideCardFact> facts;
  final List<GuideCardText> versions;
}

class GuideCardStage {
  const GuideCardStage({
    required this.strand,
    required this.from,
    required this.text,
  });

  final String strand;
  final GuideAnchor from;
  final String text;
}

class GuideCard {
  const GuideCard({
    required this.brief,
    required this.sections,
    this.stages = const [],
    this.appearanceUnits = const [],
  });

  /// A brief card shows only its intro and role.
  final bool brief;
  final List<GuideCardSection> sections;
  final List<GuideCardStage> stages;

  /// The ends of the units the entry appears in, for the events under Now.
  final List<GuideAnchor> appearanceUnits;

  /// Null when [json] is not a version 1 card.
  static GuideCard? fromJson(Object? json) {
    if (json is! Map || json['v'] != 1) return null;
    final sections = _list(json['sections'], _section);
    if (sections.isEmpty) return null;
    return GuideCard(
      brief: json['tier'] == 'brief',
      sections: sections,
      stages: _list(json['stages'], _stage),
      appearanceUnits: [
        if (json['appearanceUnits'] is List)
          for (final a in json['appearanceUnits'] as List)
            GuideAnchor.fromJson(a),
      ],
    );
  }
}

class GuideEvent {
  const GuideEvent({
    required this.id,
    required this.through,
    required this.text,
    required this.who,
    this.earlier = false,
    this.replaces,
  });

  final int id;
  final GuideAnchor through;
  final String text;
  final List<String> who;
  final bool earlier;

  /// The id of an older event this one corrects.
  final int? replaces;

  static GuideEvent? fromJson(Map json) {
    final id = json['id'];
    final text = _text(json['text']);
    if (id is! int || text == null) return null;
    return GuideEvent(
      id: id,
      through: GuideAnchor.fromJson(json['through']),
      text: text,
      who: [
        if (json['who'] is List)
          for (final w in json['who'] as List)
            if (w is String) w,
      ],
      earlier: json['earlier'] == true,
      replaces: json['replaces'] is int ? json['replaces'] as int : null,
    );
  }
}

/// A thread of the story, such as a flashback era, and its name once given.
class GuideStrand {
  const GuideStrand({required this.id, this.label, this.labelFrom});

  final String id;
  final String? label;

  /// Where the name is first given; the name stays hidden before it.
  final GuideAnchor? labelFrom;

  static GuideStrand? fromJson(Map json) {
    final id = _text(json['id']);
    if (id == null) return null;
    return GuideStrand(
      id: id,
      label: _text(json['label']),
      labelFrom: json['labelFrom'] == null
          ? null
          : GuideAnchor.fromJson(json['labelFrom']),
    );
  }
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;

List<T> _list<T>(Object? json, T? Function(Map) parse) {
  if (json is! List) return const [];
  return [
    for (final item in json)
      if (item is Map)
        if (parse(item) case final parsed?) parsed,
  ];
}

GuideAnchor? _until(Object? json) =>
    json == null ? null : GuideAnchor.fromJson(json);

GuideCardSection? _section(Map json) {
  final id = _text(json['id']);
  if (id == null) return null;
  return GuideCardSection(
    id: id,
    label: json['label'] is String ? (json['label'] as String).trim() : '',
    isFacts: json['type'] == 'facts',
    facts: _list(json['facts'], (f) {
      final text = _text(f['text']);
      if (text == null) return null;
      return GuideCardFact(
        from: GuideAnchor.fromJson(f['from']),
        text: text.trim(),
        until: _until(f['until']),
        earlier: f['earlier'] == true,
        strand: _text(f['strand']),
      );
    }),
    versions: _list(json['versions'], (v) {
      final text = _text(v['text']);
      if (text == null) return null;
      return GuideCardText(
        through: GuideAnchor.fromJson(v['through']),
        text: text.trim(),
        until: _until(v['until']),
      );
    }),
  );
}

GuideCardStage? _stage(Map json) {
  final strand = _text(json['strand']);
  final text = _text(json['text']);
  if (strand == null || text == null) return null;
  return GuideCardStage(
    strand: strand,
    from: GuideAnchor.fromJson(json['from']),
    text: text.trim(),
  );
}
