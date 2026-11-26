// Fork-owned: the page background of the BookOrbit theme, which replaces
// upstream's accent gradient or plain surface on pages and sheets. It draws
// the ground, the style's pattern (main.css .pattern-*), the top glow
// (.shell-glow) and Nostalgia's square texture under it. See FORK_NOTES.md.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../main.dart' show flatNotifier, einkModeNotifier;
import '../../../services/fork/theme/bo_palette.dart';
import '../../../services/fork/theme/bo_theme.dart';
import '../../../services/fork/theme/theme_store.dart';
import '../../adaptive_modal.dart';

/// Puts the theme above every route (theme_reveal.dart places it), so a
/// screen that reads it through [forkWatchTheme] is rebuilt when it changes,
/// even when its colours, and so its Theme, stay the same (a new background
/// or glow).
class ForkThemeScope extends InheritedNotifier<ValueNotifier<ForkThemeState>> {
  ForkThemeScope({super.key, required super.child})
    : super(notifier: ForkTheme.notifier);
}

/// The theme being worn, rebuilding [context] when it changes.
ForkThemeState forkWatchTheme(BuildContext context) {
  context.dependOnInheritedWidgetOfExactType<ForkThemeScope>();
  return ForkTheme.notifier.value;
}

/// The mode Absorb wears, rebuilding [context] when it changes (settings_screen
/// hook: Appearance's mode picker, which the Themes sheet can change too).
String forkShownMode(BuildContext context) {
  forkWatchTheme(context);
  return ForkTheme.shownMode;
}

/// The page background for [context]'s brightness, or null with the black
/// background or e-ink mode on, where the page stays its plain colour.
ForkBackdropDecoration? forkBackdrop(BuildContext context) {
  final s = forkWatchTheme(context);
  // The Absorb theme keeps upstream's own glow.
  if (flatNotifier.value || einkModeNotifier.value || s.absorbLook) return null;
  final b = Theme.of(context).brightness;
  return ForkBackdropDecoration(
    palette: ForkTheme.paletteFor(b),
    prefs: s.prefs,
    pattern: s.background,
  );
}

/// Hook for upstream's [CoverGlow] layer on the main screens: a BookOrbit
/// theme's backdrop fills the layer instead, and the Absorb theme (or no
/// backdrop) keeps upstream's [glow].
///
/// Inside a bordered, rounded box, pass the border's inner corner as
/// [borderRadius]: a square backdrop would paint over the border's curves.
Widget forkGlowOr(
  BuildContext context,
  Widget glow, {
  BorderRadius? borderRadius,
}) {
  final d = forkBackdrop(context);
  if (d == null) return glow;
  final box = IgnorePointer(
    child: DecoratedBox(decoration: d, child: const SizedBox.expand()),
  );
  return borderRadius == null
      ? box
      : ClipRRect(borderRadius: borderRadius, child: box);
}

/// Paints the backdrop at the content's size and leaves the original widget
/// tree in place when the theme uses its original surface.
Widget forkBackdropBehind(
  BuildContext context,
  Widget child, {
  BorderRadius? borderRadius,
}) {
  final decoration = forkBackdrop(context);
  if (decoration == null) return child;
  final backdrop = Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: IgnorePointer(child: DecoratedBox(decoration: decoration)),
      ),
      // Ink effects need a Material above the painted backdrop.
      Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(context).style,
        child: child,
      ),
    ],
  );
  if (borderRadius == null) return backdrop;
  return ClipRRect(borderRadius: borderRadius, child: backdrop);
}

/// Rounds the backdrop at the top of mobile sheets. Desktop dialogs already
/// clip their content to the dialog's shape.
Widget forkSheetBackdropBehind(BuildContext context, Widget child) =>
    forkBackdropBehind(
      context,
      child,
      borderRadius: ModalSurface.isDesktopOf(context)
          ? null
          : BorderRadius.vertical(
              top: Radius.circular(ForkCorners.sheet ?? 24),
            ),
    );

