/// Book Knowledge's chronicle cut at the reader's position, through the same
/// cut and join map as `cutGuide`: nothing past the reader's page shows, and
/// when in doubt an entry stays hidden.
library;

import 'guide_chapters.dart';
import 'story_guide_cut.dart';
import 'story_guide_model.dart';

/// A shown entity's chronicle page as far as the cut shows it.
class ChronicleView {
  const ChronicleView({
    required this.about,
    required this.now,
    required this.abilities,
    required this.newAbilities,
    required this.timeline,
    required this.pairText,
    this.coverageLabel,
    this.lastSeenChapter,
  });

  /// The newest visible intro, else the newest visible identity line.
  final String? about;

  /// The newest visible chronicle `now` line, only under a chronicle intro.
  final String? now;

  final String? lastSeenChapter;

  /// The newest visible snapshot, holding only items stated by the cut.
  final AbilitiesSnapshot? abilities;

  /// Names of [abilities] items first stated in that snapshot's unit.
  final Set<String> newAbilities;

  /// Reading order.
  final List<ChronicleEntry> timeline;

  /// The newest visible description of a shown tie, by the other entity's
  /// shown key.
  final Map<String, String> pairText;

  /// The short chapter label of the chronicle's `covers` once the reader is
  /// past it, so the page can say where Book Knowledge stops. Null otherwise,
  /// and for an entity with no chronicle content.
  final String? coverageLabel;
}

/// A guide cut with everything drawn from it, computed once per cut.
typedef GuideCutViews = ({
  GuideView view,
  Map<String, ChronicleView> chronicle,
  ReaderUnit? currentUnit,
});

GuideCutViews cutAll(GuideCut c) {
  final view = cutGuide(c.guide, c.cut);
  final currentUnit = readerUnit(c.guide, c.cut);
  return (
    view: view,
    chronicle: _cutChronicle(c.guide, view, c.cut, currentUnit),
    currentUnit: currentUnit,
  );
}

Map<String, ChronicleView> cutChronicle(
  StoryGuide g,
  GuideView view,
  ReaderCut cut,
) => _cutChronicle(g, view, cut, readerUnit(g, cut));

Map<String, ChronicleView> _cutChronicle(
  StoryGuide g,
  GuideView view,
  ReaderCut cut,
  ReaderUnit? currentUnit,
) {
  bool visible(GuideAnchor a) => anchorVisible(a, cut);
  final chronicle = g.chronicle;

  // The entity's own entries first, then those of its merged joins.
  final sources = <String, List<ChronicleEntity>>{};
  if (chronicle != null) {
    for (final own in [true, false]) {
      for (final MapEntry(:key, :value) in chronicle.entities.entries) {
        final shown = view.keyOf[key];
        if (shown == null || (key == shown) != own) continue;
        sources.putIfAbsent(shown, () => []).add(value);
      }
    }
  }

  final pairText = _pairText(chronicle, view, visible);
  final coverage = _coverageLabel(g, cut);
  final readerChapter = guideChapterNumber(
    currentUnit?.chapter ??
        (g.section(cut.s) == null ? null : guideChapterTitle(g, cut.s)),
  );

  return {
    for (final MapEntry(key: key, value: entity) in view.byKey.entries)
      key: _view(
        g,
        entity,
        sources[key] ?? const [],
        pairText[key] ?? const {},
        visible,
        coverage,
        readerChapter,
      ),
  };
}

/// Past coverage means the reader has read into a section after the `covers`
/// anchor's section (a page end there, or a later section).
String? _coverageLabel(StoryGuide g, ReaderCut cut) {
  final covers = g.chronicle?.covers;
  if (covers == null) return null;
  final past = cut.s > covers.s + 1 || (cut.s == covers.s + 1 && cut.o != null);
  if (!past) return null;
  final title = guideChapterTitle(g, covers.s);
  return title == null
      ? guideSectionChapter(g, covers.s)
      : constellationsChipSection(title);
}

ChronicleView _view(
  StoryGuide g,
  GuideEntityView entity,
  List<ChronicleEntity> sources,
  Map<String, String> pairText,
  bool Function(GuideAnchor) visible,
  String? coverage,
  int? readerChapter,
) {
  final identity = entity.latestLine?.text;
  final pastCoverage = coverage != null && sources.isNotEmpty;

  final intro = _newest([
    for (final source in sources)
      for (final line in source.about)
        if (visible(line.through)) (line.through, line.text),
  ]);

  final nowText = _newest([
    for (final source in sources)
      for (final line in source.now)
        if (visible(line.through)) (line.through, line.text),
  ]);

  final units = _timeline(sources);
  final timeline = _mergeRows([
    for (final entry in units)
      if (visible(entry.through) && visible(entry.at)) entry,
  ]);

  final snapshots = [
    for (final source in sources)
      for (final snapshot in source.abilities)
        if (visible(snapshot.through)) snapshot,
  ]..sort((x, y) => x.through.compareTo(y.through));
  final newest = snapshots.isEmpty ? null : snapshots.last;
  final abilities = newest == null
      ? null
      : AbilitiesSnapshot(
          through: newest.through,
          items: [
            for (final item in newest.items)
              if (visible(item.since)) item,
          ],
        );

  return ChronicleView(
    about: intro ?? identity,
    coverageLabel: pastCoverage ? coverage : null,
    now: intro == null || nowText == intro ? null : nowText,
    lastSeenChapter: entity.kind == 'character'
        ? lastSeenChapter(g, sources, visible, readerChapter)
        : null,
    abilities: abilities,
    newAbilities: abilities == null
        ? const {}
        : _newAbilities(
            abilities,
            units,
            snapshots.length > 1 ? snapshots[snapshots.length - 2] : null,
          ),
    timeline: timeline,
    pairText: pairText,
  );
}

