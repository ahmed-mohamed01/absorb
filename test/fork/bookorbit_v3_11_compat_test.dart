import 'package:absorb/services/book_requests.dart';
import 'package:absorb/services/bookorbit_mapper.dart';
import 'package:absorb/services/fork/library_delete_access.dart';
import 'package:absorb/services/server_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'BookOrbit delete requires global permission and access to all selected libraries',
    () {
      final libraries = [
        BookOrbitMapper.library({'id': 1, 'accessLevel': 'viewer'}),
        BookOrbitMapper.library({'id': 2, 'accessLevel': 'editor'}),
        BookOrbitMapper.library({'id': 3, 'accessLevel': 'owner'}),
        BookOrbitMapper.library({'id': 4}),
      ];
      bool allowed(
        List<String> ids, {
        bool permission = true,
        bool root = false,
        bool bookOrbit = true,
      }) => forkCanDeleteBooks(
        permitted: permission,
        bookOrbit: bookOrbit,
        account: {'isSuperuser': root},
        libraries: libraries,
        libraryIds: ids,
      );

      expect(libraries.first['accessLevel'], 'viewer');
      expect(allowed(['2', '3', '4']), isTrue);
      expect(allowed(['1', '2']), isFalse);
      expect(allowed(['1'], root: true), isTrue);
      expect(allowed(['2'], permission: false), isFalse);
      expect(allowed(['1'], bookOrbit: false), isTrue);
    },
  );

  test(
    'import notices use BookOrbit severities and the review destination',
    () {
      for (final (type, severity) in [
        ('story_guides_imported', NotificationSeverity.success),
        ('story_guides_imported_needs_review', NotificationSeverity.warning),
      ]) {
        final notification = ServerNotification(id: 1, type: type, title: '');
        expect(notification.category, 'storyGuides');
        expect(notification.severity, severity);
        expect(notification.link?.kind, NotificationLinkKind.importedGuides);
      }
      expect(
        NotificationLink.parse('/jobs/imported-guides')?.kind,
        NotificationLinkKind.importedGuides,
      );
      expect(
        forkImportedGuidesUri('https://server.test/bookorbit/')?.toString(),
        'https://server.test/bookorbit/jobs/imported-guides',
      );
    },
  );

  test('Best sorts by seeders, then grabs, then stable server order', () {
    BookRequestRelease release(String guid, int seeders, [int? grabs]) =>
        BookRequestRelease({
          'guid': guid,
          'score': 90,
          'seeders': seeders,
          'grabs': grabs,
        });

    final releases = [
      release('missing-1', 5),
      release('popular-1', 5, 99),
      release('zero', 5, 0),
      release('more-seeders', 6, 0),
      release('popular-2', 5, 99),
      release('missing-2', 5),
    ];
    expect(
      sortBookRequestReleases(
        releases,
        BookRequestReleaseSort.best,
      ).map((r) => r.guid),
      [
        'more-seeders',
        'popular-1',
        'popular-2',
        'zero',
        'missing-1',
        'missing-2',
      ],
    );
  });

  test('abridged chip works with a flag, a reason, or older metadata', () {
    expect(const BookRequestRelease({'abridged': true}).abridged, isTrue);
    expect(
      const BookRequestRelease({
        'reasons': [
          {'code': 'abridged', 'points': -25},
        ],
      }).abridged,
      isTrue,
    );
    expect(const BookRequestRelease({}).abridged, isFalse);
    expect(forkAbridgedReleaseLabel, 'Abridged');
  });
}