/// For panels that already paint their own rounded container, such as
/// Notes and audio chapters. Keep their frame and ink above the backdrop.
Decoration forkPanelDecoration(BuildContext context, BoxDecoration original) {
  final backdrop = forkBackdrop(context);
  if (backdrop == null) return original;
  return ForkBackdropDecoration(
    palette: backdrop.palette,
    prefs: backdrop.prefs,
    pattern: backdrop.pattern,
    frame: original.copyWith(
      color: Colors.transparent,
      borderRadius: ModalSurface.isDesktopOf(context)
          ? BorderRadius.zero
          : BorderRadius.vertical(
              top: Radius.circular(ForkCorners.sheet ?? 16),
            ),
    ),
  );
}

class ForkBackdropDecoration extends Decoration {
  final BoPalette palette;
  final BoThemePrefs prefs;

  /// Draws [pattern] instead of the prefs' own (the background picker's tiles).
  final String? pattern;

  /// Whether to draw the top glow and Nostalgia's texture.
  final bool glow;

  /// How strongly to draw the pattern (1 as BookOrbit draws it).
  final double strength;

  final BoxDecoration? frame;

  const ForkBackdropDecoration({
    required this.palette,
    required this.prefs,
    this.pattern,
    this.glow = true,
    this.strength = 1,
    this.frame,
  });

  @override
  EdgeInsetsGeometry get padding => frame?.padding ?? EdgeInsets.zero;

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) =>
      frame?.getClipPath(rect, textDirection) ?? (Path()..addRect(rect));

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _BackdropPainter(this);

  // BoPalette.resolve hands back the same palette for the same theme, so
  // identity is enough here.
  @override
  bool operator ==(Object other) =>
      other is ForkBackdropDecoration &&
      identical(other.palette, palette) &&
      other.prefs == prefs &&
      other.pattern == pattern &&
      other.glow == glow &&
      other.strength == strength &&
      other.frame == frame;

  @override
  int get hashCode =>
      Object.hash(palette, prefs, pattern, glow, strength, frame);
}

/// Records the background once per size and replays it. (Drawing it into an
/// image instead made the first frame take 20 s or more on an emulator.)
class _BackdropPainter extends BoxPainter {
  final ForkBackdropDecoration d;
  _BackdropPainter(this.d);

  Size? _cachedSize;
  ui.Picture? _picture;
  late final BoxPainter? _frame = d.frame?.createBoxPainter();

  @override
  void dispose() {
    _picture?.dispose();
    _frame?.dispose();
    super.dispose();
  }

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null || size.isEmpty) return;
    if (_picture == null || _cachedSize != size) {
      _picture?.dispose();
      final rec = ui.PictureRecorder();
      paintBackdrop(
        Canvas(rec),
        size,
        d.palette,
        d.prefs,
        pattern: d.pattern,
        glow: d.glow,
        strength: d.strength,
      );
      _picture = rec.endRecording();
      _cachedSize = size;
    }
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    final rect = Offset.zero & size;
    if (d.frame == null) {
      canvas.clipRect(rect);
    } else {
      canvas.clipPath(
        d.getClipPath(rect, configuration.textDirection ?? TextDirection.ltr),
      );
    }
    canvas.drawPicture(_picture!);
    canvas.restore();
    _frame?.paint(canvas, offset, configuration);
  }
}

/// Paints the whole background into a [size] box at the origin.
void paintBackdrop(
  Canvas canvas,
  Size size,
  BoPalette pal,
  BoThemePrefs prefs, {
  String? pattern,
  bool glow = true,
  double strength = 1,
}) {
  canvas.drawRect(Offset.zero & size, Paint()..color = pal.ground);
  _paintPattern(
    canvas,
    size,
    pattern ?? prefs.appliedBackground,
    pal,
    k: strength,
  );
  if (!glow) return;
  final band = 320.0 * prefs.glowReach / 100;
  if (band <= 0) return;
  if (prefs.isNostalgia) _paintSquares(canvas, size, band, pal);
  // radial-gradient(50% 50% at center -25px, primary N%, transparent): an
  // ellipse half the band's width and height across, hung above the top edge.
  _ellipse(
    canvas,
    size,
    Offset(size.width / 2, -25),
    size.width / 2,
    band / 2,
    [
      pal.primary.withValues(alpha: pal.glowAlpha),
      pal.primary.withValues(alpha: 0),
    ],
  );
}

Color _mix(Color c, double pct) =>
    c.withValues(alpha: (c.a * pct / 100).clamp(0.0, 1.0));
