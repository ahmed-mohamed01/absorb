import 'package:absorb/widgets/fork/back_gesture.dart';
import 'package:absorb/widgets/fork/cover_flight.dart';
import 'package:absorb/widgets/fork/motion.dart';
import 'package:absorb/widgets/fork/player_route.dart';
import 'package:absorb/widgets/fork/press_scale.dart';
import 'package:absorb/widgets/fork/still_blur.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Player extends ForkPlayerRoute {
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  bool get opaque => true;

  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) =>
      Builder(
        builder: (context) => GestureDetector(
          onVerticalDragStart: (_) => forkPlayerDragStart(context),
          onVerticalDragUpdate: (d) => forkPlayerDragUpdate(context, d),
          onVerticalDragEnd: (d) {
            if (forkPlayerDragEnd(context, d)) Navigator.pop(context);
          },
          child: const ColoredBox(color: Colors.blue, child: SizedBox.expand()),
        ),
      );
}

Future<void> _backGesture(WidgetTester tester, String method, [double progress = 0]) async {
  final args = <String, Object?>{
    'touchOffset': <double>[5, 300],
    'progress': progress,
    'swipeEdge': 0,
  };
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    const StandardMethodCodec().encodeMethodCall(MethodCall(method, method.contains('start') || method.contains('update') ? args : null)),
    (_) {},
  );
}

const _bouncy = SpringCurve(bounce: 0.25);

