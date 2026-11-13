part of '../api_service.dart';

// Fork-owned: the routes open to any signed-in client, in place of the ones
// BookOrbit 3.7 keeps for its official iOS app (a 403 APP_ATTEST_REQUIRED for
// everyone else). The service hooks are documented in FORK_NOTES.md.

/// Weeks kept per account, with a zone and a generation mark for each week.
const _forkStatsStoreKey = 'fork_stats_weeks';

/// Part of the kept `zone`. Raise it when kept weeks were worked out wrongly, so
/// they're read again: 2 stopped counting a session in both weeks it crosses.
const _forkStatsStoreVersion = 2;

extension ForkOpenRoutes on BookOrbitApiService {
  static Future<void> _storeWrite = Future<void>.value();
  static final Map<String, ({String book, DateTime from, DateTime to})> _bookWindows = {};

  Future<void> _forkUpdateStatsStore(void Function(Map<String, dynamic>) update) {
    final next = _storeWrite.then((_) async {
      final store = await _forkReadStatsStore();
      update(store);
      await ScopedPrefs.setString(_forkStatsStoreKey, jsonEncode(store));
    });
    _storeWrite = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  static const _statsWait = Duration(seconds: 45);

  /// A book or route that isn't there, or isn't this account's, will stay that
  /// way, unlike a rate limit or an outage.
  static bool _forkStaysRefused(Object e) => e is _BoHttpError && (e.status == 403 || e.status == 404);

  /// Only a server known to lack `reading-progress` takes the older route, which
  /// a 3.7 server refuses. Empty features mean `/app-info` couldn't be read.
  Future<bool> _forkHasReadingProgress() async {
    final features = await _features();
    return features.isEmpty || features.contains('reading-progress');
  }

  /// Saves one file's place. [body] is in the shape of the older route.
  /// [editedAt] is when a place saved late was made; the older route can't take it.
  Future<void> _forkSaveFileProgress(String fileId, Map<String, dynamic> body, {DateTime? editedAt}) async {
    if (!await _forkHasReadingProgress()) {
      await _boPost('/books/files/$fileId/progress', body);
      return;
    }
    await _boPut('/reading-progress', {
      'writes': [forkProgressWrite(int.parse(fileId), body, editedAt: editedAt)],
    });
  }

  Future<void> _forkClearFileProgress(String fileId) async {
    await _boDelete(await _forkHasReadingProgress() ? '/reading-progress/$fileId' : '/books/files/$fileId/progress');
  }

  /// A read of a book that follows a merge: BookOrbit answers an id merged away
  /// with a 404 naming the book it went into, and that book has its files.
  Future<dynamic> _forkFollowMerge(String bookId, Future<dynamic> Function(String id) read) async {
    try {
      return await read(bookId);
    } on _BoHttpError catch (e) {
      final target = e.status == 404 ? forkMergedInto(e.body) : null;
      if (target == null) rethrow;
      return read(target);
    }
  }

  /// One page of a Smart Scope's books. BookOrbit's GET route is a wrapper
  /// around this query.
  Future<Map<String, dynamic>> _forkScopePage(String scopeId, int page, int size) async =>
      await _boPost('/smart-scopes/$scopeId/books/query', {
            'sort': const <Object>[],
            'pagination': {'page': page, 'size': size},
          })
          as Map<String, dynamic>;

  Future<List<Map<String, dynamic>>?> _forkScopeItems(String scopeId, int page, int size) async {
    try {
      final res = await _forkScopePage(scopeId, page, size);
      return (res['items'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((card) => _cardItem(card))
          .toList();
    } catch (e) {
      debugPrint('[BookOrbit] Smart Scope $scopeId page $page failed: $e');
      return null;
    }
  }

  /// Where a Book Dock file can go, from the libraries this account can see.
  Future<List<BookDockDestination>> _forkDockDestinations() async {
    if (!await _can('library_upload')) return const [];
    final raw = await _boGet('/libraries') as List<dynamic>;
    return [
      for (final lib in raw.whereType<Map>())
        for (final folder in (lib['folders'] as List<dynamic>? ?? const []).whereType<Map>())
          BookDockDestination(
            libraryId: '${lib['id']}',
            libraryName: '${lib['name'] ?? ''}',
            folderId: '${folder['id']}',
            folderName: forkFolderName(folder['path'], '${lib['name'] ?? ''}'),
          ),
    ];
  }

  // Activity keys are invalidated for the days and weeks a session changes.

  /// BookOrbit's time per account day. Unlike `reading-heatmap`, which stops at
  /// UTC's today, this has today for an account ahead of UTC.
  Future<List<dynamic>> _forkDailyRows() => _cached(
    'activity-day-daily',
    const Duration(minutes: 1),
    () async => await _boGet('/user-statistics/daily-reading', {'days': 3650}, _statsWait) as List<dynamic>,
  );

  /// The account's zone name and distance from UTC. BookOrbit uses UTC until
  /// the account sets one. Null name when the account couldn't be read.
  Future<({String? name, Duration offset})> _forkAccountZone() async {
    try {
      final name = (await _mySettings())['timezone'] as String? ?? 'UTC';
      return (name: name, offset: await forkAccountOffset(name));
    } catch (e) {
      debugPrint('[BookOrbit] Stats: account zone failed: $e');
      return (name: null, offset: DateTime.now().timeZoneOffset);
    }
  }

  /// A book's sessions started between two times, as `/books/:id/sessions` has them.
  Future<List<Map<String, dynamic>>> _forkBookSessions(String bookId, DateTime from, DateTime to) async {
    _bookWindows.removeWhere((key, _) => !BookOrbitApiService._recent.containsKey(_key(key)));
    var hit = _bookWindows.entries
        .where(
          (e) =>
              e.value.book == bookId &&
              !e.value.from.isAfter(from) &&
              !e.value.to.isBefore(to) &&
              BookOrbitApiService._recent[_key(e.key)] != null &&
              DateTime.now().difference(BookOrbitApiService._recent[_key(e.key)]!.at) < const Duration(minutes: 1),
        )
        .firstOrNull;
    if (hit != null && (hit.value.from != from || hit.value.to != to)) {
      final cached = await BookOrbitApiService._recent[_key(hit.key)]!.value as List<Map<String, dynamic>>;
      // A full page may omit sessions in the narrower window.
      if (cached.length >= 100) hit = null;
    }
    final key =
        hit?.key ?? 'activity-day-book-$bookId-${from.toUtc().toIso8601String()}-${to.toUtc().toIso8601String()}';
    if (hit == null) _bookWindows[key] = (book: bookId, from: from, to: to);
    final window = _bookWindows[key]!;
    return _cached(key, const Duration(minutes: 1), () async {
      final res =
          await _boGet('/books/$bookId/sessions', {
                'page': 1,
                'pageSize': 100,
                'sortBy': 'startedAt',
                'sortDir': 'asc',
                'dateFrom': BookOrbitApiService._iso(window.from.subtract(const Duration(minutes: 1))),
                'dateTo': BookOrbitApiService._iso(window.to.add(const Duration(minutes: 1))),
              }, _statsWait)
              as Map<String, dynamic>;
      return (res['items'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();
    });
  }

  void _forkRememberSessionTimes(Map<String, dynamic> session) {
    final start = DateTime.tryParse('${session['startedAt'] ?? ''}');
    final end = DateTime.tryParse('${session['endedAt'] ?? ''}');
    if (start == null || end == null) return;
    BookOrbitApiService._recent[_key('activity-day-session-${session['id']}')] = (
      at: DateTime.now(),
      value: Future<Object?>.value([start, end]),
    );
  }

  /// One UTC week's sessions, as the server splits them, with each session's
  /// real kind for the books that might be read along. `complete` is false when
  /// a kind couldn't be read, so the week isn't worth keeping.
  Future<({List<Map<String, dynamic>> sessions, bool complete})> _forkWeekSessions(ForkIsoWeek week) async {
    final recent = forkWeekIsRecent(week, DateTime.now());
    final key = 'activity-day-week-${forkWeekKey(week)}';
    final read = await _cached(key, recent ? const Duration(minutes: 1) : const Duration(hours: 6), () async {
      final res =
          await _boGet('/user-statistics/session-timeline', {'year': week.year, 'week': week.week}, _statsWait)
              as Map<String, dynamic>;
      var sessions = (res['items'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();
      for (final session in sessions) _forkRememberSessionTimes({...session, 'id': session['sessionId'] ?? session['id']});
      var complete = true;
      final books = forkBooksToLookUp(sessions).toList();
      var next = 0;
      Future<void> worker() async {
        while (next < books.length) {
          final bookId = books[next++];
          final starts =
              sessions
                  .where((s) => '${s['bookId']}' == bookId)
                  .map((s) => DateTime.tryParse(s['startedAt'] as String? ?? ''))
                  .whereType<DateTime>()
                  .toList()
                ..sort();
          if (starts.isEmpty) continue;
          try {
            final detail = await _forkBookSessions(bookId, starts.first, starts.last);
            sessions = forkWithSessionDetail(sessions, detail);
          } catch (e) {
            if (!_forkStaysRefused(e)) complete = false;
            debugPrint('[BookOrbit] Stats: sessions of book $bookId failed: $e');
          }
        }
      }

      await Future.wait(List.generate(math.min(4, books.length), (_) => worker()));
      return (sessions: sessions, complete: complete);
    });
    // Not held for hours: the missing kinds may be there on the next load.
    if (!read.complete) BookOrbitApiService._recent.remove(_key(key));
    return read;
  }

  /// One of the account's days' sessions: it can touch two of the server's weeks.
  Future<Map<String, dynamic>> _forkActivityDay(String day) async {
    final offset = (await _forkAccountZone()).offset;
    final weeks = await Future.wait(forkWeeksOfDay(day, offset).map(_forkWeekSessions));
    return {'sessions': forkDaySessions(weeks.expand((w) => w.sessions), day, offset)};
  }

  Future<Map<String, dynamic>> _forkReadStatsStore() async {
    final raw = await ScopedPrefs.getString(_forkStatsStoreKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Only changed weeks need rereading; their old totals remain visible meanwhile.
  Future<void> _forkStatsSessionsChanged(Iterable<DateTime> times, {bool allWeeks = false}) async {
    if (allWeeks) {
      // Every day moved: every kept week is out of date.
      BookOrbitApiService._recent.removeWhere((k, _) => k.startsWith(_key('activity-day-')));
      await _forkUpdateStatsStore((store) {
        store['generation'] = ((store['generation'] as num?)?.toInt() ?? 0) + 1;
        store.remove('marks');
      });
      return;
    }
    final offset = (await _forkAccountZone()).offset;
    final dates = times.toList();
    if (dates.isEmpty) dates.add(DateTime.now());
    final days = <String>{};
    for (var i = 0; i < dates.length; i += 2) {
      final start = forkAccountTime(dates[i], offset);
      final end = forkAccountTime(dates[math.min(i + 1, dates.length - 1)], offset);
      for (
        var d = DateTime.utc(start.year, start.month, start.day);
        !d.isAfter(DateTime.utc(end.year, end.month, end.day));
        d = d.add(const Duration(days: 1))
      ) {
        days.add(forkDayKey(d));
      }
    }
    final weeks = {for (final day in days) ...forkWeeksOfDay(day, offset).map(forkWeekKey)};
    BookOrbitApiService._recent.removeWhere(
      (k, _) =>
          weeks.any((w) => k == _key('activity-day-week-$w')) ||
          days.any(
            (d) =>
                k == _key('activity-day-$d') ||
                k == _key('activity-day-history-$d'),
          ) ||
          // A read's quarter follows its finish, not the session's day, and a
          // read's timeline and its year's totals count every session in it.
          k.startsWith(_key('activity-day-quarter-')) ||
          k.startsWith(_key('activity-day-read-')) ||
          k.startsWith(_key('activity-day-year-')) ||
          k.startsWith(_key('activity-day-book-')),
    );
    await _forkUpdateStatsStore((store) {
      final marks = Map<String, dynamic>.from(store['marks'] as Map? ?? {});
      for (final week in weeks) {
        marks[week] = ((marks[week] as num?)?.toInt() ?? (store['generation'] as num?)?.toInt() ?? 0) + 1;
      }
      store['marks'] = marks;
    });
  }

  /// Listening and reading by day and time by book, from weeks of sessions. A
  /// long history fills in over a few loads, newest first, within the rate
  /// limit. Returns whether a read failed, so the result isn't kept for long.
  Future<({ForkWeeksMerged merged, bool failed})> _forkSplitDays(
    Iterable<String> days,
    Duration offset,
    String? zone,
  ) async {
    final store = await _forkReadStatsStore();
    final storeZone = 'v$_forkStatsStoreVersion:$zone@${offset.inMinutes}';
    final sameZone = store['zone'] == storeZone;
    final kept = sameZone ? (store['weeks'] as Map?)?.cast<String, dynamic>() ?? {} : <String, dynamic>{};
    final marks = Map<String, dynamic>.from(store['marks'] as Map? ?? {});
    int generation(ForkIsoWeek week) =>
        (marks[forkWeekKey(week)] as num?)?.toInt() ?? (store['generation'] as num?)?.toInt() ?? 0;

    final active = forkActiveWeeks(days, offset);
    bool outdated(ForkIsoWeek week) => (kept[forkWeekKey(week)] as Map?)?['g'] != generation(week);
    final fresh = <String, ForkWeekSplit>{};
    var failed = false;
    final pending = forkWeeksToLoad(active, outdated, DateTime.now()).toList();
    var next = 0;
    Future<void> worker1(ForkIsoWeek week) async {
      try {
        final read = await _forkWeekSessions(week);
        final split = ForkWeekSplit.fromSessions(read.sessions, offset, week);
        fresh[forkWeekKey(week)] = split;
        if (read.complete) {
          kept[forkWeekKey(week)] = {...split.toJson(), 'g': generation(week)};
        } else {
          failed = true;
        }
      } catch (e) {
        failed = true;
        debugPrint('[BookOrbit] Stats: week ${forkWeekKey(week)} failed: $e');
      }
    }

    Future<void> worker() async {
      // One refusal is likely an outage or a proxy's limit: asking for more only adds to it.
      while (!failed && next < pending.length) {
        await worker1(pending[next++]);
      }
    }

    // The newest week first on its own, so a refusal costs one request, then three at a time.
    if (pending.isNotEmpty) await worker1(pending[next++]);
    await Future.wait(List.generate(math.min(3, pending.length - next), (_) => worker()));
    // Keep marks raised during these reads, so stale reads are retried.
    await _forkUpdateStatsStore((latest) {
      latest['zone'] = storeZone;
      latest['weeks'] = kept;
    });
    final merged = forkMergeWeeks([
      for (final week in active)
        if (fresh[forkWeekKey(week)] case final split?)
          split
        else if (kept[forkWeekKey(week)] case final Map<String, dynamic> json)
          ForkWeekSplit.fromJson(json),
    ]);
    return (merged: merged, failed: failed);
  }

  /// The timeline has no authors, so the books the screen lists get theirs here.
  /// A book's authors, joined, kept six hours.
  Future<String> _forkAuthorOf(String id) => _cached('stats-author-$id', const Duration(hours: 6), () async {
    final detail = await _boGet('/books/$id') as Map<String, dynamic>;
    return (detail['authors'] as List<dynamic>? ?? const [])
        .map((a) => a is Map ? '${a['name'] ?? ''}' : '$a')
        .where((a) => a.isNotEmpty)
        .join(', ');
  });

  /// Fills in the authors of Recent sessions, which activity days leave out.
  /// A book whose author can't be read in time just goes without.
  Future<void> _forkAddSessionAuthors(List<Map<String, dynamic>> sessions) async {
    final ids = {
      for (final s in sessions)
        if ((s['displayAuthor'] as String? ?? '').isEmpty) '${s['libraryItemId']}',
    };
    final authors = <String, String>{};
    await Future.wait(
      ids.map((id) async {
        try {
          authors[id] = await _forkAuthorOf(id).timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('[BookOrbit] Recent sessions: author of book $id failed: $e');
        }
      }),
    );
    for (final s in sessions) {
      final author = authors['${s['libraryItemId']}'];
      if (author == null || author.isEmpty) continue;
      s['displayAuthor'] = author;
      (s['mediaMetadata'] as Map)['authorName'] = author;
    }
  }

  Future<void> _forkAddAuthors(Map<String, dynamic> items) async {
    await Future.wait(
      forkTopBookIds(items).map((id) async {
        try {
          final author = await _forkAuthorOf(id);
          ((items[id] as Map)['mediaMetadata'] as Map)['authorName'] = author;
        } catch (e) {
          debugPrint('[BookOrbit] Stats: author of book $id failed: $e');
        }
      }),
    );
  }

  /// The Stats screen's numbers. Only the days are required. BookOrbit's open
  /// routes don't keep listening and reading apart by day, so that split comes
  /// from weeks of sessions.
  Future<Map<String, dynamic>> _forkListeningStats() async {
    final rowsFuture = _forkDailyRows();
    final zoneFuture = _forkAccountZone();
    var failed = false;
    void noteFailure(String what, Object e) {
      debugPrint('[BookOrbit] Stats: $what failed: $e');
      if (!_forkStaysRefused(e)) failed = true;
    }

    Future<T?> optional<T>(String path, [Map<String, dynamic>? query]) async {
      try {
        return await _forkStatsRead(path, query) as T?;
      } catch (e) {
        noteFailure(path, e);
        return null;
      }
    }

    // The goal, and the streak as BookOrbit's own card counts it (any listening
    // or reading in the account's days, an empty today not breaking it). The
    // batch is open to any client, unlike the single widget routes.
    Future<({int? goalBooks, Map<String, int>? streak})> dashboard() async {
      int? goalBooks;
      Map<String, int>? streak;
      try {
        final res =
            await _boPost('/dashboard/widgets/batch', {
                  'widgets': ['reading-goal', 'reading-streak'],
                })
                as Map<String, dynamic>;
        for (final item in (res['items'] as List<dynamic>? ?? const []).whereType<Map>()) {
          final data = item['data'] as Map?;
          if (item['type'] == 'reading-goal') goalBooks = (data?['goalBooks'] as num?)?.toInt();
          if (item['type'] == 'reading-streak' && data != null) {
            final current = (data['currentStreak'] as num?)?.toInt();
            final longest = (data['longestStreak'] as num?)?.toInt();
            if (current != null && longest != null) streak = {'current': current, 'longest': longest};
          }
        }
      } catch (e) {
        noteFailure('reading goal', e);
      }
      return (goalBooks: goalBooks, streak: streak);
    }

    final batchFuture = (
      optional<List<dynamic>>('/user-statistics/peak-hours', {'days': 365}),
      optional<Map>('/user-statistics/reading-source-distribution', {'days': 365}),
      optional<List<dynamic>>('/user-statistics/completion-timeline', {'days': 1825}),
      optional<List<dynamic>>('/user-statistics/genre-reading-time', {'days': 365}),
      optional<List<dynamic>>('/user-statistics/reading-pace', {'days': 365}),
      optional<Map>('/user-statistics/completion-latency', {'days': 1825}),
      optional<Map>('/user-statistics/summary'),
      dashboard(),
    ).wait;
    final (rows, zone, batch) = await (rowsFuture, zoneFuture, batchFuture).wait;
    final (peakHours, sources, finished, genres, paceRows, latency, summary, board) = batch;
    final total = <String, num>{};
    for (final d in rows.whereType<Map>()) {
      final seconds = (d['readingSeconds'] as num?) ?? 0;
      if (d['day'] is String && seconds > 0) total[d['day'] as String] = seconds;
    }

    final pace = forkPaceMedians(paceRows);

    final split = await _forkSplitDays(total.keys, zone.offset, zone.name);
    if (split.failed) failed = true;
    await _forkAddAuthors(split.merged.items);

    // Short of something that may answer next time: ask again on the next load.
    if (failed) BookOrbitApiService._recent.remove(_key('listening-stats'));

    return {
      'totalTime': total.values.fold<num>(0, (sum, v) => sum + v),
      'items': split.merged.items,
      'days': total,
      'today': total[forkDayKey(forkAccountTime(DateTime.now(), zone.offset))] ?? 0,
      'recentSessions': const [],
      'bookOrbit': {
        if (zone.name != null) 'timezone': zone.name,
        'listenDays': split.merged.listen,
        'readDays': split.merged.read,
        'hours': forkHourRows(peakHours),
        'sources': [
          for (final s in (sources?['slices'] as List<dynamic>? ?? const []).whereType<Map>())
            if (((s['readingSeconds'] as num?) ?? 0) > 0) {'bucket': s['bucket'], 'time': s['readingSeconds']},
        ],
        'finishedMonths': [
          for (final m in (finished ?? const []).whereType<Map>())
            {'year': m['year'], 'month': m['month'], 'count': m['count'] ?? 0},
        ],
        'genres': [
          for (final g in (genres ?? const []).whereType<Map>())
            {'genre': g['genre'], 'time': g['readingSeconds'] ?? 0},
        ],
        'medianSession': pace.session,
        'medianListen': pace.listen,
        'medianRead': pace.read,
        'medianProgress': pace.progress,
        'medianDaysToFinish': latency?['medianDays'],
        'started': summary?['startedBooks'],
        'inProgress': summary?['inProgressBooks'],
        'completed': summary?['completedBooks'],
        'meanProgress': summary?['meanProgressPercent'],
        'goalBooks': board.goalBooks,
        if (board.streak != null) 'streak': board.streak,
      },
    };
  }

  Future<dynamic> _forkStatsRead(String path, [Map<String, dynamic>? query]) => _cached(
    'stats-route-$path-${jsonEncode(query)}',
    const Duration(minutes: 5),
    () => _boGet(path, query, _statsWait),
  );

  /// Year in Review. `peak-hours` only counts back from today, so a past
  /// year's split is the time since it began less the time since it ended.
  Future<Map<String, dynamic>> _forkYearStats(int year) async {
    final now = DateTime.now();
    if (year > now.year) return const {};
    int daysSince(int from) => (now.difference(DateTime(from)).inDays + 1).clamp(1, 3650);
    Future<ForkMediaSplit> since(int from) async =>
        forkHoursTotal(await _forkStatsRead('/user-statistics/peak-hours', {'days': daysSince(from)}) as List<dynamic>);

    final fromStart = await since(year);
    final ForkMediaSplit fromEnd = year < now.year ? await since(year + 1) : (listening: 0, reading: 0);
    var finished = 0;
    try {
      final months =
          await _forkStatsRead('/user-statistics/completion-timeline', {'days': math.max(1825, daysSince(year))})
              as List<dynamic>;
      for (final m in months.whereType<Map>()) {
        if (m['year'] == year) finished += ((m['count'] as num?) ?? 0).toInt();
      }
    } catch (e) {
      debugPrint('[BookOrbit] Finished books for $year failed: $e');
    }
    return forkYearStats(
      year: year,
      rows: await _forkDailyRows(),
      split: (
        listening: math.max<num>(0, fromStart.listening - fromEnd.listening),
        reading: math.max<num>(0, fromStart.reading - fromEnd.reading),
      ),
      finished: finished,
    );
  }

  /// The file and kind of one session, which the timeline leaves out. Changing
  /// a session's length logs it again against them.
  Future<({String? fileId, bool reading})?> _forkSessionDetail(String bookId, int id, int startedAtMs) async {
    final at = DateTime.fromMillisecondsSinceEpoch(startedAtMs);
    for (final row in await _forkBookSessions(bookId, at, at)) {
      if (row['id'] != id) continue;
      final kind = row['sessionType'] as String?;
      return (
        fileId: row['bookFileId'] == null ? null : '${row['bookFileId']}',
        reading: kind == null ? !forkIsListeningFormat(row['format'] as String?) : !forkIsListeningKind(kind),
      );
    }
    return null;
  }
}