Color _hue(BoPalette pal, double dh, double alpha) =>
    Oklch(0.7, 0.15, (pal.tintH + dh) % 360).toColor(alpha.clamp(0.0, 1.0));

/// A radial gradient on an ellipse of radii [rx], [ry] at [center], with the
/// colours spread from the centre to [stop] of the radius.
void _ellipse(
  Canvas canvas,
  Size size,
  Offset center,
  double rx,
  double ry,
  List<Color> colors, {
  double stop = 1,
  List<double>? stops,
}) {
  if (rx <= 0 || ry <= 0) return;
  final m = Matrix4.identity()
    ..translateByDouble(center.dx, center.dy, 0, 1)
    ..scaleByDouble(1, ry / rx, 1, 1)
    ..translateByDouble(-center.dx, -center.dy, 0, 1);
  final shader = ui.Gradient.radial(
    center,
    rx,
    colors,
    stops ?? [0, stop],
    TileMode.clamp,
    m.storage,
  );
  canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
}

/// CSS `radial-gradient(at X Y, c 0, transparent 50%)`: the farthest-corner
/// ellipse from that point.
void _corner(
  Canvas canvas,
  Size size,
  double fx,
  double fy,
  Color c, {
  double stop = 0.5,
}) {
  final cx = size.width * fx, cy = size.height * fy;
  final rx = math.max(cx, size.width - cx) * math.sqrt2;
  final ry = math.max(cy, size.height - cy) * math.sqrt2;
  _ellipse(canvas, size, Offset(cx, cy), rx, ry, [
    c,
    c.withValues(alpha: 0),
  ], stop: stop);
}

/// CSS `linear-gradient(<deg>, c 0%, transparent <stop>)`.
void _linear(
  Canvas canvas,
  Size size,
  double deg,
  List<Color> colors,
  List<double> stops,
) {
  final a = deg * math.pi / 180;
  final dir = Offset(math.sin(a), -math.cos(a));
  final half =
      (size.width * math.sin(a).abs() + size.height * math.cos(a).abs()) / 2;
  final mid = size.center(Offset.zero);
  final shader = ui.Gradient.linear(
    mid - dir * half,
    mid + dir * half,
    colors,
    stops,
  );
  canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
}

/// Repeats [tile] (drawn into a [w] x [h] cell) over the box.
void _tiled(
  Canvas canvas,
  Size size,
  double w,
  double h,
  void Function(Canvas c) tile,
) {
  final rec = ui.PictureRecorder();
  tile(Canvas(rec));
  final pic = rec.endRecording();
  for (var y = 0.0; y < size.height; y += h) {
    for (var x = 0.0; x < size.width; x += w) {
      canvas.save();
      canvas.translate(x, y);
      canvas.drawPicture(pic);
      canvas.restore();
    }
  }
  pic.dispose();
}

