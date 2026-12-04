import 'package:absorb/services/fork/guide_links.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _entity(
  String key,
  List<(String, int, int)> names, {
  String kind = 'character',
}) => {
  'key': key,
  'name': names.first.$1,
  'kind': kind,
  'names': [
    for (final (text, s, o) in names)
      {
        'text': text,
        'at': {'s': s, 'o': o, 'q': text},
      },
  ],
  'joins': <Object>[],
  'lines': <Object>[],
};

StoryGuide _guide(List<Map<String, dynamic>> entities) => StoryGuide.fromJson({
  'sections': [
    for (var s = 0; s < 4; s++)
      {'s': s, 'title': 'Ch $s', 'chars': 1000, 'h': '$s'},
  ],
  'entities': entities,
  'ties': <Object>[],
});

GuideView _cutAt(StoryGuide g, int s, int o) =>
    cutGuide(g, (s: s, o: o, placedQuotes: const {}, matches: true));

void main() {
  final guide = _guide([
    _entity('anthony', [('Anthony', 1, 10), ('Tony', 1, 40)]),
    _entity('sgd', [('stochastic gradient descent', 1, 20)], kind: 'term'),
    _entity('halvern', [('Halvern', 1, 30)], kind: 'place'),
    _entity('guard', [('the guard', 1, 50)]),
    _entity('magic', [('magic', 1, 60)], kind: 'term'),
    _entity('lord-a', [('Lord Ash', 1, 70), ('Lord', 1, 70)]),
    _entity('lord-b', [('Lord Birch', 1, 80), ('Lord', 1, 80)]),
    _entity('later', [('Kael', 3, 900)]),
    _entity('gradient', [('Gradient Lab', 1, 90)], kind: 'place'),
  ]);
  final view = _cutAt(guide, 2, 0);

  test('links shown names, longest first', () {
    final texts = [for (final n in guideLinkNames(view)) n.text];
    expect(texts.first, 'stochastic gradient descent');
    expect(
      texts,
      containsAll([
        'Anthony',
        'Tony',
        'Halvern',
        'Stochastic gradient descent',
        'Lord Ash',
        'Gradient Lab',
      ]),
    );
    for (var i = 1; i < texts.length; i++) {
      expect(texts[i].length <= texts[i - 1].length, isTrue);
    }
  });

  test('skips lowercase people, short terms and unmet names', () {
    final texts = [for (final n in guideLinkNames(view)) n.text];
    expect(texts, isNot(contains('the guard')));
    expect(texts, isNot(contains('Kael')));
    expect(texts, contains('magic'));
  });

  test('a shared name comes with no key, still longest first', () {
    final lord = guideLinkNames(view).where((n) => n.text == 'Lord').toList();
    expect(lord, [(text: 'Lord', key: '')]);
    final keyed = [
      for (final n in guideLinkNames(view))
        if (n.key.isNotEmpty) n.text,
    ];
    expect(keyed, isNot(contains('Lord')));
  });

  test('a looked-up word finds its entry', () {
    expect(guideEntryForWord(view, 'Anthony,'), 'anthony');
    expect(guideEntryForWord(view, 'Tony'), 'anthony');
    expect(guideEntryForWord(view, 'stochastic'), 'sgd');
    expect(guideEntryForWord(view, 'descent.'), 'sgd');
    expect(guideEntryForWord(view, 'gradient'), 'sgd');
    expect(guideEntryForWord(view, 'Kael'), isNull);
    expect(guideEntryForWord(view, 'the'), isNull);
    expect(guideEntryForWord(view, 'Lord'), isNull);
    expect(guideEntryForWord(view, 'stochastic gradient descent'), 'sgd');
  });

  test('case counts: a lowercase word is not a name', () {
    final g = _guide([
      _entity('will', [('Will', 1, 10)]),
      _entity('wh', [('White House', 1, 20)], kind: 'place'),
    ]);
    final v = _cutAt(g, 2, 0);
    expect(guideEntryForWord(v, 'will'), isNull);
    expect(guideEntryForWord(v, 'Will'), 'will');
    expect(guideEntryForWord(v, 'house'), isNull);
    expect(guideEntryForWord(v, 'House'), 'wh');
    expect(guideEntryForWord(view, 'tony'), isNull);
  });

  test('a lowercase term word also matches capitalised', () {
    expect(guideEntryForWord(view, 'Stochastic'), 'sgd');
    expect(guideEntryForWord(view, 'Descent'), 'sgd');
  });

  test('a word two entries share matches neither', () {
    // "Gradient" is in the term and in Gradient Lab.
    expect(guideEntryForWord(view, 'Gradient'), isNull);
    final g = _guide([
      _entity('ann-a', [('Anna Bell', 1, 10)]),
      _entity('ann-b', [('Anna Grey', 1, 20)]),
    ]);
    expect(guideEntryForWord(_cutAt(g, 2, 0), 'Anna'), isNull);
    expect(guideEntryForWord(_cutAt(g, 2, 0), 'Anna Grey'), 'ann-b');
  });

  test('a whole name wins over its shared words', () {
    expect(guideEntryForWord(view, 'Lord Ash'), 'lord-a');
    expect(guideEntryForWord(view, 'Lord  Birch.'), 'lord-b');
  });
}
