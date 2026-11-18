// Fork-owned: Styles, whole looks for the Themes sheet. Each is a BookOrbit
// template (accent, background, brightness and glow, which sync) plus a type
// pairing, which stays on this device so BookOrbit's server and the official
// apps never see it. See FORK_NOTES.md.
import 'dart:ui' show Color, FontStyle, FontWeight;

import 'package:fork_assets/fork_assets.dart';

import 'bo_theme.dart';

/// A type pairing: Inter for text, [heading] for titles and headings.
class ForkType {
  final String id;
  final String label;
  final String heading;
  final FontWeight weight;
  final bool italic;
  const ForkType(this.id, this.label, this.heading, this.weight, {this.italic = false});

  FontStyle get style => italic ? FontStyle.italic : FontStyle.normal;
}

/// The pairings Custom offers. BookOrbit's own (Fraunces) comes first and is
/// what the BookOrbit style wears when none is picked.
const List<ForkType> forkTypes = [
  ForkType('fraunces', 'Fraunces', forkFrauncesFont, FontWeight.w600),
  ForkType('fraunces-italic', 'Fraunces Italic', forkFrauncesFont, FontWeight.w600, italic: true),
  ForkType('baskerville', 'Baskerville', forkLibreBaskervilleFont, FontWeight.w700),
  ForkType('grotesk', 'Grotesk', forkSpaceGroteskFont, FontWeight.w600),
  ForkType('source', 'Source Serif', forkSourceSerifFont, FontWeight.w700),
  ForkType('oswald', 'Oswald', forkOswaldFont, FontWeight.w600),
  ForkType('mono', 'Mono', forkJetBrainsMonoFont, FontWeight.w600),
  ForkType('inter', 'Inter', forkInterFont, FontWeight.w700),
];

final Map<String, ForkType> forkTypeById = {for (final t in forkTypes) t.id: t};

/// [id] when it names a pairing in [forkTypes], else null (a saved or stored
/// value from an older or newer build).
String? forkKnownType(Object? id) => id is String && forkTypeById.containsKey(id) ? id : null;

/// The pairing a theme wears with no type picked: BookOrbit's own (Fraunces)
/// in the BookOrbit style, none (the phone's font) in Nostalgia.
ForkType? forkOwnType(BoThemePrefs p) => p.isNostalgia ? null : forkTypes.first;

/// A whole look: colours, background and type.
class ForkStyle {
  final String name;
  final String description;
  final BoThemeTemplate template;

  /// The pairing, or null for the style's own (Fraunces in BookOrbit).
  final String? type;

  /// An Absorb-only background drawn in place of [template]'s, which is its
  /// stand-in for BookOrbit (absorbOnlyBackgrounds).
  final String? absorbBackground;

  /// The heading its tile shows, so no two tiles read alike.
  final String sample;

  /// An exact accent drawn in place of [template]'s, which is the nearest
  /// BookOrbit accent and what the account gets. Shaded per mode as a cover
  /// colour is.
  final Color? tint;

  const ForkStyle({
    required this.name,
    required this.description,
    required this.template,
    required this.sample,
    this.type,
    this.absorbBackground,
    this.tint,
  });
}

/// Shorthand for a BookOrbit-style template, which every Style uses.
BoThemeTemplate _look(String accent, String background, {int brightness = 35, int glowReach = 50}) => BoThemeTemplate(
  name: '',
  description: '',
  style: boStyleBookOrbit,
  accent: accent,
  background: background,
  brightness: brightness,
  glowReach: glowReach,
);

/// The Styles after the Absorb tile, BookOrbit's own first.
final List<ForkStyle> forkStyles = [
  ForkStyle(
    name: 'BookOrbit',
    description: 'BookOrbit\'s own: gold on warm dark, an orbit ring, Fraunces',
    template: _look('marigold', 'vinyl'),
    absorbBackground: 'orbit',
    // BookOrbit's app gold, #E5C275 (oklch 0.83 0.10 86): Marigold is more yellow.
    tint: const Color(0xFFE5C275),
    sample: 'Continue reading',
  ),
  ForkStyle(
    name: 'Lectern',
    description: 'Coral contour lines, Source Serif',
    template: _look('coral', 'vinyl', brightness: 30, glowReach: 60),
    absorbBackground: 'topo',
    type: 'source',
    sample: 'Tonight\'s chapter',
  ),
  ForkStyle(
    name: 'Blueprint',
    description: 'Cyan lines on navy, mono headings',
    template: _look('cyan', 'blueprint', brightness: 25, glowReach: 40),
    type: 'mono',
    sample: '// up_next',
  ),
  ForkStyle(
    name: 'Study',
    description: 'Moss green, brushed paper, Baskerville',
    template: _look('celadon', 'brushed', brightness: 30, glowReach: 70),
    type: 'baskerville',
    sample: 'From the shelf',
  ),
  ForkStyle(
    name: 'Aurora',
    description: 'Violet northern lights, Space Grotesk',
    template: _look('violet', 'aurora', brightness: 20, glowReach: 60),
    type: 'grotesk',
    sample: 'Late listening',
  ),
  ForkStyle(
    name: 'Darkroom',
    description: 'Safelight red over scanlines, Oswald',
    template: _look('scarlet', 'scanlines', brightness: 15, glowReach: 40),
    type: 'oswald',
    sample: 'Now playing',
  ),
  ForkStyle(
    name: 'Eclipse',
    description: 'White on black around a dark sun',
    template: _look('white', 'eclipse', brightness: 10, glowReach: 30),
    type: 'inter',
    sample: 'Side B',
  ),
  ForkStyle(
    name: 'Boudoir',
    description: 'Pink dots and Fraunces Italic',
    template: _look('pink', 'dots', brightness: 25, glowReach: 60),
    type: 'fraunces-italic',
    sample: 'After hours',
  ),
];
