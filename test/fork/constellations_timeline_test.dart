import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/constellations_timeline.dart';
import 'package:flutter_test/flutter_test.dart';

ChronicleEntry _entry(String chapter, String? note) => ChronicleEntry(
  through: const GuideSectionEnd(1),
  chapter: chapter,
  note: note,
  at: const GuideSectionEnd(1),
);

void main() {
  List<String> shape(List<ChronicleEntry> timeline) => [
    for (final c in timelineChapters(timeline, (e) => e.chapter!))
      '${c.label}: ${c.entries.map((e) => e.note ?? '-').join(' | ')}',
  ];

  test('entries of one chapter share its heading, in order', () {
    expect(
      shape([
        _entry('108', 'Blames Zluth.'),
        _entry('129', 'Takes command.'),
        _entry('129', 'Bellows a retreat.'),
      ]),
      ['108: Blames Zluth.', '129: Takes command. | Bellows a retreat.'],
    );
  });

  test('no-change entries drop beside a note, and stay once alone', () {
    expect(
      shape([
        _entry('93', null),
        _entry('129', null),
        _entry('129', 'Takes command.'),
        _entry('129', null),
        _entry('130', null),
        _entry('130', null),
      ]),
      ['93: -', '129: Takes command.', '130: -'],
    );
  });
}
