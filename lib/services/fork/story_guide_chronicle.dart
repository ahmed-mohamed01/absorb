part of 'story_guide_model.dart';

/// Book Knowledge's per-entity pages (contract v1): intros, a timeline by
/// chapter unit and ability snapshots. A malformed entry is skipped on its
/// own; a wrong version or basis drops the whole chronicle.
class GuideChronicle {
  const GuideChronicle({
    required this.entities,
    required this.pairs,
    required this.joins,
    this.covers,
  });

  /// By entity or join key.
  final Map<String, ChronicleEntity> entities;

  /// By the two keys in key order, joined by "|".
  final Map<String, List<GuideLine>> pairs;

  /// By join key: where the join becomes visible, if earlier than its own.
  final Map<String, GuideAnchor> joins;

  /// The last unit the chronicle was written through; null covers the whole
  /// book.
  final GuideAnchor? covers;

  static GuideChronicle? fromJson(Object? json, {required String builtAt}) {
    if (json is! Map || json['version'] != 1) return null;
    final basis = json['basis'];
    if (builtAt.isEmpty || basis != builtAt) return null;
    return GuideChronicle(
      entities: _byKey(json['entities'], _chronicleEntity),
      pairs: _byKey(json['pairs'], (value) {
        final lines = _list(value, _line);
        return lines.isEmpty ? null : lines;
      }),
      joins: _byKey(json['joins'], (value) {
        final at = GuideAnchor.fromJson(value);
        return identical(at, guideNever) ? null : at;
      }),
      covers: _required(json['covers']),
    );
  }
}

class ChronicleEntity {
  const ChronicleEntity({
    required this.about,
    this.now = const [],
    required this.timeline,
    required this.abilities,
  });

  final List<GuideLine> about;

  /// Short lines on what has changed for the entity, never who it is.
  final List<GuideLine> now;

  /// One entry per chapter unit the entity comes up in, reading order.
  final List<ChronicleEntry> timeline;

  /// Empty when there is no abilities card.
  final List<AbilitiesSnapshot> abilities;
}

class ChronicleEntry {
  const ChronicleEntry({
    required this.through,
    required this.chapter,
    required this.note,
    required this.at,
  });

  /// The unit's end; the entry is hidden until the reader passes it.
  final GuideAnchor through;

  /// Null means the section title of [through].
  final String? chapter;

  /// Null means "No significant changes".
  final String? note;

  /// Jump target.
  final GuideAnchor at;
}

class AbilitiesSnapshot {
  const AbilitiesSnapshot({required this.through, required this.items});

  final GuideAnchor through;

  /// The full list as of [through], not a diff.
  final List<AbilityItem> items;
}

class AbilityItem {
  const AbilityItem({
    required this.group,
    required this.name,
    required this.detail,
    required this.since,
  });

  /// One of [abilityGroups]; unknown groups read as "other".
  final String group;
  final String name;
  final String? detail;

  /// Where it was first stated.
  final GuideAnchor since;
}

const abilityGroups = {
  'path',
  'class',
  'level',
  'spell',
  'skill',
  'trait',
  'stat',
  'gear',
  'other',
};

Map<String, T> _byKey<T>(Object? json, T? Function(Object? value) parse) {
  if (json is! Map) return const {};
  final out = <String, T>{};
  for (final entry in json.entries) {
    final key = entry.key;
    if (key is! String || key.isEmpty) continue;
    final parsed = parse(entry.value);
    if (parsed != null) out[key] = parsed;
  }
  return out;
}

/// A required anchor, or null when it is missing or malformed.
GuideAnchor? _required(Object? json) {
  final anchor = GuideAnchor.fromJson(json);
  return identical(anchor, guideNever) ? null : anchor;
}

ChronicleEntity? _chronicleEntity(Object? json) {
  if (json is! Map) return null;
  return ChronicleEntity(
    about: _list(json['about'], _line),
    now: _list(json['now'], _line),
    timeline: _list(json['timeline'], _chronicleEntry),
    abilities: _list(json['abilities'], _abilitiesSnapshot),
  );
}

ChronicleEntry? _chronicleEntry(Map json) {
  final through = _required(json['through']);
  final at = _required(json['at']);
  if (through == null || at == null) return null;
  return ChronicleEntry(
    through: through,
    chapter: _string(json['chapter']),
    note: _string(json['note']),
    at: at,
  );
}

AbilitiesSnapshot? _abilitiesSnapshot(Map json) {
  final through = _required(json['through']);
  if (through == null) return null;
  return AbilitiesSnapshot(
    through: through,
    items: _list(json['items'], _abilityItem),
  );
}

AbilityItem? _abilityItem(Map json) {
  final name = _string(json['name']);
  final since = _required(json['since']);
  if (name == null || since == null) return null;
  final group = json['group'];
  return AbilityItem(
    group: abilityGroups.contains(group) ? group as String : 'other',
    name: name,
    detail: _string(json['detail']),
    since: since,
  );
}
