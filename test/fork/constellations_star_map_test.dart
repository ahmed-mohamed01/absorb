import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/constellations_star_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stars take BookOrbit\'s colours for each theme', () {
    final light = ColorScheme.fromSeed(seedColor: Colors.teal);
    final dark = ColorScheme.fromSeed(
      seedColor: Colors.teal,
      brightness: Brightness.dark,
    );
    expect(starMapColor(GuideTab.people, light), const Color(0xFFDDA900));
    expect(starMapColor(GuideTab.places, light), const Color(0xFF3D73B6));
    expect(starMapColor(GuideTab.terms, light), const Color(0xFF696969));
    expect(starMapColor(GuideTab.people, dark), const Color(0xFFEDC812));
    expect(starMapColor(GuideTab.places, dark), const Color(0xFF6FA7EE));
    expect(starMapColor(GuideTab.terms, dark), const Color(0xFFA7A6A6));
  });
}
