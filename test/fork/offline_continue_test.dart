import 'package:absorb/services/fork/offline_continue.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> shelf(
  String id,
  List<String> books, {
  String type = 'book',
}) => {
  'id': id,
  'label': id,
  'type': type,
  'entities': [
    for (final b in books) {'id': b},
  ],
};

List<String> ids(List<dynamic> sections, String shelfId) {
  final s = sections.firstWhere((s) => s['id'] == shelfId, orElse: () => null);
  return s == null
      ? const []
      : [for (final e in s['entities']) e['id'] as String];
}

void main() {
  test('drops books finished offline from every Continue shelf', () {
    final out = forkOfflineContinue(
      [
        shelf('continue-listening', ['a', 'b']),
        shelf('continue-reading', ['c']),
        shelf('recently-added', ['a']),
      ],
      finished: (id) => id == 'a' || id == 'c',
      progress: (_) => 0.5,
    );
    expect(ids(out, 'continue-listening'), ['b']);
    expect(out.any((s) => s['id'] == 'continue-reading'), isFalse);
    expect(ids(out, 'recently-added'), ['a']);
  });

  test('adds downloaded books started offline first, once', () {
    final out = forkOfflineContinue(
      [
        shelf('continue-listening', ['a']),
        shelf('continue-reading', ['e']),
        shelf('downloaded-books', ['a', 'd', 'e', 'n']),
      ],
      finished: (_) => false,
      progress: (id) => id == 'n' ? 0 : 0.3,
    );
    expect(ids(out, 'continue-listening'), ['d', 'a']);
    expect(ids(out, 'continue-reading'), ['e']);
  });

  test('creates Continue Listening when the saved Home had none', () {
    final out = forkOfflineContinue(
      [
        shelf('recently-added', ['x']),
        shelf('downloaded-books', ['d']),
      ],
      finished: (_) => false,
      progress: (_) => 0.2,
    );
    expect(out.first['id'], 'continue-listening');
    expect(ids(out, 'continue-listening'), ['d']);
  });

  test('unchanged input comes back as is; podcast Homes are left alone', () {
    final sections = [
      shelf('continue-listening', ['a']),
    ];
    expect(
      identical(
        forkOfflineContinue(
          sections,
          finished: (_) => false,
          progress: (_) => 0,
        ),
        sections,
      ),
      isTrue,
    );
    final podcast = [
      shelf('continue-listening', ['a']),
      shelf('downloaded-books', ['d'], type: 'podcast'),
    ];
    expect(
      identical(
        forkOfflineContinue(podcast, finished: (_) => true, progress: (_) => 1),
        podcast,
      ),
      isTrue,
    );
  });
}
