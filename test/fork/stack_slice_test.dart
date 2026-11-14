import 'package:absorb/widgets/fork/stack_slice.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a stack takes four covers, counts finished books and averages progress', () {
    final ids = ['a', 'b', 'c', 'd', 'e'];
    final slice = forkStackSliceOf(
      ids,
      (id) => id == 'b' ? null : 'url-$id',
      (id) => id == 'a' ? {'isFinished': true} : null,
      (id) => id == 'c' ? 0.5 : 0.0,
    );
    expect(slice.$1, 'url-a\n\nurl-c\nurl-d');
    expect(slice.$2, 1);
    expect(slice.$3, closeTo(1.5 / 5, 1e-9));
  });

  test('an empty stack has no covers and no progress', () {
    final slice = forkStackSliceOf(const [], (_) => 'x', (_) => null, (_) => 1.0);
    expect(slice, ('', 0, 0.0));
  });
}