/// [k] scales the pattern's strength; the background picker's samples draw
/// stronger so faint patterns can be told apart at tile size.
void _paintPattern(
  Canvas canvas,
  Size size,
  String id,
  BoPalette pal, {
  double k = 1,
}) {
  final dot = k == 1
      ? pal.dot
      : Color.lerp(pal.dot, pal.foreground, ((k - 1) * 0.2).clamp(0, 0.6))!;
  final p = pal.primary;
  final w = size.width, h = size.height;
  final fill = Paint();
  switch (id) {
    case 'dots':
      fill.color = dot;
      _tiled(
        canvas,
        size,
        24,
        24,
        (c) => c.drawCircle(const Offset(12, 12), 1, fill),
      );
    case 'cross':
      fill.color = dot;
      _tiled(canvas, size, 24, 24, (c) {
        c.drawCircle(const Offset(12, 12), 1, fill);
        c.drawCircle(const Offset(24, 24), 1, fill);
        c.drawCircle(Offset.zero, 1, fill);
      });
    case 'millimeter':
    case 'blueprint':
      final step = id == 'millimeter' ? 2.0 : 4.0;
      final line = Paint()..color = _mix(p, (id == 'millimeter' ? 5 : 4) * k);
      for (var x = 0.0; x < w; x += step) {
        canvas.drawRect(Rect.fromLTWH(x, 0, 1, h), line);
      }
      for (var y = 0.0; y < h; y += step) {
        canvas.drawRect(Rect.fromLTWH(0, y, w, 1), line);
      }
    case 'brushed':
      final line = Paint()
        ..color = _mix(p, (6) * k)
        ..strokeWidth = 0.7;
      for (var k = -h; k < w; k += 2 * math.sqrt2) {
        canvas.drawLine(Offset(k, h), Offset(k + h, 0), line);
      }
    case 'scanlines':
      fill.color = _mix(p, (5) * k);
      for (var y = 2.0; y < h; y += 4) {
        canvas.drawRect(Rect.fromLTWH(0, y, w, 2), fill);
      }
    case 'carbon':
      fill.color = _mix(p, (5) * k);
      _tiled(canvas, size, 8, 8, (c) {
        c.drawPath(
          Path()..addPolygon(const [
            Offset(0, 0),
            Offset(4, 0),
            Offset(0, 4),
          ], true),
          fill,
        );
        c.drawPath(
          Path()..addPolygon(const [
            Offset(4, 8),
            Offset(8, 8),
            Offset(8, 4),
          ], true),
          fill,
        );
        c.drawPath(
          Path()..addPolygon(const [
            Offset(0, 4),
            Offset(0, 8),
            Offset(4, 8),
          ], true),
          fill,
        );
        c.drawPath(
          Path()..addPolygon(const [
            Offset(4, 0),
            Offset(8, 0),
            Offset(8, 4),
          ], true),
          fill,
        );
      });
    case 'vinyl':
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = _mix(p, (8) * k);
      final center = Offset(w / 2, -h * 0.25);
      final maxR = math.sqrt(w * w / 4 + h * 1.25 * h * 1.25);
      for (var r = 3.75; r < maxR; r += 4.5) {
        canvas.drawCircle(center, r, ring);
      }
    case 'topo':
      // main.css .pattern-topo: 1 px rings every 80 px from two opposite
      // corners, in the dot colour at half strength.
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = _mix(dot, (50) * k);
      final reach = math.sqrt(w * w + h * h);
      for (final center in [Offset.zero, Offset(w, h)]) {
        for (var r = 40.5; r < reach; r += 80) {
          canvas.drawCircle(center, r, ring);
        }
      }
    case 'orbit':
      // Absorb's own: a planet's rim lit in the accent, an orbit ring off
      // the top right with a moon on it, and a fainter inner ring.
      final rim = Offset(w * 0.78, -w * 0.38);
      final rimR = w * 1.05;
      _ellipse(
        canvas,
        size,
        rim,
        rimR * 1.04,
        rimR * 1.04,
        [_mix(p, 0), _mix(p, 0), _mix(p, 9 * k), _mix(p, 0)],
        stops: const [0, 0.7, 0.955, 1],
      );
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      final orbit = Offset(w * 0.92, w * 0.12);
      final r = w * 0.42;
      canvas.drawCircle(orbit, r, ring..color = _mix(p, 16 * k));
      canvas.drawCircle(orbit, r * 0.68, ring..color = _mix(p, 8 * k));
      // The moon, on the ring's far left near the top, above any card.
      canvas.drawCircle(
        orbit + Offset(-r * 0.97, -r * 0.24),
        2.5,
        fill..color = _mix(p, 55 * k),
      );
    case 'perforated':
      fill.color = _mix(p, (8) * k);
      _tiled(
        canvas,
        size,
        12,
        12,
        (c) => c.drawCircle(const Offset(6, 6), 1.5, fill),
      );
    case 'aurora':
      _ellipse(canvas, size, Offset(0, h / 2), w * 0.6, h * 0.45, [
        _mix(p, (15) * k),
        _mix(p, (0) * k),
      ]);
      _ellipse(canvas, size, Offset(w, h / 2), w * 0.5, h * 0.4, [
        _mix(p, (10) * k),
        _mix(p, (0) * k),
      ]);
      _ellipse(canvas, size, Offset(w / 2, 0), w * 0.4, h * 0.35, [
        _mix(p, (8) * k),
        _mix(p, (0) * k),
      ]);
    case 'horizon':
      _linear(
        canvas,
        size,
        180,
        [_mix(p, (0) * k), _mix(p, (8) * k), _mix(p, (0) * k)],
        const [0, 0.5, 1],
      );
    case 'glow':
      _ellipse(canvas, size, Offset(w / 2, -h * 0.1), w * 0.8, h * 0.5, [
        _mix(p, (20) * k),
        _mix(p, (0) * k),
      ]);
    case 'mesh':
      _corner(canvas, size, 0, 0, _mix(p, (20) * k));
      _corner(canvas, size, 1, 0, _mix(p, (15) * k));
      _corner(canvas, size, 1, 1, _mix(p, (20) * k));
      _corner(canvas, size, 0, 1, _mix(p, (15) * k));
      _corner(canvas, size, 0.5, 0.5, _mix(p, (10) * k));
    case 'elevation':
      _linear(
        canvas,
        size,
        180,
        [_mix(p, (5) * k), _mix(p, (0) * k)],
        const [0, 0.4],
      );
      _linear(
        canvas,
        size,
        0,
        [_mix(p, (3) * k), _mix(p, (0) * k)],
        const [0, 0.3],
      );
    case 'prism':
      // Stands in for the CSS filter's contrast boost by raising the alpha.
      for (final (deg, c) in [
        (135.0, const Color(0x0BFF0000)),
        (225.0, const Color(0x0B0000FF)),
        (45.0, const Color(0x0B00FF00)),
      ]) {
        _linear(canvas, size, deg, [c, c.withValues(alpha: 0)], const [0, 0.5]);
      }
    case 'spectrum':
    case 'spectrum-x':
    case 'spectrum-plus':
      final layers = switch (id) {
        'spectrum' => [(135.0, 0.0), (225.0, 120.0), (45.0, 240.0)],
        'spectrum-x' => [
          (135.0, 0.0),
          (225.0, 90.0),
          (315.0, 180.0),
          (45.0, 270.0),
        ],
        _ => [(180.0, 0.0), (270.0, 90.0), (0.0, 180.0), (90.0, 270.0)],
      };
      for (final (deg, dh) in layers) {
        final c = _hue(pal, dh, (0.12) * k);
        _linear(canvas, size, deg, [c, c.withValues(alpha: 0)], const [0, 0.5]);
      }
    case 'eclipse':
      _corner(canvas, size, 0, 0, _hue(pal, 0, (0.17) * k), stop: 0.65);
      _corner(canvas, size, 1, 1, _hue(pal, 180, (0.17) * k), stop: 0.65);
  }
}

