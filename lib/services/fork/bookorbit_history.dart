part of '../api_service.dart';

// Fork-owned: the reads behind the Stats tab's Activity view, hooked in by the
// `part` line in api_service.dart (see FORK_NOTES.md). Everything here uses
// routes open to any signed-in client: `/reading-history` for finished books,
// and for a day's timeline the open session routes in
// `bookorbit_open_routes.dart`.

extension ForkHistoryRoutes on BookOrbitApiService {
  static const _wait = Duration(seconds: 45);

  /// A history version is a metadata date, not the cover's own face version
  /// that book cards keep, so it only fills in for a book not seen yet.
  void _forkKeepCoverVersions(ForkHistoryPage page) {
    for (final read in page.items) {
      if (read.bookId != null && read.coverVersion != null) {
        BookOrbitApiService._coverVersions.putIfAbsent(_key('${read.bookId}'), () => read.coverVersion!);
      }
    }
  }

  /// One quarter's finished reads, kept ten minutes. Ratings and changes
  /// to sessions in that quarter drop them.
  Future<List<ForkHistoryRead>> _forkHistoryQuarter(int year, int quarter) async {
    final page = await _cached('activity-day-quarter-$year-$quarter', const Duration(minutes: 10), () async {
      // 200 a page at most; a busy quarter takes more than one.
      final items = <ForkHistoryRead>[];
      var total = 0;
      do {
        final res = await _boGet(
                '/reading-history', {'year': year, 'quarter': quarter, 'limit': 200, 'offset': items.length}, _wait)
            as Map<String, dynamic>;
        final page = ForkHistoryPage.fromJson(res);
        if (page.items.isEmpty) break;
        items.addAll(page.items);
        total = page.total;
      } while (items.length < total);
      return ForkHistoryPage(items: items, total: total);
    });
    _forkKeepCoverVersions(page);
    return page.items;
  }

  /// The reads finished between two days, newest first, from their quarters.
  Future<List<ForkHistoryRead>> _forkHistoryReadsBetween(String from, String to) async {
    ({int year, int quarter}) quarterOf(String day) =>
        (year: int.parse(day.substring(0, 4)), quarter: (int.parse(day.substring(5, 7)) - 1) ~/ 3 + 1);
    final quarters = {quarterOf(from), quarterOf(to)};
    final pages = await Future.wait(quarters.map((q) => _forkHistoryQuarter(q.year, q.quarter)));
    final reads = [
      for (final read in pages.expand((p) => p))
        if (read.endedOn case final end? when end.compareTo(from) >= 0 && end.compareTo(to) <= 0) read,
    ];
    return reads..sort((a, b) => b.endedOn!.compareTo(a.endedOn!));
  }

  /// The reads finished on [day].
  Future<List<ForkHistoryRead>> forkHistoryReadsOn(String day) => _forkHistoryReadsBetween(day, day);

