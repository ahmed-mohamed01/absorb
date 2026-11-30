// Fork-owned: who is on the reader's page, for the top of Constellations.
// The guide anchors a name only where it first shows, so the page's own text
// is searched for the names the cut already shows. Spoiler safe by
// construction: only names already met by the end of the page can match,
// each shows as known so far (an alias stays apart until its join is behind
// the reader), a word two people use matches nobody, and short or lowercase
// names (he, the guard) never match on their own. Pure Dart.
// See FORK_NOTES.md.
library;

import 'story_guide_cut.dart';

/// The reader's page: its guide section [s], the text on screen and the
/// section's text before it.
typedef ReaderPage = ({int s, String before, String page});

typedef PageNames = ({
  List<GuideEntityView> onPage,
  List<GuideEntityView> earlier,
});

final _upper = RegExp(r'^\p{Lu}', unicode: true);

String _plain(String text) => text.replaceAll('’', "'");

/// One pattern for every unambiguous shown name, longest first, so a page
/// is searched in a single pass; built once per cut.
typedef _Matcher = ({RegExp? pattern, Map<String, String> keyOf});

final _matchers = Expando<_Matcher>();
final _last = Expando<({String page, String before, PageNames names})>();

_Matcher _matcherFor(GuideView view) => _matchers[view] ??= () {
  final owners = <String, Set<String>>{};
  for (final entry in view.byKey.values) {
    for (final name in entry.shownNames) {
      final text = _plain(name.text.trim());
      if (text.length < 3 || !_upper.hasMatch(text)) continue;
      owners.putIfAbsent(text, () => {}).add(entry.key);
    }
  }
  final keyOf = {
    for (final MapEntry(:key, :value) in owners.entries)
      if (value.length == 1) key: value.single,
  };
  if (keyOf.isEmpty) return (pattern: null, keyOf: keyOf);
  final names = keyOf.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  return (
    pattern: RegExp(
      '(?<![\\p{L}\\p{N}])(?:${names.map(RegExp.escape).join('|')})'
      '(?![\\p{L}\\p{N}])',
      unicode: true,
    ),
    keyOf: keyOf,
  );
}();

/// [page] is the text on screen; [before] is the chapter's text before it.
/// `earlier` is everyone met in this chapter before the page, from [before]
/// and from the guide's own list, minus those on the page. The last answer
/// per cut is kept, so a rebuild with the same page costs nothing.
PageNames pageNames(
  GuideView view, {
  required String page,
  required String before,
}) {
  final last = _last[view];
  if (last != null && last.page == page && last.before == before) {
    return last.names;
  }
  final (:pattern, :keyOf) = _matcherFor(view);

  List<String> found(String text) {
    if (pattern == null) return const [];
    final seen = <String>{};
    return [
      for (final m in pattern.allMatches(_plain(text)))
        if (seen.add(keyOf[m.group(0)]!)) keyOf[m.group(0)]!,
    ];
  }

  final onPage = found(page);
  final shown = onPage.toSet();
  final earlier = <String>[
    for (final key in found(before).reversed)
      if (shown.add(key)) key,
    for (final entry in view.inThisSection)
      if (shown.add(entry.key)) entry.key,
  ];
  final names = (
    onPage: [for (final key in onPage) view.byKey[key]!],
    earlier: [for (final key in earlier) view.byKey[key]!],
  );
  _last[view] = (page: page, before: before, names: names);
  return names;
}
