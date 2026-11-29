// Fork-owned: BookOrbit's theme model ported to Dart, so Absorb can wear the
// same theme as the user's BookOrbit account and sync it both ways. Values come
// from BookOrbit's client (assets/theme/accents.css, surfaces.css, tokens.css,
// styles/nostalgia.css) and its ThemePreferences type. See FORK_NOTES.md.
import 'dart:math' as math;
import 'dart:ui' show Color;

/// A colour in OKLCH, the space BookOrbit writes every theme token in.
class Oklch {
  final double l;
  final double c;
  final double h;
  const Oklch(this.l, this.c, this.h);

  Oklch withL(double v) => Oklch(v, c, h);

  /// Linear sRGB channels, unclipped.
  (double, double, double) _linear() {
    final hr = h * math.pi / 180;
    final a = c * math.cos(hr);
    final b = c * math.sin(hr);
    final l_ = l + 0.3963377774 * a + 0.2158037573 * b;
    final m_ = l - 0.1055613458 * a - 0.0638541728 * b;
    final s_ = l - 0.0894841775 * a - 1.2914855480 * b;
    final ll = l_ * l_ * l_, mm = m_ * m_ * m_, ss = s_ * s_ * s_;
    return (
      4.0767416621 * ll - 3.3077115913 * mm + 0.2309699292 * ss,
      -1.2684380046 * ll + 2.6097574011 * mm - 0.3413193965 * ss,
      -0.0041960863 * ll - 0.7034186147 * mm + 1.7076147010 * ss,
    );
  }

  bool get _inGamut {
    const e = 1e-4;
    final (r, g, b) = _linear();
    return r >= -e && r <= 1 + e && g >= -e && g <= 1 + e && b >= -e && b <= 1 + e;
  }

  /// sRGB. A colour outside it keeps its lightness and hue and loses chroma
  /// until it fits, as CSS Color 4 maps it, instead of being clipped.
  Color toColor([double alpha = 1]) {
    var o = this;
    if (l >= 1 || l <= 0) {
      o = Oklch(l.clamp(0.0, 1.0).toDouble(), 0, h);
    } else if (!_inGamut) {
      var lo = 0.0, hi = c;
      for (var i = 0; i < 18; i++) {
        final mid = (lo + hi) / 2;
        if (Oklch(l, mid, h)._inGamut) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      o = Oklch(l, lo, h);
    }
    final (r, g, b) = o._linear();
    double enc(double x) {
      final v = x <= 0.0031308 ? 12.92 * x : 1.055 * math.pow(x, 1 / 2.4) - 0.055;
      return v.clamp(0.0, 1.0).toDouble();
    }

    return Color.from(alpha: alpha.clamp(0.0, 1.0).toDouble(), red: enc(r), green: enc(g), blue: enc(b));
  }

  static Oklch fromColor(Color color) {
    double dec(double x) => x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
    final r = dec(color.r), g = dec(color.g), b = dec(color.b);
    double cbrt(double x) => x < 0 ? -math.pow(-x, 1 / 3).toDouble() : math.pow(x, 1 / 3).toDouble();
    final l_ = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    final m_ = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    final s_ = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    final ll = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_;
    final aa = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_;
    final bb = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_;
    final c = math.sqrt(aa * aa + bb * bb);
    var h = math.atan2(bb, aa) * 180 / math.pi;
    if (h < 0) h += 360;
    return Oklch(ll, c, c < 1e-4 ? 0 : h);
  }

  @override
  bool operator ==(Object other) => other is Oklch && other.l == l && other.c == c && other.h == h;
  @override
  int get hashCode => Object.hash(l, c, h);
}

/// One of BookOrbit's accent presets: its shade in each mode, whether text on
/// it is white, and the hue it tints the BookOrbit style's surfaces with.
class BoAccent {
  final String id;
  final double tintH;
  final bool neutral;
  final Oklch light;
  final bool lightInkWhite;
  final Oklch dark;
  final bool darkInkWhite;
  const BoAccent(
    this.id, {
    required this.tintH,
    required this.neutral,
    required this.light,
    required this.lightInkWhite,
    required this.dark,
    required this.darkInkWhite,
  });

