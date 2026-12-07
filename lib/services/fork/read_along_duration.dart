import 'dart:math' as math;

bool forkReadAlongDurationsMatch(double audio, double overlay) =>
    overlay > 0 && (audio - overlay).abs() <= math.min(300, overlay * 0.05);
