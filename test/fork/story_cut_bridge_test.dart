import 'dart:convert';

import 'package:absorb/services/fork/story_guide_cut.dart';
import 'package:absorb/services/fork/story_guide_model.dart';
import 'package:absorb/widgets/fork/story_cut_bridge.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

String _h(String flat) =>
    sha256.convert(utf8.encode(flat)).toString().substring(0, 8);

GuideSection _section(int s, String h, int chars) =>
    GuideSection(s: s, title: null, chars: chars, h: h);

class _FakeReader {
  _FakeReader({required this.texts, required this.pageEnd});

  /// Spine index to flattened text; raw length is the text length.
  final Map<int, String> texts;
  Map<String, Object?>? pageEnd;
  Set<String> placed = {};
  Map<String, Object?>? pageText;
  final List<Object?> quoteCalls = [];
  final List<int> textCalls = [];

  Future<Object?> call(String body, Map<String, dynamic> args) async {
    if (body.contains('forkStorySectionText')) {
      final index = args['index'] as int;
      textCalls.add(index);
      final flat = texts[index];
      if (flat == null) return null;
      return jsonEncode({'index': index, 'chars': flat.length, 'flat': flat});
    }
    if (body.contains('forkStoryPageEnd')) {
      final quotes = jsonDecode(args['quotes'] as String) as List;
      quoteCalls.add(quotes);
      final end = pageEnd;
      if (end == null) return null;
      return jsonEncode({
        ...end,
        if (quotes.isNotEmpty)
          'placed': [
            for (final q in quotes)
              if (placed.contains(q)) q,
          ],
      });
    }
    if (body.contains('forkStoryPageText')) {
      final page = pageText;
      return page == null ? null : jsonEncode(page);
    }
    throw StateError('unexpected script');
  }
}

Map<String, dynamic> _name(String text, int s, int o, String q) => {
  'text': text,
  'at': {'s': s, 'o': o, 'q': q},
};

StoryGuide _guide(List<Map<String, dynamic>> sections) => StoryGuide.fromJson({
  'sections': sections,
  'entities': [
    {
      'key': 'anna',
      'name': 'Anna',
      'kind': 'character',
      'names': [
        _name('Anna', 1, 4, 'Anna ran'),
        _name('Annie', 1, 40, 'Anna ran'),
      ],
    },
    {
      'key': 'ben',
      'name': 'Ben',
      'kind': 'character',
      'names': [_name('Ben', 1, 20, 'Ben hid')],
    },
  ],
});

void _expectCut(
  ReaderCut? cut,
  int s,
  int? o, {
  Set<String> placed = const {},
  bool matches = false,
}) {
  expect(cut, isNotNull);
  expect((cut!.s, cut.o, cut.matches), (s, o, matches));
  expect(cut.placedQuotes, placed);
}

const _one = 'Chapter one. Anna ran home. Ben hid.';

