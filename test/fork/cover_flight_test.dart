import 'package:absorb/services/fork/fork_settings.dart';
import 'package:absorb/services/fork/sheet_opening.dart';
import 'package:absorb/services/player_settings.dart';
import 'package:absorb/widgets/fork/cover_flight.dart';
import 'package:absorb/widgets/fork/motion.dart';
import 'package:absorb/widgets/fork/press_scale.dart';
import 'package:absorb/widgets/stackable_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _frame = Duration(milliseconds: 16);

void main() {
  // Whether the tile is in the grid, and which book it shows.
  final showTile = ValueNotifier<bool>(true);
  final tileItem = ValueNotifier<String>('b1');
  // How long the sheet waits before building its cover.
  Duration targetDelay = Duration.zero;

  setUp(() {
    showTile.value = true;
    tileItem.value = 'b1';
    targetDelay = Duration.zero;
    PlayerSettings.einkMode = false;
    ForkSettings.sheetOpening = ForkSheetOpening.slide;
    CoverFlight.inAir.value = null;
  });
  tearDown(() {
    PlayerSettings.einkMode = false;
    ForkSettings.sheetOpening = ForkSheetOpening.slide;
  });

  Widget target() => const CoverFlightTarget(
        itemId: 'b1',
        borderRadius: 12,
        child: SizedBox(width: 120, height: 120, key: Key('target')),
      );

  Widget app() => MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Align(
              alignment: Alignment.topLeft,
              child: GestureDetector(
                onTap: () {
                  CoverFlight.launch(context, 'b1');
                  showModalBottomSheet<void>(
                    context: context,
                    sheetAnimationStyle: Motion.sheet,
                    builder: (_) => SizedBox(
                      height: 300,
                      child: Center(
                        child: targetDelay == Duration.zero
                            ? target()
                            : FutureBuilder<void>(
                                future: Future.delayed(targetDelay),
                                builder: (_, snap) => snap.connectionState == ConnectionState.done
                                    ? target()
                                    : const SizedBox(width: 120, height: 120),
                              ),
                      ),
                    ),
                  );
                },
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  width: 60,
                  height: 90,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: showTile,
                    builder: (_, show, __) => !show
                        ? const SizedBox.expand()
                        : ValueListenableBuilder<String>(
                            valueListenable: tileItem,
                            builder: (_, item, __) => CoverFlightSource(
                              itemId: item,
                              borderRadius: 10,
                              flying: (_) => const ColoredBox(color: Colors.orange, key: Key('flying')),
                              child: const SizedBox(width: 60, height: 90, key: Key('tile')),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  double opacityAbove(WidgetTester tester, Key key) => tester
      .widget<Opacity>(find.ancestor(of: find.byKey(key), matching: find.byType(Opacity)).first)
      .opacity;

  Rect flyingRect(WidgetTester tester) => tester.getRect(find.byKey(const Key('flying')));

  /// Something of the cover is on screen: the flying one or the sheet's own.
  bool coverShows(WidgetTester tester) =>
      find.byKey(const Key('flying')).evaluate().isNotEmpty ||
      opacityAbove(tester, const Key('target')) == 1;

  testWidgets('a tile at the top flies smoothly and lands on the sheet cover', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pump();
    await tester.pump();
    final tops = <double>[];
    Rect? last;
    while (find.byKey(const Key('flying')).evaluate().isNotEmpty) {
      last = flyingRect(tester);
      tops.add(last.top);
      await tester.pump(_frame);
    }
    expect(tops.length, greaterThan(10));
    for (var i = 1; i < tops.length; i++) {
      expect((tops[i] - tops[i - 1]).abs(), lessThan(60), reason: 'frame $i jumped');
    }
    final landed = tester.getRect(find.byKey(const Key('target')));
    expect(opacityAbove(tester, const Key('target')), 1);
    expect((last!.top - landed.top).abs(), lessThan(4));
    expect((last.left - landed.left).abs(), lessThan(4));
    expect((last.width - landed.width).abs(), lessThan(4));
  });

  testWidgets('a tile gone mid-flight leaves the cover in sight', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const Key('flying')), findsOneWidget);

    showTile.value = false;
    for (var i = 0; i < 40; i++) {
      await tester.pump(_frame);
      expect(coverShows(tester), isTrue, reason: 'cover missing at frame $i');
    }
    await tester.pumpAndSettle();
    expect(opacityAbove(tester, const Key('target')), 1);
    expect(CoverFlight.inAir.value, isNull);
  });

  testWidgets('a tile gone before the flight starts just shows the sheet cover', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    // The tile leaves in the same frame the sheet's cover is first built.
    showTile.value = false;
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('flying')), findsNothing);
    expect(opacityAbove(tester, const Key('target')), 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a tile reused for another book is not flown back to', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pumpAndSettle();
    tileItem.value = 'b2';
    await tester.pump();

    Navigator.of(tester.element(find.byKey(const Key('target')))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const Key('flying')), findsNothing);
    expect(opacityAbove(tester, const Key('target')), 1);
    expect(CoverFlight.inAir.value, isNull);
    await tester.pumpAndSettle();
  });

  testWidgets('a sheet cover built late, as on a book\'s first open, still flies from the tile', (tester) async {
    // A book not loaded yet opens on its skeleton; its cover comes with the
    // page, once the sheet is most of the way up.
    targetDelay = const Duration(milliseconds: 250);
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pump();
    while (find.byKey(const Key('target')).evaluate().isEmpty) {
      await tester.pump(_frame);
    }
    // Never two covers, never none.
    expect(opacityAbove(tester, const Key('target')), 0);
    await tester.pump(_frame);
    expect(find.byKey(const Key('flying')), findsOneWidget);
    final start = flyingRect(tester);
    final tile = tester.getRect(find.byKey(const Key('tile')));
    expect((start.top - tile.top).abs(), lessThan(30), reason: 'starts at the tile');
    Rect? last;
    while (find.byKey(const Key('flying')).evaluate().isNotEmpty) {
      last = flyingRect(tester);
      expect(opacityAbove(tester, const Key('target')), 0);
      await tester.pump(_frame);
    }
    final landed = tester.getRect(find.byKey(const Key('target')));
    expect(opacityAbove(tester, const Key('target')), 1);
    expect((last!.top - landed.top).abs(), lessThan(6));
    await tester.pumpAndSettle();
    expect(CoverFlight.inAir.value, isNull);

    // And it flies back when the sheet is closed by a tap outside.
    await tester.tapAt(const Offset(400, 20));
    var flewBack = false;
    for (var i = 0; i < 30; i++) {
      await tester.pump(_frame);
      if (find.byKey(const Key('flying')).evaluate().isNotEmpty) flewBack = true;
    }
    await tester.pumpAndSettle();
    expect(flewBack, isTrue);
    expect(CoverFlight.inAir.value, isNull);
  });

  testWidgets('nothing flies in e-ink mode', (tester) async {
    PlayerSettings.einkMode = true;
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pump();
    expect(opacityAbove(tester, const Key('target')), 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const Key('flying')), findsNothing);
    expect(opacityAbove(tester, const Key('tile')), 1);
    expect(CoverFlight.inAir.value, isNull);
    await tester.pumpAndSettle();
  });

  // A sheet that grows out of the cover already comes from the tile; a cover
  // flying on a slide's path would cross the sheet instead.
  testWidgets('nothing flies when the sheet grows from the cover', (tester) async {
    ForkSettings.sheetOpening = ForkSheetOpening.grow;
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const Key('flying')), findsNothing);
    expect(opacityAbove(tester, const Key('tile')), 1);
    expect(CoverFlight.inAir.value, isNull);
    await tester.pumpAndSettle();
  });

  testWidgets('a pressed tile does not dip in e-ink mode', (tester) async {
    PlayerSettings.einkMode = true;
    var taps = 0;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: PressScale(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
          child: const SizedBox(width: 100, height: 100, key: Key('tile')),
        ),
      ),
    ));
    final gesture = await tester.startGesture(tester.getCenter(find.byKey(const Key('tile'))));
    await tester.pump(const Duration(milliseconds: 200));
    final scale = tester
        .widget<ScaleTransition>(find.descendant(of: find.byType(PressScale), matching: find.byType(ScaleTransition)))
        .scale
        .value;
    expect(scale, 1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  test('the flying cover keeps its tile\'s decode width', () {
    final tile = Object();
    expect(forkFlightDecodeWidth(tile, 300, flying: false), 300);
    expect(forkFlightDecodeWidth(tile, 512, flying: true), 300);
    expect(forkFlightDecodeWidth(tile, 731, flying: true), 300);
    expect(forkFlightDecodeWidth(Object(), 512, flying: true), 512);
  });

  testWidgets('a sheet swiped down closes without the cover shooting back up', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('flying')), findsNothing);

    // Drag the sheet most of the way down by hand, then let go.
    final g = await tester.startGesture(tester.getCenter(find.byKey(const Key('target'))));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(0, 20));
      await tester.pump(_frame);
    }
    await g.up();
    var flew = false;
    for (var i = 0; i < 40; i++) {
      await tester.pump(_frame);
      if (find.byKey(const Key('flying')).evaluate().isNotEmpty) flew = true;
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('target')), findsNothing);
    expect(flew, isFalse);
    expect(CoverFlight.inAir.value, isNull);
  });

  testWidgets('the cover flight carries on as the loading skeleton gives way to the page', (tester) async {
    // The sheet's skeleton holds the cover; the page then takes it over in a
    // new place in the tree, the way the book sheet's does, under one key.
    final pageReady = ValueNotifier<bool>(false);
    final key = GlobalKey();
    Widget cover() => CoverFlightTarget(
          key: key,
          itemId: 'b1',
          borderRadius: 12,
          child: const SizedBox(width: 120, height: 120, key: Key('target')),
        );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Align(
            alignment: Alignment.topLeft,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                CoverFlight.launch(context, 'b1');
                showModalBottomSheet<void>(
                  context: context,
                  sheetAnimationStyle: Motion.sheet,
                  builder: (_) => SizedBox(
                    height: 300,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: pageReady,
                      builder: (_, ready, __) => ready
                          ? ListView(children: [Row(children: [cover()])])
                          : Column(children: [Row(children: [cover()])]),
                    ),
                  ),
                );
              },
              child: CoverFlightSource(
                itemId: 'b1',
                borderRadius: 10,
                flying: (_) => const ColoredBox(color: Colors.orange, key: Key('flying')),
                child: const SizedBox(width: 60, height: 90, key: Key('tile')),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('tile')));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const Key('flying')), findsOneWidget);

    pageReady.value = true;
    await tester.pump(_frame);
    expect(find.byKey(const Key('flying')), findsOneWidget, reason: 'the page cut the flight short');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('flying')), findsNothing);
    expect(opacityAbove(tester, const Key('target')), 1);

    // Closed by a tap outside, it still flies back to the tile.
    await tester.tapAt(const Offset(400, 20));
    var flewBack = false;
    for (var i = 0; i < 30; i++) {
      await tester.pump(_frame);
      if (find.byKey(const Key('flying')).evaluate().isNotEmpty) flewBack = true;
    }
    await tester.pumpAndSettle();
    expect(flewBack, isTrue);
    expect(CoverFlight.inAir.value, isNull);
  });

  testWidgets('the book sheet dragged down until it closes does not fly the cover back', (tester) async {
    // The book sheet is a draggable sheet that closes its route only once
    // dragged nearly off screen, so the route is still fully open when the
    // close starts, with the cover down at the bottom of the screen.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Align(
            alignment: Alignment.topLeft,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                CoverFlight.launch(context, 'b1');
                showStackableSheet<void>(
                  context: context,
                  initialChildSize: 0.85,
                  maxChildSize: 0.95,
                  builder: (_, sc) => ColoredBox(
                    color: Colors.white,
                    child: ListView(controller: sc, children: [
                      const SizedBox(height: 40),
                      Row(children: [target()]),
                      const SizedBox(height: 900),
                    ]),
                  ),
                );
              },
              child: CoverFlightSource(
                itemId: 'b1',
                borderRadius: 10,
                flying: (_) => const ColoredBox(color: Colors.orange, key: Key('flying')),
                child: const SizedBox(width: 60, height: 90, key: Key('tile')),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('flying')), findsNothing);

    final g = await tester.startGesture(tester.getCenter(find.byKey(const Key('target'))));
    var flew = false;
    for (var i = 0; i < 40 && find.byKey(const Key('target')).evaluate().isNotEmpty; i++) {
      await g.moveBy(const Offset(0, 30));
      await tester.pump(_frame);
      if (find.byKey(const Key('flying')).evaluate().isNotEmpty) flew = true;
    }
    await g.up();
    for (var i = 0; i < 40; i++) {
      await tester.pump(_frame);
      if (find.byKey(const Key('flying')).evaluate().isNotEmpty) flew = true;
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('target')), findsNothing);
    expect(flew, isFalse);
    expect(CoverFlight.inAir.value, isNull);
  });
}
