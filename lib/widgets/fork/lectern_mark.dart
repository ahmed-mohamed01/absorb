import 'package:flutter/widgets.dart';

import '../../utils/fork/lectern_glyph.dart';

export '../../utils/fork/lectern_glyph.dart' show kForkLecternIcon;

/// Lectern's book stand as a logo, in place of upstream's `AbsorbWaveIcon` on
/// the sign-in and loading screens. Drawn from the same outline as the app
/// icon, cropped to the glyph so it fills [size] the way the wave does.
class ForkLecternMark extends StatelessWidget {
  final double size;
  final Color color;

  const ForkLecternMark({super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _MarkPainter(color));
}

/// The outline in icon units and its bounds, built once.
final ({Path path, Rect bounds}) _glyph = () {
  final p = Path()..fillType = PathFillType.evenOdd;
  for (final l in forkLecternLoops) {
    p.addPolygon([for (final q in l) Offset(q.x, q.y)], true);
  }
  return (path: p, bounds: p.getBounds());
}();

class _MarkPainter extends CustomPainter {
  final Color color;

  _MarkPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final b = _glyph.bounds;
    // The wave spans about 80% of its box; match that.
    final k = size.shortestSide * 0.8 / b.longestSide;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(k)
      ..translate(-b.center.dx, -b.center.dy)
      ..drawPath(_glyph.path, Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}
