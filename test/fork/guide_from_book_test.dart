import 'package:absorb/services/fork/chronicle_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/constellations_entity.dart';
import 'package:absorb/widgets/fork/guide_from_book.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _end(int s) => {'s': s, 'end': true};

Map<String, Object?> _name(String text, int s) => {
  'text': text,
  'at': {'s': s, 'o': 0, 'q': text},
};

Map<String, Object?> _text(
  String id,
  String label,
  String text, {
  int? until,
}) => {
  'id': id,
  'label': label,
  'type': 'text',
  'versions': [
    {
      'through': _end(1),
      'text': text,
      'until': ?(until == null ? null : _end(until)),
    },
  ],
};

StoryGuide _guide(List<Map<String, Object?>> entities) => StoryGuide.fromJson({
  'sections': [
    for (var s = 0; s < 12; s++)
      {'s': s, 'title': 'Chapter ${s + 1}', 'chars': 100, 'h': 'h$s'},
  ],
  'entities': entities,
});

ChronicleView _chronicle({String? about, String? now}) => ChronicleView(
  about: about,
  now: now,
  abilities: null,
  timeline: const [],
  pairText: const {},
);

GuideEntrySummary _summary(
  StoryGuide guide,
  String key, {
  ChronicleView? chronicle,
}) {
  final views = cutAll((
    guide: guide,
    cut: (s: 11, o: null, placedQuotes: const <String>{}, matches: true),
  ));
  return guideEntrySummary(views.view, key, chronicle)!;
}

void main() {
  group('guideEntrySummary', () {
    test('an ended intro shows no about', () {
      final summary = _summary(
        _guide([
          {
            'key': 'nest',
            'name': 'Nest',
            'kind': 'place',
            'names': [_name('Nest', 1)],
            'lines': [
              {'through': _end(1), 'text': 'A held-back line.'},
            ],
            'card': {
              'v': 1,
              'tier': 'full',
              'sections': [_text('intro', '', 'A nest.', until: 3)],
            },
          },
        ]),
        'nest',
      );
      expect(summary.kind, 'Place');
      expect(summary.about, isNull);
    });

    test("the card's Now beats the chronicle's", () {
      final summary = _summary(
        _guide([
          {
            'key': 'eldest',
            'name': 'Eldest',
            'kind': 'character',
            'names': [_name('Eldest', 1), _name('The Old Ant', 1)],
            'card': {
              'v': 1,
              'tier': 'full',
              'sections': [
                _text('intro', '', 'He leads the colony.'),
                _text('lately', 'Now', 'Imprisoned in the pit.'),
              ],
            },
          },
        ]),
        'eldest',
        chronicle: _chronicle(about: 'Chronicle about.', now: 'Chronicle now.'),
      );
      expect(summary.kind, 'Character');
      expect(summary.aliases, {'The Old Ant'});
      expect(summary.about, contains('He leads the colony.'));
      expect(summary.now, 'Imprisoned in the pit.');
    });

    test('an inline Now is split out of the profile', () {
      final summary = _summary(
        _guide([
          {
            'key': 'sgd',
            'name': 'stochastic gradient descent',
            'kind': 'term',
            'names': [_name('stochastic gradient descent', 1)],
          },
        ]),
        'sgd',
        chronicle: _chronicle(
          about: 'A way to train. Now: Used everywhere. Origin: Old.',
        ),
      );
      expect(summary.kind, 'Term');
      expect(summary.about, 'A way to train.');
      expect(summary.now, 'Used everywhere.');
      expect(summary.sections, [('Origin', 'Old.')]);
    });
  });

  testWidgets('From book folds a long Also to four and a count', (
    tester,
  ) async {
    final guide = _guide([
      {
        'key': 'eldest',
        'name': 'Eldest',
        'kind': 'character',
        'names': [
          _name('Eldest', 1),
          for (var i = 1; i <= 7; i++) _name('Name$i', 1),
        ],
      },
    ]);
    final views = cutAll((
      guide: guide,
      cut: (s: 11, o: null, placedQuotes: const <String>{}, matches: true),
    ));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GuideFromBook(
            view: views.view,
            entityKey: 'eldest',
            chronicle: null,
            onOpen: () {},
          ),
        ),
      ),
    );
    expect(
      find.text('Character · Also Name1, Name2, Name3, Name4 +3 more'),
      findsOneWidget,
    );
  });

  testWidgets('From book holds still while the definition loads above it', (
    tester,
  ) async {
    final loaded = ValueNotifier(false);
    addTearDown(loaded.dispose);
    const footerKey = Key('from-book');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              isScrollControlled: true,
              builder: (_) => forkWithFromBook(
                _FakeDictionary(loaded),
                const SizedBox(key: footerKey, height: 120),
              ),
            ),
            child: const Text('Define'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Define'));
    await tester.pumpAndSettle();
    final before = tester.getRect(find.byKey(footerKey));
    final sheetBefore = tester.getSize(find.byType(_FakeDictionary));
    loaded.value = true;
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(_FakeDictionary)).height,
      greaterThan(sheetBefore.height),
    );
    expect(tester.getRect(find.byKey(footerKey)), before);
  });
}

/// Stands in for the dictionary sheet: the same height cap and scroll, a
/// spinner-sized gap until [loaded], then a definition longer than the cap.
class _FakeDictionary extends StatelessWidget {
  const _FakeDictionary(this.loaded);

  final ValueListenable<bool> loaded;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      child: ValueListenableBuilder(
        valueListenable: loaded,
        builder: (context, done, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('word'),
              if (done)
                for (var i = 0; i < 60; i++) Text('$i. A meaning.')
              else
                const SizedBox(height: 64),
            ],
          ),
        ),
      ),
    ),
  );
}
