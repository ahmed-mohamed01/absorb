import 'package:absorb/widgets/fork/mini_player.dart';
import 'package:flutter/widgets.dart';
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

  test('a buffering cast counts as playing', () {
    expect(forkCastAudible(playing: true, buffering: false), isTrue);
    expect(forkCastAudible(playing: false, buffering: true), isTrue);
    expect(forkCastAudible(playing: false, buffering: false), isFalse);
  });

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

  testWidgets('the bottom layers give the page the hidden card\'s room back', (
    tester,
  ) async {
    final shown = AnimationController(vsync: const TestVSync(), value: 1);
    addTearDown(shown.dispose);
    Widget layers(double cardHeight) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ForkBottomLayers(
          shown: shown,
          card: SizedBox(height: cardHeight),
          nav: const SizedBox(height: 80),
        ),
      ),
    );
    await tester.pumpWidget(layers(76));
    expect(tester.getSize(find.byType(ForkBottomLayers)).height, 156);
    await tester.pumpWidget(layers(0));
    expect(tester.getSize(find.byType(ForkBottomLayers)).height, 80);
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
