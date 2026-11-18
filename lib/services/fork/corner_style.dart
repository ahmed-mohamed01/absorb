// Fork-owned: the Corners choice's local part and the radii it gives.
// Plain Dart so the choice logic is unit-tested. See FORK_NOTES.md.
import 'dart:math' as math;

/// Whose corners the app wears, under the Absorb look and BookOrbit themes
/// alike. Sharp, Default and Rounded are the theme's own radius (synced with
/// BookOrbit); Absorb is upstream's radii, kept on this device only, since
/// BookOrbit's schema has no such value.
enum ForkCornerStyle {
  /// The theme's radius (`BoThemePrefs.radius`, Default 10 px unless changed).
  theme,

  /// Upstream Absorb's own radii, untouched.
  absorb,
}

const forkCornerStyleDefault = ForkCornerStyle.theme;

/// The Corners choice's id for Absorb, beside BookOrbit's radius ids.
const forkAbsorbCornersId = 'absorb';

/// The radius upstream's grow-from-cover animation starts at: about a cover's
/// own corner.
const forkGrowStartRadius = 10.0;

/// The Corners segment shown for [style] and the theme's [radius] id.
/// BookOrbit's Round is a hair rounder than Rounded; it shows as Rounded.
String forkCornersShown(ForkCornerStyle style, String radius) =>
    style == ForkCornerStyle.absorb
        ? forkAbsorbCornersId
        : (radius == 'pill' ? 'rounded' : radius);

ForkCornerStyle forkCornerStyleFromId(String? id) => ForkCornerStyle.values
    .firstWhere((s) => s.name == id, orElse: () => forkCornerStyleDefault);

/// The radii one base radius [r] gives each kind of surface. Controls stay
/// small whatever the base, so a Rounded theme never turns buttons into pills.
typedef ForkCornerRadii = ({double card, double control, double sheet, double dialog});

ForkCornerRadii forkCornerRadii(double r) =>
    (card: r, control: math.min(r, 8.0), sheet: r + 6, dialog: r + 4);

/// The corner of a sheet growing out of a cover, [t] of the way open, ending
/// on the sheet's own top corner [sheet]. Null leaves upstream's curve as is.
double? forkGrowCorner(double t, {required double? sheet}) {
  if (sheet == null) return null;
  final from = math.min(forkGrowStartRadius, sheet);
  return from + (sheet - from) * t.clamp(0.0, 1.0);
}
