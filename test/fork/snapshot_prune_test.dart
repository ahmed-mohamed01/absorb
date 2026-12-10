import 'dart:io';

import 'package:absorb/services/fork/library_snapshot.dart';
import 'package:absorb/services/fork/snapshot_scope.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tmp;
  late Directory root;
  late Map<String, Object> prefs;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('fork_prune_');
    root = Directory('${tmp.path}/library_snapshot')..createSync();
    for (final scope in ['server_a', 'server_b']) {
      Directory('${root.path}/${forkSnapshotFolder(scope)}').createSync();
    }
    prefs = {
      'fork_library_snapshot_root': root.path,
      'fork_library_snapshot_home:server_a': 'lib1',
      'fork_library_snapshot_home:server_b': 'lib2',
    };
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  Future<List<String>> left() async => [
    for (final e in root.listSync())
      e.uri.pathSegments.lastWhere((p) => p.isNotEmpty),
  ];

  // No account is loaded in memory in a test, so the saved list decides.
  test('the last account removed takes every saved library with it', () async {
    SharedPreferences.setMockInitialValues({...prefs, 'saved_accounts': '[]'});
    await ForkLibrarySnapshot.pruneRemovedAccounts();
    expect(await left(), isEmpty);
    final p = await SharedPreferences.getInstance();
    expect(
      p.getKeys().where((k) => k.startsWith('fork_library_snapshot_home:')),
      isEmpty,
    );
  });

  test('a list never saved removes nothing', () async {
    SharedPreferences.setMockInitialValues(prefs);
    await ForkLibrarySnapshot.pruneRemovedAccounts();
    expect(await left(), hasLength(2));
  });

  test('an unreadable list removes nothing', () async {
    SharedPreferences.setMockInitialValues({...prefs, 'saved_accounts': '[{'});
    await ForkLibrarySnapshot.pruneRemovedAccounts();
    expect(await left(), hasLength(2));
  });

  test(
    'signed in with no saved account and no known scope removes nothing',
    () async {
      // Signed in but the active scope is unknown: nothing is removed.
      SharedPreferences.setMockInitialValues({
        ...prefs,
        'saved_accounts': '[]',
        'token': 't',
      });
      await ForkLibrarySnapshot.pruneRemovedAccounts();
      expect(await left(), hasLength(2));
    },
  );

  test('forkNoAccountsSaved: only a saved empty list', () {
    expect(forkNoAccountsSaved('[]'), isTrue);
    expect(forkNoAccountsSaved(null), isFalse);
    expect(forkNoAccountsSaved('[{"a":1}]'), isFalse);
    expect(forkNoAccountsSaved('not json'), isFalse);
    expect(forkNoAccountsSaved('{}'), isFalse);
  });
}