String? lastSeenChapter(
  StoryGuide guide,
  Iterable<ChronicleEntity> sources,
  bool Function(GuideAnchor) visible,
  int? readerChapter,
) {
  if (readerChapter == null) return null;
  ChronicleEntry? latest;
  for (final source in sources) {
    for (final entry in source.timeline) {
      if (latest != null && entry.through.compareTo(latest.through) <= 0) {
        continue;
      }
      if (visible(entry.through) && visible(entry.at)) latest = entry;
    }
  }
  if (latest == null) return null;

  final chapter = guideChapterNumber(
    latest.chapter ?? guideChapterTitle(guide, latest.through.s),
    endOfRange: true,
  );
  return chapter != null && readerChapter - chapter >= 10
      ? chronicleChapterLabel(guide, latest, long: true)
      : null;
}

/// Every source's entries in reading order, one per unit end: the entity's
/// own first, then one with a note.
List<ChronicleEntry> _timeline(List<ChronicleEntity> sources) {
  final all = [for (final source in sources) ...source.timeline];
  final order = {for (var i = 0; i < all.length; i++) all[i]: i};
  all.sort((x, y) {
    final byPlace = x.through.compareTo(y.through);
    return byPlace != 0 ? byPlace : order[x]!.compareTo(order[y]!);
  });
  final out = <ChronicleEntry>[];
  for (final entry in all) {
    if (out.isNotEmpty && out.last.through.compareTo(entry.through) == 0) {
      if (out.last.note == null && entry.note != null) out.last = entry;
      continue;
    }
    out.add(entry);
  }
  return out;
}

/// Adjacent [visible] entries of one chapter as one row, since Book Knowledge
/// cuts units per spine section and a chapter split over sections would
/// repeat. Without a chronicle chapter only units of one section merge: the
/// section-title fallback cannot tell an untitled new chapter from the last
/// one. The row ends at the later entry, jumps to the first note and joins the
/// notes.
List<ChronicleEntry> _mergeRows(List<ChronicleEntry> visible) {
  final out = <ChronicleEntry>[];
  for (final entry in visible) {
    if (out.isEmpty || chronicleRowKey(out.last) != chronicleRowKey(entry)) {
      out.add(entry);
      continue;
    }
    final held = out.last;
    final notes = [held.note, entry.note].nonNulls;
    out.last = ChronicleEntry(
      through: entry.through,
      chapter: held.chapter ?? entry.chapter,
      note: notes.isEmpty ? null : notes.join(' '),
      at: held.note == null && entry.note != null ? entry.at : held.at,
    );
  }
  return out;
}

/// The timeline row [entry] belongs to: its chronicle chapter, else its
/// section.
String chronicleRowKey(ChronicleEntry entry) =>
    entry.chapter == null ? 's${entry.through.s}' : 'c${entry.chapter}';

Set<String> _newAbilities(
  AbilitiesSnapshot snapshot,
  List<ChronicleEntry> units,
  AbilitiesSnapshot? previous,
) {
  final end = units.indexWhere(
    (u) => u.through.compareTo(snapshot.through) >= 0,
  );
  if (end >= 0) {
    final start = end == 0 ? null : units[end - 1].through;
    final unitEnd = units[end].through;
    return {
      for (final item in snapshot.items)
        if ((start == null || item.since.compareTo(start) > 0) &&
            item.since.compareTo(unitEnd) <= 0)
          item.name,
    };
  }
  if (previous == null) return const {};
  return {
    for (final item in snapshot.items)
      if (item.since.s > previous.through.s) item.name,
  };
}

Map<String, Map<String, String>> _pairText(
  GuideChronicle? chronicle,
  GuideView view,
  bool Function(GuideAnchor) visible,
) {
  if (chronicle == null) return const {};
  final newest = <String, Map<String, (GuideAnchor, String)>>{};
  for (final MapEntry(:key, :value) in chronicle.pairs.entries) {
    final ends = key.split('|');
    if (ends.length != 2) continue;
    final a = view.keyOf[ends[0]];
    final b = view.keyOf[ends[1]];
    if (a == null || b == null || a == b) continue;
    final tied = (view.tiesByEntity[a] ?? const []).any(
      (t) => (t.a == a && t.b == b) || (t.a == b && t.b == a),
    );
    if (!tied) continue;
    for (final line in value) {
      if (!visible(line.through)) continue;
      for (final (self, other) in [(a, b), (b, a)]) {
        final row = newest.putIfAbsent(self, () => {});
        final held = row[other];
        if (held == null || line.through.compareTo(held.$1) > 0) {
          row[other] = (line.through, line.text);
        }
      }
    }
  }
  return {
    for (final MapEntry(:key, :value) in newest.entries)
      key: {
        for (final MapEntry(key: other, value: line) in value.entries)
          other: line.$2,
      },
  };
}

