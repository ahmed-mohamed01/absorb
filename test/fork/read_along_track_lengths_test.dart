import 'package:absorb/services/fork/read_along_track_lengths.dart';
import 'package:absorb/services/fork/track_lengths.dart';
import 'package:absorb/services/media_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('saved file lengths are used only when they fit', () {
    expect(forkParseTrackLengths(null, 3), isNull);
    expect(forkParseTrackLengths('not json', 3), isNull);
    expect(forkParseTrackLengths('[7196.6,7152.8]', 3), isNull);
    expect(forkParseTrackLengths('[7196.6,7152.8,6742.9]', 3), [
      7196.6,
      7152.8,
      6742.9,
    ]);
    expect(forkParseTrackLengths('[7196.6,null,0]', 3), [7196.6, null, null]);
  });

  test('saved file lengths lay the read along without hanging', () async {
    SharedPreferences.setMockInitialValues({
      'fork_read_along_tracks_1_2': '[12.0,10.0]',
    });
    final overlay = MediaOverlay.fromBookOrbit({
      'items': [
        for (final (a, b) in [
          ('a.mp4', 0.0),
          ('a.mp4', 9.0),
          ('b.mp4', 0.0),
          ('b.mp4', 8.0),
        ])
          {
            'audioHref': a,
            'textHref': 'c.xhtml',
            'textFragment': 's$b$a',
            'clipBeginSeconds': b,
            'clipEndSeconds': b + 1,
          },
      ],
    })!;
    final laid = await forkReadAlongOnRealTracks(
      '1',
      2,
      overlay,
      Uri.parse('https://example.invalid/x.epub'),
      const {},
      null,
    ).timeout(const Duration(seconds: 2));
    expect([for (final t in laid.tracks) t.start], [0.0, 12.0]);
  });
}
