/// BookOrbit's story guide plus writes a profile as one string: the opening,
/// then `Now: ...`, then labelled sections such as `Appearance: ...`. This
/// splits it back so the page can show Now as its own highlight.
library;

typedef ProfileParts = ({
  String intro,
  String? now,
  List<(String, String)> sections,
});

const _kNow = 'Now';

// A label starts a sentence or a line: one to three words, the first
// capitalised, then a colon. A colon mid-sentence ("he said: go") is prose.
final _head = RegExp(
  r'(?:(?<=[.!?。！？])[ \t]+|\n)(\p{Lu}[\p{L}]*(?: [\p{L}]+){0,2}): ',
  unicode: true,
);

ProfileParts splitProfile(String text) {
  final heads = _head.allMatches(text).toList();
  if (heads.isEmpty) return (intro: text.trim(), now: null, sections: const []);
  final intro = text.substring(0, heads.first.start).trim();
  String? now;
  final sections = <(String, String)>[];
  for (var i = 0; i < heads.length; i++) {
    final label = heads[i].group(1)!;
    final end = i + 1 < heads.length ? heads[i + 1].start : text.length;
    final body = text.substring(heads[i].end, end).trim();
    if (body.isEmpty) continue;
    if (label == _kNow && now == null) {
      now = body;
    } else {
      sections.add((label, body));
    }
  }
  return (intro: intro, now: now, sections: sections);
}
