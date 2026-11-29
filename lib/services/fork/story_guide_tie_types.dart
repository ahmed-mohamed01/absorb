/// A copy of BookOrbit's tie registry (`packages/types/src/story-guide-ties.ts`,
/// mirrored in `server/src/modules/story-guides/test-fixtures/tie-types.json`).
/// A type missing here is shown by the tie's own `label`.
library;

class GuideTieGroup {
  const GuideTieGroup(this.group, this.label);

  final String group;
  final String label;
}

class GuideTieType {
  const GuideTieType(
    this.type,
    this.group,
    this.label, {
    this.symmetric = false,
    this.reverse,
  });

  final String type;
  final String group;
  final String label;

  /// "a <type> b" says the same as "b <type> a".
  final bool symmetric;

  /// The tie read from its target: "b <reverse> a" for "a <type> b". Fork
  /// only, not in BookOrbit's registry. Null for symmetric types.
  final String? reverse;
}

/// Where a tie is shown, in this order.
const List<GuideTieGroup> kGuideTieGroups = [
  GuideTieGroup('family', 'Family'),
  GuideTieGroup('love', 'Love'),
  GuideTieGroup('bonds', 'Bonds'),
  GuideTieGroup('friends-and-enemies', 'Friends and enemies'),
  GuideTieGroup('work-and-study', 'Work and study'),
  GuideTieGroup('belongs-to', 'Belongs to'),
  GuideTieGroup('owns', 'Owns'),
  GuideTieGroup('lives-at', 'Lives at'),
];

const List<GuideTieType> kGuideTieTypes = [
  GuideTieType('parent_of', 'family', 'parent of', reverse: 'child of'),
  GuideTieType(
    'grandparent_of',
    'family',
    'grandparent of',
    reverse: 'grandchild of',
  ),
  GuideTieType(
    'aunt_or_uncle_of',
    'family',
    'aunt or uncle of',
    reverse: 'niece or nephew of',
  ),
  GuideTieType('sibling_of', 'family', 'sibling of', symmetric: true),
  GuideTieType('spouse_of', 'family', 'spouse of', symmetric: true),
  GuideTieType('betrothed_to', 'family', 'betrothed to', symmetric: true),
  GuideTieType('cousin_of', 'family', 'cousin of', symmetric: true),
  GuideTieType('relative_of', 'family', 'relative of', symmetric: true),
  GuideTieType('loves', 'love', 'loves', reverse: 'loved by'),
  GuideTieType('bonded_to', 'bonds', 'bonded to', symmetric: true),
  GuideTieType(
    'friend_of',
    'friends-and-enemies',
    'friend of',
    symmetric: true,
  ),
  GuideTieType('enemy_of', 'friends-and-enemies', 'enemy of', symmetric: true),
  GuideTieType('rival_of', 'friends-and-enemies', 'rival of', symmetric: true),
  GuideTieType('teaches', 'work-and-study', 'teaches', reverse: 'student of'),
  GuideTieType('works_for', 'work-and-study', 'works for', reverse: 'employs'),
  GuideTieType(
    'studies_at',
    'work-and-study',
    'studies at',
    reverse: 'school of',
  ),
  GuideTieType('member_of', 'belongs-to', 'member of', reverse: 'group of'),
  GuideTieType('owns', 'owns', 'owns', reverse: 'owned by'),
  GuideTieType('lives_at', 'lives-at', 'lives at', reverse: 'home of'),
];

final Map<String, GuideTieType> _byType = {
  for (final info in kGuideTieTypes) info.type: info,
};

GuideTieType? guideTieType(String type) => _byType[type];

/// What the other side of a [type] tie is to this person: `child` for
/// "this person parent of them" ([outgoing]), `parent` the other way, and
/// `sibling` either way. Null for a type not in the registry.
String? familyRole(String type, {required bool outgoing}) {
  final info = guideTieType(type);
  if (info == null) return null;
  final phrase = outgoing ? info.reverse ?? info.label : info.label;
  return phrase.replaceFirst(RegExp(r' (of|to)$'), '');
}
