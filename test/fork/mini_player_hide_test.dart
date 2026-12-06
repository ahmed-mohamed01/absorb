import 'package:absorb/widgets/fork/mini_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('opening an ebook hides the mini player only with nothing playing', () {
    expect(forkMiniPlayerHidesForReading(playing: false), isTrue);
    expect(forkMiniPlayerHidesForReading(playing: true), isFalse);
  });

  test(
    'a hidden mini player returns when audio starts, not while it plays',
    () {
      expect(forkMiniPlayerReturns(wasPlaying: false, playing: true), isTrue);
      // Swiped away mid-play: it stays away until playback starts again.
      expect(forkMiniPlayerReturns(wasPlaying: true, playing: true), isFalse);
      expect(forkMiniPlayerReturns(wasPlaying: true, playing: false), isFalse);
      expect(forkMiniPlayerReturns(wasPlaying: false, playing: false), isFalse);
    },
  );

  test('a sideways swipe clears when thrown its way or past a third', () {
    // Flicked fast the way it moved.
    expect(forkSwipeClears(x: 20, vx: 900, width: 400), isTrue);
    expect(forkSwipeClears(x: -20, vx: -900, width: 400), isTrue);
    // Fast, but back toward the middle: it settles.
    expect(forkSwipeClears(x: 20, vx: -900, width: 400), isFalse);
    // Slow: only past 35% of the width.
    expect(forkSwipeClears(x: 150, vx: 0, width: 400), isTrue);
    expect(forkSwipeClears(x: 100, vx: 300, width: 400), isFalse);
  });

  test('a swipe down hides when flicked or past 40%', () {
    expect(forkSwipeHides(hide: 0.1, v: 2.5), isTrue);
    expect(forkSwipeHides(hide: 0.5, v: 0), isTrue);
    // Past 40%, but flicked back up.
    expect(forkSwipeHides(hide: 0.5, v: -3), isFalse);
    expect(forkSwipeHides(hide: 0.3, v: 1), isFalse);
  });

  testWidgets(
    'the card floats over the page, which clears it, and takes touches there',
    (tester) async {
      final shown = AnimationController(vsync: const TestVSync(), value: 1);
      addTearDown(shown.dispose);
      var taps = 0;
      Widget layers(double cardHeight) => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ForkBottomLayers(
            shown: shown,
            card: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: SizedBox(height: cardHeight),
            ),
            nav: const SizedBox(height: 80),
          ),
        ),
      );
      await tester.pumpWidget(layers(76));
      // Only the bar takes room; the page runs on under the card.
      expect(tester.getSize(find.byType(ForkBottomLayers)).height, 80);
      await tester.pump();
      expect(forkMiniPlayerClearance.value, 76);
      // The card, above the box, still takes a tap.
      final bar = tester.getTopLeft(find.byType(ForkBottomLayers));
      await tester.tapAt(bar + const Offset(200, -38));
      expect(taps, 1);
      // Hidden, the page gets the room back.
      await tester.pumpWidget(layers(0));
      await tester.pump();
      expect(forkMiniPlayerClearance.value, 0);
    },
  );

  testWidgets(
    'with the floating pill, scrolling slides the card away under the bar, '
    'which stays, and the card leaves taps, room and screen readers',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final card = AnimationController(vsync: const TestVSync(), value: 1);
      addTearDown(card.dispose);
      var cardTaps = 0;
      var barTaps = 0;
      final cardKey = GlobalKey();
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ForkBottomLayers(
            shown: kAlwaysCompleteAnimation,
            cardShown: card,
            card: Semantics(
              label: 'mini player',
              child: GestureDetector(
                key: cardKey,
                behavior: HitTestBehavior.opaque,
                onTap: () => cardTaps++,
                child: const SizedBox(height: 76),
              ),
            ),
            nav: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => barTaps++,
              child: const SizedBox(height: 80),
            ),
          ),
        ),
      ));
      await tester.pump();
      final bar = tester.getTopLeft(find.byType(ForkBottomLayers));
      await tester.tapAt(bar + const Offset(200, -38));
      expect(cardTaps, 1);
      expect(find.semantics.byLabel('mini player'), findsOneWidget);
      expect(forkMiniPlayerClearance.value, 76);

      // Half hidden: the card has slid half its way (78 of 156) and is over
      // the bar, which takes the tap.
      card.value = 0.5;
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(cardKey)).dy, bar.dy - 76 + 78);
      await tester.tapAt(bar + const Offset(200, 10));
      expect((cardTaps, barTaps), (1, 1));

      // Scrolled away: below the screen, out of reach and unread; the bar
      // keeps its height, and things over the card drop with it.
      card.value = 0;
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(cardKey)).dy, bar.dy + 80);
      await tester.tapAt(bar + const Offset(200, -38));
      expect(cardTaps, 1);
      expect(find.semantics.byLabel('mini player'), findsNothing);
      expect(tester.getSize(find.byType(ForkBottomLayers)).height, 80);
      expect(forkMiniPlayerClearance.value, 0);
      semantics.dispose();
    },
  );

  group('the phone shell with the card over its pages', () {
    late AnimationController shown;
    var rooms = <double>[];
    var builds = 0;
    final layersKey = GlobalKey();
    final cardHeight = ValueNotifier<double>(0);

    setUp(() {
      shown = AnimationController(vsync: const TestVSync(), value: 1);
      rooms = [];
      builds = 0;
      cardHeight.value = 0;
    });
    tearDown(() => shown.dispose());

    Widget shell({bool wrapped = false}) {
      Widget layers = ForkBottomLayers(
        key: layersKey,
        shown: shown,
        card: ValueListenableBuilder<double>(
          valueListenable: cardHeight,
          builder: (_, h, _) => SizedBox(height: h),
        ),
        nav: const SizedBox(height: 80),
      );
      if (wrapped) layers = KeyedSubtree(child: layers);
      return MaterialApp(
        theme: ThemeData(
          snackBarTheme: const SnackBarThemeData(
            behavior: SnackBarBehavior.floating,
          ),
        ),
        home: forkShellScaffold(
          body: Builder(
            builder: (context) {
              builds++;
              rooms.add(forkCardRoom(context));
              return ForkStackOverCard(
                children: [
                  const SizedBox.expand(),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 12,
                    child: SizedBox(key: Key('pill'), height: 40),
                  ),
                ],
              );
            },
          ),
          bottomNavigationBar: layers,
        ),
      );
    }

    double pillGap(WidgetTester tester) =>
        tester.getTopLeft(find.byType(ForkBottomLayers)).dy -
        tester.getBottomLeft(find.byKey(const Key('pill'))).dy;

    testWidgets('floating switchers follow the card and pages rebuild once', (
      tester,
    ) async {
      await tester.pumpWidget(shell());
      await tester.pump();
      expect(pillGap(tester), 12);
      final before = builds;
      // The card grows in over a few frames: the switcher rides on it each
      // frame, the page itself rebuilds once, for the whole card's room.
      // Its own 12 dp margin goes into the rise, so it sits on the card's
      // room, the card's own gap away.
      for (final h in [20.0, 50.0, 76.0]) {
        cardHeight.value = h;
        await tester.pump();
        await tester.pump();
        expect(pillGap(tester), h);
      }
      expect(builds - before, 1);
      expect(rooms.last, 76);
      // Slid away with the nav: the switcher comes down with it.
      shown.value = 0;
      await tester.pump();
      await tester.pump();
      expect(pillGap(tester), 12);
    });

    testWidgets('hidden switchers slide off the page and take no taps', (
      tester,
    ) async {
      var taps = 0;
      Widget page(bool hide) => MaterialApp(
        home: SizedBox(
          height: 400,
          child: ForkStackOverCard(
            hide: hide,
            children: [
              const SizedBox.expand(),
              Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: GestureDetector(
                  onTap: () => taps++,
                  child: const ColoredBox(
                    key: Key('pill'),
                    color: Color(0xFF000000),
                    child: SizedBox(height: 40),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(page(false));
      final shownTop = tester.getTopLeft(find.byKey(const Key('pill'))).dy;
      await tester.tap(find.byKey(const Key('pill')));
      expect(taps, 1);

      await tester.pumpWidget(page(true));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(const Key('pill'))).dy,
        greaterThan(shownTop + 52),
      );
      await tester.tap(find.byKey(const Key('pill')), warnIfMissed: false);
      expect(taps, 1);

      await tester.pumpWidget(page(false));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const Key('pill'))).dy, shownTop);
    });

    testWidgets('snack bars show above the card', (tester) async {
      cardHeight.value = 76;
      await tester.pumpWidget(shell());
      await tester.pump();
      final context = tester.element(find.byKey(const Key('pill')));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Hi')));
      await tester.pumpAndSettle();
      final cardTop = tester.getTopLeft(find.byType(ForkBottomLayers)).dy - 76;
      expect(
        tester.getBottomLeft(find.byType(SnackBar)).dy,
        lessThanOrEqualTo(cardTop),
      );
    });

    testWidgets('moved within a frame, the card keeps its room', (
      tester,
    ) async {
      cardHeight.value = 76;
      await tester.pumpWidget(shell());
      await tester.pump();
      expect(forkMiniPlayerClearance.value, 76);
      await tester.pumpWidget(shell(wrapped: true));
      await tester.pump();
      expect(forkMiniPlayerClearance.value, 76);
      expect(rooms.last, 76);
    });
  });

  testWidgets('a swipe keeps its finger while the card moves under it', (
    tester,
  ) async {
    final hide = AnimationController(vsync: const TestVSync());
    final slide = AnimationController.unbounded(vsync: const TestVSync());
    addTearDown(hide.dispose);
    addTearDown(slide.dispose);
    var updates = 0;
    var ended = false;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(400, 800)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: ForkCardMotion(
              hide: hide,
              slide: slide,
              drop: 38,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (d) {
                  updates++;
                  slide.value += d.primaryDelta!;
                },
                onHorizontalDragEnd: (_) => ended = true,
                child: const SizedBox(key: Key('card'), width: 300, height: 64),
              ),
            ),
          ),
        ),
      ),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('card'))),
    );
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    await g.up();
    await tester.pump();
    expect(updates, greaterThan(3));
    expect(ended, isTrue);
  });
}
