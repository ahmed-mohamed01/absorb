// Fork-owned: turns BookOrbit theme preferences into the colours Absorb paints
// with, following BookOrbit's token ladders (tokens.css for the BookOrbit
// style, styles/nostalgia.css + surfaces.css for Nostalgia). See FORK_NOTES.md.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'bo_theme.dart';

/// Every colour one mode of a theme needs.
class BoPalette {
  final Brightness brightness;
  final Color ground;
  final Color groundLow;
  final Color card;
  final Color raised;
  final Color muted;
  final Color edge;
  final Color outline;
  final Color foreground;
  final Color mutedForeground;
  final Color primary;
  final Color onPrimary;
  final Color dot;

  /// The accent's hue, which Spectrum, Eclipse and Prism fan out from.
  final double tintH;

  /// How strongly the top glow wears the accent (tokens.css: 38% light, 60% dark).
  final double glowAlpha;

  const BoPalette({
    required this.brightness,
    required this.ground,
    required this.groundLow,
    required this.card,
    required this.raised,
    required this.muted,
    required this.edge,
    required this.outline,
    required this.foreground,
    required this.mutedForeground,
    required this.primary,
    required this.onPrimary,
    required this.dot,
    required this.tintH,
    required this.glowAlpha,
  });

  bool get isDark => brightness == Brightness.dark;

  /// The accent, or a colour taken from a cover, as this mode shows it.
  static ({Oklch shade, bool inkWhite, double hue, bool neutral}) _accent(
      BoThemePrefs p, Brightness b, Color? coverAccent) {
    final dark = b == Brightness.dark;
    if (coverAccent != null) {
      final o = Oklch.fromColor(coverAccent);
      final c = math.min(o.c, 0.2);
      final shade = dark ? Oklch(math.max(o.l, 0.74), c, o.h) : Oklch(o.l.clamp(0.45, 0.6).toDouble(), c, o.h);
      return (shade: shade, inkWhite: !dark && shade.l < 0.66, hue: o.h, neutral: o.c < 0.02);
    }
    final a = p.accentPreset;
    var shade = dark ? a.dark : a.light;
    // Nostalgia dark lifts accents to their classic 400-shade brightness.
    if (dark && p.isNostalgia) shade = shade.withL(math.max(shade.l, 0.78));
    return (shade: shade, inkWhite: dark ? a.darkInkWhite : a.lightInkWhite, hue: a.tintH, neutral: a.neutral);
  }

  static final _resolved = <(BoThemePrefs, Brightness, Color?, bool), BoPalette>{};

  /// The palette for [p] in [brightness]. The same inputs give back the same
  /// object, so a page or tile whose theme didn't change keeps its drawing.
  static BoPalette resolve(BoThemePrefs p, Brightness brightness, {Color? coverAccent, bool flat = false}) {
    final key = (p, brightness, coverAccent, flat);
    final hit = _resolved.remove(key);
    final palette = hit ?? _build(p, brightness, coverAccent: coverAccent, flat: flat);
    // Most recently used last; enough for the Themes sheet's tiles in both modes.
    _resolved[key] = palette;
    if (_resolved.length > 96) _resolved.remove(_resolved.keys.first);
    return palette;
  }

