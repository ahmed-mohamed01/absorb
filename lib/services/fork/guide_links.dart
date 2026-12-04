// Fork-owned: which words on the reader's page link to a story guide entry,
// and which entry a looked-up word belongs to. Spoiler safe by construction:
// only names the cut already shows can match, a name two shown entries share
// is nobody's, and short or lowercase people and places never match.
// Pure Dart. See FORK_NOTES.md.
library;

import 'story_guide_cut.dart';
import 'story_guide_model.dart' show GuideTab, tabOf;

/// A name as it may appear on the page, and the shown entry it opens.
typedef GuideLinkName = ({String text, String key});

final _upper = RegExp(r'^\p{Lu}', unicode: true);
final _edges = RegExp(r"^[^\p{L}\p{N}'-]+|[^\p{L}\p{N}'-]+$", unicode: true);

String _plain(String text) => text.replaceAll('’', "'").trim();

String _capitalised(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Whether [name] may be linked on the page for an entry of [kind]. People
/// and places need a capital, so "the guard" never links; a lowercase term
/// needs two words or five letters, so a one-word common noun rarely does.
bool _linkable(String name, String kind) {
  if (name.length < 3) return false;
  if (_upper.hasMatch(name)) return true;
  if (tabOf(kind) != GuideTab.terms) return false;
  return name.contains(' ') || name.length >= 5;
}

final _linkNames = Expando<List<GuideLinkName>>();

/// Every name the page may link at this cut, longest first, so a longer name
/// wins over one inside it. A lowercase term also links capitalised, as it
/// reads at the start of a sentence. A name two shown entries share comes
/// with key `''`: the page still matches it, so "Lord" inside a longer
/// stretch is never claimed by a shorter name, but never marks it. Kept per
/// [view].
List<GuideLinkName> guideLinkNames(GuideView view) => _linkNames[view] ??= () {
  final owners = <String, Set<String>>{};
  void add(String text, String key) =>
      owners.putIfAbsent(text, () => {}).add(key);
  for (final entry in view.byKey.values) {
    for (final name in entry.shownNames) {
      final text = _plain(name.text);
      if (!_linkable(text, entry.kind)) continue;
      add(text, entry.key);
      final capital = _capitalised(text);
      if (capital != text) add(capital, entry.key);
    }
  }
  final names = [
    for (final MapEntry(:key, :value) in owners.entries)
      (text: key, key: value.length == 1 ? value.single : ''),
  ]..sort((a, b) => b.text.length.compareTo(a.text.length));
  return names;
}();

final _space = RegExp(r'\s+');
final _lower = RegExp(r'^\p{Ll}', unicode: true);

/// The shown entry a looked-up [selection] belongs to, or null. Case counts,
/// so "will" is not Will. A selection that is a whole name wins. Otherwise
/// its first word, four letters or more, must be a whole word of a name
/// ("House" in "White House", not "house"); a lowercase word of a term also
/// matches capitalised ("Stochastic"). One entry must own it: a word two
/// entries' names share, or a name two entries share, matches neither.
String? guideEntryForWord(GuideView view, String selection) {
  final whole = _plain(
    selection,
  ).replaceAll(_space, ' ').replaceAll(_edges, '');
  if (whole.isEmpty) return null;
  final names = guideLinkNames(view);
  for (final name in names) {
    if (name.text == whole) return name.key.isEmpty ? null : name.key;
  }
  final word = whole.split(' ').first.replaceAll(_edges, '');
  if (word.length < 4) return null;
  final keys = <String>{};
  for (final name in names) {
    if (name.key.isEmpty) continue;
    final term = tabOf(view.byKey[name.key]?.kind ?? '') == GuideTab.terms;
    for (final token in name.text.split(' ')) {
      final t = token.replaceAll(_edges, '');
      if (t == word ||
          (term && _lower.hasMatch(t) && _capitalised(t) == word)) {
        keys.add(name.key);
        break;
      }
    }
  }
  return keys.length == 1 ? keys.single : null;
}
