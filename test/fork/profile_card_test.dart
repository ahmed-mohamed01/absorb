import 'package:absorb/services/fork/profile_card.dart';
import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _end(int s) => {'s': s, 'end': true};

Map<String, Object?> _fact(
  String text,
  int from, {
  int? until,
  bool earlier = false,
  String? strand,
}) => {
  'from': _end(from),
  'text': text,
  'until': ?(until == null ? null : _end(until)),
  if (earlier) 'earlier': true,
  'strand': ?strand,
};

StoryGuide _guide({
  Map<String, Object?>? card,
  String kind = 'character',
  List<String> replacerWho = const ['eldest'],
}) => StoryGuide.fromJson({
  'entities': [
    {
      'key': 'eldest',
      'name': 'Eldest',
      'kind': kind,
      'names': [
        {
          'text': 'Eldest',
          'at': {'s': 1, 'o': 0, 'q': 'Eldest'},
        },
      ],
      'lines': [
        {'through': _end(1), 'text': 'An ant.'},
        {'through': _end(9), 'text': 'A battle-hungry ant.'},
      ],
      'card': card,
    },
    {
      'key': 'tiny',
      'name': 'Tiny',
      'kind': 'character',
      'names': [
        {
          'text': 'Tiny',
          'at': {'s': 2, 'o': 0, 'q': 'Tiny'},
        },
      ],
    },
  ],
  'events': [
    {
      'id': 1,
      'through': _end(8),
      'text': 'Fights the spider.',
      'who': ['eldest'],
    },
    {
      'id': 2,
      'through': _end(9),
      'text': 'Rests.',
      'who': ['eldest'],
    },
    {
      'id': 3,
      'through': _end(9),
      'text': 'Rests well.',
      'who': replacerWho,
      'replaces': 2,
    },
  ],
  'strands': [
    {'id': 'C', 'label': 'Time of Rending', 'labelFrom': _end(3)},
  ],
});

Map<String, Object?> _card(
  List<Map<String, Object?>> sections, {
  String tier = 'full',
  List<Map<String, Object?>> units = const [],
}) => {'v': 1, 'tier': tier, 'sections': sections, 'appearanceUnits': units};

ProfileCard? _cut(StoryGuide g, int s) => cutGuide(g, (
  s: s,
  o: null,
  placedQuotes: const {},
  matches: true,
)).cards['eldest'];

final Map<String, Object?> _intro = {
  'id': 'intro',
  'label': '',
  'type': 'text',
  'versions': [
    {'through': _end(1), 'text': 'An ant.'},
  ],
};

String _full(ProfileFact f) =>
    f.name == null ? f.detail : '${f.name}: ${f.detail}';