  String get label => boLabel(id);
}

/// BookOrbit's accents, in its ACCENT_IDS order.
// dart format off
const List<BoAccent> boAccents = [
  BoAccent('grey',
      tintH: 0.0, neutral: true, light: Oklch(0.55, 0.0, 0.0), lightInkWhite: false, dark: Oklch(0.75, 0.0, 0.0), darkInkWhite: false),
  BoAccent('scarlet',
      tintH: 2.0, neutral: false, light: Oklch(0.58, 0.25, 2.0), lightInkWhite: true, dark: Oklch(0.74, 0.2, 2.0), darkInkWhite: false),
  BoAccent('vermilion',
      tintH: 28.0, neutral: false, light: Oklch(0.62, 0.24, 28.0), lightInkWhite: true, dark: Oklch(0.77, 0.19, 28.0), darkInkWhite: false),
  BoAccent('rose',
      tintH: 15.0, neutral: false, light: Oklch(0.57, 0.24, 15.0), lightInkWhite: true, dark: Oklch(0.73, 0.2, 15.0), darkInkWhite: false),
  BoAccent('copper',
      tintH: 56.0, neutral: false, light: Oklch(0.65, 0.19, 56.0), lightInkWhite: false, dark: Oklch(0.79, 0.16, 56.0), darkInkWhite: false),
  BoAccent('orange',
      tintH: 42.0, neutral: false, light: Oklch(0.64, 0.22, 42.0), lightInkWhite: true, dark: Oklch(0.78, 0.18, 42.0), darkInkWhite: false),
  BoAccent('chartreuse',
      tintH: 106.0, neutral: false, light: Oklch(0.76, 0.2, 106.0), lightInkWhite: false, dark: Oklch(0.83, 0.17, 106.0), darkInkWhite: false),
  BoAccent('marigold',
      tintH: 82.0, neutral: false, light: Oklch(0.76, 0.18, 82.0), lightInkWhite: false, dark: Oklch(0.84, 0.15, 82.0), darkInkWhite: false),
  BoAccent('wasabi',
      tintH: 130.0, neutral: false, light: Oklch(0.68, 0.19, 130.0), lightInkWhite: false, dark: Oklch(0.79, 0.16, 130.0), darkInkWhite: false),
  BoAccent('amber',
      tintH: 70.0, neutral: false, light: Oklch(0.72, 0.17, 70.0), lightInkWhite: false, dark: Oklch(0.82, 0.17, 70.0), darkInkWhite: false),
  BoAccent('malachite',
      tintH: 152.0, neutral: false, light: Oklch(0.56, 0.18, 152.0), lightInkWhite: true, dark: Oklch(0.73, 0.15, 152.0), darkInkWhite: false),
  BoAccent('yellow',
      tintH: 95.0, neutral: false, light: Oklch(0.75, 0.18, 95.0), lightInkWhite: false, dark: Oklch(0.84, 0.16, 95.0), darkInkWhite: false),
  BoAccent('viridian',
      tintH: 171.0, neutral: false, light: Oklch(0.54, 0.17, 171.0), lightInkWhite: true, dark: Oklch(0.73, 0.14, 171.0), darkInkWhite: false),
  BoAccent('turquoise',
      tintH: 188.0, neutral: false, light: Oklch(0.58, 0.18, 188.0), lightInkWhite: true, dark: Oklch(0.75, 0.15, 188.0), darkInkWhite: false),
  BoAccent('lime',
      tintH: 118.0, neutral: false, light: Oklch(0.64, 0.2, 118.0), lightInkWhite: false, dark: Oklch(0.77, 0.18, 118.0), darkInkWhite: false),
  BoAccent('green',
      tintH: 142.0, neutral: false, light: Oklch(0.527, 0.18, 142.0), lightInkWhite: true, dark: Oklch(0.72, 0.18, 142.0), darkInkWhite: false),
  BoAccent('acid-green',
      tintH: 112.0, neutral: false, light: Oklch(0.7, 0.2, 112.0), lightInkWhite: false, dark: Oklch(0.82, 0.17, 112.0), darkInkWhite: false),
  BoAccent('emerald',
      tintH: 162.0, neutral: false, light: Oklch(0.52, 0.17, 162.0), lightInkWhite: true, dark: Oklch(0.72, 0.15, 162.0), darkInkWhite: false),
  BoAccent('teal',
      tintH: 180.0, neutral: false, light: Oklch(0.52, 0.18, 180.0), lightInkWhite: true, dark: Oklch(0.74, 0.16, 180.0), darkInkWhite: false),
  BoAccent('electric-blue',
      tintH: 230.0, neutral: false, light: Oklch(0.54, 0.24, 230.0), lightInkWhite: true, dark: Oklch(0.73, 0.19, 230.0), darkInkWhite: false),
  BoAccent('cyan',
      tintH: 197.0, neutral: false, light: Oklch(0.52, 0.2, 197.0), lightInkWhite: true, dark: Oklch(0.75, 0.17, 197.0), darkInkWhite: false),
  BoAccent('jade',
      tintH: 155.0, neutral: false, light: Oklch(0.62, 0.2, 155.0), lightInkWhite: false, dark: Oklch(0.78, 0.17, 155.0), darkInkWhite: false),
  BoAccent('ultramarine',
      tintH: 247.0, neutral: false, light: Oklch(0.5, 0.28, 247.0), lightInkWhite: true, dark: Oklch(0.7, 0.22, 247.0), darkInkWhite: false),
  BoAccent('iris',
      tintH: 270.0, neutral: false, light: Oklch(0.52, 0.25, 270.0), lightInkWhite: true, dark: Oklch(0.72, 0.21, 270.0), darkInkWhite: false),
  BoAccent('purple',
      tintH: 284.0, neutral: false, light: Oklch(0.51, 0.25, 284.0), lightInkWhite: true, dark: Oklch(0.72, 0.21, 284.0), darkInkWhite: false),
  BoAccent('blue',
      tintH: 263.0, neutral: false, light: Oklch(0.487, 0.25, 263.0), lightInkWhite: true, dark: Oklch(0.72, 0.2, 263.0), darkInkWhite: false),
  BoAccent('indigo',
      tintH: 276.0, neutral: false, light: Oklch(0.51, 0.26, 276.0), lightInkWhite: true, dark: Oklch(0.72, 0.22, 276.0), darkInkWhite: false),
  BoAccent('violet',
      tintH: 292.0, neutral: false, light: Oklch(0.491, 0.27, 292.0), lightInkWhite: true, dark: Oklch(0.72, 0.23, 292.0), darkInkWhite: false),
  BoAccent('amethyst',
      tintH: 302.0, neutral: false, light: Oklch(0.54, 0.24, 302.0), lightInkWhite: true, dark: Oklch(0.73, 0.2, 302.0), darkInkWhite: false),
  BoAccent('fuchsia',
      tintH: 312.0, neutral: false, light: Oklch(0.56, 0.27, 312.0), lightInkWhite: true, dark: Oklch(0.75, 0.22, 312.0), darkInkWhite: false),
  BoAccent('raspberry',
      tintH: 344.0, neutral: false, light: Oklch(0.56, 0.23, 344.0), lightInkWhite: true, dark: Oklch(0.74, 0.19, 344.0), darkInkWhite: false),
  BoAccent('pink',
      tintH: 328.0, neutral: false, light: Oklch(0.56, 0.26, 328.0), lightInkWhite: true, dark: Oklch(0.75, 0.22, 328.0), darkInkWhite: false),
  BoAccent('white',
      tintH: 0.0, neutral: true, light: Oklch(0.2, 0.0, 0.0), lightInkWhite: true, dark: Oklch(0.985, 0.0, 0.0), darkInkWhite: false),
  BoAccent('rosewater',
      tintH: 2.0, neutral: false, light: Oklch(0.7, 0.125, 2.0), lightInkWhite: false, dark: Oklch(0.8, 0.11, 2.0), darkInkWhite: false),
  BoAccent('salmon',
      tintH: 28.0, neutral: false, light: Oklch(0.74, 0.12, 28.0), lightInkWhite: false, dark: Oklch(0.83, 0.1, 28.0), darkInkWhite: false),
  BoAccent('coral',
      tintH: 15.0, neutral: false, light: Oklch(0.69, 0.12, 15.0), lightInkWhite: false, dark: Oklch(0.79, 0.11, 15.0), darkInkWhite: false),
  BoAccent('sand',
      tintH: 56.0, neutral: false, light: Oklch(0.77, 0.095, 56.0), lightInkWhite: false, dark: Oklch(0.85, 0.09, 56.0), darkInkWhite: false),
  BoAccent('peach',
      tintH: 42.0, neutral: false, light: Oklch(0.76, 0.11, 42.0), lightInkWhite: false, dark: Oklch(0.84, 0.1, 42.0), darkInkWhite: false),
  BoAccent('pear',
      tintH: 106.0, neutral: false, light: Oklch(0.82, 0.1, 106.0), lightInkWhite: false, dark: Oklch(0.88, 0.09, 106.0), darkInkWhite: false),
  BoAccent('flax',
      tintH: 82.0, neutral: false, light: Oklch(0.82, 0.09, 82.0), lightInkWhite: false, dark: Oklch(0.88, 0.08, 82.0), darkInkWhite: false),
  BoAccent('sprout',
      tintH: 130.0, neutral: false, light: Oklch(0.8, 0.095, 130.0), lightInkWhite: false, dark: Oklch(0.85, 0.09, 130.0), darkInkWhite: false),
  BoAccent('butter',
      tintH: 70.0, neutral: false, light: Oklch(0.82, 0.085, 70.0), lightInkWhite: false, dark: Oklch(0.88, 0.09, 70.0), darkInkWhite: false),
  BoAccent('aloe',
      tintH: 152.0, neutral: false, light: Oklch(0.68, 0.09, 152.0), lightInkWhite: false, dark: Oklch(0.79, 0.08, 152.0), darkInkWhite: false),
  BoAccent('lemon',
      tintH: 95.0, neutral: false, light: Oklch(0.82, 0.09, 95.0), lightInkWhite: false, dark: Oklch(0.88, 0.09, 95.0), darkInkWhite: false),
  BoAccent('foam',
      tintH: 171.0, neutral: false, light: Oklch(0.68, 0.085, 171.0), lightInkWhite: false, dark: Oklch(0.79, 0.08, 171.0), darkInkWhite: false),
  BoAccent('aqua',
      tintH: 188.0, neutral: false, light: Oklch(0.7, 0.09, 188.0), lightInkWhite: false, dark: Oklch(0.81, 0.08, 188.0), darkInkWhite: false),
  BoAccent('celadon',
      tintH: 118.0, neutral: false, light: Oklch(0.76, 0.1, 118.0), lightInkWhite: false, dark: Oklch(0.83, 0.1, 118.0), darkInkWhite: false),
  BoAccent('sage',
      tintH: 142.0, neutral: false, light: Oklch(0.68, 0.09, 142.0), lightInkWhite: false, dark: Oklch(0.78, 0.1, 142.0), darkInkWhite: false),
  BoAccent('pistachio',
      tintH: 112.0, neutral: false, light: Oklch(0.8, 0.11, 112.0), lightInkWhite: false, dark: Oklch(0.88, 0.09, 112.0), darkInkWhite: false),
  BoAccent('mint',
      tintH: 162.0, neutral: false, light: Oklch(0.68, 0.085, 162.0), lightInkWhite: false, dark: Oklch(0.78, 0.08, 162.0), darkInkWhite: false),
  BoAccent('seafoam',
      tintH: 180.0, neutral: false, light: Oklch(0.68, 0.09, 180.0), lightInkWhite: false, dark: Oklch(0.8, 0.09, 180.0), darkInkWhite: false),
  BoAccent('baby-blue',
      tintH: 230.0, neutral: false, light: Oklch(0.68, 0.12, 230.0), lightInkWhite: false, dark: Oklch(0.79, 0.1, 230.0), darkInkWhite: false),
  BoAccent('powder',
      tintH: 197.0, neutral: false, light: Oklch(0.68, 0.1, 197.0), lightInkWhite: false, dark: Oklch(0.81, 0.09, 197.0), darkInkWhite: false),
  BoAccent('sea-glass',
      tintH: 155.0, neutral: false, light: Oklch(0.74, 0.1, 155.0), lightInkWhite: false, dark: Oklch(0.84, 0.09, 155.0), darkInkWhite: false),
  BoAccent('bluebell',
      tintH: 270.0, neutral: false, light: Oklch(0.68, 0.125, 270.0), lightInkWhite: false, dark: Oklch(0.78, 0.12, 270.0), darkInkWhite: false),
  BoAccent('cornflower',
      tintH: 247.0, neutral: false, light: Oklch(0.68, 0.14, 247.0), lightInkWhite: false, dark: Oklch(0.76, 0.12, 247.0), darkInkWhite: false),
  BoAccent('thistle',
      tintH: 284.0, neutral: false, light: Oklch(0.68, 0.125, 284.0), lightInkWhite: false, dark: Oklch(0.78, 0.12, 284.0), darkInkWhite: false),
  BoAccent('periwinkle',
      tintH: 263.0, neutral: false, light: Oklch(0.68, 0.125, 263.0), lightInkWhite: false, dark: Oklch(0.78, 0.11, 263.0), darkInkWhite: false),
  BoAccent('wisteria',
      tintH: 276.0, neutral: false, light: Oklch(0.68, 0.13, 276.0), lightInkWhite: false, dark: Oklch(0.78, 0.12, 276.0), darkInkWhite: false),
  BoAccent('lavender',
      tintH: 292.0, neutral: false, light: Oklch(0.68, 0.135, 292.0), lightInkWhite: false, dark: Oklch(0.78, 0.13, 292.0), darkInkWhite: false),
  BoAccent('mauve',
      tintH: 302.0, neutral: false, light: Oklch(0.68, 0.12, 302.0), lightInkWhite: false, dark: Oklch(0.79, 0.11, 302.0), darkInkWhite: false),
  BoAccent('orchid',
      tintH: 312.0, neutral: false, light: Oklch(0.68, 0.135, 312.0), lightInkWhite: false, dark: Oklch(0.81, 0.12, 312.0), darkInkWhite: false),
  BoAccent('rose-quartz',
      tintH: 344.0, neutral: false, light: Oklch(0.68, 0.115, 344.0), lightInkWhite: false, dark: Oklch(0.8, 0.1, 344.0), darkInkWhite: false),
  BoAccent('blush',
      tintH: 328.0, neutral: false, light: Oklch(0.68, 0.13, 328.0), lightInkWhite: false, dark: Oklch(0.81, 0.12, 328.0), darkInkWhite: false),
];
// dart format on

final Map<String, BoAccent> boAccentById = {for (final a in boAccents) a.id: a};

/// The picker's order: vivid by hue, then pastels by hue, then the neutrals.
final List<BoAccent> boAccentPickerOrder = () {
  final neutrals = boAccents.where((a) => a.neutral).toList();
  final vivid = boAccents.where((a) => !a.neutral && a.light.c >= 0.15).toList()
    ..sort((a, b) => a.tintH.compareTo(b.tintH));
  final pastel = boAccents.where((a) => !a.neutral && a.light.c < 0.15).toList()
    ..sort((a, b) => a.tintH.compareTo(b.tintH));
  // The vivid wheel first, so the picker's folded rows cover every hue.
  return [...vivid, ...pastel, ...neutrals];
}();

/// A Nostalgia surface palette: a hue, a chroma and a lightness offset on the
/// style's ladder (surfaces.css).
class BoSurface {
  final String id;
  final double h;
  final double c;
  final double l;
  const BoSurface(this.id, this.h, this.c, this.l);