  static BoPalette _build(BoThemePrefs p, Brightness brightness, {Color? coverAccent, required bool flat}) {
    final dark = brightness == Brightness.dark;
    final acc = _accent(p, brightness, coverAccent);
    final primary = acc.shade.toColor();
    final onPrimary = acc.inkWhite ? Colors.white : const Oklch(0.145, 0, 0).toColor();

    late double h, c;
    late Oklch ground, card, raised, muted, edge, outline, fg, mutedFg, dot;
    Color? edgeColor;
    if (p.isNostalgia) {
      final s = p.surface;
      h = s.h;
      c = s.c;
      if (dark) {
        ground = Oklch(0.167 + s.l, c, h);
        card = Oklch(0.232 + s.l, c, h);
        raised = Oklch(0.262 + s.l, c, h);
        muted = Oklch(0.307 + s.l, c, h);
        edge = Oklch(0.402 + s.l, c * 1.4, h);
        outline = Oklch(0.48 + s.l, c * 1.4, h);
        fg = const Oklch(1, 0, 0);
        mutedFg = Oklch(0.76, c * 0.6, h);
        dot = Oklch(0.302 + s.l, c, h);
      } else {
        final k = s.l * 0.4;
        ground = Oklch(0.955 + k, c * 0.6, h);
        card = Oklch(0.99 + k, c * 0.3, h);
        raised = Oklch(0.965 + k, c * 0.6, h);
        muted = Oklch(0.94 + k, c * 0.6, h);
        edge = Oklch(0.87 + k, c * 1.2, h);
        outline = Oklch(0.72 + k, c * 1.2, h);
        fg = Oklch(0.2, c * 0.6, h);
        mutedFg = Oklch(0.5, c * 0.6, h);
        dot = Oklch(0.83 + k, c * 0.8, h);
      }
    } else {
      h = acc.hue;
      final lift = dark ? p.appliedBrightness / 100 * 0.12 : 0.0;
      c = acc.neutral ? 0 : (dark ? 0.0175 : 0.006);
      if (dark) {
        ground = Oklch(0.145 + lift, c, h);
        card = Oklch(0.18 + lift, c, h);
        raised = Oklch(0.235 + lift, c, h);
        muted = Oklch(0.245 + lift, c, h);
        edge = Oklch(0.3 + lift, c, h);
        // tokens.css draws dark borders as white at 10%.
        edgeColor = Colors.white.withValues(alpha: 0.1);
        outline = Oklch(0.45 + lift, c, h);
        fg = Oklch(0.985, 0.001, h);
        mutedFg = Oklch(0.725, 0.001, h);
        dot = Oklch(0.3 + lift, c, h);
      } else {
        ground = Oklch(0.99, c, h);
        card = Oklch(0.975, c, h);
        raised = Oklch(0.955, c, h);
        muted = Oklch(0.93, c, h);
        edge = Oklch(0.878, c, h);
        outline = Oklch(0.7, c, h);
        fg = Oklch(0.145, c, h);
        mutedFg = Oklch(0.52, 0.001, h);
        dot = Oklch(0.82, c, h);
      }
    }

    // Black background: OLED black in dark, clean white in light, keeping
    // the ladder's hue in the raised steps.
    if (flat) {
      if (dark) {
        ground = const Oklch(0, 0, 0);
        card = Oklch(0.15, c, h);
        raised = Oklch(0.19, c, h);
        muted = Oklch(0.22, c, h);
      } else {
        ground = const Oklch(1, 0, 0);
      }
    }

    final groundC = ground.toColor();
    return BoPalette(
      brightness: brightness,
      ground: groundC,
      groundLow: Color.lerp(groundC, card.toColor(), 0.5)!,
      card: card.toColor(),
      raised: raised.toColor(),
      muted: muted.toColor(),
      edge: edgeColor ?? edge.toColor(),
      outline: outline.toColor(),
      foreground: fg.toColor(),
      mutedForeground: mutedFg.toColor(),
      primary: primary,
      onPrimary: onPrimary,
      dot: dot.toColor(),
      tintH: acc.hue,
      glowAlpha: dark ? 0.6 : 0.38,
    );
  }

  /// A Material scheme on these colours. Tertiary and error come from a seed
  /// of the accent, since BookOrbit has no tokens for them.
  ColorScheme toScheme() {
    final seed = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
    );
    final tint = Color.lerp(card, primary, isDark ? 0.22 : 0.16)!;
    return seed.copyWith(
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: tint,
      onPrimaryContainer: foreground,
      secondary: primary,
      onSecondary: onPrimary,
      secondaryContainer: Color.lerp(card, primary, isDark ? 0.28 : 0.2),
      onSecondaryContainer: foreground,
      surface: ground,
      onSurface: foreground,
      onSurfaceVariant: mutedForeground,
      surfaceDim: ground,
      surfaceBright: raised,
      surfaceContainerLowest: ground,
      surfaceContainerLow: groundLow,
      surfaceContainer: card,
      surfaceContainerHigh: card,
      surfaceContainerHighest: raised,
      outline: outline,
      outlineVariant: edge,
      surfaceTint: Colors.transparent,
      inversePrimary: Color.lerp(primary, isDark ? Colors.black : Colors.white, 0.35),
    );
  }

  /// BookOrbit's corner presets, held at a tighter scale than its web values.
  static double radiusFor(String id) => switch (id) {
        'sharp' => 2,
        'rounded' => 14,
        'pill' => 16,
        _ => 10,
      };
}
