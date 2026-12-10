import 'package:absorb/services/fork/refresh_retry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('refreshMayHaveArrived', () {
    test('a connection cut after it was open', () {
      expect(refreshMayHaveArrived(osErrorCode: 104, message: ''), isTrue);
      expect(refreshMayHaveArrived(osErrorCode: 103, message: ''), isTrue);
      expect(refreshMayHaveArrived(osErrorCode: 54, message: ''), isTrue);
      expect(
        refreshMayHaveArrived(message: 'Connection reset by peer'),
        isTrue,
      );
      expect(
        refreshMayHaveArrived(message: 'Software caused connection abort'),
        isTrue,
      );
      expect(
        refreshMayHaveArrived(
          message: 'Connection closed before full header was received',
        ),
        isTrue,
      );
    });

    test('a request that never left', () {
      expect(
        refreshMayHaveArrived(
          osErrorCode: 7,
          message: 'Failed host lookup: \'reset.example\'',
        ),
        isFalse,
      );
      expect(
        refreshMayHaveArrived(
          osErrorCode: 101,
          message: 'Network is unreachable',
        ),
        isFalse,
      );
      expect(
        refreshMayHaveArrived(osErrorCode: 111, message: 'Connection refused'),
        isFalse,
      );
    });
  });

  group('RefreshRetries', () {
    late DateTime now;
    late RefreshRetries retries;

    setUp(() {
      now = DateTime(2026, 12, 9);
      retries = RefreshRetries(clock: () => now);
    });

    test('a lost answer opens a window from the token\'s first send', () {
      retries.sending('r0');
      now = now.add(const Duration(seconds: 3));
      expect(
        retries.retryUntil('r0', mayHaveArrived: true),
        DateTime(2026, 12, 9).add(refreshRetryWindow),
      );
      retries.sending('r0');
      now = now.add(const Duration(seconds: 1));
      expect(
        retries.retryUntil('r0', mayHaveArrived: false),
        DateTime(2026, 12, 9).add(refreshRetryWindow),
        reason: 'once lost, an offline error still retries',
      );
    });

    test('a request that never left opens no window', () {
      retries.sending('r0');
      expect(retries.retryUntil('r0', mayHaveArrived: false), isNull);
    });

    test('a send its caller gave up on counts as lost', () {
      retries.sending('r0');
      now = now.add(const Duration(seconds: 15));
      retries.sending('r0');
      expect(retries.retryUntil('r0', mayHaveArrived: false), isNotNull);
    });

    test('an answer ends it, and other tokens never share it', () {
      retries.sending('r0');
      retries.retryUntil('r0', mayHaveArrived: true);
      retries.sending('r1');
      expect(retries.retryUntil('r1', mayHaveArrived: false), isNull);
      retries.sending('r0');
      retries.answered('r0');
      retries.sending('r0');
      expect(retries.retryUntil('r0', mayHaveArrived: false), isNull);
    });
  });
}
