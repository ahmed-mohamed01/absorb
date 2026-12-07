import 'package:absorb/services/bookorbit_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const epub = {
    'id': 1,
    'format': 'epub',
    'mediaOverlay': {'available': true},
  };

  for (final (name, audio, overlay, matches) in [
    ('within five percent', 1040, 1000, true),
    ('at the five percent boundary', 950, 1000, true),
    ('beyond five percent but within 300 seconds', 1051, 1000, false),
    ('at the 300-second cap', 10300, 10000, true),
    ('beyond 300 seconds but within five percent', 10301, 10000, false),
    ('zero overlay duration', 1000, 0, false),
  ]) {
    test('enabled read-along with $name', () {
      final match = BookOrbitMapper.matchingReadAlong(
        {
          'readAloudSync': {
            'state': 'enabled',
            'overlayFileId': 1,
            'audioDurationSeconds': audio,
            'overlayDurationSeconds': overlay,
          },
        },
        [epub],
      );

      expect(
        match,
        matches
            ? (
                file: epub,
                narration: overlay.toDouble(),
                audio: audio.toDouble(),
              )
            : isNull,
      );
    });
  }
}
