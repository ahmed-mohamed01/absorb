import 'package:absorb/services/fork/page_names.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _entity(
  String key,
  List<(String, int, int)> names, {
  String kind = 'character',
  List<Map<String, dynamic>> joins = const [],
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
  'joins': joins,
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

List<String> _names(List<GuideEntityView> views) => [
  for (final v in views) v.displayName,
];

void main() {
  final guide = _guide([
    _entity('zluth', [('Zluth', 1, 10)]),
    _entity('puzith', [('Puzith', 1, 20)]),
    _entity('krath', [("Krath'lath", 2, 5)]),
    _entity('bulg', [('Bulg', 3, 5)]),
    // Only met later in the book.
    _entity('kael', [('Kael', 3, 900)]),
    // A title two people share.
    _entity('lord-a', [('Lord Ash', 1, 30), ('Lord', 1, 30)]),
    _entity('lord-b', [('Lord Birch', 1, 40), ('Lord', 1, 40)]),
    _entity('guard', [('the guard', 1, 50)]),
    _entity('al', [('Al', 1, 60)]),
  ]);

  test('names on the page, in page order, as already met', () {
    final view = _cutAt(guide, 3, 500);
    final names = pageNames(
      view,
      page:
          '“Describe it,” the oversized Krath’lath demanded. '
          'Zluth and Puzith raised their arms.',
      before: 'Bulg arrived first.',
    );
    expect(_names(names.onPage), ["Krath'lath", 'Zluth', 'Puzith']);
    expect(_names(names.earlier), ['Bulg']);
  });

  test('a name first met later in the book never matches', () {
    final view = _cutAt(guide, 3, 500);
    final names = pageNames(view, page: 'Kael watched them go.', before: '');
    expect(names.onPage, isEmpty);
  });

  test('a word two people share matches nobody', () {
    final view = _cutAt(guide, 3, 500);
    final names = pageNames(
      view,
      page: 'The Lord nodded to Lord Ash.',
      before: '',
    );
    expect(_names(names.onPage), ['Lord Ash']);
  });

  test('short and lowercase names never match on their own', () {
    final view = _cutAt(guide, 3, 500);
    final names = pageNames(
      view,
      page: 'Al saw the guard by the gate.',
      before: '',
    );
    expect(names.onPage, isEmpty);
  });

  test('names match whole words only', () {
    final view = _cutAt(guide, 3, 500);
    final names = pageNames(view, page: 'Zluthians and Bulgar.', before: '');
    expect(names.onPage, isEmpty);
  });

  test('an alias shows under the name as known so far', () {
    final g = _guide([
      _entity(
        'kael',
        [('Kael', 3, 900)],
        joins: [
          {
            'key': 'hooded',
            'name': 'Hooded Man',
            'at': {'s': 3, 'o': 900, 'q': 'Kael'},
            'names': [
              {
                'text': 'Hooded Man',
                'at': {'s': 1, 'o': 5, 'q': 'Hooded Man'},
              },
            ],
            'lines': <Object>[],
          },
        ],
      ),
    ]);
    final view = _cutAt(g, 2, 100);
    final names = pageNames(
      view,
      page: 'The Hooded Man stepped out.',
      before: '',
    );
    expect(_names(names.onPage), ['Hooded Man']);
  });

  test('earlier keeps the chapter list the guide gives, minus the page', () {
    final view = _cutAt(guide, 1, 70);
    final names = pageNames(view, page: 'Zluth spoke.', before: '');
    expect(_names(names.onPage), ['Zluth']);
    expect(_names(names.earlier), containsAll(['Puzith']));
    expect(_names(names.earlier), isNot(contains('Zluth')));
  });

  test('the same page asked again reuses the answer', () {
    final view = _cutAt(guide, 3, 500);
    final first = pageNames(view, page: 'Zluth waved.', before: 'Bulg.');
    final again = pageNames(view, page: 'Zluth waved.', before: 'Bulg.');
    expect(identical(first.onPage, again.onPage), isTrue);
    final next = pageNames(view, page: 'Puzith waved.', before: 'Bulg.');
    expect(_names(next.onPage), ['Puzith']);
  });

  test('a longer name wins over a shorter one inside it', () {
    final g = _guide([
      _entity('ash', [('Lord Ash', 1, 10)]),
      _entity('ashe', [('Ash', 1, 20)]),
    ]);
    final names = pageNames(
      _cutAt(g, 3, 500),
      page: 'Lord Ash bowed.',
      before: '',
    );
    expect(_names(names.onPage), ['Lord Ash']);
  });
}
