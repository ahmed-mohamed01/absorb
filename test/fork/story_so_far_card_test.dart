import 'dart:async';

import 'package:absorb/services/fork/story_recap.dart';
import 'package:absorb/widgets/fork/story_so_far_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

StoryRecap _recap({
  int summaries = 2,
  StoryRecapStop stop = const StoryRecapStop(
    'ok',
    text: 'Bob reaches the outpost.',
  ),
}) => StoryRecap(
  previously: [
    for (var i = 1; i <= summaries; i++)
      (title: 'Chapter $i', text: 'Summary $i'),
  ],
  stop: stop,
  chapterIndex: 13,
  percentage: 42.4,
  chapterTitle: 'Chapter 14',
  forCfi: 'epubcfi(/6/28!/4/2/1:0)',
);

Future<void> _pump(
  WidgetTester tester,
  Stream<StoryRecap> recap, {
  bool offline = false,
  String cfi = 'initial',
  Stream<StoryRecap> Function()? onRetry,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListView(
          children: [
            StorySoFarCard(
              cfi: cfi,
              offline: offline,
              watch: (_, {bool full = false}) =>
                  full ? onRetry?.call() ?? const Stream.empty() : recap,
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  unframedTests();
  testWidgets('shows the last two summaries and folds the rest', (
    tester,
  ) async {
    await _pump(tester, Stream.value(_recap(summaries: 4)));

    expect(find.text('STORY SO FAR'), findsOneWidget);
    expect(find.text('Previously'), findsOneWidget);
    expect(find.text('Summary 3'), findsOneWidget);
    expect(find.text('Summary 4'), findsOneWidget);
    expect(find.text('Summary 1'), findsNothing);
    expect(find.text('Show earlier chapters'), findsOneWidget);

    await tester.tap(find.text('Show earlier chapters'));
    await tester.pump();
    expect(find.text('Summary 1'), findsOneWidget);
    expect(find.text('Summary 2'), findsOneWidget);
    expect(find.text('Show earlier chapters'), findsNothing);
  });

  testWidgets('two summaries need no fold', (tester) async {
    await _pump(tester, Stream.value(_recap()));
    expect(find.text('Summary 1'), findsOneWidget);
    expect(find.text('Show earlier chapters'), findsNothing);
  });

  testWidgets('shows the answer with its chapter and percentage', (
    tester,
  ) async {
    await _pump(tester, Stream.value(_recap()));
    expect(find.text('Where you stopped'), findsOneWidget);
    expect(find.text('Bob reaches the outpost.'), findsOneWidget);
    expect(find.text('Chapter 14 · 42%'), findsOneWidget);
  });

  testWidgets('a chapter with no title shows the percent alone', (
    tester,
  ) async {
    final recap = StoryRecap(
      previously: const [(title: null, text: 'Summary 1')],
      stop: const StoryRecapStop('ok', text: 'Answer'),
      chapterIndex: 4,
      percentage: 10,
      forCfi: 'x',
    );
    await _pump(tester, Stream.value(recap));
    expect(find.text('10%'), findsOneWidget);
    expect(find.textContaining('Chapter'), findsNothing);
  });

  for (final state in ['off', 'budget', 'cap', 'unplaced', 'skipped']) {
    testWidgets('hides Where you stopped for $state', (tester) async {
      await _pump(tester, Stream.value(_recap(stop: StoryRecapStop(state))));
      expect(find.text('Previously'), findsOneWidget);
      expect(find.text('Where you stopped'), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });
  }

  testWidgets('shows a placeholder while the answer loads', (tester) async {
    await _pump(tester, Stream.value(_recap(stop: StoryRecapStop.loading)));
    expect(find.text('Where you stopped'), findsOneWidget);
    expect(find.byKey(const ValueKey('story-so-far-loading')), findsOneWidget);
  });

  testWidgets('failed shows Try again and refetches when tapped', (
    tester,
  ) async {
    var retries = 0;
    final retry = StreamController<StoryRecap>();
    addTearDown(retry.close);
    await _pump(
      tester,
      Stream.value(_recap(stop: StoryRecapStop.failed)),
      onRetry: () {
        retries++;
        return retry.stream;
      },
    );
    expect(find.text('Where you stopped'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(retries, 1);
    expect(find.byKey(const ValueKey('story-so-far-loading')), findsOneWidget);

    retry.add(_recap());
    await tester.pump();
    expect(find.text('Bob reaches the outpost.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('offline hides Try again and says Offline', (tester) async {
    await _pump(
      tester,
      Stream.value(_recap(stop: StoryRecapStop.failed)),
      offline: true,
      onRetry: () => const Stream.empty(),
    );
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Offline'), findsOneWidget);
  });

  testWidgets('hidden with no summaries and no answer', (tester) async {
    await _pump(
      tester,
      Stream.value(_recap(summaries: 0, stop: StoryRecapStop.failed)),
    );
    expect(find.text('STORY SO FAR'), findsNothing);

    await _pump(tester, Stream.value(StoryRecap.empty), cfi: 'next');
    expect(find.text('STORY SO FAR'), findsNothing);
  });

  testWidgets('hidden until the first recap arrives', (tester) async {
    final recap = StreamController<StoryRecap>();
    addTearDown(recap.close);
    await _pump(tester, recap.stream);
    expect(find.text('STORY SO FAR'), findsNothing);

    recap.add(_recap());
    await tester.pump();
    await tester.pump();
    expect(find.text('STORY SO FAR'), findsOneWidget);
  });

  testWidgets('a new position hides the old recap before its stream emits', (
    tester,
  ) async {
    final next = StreamController<StoryRecap>();
    addTearDown(next.close);
    await _pump(tester, Stream.value(_recap()));
    expect(find.text('Summary 1'), findsOneWidget);
    await _pump(tester, next.stream, cfi: 'next');
    expect(find.text('Summary 1'), findsNothing);
  });

  testWidgets('an opaque reader route defers watches until it closes', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    final cfi = ValueNotifier('initial');
    addTearDown(cfi.dispose);
    final watched = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: cfi,
            builder: (_, value, _) => StorySoFarCard(
              cfi: value,
              offline: false,
              watch: (position, {bool full = false}) {
                watched.add(position);
                return Stream.value(_recap());
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold()),
    );
    await tester.pumpAndSettle();
    for (var i = 1; i <= 5; i++) {
      cfi.value = 'page $i';
      await tester.pump();
    }
    expect(watched, ['initial']);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(watched, ['initial', 'page 5']);
  });

  testWidgets('a new guide reloads the open recap at the same position', (
    tester,
  ) async {
    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    final watches = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StorySoFarCard(
            cfi: 'same position',
            offline: false,
            guideChanges: changes.stream,
            watch: (position, {bool full = false}) {
              watches.add(position);
              return Stream.value(
                _recap(
                  stop: StoryRecapStop(
                    'ok',
                    text: watches.length == 1 ? 'Old recap' : 'New recap',
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Old recap'), findsOneWidget);
    changes.add(null);
    await tester.pumpAndSettle();
    expect(watches, ['same position', 'same position']);
    expect(find.text('Old recap'), findsNothing);
    expect(find.text('New recap'), findsOneWidget);
  });

  testWidgets('a recreated card requests its own stream', (tester) async {
    var watches = 0;
    Widget host() => MaterialApp(
      home: StorySoFarCard(
        cfi: 'here',
        offline: false,
        watch: (_, {bool full = false}) {
          watches++;
          return Stream.value(_recap());
        },
      ),
    );
    await tester.pumpWidget(host());
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host());
    await tester.pump();
    expect(watches, 2);
    expect(find.text('Summary 1'), findsOneWidget);
  });

  testWidgets('an answer alone still shows the card', (tester) async {
    await _pump(tester, Stream.value(_recap(summaries: 0)));
    expect(find.text('Where you stopped'), findsOneWidget);
    expect(find.text('Previously'), findsNothing);
  });
}

void unframedTests() {
  testWidgets('unframed card has no label row and no decoration', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StorySoFarCard(
                cfi: 'initial',
                offline: false,
                framed: false,
                watch: (_, {bool full = false}) => Stream.value(_recap()),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Story so far'), findsOneWidget);
    expect(find.text('STORY SO FAR'), findsNothing);
    expect(find.text('Summary 2'), findsOneWidget);
    final decorated = find.descendant(
      of: find.byType(StorySoFarCard),
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration is BoxDecoration,
      ),
    );
    expect(decorated, findsNothing);
  });
}
