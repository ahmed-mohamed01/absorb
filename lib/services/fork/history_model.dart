import 'package:intl/intl.dart';

import 'open_routes_model.dart';

// Fork-owned: the pure Dart behind the Stats tab's Activity view. Text is plain English
// until upstream takes it, so dates are formatted in English to match.

/// One finished read from BookOrbit's `/reading-history`.
class ForkHistoryRead {
  const ForkHistoryRead({
    required this.id,
    this.bookId,
    this.title,
    this.authors = const [],
    this.seriesName,
    this.seriesIndex,
    this.format,
    this.coverVersion,
    this.startedOn,
    this.endedOn,
    this.readNumber,
    this.sessions = 0,
    this.seconds = 0,
    this.sources = const [],
    this.completedReads = 0,
    this.rating,
    this.ratingExact,
    this.highlightCount = 0,
    this.journalCount = 0,
  });

  factory ForkHistoryRead.fromJson(Map<String, dynamic> j) => ForkHistoryRead(
    id: (j['id'] as num).toInt(),
    bookId: (j['bookId'] as num?)?.toInt(),
    title: j['title'] as String?,
    authors: (j['authors'] as List<dynamic>? ?? const []).whereType<String>().toList(),
    seriesName: j['seriesName'] as String?,
    seriesIndex: j['seriesIndex']?.toString(),
    format: j['format'] as String?,
    coverVersion: j['coverVersion'] as String?,
    startedOn: j['startedOn'] as String?,
    endedOn: j['endedOn'] as String?,
    readNumber: (j['readNumber'] as num?)?.toInt(),
    sessions: (j['sessions'] as num?)?.toInt() ?? 0,
    seconds: (j['seconds'] as num?)?.toInt() ?? 0,
    sources: (j['sources'] as List<dynamic>? ?? const []).whereType<String>().toList(),
    completedReads: (j['completedReads'] as num?)?.toInt() ?? 0,
    rating: (j['rating'] as num?)?.toInt(),
    ratingExact: j['ratingExact'] as num?,
    highlightCount: (j['highlightCount'] as num?)?.toInt() ?? 0,
    journalCount: (j['journalCount'] as num?)?.toInt() ?? 0,
  );

  ForkHistoryRead withRating(int? stars, {num? exact}) => _copy(
    rating: stars,
    ratingExact: exact,
    sessions: sessions,
    seconds: seconds,
  );

  ForkHistoryRead withTappedRating(int stars) =>
      withRating(shownRating == stars ? null : stars);

  /// The read with its time as its sessions now add up (after one was edited
  /// or deleted), so its count and its timeline agree.
  ForkHistoryRead withTime(Iterable<ForkHistoryDay> days) => _copy(
    rating: rating,
    ratingExact: ratingExact,
    sessions: days.fold(0, (n, d) => n + d.sessions.length),
    seconds: days.fold<num>(0, (n, d) => n + d.seconds).round(),
  );

  ForkHistoryRead _copy({
    required int? rating,
    required num? ratingExact,
    required int sessions,
    required int seconds,
  }) => ForkHistoryRead(
    id: id,
    bookId: bookId,
    title: title,
    authors: authors,
    seriesName: seriesName,
    seriesIndex: seriesIndex,
    format: format,
    coverVersion: coverVersion,
    startedOn: startedOn,
    endedOn: endedOn,
    readNumber: readNumber,
    sessions: sessions,
    seconds: seconds,
    sources: sources,
    completedReads: completedReads,
    rating: rating,
    ratingExact: ratingExact,
    highlightCount: highlightCount,
    journalCount: journalCount,
  );

  final int id;

  /// Null once the book was deleted; the read keeps its snapshot.
  final int? bookId;
  final String? title;
  final List<String> authors;
  final String? seriesName;
  final String? seriesIndex;
  final String? format;
  final String? coverVersion;
  final String? startedOn;
  final String? endedOn;
  final int? readNumber;
  final int sessions;
  final int seconds;
  final List<String> sources;

