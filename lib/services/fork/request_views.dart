// Fork-owned: the pieces of BookOrbit's request page the Library's Requests
// views need beyond upstream's: list views and sorts, tab and view counts,
// the per-source state of a release search, the five request steps, and the
// request languages. Plain Dart so it can be unit tested. See FORK_NOTES.md.

import 'dart:convert';

/// A slice of the request list, as BookOrbit's web offers them.
enum ForkRequestView {
  everything(null, 'Everything'),
  needsAction('needs_action', 'Needs action'),
  inProgress('in_progress', 'In progress'),
  finished('finished', 'Finished'),
  closed('closed', 'Closed'),
  hidden('hidden', 'Hidden');

  const ForkRequestView(this.server, this.label);

  /// The `view` the server takes; null for the whole list.
  final String? server;
  final String label;
}

/// The list's order.
enum ForkRequestSort {
  requested('createdAt', 'desc', 'Requested', 'Newest first'),
  title('title', 'asc', 'Title', 'By title'),
  status('status', 'asc', 'Status', 'By status');

  const ForkRequestSort(this.sortBy, this.sortDir, this.label, this.line);

  final String sortBy;
  final String sortDir;
  final String label;

  /// How the list line says it.
  final String line;
}

int _int(Object? v) => v is num ? v.toInt() : 0;

/// How many requests each view holds.
class ForkRequestViewCounts {
  final Map<ForkRequestView, int> counts;
  const ForkRequestViewCounts(this.counts);

  static ForkRequestViewCounts fromJson(Object? json) {
    final m = json is Map ? json : const {};
    final needs = _int(m['needs_action']);
    final progress = _int(m['in_progress']);
    final finished = _int(m['finished']);
    final closed = _int(m['closed']);
    return ForkRequestViewCounts({
      // The server's own figure counts a two-format request once, as the
      // list shows it; a pair split across views is in both of those.
      ForkRequestView.everything: m['active'] is num ? _int(m['active']) : needs + progress + finished + closed,
      ForkRequestView.needsAction: needs,
      ForkRequestView.inProgress: progress,
      ForkRequestView.finished: finished,
      ForkRequestView.closed: closed,
      ForkRequestView.hidden: _int(m['hidden']),
    });
  }

  int of(ForkRequestView v) => counts[v] ?? 0;
}

/// The totals on the Mine and All pills.
typedef ForkRequestTotals = ({int mine, int all});

ForkRequestTotals? forkRequestTotalsOf(Object? json) {
  if (json is! Map) return null;
  return (mine: _int(json['mineTotal']), all: _int(json['allTotal']));
}

/// Someone who asked for a book, for the All list's filter.
typedef ForkRequester = ({int id, String name});

List<ForkRequester> forkRequestersOf(Object? json) => [
      if (json is List)
        for (final r in json.whereType<Map>())
          if (r['userId'] is num)
            (
              id: (r['userId'] as num).toInt(),
              name: '${r['name'] ?? ''}'.trim().isNotEmpty ? '${r['name']}'.trim() : '${r['username'] ?? ''}',
            ),
    ];

/// The five steps a request goes through, as the detail sheet shows them.
const forkRequestStepLabels = ['Asked', 'Approved', 'Release', 'Download', 'Filed'];

/// How far [status] got: [done] steps finished, [active] the one under way
/// (or null), [failed] when it stopped there.
({int done, int? active, bool failed}) forkRequestSteps(String status) => switch (status) {
      'pending' => (done: 1, active: null, failed: false),
      'approved' => (done: 2, active: null, failed: false),
      'searching' => (done: 2, active: 2, failed: false),
      'grabbed' => (done: 3, active: 3, failed: false),
      'downloading' => (done: 3, active: 3, failed: false),
      'importing' || 'needs_review' => (done: 4, active: 4, failed: false),
      'available' => (done: 5, active: null, failed: false),
      'failed' => (done: 2, active: 2, failed: true),
      'rejected' || 'cancelled' => (done: 1, active: null, failed: true),
      _ => (done: 0, active: null, failed: false),
    };

/// One source of a release search: still asking, answered, or failed.
class ForkReleaseSource {
  final int id;
  final String name;

  /// BookOrbit's colour slug for it, or null.
  final String? color;
  final bool pending;
  final bool ok;
  final int count;
  final String? failure;

  const ForkReleaseSource({
    required this.id,
    required this.name,
    this.color,
    this.pending = false,
    this.ok = true,
    this.count = 0,
    this.failure,
  });
}

/// The sources of a search's progress or result: the ones that answered,
/// then the ones still asking.
List<ForkReleaseSource> forkReleaseSources(Map<String, dynamic> json) {
  String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
  final out = <ForkReleaseSource>[];
  final seen = <int>{};
  for (final i in (json['indexers'] as List? ?? const []).whereType<Map>()) {
    final id = _int(i['indexerId']);
    seen.add(id);
    out.add(ForkReleaseSource(
      id: id,
      name: text(i['indexerName']) ?? 'Source $id',
      color: text(i['color']),
      ok: i['ok'] == true,
      count: _int(i['count']),
      failure: text(i['failure']),
    ));
  }
  for (final i in (json['pending'] as List? ?? const []).whereType<Map>()) {
    final id = _int(i['indexerId']);
    if (!seen.add(id)) continue;
    out.add(ForkReleaseSource(
      id: id,
      name: text(i['indexerName']) ?? 'Source $id',
      color: text(i['color']),
      pending: true,
    ));
  }
  return out;
}