void main() {
  group('SpringCurve', () {
    test('starts at 0 and ends at 1', () {
      for (final c in [Motion.slide, _bouncy]) {
        expect(c.transform(0), 0);
        expect(c.transform(1), 1);
      }
    });

    test('without bounce never overshoots and has nearly settled at 90%', () {
      var last = 0.0;
      for (var i = 1; i < 100; i++) {
        final v = Motion.slide.transform(i / 100);
        expect(v, greaterThanOrEqualTo(last));
        expect(v, lessThanOrEqualTo(1));
        last = v;
      }
      expect(Motion.slide.transform(0.9), greaterThan(0.99));
    });

    test('with bounce goes past 1 and comes back', () {
      final values = [for (var i = 1; i < 100; i++) _bouncy.transform(i / 100)];
      expect(values.reduce((a, b) => a > b ? a : b), greaterThan(1));
      expect((_bouncy.transform(0.99) - 1).abs(), lessThan(0.01));
    });
  });

  group('full player swipe', () {
    Future<NavigatorState> open(WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('below'))));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(_Player());
      await tester.pumpAndSettle();
      return nav;
    }

    testWidgets('follows the finger and shows the screen behind', (tester) async {
      await open(tester);
      final gesture = await tester.startGesture(const Offset(400, 200));
      await gesture.moveBy(const Offset(0, 20));
      await gesture.moveBy(const Offset(0, 25));
      await tester.pump();
      expect(find.text('below'), findsOneWidget);
      // Half of the close's 15% drop (90 of 600), under the finger, half faded.
      expect(tester.getTopLeft(find.byType(ColoredBox).last).dy, closeTo(45, 1));
      final fade = tester.widget<Opacity>(find.ancestor(of: find.byType(ColoredBox).last, matching: find.byType(Opacity)).first);
      expect(fade.opacity, closeTo(0.5, 0.02));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a short slow drag springs back', (tester) async {
      final nav = await open(tester);
      await tester.timedDrag(find.byType(ColoredBox).last, const Offset(0, 30), const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(nav.canPop(), isTrue);
      expect(tester.getTopLeft(find.byType(ColoredBox).last).dy, 0);
      expect(nav.userGestureInProgress, isFalse);
    });

    testWidgets('a flick down closes it', (tester) async {
      final nav = await open(tester);
      await tester.fling(find.byType(ColoredBox).last, const Offset(0, 150), 1500);
      await tester.pumpAndSettle();
      expect(nav.canPop(), isFalse);
      expect(nav.userGestureInProgress, isFalse);
    });
  });

  group('Android back gesture', () {
    Future<NavigatorState> open(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(
          pageTransitionsTheme: const PageTransitionsTheme(builders: {
            TargetPlatform.android: ForkPageTransitionsBuilder(),
          }),
        ),
        home: const Scaffold(body: Text('first')),
      ));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('second'))));
      await tester.pumpAndSettle();
      return nav;
    }

    testWidgets('slides the page with the swipe and pops on release', (tester) async {
      final nav = await open(tester);
      await _backGesture(tester, 'startBackGesture');
      await _backGesture(tester, 'updateBackGestureProgress', 0.5);
      await tester.pump();
      expect(find.text('first'), findsOneWidget);
      expect(tester.getTopLeft(find.text('second')).dx, greaterThan(200));
      await _backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('second'), findsNothing);
      expect(nav.userGestureInProgress, isFalse);
    });

    testWidgets('puts the page back when the swipe is cancelled', (tester) async {
      final nav = await open(tester);
      await _backGesture(tester, 'startBackGesture');
      await _backGesture(tester, 'updateBackGestureProgress', 0.4);
      await tester.pump();
      await _backGesture(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('second'), findsOneWidget);
      expect(tester.getTopLeft(find.text('second')).dx, 0);
      expect(nav.userGestureInProgress, isFalse);
    });
  });

  testWidgets('a pressed tile dips and springs back', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: PressScale(behavior: HitTestBehavior.opaque, onTap: () => taps++, child: const SizedBox(width: 100, height: 100, key: Key('tile'))),
      ),
    ));
    final gesture = await tester.startGesture(tester.getCenter(find.byKey(const Key('tile'))));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 100));
    final pressed = tester.widget<ScaleTransition>(find.descendant(of: find.byType(PressScale), matching: find.byType(ScaleTransition))).scale.value;
    expect(pressed, lessThan(0.98));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<ScaleTransition>(find.descendant(of: find.byType(PressScale), matching: find.byType(ScaleTransition))).scale.value, closeTo(1, 0.001));
    expect(taps, 1);
  });

  testWidgets('a still blur draws and redraws when its child changes', (tester) async {
    Widget blur(Color c) => MaterialApp(
          home: Center(
            child: SizedBox(width: 100, height: 100, child: StillBlur(sigma: 10, child: ColoredBox(color: c))),
          ),
        );
    await tester.pumpWidget(blur(Colors.red));
    await tester.pumpWidget(blur(Colors.green));
    expect(tester.takeException(), isNull);
  });

  group('cover flight', () {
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
                      builder: (_) => const SizedBox(
                        height: 300,
                        child: Center(
                          child: CoverFlightTarget(
                            itemId: 'b1',
                            borderRadius: 12,
                            child: SizedBox(width: 120, height: 120, key: Key('target')),
                          ),
                        ),
                      ),
                    );
                  },
                  behavior: HitTestBehavior.opaque,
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
        );

    double opacityAbove(WidgetTester tester, Key key) => tester
        .widget<Opacity>(find.ancestor(of: find.byKey(key), matching: find.byType(Opacity)).first)
        .opacity;

    testWidgets('flies to the sheet, lands, and flies back on close', (tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.byKey(const Key('tile')));
      await tester.pump(); // sheet's first frame
      await tester.pump(); // flight inserted
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('flying')), findsOneWidget);
      expect(opacityAbove(tester, const Key('target')), 0);
      expect(opacityAbove(tester, const Key('tile')), 0);

      await tester.pumpAndSettle();
      expect(find.byKey(const Key('flying')), findsNothing);
      expect(opacityAbove(tester, const Key('target')), 1);
      expect(opacityAbove(tester, const Key('tile')), 1);
      expect(CoverFlight.inAir.value, isNull);

      Navigator.of(tester.element(find.byKey(const Key('target')))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('flying')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('flying')), findsNothing);
      expect(opacityAbove(tester, const Key('tile')), 1);
      expect(CoverFlight.inAir.value, isNull);
    });
  });
}