  /// Completed reads of this book in all.
  final int completedReads;

  /// This read's stars, 1 to 5.
  final int? rating;
  final num? ratingExact;

  num? get shownRating => ratingExact ?? rating;

  final int highlightCount;
  final int journalCount;

  bool get hasMarks => highlightCount + journalCount > 0;

  /// "4th of 6 reads", "2nd read", or null for a book read once.
  String? get readLabel {
    final n = readNumber;
    if (n == null || completedReads <= 1) return null;
    return completedReads >= n ? '${forkHistoryOrdinal(n)} of $completedReads reads' : '${forkHistoryOrdinal(n)} read';
  }

  /// "Craig Alanson · Expeditionary Force #8", without what isn't known.
  String get subtitle {
    final series = seriesName == null ? null : '$seriesName${seriesIndex == null ? '' : ' #$seriesIndex'}';
    return [if (authors.isNotEmpty) authors.join(', '), ?series].join(' · ');
  }
}

/// One page of `/reading-history`.
class ForkHistoryPage {
  const ForkHistoryPage({this.items = const [], this.total = 0});

  factory ForkHistoryPage.fromJson(Map<String, dynamic> j) => ForkHistoryPage(
    items: (j['items'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ForkHistoryRead.fromJson)
        .toList(),
    total: (j['total'] as num?)?.toInt() ?? 0,
  );

  final List<ForkHistoryRead> items;
  final int total;
}

/// A day key as a date. Days carry no zone, so they're held as UTC midnight:
/// adding a day or counting days between two never crosses a clock change.
DateTime forkHistoryDate(String day) =>
    DateTime.utc(int.parse(day.substring(0, 4)), int.parse(day.substring(5, 7)), int.parse(day.substring(8, 10)));

/// "Nov 9"
String forkHistoryDayLabel(String day) => DateFormat('MMM d', 'en_US').format(forkHistoryDate(day));

/// "Mon"
String forkHistoryWeekday(String day) => DateFormat('EEE', 'en_US').format(forkHistoryDate(day));

/// "Friday, November 6", with the year when it isn't this one.
String forkHistoryDayTitle(String day, {DateTime? now}) {
  final date = forkHistoryDate(day);
  final thisYear = (now ?? DateTime.now()).year == date.year;
  return DateFormat(thisYear ? 'EEEE, MMMM d' : 'EEEE, MMMM d, y', 'en_US').format(date);
}

/// How long a read took, or why that isn't known.
String forkHistorySpan(ForkHistoryRead read) {
  final started = read.startedOn, ended = read.endedOn;
  if (started != null && ended != null) {
    final days = forkHistoryDate(ended).difference(forkHistoryDate(started)).inDays + 1;
    if (days <= 1) return 'Same day';
    return 'Started ${forkHistoryDayLabel(started)} · $days days';
  }
  return ended != null ? 'Finish date only' : 'No dates';
}

/// "9h 03m", "32m" or "<1m"
String forkHistoryReadTime(int seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 1) return '<1m';
  if (minutes < 60) return '${minutes}m';
  return '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';
}

/// "42s", "2m" or "1h 10m", to the unit that says the most.
String forkHistoryShortTime(num seconds) {
  final s = seconds.round();
  if (s < 60) return '${s}s';
  final minutes = (s / 60).round();
  if (minutes < 60) return '${minutes}m';
  final m = minutes % 60;
  return m == 0 ? '${minutes ~/ 60}h' : '${minutes ~/ 60}h ${m}m';
}

/// "17 minutes" or "1 hour 5 minutes"
String _longTime(int minutes) {
  String unit(int n, String name) => n == 1 ? '1 $name' : '$n ${name}s';
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return unit(m, 'minute');
  return m == 0 ? unit(h, 'hour') : '${unit(h, 'hour')} ${unit(m, 'minute')}';
}

