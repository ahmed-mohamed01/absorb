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
  Widget buildPage(
    BuildContext context,
    Animation<double> a,
    Animation<double> b,
  ) => Builder(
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
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: Text('below'))),
  );
  return tester.state<NavigatorState>(find.byType(Navigator));
}

var _showCard = true;

/// A player the finger can drag closed, as the real one's hooks do.
class _DragPlayer extends ForkPlayerRoute {
  _DragPlayer()
    : super(
        collapseFrom: () => _showCard
            ? const ForkPlayerAnchor(
                card: _card,
                cover: _cover,
                radius: 10,
                coverImage: SizedBox(),
              )
            : null,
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
  Widget buildPage(BuildContext c, Animation<double> a, Animation<double> b) =>
      Builder(
        builder: (context) => GestureDetector(
          onVerticalDragStart: (_) => forkPlayerDragStart(context),
          onVerticalDragUpdate: (d) => forkPlayerDragUpdate(context, d),
          onVerticalDragEnd: (d) {
            if (forkPlayerDragEnd(context, d)) Navigator.of(context).pop();
          },
          onVerticalDragCancel: () => forkPlayerDragCancel(context),
          child: const ColoredBox(color: Colors.blue, child: SizedBox.expand()),
        ),
      );
}

double _frameHeight(WidgetTester t) {
  final s = find.byWidgetPredicate(
    (w) =>
        w is DecoratedBox && (w.decoration as BoxDecoration).boxShadow != null,
  );
  return s.evaluate().isEmpty ? -1 : t.getRect(s.first).height;
}

void main() {
  testWidgets(
    'the cover flies from the card to the player\'s cover and is gone at rest',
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
    },
  );

  testWidgets('a swipe hands over at its point and the route carries on', (
    tester,
  ) async {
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

  testWidgets('the flying cover never dips below the card while opening', (
    tester,
  ) async {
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

  testWidgets('the moving frame clips its content to rounded corners', (
    tester,
  ) async {
    final nav = await _app(tester);
    nav.push(_Player());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final clip = find.byWidgetPredicate(
      (w) => w is ClipRRect && w.clipper != null,
    );
    expect(clip, findsOneWidget);
    final size = tester.getSize(clip);
    // A clipper replaces borderRadius, so the corners must come from it.
    final rrect = tester.widget<ClipRRect>(clip).clipper!.getClip(size);
    expect(rrect.tlRadiusX, greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'closing keeps the frame filled until it has nearly landed on the card',
    (tester) async {
      final nav = await _app(tester);
      final route = _Player();
      nav.push(route);
      await tester.pumpAndSettle();
      nav.pop();
      await tester.pump();
      final fill = find.descendant(
        of: find.byWidgetPredicate((w) => w is ClipRRect && w.clipper != null),
        matching: find.byType(ColoredBox),
      );
      var checked = 0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final shadow = find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              (w.decoration as BoxDecoration).boxShadow != null,
        );
        if (fill.evaluate().isEmpty || shadow.evaluate().isEmpty) continue;
        final frame = tester.getRect(shadow.first);
        if (frame.height < _card.height * 1.5) continue;
        // An empty outline, the card and page showing through a frame still
        // far bigger than the card, read as a glitch on the phone.
        expect(
          tester.widget<ColoredBox>(fill.first).color.a,
          1.0,
          reason: 'frame $frame',
        );
        checked++;
      }
      expect(checked, greaterThan(3));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'the frame leaves no edge or shadow of its own on the card as it lands',
    (tester) async {
      final nav = await _app(tester);
      nav.push(_Player());
      await tester.pumpAndSettle();
      nav.pop();
      await tester.pump();
      var checked = 0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final boxes = tester.widgetList<DecoratedBox>(
          find.byType(DecoratedBox),
        );
        final shadow = find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              (w.decoration as BoxDecoration).boxShadow != null,
        );
        if (shadow.evaluate().isEmpty) continue;
        if (tester.getRect(shadow.first).height > _card.height * 1.05) continue;
        // Drawn over the card's own edge, the frame's doubled it, and the card
        // looked to dim once the player was gone.
        for (final b in boxes) {
          final d = b.decoration;
          if (d is! BoxDecoration) continue;
          final border = d.border;
          if (border is Border) expect(border.top.color.a, lessThan(0.06));
          for (final s in d.boxShadow ?? const <BoxShadow>[]) {
            expect(s.color.a, lessThan(0.06));
          }
        }
        checked++;
      }
      expect(checked, greaterThan(0));
      await tester.pumpAndSettle();
    },
  );

  for (final openAt in [null, 0.45]) {
    testWidgets(
      'closed mid-open (openAt $openAt), it carries on without a jump',
      (tester) async {
        final nav = await _app(tester);
        nav.push(_Player(openAt: openAt, openVelocity: 2));
        await tester.pump();
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        var last = _frameHeight(tester);
        expect(last, greaterThan(_card.height * 2));
        nav.pop();
        await tester.pump();
        // Each frame of the close moves the frame a little, never most of the
        // way at once (it fell from 560 to 104 px in one frame).
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          final h = _frameHeight(tester);
          if (h < 0) break;
          expect(last - h, lessThan(120), reason: 'frame $i: $last -> $h');
          last = h;
        }
        await tester.pumpAndSettle();
        expect(nav.canPop(), isFalse);
        expect(nav.userGestureInProgress, isFalse);
      },
    );
  }

  testWidgets('the first drag step is scaled by the card it closes into', (
    tester,
  ) async {
    final nav = await _app(tester);
    // Opened with nothing to morph from (the card was hidden): drop-and-fade.
    _showCard = false;
    addTearDown(() => _showCard = true);
    final route = _DragPlayer();
    nav.push(route);
    await tester.pumpAndSettle();
    _showCard = true;
    final g = await tester.startGesture(const Offset(400, 100));
    await tester.pump();
    await g.moveBy(const Offset(0, 30));
    await tester.pump();
    final first = 1 - route.animation!.value;
    await g.moveBy(const Offset(0, 30));
    await tester.pump();
    final second = 1 - route.animation!.value - first;
    // Both 30 px steps move the player the same share (it was a third of
    // the way in one frame).
    expect(first, lessThan(second * 2.5));
    await g.moveBy(const Offset(0, 300));
    await g.up();
    await tester.pumpAndSettle();
    expect(nav.canPop(), isFalse);
    expect(nav.userGestureInProgress, isFalse);
  });
}
