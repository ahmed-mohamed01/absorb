import 'package:absorb/services/fork/story_guide_anchors.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object> _q(int s, String q) => {'s': s, 'o': 1, 'q': q};

void main() {
  test('Plus card, event and strand quotes are anchors too', () {
    final guide = StoryGuide.fromJson({
      'entities': [
        {
          'key': 'ann',
          'name': 'Ann',
          'kind': 'character',
          'names': [
            {'text': 'Ann', 'at': _q(1, 'Ann')},
          ],
          'card': {
            'v': 1,
            'sections': [
              {
                'id': 'now',
                'type': 'facts',
                'facts': [
                  {
                    'text': 'Holds the key',
                    'from': _q(2, 'fact from'),
                    'until': _q(3, 'fact until'),
                  },
                ],
              },
              {
                'id': 'about',
                'versions': [
                  {'text': 'A smith', 'through': _q(2, 'version through')},
                ],
              },
            ],
            'stages': [
              {'strand': 'past', 'text': 'Young', 'from': _q(2, 'stage')},
            ],
            'appearanceUnits': [_q(2, 'appears')],
          },
        },
      ],
      'events': [
        {
          'id': 1,
          'text': 'Ann finds the key',
          'who': ['ann'],
          'through': _q(2, 'event'),
        },
      ],
      'strands': [
        {'id': 'past', 'label': 'Before', 'labelFrom': _q(2, 'strand')},
      ],
    });
    final quotes = {
      for (final anchor in guideAnchors(guide).whereType<GuideQuote>())
        anchor.q,
    };
    expect(
      quotes,
      containsAll([
        'fact from',
        'fact until',
        'version through',
        'stage',
        'appears',
        'event',
        'strand',
      ]),
    );
  });
}