// Nostalgia's glow texture: a 4 x 4 tile of squares, each at its own opacity
// (styles/nostalgia.css), black in light mode and white in dark.
const _lightSquares = [
  0.044,
  0.058,
  0.042,
  0.035,
  0.059,
  0.02,
  0.054,
  0.03,
  0.024,
  0.023,
  0.031,
  0.052,
  0.026,
  0.042,
  0.045,
  0.034, //
];
const _darkSquares = [
  0.056,
  0.042,
  0.082,
  0.036,
  0.073,
  0.059,
  0.035,
  0.071,
  0.033,
  0.065,
  0.036,
  0.037,
  0.064,
  0.096,
  0.04,
  0.048, //
];

/// The squares under the glow, faded out by an ellipse 62% of the width
/// across and the band deep, as the style's mask does.
void _paintSquares(Canvas canvas, Size size, double band, BoPalette pal) {
  const tile = 107.0;
  const unit = tile / 84;
  final ops = pal.isDark ? _darkSquares : _lightSquares;
  final ink = pal.isDark ? Colors.white : Colors.black;
  final rx = size.width * 0.62, cx = size.width / 2;
  final paint = Paint();
  for (var ty = 0.0; ty < band; ty += tile) {
    for (
      var tx = cx - tile / 2 - tile * ((cx / tile).ceil());
      tx < size.width;
      tx += tile
    ) {
      for (var i = 0; i < 16; i++) {
        final x = tx + (1 + 21 * (i % 4)) * unit,
            y = ty + (1 + 21 * (i ~/ 4)) * unit;
        final s = 19 * unit;
        final dx = (x + s / 2 - cx) / rx, dy = (y + s / 2) / band;
        final mask = 1 - math.sqrt(dx * dx + dy * dy);
        if (mask <= 0) continue;
        paint.color = ink.withValues(alpha: ops[i] * mask);
        canvas.drawRect(Rect.fromLTWH(x, y, s, s), paint);
      }
    }
  }
}
