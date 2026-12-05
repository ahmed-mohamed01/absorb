import 'package:absorb/services/fork/folded_list.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('long lists fold to the first four', () {
    expect(foldedList(['a', 'b', 'c', 'd', 'e', 'f'], kNamesShown), [
      'a',
      'b',
      'c',
      'd',
    ]);
  });

  test('folding never hides just one', () {
    expect(foldedList(['a', 'b', 'c', 'd', 'e'], kNamesShown), hasLength(5));
    expect(foldedList(['a', 'b'], kNamesShown), ['a', 'b']);
    expect(foldedList(<String>[], kNamesShown), isEmpty);
  });

  test('the more label counts what is hidden', () {
    expect(moreNamesLabel(3), '+3 more');
  });
}
