import 'package:absorb/services/fork/profile_sections.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('splits the opening, Now and labelled sections', () {
    final parts = splitProfile(
      'Nikoros Via Lupa is a Karthani trade insurer. He opens doors. '
      'Now: Comforted by Locke, who revealed he knew of the coercion; told to '
      'keep his seat and enjoy the show. Appearance: Slender optics over '
      'shrewd measuring eyes; Balding in front. Personality: Eager to please '
      'and be pleased.',
    );
    expect(
      parts.intro,
      'Nikoros Via Lupa is a Karthani trade insurer. He opens doors.',
    );
    expect(
      parts.now,
      'Comforted by Locke, who revealed he knew of the coercion; told to keep '
      'his seat and enjoy the show.',
    );
    expect(parts.sections, [
      (
        'Appearance',
        'Slender optics over shrewd measuring eyes; Balding in front.',
      ),
      ('Personality', 'Eager to please and be pleased.'),
    ]);
  });

  test('a plain profile stays whole', () {
    final parts = splitProfile('A novice witch: brave, and kind. She heals.');
    expect(parts.intro, 'A novice witch: brave, and kind. She heals.');
    expect(parts.now, isNull);
    expect(parts.sections, isEmpty);
  });

  test('a lowercase or mid-sentence colon is not a section', () {
    final parts = splitProfile('He said Rule: none. the note: kept.');
    expect(parts.sections, isEmpty);
    expect(parts.now, isNull);
  });

  test('list sections keep their lines', () {
    final parts = splitProfile(
      'A dragon. Bonds: Viv; Bob\nEarlier\n- Rode with Gary.',
    );
    expect(parts.intro, 'A dragon.');
    expect(parts.sections, [('Bonds', 'Viv; Bob\nEarlier\n- Rode with Gary.')]);
  });

  test('a profile that opens with a label keeps it in the intro', () {
    final parts = splitProfile('Chapter 3: A guard at the gate. Now: Gone.');
    expect(parts.intro, 'Chapter 3: A guard at the gate.');
    expect(parts.now, 'Gone.');
  });
}
