import 'package:absorb/widgets/fork/player_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _card = Rect.fromLTWH(12, 500, 776, 64);
const _cover = Rect.fromLTWH(20, 508, 48, 48);

class _Player extends ForkPlayerRoute {
  _Player({super.openAt, super.openVelocity})
      : super(
          collapseFrom: () => const ForkPlayerAnchor(
            card: _card,
            cover: _cover,
            radius: 10,
            coverImage: ColoredBox(color: Colors.red, key: Key('flying')),
          ),
        );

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
        builder: (context) => Center(
          child: SizedBox(
            key: forkPlayerCoverKey(context),
            width: 300,
            height: 300,
            child: const ColoredBox(color: Colors.blue),
          ),
        ),
      );
}

Future<NavigatorState> _app(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('below'))));
  return tester.state<NavigatorState>(find.byType(Navigator));
}

void main() {
  testWidgets('the cover flies from the card to the player\'s cover and is gone at rest',
      (tester) async {
    final nav = await _app(tester);
    final route = _Player();
    nav.push(route);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final early = tester.getRect(find.byKey(const Key('flying')));
    expect((early.center - _cover.center).distance, lessThan(80));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('flying')), findsNothing);
    expect(tester.takeException(), isNull);

    // Closing flies it back to the card.
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    final late = tester.getRect(find.byKey(const Key('flying')));
    expect((late.center - _cover.center).distance, lessThan(120));
    await tester.pumpAndSettle();
    expect(nav.canPop(), isFalse);
  });

  testWidgets('a swipe hands over at its point and the route carries on', (tester) async {
    final nav = await _app(tester);
    final route = _Player(openAt: 0.45, openVelocity: 2);
    nav.push(route);
    await tester.pump();
    expect(route.animation!.value, greaterThan(0.44));
    expect(nav.userGestureInProgress, isTrue);
    await tester.pumpAndSettle();
    expect(route.animation!.value, 1);
    expect(nav.userGestureInProgress, isFalse);
    expect(find.byKey(const Key('flying')), findsNothing);
  });

  testWidgets('the flying cover never dips below the card while opening', (tester) async {
    final nav = await _app(tester);
    nav.push(_Player());
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final f = find.byKey(const Key('flying'));
      if (f.evaluate().isEmpty) break;
      expect(tester.getRect(f).top, lessThanOrEqualTo(_cover.top + 1));
    }
    await tester.pumpAndSettle();
  });
}