  String get label => boLabel(id);
}

const List<BoSurface> boSurfaces = [
  BoSurface('onyx', 0, 0, -0.06),
  BoSurface('carbon', 248, 0.005, -0.035),
  BoSurface('neutral', 0, 0, -0.015),
  BoSurface('zinc', 286, 0.006, -0.025),
  BoSurface('iron', 248, 0.007, 0),
  BoSurface('steel', 258, 0.01, -0.005),
  BoSurface('ash', 245, 0.012, 0),
  BoSurface('smoke', 270, 0.006, 0.005),
  BoSurface('charcoal', 0, 0, 0.025),
  BoSurface('slate', 262, 0.03, -0.038),
  BoSurface('midnight-blue', 252, 0.022, 0.027),
  BoSurface('ocean', 228, 0.034, 0.038),
  BoSurface('pine', 165, 0.022, 0),
  BoSurface('olive', 135, 0.018, 0.03),
  BoSurface('stone', 58, 0.009, -0.02),
  BoSurface('sepia', 70, 0.024, 0),
  BoSurface('crimson', 18, 0.016, 0.018),
  BoSurface('plum', 330, 0.02, 0),
];

final Map<String, BoSurface> boSurfaceById = {for (final s in boSurfaces) s.id: s};

const List<String> boThemeIds = ['light', 'dark', 'system'];
const List<String> boRadiusIds = ['sharp', 'default', 'rounded', 'pill'];

/// BookOrbit's two styles, as the server names them.
const boStyleBookOrbit = 'bookorbit', boStyleNostalgia = 'nostalgia';
const List<String> boStyleIds = [boStyleBookOrbit, boStyleNostalgia];
const List<String> boBackgroundIds = [
  'none',
  'dots',
  'cross',
  'millimeter',
  'blueprint',
  'brushed',
  'scanlines',
  'carbon',
  'vinyl',
  'perforated',
  'aurora',
  'horizon',
  'glow',
  'mesh',
  'elevation',
  'prism',
  'spectrum',
  'spectrum-x',
  'spectrum-plus',
  'eclipse',
];

/// Backgrounds only Absorb draws, each with the BookOrbit background sent in
/// its place. Topo is in BookOrbit's main.css but not its list, so its server
/// would refuse it; Orbit is Absorb's own.
const Map<String, String> absorbOnlyBackgrounds = {'topo': 'vinyl', 'orbit': 'vinyl'};

/// The background picker's order: BookOrbit's, with Orbit and Topo beside Vinyl.
final List<String> absorbBackgroundPickerIds = [
  for (final id in boBackgroundIds) ...[
    id,
    if (id == 'vinyl') ...['orbit', 'topo'],
  ],
];

const int boSurfaceOpacityMin = 80;
const int boSurfaceOpacityMax = 100;
const int boGlowReachMax = 200;

/// "midnight-blue" -> "Midnight blue".
String boLabel(String id) {
  final words = id.replaceAll('-', ' ');
  return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
}

/// The user's theme as BookOrbit stores it (`/user-preferences/theme`). The
/// server's schema is strict, so [toJson] writes exactly these keys.
class BoThemePrefs {
  final String theme;
  final String accent;
  final String radius;
  final String background;
  final int brightness;
  final int surfaceOpacity;
  final String style;
  final String surfacePalette;
  final int glowReach;

