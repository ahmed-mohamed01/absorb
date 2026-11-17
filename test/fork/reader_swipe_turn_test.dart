import 'dart:math';

import 'package:absorb/widgets/fork/swipe_turn.dart';
import 'package:flutter_test/flutter_test.dart';

const _width = 400.0;
const _finger = 1;
const _left = -1.0;

Duration _ms(num ms) => Duration(microseconds: (ms * 1000).round());

/// A swipe of [_finger] through [moves] (ms, x), starting at the first.
ForkSwipeTurn _swipe(List<(num, double)> moves) {
  final (t0, x0) = moves.first;
  final swipe = ForkSwipeTurn(_finger, _ms(t0), x0);
  for (final (t, x) in moves.skip(1)) {
    swipe.track(_finger, _ms(t), x);
  }
  return swipe;
}

/// A leftward flick that brakes hard before the finger lifts: a curve
/// fitted to it can point backwards.
List<(num, double)> _braking(double k) => [
  for (var i = 0; i < 9; i++) (i * 8, 300 - 60 * (1 - exp(-k * i))),
];

void main() {
  group('ForkSwipeTurn', () {
    test('a short thumb flick that brakes before lifting turns the page', () {
      for (final k in [0.2, 0.3, 0.5]) {
        expect(
          _swipe(_braking(k)).turns(at: _ms(72), sign: _left, width: _width),
          isTrue,
          reason: 'k=$k',
        );
      }
      final stops = _swipe([(0, 300), (10, 280), (20, 262), (30, 255)]);
      expect(stops.turns(at: _ms(38), sign: _left, width: _width), isTrue);
    });

    test('a long slow drag turns the page', () {
      final slow = _swipe([
        for (var i = 0; i <= 40; i++) (i * 25, 300 - i * 2.5),
      ]);
      expect(slow.turns(at: _ms(1010), sign: _left, width: _width), isTrue);
    });

    test('a fast stroke turns the page however long it was held', () {
      final late = _swipe([(0, 300), (600, 300), (630, 285), (660, 265)]);
      expect(late.turns(at: _ms(668), sign: _left, width: _width), isTrue);
    });

    test('a short slow drag lays the page back down', () {
      final slow = _swipe([
        for (var i = 0; i <= 8; i++) (i * 100, 300 - i * 5),
      ]);
      expect(slow.turns(at: _ms(810), sign: _left, width: _width), isFalse);
    });

    test('a finger that came back before lifting lays the page down', () {
      final back = _swipe([
        (0, 300),
        (40, 240),
        (80, 200),
        (120, 215),
        (160, 240),
      ]);
      expect(back.turns(at: _ms(168), sign: _left, width: _width), isFalse);
    });

    test('a twitch too small to mean a turn does not turn it', () {
      final twitch = _swipe([(0, 300), (40, 286)]);
      expect(twitch.turns(at: _ms(300), sign: _left, width: _width), isFalse);
    });

    test('a cancelled touch never turns the page', () {
      final swipe = _swipe([(0, 300), (40, 200), (80, 100)]);
      expect(
        swipe.turns(at: _ms(88), sign: _left, width: _width, cancelled: true),
        isFalse,
      );
    });

    test('turning right works the same as turning left', () {
      final right = _swipe([(0, 100), (10, 120), (20, 138), (30, 145)]);
      expect(right.turns(at: _ms(38), sign: 1, width: _width), isTrue);
      expect(right.turns(at: _ms(38), sign: _left, width: _width), isFalse);
    });

    test('another finger on the screen does not change the result', () {
      final swipe = _swipe([(0, 300), (40, 290)]);
      // A thumb steadying the phone, far to the right, then far to the left.
      swipe.track(2, _ms(50), 380);
      swipe.track(2, _ms(60), 20);
      expect(swipe.turns(at: _ms(600), sign: _left, width: _width), isFalse);

      final flick = _swipe([(0, 300), (10, 280), (20, 262), (30, 255)]);
      flick.track(2, _ms(32), 395);
      expect(flick.turns(at: _ms(38), sign: _left, width: _width), isTrue);
    });
  });
}
