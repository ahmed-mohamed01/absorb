import 'dart:convert';
import 'dart:io';

import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('test/fork/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _bob({Map<String, dynamic>? chronicle}) =>
    _json('bob_guide.json')
      ..['chronicle'] = chronicle ?? _json('bob_chronicle.json');

void main() {
  test('parses the Bob chronicle', () {
    final guide = StoryGuide.fromJson(_bob());

    expect(guide.builtAt, '2026-11-20T19:57:57.818Z');
    final chronicle = guide.chronicle;
    expect(chronicle, isNotNull);

    final viv = chronicle!.entities['viv']!;
    expect(viv.about, hasLength(3));
    expect(viv.now, hasLength(1));
    expect((viv.now.single.through as GuideSectionEnd).s, 18);
    expect(viv.now.single.text, startsWith('A mercenary witch'));
    expect(viv.timeline, hasLength(12));
    final ch6 = viv.timeline.firstWhere((e) => e.chapter == 'Ch 6');
    expect(ch6.note, isNull);
    expect((ch6.through as GuideSectionEnd).s, 11);
    expect(viv.abilities, hasLength(3));

    final last = viv.abilities.last;
    expect((last.through as GuideSectionEnd).s, 21);
    final doubleCast = last.items.firstWhere((i) => i.name == 'Double cast');
    expect(doubleCast.group, 'spell');
    expect(doubleCast.detail, isNull);
    expect(doubleCast.since.s, 21);
    final path = last.items.firstWhere((i) => i.group == 'path');
    expect(path.detail, 'rank 5');

    final ch14 = viv.timeline.last;
    expect(ch14.chapter, 'Ch 14');
    expect(ch14.at, isA<GuideQuote>());
    expect((ch14.at as GuideQuote).q, 'Viv');

    expect(
      chronicle.entities.keys,
      containsAll(['solfis', 'arthur', 'cernit', 'fort-stone']),
    );
    expect(chronicle.entities['fort-stone']!.abilities, isEmpty);
    expect(chronicle.pairs.keys, containsAll(['solfis|viv', 'arthur|viv']));
    expect(chronicle.pairs['solfis|viv'], hasLength(2));

    final join = chronicle.joins['viviane-saintlys'];
    expect(join, isA<GuideQuote>());
    expect((join as GuideQuote).s, 5);
    expect(join.q, 'Viviane');
  });

  test('ignores chronicle with version 2', () {
    final chronicle = _json('bob_chronicle.json')..['version'] = 2;
    final guide = StoryGuide.fromJson(_bob(chronicle: chronicle));

    expect(guide.chronicle, isNull);
    expect(guide.entities, isNotEmpty);
  });

  test('ignores chronicle whose basis is not builtAt', () {
    final chronicle = _json('bob_chronicle.json')
      ..['basis'] = '2026-11-01T00:00:00.000Z';
    final guide = StoryGuide.fromJson(_bob(chronicle: chronicle));

    expect(guide.chronicle, isNull);
  });

  test('skips one malformed timeline entry and keeps the rest', () {
    final chronicle = _json('bob_chronicle.json');
    final viv = (chronicle['entities'] as Map)['viv'] as Map;
    final timeline = viv['timeline'] as List;
    (timeline[3] as Map).remove('at');
    (timeline[5] as Map)['through'] = {'s': 'x'};

    final guide = StoryGuide.fromJson(_bob(chronicle: chronicle));
    final entries = guide.chronicle!.entities['viv']!.timeline;

    expect(entries, hasLength(10));
    expect(entries.map((e) => e.chapter), isNot(contains('Ch 4-5')));
    expect(entries.map((e) => e.chapter), isNot(contains('Ch 7')));
    expect(guide.chronicle!.entities['solfis']!.timeline, hasLength(9));
  });

  test('now skips a malformed line and a missing key reads as empty', () {
    final chronicle = _json('bob_chronicle.json');
    final viv = (chronicle['entities'] as Map)['viv'] as Map;
    (viv['now'] as List)
      ..add({
        'through': {'s': 19, 'end': true},
      })
      ..add('not a line');
    final solfis = (chronicle['entities'] as Map)['solfis'] as Map;
    solfis.remove('now');

    final guide = StoryGuide.fromJson(_bob(chronicle: chronicle));

    expect(guide.chronicle!.entities['viv']!.now, hasLength(1));
    expect(guide.chronicle!.entities['solfis']!.now, isEmpty);
  });

  test('unknown ability group is kept as other', () {
    final chronicle = _json('bob_chronicle.json');
    final viv = (chronicle['entities'] as Map)['viv'] as Map;
    final snapshot = (viv['abilities'] as List).first as Map;
    final items = snapshot['items'] as List;
    (items.first as Map)['group'] = 'aura';
    items.add({
      'group': 'aura',
      'name': 'Grip',
      'detail': null,
      'since': {'s': 12, 'end': true},
    });
    items.add({
      'group': 'skill',
      'name': 'Lost',
      'detail': null,
      'since': {'s': 'x'},
    });

    final guide = StoryGuide.fromJson(_bob(chronicle: chronicle));
    final first = guide.chronicle!.entities['viv']!.abilities.first;

    expect(first.items.first.group, 'other');
    expect(first.items.first.name, 'Black Hedge Witch');
    final grip = first.items.firstWhere((i) => i.name == 'Grip');
    expect(grip.group, 'other');
    expect(grip.since.s, 12);
    expect(first.items.map((i) => i.name), isNot(contains('Lost')));
  });

  test('guide without chronicle parses as before', () {
    final json = _json('story_guide_payload.json');
    final guide = StoryGuide.fromJson(json);

    expect(guide.chronicle, isNull);
    expect(guide.builtAt, json['builtAt']);
    expect(guide.entities, hasLength((json['entities'] as List).length));
    expect(guide.ties, hasLength((json['ties'] as List).length));
  });

  test('Bob fixtures stay small', () {
    expect(
      File('test/fork/fixtures/bob_guide.json').lengthSync(),
      lessThan(20 * 1024),
    );
    expect(
      File('test/fork/fixtures/bob_chronicle.json').lengthSync(),
      lessThan(20 * 1024),
    );
  });

  test('covers parses; missing or malformed gives null', () {
    final covers = StoryGuide.fromJson(_bob()).chronicle!.covers;
    expect(covers, isA<GuideSectionEnd>());
    expect(covers!.s, 21);

    for (final value in [
      null,
      'Ch 14',
      <String, Object>{'s': -1},
    ]) {
      final chronicle = _json('bob_chronicle.json');
      if (value == null) {
        chronicle.remove('covers');
      } else {
        chronicle['covers'] = value;
      }
      final parsed = StoryGuide.fromJson(_bob(chronicle: chronicle));
      expect(parsed.chronicle, isNotNull);
      expect(parsed.chronicle!.covers, isNull);
    }
  });
}