/// "4th"
String forkHistoryOrdinal(int n) {
  final tens = n % 100;
  final suffix = tens >= 11 && tens <= 13
      ? 'th'
      : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$n$suffix';
}

/// A session source or source bucket as BookOrbit names it. Web and manual
/// entries both count as BookOrbit.
String forkHistorySourceLabel(String? source) => switch (source) {
  'ios' => 'iOS app',
  'watchos' => 'Apple Watch',
  'android' => 'Android app',
  'koreader' => 'KOReader',
  'kobo' => 'Kobo',
  'audiobookshelf' => 'Audiobookshelf',
  _ => 'BookOrbit',
};

/// "Android app", "Android app, iOS app" or "Android app, iOS app +1"
String? forkHistorySources(List<String> sources) {
  final labels = sources.map(forkHistorySourceLabel).toSet().toList();
  if (labels.isEmpty) return null;
  final shown = labels.take(2).join(', ');
  return labels.length > 2 ? '$shown +${labels.length - 2}' : shown;
}

/// Where a calendar day steps from light to medium and from medium to dark.
typedef ForkHistoryHeatSteps = ({num medium, num dark});

/// Fixed steps, for someone with too few days to judge by.
const ForkHistoryHeatSteps forkHistoryFixedSteps = (medium: 3000, dark: 12000);

/// Steps from the reader's own active days, so a third of them fall in each
/// shade: someone who listens for hours every day still sees their big days.
ForkHistoryHeatSteps forkHistoryHeatSteps(Map<String, num> daySeconds) {
  final active = daySeconds.values.where((s) => s > 0).toList()..sort();
  if (active.length < 9) return forkHistoryFixedSteps;
  return (medium: active[active.length ~/ 3], dark: active[active.length * 2 ~/ 3]);
}

/// How dark a calendar day is drawn, 0 (nothing) to 3, by its seconds.
int forkHistoryHeat(num? seconds, [ForkHistoryHeatSteps steps = forkHistoryFixedSteps]) {
  final s = seconds ?? 0;
  if (s <= 0) return 0;
  if (s >= steps.dark) return 3;
  if (s >= steps.medium) return 2;
  return 1;
}

/// Each day's seconds from the Stats numbers, by `YYYY-MM-DD`.
Map<String, num> forkHistoryDaySeconds(Map<String, dynamic>? stats) {
  final days = stats?['days'] as Map? ?? const {};
  return {
    for (final e in days.entries)
      if (e.key is String && e.value is num) e.key as String: e.value as num,
  };
}

/// "November 2026"
String forkHistoryMonthTitle(DateTime month) => DateFormat('MMMM y', 'en_US').format(month);

/// The calendar's cells for [month], weeks starting on [firstWeekday] (0 is
/// Sunday, as `MaterialLocalizations.firstDayOfWeekIndex` counts): null for
/// the blanks before the first, then each day's key.
List<String?> forkHistoryMonthCells(DateTime month, int firstWeekday) {
  final first = DateTime(month.year, month.month);
  final lead = (first.weekday % 7 - firstWeekday) % 7;
  final days = DateTime(month.year, month.month + 1, 0).day;
  return [
    for (var i = 0; i < lead; i++) null,
    for (var d = 1; d <= days; d++) forkDayKey(DateTime(month.year, month.month, d)),
  ];
}

/// The highlights and journal entries one read left.
class ForkHistoryMarks {
  const ForkHistoryMarks({this.items = const [], this.total = 0});

