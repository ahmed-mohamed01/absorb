/// Judges whether a sideways swipe on the reader turns the page once the
/// finger lifts. Plain Dart, so the rule can be tested without a device.
///
/// Only the finger that started the swipe counts: a second finger resting
/// on the screen, or lifting first, never moves the result.
class ForkSwipeTurn {
  ForkSwipeTurn(this.pointer, Duration at, double x)
    : _downAt = at,
      _startX = x,
      _lastX = x,
      _minX = x,
      _maxX = x {
    _samples.add((at, x));
  }

  /// The finger being followed.
  final int pointer;
  final Duration _downAt;
  final double _startX;
  double _lastX;
  double _minX;
  double _maxX;
  final List<(Duration, double)> _samples = [];

  // How far back the speed is read: long enough that a thumb braking just
  // before it lifts still shows the way it was going.
  static const _window = Duration(milliseconds: 100);

  /// Adds a position of [from]; other fingers are ignored.
  void track(int from, Duration at, double x) {
    if (from != pointer) return;
    _lastX = x;
    if (x < _minX) _minX = x;
    if (x > _maxX) _maxX = x;
    _samples.add((at, x));
    while (_samples.length > 2 && at - _samples.first.$1 > _window * 2) {
      _samples.removeAt(0);
    }
  }

  /// Whether the page turns when the finger lifts at [at]. [sign] is -1 when
  /// the page turns as the finger moves left, 1 when it turns moving right.
  ///
  /// The lift itself is not tracked: on Android it repeats the last move,
  /// and a finger that stopped dead before lifting still meant to go on.
  bool turns({
    required Duration at,
    required double sign,
    required double width,
    bool cancelled = false,
  }) {
    if (cancelled) return false;
    final moved = (_lastX - _startX) * sign;
    // Speed is distance over time across the window, not a fitted slope, so
    // its direction is the way the finger really went: a curve fitted to a
    // thumb that brakes hard can point backwards.
    var speed = 0.0;
    final (lastAt, _) = _samples.last;
    if (at - lastAt < _window) {
      final from = _samples.firstWhere(
        (s) => lastAt - s.$1 <= _window,
        orElse: () => _samples.last,
      );
      final ms = (lastAt - from.$1).inMicroseconds / 1000;
      if (ms > 0) speed = (_lastX - from.$2) * sign / ms * 1000;
    }
    final furthest = ((sign < 0 ? _minX : _maxX) - _startX) * sign;
    // A finger that went some way back before lifting lays the page down.
    if (speed < -150 && furthest - moved > 12) return false;
    final quick =
        at - _downAt < const Duration(milliseconds: 280) && moved > 20;
    return moved > width * 0.18 || speed > 350 || quick;
  }
}
