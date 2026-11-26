/// Chapter labels for Constellations' entity pages, from what the cut shows:
/// the chronicle's visible chapter units first, then the section titles.
library;

import 'chronicle_cut.dart';
import 'story_guide_model.dart';

/// A visible chronicle unit: its end and its chapter label ("Ch 4-5").
typedef GuideUnit = ({GuideAnchor through, String chapter});

final _chapterNumber = RegExp(
  r'^\s*(?:chapter|ch\.?)\s*(\d+)(?:\s*[-–]\s*(\d+))?',
  caseSensitive: false,
);
final _shortChapter = RegExp(r'^Ch\s+');

int? guideChapterNumber(String? label, {bool endOfRange = false}) {
  final match = label == null ? null : _chapterNumber.firstMatch(label);
  final number = (endOfRange ? match?.group(2) : null) ?? match?.group(1);
  return number == null ? null : int.tryParse(number);
}

String chronicleChapterLabel(
  StoryGuide g,
  ChronicleEntry entry, {
  bool long = false,
}) {
  final chapter = entry.chapter;
  if (chapter == null)
    return guideSectionChapter(g, entry.through.s, long: long);
  return long ? chapter.replaceFirst(_shortChapter, 'Chapter ') : chapter;
}

/// Every unit any shown entity's visible timeline has, in reading order,
/// once each. An entry without a chapter names its unit by the section of its
/// own end. Computed once per cut.
List<GuideUnit> guideUnits(StoryGuide g, Map<String, ChronicleView> chronicle) {
  final byEnd = <(int, int), GuideUnit>{};
  for (final labelled in [true, false]) {
    for (final view in chronicle.values) {
      for (final entry in view.timeline) {
        final chapter = entry.chapter;
        if ((chapter != null) != labelled) continue;
        final at = entry.through;
        byEnd.putIfAbsent((
          at.s,
          at is GuideQuote ? at.o : -1,
        ), () => (through: at, chapter: chronicleChapterLabel(g, entry)));
      }
    }
  }
  return byEnd.values.toList()..sort((x, y) => x.through.compareTo(y.through));
}

final _chipChapterWord = RegExp(
  r'^(chapter|chap\.?|ch\.?)\s*',
  caseSensitive: false,
);
final _chipChapterNumber = RegExp(r'^(\d+|[IVXLCDM]+)\b');

/// A section title cut down for the chip: "Chapter 13: The Cleansing" reads
/// "Ch 13", "Chap. XIV" reads "Ch XIV"; any other title is kept whole.
String constellationsChipSection(String title) {
  final word = _chipChapterWord.matchAsPrefix(title.trim());
  if (word == null) return title;
  final number = _chipChapterNumber.firstMatch(
    title.trim().substring(word.end),
  );
  return number == null ? title : 'Ch ${number[1]}';
}

/// The title of the section [s] is in: its own, else the nearest titled
/// section before it.
String? guideChapterTitle(StoryGuide g, int s) {
  for (var i = s; i >= 0; i--) {
    final title = g.section(i)?.title;
    if (title != null && title.trim().isNotEmpty) return title.trim();
  }
  return null;
}

/// The chapter section [s] is in, from titles at or before it only: the
/// number in the nearest title, else that title, else its place in the spine.
/// [long] gives "Chapter N" instead of "Ch N".
String guideSectionChapter(StoryGuide g, int s, {bool long = false}) {
  final prefix = long ? 'Chapter' : 'Ch';
  final title = guideChapterTitle(g, s);
  if (title == null) return '$prefix ${s + 1}';
  final number = _chapterNumber.firstMatch(title)?.group(1);
  return number == null ? title : '$prefix $number';
}

/// The chapter [at] is in: the first visible unit ending at or after it,
/// else [guideSectionChapter] of its section.
String guideChapter(
  StoryGuide g,
  List<GuideUnit> units,
  GuideAnchor at, {
  bool long = false,
}) {
  for (final unit in units) {
    if (unit.through.compareTo(at) >= 0) {
      return long
          ? unit.chapter.replaceFirst(_shortChapter, 'Chapter ')
          : unit.chapter;
    }
  }
  return guideSectionChapter(g, at.s, long: long);
}
