/// Lectern's icon: an open book on a pedestal book stand, seen from the
/// front, in one color. The outline is traced from
/// scripts/fork/lectern_icon_source.jpg into lectern_outline.dart.
///
/// Pure Dart, so the Settings icon picker (lib/widgets/fork/lectern_icon.dart)
/// and scripts/fork/make_lectern_icons.dart (which draws the real icon files)
/// read the same outline. After changing it, run that script.
library;

import '../app_icon_palette.dart';
import 'lectern_outline.dart';

const kForkLecternIcon = true;

typedef ForkPoint = ({double x, double y});

/// The outline's closed loops in the 1024 by 1024 icon, filled even-odd.
final List<List<ForkPoint>> forkLecternLoops = [
  for (final l in forkLecternOutline)
    [for (var i = 0; i + 1 < l.length; i += 2) (x: l[i], y: l[i + 1])],
];

/// The ink for [o]. The dev build's Aurora has a color per bar instead, so
/// its stand takes the violet from the middle of that sweep.
int forkLecternInk(AppIconOption o) => o.bars?[4] ?? o.ink;
