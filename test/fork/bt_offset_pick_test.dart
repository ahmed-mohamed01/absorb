import 'package:absorb/services/fork/bt_offset_pick.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('forkBtDeviceKey', () {
    test('needs a name or an address', () {
      expect(forkBtDeviceKey(null, null), isNull);
      expect(forkBtDeviceKey(' ', ''), isNull);
      expect(
        forkBtDeviceKey('WF-1000XM5', 'XX:XX:XX:XX:9D:A9'),
        'WF-1000XM5|XX:XX:XX:XX:9D:A9',
      );
    });
  });

  group('forkPickBtOffset', () {
    test('no device keeps the current offset', () {
      final p = forkPickBtOffset(
        device: null,
        saved: const {},
        current: 120,
        reportedMs: 290,
      );
      expect((p.ms, p.isNew), (120, false));
    });

    test('a known pair gets its own offset back', () {
      final p = forkPickBtOffset(
        device: 'a',
        saved: const {'a': 250, 'b': 180},
        current: 180,
        reportedMs: 290,
      );
      expect((p.ms, p.isNew), (250, false));
    });

    test('a new pair starts from the reported delay', () {
      final p = forkPickBtOffset(
        device: 'b',
        saved: const {'a': 250},
        current: 250,
        reportedMs: 290,
      );
      expect((p.ms, p.isNew), (290, true));
    });

    test('the first pair keeps an offset tuned by hand before', () {
      final p = forkPickBtOffset(
        device: 'a',
        saved: const {},
        current: 150,
        reportedMs: 290,
      );
      expect((p.ms, p.isNew), (150, true));
    });

    test('an unknown delay keeps the current offset', () {
      final p = forkPickBtOffset(
        device: 'a',
        saved: const {},
        current: 0,
        reportedMs: -1,
      );
      expect((p.ms, p.isNew), (0, true));
    });

    test('turning the switch on keeps the offset in use for the pair', () {
      final p = forkPickBtOffset(
        device: 'a',
        saved: const {'a': 250},
        current: 400,
        reportedMs: 290,
        adopt: true,
      );
      expect((p.ms, p.isNew), (400, true));
    });

    test('a reported delay is never negative or past a second', () {
      final p = forkPickBtOffset(
        device: 'a',
        saved: const {},
        current: 0,
        reportedMs: 4000,
      );
      expect(p.ms, 1000);
      expect(
        forkPickBtOffset(
          device: 'b',
          saved: const {'a': 1},
          current: 0,
          reportedMs: 0,
        ).ms,
        0,
      );
    });
  });
}
