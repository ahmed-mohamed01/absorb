import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../services/fork/page_names.dart';
import '../../services/fork/story_guide_anchors.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';

/// Runs an async function body in the reader webview and returns its value.
typedef StoryJsCall =
    Future<Object?> Function(String functionBody, Map<String, dynamic> args);

final _emptyTextHash = sha256.convert(const []).toString().substring(0, 8);

/// The guide section a spine item holds: the one section within two of
/// [spineIndex] whose text hash equals (manifests that add or drop itemrefs
/// shift the spine). A hash of empty text, or one more than one guide section
/// has, never maps: it cannot tell those sections apart.
int? guideSectionFor(int spineIndex, String h, List<GuideSection> sections) {
  if (h == _emptyTextHash) return null;
  int? found;
  for (final section in sections) {
    if (section.h != h) continue;
    if (found != null) return null;
    found = section.s;
  }
  if (found == null || (found - spineIndex).abs() > 2) return null;
  return found;
}

/// Whether offsets in the reader's copy of a section can be compared with the
/// guide's. Any length difference sends the section down the quote path.
bool sectionMatches(
  GuideSection? section, {
  required String h,
  required int sourceChars,
  required int liveChars,
}) {
  if (section == null || section.h != h) return false;
  return sourceChars == section.chars && liveChars == section.chars;
}

typedef _SectionText = ({int chars, String h});

const _sectionTextScript =
    'return JSON.stringify(await window.forkStorySectionText(index));';
const _pageEndScript =
    'return JSON.stringify(window.forkStoryPageEnd(quotes));';

const _pageTextScript = 'return JSON.stringify(window.forkStoryPageText());';

/// The reader's cut for [guide], read from the live page in the webview.
class StoryCutBridge {
  StoryCutBridge.withCall(this.guide, this._call);

  final StoryGuide guide;
  final StoryJsCall _call;
  final Map<int, _SectionText> _texts = {};
  final Map<int, List<String>> _quotes = {};

  Future<int?> guideSectionAt(int spineIndex) async {
    if (spineIndex < 0) return null;
    final text = await _sectionText(spineIndex);
    return text == null
        ? null
        : guideSectionFor(spineIndex, text.h, guide.sections);
  }

  Future<int?> spineIndexOf(int guideS) async {
    if (guide.section(guideS) == null) return null;
    for (final shift in const [0, 1, -1, 2, -2]) {
      final index = guideS + shift;
      if (await guideSectionAt(index) == guideS) return index;
    }
    return null;
  }

  /// Null when the reader could not say where it is.
  Future<ReaderCut?> cut() async {
    final end = await _pageEnd(const []);
    final index = end?['index'];
    if (index is! int || index < 0) return null;
    final text = await _sectionText(index);
    final mapped = text == null
        ? null
        : guideSectionFor(index, text.h, guide.sections);
    if (text == null || mapped == null) {
      return _whole(await _afterLastMapped(index));
    }
    final o = end!['o'];
    if (o is! int) return _whole(mapped);
    final liveChars = end['liveChars'];
    if (liveChars is int &&
        sectionMatches(
          guide.section(mapped),
          h: text.h,
          sourceChars: text.chars,
          liveChars: liveChars,
        )) {
      return (s: mapped, o: o, placedQuotes: const <String>{}, matches: true);
    }
    final quotes = _quotesIn(mapped);
    if (quotes.isEmpty) {
      return (s: mapped, o: 0, placedQuotes: const <String>{}, matches: false);
    }
    final placed = await _pageEnd(quotes);
    final list = placed?['placed'];
    if (placed?['index'] != index || list is! List) return _whole(mapped);
    return (
      s: mapped,
      o: 0,
      placedQuotes: {...list.whereType<String>()},
      matches: false,
    );
  }

  /// The text on screen and before it in its section, for who is on the
  /// page. Null when the page or its guide section can't be read.
  Future<ReaderPage?> page() async {
    Map? json;
    try {
      json = _decode(await _call(_pageTextScript, const {}));
    } catch (_) {
      return null;
    }
    final index = json?['index'];
    final before = json?['before'];
    final text = json?['page'];
    if (index is! int || before is! String || text is! String) return null;
    final s = await guideSectionAt(index);
    return s == null ? null : (s: s, before: before, page: text);
  }

  static ReaderCut _whole(int s) =>
      (s: s, o: null, placedQuotes: const <String>{}, matches: false);

  Future<int> _afterLastMapped(int index) async {
    for (var i = index - 1; i >= 0; i--) {
      final mapped = await guideSectionAt(i);
      if (mapped != null) return mapped + 1;
    }
    return 0;
  }

  Future<Map?> _pageEnd(List<String> quotes) async {
    try {
      return _decode(
        await _call(_pageEndScript, {'quotes': jsonEncode(quotes)}),
      );
    } catch (_) {
      return null;
    }
  }

  Future<_SectionText?> _sectionText(int index) async {
    final cached = _texts[index];
    if (cached != null) return cached;
    Map? json;
    try {
      json = _decode(await _call(_sectionTextScript, {'index': index}));
    } catch (_) {
      return null;
    }
    final chars = json?['chars'];
    final flat = json?['flat'];
    if (chars is! int || flat is! String) return null;
    final hash = sha256.convert(utf8.encode(flat)).toString().substring(0, 8);
    return _texts[index] = (chars: chars, h: hash);
  }

  /// The distinct quotes of anchors in section [s].
  List<String> _quotesIn(int s) => _quotes[s] ??= {
    for (final anchor in guideAnchors(guide).whereType<GuideQuote>())
      if (anchor.s == s) anchor.q,
  }.toList();
}

Map? _decode(Object? value) {
  final decoded = value is String ? jsonDecode(value) : value;
  return decoded is Map ? decoded : null;
}
