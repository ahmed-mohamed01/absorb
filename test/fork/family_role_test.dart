import 'package:absorb/services/fork/story_guide_tie_types.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a parent sees a child, a child sees a parent', () {
    expect(familyRole('parent_of', outgoing: true), 'child');
    expect(familyRole('parent_of', outgoing: false), 'parent');
    expect(familyRole('grandparent_of', outgoing: true), 'grandchild');
    expect(familyRole('aunt_or_uncle_of', outgoing: false), 'aunt or uncle');
  });

  test('both sides of a symmetric tie read the same', () {
    expect(familyRole('sibling_of', outgoing: true), 'sibling');
    expect(familyRole('sibling_of', outgoing: false), 'sibling');
    expect(familyRole('betrothed_to', outgoing: false), 'betrothed');
  });

  test('an unknown type has no role', () {
    expect(familyRole('made_up', outgoing: true), isNull);
  });
}
