import 'package:absorb/widgets/ebook_reader_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('readerTurnsMirrored', () {
    test('mirrors paged right-to-left books', () {
      expect(
        readerTurnsMirrored(rtl: true, scroll: false, focusView: false),
        isTrue,
      );
    });

    test('keeps left-to-right books as they are', () {
      expect(
        readerTurnsMirrored(rtl: false, scroll: false, focusView: false),
        isFalse,
      );
    });

    test('does not mirror scroll mode', () {
      expect(
        readerTurnsMirrored(rtl: true, scroll: true, focusView: false),
        isFalse,
      );
    });

    test(
      'does not mirror sentence or word mode, whose swipes are not mirrored',
      () {
        expect(
          readerTurnsMirrored(rtl: true, scroll: false, focusView: true),
          isFalse,
        );
      },
    );
  });

  group('readerPreviewClip', () {
    final long = List.generate(30, (i) => 'word$i').join(' ');

    test('leaves short text alone', () {
      expect(
        readerPreviewClip('A short line.', fromEnd: true),
        'A short line.',
      );
      expect(
        readerPreviewClip('A short line.', fromEnd: false),
        'A short line.',
      );
    });

    test(
      'a paragraph clipped from the end opens with an ellipsis on a word',
      () {
        final clip = readerPreviewClip(long, fromEnd: true);
        expect(clip, startsWith('…word'));
        expect(long.endsWith(clip.substring(1)), isTrue);
        expect(clip.length, lessThanOrEqualTo(71));
      },
    );

    test(
      'a paragraph clipped from the start ends with an ellipsis on a word',
      () {
        final clip = readerPreviewClip(long, fromEnd: false);
        expect(clip, endsWith('…'));
        expect(long.startsWith(clip.substring(0, clip.length - 1)), isTrue);
        expect(clip, isNot(contains('… ')));
      },
    );
  });
}