void main() {
  group('guideSectionFor', () {
    final sections = [
      _section(0, 'aaaaaaaa', 10),
      _section(1, 'bbbbbbbb', 20),
      _section(2, 'cccccccc', 30),
    ];

    test('the same spine index when its hash equals', () {
      expect(guideSectionFor(1, 'bbbbbbbb', sections), 1);
    });

    test('a nearby section when the spine is shifted by one', () {
      expect(guideSectionFor(3, 'cccccccc', sections), 2);
      expect(guideSectionFor(0, 'bbbbbbbb', sections), 1);
    });

    test('null when no section within two has the hash', () {
      expect(guideSectionFor(1, 'dddddddd', sections), isNull);
      expect(guideSectionFor(5, 'aaaaaaaa', sections), isNull);
    });

    test('a hash shared by two guide sections never maps', () {
      final twins = [...sections, _section(3, 'bbbbbbbb', 20)];
      expect(guideSectionFor(1, 'bbbbbbbb', twins), isNull);
      expect(guideSectionFor(3, 'bbbbbbbb', twins), isNull);
    });

    test('the empty-text hash never maps', () {
      final empty = _h('');
      final blank = [_section(0, empty, 0), _section(1, 'bbbbbbbb', 20)];
      expect(guideSectionFor(0, empty, blank), isNull);
    });
  });

  test(
    'a shifted spine maps both ways and unknown sections stay unmapped',
    () async {
      final reader = _FakeReader(texts: {8: _one}, pageEnd: null);
      final bridge = StoryCutBridge.withCall(
        _guide([
          {'s': 10, 'chars': _one.length, 'h': _h(_one)},
          {'s': 11, 'chars': 3, 'h': _h('Two')},
        ]),
        reader.call,
      );
      expect(await bridge.spineIndexOf(10), 8);
      expect(await bridge.guideSectionAt(8), 10);
      expect(await bridge.spineIndexOf(11), isNull);
      expect(await bridge.guideSectionAt(9), isNull);
    },
  );

  group('sectionMatches', () {
    final section = _section(1, 'bbbbbbbb', 20);

    test('true when hash and all lengths agree', () {
      expect(
        sectionMatches(section, h: 'bbbbbbbb', sourceChars: 20, liveChars: 20),
        isTrue,
      );
    });

    test('false when the hash equals but a length differs', () {
      expect(
        sectionMatches(section, h: 'bbbbbbbb', sourceChars: 21, liveChars: 21),
        isFalse,
      );
      expect(
        sectionMatches(section, h: 'bbbbbbbb', sourceChars: 20, liveChars: 22),
        isFalse,
      );
    });

    test('false when the hash differs or there is no section', () {
      expect(
        sectionMatches(section, h: 'cccccccc', sourceChars: 20, liveChars: 20),
        isFalse,
      );
      expect(
        sectionMatches(null, h: 'bbbbbbbb', sourceChars: 20, liveChars: 20),
        isFalse,
      );
    });
  });

  group('cut', () {
    test('a matching section cuts at the page-end offset', () async {
      final reader = _FakeReader(
        texts: {1: _one},
        pageEnd: {'index': 1, 'liveChars': _one.length, 'o': 25},
      );
      final bridge = StoryCutBridge.withCall(
        _guide([
          {'s': 0, 'chars': 5, 'h': _h('front')},
          {'s': 1, 'chars': _one.length, 'h': _h(_one)},
        ]),
        reader.call,
      );

      final cut = await bridge.cut();

      _expectCut(cut, 1, 25, matches: true);
      expect(reader.quoteCalls, [[]]);
    });

    test('a section whose lengths differ places quotes instead', () async {
      final reader = _FakeReader(
        texts: {1: _one},
        pageEnd: {'index': 1, 'liveChars': _one.length + 3, 'o': 25},
      )..placed = {'Anna ran'};
      final bridge = StoryCutBridge.withCall(
        _guide([
          {'s': 1, 'chars': _one.length, 'h': _h(_one)},
        ]),
        reader.call,
      );

      final cut = await bridge.cut();

      _expectCut(cut, 1, 0, placed: {'Anna ran'});
      expect(reader.quoteCalls.last, ['Anna ran', 'Ben hid']);
    });

    test(
      'quote placement includes chronicle timeline and link end anchors',
      () async {
        final reader = _FakeReader(
          texts: {1: _one},
          pageEnd: {'index': 1, 'liveChars': _one.length + 1, 'o': 25},
        )..placed = {'Chronicle only', 'Link ends'};
        final book = StoryGuide.fromJson({
          'builtAt': 'build',
          'sections': [
            {'s': 1, 'chars': _one.length, 'h': _h(_one)},
          ],
          'chronicle': {
            'version': 1,
            'basis': 'build',
            'entities': {
              'anna': {
                'timeline': [
                  {
                    'at': {'s': 1, 'o': 3, 'q': 'Chronicle only'},
                    'through': {'s': 1, 'end': true},
                  },
                ],
              },
            },
          },
          'links': [
            {
              'a': 'anna',
              'b': 'ben',
              'at': {'s': 0, 'end': true},
              'until': {'s': 1, 'o': 7, 'q': 'Link ends'},
            },
          ],
        });
        final bridge = StoryCutBridge.withCall(book, reader.call);
        _expectCut(await bridge.cut(), 1, 0, placed: reader.placed);
        expect(reader.quoteCalls.last, unorderedEquals(reader.placed));
      },
    );

    test(
      'an unknown page end cuts at the end of the previous section',
      () async {
        final reader = _FakeReader(
          texts: {1: _one},
          pageEnd: {'index': 1, 'o': null},
        );
        final bridge = StoryCutBridge.withCall(
          _guide([
            {'s': 1, 'chars': _one.length, 'h': _h(_one)},
          ]),
          reader.call,
        );

        _expectCut(await bridge.cut(), 1, null);
      },
    );

    test('a failed script gives no cut', () async {
      final reader = _FakeReader(texts: {1: _one}, pageEnd: null);
      final bridge = StoryCutBridge.withCall(
        _guide([
          {'s': 1, 'chars': _one.length, 'h': _h(_one)},
        ]),
        reader.call,
      );

      expect(await bridge.cut(), isNull);
    });

    test(
      'a spine past the guide shows every mapped section before it',
      () async {
        final reader = _FakeReader(
          texts: {
            0: 'front',
            1: _one,
            2: 'Two.',
            3: 'Back matter.',
            4: 'Notes.',
          },
          pageEnd: {'index': 4, 'liveChars': 6, 'o': 3},
        );
        final bridge = StoryCutBridge.withCall(
          _guide([
            {'s': 0, 'chars': 5, 'h': _h('front')},
            {'s': 1, 'chars': _one.length, 'h': _h(_one)},
          ]),
          reader.call,
        );

        _expectCut(await bridge.cut(), 2, null);

        reader.textCalls.clear();
        await bridge.cut();
        expect(reader.textCalls, isEmpty);
      },
    );

    test(
      'a section text that fails to load falls back to whole sections',
      () async {
        final reader = _FakeReader(
          texts: {0: 'front'},
          pageEnd: {'index': 1, 'liveChars': 30, 'o': 12},
        );
        final bridge = StoryCutBridge.withCall(
          _guide([
            {'s': 0, 'chars': 5, 'h': _h('front')},
            {'s': 1, 'chars': _one.length, 'h': _h(_one)},
          ]),
          reader.call,
        );

        _expectCut(await bridge.cut(), 1, null);
      },
    );

    test('a section whose hash repeats in the guide cuts whole', () async {
      final reader = _FakeReader(
        texts: {0: 'front', 1: _one, 2: _one},
        pageEnd: {'index': 2, 'liveChars': _one.length, 'o': 25},
      );
      final bridge = StoryCutBridge.withCall(
        _guide([
          {'s': 0, 'chars': 5, 'h': _h('front')},
          {'s': 1, 'chars': _one.length, 'h': _h(_one)},
          {'s': 2, 'chars': _one.length, 'h': _h(_one)},
        ]),
        reader.call,
      );

      _expectCut(await bridge.cut(), 1, null);
    });

    test('front matter before any mapped section shows nothing', () async {
      final reader = _FakeReader(
        texts: {0: 'Cover'},
        pageEnd: {'index': 0, 'liveChars': 5, 'o': 5},
      );
      final bridge = StoryCutBridge.withCall(
        _guide([
          {'s': 1, 'chars': _one.length, 'h': _h(_one)},
        ]),
        reader.call,
      );

      _expectCut(await bridge.cut(), 0, null);
    });
  });

  group('page', () {
    StoryCutBridge bridge(_FakeReader reader) => StoryCutBridge.withCall(
      _guide([
        {'s': 0, 'chars': 5, 'h': _h('front')},
        {'s': 1, 'chars': _one.length, 'h': _h(_one)},
      ]),
      reader.call,
    );

    test('the page text comes with its guide section', () async {
      final reader = _FakeReader(
        texts: {1: _one},
        pageEnd: null,
      )..pageText = {'index': 1, 'before': 'Chapter one. ', 'page': 'Anna ran'};
      expect(await bridge(reader).page(), (
        s: 1,
        before: 'Chapter one. ',
        page: 'Anna ran',
      ));
    });

    test('a page the guide cannot place gives nothing', () async {
      final unmapped = _FakeReader(texts: {4: 'other'}, pageEnd: null)
        ..pageText = {'index': 4, 'before': '', 'page': 'x'};
      expect(await bridge(unmapped).page(), isNull);
      final noText = _FakeReader(texts: {1: _one}, pageEnd: null)
        ..pageText = {'index': 1};
      expect(await bridge(noText).page(), isNull);
      final failed = _FakeReader(texts: {1: _one}, pageEnd: null);
      expect(await bridge(failed).page(), isNull);
    });
  });
}
