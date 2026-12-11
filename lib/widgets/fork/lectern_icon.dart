import 'package:flutter/painting.dart';

import '../../utils/app_icon_palette.dart';
import '../../utils/fork/lectern_glyph.dart';

export '../../utils/fork/lectern_glyph.dart' show kForkLecternIcon;

/// The glyph's outline scaled for one preview size, kept so a repaint
/// doesn't rebuild it.
final _paths = <double, Path>{};

/// Draws Lectern's book stand over an icon preview's background, in place of
/// the bars `AppIconPreview` draws upstream.
void forkPaintLecternIcon(Canvas canvas, Size size, AppIconOption option) {
  final k = size.width / 1024;
  final path = _paths.putIfAbsent(k, () {
    final p = Path()..fillType = PathFillType.evenOdd;
    for (final l in forkLecternLoops) {
      p.addPolygon([for (final q in l) Offset(q.x * k, q.y * k)], true);
    }
    return p;
  });
  canvas.drawPath(path, Paint()..color = Color(forkLecternInk(option)));
}
