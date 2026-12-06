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

StoryGuide _bob({
  Map<String, dynamic>? chronicle,
  bool withChronicle = true,
  Map<String, dynamic>? guide,
}) {
  final json = guide ?? _json('bob_guide.json');
  if (withChronicle) {
    json['chronicle'] = chronicle ?? _json('bob_chronicle.json');
  }
  return StoryGuide.fromJson(json).withProvenance(null);
}

ReaderCut _cut(int s, int? o) =>
    (s: s, o: o, placedQuotes: const {}, matches: true);

({GuideView view, Map<String, ChronicleView> pages}) _at(
  StoryGuide g,
  int s,
  int? o,
) {
  final cut = _cut(s, o);
  final view = cutGuide(g, cut);
  return (view: view, pages: cutChronicle(g, view, cut));
}

// Chapter 14 is section 21; a page end inside it, and the start of Chapter 15.
const _midCh14 = (21, 5000);
const _endCh14 = (22, null);

Map<String, dynamic> _appearance(int s, {int? at}) => {
  'through': {'s': s, 'end': true},
  'at': {'s': at ?? s, 'end': true},
  'note': null,
};

StoryGuide _withAppearances(
  List<Map<String, dynamic>> timeline, {
  List<Map<String, dynamic>> joinTimeline = const [],
  bool titles = true,
}) {
  final guide = _json('bob_guide.json');
  guide['sections'] = [
    for (var s = 0; s <= 34; s++)
      {
        's': s,
        'chars': 100,
        'h': 'section-$s',
        if (titles && s.isEven) 'title': 'Chapter ${s ~/ 2 + 1}: A title',
      },
  ];
  final chronicle = _json('bob_chronicle.json');
  final entities = chronicle['entities'] as Map;
  (entities['viv'] as Map)['timeline'] = timeline;
  entities['viviane-saintlys'] = {'timeline': joinTimeline};
  return _bob(guide: guide, chronicle: chronicle);
}