void main() {
  test('an ended intro gives way to the newest earlier one still open', () {
    final g = _guide(
      kind: 'place',
      card: _card([
        {
          'id': 'intro',
          'label': '',
          'type': 'text',
          'versions': [
            {'through': _end(1), 'text': 'A quiet nest.'},
            {'through': _end(3), 'text': 'A nest at war.', 'until': _end(5)},
          ],
        },
      ]),
    );
    expect(_cut(g, 4)!.intro?.text, 'A nest at war.');
    final ended = _cut(g, 6)!;
    expect(ended.intro?.text, 'A quiet nest.');
    expect(ended.hasIntro, isTrue);
  });

  test('a card whose only intro ended still has one, and shows none', () {
    final g = _guide(
      kind: 'place',
      card: _card([
        {
          'id': 'intro',
          'label': '',
          'type': 'text',
          'versions': [
            {'through': _end(1), 'text': 'A nest.', 'until': _end(2)},
          ],
        },
      ]),
    );
    final card = _cut(g, 3)!;
    expect(card.intro, isNull);
    expect(card.hasIntro, isTrue);
  });

  test('cards parse from the payload and others stay null', () {
    final g = _guide(
      card: _card([
        {
          'id': 'intro',
          'label': '',
          'type': 'text',
          'versions': [
            {'through': _end(1), 'text': 'Leads the colony.'},
          ],
        },
      ]),
    );
    expect(g.entities.first.card, isNotNull);
    expect(g.entities.last.card, isNull);
    expect(g.events, hasLength(3));
    expect(g.strands.single.label, 'Time of Rending');
    expect(StoryGuide.fromJson({}).events, isEmpty);
  });

  test('a character opens with its newest line, then the intro', () {
    final g = _guide(
      card: _card([
        {
          'id': 'intro',
          'label': '',
          'type': 'text',
          'versions': [
            {'through': _end(1), 'text': 'Leads the colony.'},
          ],
        },
      ]),
    );
    expect(_cut(g, 5)!.intro!.text, 'An ant. Leads the colony.');
    expect(_cut(g, 10)!.intro!.text, 'A battle-hungry ant. Leads the colony.');
  });

  test('an ended fact drops out once its end is read', () {
    final g = _guide(
      card: _card([
        {
          'id': 'skills',
          'label': 'Abilities',
          'type': 'facts',
          'facts': [
            _fact('Carapace: hard armour', 2, until: 6),
            _fact('Carapace: diamond +25', 6),
            _fact('Antennae that blaze', 2, until: 7),
            _fact('Acid spray', 8),
          ],
        },
      ]),
    );
    final before = _cut(g, 5)!.sections.single;
    expect(before.style, ProfileStyle.status);
    expect(before.facts.map(_full), [
      'Carapace: hard armour',
      'Antennae that blaze',
    ]);

    final after = _cut(g, 10)!.sections.single;
    expect(after.facts.map(_full), ['Acid spray', 'Carapace: diamond +25']);
  });

  test('a flashback fact carries its strand name once given', () {
    final g = _guide(
      card: _card([
        {
          'id': 'nature',
          'label': 'Personality',
          'type': 'facts',
          'facts': [
            _fact('Defiant with captors', 2, earlier: true, strand: 'C'),
          ],
        },
      ]),
    );
    expect(_cut(g, 3)!.sections.single.facts.single.stage, isNull);
    expect(_cut(g, 5)!.sections.single.facts.single.stage, 'Time of Rending');
    expect(_cut(g, 5)!.sections.single.style, ProfileStyle.list);
  });

  test('a named row links to the entry it names', () {
    final g = _guide(
      card: _card([
        {
          'id': 'bonds',
          'label': 'Bonds',
          'type': 'facts',
          'facts': [_fact('Tiny: pet', 3), _fact('Eldest: himself', 3)],
        },
      ]),
    );
    final facts = _cut(g, 5)!.sections.single.facts;
    expect(facts.map((f) => f.link), ['tiny', null]);
  });

  test('Now holds the lately text and recent events, replaced ones out', () {
    final g = _guide(
      card: _card(
        [
          {
            'id': 'lately',
            'label': 'Now',
            'type': 'text',
            'versions': [
              {'through': _end(9), 'text': 'Imprisoned.'},
            ],
          },
        ],
        units: [_end(8), _end(9)],
      ),
    );
    final now = _cut(g, 10)!.now!;
    expect(now.text, 'Imprisoned.');
    expect(now.s, 9);
    expect(now.events.map((e) => e.text), [
      'Fights the spider.',
      'Rests well.',
    ]);
    expect(now.more, 0);
  });

  test('an event replaced by one about someone else stays out of Now', () {
    final g = _guide(
      replacerWho: ['tiny'],
      card: _card([_intro], units: [_end(8), _end(9)]),
    );
    expect(_cut(g, 10)!.now!.events.map((e) => e.text), ['Fights the spider.']);
  });

  test('cards are cut only when an entry asks, once per cut', () {
    final g = _guide(card: _card([_intro], units: [_end(8)]));
    final view = cutGuide(g, (
      s: 10,
      o: null,
      placedQuotes: const {},
      matches: true,
    ));
    final first = view.cards['eldest'];
    expect(first, isNotNull);
    expect(identical(view.cards['eldest'], first), isTrue);
    expect(view.cards['tiny'], isNull);
  });

  test('a brief card shows only its intro and role', () {
    final g = _guide(
      kind: 'place',
      card: _card(tier: 'brief', [
        {
          'id': 'role',
          'label': '',
          'type': 'text',
          'versions': [
            {'through': _end(1), 'text': 'Where it happens.'},
          ],
        },
        {
          'id': 'looks',
          'label': 'Appearance',
          'type': 'facts',
          'facts': [_fact('Dark', 1)],
        },
      ]),
    );
    final card = _cut(g, 5)!;
    expect(card.role, 'Where it happens.');
    expect(card.intro, isNull);
    expect(card.sections, isEmpty);
  });

  test('an intro past its until gives way to none, as BookOrbit does', () {
    final g = _guide(
      kind: 'object',
      card: _card([
        {
          'id': 'intro',
          'label': '',
          'type': 'text',
          'versions': [
            {'through': _end(3), 'text': 'A Gate.', 'until': _end(6)},
          ],
        },
      ]),
    );
    expect(_cut(g, 5)!.intro!.text, 'A Gate.');
    // The card still has its intro section, so the entity's own lines
    // (held back for it) don't stand in.
    for (final s in [8, 2]) {
      expect(_cut(g, s)!.intro, isNull);
      expect(_cut(g, s)!.hasIntro, isTrue);
    }
  });

  test('a card without an intro and nothing visible is none', () {
    final g = _guide(
      kind: 'object',
      card: _card([
        {
          'id': 'lately',
          'label': 'Now',
          'type': 'text',
          'versions': [
            {'through': _end(3), 'text': 'Shut.'},
          ],
        },
      ]),
    );
    expect(_cut(g, 2), isNull);
  });

  test('names before a colon split off, late colons stay in the text', () {
    expect(splitFactName('Grip: holds fast'), (
      name: 'Grip',
      detail: 'holds fast',
    ));
    expect(splitFactName(': odd').name, isNull);
    expect(splitFactName('${'x' * 61}: y').name, isNull);
  });
}
