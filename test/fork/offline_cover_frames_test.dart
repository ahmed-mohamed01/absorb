import 'dart:convert';

import 'package:absorb/services/fork/offline_cover_frames.dart';
import 'package:flutter_test/flutter_test.dart';

String _session(Object? frame) => jsonEncode({
  'libraryItem': {
    'media': {if (frame != null) 'coverAspectRatio': frame},
  },
});

Map<String, dynamic> _entity(String id, {Object? frame, String? key}) => {
  'id': id,
  if (key != null) '_absorbingKey': key,
  'media': {
    'metadata': {'title': id},
    if (frame != null) 'coverAspectRatio': frame,
  },
};

void main() {
  group('forkSavedFrame', () {
    test('reads the frame saved with a download', () {
      expect(forkSavedFrame(_session(2 / 3)), closeTo(2 / 3, 1e-9));
      expect(forkSavedFrame(_session(1)), 1.0);
    });

    test('is null without a frame or with bad data', () {
      expect(forkSavedFrame(null), isNull);
      expect(forkSavedFrame(''), isNull);
      expect(forkSavedFrame(_session(null)), isNull);
      expect(forkSavedFrame('{not json'), isNull);
      expect(forkSavedFrame(jsonEncode({'libraryItem': 'x'})), isNull);
    });
  });

  group('forkStampOfflineFrames', () {
    test('gives each offline entity its saved frame', () {
      final ebook = _entity('a');
      final audio = _entity('b');
      final none = _entity('c');
      forkStampOfflineFrames(
        [ebook, audio, none],
        {'a': _session(2 / 3), 'b': _session(1.0), 'c': null},
      );
      expect(ebook['media']['coverAspectRatio'], closeTo(2 / 3, 1e-9));
      expect(audio['media']['coverAspectRatio'], 1.0);
      expect((none['media'] as Map).containsKey('coverAspectRatio'), isFalse);
    });

    test('keeps a frame the entity already has', () {
      final e = _entity('a', frame: 1.0);
      forkStampOfflineFrames([e], {'a': _session(2 / 3)});
      expect(e['media']['coverAspectRatio'], 1.0);
    });

    test('matches an episode by its download key', () {
      final e = _entity('show', key: 'show-ep');
      forkStampOfflineFrames([e], {'show-ep': _session(1.0)});
      expect(e['media']['coverAspectRatio'], 1.0);
    });
  });

  group('server shapes store', () {
    test('round-trips', () {
      final shapes = {'dashboard': true, 'lib1': false};
      expect(forkDecodeServerShapes(forkEncodeServerShapes(shapes)), shapes);
    });

    test('reads bad data as empty', () {
      expect(forkDecodeServerShapes(null), isEmpty);
      expect(forkDecodeServerShapes('[1]'), isEmpty);
      expect(forkDecodeServerShapes('nope'), isEmpty);
      expect(forkDecodeServerShapes('{"a":1,"b":true}'), {'b': true});
    });
  });
}