/// What a source pill says once it answered.
String forkSourceCount(ForkReleaseSource s) {
  if (!s.ok) return 'failed';
  if (s.count == 0) return 'no matches';
  return s.count == 1 ? '1 release' : '${s.count} releases';
}

/// The line under the pills about sources that cannot carry this kind of
/// book, or null.
String? forkUncoveredLine(int uncovered) => switch (uncovered) {
      <= 0 => null,
      1 => '1 enabled source does not carry this kind of book',
      _ => '$uncovered enabled sources do not carry this kind of book',
    };

/// BookOrbit's source colours as ARGB, by slug.
const forkIndexerColors = <String, int>{
  'blue': 0xFF5AA0E8,
  'indigo': 0xFF7C83E8,
  'purple': 0xFFB58AE0,
  'pink': 0xFFE08AC0,
  'red': 0xFFE5827A,
  'orange': 0xFFE8A05A,
  'yellow': 0xFFD4C05A,
  'lime': 0xFFA8C85A,
  'green': 0xFF74C27A,
  'teal': 0xFF5EC4A8,
};

/// One server-sent event: its name and decoded data.
typedef ForkSseEvent = ({String event, Object? data});

/// Turns the lines of a server-sent event stream into events. Feed it every
/// line, blank ones included; a blank line ends an event.
class ForkSseParser {
  String _event = 'message';
  final _data = StringBuffer();

  /// The event the [line] completes, or null.
  ForkSseEvent? add(String line) {
    if (line.isEmpty) {
      if (_data.isEmpty) {
        _event = 'message';
        return null;
      }
      final raw = _data.toString();
      final name = _event;
      _data.clear();
      _event = 'message';
      Object? data;
      try {
        data = jsonDecode(raw);
      } catch (_) {
        data = raw;
      }
      return (event: name, data: data);
    }
    if (line.startsWith(':')) return null;
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'event') _event = value;
    if (field == 'data') {
      if (_data.isNotEmpty) _data.write('\n');
      _data.write(value);
    }
    return null;
  }
}

/// How the title and author fields share their row: typing a title folds
/// the author to its icon, typing an author narrows the title.
({double title, double author, bool authorFolded}) forkSearchRow({
  required bool titleFocused,
  required bool authorFocused,
  required bool hasTitle,
  required bool hasAuthor,
}) {
  if (authorFocused) return (title: 1, author: 1.6, authorFolded: false);
  if (hasTitle && !hasAuthor) return (title: 1, author: 0, authorFolded: true);
  if (titleFocused && hasTitle) return (title: 6, author: 1, authorFolded: false);
  return (title: 2.2, author: 1, authorFolded: false);
}

/// The languages a request can ask for, by BookOrbit's two-letter code.
const forkRequestLanguages = <String, String>{
  'af': 'Afrikaans',
  'ar': 'Arabic',
  'bg': 'Bulgarian',
  'bn': 'Bengali',
  'bo': 'Tibetan',
  'bs': 'Bosnian',
  'ca': 'Catalan',
  'cs': 'Czech',
  'cy': 'Welsh',
  'da': 'Danish',
  'de': 'German',
  'el': 'Greek',
  'en': 'English',
  'eo': 'Esperanto',
  'es': 'Spanish',
  'et': 'Estonian',
  'eu': 'Basque',
  'fa': 'Persian',
  'fi': 'Finnish',
  'fr': 'French',
  'ga': 'Irish',
  'gl': 'Galician',
  'he': 'Hebrew',
  'hi': 'Hindi',
  'hr': 'Croatian',
  'hu': 'Hungarian',
  'hy': 'Armenian',
  'id': 'Indonesian',
  'is': 'Icelandic',
  'it': 'Italian',
  'ja': 'Japanese',
  'ka': 'Georgian',
  'ko': 'Korean',
  'la': 'Latin',
  'lb': 'Luxembourgish',
  'lt': 'Lithuanian',
  'lv': 'Latvian',
  'mi': 'Maori',
  'mk': 'Macedonian',
  'ms': 'Malay',
  'mt': 'Maltese',
  'my': 'Burmese',
  'nb': 'Norwegian Bokmål',
  'nl': 'Dutch',
  'nn': 'Norwegian Nynorsk',
  'no': 'Norwegian',
  'pl': 'Polish',
  'pt': 'Portuguese',
  'ro': 'Romanian',
  'ru': 'Russian',
  'sk': 'Slovak',
  'sl': 'Slovenian',
  'sq': 'Albanian',
  'sr': 'Serbian',
  'sv': 'Swedish',
  'sw': 'Swahili',
  'ta': 'Tamil',
  'te': 'Telugu',
  'th': 'Thai',
  'tr': 'Turkish',
  'uk': 'Ukrainian',
  'ur': 'Urdu',
  'vi': 'Vietnamese',
  'zh': 'Chinese',
};

/// The name of language [code], or the code itself.
String forkLanguageName(String? code) {
  if (code == null || code.isEmpty) return 'Any language';
  final short = code.toLowerCase().split(RegExp('[-_]')).first;
  return forkRequestLanguages[short] ?? code;
}
