import 'package:absorb/services/fork/profile_card.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

GuideAnchor _at(int s) => GuideSectionEnd(s);

AbilityItem _item(String group, String name, int s, {String? detail}) =>
    AbilityItem(group: group, name: name, detail: detail, since: _at(s));

void main() {
  test('a chronicle snapshot reads as plain ability rows, no Level', () {
    final section = abilitiesSection(
      AbilitiesSnapshot(
        through: _at(9),
        items: [
          _item('skill', 'Acid spray', 4, detail: 'burns'),
          _item('level', 'Level 7', 9),
          _item('path', 'Ant path', 2),
          _item('gear', 'Shell', 3),
        ],
      ),
    );

    expect(section.style, ProfileStyle.status);
    expect(section.label, 'Abilities');
    expect(section.facts.map((f) => (f.name, f.detail)), [
      (null, 'Ant path'),
      ('Acid spray', 'burns'),
      (null, 'Shell'),
    ]);
    expect(section.facts.map((f) => f.s), [2, 4, 3]);
  });
}
