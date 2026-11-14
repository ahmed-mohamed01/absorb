import 'package:absorb/services/player_settings.dart';
import 'package:absorb/widgets/fork/cover_flight.dart';
import 'package:absorb/widgets/fork/motion.dart';
import 'package:absorb/widgets/fork/press_scale.dart';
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
    CoverFlight.inAir.value = null;
  });
  tearDown(() => PlayerSettings.einkMode = false);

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

  testWidgets('a sheet cover built late shows from its first frame', (tester) async {
    targetDelay = const Duration(milliseconds: 150);
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pump();
    while (find.byKey(const Key('target')).evaluate().isEmpty) {
      await tester.pump(_frame);
    }
    expect(opacityAbove(tester, const Key('target')), 1);
    expect(find.byKey(const Key('flying')), findsNothing);
    await tester.pumpAndSettle();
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
}