/// The newest text by anchor; ties keep the earlier source's.
String? _newest(List<(GuideAnchor, String)> lines) {
  (GuideAnchor, String)? best;
  for (final line in lines) {
    if (best == null || line.$1.compareTo(best.$1) > 0) best = line;
  }
  return best?.$2;
}

typedef TextSpanPart = ({String text, String? key});

/// Shown names and the shown key each links to (null when two or more
/// shown entries hold it), with one matcher over all of them, built once per
/// [GuideView].
typedef _NameMatcher = ({Map<String, String?> owners, RegExp? pattern});

final _matchers = Expando<_NameMatcher>();

_NameMatcher _matcherFor(GuideView view) =>
    _matchers[view] ??= _buildMatcher(view);

_NameMatcher _buildMatcher(GuideView view) {
  final owners = <String, String?>{};
  for (final entity in view.byKey.values) {
    for (final name in entity.shownNames) {
      if (name.text.trim().isEmpty) continue;
      final held = owners[name.text];
      owners[name.text] = !owners.containsKey(name.text) || held == entity.key
          ? entity.key
          : null;
    }
  }
  if (owners.isEmpty) return (owners: owners, pattern: null);
  // Shared names stay in the alternation so a shorter unique name never
  // matches inside them; they are emitted as plain text.
  final names = owners.keys.toList()
    ..sort((x, y) => y.length.compareTo(x.length));
  return (
    owners: owners,
    pattern: RegExp(
      '(?<![\\p{L}\\p{N}])(?:${names.map(RegExp.escape).join('|')})'
      '(?![\\p{L}\\p{N}])',
      unicode: true,
    ),
  );
}

/// [text] split into plain runs and names linked to the shown entry that
/// holds them. Only names visible at the cut match, longest first, on word
/// boundaries; a name held by two shown entries stays plain.
List<TextSpanPart> linkNames(String text, GuideView view) {
  final (:owners, :pattern) = _matcherFor(view);
  if (pattern == null || text.isEmpty) return [(text: text, key: null)];

  final out = <TextSpanPart>[];
  var plainFrom = 0;
  for (final match in pattern.allMatches(text)) {
    final key = owners[match[0]!];
    if (key == null) continue;
    if (match.start > plainFrom) {
      out.add((text: text.substring(plainFrom, match.start), key: null));
    }
    out.add((text: match[0]!, key: key));
    plainFrom = match.end;
  }
  if (plainFrom < text.length || out.isEmpty) {
    out.add((text: text.substring(plainFrom), key: null));
  }
  return out;
}

/// The reader's unit for "You are here": [s] is the unit's end section, still
/// unread, so only [chapter] (the unit's own label, null when no entry of it
/// has one) and [readerS] (the reader's own section) may name it.
typedef ReaderUnit = ({int s, int readerS, String? chapter});

/// Null without a chronicle, past its last unit, or when no unit is known to
/// contain the reader's section: the previous unit end must lie before it and
/// the unit must have an entry anchored in it or earlier, so a unit no entity
/// has never borrows a later chapter's.
ReaderUnit? readerUnit(StoryGuide g, ReaderCut cut) {
  final end = _currentUnitEnd(g, cut);
  if (end == null) return null;
  String? chapter;
  for (final entity in g.chronicle!.entities.values) {
    for (final entry in entity.timeline) {
      if (entry.through.compareTo(end) == 0 && entry.chapter != null) {
        chapter = entry.chapter;
        break;
      }
    }
    if (chapter != null) break;
  }
  return (s: end.s, readerS: cut.s, chapter: chapter);
}

GuideAnchor? _currentUnitEnd(StoryGuide g, ReaderCut cut) {
  final chronicle = g.chronicle;
  if (chronicle == null) return null;
  GuideAnchor? previous;
  GuideAnchor? next;
  for (final entity in chronicle.entities.values) {
    for (final entry in entity.timeline) {
      if (anchorVisible(entry.through, cut)) {
        if (previous == null || entry.through.compareTo(previous) > 0) {
          previous = entry.through;
        }
      } else if (next == null || entry.through.compareTo(next) < 0) {
        next = entry.through;
      }
    }
  }
  if (next == null || next.s < cut.s) return null;
  if (previous != null && previous.s >= cut.s) return null;
  final end = next;
  final starts = chronicle.entities.values.any(
    (entity) => entity.timeline.any(
      (entry) => entry.through.compareTo(end) == 0 && entry.at.s <= cut.s,
    ),
  );
  return starts ? end : null;
}