void main() {
  late StoryGuide bob;

  setUp(() => bob = _bob());

  group('last seen chapter', () {
    test(
      'picks the latest visible appearance, including rows without a note',
      () {
        final g = _withAppearances([_appearance(10), _appearance(8)]);

        expect(_at(g, 31, 50).pages['viv']!.lastSeenChapter, 'Chapter 6');
      },
    );

    test('ignores a row when either anchor is past the cut', () {
      final g = _withAppearances([
        _appearance(10),
        _appearance(12, at: 30),
        _appearance(30, at: 12),
      ]);

      expect(_at(g, 30, 50).pages['viv']!.lastSeenChapter, 'Chapter 6');
    });

    test('counts a merged join appearance', () {
      final g = _withAppearances(
        [_appearance(10)],
        joinTimeline: [_appearance(12)],
      );
      final at = _at(g, 32, 50);

      expect(at.view.keyOf['viviane-saintlys'], 'viv');
      expect(at.pages['viv']!.lastSeenChapter, 'Chapter 7');
    });

    test('keeps Now at nine chapters and shows Last seen at ten', () {
      final g = _withAppearances([_appearance(11)]);
      final nine = _at(g, 29, 50).pages['viv']!;
      final ten = _at(g, 30, 50).pages['viv']!;

      expect(nine.now, isNotNull);
      expect(nine.lastSeenChapter, isNull);
      expect(ten.lastSeenChapter, 'Chapter 6');
    });

    test('uses the chronicle chapter range when present', () {
      final g = _withAppearances([_appearance(10)..['chapter'] = 'Ch 5-6']);

      expect(_at(g, 28, 50).pages['viv']!.lastSeenChapter, isNull);
      expect(_at(g, 30, 50).pages['viv']!.lastSeenChapter, 'Chapter 5-6');
    });

    test('uses the reader unit label when the chronicle establishes it', () {
      final g = _withAppearances([
        _appearance(10),
        _appearance(32, at: 30)..['chapter'] = 'Ch 15',
      ]);

      expect(readerUnit(g, _cut(30, 50))?.chapter, 'Ch 15');
      expect(_at(g, 30, 50).pages['viv']!.lastSeenChapter, isNull);
    });

    test('keeps Now when the current chapter is unknown', () {
      final g = _withAppearances([
        _appearance(10)..['chapter'] = 'Ch 6',
      ], titles: false);
      final page = _at(g, 30, 50).pages['viv']!;

      expect(page.now, isNotNull);
      expect(page.lastSeenChapter, isNull);
    });

    test('keeps Now when there are no visible appearances', () {
      final g = _withAppearances([_appearance(30)]);
      final page = _at(g, 30, 50).pages['viv']!;

      expect(page.now, isNotNull);
      expect(page.lastSeenChapter, isNull);
    });
  });

  test('at Ch 14 mid-chapter Viv shows 11 timeline entries and not the Ch 14 '
      'one', () {
    final viv = _at(bob, _midCh14.$1, _midCh14.$2).pages['viv']!;

    expect(viv.timeline, hasLength(11));
    expect(viv.timeline.map((e) => e.chapter), isNot(contains('Ch 14')));
    expect(viv.timeline.last.chapter, 'Ch 13');
    expect((viv.abilities!.through as GuideSectionEnd).s, 16);
    expect(
      viv.abilities!.items.map((i) => i.name),
      isNot(contains('Double cast')),
    );
  });

  test('at the end of Ch 14 Viv shows 12 entries and double cast', () {
    final viv = _at(bob, _endCh14.$1, _endCh14.$2).pages['viv']!;

    expect(viv.timeline, hasLength(12));
    expect(viv.timeline.last.chapter, 'Ch 14');
    expect((viv.abilities!.through as GuideSectionEnd).s, 21);
    expect(viv.abilities!.items.map((i) => i.name), contains('Double cast'));
  });

  test('a section end entry stays hidden on the last page of its section', () {
    final viv = _at(bob, 21, 999999).pages['viv']!;

    expect(viv.timeline, hasLength(11));
  });

  test('null note survives as a no-change entry', () {
    final viv = _at(bob, _endCh14.$1, _endCh14.$2).pages['viv']!;

    expect(viv.timeline.first.chapter, 'Ch 1');
    expect(viv.timeline.first.note, isNull);
    expect(viv.timeline.firstWhere((e) => e.chapter == 'Ch 6').note, isNull);
  });

  test('Viviane Saint-Lys joins Viv from section 5 when chronicle.joins says '
      'so', () {
    final before = _at(bob, 5, 10310).view;
    expect(before.byKey.keys, contains('viviane-saintlys'));
    expect(before.keyOf['viviane-saintlys'], 'viviane-saintlys');

    final after = _at(bob, 5, 10400).view;
    expect(after.byKey.keys, isNot(contains('viviane-saintlys')));
    expect(after.keyOf['viviane-saintlys'], 'viv');
    expect(
      after.byKey['viv']!.shownNames.map((n) => n.text),
      contains('Viviane Saint-Lys'),
    );
  });

  test('without chronicle the join stays at section 13', () {
    final plain = _bob(withChronicle: false);

    expect(_at(plain, 5, 10400).view.byKey.keys, contains('viviane-saintlys'));
    expect(_at(plain, 12, null).view.byKey.keys, contains('viviane-saintlys'));
    final merged = _at(plain, 13, 200).view;
    expect(merged.byKey.keys, isNot(contains('viviane-saintlys')));
    expect(merged.keyOf['viviane-saintlys'], 'viv');
  });

  test('linkNames leaves Viviane Saint-Lys plain before its join and links '
      'Solfis after he is named', () {
    const text = 'Viviane Saint-Lys meets Solfis.';
    List<String?> keys(int s, int o) => [
      for (final part in linkNames(text, _at(bob, s, o).view))
        if (part.key != null) part.key,
    ];

    expect(linkNames(text, _at(bob, 5, 4000).view), [(text: text, key: null)]);
    expect(keys(5, 5000), ['viviane-saintlys']);
    expect(keys(5, 10400), ['viv']);
    expect(keys(7, 13400), ['viv']);

    final parts = linkNames(text, _at(bob, 7, 13500).view);
    expect(parts, [
      (text: 'Viviane Saint-Lys', key: 'viv'),
      (text: ' meets ', key: null),
      (text: 'Solfis', key: 'solfis'),
      (text: '.', key: null),
    ]);
  });

  test('linkNames matches whole words, longest first, and leaves shared '
      'names plain', () {
    final view = _at(bob, _endCh14.$1, _endCh14.$2).view;

    expect(linkNames('Vivid Viv’s Lieutenant Cernit', view), [
      (text: 'Vivid ', key: null),
      (text: 'Viv', key: 'viv'),
      (text: '’s ', key: null),
      (text: 'Lieutenant Cernit', key: 'cernit'),
    ]);
    expect(linkNames('Your Grace', view), [(text: 'Your Grace', key: null)]);
  });

  test('pair text shows on Viv\'s Solfis row only once the pair\'s through is '
      'visible and a tie is shown', () {
    final tieOnly = _at(bob, 7, 20000);
    expect(tieOnly.view.tiesByEntity['viv']!.map((t) => t.tie.key), isNotEmpty);
    expect(tieOnly.pages['viv']!.pairText, isEmpty);

    expect(
      _at(bob, 8, null).pages['viv']!.pairText['solfis'],
      'The golem pledged itself to her in Chapter 3.',
    );
    final late = _at(bob, _endCh14.$1, _endCh14.$2).pages;
    expect(late['viv']!.pairText['solfis'], startsWith('The golem pledged'));
    expect(late['viv']!.pairText['solfis'], contains('cannot recharge'));
    expect(late['solfis']!.pairText['viv'], contains('cannot recharge'));

    expect(_at(bob, 17, null).pages['viv']!.pairText['arthur'], isNull);
    expect(
      _at(bob, 21, null).pages['viv']!.pairText['arthur'],
      'Her dragon. Arthur lives with her in the watchroom.',
    );
  });

  test('about falls back to newest visible identity line when there is no '
      'chronicle', () {
    final plain = _bob(withChronicle: false);
    final at = _at(plain, _endCh14.$1, _endCh14.$2);
    final viv = at.pages['viv']!;

    expect(viv.about, at.view.byKey['viv']!.latestLine!.text);
    expect(viv.now, isNull);
    expect(viv.timeline, isEmpty);
    expect(viv.abilities, isNull);
    expect(viv.pairText, isEmpty);
    expect(at.pages.keys.toSet(), at.view.byKey.keys.toSet());
  });

  test('about is the newest visible intro and now never the profile line', () {
    final at = _at(bob, 6, null);
    final viv = at.pages['viv']!;

    expect(viv.about, endsWith('An interface gives her language and magic.'));
    expect(at.view.byKey['viv']!.latestLine, isNotNull);
    expect(viv.now, isNull);

    final later = _at(bob, _endCh14.$1, _endCh14.$2);
    expect(later.pages['viv']!.about, contains('Bound to the golem Solfis'));
    expect(later.pages['viv']!.now, startsWith('A mercenary witch'));
  });

  test('now is the newest visible now line and hides one past the cut', () {
    final chronicle = _json('bob_chronicle.json');
    ((chronicle['entities'] as Map)['viv'] as Map)['now'] = [
      {
        'through': {'s': 11, 'end': true},
        'text': 'Older now.',
      },
      {
        'through': {'s': 18, 'end': true},
        'text': 'Newer now.',
      },
    ];
    final g = _bob(chronicle: chronicle);

    expect(_at(g, 11, null).pages['viv']!.now, isNull);
    expect(_at(g, 12, null).pages['viv']!.now, 'Older now.');
    expect(_at(g, 18, 999999).pages['viv']!.now, 'Older now.');
    expect(_at(g, 19, null).pages['viv']!.now, 'Newer now.');
  });

  test('now is null without a visible intro', () {
    final chronicle = _json('bob_chronicle.json');
    final viv = (chronicle['entities'] as Map)['viv'] as Map;
    viv['about'] = [];
    viv['now'] = [
      {
        'through': {'s': 5, 'end': true},
        'text': 'A now line.',
      },
    ];
    final page = _at(_bob(chronicle: chronicle), 6, null).pages['viv']!;

    expect(page.now, isNull);
  });

  test('pages exist only for shown entities', () {
    final at = _at(bob, 5, null);

    expect(at.pages.keys.toSet(), at.view.byKey.keys.toSet());
    expect(at.pages.keys, isNot(contains('solfis')));
    expect(at.pages['viv']!.timeline, hasLength(1));
  });

  test('a pair description stored under viviane-saintlys shows on Viv\'s page '
      'once the join is visible', () {
    final chronicle = _json('bob_chronicle.json')..['joins'] = {};
    (chronicle['pairs'] as Map)['solfis|viviane-saintlys'] = [
      {
        'through': {'s': 10, 'end': true},
        'text': 'Stored under the join.',
      },
    ];
    final g = _bob(chronicle: chronicle);

    final before = _at(g, 12, null);
    expect(before.view.byKey.keys, contains('viviane-saintlys'));
    expect(
      before.pages['viv']!.pairText['solfis'],
      'The golem pledged itself to her in Chapter 3.',
    );
    expect(before.pages['viviane-saintlys']!.pairText, isEmpty);

    expect(
      _at(g, 14, null).pages['viv']!.pairText['solfis'],
      'Stored under the join.',
    );
  });

  test('chronicle entries of a join fold into its entity once merged', () {
    final chronicle = _json('bob_chronicle.json');
    (chronicle['entities'] as Map)['viviane-saintlys'] = {
      'about': [
        {
          'through': {'s': 5, 'end': true},
          'text': 'Join intro.',
        },
      ],
      'timeline': [
        {
          'through': {'s': 5, 'end': true},
          'chapter': 'Ch 2',
          'note': 'Join note.',
          'at': {'s': 5, 'end': true},
        },
        {
          'through': {'s': 6, 'end': true},
          'chapter': 'Ch 2b',
          'note': 'Only on the join.',
          'at': {'s': 6, 'end': true},
        },
      ],
    };
    final g = _bob(chronicle: chronicle);

    final before = _at(g, 5, 10310).pages;
    expect(before['viv']!.timeline, hasLength(1));
    expect(before['viviane-saintlys']!.timeline, isEmpty);

    final viv = _at(g, 7, null).pages['viv']!;
    expect(viv.timeline.map((e) => e.chapter), ['Ch 1', 'Ch 2', 'Ch 2b']);
    expect(viv.timeline[1].note, startsWith('Wakes naked'));
    expect(viv.about, contains('the god Emeric'));
  });

  test('ability items stated after the cut stay hidden', () {
    final chronicle = _json('bob_chronicle.json');
    final viv = (chronicle['entities'] as Map)['viv'] as Map;
    ((viv['abilities'] as List).first['items'] as List).add({
      'group': 'spell',
      'name': 'Too soon',
      'detail': null,
      'since': {'s': 30, 'end': true},
    });

    final page = _at(_bob(chronicle: chronicle), 14, null).pages['viv']!;
    expect(
      page.abilities!.items.map((i) => i.name),
      isNot(contains('Too soon')),
    );
  });

  test('readerUnit ends at the section ending the reader\'s unit', () {
    expect(readerUnit(bob, _cut(_midCh14.$1, _midCh14.$2))?.s, 21);
    expect(readerUnit(bob, _cut(15, 100))?.s, 16);
    expect(readerUnit(bob, _cut(16, 10))?.s, 16);
    // No Ch 9-10 entry is anchored in section 14, so its unit is not known
    // to hold it.
    expect(readerUnit(bob, _cut(14, null)), isNull);
    expect(readerUnit(bob, _cut(_endCh14.$1, _endCh14.$2)), isNull);
    expect(readerUnit(_bob(withChronicle: false), _cut(14, null)), isNull);
  });

  test('readerUnit never points at a later unit when the reader\'s unit '
      'has no entry', () {
    final chronicle = _json('bob_chronicle.json');
    final entities = chronicle['entities'] as Map;
    for (final entity in entities.values) {
      (entity as Map)['timeline'] = [
        for (final entry in entity['timeline'] as List)
          if ((entry as Map)['through']['s'] != 21) entry,
      ];
    }
    ((entities['viv'] as Map)['timeline'] as List).add({
      'through': {'s': 22, 'end': true},
      'chapter': 'Ch 15',
      'note': 'Later.',
      'at': {'s': 22, 'o': 10, 'q': 'Viv'},
    });
    final g = _bob(chronicle: chronicle);

    expect(readerUnit(g, _cut(21, 5000)), isNull);
    expect(readerUnit(g, _cut(22, 500))?.s, 22);
  });

  test('after the early merge the join\'s later names and lines stay '
      'hidden', () {
    final at = _at(bob, 5, 10400);
    final viv = at.view.byKey['viv']!;

    expect(at.view.keyOf['viviane-saintlys'], 'viv');
    expect(viv.shownNames.where((n) => n.text == 'Viv'), hasLength(1));
    expect(viv.shownNames.map((n) => n.at.s), everyElement(lessThan(6)));
    expect(viv.latestLine, isNull);
    final page = at.pages['viv']!;
    expect(page.about, isNull);
    expect(page.now, isNull);
    expect(page.abilities, isNull);
  });

  test('a timeline entry whose at is past the cut stays hidden', () {
    final chronicle = _json('bob_chronicle.json');
    final viv = (chronicle['entities'] as Map)['viv'] as Map;
    ((viv['timeline'] as List).first as Map)['at'] = {'s': 30, 'end': true};

    final page = _at(
      _bob(chronicle: chronicle),
      _endCh14.$1,
      _endCh14.$2,
    ).pages['viv']!;
    expect(page.timeline, hasLength(11));
    expect(page.timeline.map((e) => e.chapter), isNot(contains('Ch 1')));
  });

  group('one chapter over two sections', () {
    const earlyNote = 'Lands on Harrak.';
    late String laterNote;

    StoryGuide splitCh3({String? chapter, bool earlyHasNote = true}) {
      final chronicle = _json('bob_chronicle.json');
      final timeline =
          ((chronicle['entities'] as Map)['viv'] as Map)['timeline'] as List;
      final ch3 = timeline[2] as Map;
      laterNote = ch3['note'] as String;
      ch3['chapter'] = chapter;
      timeline.insert(2, {
        'through': {'s': 6, 'end': true},
        'chapter': chapter,
        'note': earlyHasNote ? earlyNote : null,
        'at': {'s': 6, 'end': true},
      });
      return _bob(chronicle: chronicle);
    }

    test('a later section of the chapter stays out until it is passed', () {
      final viv = _at(splitCh3(chapter: 'Ch 3'), 7, null).pages['viv']!;

      expect(viv.timeline, hasLength(3));
      expect((viv.timeline.last.through as GuideSectionEnd).s, 6);
      expect(viv.timeline.last.note, earlyNote);
    });

    test(
      'adjacent entries with the same chronicle chapter read as one row',
      () {
        final viv = _at(splitCh3(chapter: 'Ch 3'), 8, null).pages['viv']!;

        expect(viv.timeline, hasLength(3));
        final row = viv.timeline.last;
        expect(row.chapter, 'Ch 3');
        expect((row.through as GuideSectionEnd).s, 7);
        expect((row.at as GuideSectionEnd).s, 6);
        expect(row.note, '$earlyNote $laterNote');
      },
    );

    test('the jump goes to the first entry with a note', () {
      final row = _at(
        splitCh3(chapter: 'Ch 3', earlyHasNote: false),
        8,
        null,
      ).pages['viv']!.timeline.last;

      expect(row.note, laterNote);
      final at = row.at as GuideQuote;
      expect((at.s, at.o), (7, 13267));
    });

    test('without a chronicle chapter, sections with the same fallback label '
        'stay separate rows', () {
      final g = splitCh3();
      expect(guideSectionChapter(g, 7), guideSectionChapter(g, 6));

      final viv = _at(g, 8, null).pages['viv']!;

      expect(viv.timeline, hasLength(4));
      final [early, later] = viv.timeline.sublist(2);
      expect((early.through as GuideSectionEnd).s, 6);
      expect(early.note, earlyNote);
      expect((later.through as GuideSectionEnd).s, 7);
      expect(later.note, laterNote);
      expect((later.at as GuideQuote).s, 7);
    });

    test(
      'without a chronicle chapter, units of one section read as one row',
      () {
        final chronicle = _json('bob_chronicle.json');
        final timeline =
            ((chronicle['entities'] as Map)['viv'] as Map)['timeline'] as List;
        final ch3 = timeline[2] as Map;
        ch3['chapter'] = null;
        final note = ch3['note'] as String;
        timeline.insert(2, {
          'through': {'s': 7, 'o': 5000, 'q': 'x'},
          'chapter': null,
          'note': earlyNote,
          'at': {'s': 7, 'o': 4000, 'q': 'y'},
        });
        final viv = _at(_bob(chronicle: chronicle), 8, null).pages['viv']!;

        expect(viv.timeline, hasLength(3));
        final row = viv.timeline.last;
        expect((row.through as GuideSectionEnd).s, 7);
        expect((row.at as GuideQuote).o, 4000);
        expect(row.note, '$earlyNote $note');
      },
    );
  });

  group('linkNames, as BookOrbit links mentions', () {
    late GuideView view;
    setUp(() => view = _at(bob, _endCh14.$1, _endCh14.$2).view);
    List<String> keys(List<TextSpanPart> parts) => [
      for (final part in parts)
        if (part.key case final key?) key,
    ];

    test('only the first mention of each entry links', () {
      final parts = linkNames('Cernit saw Arthur. Cernit left.', view);
      expect(keys(parts), ['cernit', 'arthur']);
      expect(parts.last, (text: '. Cernit left.', key: null));
    });

    test('an entry linked earlier in the paragraph stays plain', () {
      expect(keys(linkNames('Cernit saw Arthur.', view, linked: {'cernit'})), [
        'arthur',
      ]);
    });

    test("the page's own entry never links", () {
      expect(keys(linkNames('Cernit saw Arthur.', view, self: 'cernit')), [
        'arthur',
      ]);
    });

    test('names match case for case, so a common word stays prose', () {
      expect(keys(linkNames('fort Stone and fort stone', view)), isEmpty);
      expect(keys(linkNames('Fort STONE', view)), isEmpty);
      expect(keys(linkNames('Fort Stone', view)), ['fort-stone']);
    });

    test('a leading "The" also matches lowered mid-sentence', () {
      final guide = _json('bob_guide.json');
      final arthur =
          (guide['entities'] as List).firstWhere((e) => e['key'] == 'arthur')
              as Map;
      (arthur['names'] as List).add({
        'text': 'The Old Man',
        'at': {'s': 1, 'o': 0, 'q': 'Arthur'},
      });
      final v = _at(_bob(guide: guide), _endCh14.$1, _endCh14.$2).view;
      expect(keys(linkNames('Ask the Old Man.', v)), ['arthur']);
      expect(keys(linkNames('The Old Man left.', v)), ['arthur']);
      expect(keys(linkNames('Ask the old man.', v)), isEmpty);
    });

    test('a one-letter name never links', () {
      final guide = _json('bob_guide.json');
      final arthur =
          (guide['entities'] as List).firstWhere((e) => e['key'] == 'arthur')
              as Map;
      (arthur['names'] as List).add({
        'text': 'A',
        'at': {'s': 1, 'o': 0, 'q': 'Arthur'},
      });
      final v = _at(_bob(guide: guide), _endCh14.$1, _endCh14.$2).view;
      expect(keys(linkNames('A cat.', v)), isEmpty);
    });
  });

  test('a unique name never links inside a shared longer name', () {
    final guide = _json('bob_guide.json');
    final solfis =
        (guide['entities'] as List).firstWhere((e) => e['key'] == 'solfis')
            as Map;
    (solfis['names'] as List).add({
      'text': 'Grace',
      'at': {'s': 16, 'o': 26242, 'q': 'Grace'},
    });
    final view = _at(_bob(guide: guide), _endCh14.$1, _endCh14.$2).view;

    expect(linkNames('Your Grace, Grace.', view), [
      (text: 'Your Grace, ', key: null),
      (text: 'Grace', key: 'solfis'),
      (text: '.', key: null),
    ]);
  });

  group('covers', () {
    test('up to the end of Ch 14 the page is unchanged', () {
      for (final (s, o) in [_midCh14, _endCh14, (21, 999999)]) {
        final viv = _at(bob, s, o).pages['viv']!;
        expect(viv.coverageLabel, isNull);
      }
      final viv = _at(bob, _endCh14.$1, _endCh14.$2).pages['viv']!;
      expect(viv.about, contains('Bound to the golem Solfis'));
      expect(viv.now, startsWith('A mercenary witch'));
    });

    test('past it the intro and now stay as of the last covered chapter and '
        'the label names it', () {
      final at = _at(bob, 30, 100);
      final viv = at.pages['viv']!;
      final atEnd = _at(bob, _endCh14.$1, _endCh14.$2).pages['viv']!;

      expect(viv.about, atEnd.about);
      expect(viv.about, contains('Bound to the golem Solfis'));
      expect(viv.about, isNot(at.view.byKey['viv']!.latestLine?.text));
      expect(viv.now, startsWith('A mercenary witch'));
      expect(viv.timeline.last.chapter, 'Ch 14');
      expect(viv.abilities, isNotNull);
      expect(viv.coverageLabel, 'Ch 14');
    });

    test('past it an entity with no visible chronicle intro falls back to '
        'its identity line', () {
      final chronicle = _json('bob_chronicle.json');
      ((chronicle['entities'] as Map)['viv'] as Map)['about'] = [];
      final at = _at(_bob(chronicle: chronicle), 30, 100);
      final viv = at.pages['viv']!;

      expect(viv.timeline, isNotEmpty);
      expect(viv.about, isNotNull);
      expect(viv.about, at.view.byKey['viv']!.latestLine?.text);
      expect(viv.now, isNull);
      expect(viv.coverageLabel, 'Ch 14');
    });

    test('reading into the next section is past it', () {
      expect(_at(bob, 22, 10).pages['viv']!.coverageLabel, 'Ch 14');
    });

    test('without covers the page never stops', () {
      final chronicle = _json('bob_chronicle.json')..remove('covers');
      final viv = _at(_bob(chronicle: chronicle), 30, 100).pages['viv']!;

      expect(viv.coverageLabel, isNull);
      expect(viv.now, startsWith('A mercenary witch'));
    });

    test('an entity with no chronicle content gets no label', () {
      final at = _at(bob, 30, 100);
      final plain = at.view.byKey.keys.firstWhere(
        (key) => !bob.chronicle!.entities.containsKey(key),
      );
      expect(at.pages[plain]!.coverageLabel, isNull);
    });
  });
}