  const BoThemePrefs({
    this.theme = 'dark',
    this.accent = 'teal',
    this.radius = 'default',
    this.background = 'vinyl',
    this.brightness = 35,
    this.surfaceOpacity = 92,
    this.style = boStyleNostalgia,
    this.surfacePalette = 'steel',
    this.glowReach = 50,
  });

  static const defaults = BoThemePrefs();

  BoAccent get accentPreset => boAccentById[accent] ?? boAccentById['teal']!;
  BoSurface get surface => boSurfaceById[surfacePalette] ?? boSurfaceById['steel']!;
  bool get isNostalgia => style == boStyleNostalgia;

  /// What is painted: Nostalgia pins no pattern and no lift, as BookOrbit does.
  String get appliedBackground => isNostalgia ? 'none' : background;
  int get appliedBrightness => isNostalgia ? 0 : brightness;

  BoThemePrefs copyWith({
    String? theme,
    String? accent,
    String? radius,
    String? background,
    int? brightness,
    int? surfaceOpacity,
    String? style,
    String? surfacePalette,
    int? glowReach,
  }) => BoThemePrefs(
    theme: theme ?? this.theme,
    accent: accent ?? this.accent,
    radius: radius ?? this.radius,
    background: background ?? this.background,
    brightness: brightness ?? this.brightness,
    surfaceOpacity: surfaceOpacity ?? this.surfaceOpacity,
    style: style ?? this.style,
    surfacePalette: surfacePalette ?? this.surfacePalette,
    glowReach: glowReach ?? this.glowReach,
  );

