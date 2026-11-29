import 'package:absorb/services/fork/display_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a name starts with a capital, the rest is kept', () {
    expect(capitaliseFirst('combat override module'), 'Combat override module');
    expect(capitaliseFirst('SecUnit'), 'SecUnit');
    expect(capitaliseFirst('éclair'), 'Éclair');
    expect(capitaliseFirst(''), '');
    expect(capitaliseFirst('3rd moon'), '3rd moon');
  });

  test('a description reads as a sentence', () {
    expect(
      tidyLine('data carrier inserted to control SecUnits as gun puppets'),
      'Data carrier inserted to control SecUnits as gun puppets.',
    );
    expect(tidyLine('Already fine.'), 'Already fine.');
    expect(tidyLine('Who is she?'), 'Who is she?');
    expect(tidyLine('ends in a quote”'), 'Ends in a quote”');
    expect(tidyLine('  spaced  '), 'Spaced.');
  });
}
