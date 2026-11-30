import 'package:absorb/services/fork/reading_guide_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the same file keeps its guide, another file swaps and releases it', () {
    final released = <String>[];
    final slot = ReadingGuideSlot<String>(released.add);
    var made = 0;
    String make() => 'guide${++made}';

    expect(slot.take(7, make), 'guide1');
    expect(slot.take(7, make), 'guide1');
    expect(released, isEmpty);

    expect(slot.take(8, make), 'guide2');
    expect(released, ['guide1']);

    slot.dispose();
    expect(released, ['guide1', 'guide2']);
    expect(slot.current, isNull);
  });
}