  /// Reads [raw] onto [base], keeping base's value for any key that is
  /// missing or not one BookOrbit accepts.
  static BoThemePrefs fromJson(Object? raw, {BoThemePrefs base = defaults}) {
    if (raw is! Map) return base;
    String pick(String key, List<String> ids, String fallback) {
      final v = raw[key];
      return v is String && ids.contains(v) ? v : fallback;
    }

    int whole(String key, int min, int max, int fallback) {
      final v = raw[key];
      return v is num && v == v.roundToDouble() && v >= min && v <= max ? v.toInt() : fallback;
    }

    return BoThemePrefs(
      theme: pick('theme', boThemeIds, base.theme),
      accent: pick('accent', boAccentById.keys.toList(), base.accent),
      radius: pick('radius', boRadiusIds, base.radius),
      background: pick('background', boBackgroundIds, base.background),
      brightness: whole('brightness', 0, 100, base.brightness),
      surfaceOpacity: whole('surfaceOpacity', boSurfaceOpacityMin, boSurfaceOpacityMax, base.surfaceOpacity),
      style: pick('style', boStyleIds, base.style),
      surfacePalette: pick('surfacePalette', boSurfaceById.keys.toList(), base.surfacePalette),
      glowReach: whole('glowReach', 0, boGlowReachMax, base.glowReach),
    );
  }

