import 'package:absorb/services/fork/offline_library_sort.dart';
import 'package:absorb/services/fork/snapshot_scope.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ForkScopeGuard', () {
    test('an old account fetch landing after the scope moved is refused', () {
      final guard = ForkScopeGuard()..record('A', 1);
      // switchTo(B) moved the scope; updateAuth has not bumped to 2 yet.
      expect(guard.allows('B', 1), isFalse);
      expect(guard.allows('A', 1), isTrue);
    });

    test('a load that did not start fresh takes the current scope', () {
      final guard = ForkScopeGuard()..record('A', 1);
      expect(guard.allows('C', 2), isTrue);
      expect(guard.allows('A', 2), isFalse);
    });

    test('with nothing recorded, the first save sets the account', () {
      final guard = ForkScopeGuard();
      expect(guard.allows('A', 0), isTrue);
      expect(guard.allows('B', 0), isFalse);
    });
  });

  group('forkOrphanFolders', () {
    test('keeps every known account, lists the rest', () {
      final a = forkSnapshotFolder('server_a');
      final b = forkSnapshotFolder('server_b');
      expect(forkOrphanFolders([a, b, 'zz'], ['server_a']), [b, 'zz']);
    });

    test('no known accounts deletes nothing', () {
      expect(forkOrphanFolders(['x', 'y'], const []), isEmpty);
    });

    test('folder name matches the snapshot store (sha1 of the scope)', () {
      expect(
        forkSnapshotFolder('books.example.com_reader'),
        '53160134d71efe92b984170c6aa5b9671c7bf8f4',
      );
    });
  });

  test('forkWithMissing adds books on the phone the saved list lacks', () {
    final out = forkWithMissing(
      [
        {'id': 'a'},
        {'id': 'b'},
      ],
      [
        {'id': 'b', 'x': 1},
        {'id': 'new'},
        {'id': 'new'},
      ],
    );
    expect([for (final r in out) r['id']], ['a', 'b', 'new']);
    expect(out[1].containsKey('x'), isFalse);
  });

  group('forkHomeIsEmpty', () {
    test('empty only when every library answered a total of 0', () {
      expect(
        forkHomeIsEmpty([
          {'total': 0},
          {'total': 0},
        ]),
        isTrue,
      );
      expect(
        forkHomeIsEmpty([
          {'total': 0},
          {'total': 3},
        ]),
        isFalse,
      );
    });

    test('a failed or odd answer is a failed fetch, not an empty Home', () {
      expect(forkHomeIsEmpty([null]), isFalse);
      expect(
        forkHomeIsEmpty([
          {'total': 0},
          null,
        ]),
        isFalse,
      );
      expect(forkHomeIsEmpty([<String, dynamic>{}]), isFalse);
      expect(forkHomeIsEmpty(const []), isFalse);
    });
  });
}
