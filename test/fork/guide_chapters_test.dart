import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/chronicle_cut.dart';
import 'package:absorb/services/fork/guide_chapters.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('test/fork/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late StoryGuide bob;
  late List<GuideUnit> units;

  setUp(() {
    final json = _json('bob_guide.json');
    json['chronicle'] = _json('bob_chronicle.json');
    bob = StoryGuide.fromJson(json);
    units = guideUnits(
      bob,
      cutAll((
        guide: bob,
        cut: (s: 21, o: 5000, placedQuotes: const {}, matches: true),
      )).chronicle,
    );
  });

  test('units are the visible chapter units in reading order, once each', () {
    expect(units.map((u) => u.chapter), [
      'Ch 1',
      'Ch 2',
      'Ch 3',
      'Ch 4-5',
      'Ch 6',
      'Ch 7',
      'Ch 8',
      'Ch 9-10',
      'Ch 11',
      'Ch 12',
      'Ch 13',
    ]);
  });

  test('an anchor reads as the visible unit holding it', () {
    expect(guideChapter(bob, units, const GuideQuote(7, 13267, 'x')), 'Ch 3');
    expect(
      guideChapter(bob, units, const GuideQuote(18, 1, 'x'), long: true),
      'Chapter 11',
    );
    expect(guideChapter(bob, units, const GuideSectionEnd(16)), 'Ch 9-10');
  });

  test('past the last visible unit it falls back to the section titles', () {
    expect(guideChapter(bob, units, const GuideSectionEnd(21)), 'Ch 14');
    expect(
      guideChapter(bob, units, const GuideQuote(21, 10, 'x'), long: true),
      'Chapter 14',
    );
    expect(guideChapter(bob, const [], const GuideQuote(7, 1, 'x')), 'Ch 3');
  });

  test('a title without a chapter number reads as itself', () {
    final g = StoryGuide.fromJson({
      'sections': [
        {'s': 1, 'title': 'Prologue', 'chars': 10, 'h': 'a'},
      ],
    });
    expect(guideChapter(g, const [], const GuideSectionEnd(2)), 'Prologue');
    expect(guideChapter(g, const [], const GuideSectionEnd(0)), 'Ch 1');
    expect(
      guideChapter(g, const [], const GuideSectionEnd(0), long: true),
      'Chapter 1',
    );
  });

  test('an entry without a chapter names its unit by its own section', () {
    final json = _json('bob_guide.json');
    final chronicle = _json('bob_chronicle.json');
    for (final entity in (chronicle['entities'] as Map).values) {
      for (final entry in (entity as Map)['timeline'] as List) {
        if (((entry as Map)['through'] as Map)['s'] == 13) {
          entry.remove('chapter');
        }
      }
    }
    json['chronicle'] = chronicle;
    final g = StoryGuide.fromJson(json);
    final shown = guideUnits(
      g,
      cutAll((
        guide: g,
        cut: (s: 21, o: 5000, placedQuotes: const {}, matches: true),
      )).chronicle,
    );

    expect(guideChapter(g, shown, const GuideQuote(13, 5, 'x')), 'Ch 8');
    expect(guideChapter(g, shown, const GuideQuote(15, 5, 'x')), 'Ch 9-10');
  });

  test('the reader\'s unit is named by its own chapter label', () {
    ReaderCut cut(int s, int? o) =>
        (s: s, o: o, placedQuotes: const {}, matches: true);
    expect(readerUnit(bob, cut(15, 100)), (
      s: 16,
      readerS: 15,
      chapter: 'Ch 9-10',
    ));
    expect(readerUnit(bob, cut(21, 5000)), (
      s: 21,
      readerS: 21,
      chapter: 'Ch 14',
    ));
    expect(readerUnit(bob, cut(22, null)), isNull);
  });
}