  Map<String, Object> toJson() => {
    'theme': theme,
    'accent': accent,
    'radius': radius,
    'background': background,
    'brightness': brightness,
    'surfaceOpacity': surfaceOpacity,
    'style': style,
    'surfacePalette': surfacePalette,
    'glowReach': glowReach,
  };

  @override
  bool operator ==(Object other) =>
      other is BoThemePrefs &&
      other.theme == theme &&
      other.accent == accent &&
      other.radius == radius &&
      other.background == background &&
      other.brightness == brightness &&
      other.surfaceOpacity == surfaceOpacity &&
      other.style == style &&
      other.surfacePalette == surfacePalette &&
      other.glowReach == glowReach;

  @override
  int get hashCode =>
      Object.hash(theme, accent, radius, background, brightness, surfaceOpacity, style, surfacePalette, glowReach);
}

/// A PUT replaces the settings row, so preserve fields the server supplied
/// that this client does not edit.
Map<String, Object?> boThemePutSettings(
  Map<String, Object?>? server,
  BoThemePrefs merged,
) => {...?server, ...merged.toJson()};

/// A ready-made look: everything but the mode and corners, which stay the
/// user's own.
class BoThemeTemplate {
  final String name;
  final String description;
  final String style;
  final String accent;
  final String surfacePalette;
  final String background;
  final int brightness;
  final int glowReach;
  const BoThemeTemplate({
    required this.name,
    required this.description,
    required this.style,
    required this.accent,
    this.surfacePalette = 'steel',
    this.background = 'none',
    this.brightness = 35,
    this.glowReach = 50,
  });