  factory ForkHistoryMarks.fromJson(Map<String, dynamic> j) {
    final items = <ForkHistoryMark>[];
    for (final h in (j['highlights'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>()) {
      items.add(
        ForkHistoryMark(
          text: h['text'] as String? ?? '',
          note: h['note'] as String?,
          chapter: h['chapterTitle'] as String?,
          highlight: true,
        ),
      );
    }
    for (final e in (j['journal'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>()) {
      items.add(
        ForkHistoryMark(text: e['body'] as String? ?? '', chapter: e['chapterTitle'] as String?, highlight: false),
      );
    }
    final total = ((j['highlightCount'] as num?) ?? 0) + ((j['journalCount'] as num?) ?? 0);
    return ForkHistoryMarks(items: items.where((m) => m.text.trim().isNotEmpty).toList(), total: total.toInt());
  }

  final List<ForkHistoryMark> items;
  final int total;

  /// How many more there are than the server sent.
  int get more => total > items.length ? total - items.length : 0;
}

class ForkHistoryMark {
  const ForkHistoryMark({required this.text, this.note, this.chapter, required this.highlight});

  final String text;
  final String? note;
  final String? chapter;
  final bool highlight;
}

/// The average active day over the 90 days before [day], or null with too few
/// to call usual. Days without activity don't drag it down.
double? forkHistoryUsualSeconds(Map<String, dynamic>? stats, String day) {
  final total = stats?['days'] as Map? ?? const {};
  final from = forkDayKey(forkHistoryDate(day).subtract(const Duration(days: 90)));
  final seconds = <num>[];
  total.forEach((key, value) {
    if (key is! String || value is! num || value <= 0) return;
    if (key.compareTo(day) < 0 && key.compareTo(from) >= 0) seconds.add(value);
  });
  if (seconds.length < 3) return null;
  return seconds.fold<num>(0, (sum, s) => sum + s) / seconds.length;
}

/// "17 minutes more than a usual day."
String? forkHistoryCompared(num seconds, double? usual) {
  if (usual == null) return null;
  final minutes = ((seconds - usual).abs() / 60).round();
  if (minutes < 1) return 'About the same as a usual day.';
  return '${_longTime(minutes)} ${seconds > usual ? 'more' : 'less'} than a usual day.';
}

/// One session of a day, in the order they happened.
class ForkHistorySession {
  const ForkHistorySession({
    required this.id,
    required this.bookId,
    this.title,
    required this.listening,
    this.source,
    required this.startedAt,
    required this.seconds,
    this.progressDelta,
    this.detail,
  });

  final int id;
  final String bookId;
  final String? title;
  final bool listening;
  final String? source;

  /// The wall clock in the account's zone.
  final DateTime startedAt;
  final num seconds;

  /// In percent.
  final double? progressDelta;

  /// The session in the shape `SessionDetailsSheet` reads.
  final Map<String, dynamic>? detail;

  /// "+2.3%", or null when it barely moved or isn't known.
  String? get progressLabel {
    final d = progressDelta;
    if (d == null || d.abs() < 0.05) return null;
    return '${d > 0 ? '+' : ''}${d.toStringAsFixed(1)}%';
  }
}

/// A day of sessions, oldest first.
class ForkHistoryDay {
  ForkHistoryDay({required this.day, required this.sessions, this.usualSeconds});

  final String day;
  final List<ForkHistorySession> sessions;
  final double? usualSeconds;

  num _sum(bool Function(ForkHistorySession) test) => sessions.where(test).fold<num>(0, (sum, s) => sum + s.seconds);

  num get seconds => _sum((_) => true);
  num get listeningSeconds => _sum((s) => s.listening);
  num get readingSeconds => _sum((s) => !s.listening);
  int get books => sessions.map((s) => s.bookId).toSet().length;
}

/// A day's sessions from `forkDaySessions` with the book rows' progress, each
/// row matched by session id. [details] is keyed by the same id.
List<ForkHistorySession> forkHistorySessions(
  Iterable<Map<String, dynamic>> sessions,
  Iterable<Map<String, dynamic>> bookRows,
  Duration offset, {
  Map<Object?, Map<String, dynamic>> details = const {},
}) {
  final rows = {for (final r in bookRows) r['id']: r};
  final out = <ForkHistorySession>[];
  for (final s in sessions) {
    final started = DateTime.tryParse(s['startedAt'] as String? ?? '');
    if (started == null) continue;
    out.add(
      ForkHistorySession(
        id: (s['id'] as num).toInt(),
        bookId: '${s['bookId']}',
        title: s['bookTitle'] as String?,
        listening: s['mediaBucket'] == 'listening',
        source: s['sourceBucket'] as String?,
        startedAt: forkAccountTime(started, offset),
        seconds: (s['durationOnDaySeconds'] as num?) ?? 0,
        progressDelta: (rows[s['id']]?['progressDelta'] as num?)?.toDouble(),
        detail: details[s['id']],
      ),
    );
  }
  return out..sort((a, b) => a.startedAt.compareTo(b.startedAt));
}

/// The height of a session's mark on the rail, 6 px up to 46 px at about eight
/// minutes, so a glance shows the long ones and the row height still holds.
double forkHistoryMarkHeight(num seconds) => (seconds / 60 * 6).clamp(6, 46).toDouble();

/// "12:23 AM", or "00:23" on a phone set to 24 hours.
String forkHistoryClock(DateTime time, {required bool use24Hour}) =>
    DateFormat(use24Hour ? 'HH:mm' : 'h:mm a', 'en_US').format(time);

/// "12 AM", or "00" on a phone set to 24 hours.
String forkHistoryHour(DateTime time, {required bool use24Hour}) =>
    DateFormat(use24Hour ? 'HH' : 'h a', 'en_US').format(time);

/// "Same day", "9 days", or why it isn't known, for a read's details.
String forkHistoryHowLong(ForkHistoryRead read) {
  final started = read.startedOn, ended = read.endedOn;
  if (started == null || ended == null) return 'Not known';
  final days = forkHistoryDate(ended).difference(forkHistoryDate(started)).inDays + 1;
  return days <= 1 ? 'Same day' : '$days days';
}

/// "9h 03m in 12 sessions", or "No sessions recorded".
String forkHistoryTimeFact(ForkHistoryRead read) {
  if (read.sessions <= 0) return 'No sessions recorded';
  final sessions = read.sessions == 1 ? '1 session' : '${read.sessions} sessions';
  return '${forkHistoryReadTime(read.seconds)} in $sessions';
}

/// The seven days of [day]'s week, weeks starting on [firstWeekday] (0 is
/// Sunday, as `MaterialLocalizations.firstDayOfWeekIndex` counts).
List<String> forkHistoryWeekDays(String day, int firstWeekday) {
  final date = forkHistoryDate(day);
  final start = date.subtract(Duration(days: (date.weekday % 7 - firstWeekday) % 7));
  return [for (var i = 0; i < 7; i++) forkDayKey(start.add(Duration(days: i)))];
}

/// The first and last day of [day]'s month.
({String from, String to}) forkHistoryMonthRange(String day) {
  final date = forkHistoryDate(day);
  return (
    from: forkDayKey(DateTime.utc(date.year, date.month)),
    to: forkDayKey(DateTime.utc(date.year, date.month + 1, 0)),
  );
}

/// "Nov 8 – 14", "Oct 26 – Nov 1", with the year when it isn't this one.
String forkHistoryWeekTitle(List<String> days, {DateTime? now}) {
  final first = forkHistoryDate(days.first), last = forkHistoryDate(days.last);
  final year = (now ?? DateTime.now()).year;
  final end = first.month == last.month
      ? DateFormat('d', 'en_US').format(last)
      : DateFormat('MMM d', 'en_US').format(last);
  final range = '${DateFormat('MMM d', 'en_US').format(first)} – $end';
  return last.year == year ? range : '$range, ${last.year}';
}

/// The day selected after a step of [by] weeks, or months when [month]: the
/// same weekday or the same date (the month's last when it's shorter), never
/// past [today].
String forkHistoryStep(String day, {required bool month, required int by, required String today}) {
  final date = forkHistoryDate(day);
  final DateTime next;
  if (month) {
    final last = DateTime.utc(date.year, date.month + by + 1, 0).day;
    next = DateTime.utc(date.year, date.month + by, date.day > last ? last : date.day);
  } else {
    next = date.add(Duration(days: 7 * by));
  }
  final key = forkDayKey(next);
  return key.compareTo(today) > 0 ? today : key;
}

/// One book's time in a week or month, from that stretch's sessions.
class ForkPeriodBook {
  const ForkPeriodBook({
    required this.bookId,
    this.title,
    required this.seconds,
    required this.sessions,
    required this.listeningSeconds,
    required this.lastDay,
  });

  final String bookId;
  final String? title;
  final num seconds;
  final int sessions;
  final num listeningSeconds;

  /// The last day it was opened in the stretch.
  final String lastDay;

  /// "3h 12m · 5 sessions · Listening"
  String get facts {
    final how = listeningSeconds * 2 >= seconds ? 'Listening' : 'Reading';
    return '${forkHistoryReadTime(seconds.round())} · ${sessions == 1 ? '1 session' : '$sessions sessions'} · $how';
  }
}

/// The books opened over some days, most time first. [days] maps each day to
/// its sessions as `_activityDay` has them; a session crossing midnight counts
/// once, by its id.
List<ForkPeriodBook> forkHistoryPeriodBooks(Map<String, List<Map<String, dynamic>>> days) {
  final seconds = <String, num>{}, listening = <String, num>{}, titles = <String, String?>{};
  final sessions = <String, Set<Object?>>{}, last = <String, String>{};
  for (final entry in days.entries) {
    for (final s in entry.value) {
      final id = '${s['bookId']}';
      final time = (s['durationOnDaySeconds'] as num?) ?? 0;
      seconds[id] = (seconds[id] ?? 0) + time;
      if (s['mediaBucket'] == 'listening') listening[id] = (listening[id] ?? 0) + time;
      titles[id] ??= s['bookTitle'] as String?;
      (sessions[id] ??= {}).add(s['id']);
      if ((last[id] ?? '').compareTo(entry.key) < 0) last[id] = entry.key;
    }
  }
  return [
    for (final id in seconds.keys)
      ForkPeriodBook(
        bookId: id,
        title: titles[id],
        seconds: seconds[id]!,
        sessions: sessions[id]!.length,
        listeningSeconds: listening[id] ?? 0,
        lastDay: last[id]!,
      ),
  ]..sort((a, b) => b.seconds.compareTo(a.seconds));
}

/// A week or month: the reads finished in it, newest first, and the books
/// opened in it.
class ForkHistoryPeriod {
  const ForkHistoryPeriod({required this.from, required this.to, this.finished = const [], this.books = const []});

  final String from;
  final String to;
  final List<ForkHistoryRead> finished;
  final List<ForkPeriodBook> books;

  /// The books opened but not finished in it.
  List<ForkPeriodBook> get reading {
    final done = {for (final r in finished) ?r.bookId?.toString()};
    return [
      for (final b in books)
        if (!done.contains(b.bookId)) b,
    ];
  }

  ForkHistoryPeriod withRead(ForkHistoryRead read) => ForkHistoryPeriod(
    from: from,
    to: to,
    finished: [for (final r in finished) r.id == read.id ? read : r],
    books: books,
  );
}

/// Where a session sits on [day]'s timeline: one carried over from the night
/// before sits at midnight. Start times are the account's wall clock held as
/// UTC, so midnight is too.
DateTime forkHistoryShownAt(ForkHistorySession session, String day) {
  final dayStart = forkHistoryDate(day);
  return session.startedAt.isBefore(dayStart) ? dayStart : session.startedAt;
}

/// One book's sessions within one hour of a day, shown as one row: pausing
/// and resuming doesn't add rows.
class ForkHistoryEntry {
  const ForkHistoryEntry(this.sessions);

  /// Oldest first; never empty.
  final List<ForkHistorySession> sessions;

  ForkHistorySession get first => sessions.first;
  num get seconds => sessions.fold<num>(0, (sum, s) => sum + s.seconds);

  /// Listening when most of the time was.
  bool get listening => sessions.where((s) => s.listening).fold<num>(0, (sum, s) => sum + s.seconds) * 2 >= seconds;

  /// The sessions' progress added up, or null when none has any.
  double? get progressDelta {
    final known = sessions.map((s) => s.progressDelta).nonNulls;
    return known.isEmpty ? null : known.fold<double>(0, (sum, d) => sum + d);
  }

  /// The whole entry as one session, for drawing its row.
  ForkHistorySession get summary => ForkHistorySession(
    id: first.id,
    bookId: first.bookId,
    title: first.title,
    listening: listening,
    source: first.source,
    startedAt: first.startedAt,
    seconds: seconds,
    progressDelta: progressDelta,
    detail: first.detail,
  );
}

/// A day's sessions as rows: each book once per hour, in the order each first
/// appears.
List<ForkHistoryEntry> forkHistoryEntries(List<ForkHistorySession> sessions, String day) {
  final groups = <String, List<ForkHistorySession>>{};
  for (final s in sessions) {
    (groups['${forkHistoryShownAt(s, day).hour} ${s.bookId}'] ??= []).add(s);
  }
  return [for (final g in groups.values) ForkHistoryEntry(g)];
}

/// One year from `/reading-history/summary?year=`: every year with a finished
/// read (for the year picker), the year's totals and each month's.
class ForkHistoryYearSummary {
  const ForkHistoryYearSummary({
    required this.year,
    this.years = const [],
    this.reads = 0,
    this.books = 0,
    this.seconds = 0,
    this.daysRead = 0,
    this.months = const [],
  });

  factory ForkHistoryYearSummary.fromJson(int year, Map<String, dynamic> j) => ForkHistoryYearSummary(
    year: year,
    years: [
      for (final y in (j['years'] as List<dynamic>? ?? const []).whereType<Map>())
        if (y['year'] is num) (year: (y['year'] as num).toInt(), reads: (y['reads'] as num?)?.toInt() ?? 0),
    ],
    reads: (j['reads'] as num?)?.toInt() ?? 0,
    books: (j['books'] as num?)?.toInt() ?? 0,
    seconds: (j['seconds'] as num?)?.toInt() ?? 0,
    daysRead: (j['daysRead'] as num?)?.toInt() ?? 0,
    months: [
      for (final m in (j['months'] as List<dynamic>? ?? const []).whereType<Map>())
        if (m['month'] is num)
          (
            month: (m['month'] as num).toInt(),
            reads: (m['reads'] as num?)?.toInt() ?? 0,
            seconds: (m['seconds'] as num?)?.toInt() ?? 0,
          ),
    ],
  );

  final int year;

  /// Newest first.
  final List<({int year, int reads})> years;
  final int reads;
  final int books;
  final int seconds;
  final int daysRead;

  /// January to December.
  final List<({int month, int reads, int seconds})> months;
}

/// How the Year view orders its books.
enum ForkYearSort {
  newest('Newest'),
  oldest('Oldest'),
  rating('Rating'),
  title('Title'),
  longest('Longest');

  const ForkYearSort(this.label);
  final String label;

  /// Grouped under their months, as finished.
  bool get byMonth => this == newest || this == oldest;
}

/// Which books the Year view shows.
enum ForkYearFilter {
  all('All'),
  listening('Listening'),
  reading('Reading'),
  rated('Rated');

  const ForkYearFilter(this.label);
  final String label;
}

/// Newest finish first; reads finished the same day keep the server's order,
/// newest id first (Dart's sort isn't stable, so the id decides).
int forkHistoryNewestFirst(ForkHistoryRead a, ForkHistoryRead b) {
  final c = (b.endedOn ?? '').compareTo(a.endedOn ?? '');
  return c != 0 ? c : b.id.compareTo(a.id);
}

/// A year's finished reads, filtered and in order. Ties keep the newest first.
List<ForkHistoryRead> forkHistoryYearReads(List<ForkHistoryRead> reads, ForkYearSort sort, ForkYearFilter filter) {
  final kept = [
    for (final r in reads)
      if (switch (filter) {
        ForkYearFilter.all => true,
        ForkYearFilter.listening => forkIsListeningFormat(r.format),
        ForkYearFilter.reading => !forkIsListeningFormat(r.format),
        ForkYearFilter.rated => r.shownRating != null,
      })
        r,
  ];
  int by(int c, ForkHistoryRead a, ForkHistoryRead b) => c != 0 ? c : forkHistoryNewestFirst(a, b);
  kept.sort(switch (sort) {
    ForkYearSort.newest => forkHistoryNewestFirst,
    ForkYearSort.oldest => (a, b) => by(
      (a.endedOn ?? '').compareTo(b.endedOn ?? ''),
      a,
      b,
    ),
    ForkYearSort.rating => (a, b) => by(
      (b.shownRating ?? 0).compareTo(a.shownRating ?? 0),
      a,
      b,
    ),
    ForkYearSort.title => (a, b) => by(
      (a.title ?? '').toLowerCase().compareTo((b.title ?? '').toLowerCase()),
      a,
      b,
    ),
    ForkYearSort.longest => (a, b) => by(b.seconds.compareTo(a.seconds), a, b),
  });
  return kept;
}

/// One read's sessions from `/books/:id/sessions` rows, by the account's day,
/// newest day first, each in the shape a day of `forkDaySessions` has. Rows
/// carry the read they belong to as `attemptId`, which is what the read's own
/// session count goes by, so only those rows count.
List<({String day, List<Map<String, dynamic>> sessions})> forkHistoryReadDayGroups(
  ForkHistoryRead read,
  Iterable<Map<String, dynamic>> rows,
  Duration offset,
) {
  final days = <String, List<Map<String, dynamic>>>{};
  for (final r in rows) {
    if ((r['attemptId'] as num?)?.toInt() != read.id) continue;
    final started = DateTime.tryParse('${r['startedAt'] ?? ''}');
    if (started == null) continue;
    final day = forkDayKey(forkAccountTime(started, offset));
    final listening = forkIsListeningSession({'sessionType': r['sessionType'], 'bookFormat': r['format']});
    (days[day] ??= []).add({
      'id': r['id'],
      'bookId': read.bookId,
      'bookTitle': read.title,
      'bookFileId': r['bookFileId'],
      'mediaBucket': listening ? 'listening' : 'reading',
      'sourceBucket': r['source'],
      'startedAt': r['startedAt'],
      'endedAt': r['endedAt'],
      'durationOnDaySeconds': r['durationSeconds'] ?? 0,
      'progressDelta': r['progressDelta'],
    });
  }
  final keys = days.keys.toList()..sort((a, b) => b.compareTo(a));
  return [for (final k in keys) (day: k, sessions: days[k]!)];
}

/// The years the Year sheet offers: the ones with a finished read, plus this
/// year and the shown one so there's always a way back. Newest first; a year
/// with nothing finished has no count.
List<({int year, int? reads})> forkHistoryYearChoices(ForkHistoryYearSummary summary, int thisYear) {
  final counts = {for (final y in summary.years) y.year: y.reads};
  final years = {...counts.keys, thisYear, summary.year}.toList()..sort((a, b) => b.compareTo(a));
  return [for (final y in years) (year: y, reads: counts[y])];
}
