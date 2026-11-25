import 'package:absorb/widgets/fork/back_gesture.dart';
import 'package:absorb/widgets/fork/follow_playback.dart';
import 'package:absorb/widgets/fork/player_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Player extends ForkPlayerRoute {
  _Player({this.pops = true, this.viaOr = false});
  final bool pops;

  /// Ends the swipe the way the full player does, through
  /// [forkPlayerDragEndOr] followed by a `maybePop`.
  final bool viaOr;

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  bool get opaque => true;

  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) => Builder(
        builder: (context) => GestureDetector(
          onVerticalDragStart: (_) => forkPlayerDragStart(context),
          onVerticalDragUpdate: (d) => forkPlayerDragUpdate(context, d),
          onVerticalDragEnd: (d) {
            if (viaOr) {
              if (forkPlayerDragEndOr(context, d, true)) Navigator.of(context).maybePop();
            } else if (forkPlayerDragEnd(context, d) && pops) {
              Navigator.pop(context);
            }
          },
          child: const ColoredBox(color: Colors.blue, child: SizedBox.expand()),
        ),
      );
}

Future<NavigatorState> _app(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: ForkPageTransitionsBuilder(),
      }),
    ),
    home: const Scaffold(body: Text('below')),
  ));
  return tester.state<NavigatorState>(find.byType(Navigator));
}

Future<void> _drag(WidgetTester tester, TestGesture g, double dy, int steps) async {
  for (var i = 0; i < steps; i++) {
    await g.moveBy(Offset(0, dy));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _back(WidgetTester tester, String method, [double progress = 0]) async {
  final args = <String, Object?>{'touchOffset': <double>[5, 300], 'progress': progress, 'swipeEdge': 0};
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, method.contains('start') || method.contains('update') ? args : null)),
    (_) {},
  );
}

void main() {
  testWidgets('dragging the player all the way down and letting go closes it cleanly', (tester) async {
    final nav = await _app(tester);
    nav.push(_Player());
    await tester.pumpAndSettle();
    final g = await tester.startGesture(const Offset(400, 50));
    await _drag(tester, g, 50, 30); // well past the bottom
    await tester.pump(const Duration(milliseconds: 500)); // finger rests, no speed
    await g.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(nav.canPop(), isFalse);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('a swipe ended through forkPlayerDragEndOr pops at once, at the finger speed', (tester) async {
    final nav = await _app(tester);
    final route = _Player(viaOr: true);
    nav.push(route);
    await tester.pumpAndSettle();
    final g = await tester.startGesture(const Offset(400, 100));
    await _drag(tester, g, 30, 3);
    await g.moveBy(const Offset(0, 60), timeStamp: const Duration(milliseconds: 60));
    await g.up(timeStamp: const Duration(milliseconds: 70));
    // Popped there and then, not a turn later after springing back.
    expect(route.isActive, isFalse);
    final before = route.animation!.value;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    // Still the finger's exit (held as a gesture), heading out.
    expect(nav.userGestureInProgress, isTrue);
    expect(route.animation!.value, lessThan(before));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(nav.canPop(), isFalse);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('a grab while the player is still opening is ignored', (tester) async {
    final nav = await _app(tester);
    nav.push(_Player());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final g = await tester.startGesture(const Offset(400, 100));
    await _drag(tester, g, 40, 20);
    await g.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(nav.canPop(), isTrue);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('a pop from elsewhere during a swipe closes the player', (tester) async {
    final nav = await _app(tester);
    nav.push(_Player());
    await tester.pumpAndSettle();
    final g = await tester.startGesture(const Offset(400, 200));
    await _drag(tester, g, 40, 2);
    nav.pop();
    await tester.pump(const Duration(milliseconds: 50));
    await _drag(tester, g, -5, 2);
    await g.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ColoredBox), findsNothing);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('a swipe whose caller decides not to close springs back', (tester) async {
    final nav = await _app(tester);
    nav.push(_Player(pops: false));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ColoredBox).last, const Offset(0, 150), 1500);
    await tester.pumpAndSettle();
    expect(nav.canPop(), isTrue);
    expect(tester.getTopLeft(find.byType(ColoredBox).last).dy, 0);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('the app tearing down mid back swipe or mid player exit is clean', (tester) async {
    for (final player in [false, true]) {
      final nav = await _app(tester);
      if (player) {
        nav.push(_Player());
        await tester.pumpAndSettle();
        await tester.fling(find.byType(ColoredBox).last, const Offset(0, 150), 1500);
      } else {
        nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('second'))));
        await tester.pumpAndSettle();
        await _back(tester, 'startBackGesture');
        await _back(tester, 'updateBackGestureProgress', 0.5);
        await tester.pump();
        await _back(tester, 'commitBackGesture');
      }
      await tester.pump(const Duration(milliseconds: 30));
      expect(nav.userGestureInProgress, isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a player removed mid-exit ends the gesture', (tester) async {
    final nav = await _app(tester);
    final route = _Player();
    nav.push(route);
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ColoredBox).last, const Offset(0, 150), 1500);
    await tester.pump(const Duration(milliseconds: 30));
    nav.removeRoute(route);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(nav.userGestureInProgress, isFalse);
  });

  testWidgets('the full player follows playback to another book in place', (tester) async {
    final playing = ValueNotifier<String?>('b1');
    var built = 0;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: ForkFollowPlayback(
        playback: playing,
        playingKey: () => playing.value,
        item: const {'id': 'shown'},
        playing: () {
          final key = playing.value!;
          final dash = key.indexOf('-');
          return dash < 0
              ? {'id': key}
              : {'id': key.substring(0, dash), 'recentEpisode': {'id': key.substring(dash + 1)}};
        },
        builder: (item) {
          built++;
          return Text(forkItemKeyOf(item), key: ValueKey(forkItemKeyOf(item)));
        },
      ),
    ));
    // Opened on an item other than the loaded one: kept until playback moves.
    expect(find.text('shown'), findsOneWidget);
    playing.value = 'b2';
    await tester.pump();
    expect(find.text('b2'), findsOneWidget);
    // Another episode of the same show is another item.
    playing.value = 'show-ep1';
    await tester.pump();
    expect(find.text('show-ep1'), findsOneWidget);
    // Nothing loaded: left for the card to close the player.
    final before = built;
    playing.value = null;
    await tester.pump();
    expect(find.text('show-ep1'), findsOneWidget);
    expect(built, before);
    expect(tester.takeException(), isNull);
  });
}