  BoThemePrefs applyTo(BoThemePrefs p) => p.copyWith(
    style: style,
    accent: accent,
    surfacePalette: surfacePalette,
    background: background,
    brightness: brightness,
    glowReach: glowReach,
  );

  /// Whether [p] already looks like this template. Keys a style ignores
  /// (Nostalgia's pattern and brightness, BookOrbit's surface) don't count.
  bool matches(BoThemePrefs p) {
    if (p.style != style || p.accent != accent || p.glowReach != glowReach) return false;
    return style == boStyleNostalgia
        ? p.surfacePalette == surfacePalette
        : p.background == background && p.brightness == brightness;
  }
}

/// Eight looks, four per style, spread round the hue wheel so no two read
/// alike in either mode.
const List<BoThemeTemplate> boThemeTemplates = [
  BoThemeTemplate(
    name: 'Orbit',
    description: 'Teal on tinted glass, vinyl grooves',
    style: boStyleBookOrbit,
    accent: 'teal',
    background: 'vinyl',
  ),
  BoThemeTemplate(
    name: 'Ember',
    description: 'Orange that rises from the top of the page',
    style: boStyleBookOrbit,
    accent: 'orange',
    background: 'glow',
    brightness: 30,
    glowReach: 100,
  ),
  BoThemeTemplate(
    name: 'Night Shift',
    description: 'Indigo on deep blue, for listening in the dark',
    style: boStyleNostalgia,
    accent: 'indigo',
    surfacePalette: 'midnight-blue',
    glowReach: 80,
  ),
  BoThemeTemplate(
    name: 'Grove',
    description: 'Lime on olive grounds',
    style: boStyleNostalgia,
    accent: 'lime',
    surfacePalette: 'olive',
  ),
  BoThemeTemplate(
    name: 'Parchment',
    description: 'Amber on old paper, easy in daylight',
    style: boStyleNostalgia,
    accent: 'amber',
    surfacePalette: 'sepia',
    glowReach: 30,
  ),
  BoThemeTemplate(
    name: 'Velvet',
    description: 'Raspberry pooled in every corner',
    style: boStyleBookOrbit,
    accent: 'raspberry',
    background: 'mesh',
    brightness: 20,
    glowReach: 60,
  ),
  BoThemeTemplate(
    name: 'Tide',
    description: 'Blue and its opposite, across the page',
    style: boStyleBookOrbit,
    accent: 'electric-blue',
    background: 'eclipse',
    brightness: 25,
    glowReach: 60,
  ),
  BoThemeTemplate(
    name: 'Graphite',
    description: 'Black and white, nothing else',
    style: boStyleNostalgia,
    accent: 'white',
    surfacePalette: 'onyx',
    glowReach: 0,
  ),
];
