import 'package:absorb/services/api_service.dart';
import 'package:absorb/services/fork/watchlist_view_prefs.dart';
import 'package:absorb/widgets/fork/segmented.dart';
import 'package:absorb/widgets/fork/watchlist_sort_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late int changes;

  setUp(() {
    changes = 0;
    SharedPreferences.setMockInitialValues({});
    WatchlistViewPrefs.view = WatchlistView.grid;
    WatchlistViewPrefs.cover = WatchlistCover.primary;
    WatchlistReleaseFilter.when = WatchlistWhen.upcoming;
    WatchlistReleaseFilter.status = {};
    WatchlistSortChoice.sort = WatchlistSort.date;
    WatchlistSortChoice.desc = false;
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showWatchlistSortSheet(context, onChanged: () => changes++),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('sort and show sit under segmented tabs, as the Library sheet', (tester) async {
    await open(tester);
    expect(find.byType(ForkSegmented<int>), findsOneWidget);
    expect(find.text('ASC'), findsOneWidget);
    expect(find.text('Ascending'), findsNothing);
  });

  testWidgets('a new sort takes its own direction and the chosen one flips', (tester) async {
    await open(tester);
    await tester.tap(find.text('Title'));
    await tester.pumpAndSettle();
    expect(WatchlistSortChoice.sort, WatchlistSort.title);
    expect(WatchlistSortChoice.desc, isFalse);
    // The sheet stays open, so the same row can flip the direction.
    await tester.tap(find.text('Title'));
    await tester.pumpAndSettle();
    expect(WatchlistSortChoice.desc, isTrue);
    expect(find.text('DESC'), findsOneWidget);
    expect(changes, 2);
  });

  testWidgets('the Show tab toggles each kind with a switch', (tester) async {
    await open(tester);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Needs you'));
    await tester.pumpAndSettle();
    expect(WatchlistReleaseFilter.status, {'needs_attention'});
    expect(find.text('Showing only the picked kinds.'), findsOneWidget);
    await tester.tap(find.byType(Switch).at(3));
    await tester.pumpAndSettle();
    expect(WatchlistReleaseFilter.status, isEmpty);
    expect(changes, 2);
  });

  testWidgets('the View tab picks the layout and the cover', (tester) async {
    await open(tester);
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(WatchlistViewPrefs.view, WatchlistView.list);
    await tester.tap(find.text('Ebook'));
    await tester.pumpAndSettle();
    expect(WatchlistViewPrefs.cover, WatchlistCover.ebook);
    expect(find.text('Every release in its ebook cover.'), findsOneWidget);
    expect(changes, 2);
  });
}
