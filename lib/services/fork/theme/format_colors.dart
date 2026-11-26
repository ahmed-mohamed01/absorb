// BookOrbit's FORMAT_COLORS and --pill-format-* tokens.
import 'dart:ui';

import 'bo_theme.dart';

typedef ForkFormatChipColors = ({Color fill, Color border, Color ink});

const _formats = <String, (Color fixed, Oklch light, Oklch dark)>{
  'default': (
    Color(0xff6b7280),
    Oklch(0.55, 0.02, 260),
    Oklch(0.75, 0.02, 260),
  ),
  'epub': (Color(0xff16a34a), Oklch(0.55, 0.14, 150), Oklch(0.75, 0.13, 150)),
  'readalong': (
    Color(0xff0f766e),
    Oklch(0.52, 0.1, 186),
    Oklch(0.78, 0.11, 186),
  ),
  'kepub': (Color(0xff0d9488), Oklch(0.55, 0.12, 178), Oklch(0.75, 0.11, 178)),
  'mobi': (Color(0xff6366f1), Oklch(0.55, 0.18, 275), Oklch(0.72, 0.16, 275)),
  'azw3': (Color(0xff14b8a6), Oklch(0.53, 0.11, 185), Oklch(0.76, 0.11, 185)),
  'azw': (Color(0xff0ea5e9), Oklch(0.55, 0.14, 235), Oklch(0.72, 0.13, 235)),
  'fb2': (Color(0xffec4899), Oklch(0.55, 0.17, 355), Oklch(0.73, 0.15, 355)),
  'djvu': (Color(0xff64748b), Oklch(0.55, 0.04, 255), Oklch(0.75, 0.04, 255)),
  'txt': (Color(0xff78716c), Oklch(0.55, 0.03, 60), Oklch(0.76, 0.03, 60)),
  'pdf': (Color(0xffdc2626), Oklch(0.55, 0.17, 25), Oklch(0.72, 0.15, 25)),
  'cbz': (Color(0xff3b82f6), Oklch(0.55, 0.16, 260), Oklch(0.72, 0.14, 260)),
  'cbr': (Color(0xfff97316), Oklch(0.58, 0.15, 55), Oklch(0.76, 0.13, 55)),
  'cb7': (Color(0xff8b5cf6), Oklch(0.55, 0.19, 300), Oklch(0.72, 0.17, 300)),
  'cbx': (Color(0xffc026d3), Oklch(0.55, 0.17, 325), Oklch(0.73, 0.15, 325)),
  'm4b': (Color(0xfff59e0b), Oklch(0.58, 0.13, 75), Oklch(0.79, 0.13, 75)),
  'm4a': (Color(0xffeab308), Oklch(0.58, 0.13, 95), Oklch(0.8, 0.13, 95)),
  'mp3': (Color(0xff22c55e), Oklch(0.56, 0.15, 145), Oklch(0.78, 0.15, 145)),
  'opus': (Color(0xff06b6d4), Oklch(0.55, 0.11, 205), Oklch(0.76, 0.11, 205)),
  'ogg': (Color(0xff84cc16), Oklch(0.56, 0.15, 130), Oklch(0.78, 0.15, 130)),
  'flac': (Color(0xff10b981), Oklch(0.55, 0.13, 165), Oklch(0.75, 0.13, 165)),
};

String _paletteKey(String? format) => switch (format?.trim().toLowerCase()) {
  'epub:readalong' => 'readalong',
  'epub:plain' => 'epub',
  final key? when _formats.containsKey(key) => key,
  _ => 'default',
};

/// The fixed hex palette used by BookOrbit's solid variant.
Color forkFormatColor(String? format) => _formats[_paletteKey(format)]!.$1;

final _chips = <(String, Brightness, bool), ForkFormatChipColors>{};

ForkFormatChipColors forkFormatChipColors(
  String? format, {
  required Brightness brightness,
  required bool nostalgia,
}) {
  final key = _paletteKey(format);
  return _chips.putIfAbsent((key, brightness, nostalgia), () {
    final (_, light, dark) = _formats[key]!;
    if (nostalgia && brightness == Brightness.dark) {
      final fill = dark.withL(0.5).toColor();
      return (fill: fill, border: fill, ink: const Color(0xffffffff));
    }
    final tone = (brightness == Brightness.dark ? dark : light).toColor();
    return (
      fill: tone.withValues(alpha: nostalgia ? 0.18 : 0.1),
      border: tone.withValues(alpha: nostalgia ? 0.55 : 0.4),
      ink: tone,
    );
  });
}
