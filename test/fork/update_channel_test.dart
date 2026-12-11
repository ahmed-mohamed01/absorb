import 'dart:io';

import 'package:absorb/services/fork/fork_links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('update checks read the fork\'s releases, never upstream\'s', () {
    expect(forkRepoSlug, 'ahmed-mohamed01/lectern');
    expect(forkRepoUrl, 'https://github.com/ahmed-mohamed01/lectern');
    // `_repo` is private, so the hook is checked in the source: an upstream
    // sync that rewrites the line must not slip back to pounat/absorb.
    final src = File('lib/services/update_checker_service.dart').readAsStringSync();
    expect(src, contains('static const _repo = forkRepoSlug;'));
    expect(src, isNot(contains('pounat/absorb')));
  });
}
