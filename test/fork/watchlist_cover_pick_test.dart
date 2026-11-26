import 'package:absorb/services/fork/watchlist_info.dart';
import 'package:absorb/widgets/fork/watchlist_release_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Primary cover format', () {
    test('ebook only wanted shows the ebook', () {
      expect(watchlistCoverFormat(WatchlistCover.primary, ['ebook']), 'ebook');
    });

    test('audiobook wanted, alone or with the ebook, shows the audiobook', () {
      expect(
        watchlistCoverFormat(WatchlistCover.primary, ['audiobook']),
        'audiobook',
      );
      expect(
        watchlistCoverFormat(WatchlistCover.primary, ['ebook', 'audiobook']),
        'audiobook',
      );
    });

    test('Ebook and Audiobook ignore what is wanted', () {
      expect(
        watchlistCoverFormat(WatchlistCover.ebook, ['audiobook']),
        'ebook',
      );
      expect(
        watchlistCoverFormat(WatchlistCover.audiobook, ['ebook']),
        'audiobook',
      );
    });
  });

  group('cover pick', () {
    final work = {
      'coverUrl': 'https://hc/book.jpg',
      'audioCoverUrl': 'https://amazon/audio.jpg',
      'matchedBookIds': {'ebook': 41},
    };

    test('an owned format shows its library book in that frame', () {
      final pick = WatchlistCoverSource.of(work, [
        'ebook',
      ]).pick(WatchlistCover.ebook);
      expect(pick.ownedBookId, 41);
      expect(pick.slot, 'ebook');
      expect(pick.frame, closeTo(2 / 3, 1e-9));
    });

    test('an unowned audiobook shows the Audible art, square', () {
      final pick = WatchlistCoverSource.of(work, [
        'ebook',
        'audiobook',
      ]).pick(WatchlistCover.primary);
      expect(pick.ownedBookId, isNull);
      expect(pick.url, 'https://amazon/audio.jpg');
      expect(pick.frame, 1.0);
    });

    test('without Audible art the audiobook falls back to the book cover', () {
      final pick = WatchlistCoverSource.of(
        {'coverUrl': 'https://hc/book.jpg'},
        ['audiobook'],
      ).pick(WatchlistCover.audiobook);
      expect(pick.url, 'https://hc/book.jpg');
      // The portrait art keeps its own frame rather than being cropped square.
      expect(pick.frame, closeTo(2 / 3, 1e-9));
      expect(pick.format, 'ebook');
    });

    test('an owned ebook beats the book art when the audiobook has none', () {
      final pick = WatchlistCoverSource.of(
        {
          'coverUrl': 'https://hc/book.jpg',
          'matchedBookIds': {'ebook': 7},
        },
        ['ebook', 'audiobook'],
      ).pick(WatchlistCover.primary);
      expect(pick.ownedBookId, 7);
      expect(pick.slot, 'ebook');
    });

    test('an ebook with only Audible art shows it square', () {
      final pick = WatchlistCoverSource.of(
        {'audioCoverUrl': 'https://amazon/audio.jpg'},
        ['ebook'],
      ).pick(WatchlistCover.ebook);
      expect(pick.url, 'https://amazon/audio.jpg');
      expect(pick.frame, 1.0);
    });

    test('an unowned ebook shows the book cover', () {
      final pick = WatchlistCoverSource.of(work, [
        'ebook',
        'audiobook',
      ]).pick(WatchlistCover.ebook);
      expect(pick.ownedBookId, 41);
      final unowned = WatchlistCoverSource.of(
        {...work, 'matchedBookIds': null},
        ['ebook'],
      ).pick(WatchlistCover.ebook);
      expect(unowned.url, 'https://hc/book.jpg');
    });
  });

  testWidgets('status chips name each format', (tester) async {
    final info = WatchlistInfo.of({
      'watchlist': {
        'formats': ['ebook', 'audiobook'],
        'releases': {
          'ebook': {'releaseDate': '2020-01-05'},
          'audiobook': {'releaseDate': '2099-03-04'},
        },
        'work': {'title': 'T', 'watching': true},
      },
    })!;
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            WatchlistStatusChip(info: info, format: 'ebook'),
            WatchlistStatusChip(info: info, format: 'audiobook'),
          ],
        ),
      ),
    );
    expect(find.byType(WatchlistStatusChip), findsNWidgets(2));
    expect(find.byIcon(Icons.menu_book_rounded), findsOneWidget);
    expect(find.byIcon(Icons.headphones_rounded), findsOneWidget);
    expect(find.text('Missing'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
  });

  group('grid or list', () {
    final release = {
      'watchlist': {
        'formats': ['ebook'],
        'work': {'title': 'T'},
      },
    };
    final book = {'id': 'li_1', 'media': {}};
    tearDown(() => WatchlistViewPrefs.view = WatchlistView.grid);

    test('only Watchlist releases count as releases', () {
      expect(isWatchlistReleases([release]), isTrue);
      expect(isWatchlistReleases([book]), isFalse);
      expect(isWatchlistReleases(const []), isFalse);
    });

    test('the list shows only for releases with View set to List', () {
      expect(watchlistShowsList([release]), isFalse);
      WatchlistViewPrefs.view = WatchlistView.list;
      expect(watchlistShowsList([release]), isTrue);
      expect(watchlistShowsList([book]), isFalse);
    });
  });
}