  /// A week or month: the reads finished in it and the books opened in it, up
  /// to [today]. Its days' sessions come from the same cached weeks a day uses,
  /// so a month is about six requests.
  Future<ForkHistoryPeriod> forkHistoryPeriod(String from, String to, {required String today}) async {
    final last = to.compareTo(today) > 0 ? today : to;
    final days = <String>[];
    for (var d = forkHistoryDate(from); forkDayKey(d).compareTo(last) <= 0; d = d.add(const Duration(days: 1))) {
      days.add(forkDayKey(d));
    }
    final (finished, sessions) = await (
      _forkHistoryReadsBetween(from, to),
      Future.wait(days.map((day) async {
        final raw = await _activityDay(day);
        return MapEntry(day, (raw['sessions'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList());
      })),
    ).wait;
    return ForkHistoryPeriod(
      from: from,
      to: to,
      finished: finished,
      books: forkHistoryPeriodBooks(Map.fromEntries(sessions)),
    );
  }

  /// Drops what's kept for [today], so the next load reads it fresh: its
  /// sessions, its weeks and its quarter's finished reads.
  /// Cheap enough to do every minute while Activity shows today.
  Future<void> forkHistoryForgetToday(String today) async {
    final offset = (await _forkAccountZone()).offset;
    final quarter = (int.parse(today.substring(5, 7)) - 1) ~/ 3 + 1;
    final keys = {
      _key('activity-day-history-$today'),
      _key('activity-day-$today'),
      _key('activity-day-quarter-${today.substring(0, 4)}-$quarter'),
      for (final week in forkWeeksOfDay(today, offset)) _key('activity-day-week-${forkWeekKey(week)}'),
    };
    BookOrbitApiService._recent.removeWhere((k, _) => keys.contains(k) || k.startsWith(_key('activity-day-book-')));
  }

  /// Refreshes the Stats numbers independently of the Activity timer.
  Future<void> forkHistoryForgetStats() async {
    BookOrbitApiService._recent.remove(_key('listening-stats'));
    BookOrbitApiService._recent.remove(_key('activity-day-daily'));
    BookOrbitApiService._recent.removeWhere((k, _) => k.startsWith(_key('stats-route-')));
  }

  /// A year for the Year view: its summary and its finished reads, newest
  /// first. The reads come from the same kept quarters a week or month uses.
  Future<({ForkHistoryYearSummary summary, List<ForkHistoryRead> reads})> forkHistoryYear(int year) async {
    final summary = _cached('activity-day-year-$year', const Duration(minutes: 10), () async {
      final res = await _boGet('/reading-history/summary', {'year': year}, _wait) as Map<String, dynamic>;
      return ForkHistoryYearSummary.fromJson(year, res);
    });
    final (shown, pages) =
        await (summary, Future.wait([for (var q = 1; q <= 4; q++) _forkHistoryQuarter(year, q)])).wait;
    final reads = [for (final page in pages) ...page]..sort(forkHistoryNewestFirst);
    return (summary: shown, reads: reads);
  }

  /// The highlights and journal entries one read left.
  Future<ForkHistoryMarks> forkHistoryMarks(int readId) async =>
      ForkHistoryMarks.fromJson(await _boGet('/reading-history/$readId/marks') as Map<String, dynamic>);

  /// Sets one read's stars (1 to 5), or clears them with null, and returns
  /// what was saved. The kept quarters are dropped, so they show it.
  Future<int?> forkHistorySetRating(int readId, int? stars) async {
    final res = await _boPatch('/reading-history/$readId/rating', {'rating': stars}) as Map<String, dynamic>?;
    BookOrbitApiService._recent.removeWhere((k, _) => k.startsWith(_key('activity-day-quarter-')));
    return (res?['rating'] as num?)?.toInt();
  }

  /// A day's sessions with how far each moved its book. The cache key starts
  /// `activity-day-` so it's dropped with the rest when a session changes. A
  /// book whose sessions can't be read just goes without its percentages.
  /// Days before yesterday rarely change, so they're kept ten minutes.
  Future<ForkHistoryDay> forkHistoryDay(String day, {Map<String, dynamic>? stats}) => _cached(
        'activity-day-history-$day',
        day.compareTo(forkDayKey(DateTime.now().subtract(const Duration(days: 1)))) < 0
            ? const Duration(minutes: 10)
            : const Duration(minutes: 1),
        () async {
          final (zone, raw) = await (_forkAccountZone(), _activityDay(day)).wait;
          final numbers = () async {
            if (stats != null) return stats;
            try {
              return await _cached('listening-stats', const Duration(minutes: 5), _listeningStats)
                  .timeout(const Duration(seconds: 3));
            } catch (_) {
              return null;
            }
          }();
          final sessions = (raw['sessions'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();

          final startsByBook = <String, List<DateTime>>{};
          for (final s in sessions) {
            final start = DateTime.tryParse(s['startedAt'] as String? ?? '');
            if (start != null) (startsByBook['${s['bookId']}'] ??= []).add(start);
          }
          final rows = await Future.wait(startsByBook.entries.map((book) async {
            final starts = book.value..sort();
            try {
              return await _forkBookSessions(book.key, starts.first, starts.last);
            } catch (e) {
              debugPrint('[BookOrbit] Activity: sessions of book ${book.key} failed: $e');
              return const <Map<String, dynamic>>[];
            }
          }));

          final usualFrom = await numbers;
          final items = usualFrom?['items'] as Map<String, dynamic>? ?? const <String, dynamic>{};
          final devices = await _sessionDevices();
          final details = {
            for (final s in sessions) s['id']: {..._activitySession(s, items, devices), 'date': day},
          };

          return ForkHistoryDay(
            day: day,
            sessions: forkHistorySessions(sessions, rows.expand((r) => r), zone.offset, details: details),
            usualSeconds: forkHistoryUsualSeconds(usualFrom, day),
          );
        },
      );

  /// One read's sessions, a day each, newest first, for its details. Pages
  /// through the book's sessions from the read's first day to its last.
  Future<List<ForkHistoryDay>> forkHistoryReadDays(ForkHistoryRead read) {
    final bookId = read.bookId;
    if (bookId == null || read.sessions <= 0) return Future.value(const []);
    return _cached('activity-day-read-${read.id}', const Duration(minutes: 10), () async {
      // Newest first, so a cut-off long read still has its latest days; it
      // stops once every session the read counts is in. A read with no start
      // date is read back from its finish without a lower bound.
      final started = read.startedOn;
      final to = forkHistoryDate(read.endedOn ?? forkDayKey(DateTime.now())).add(const Duration(days: 2));
      final rows = <Map<String, dynamic>>[];
      var mine = 0;
      for (var page = 1; page <= 20; page++) {
        final res = await _boGet('/books/$bookId/sessions', {
          'page': page,
          'pageSize': 100,
          'sortBy': 'startedAt',
          'sortDir': 'desc',
          if (started != null)
            'dateFrom': BookOrbitApiService._iso(forkHistoryDate(started).subtract(const Duration(days: 1))),
          'dateTo': BookOrbitApiService._iso(to),
        }, const Duration(seconds: 30)) as Map<String, dynamic>;
        final items = (res['items'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();
        rows.addAll(items);
        mine += items.where((r) => (r['attemptId'] as num?)?.toInt() == read.id).length;
        final total = (res['total'] as num?)?.toInt() ?? 0;
        if (items.length < 100 || rows.length >= total || mine >= read.sessions) break;
      }
      final (zone, devices) = await (_forkAccountZone(), _sessionDevices()).wait;
      return [
        for (final g in forkHistoryReadDayGroups(read, rows, zone.offset))
          ForkHistoryDay(
            day: g.day,
            sessions: forkHistorySessions(g.sessions, g.sessions, zone.offset, details: {
              for (final s in g.sessions) s['id']: {..._activitySession(s, const {}, devices), 'date': g.day},
            }),
          ),
      ];
    });
  }
}
