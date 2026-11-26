part of '../api_service.dart';

// Fork-owned: the BookOrbit request routes the Library's Requests views use
// beyond upstream's: tab and view counts, the filtered and sorted list with
// two-format requests as one row, requesters, taking back a request whose
// release was never picked, the pinned request language and the streamed release search behind the
// per-source pills. Hook: one `part` line in api_service.dart. See
// FORK_NOTES.md.

/// A streamed release search so far: the merged list and every source's
/// state. [done] once the last source answered.
typedef ForkReleaseProgress = ({BookRequestReleases releases, List<ForkReleaseSource> sources, bool done});

extension ForkBookRequestsApi on BookOrbitApiService {
  /// The totals on the Mine and All pills.
  Future<ForkRequestTotals?> forkRequestTotals() async {
    try {
      return forkRequestTotalsOf(await _boGet('/book-requests/summary'));
    } catch (e) {
      debugPrint('[BookOrbit] request summary: $e');
      return null;
    }
  }

  /// How many requests each view holds, everyone's with [all].
  Future<ForkRequestViewCounts?> forkRequestViewCounts({bool all = false, String q = '', int? requesterUserId}) async {
    final query = q.trim();
    try {
      final res = await _boGet(all ? '/admin/book-requests/view-counts' : '/book-requests/view-counts', {
        if (query.isNotEmpty) 'q': query.length > 200 ? query.substring(0, 200) : query,
        if (all && requesterUserId != null) 'requesterUserId': '$requesterUserId',
      });
      return ForkRequestViewCounts.fromJson(res);
    } catch (e) {
      debugPrint('[BookOrbit] request view counts (all=$all): $e');
      return null;
    }
  }

  /// One page of requests in [view], ordered by [sort] and narrowed to [q].
  /// A two-format request comes back as one entry led by its e-book, with
  /// the audiobook under `companion`.
  Future<({List<BookRequest> items, int total})?> forkRequestPage({
    bool all = false,
    int page = 1,
    int limit = 25,
    ForkRequestView view = ForkRequestView.everything,
    ForkRequestSort sort = ForkRequestSort.requested,
    String q = '',
    int? requesterUserId,
  }) async {
    final query = q.trim();
    try {
      final res =
          await _boGet(all ? '/admin/book-requests' : '/book-requests', {
                'page': '$page',
                'limit': '${limit.clamp(1, 100)}',
                'sortBy': sort.sortBy,
                'sortDir': sort.sortDir,
                'groupPairs': 'true',
                'view': ?view.server,
                if (query.isNotEmpty) 'q': query.length > 200 ? query.substring(0, 200) : query,
                if (all && requesterUserId != null) 'requesterUserId': '$requesterUserId',
              })
              as Map<String, dynamic>;
      return (
        items: [
          for (final r in (res['items'] as List<dynamic>? ?? const []).whereType<Map>())
            if (r['id'] is num) BookRequest(Map<String, dynamic>.from(r)),
        ],
        total: (res['total'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      debugPrint('[BookOrbit] request page (all=$all view=${view.name} page=$page): $e');
      return null;
    }
  }

  /// Everyone who asked for something, for the All list's filter.
  Future<List<ForkRequester>> forkRequesters() async {
    try {
      return forkRequestersOf(await _boGet('/admin/book-requests/requesters'));
    } catch (e) {
      debugPrint('[BookOrbit] requesters: $e');
      return const [];
    }
  }

  /// The language new requests start in, when the user pinned one.
  Future<String?> forkPinnedRequestLanguage() async {
    try {
      final res = await _boGet('/user-preferences/book-requests');
      final s = res is Map ? res['settings'] : null;
      final code = s is Map ? s['defaultLanguage'] : null;
      return code is String && code.isNotEmpty ? code : null;
    } catch (e) {
      debugPrint('[BookOrbit] request language pin: $e');
      return null;
    }
  }

  /// Pins [code] as the language new requests start in; null unpins.
  Future<bool> forkPinRequestLanguage(String? code) async {
    try {
      await _boPut('/user-preferences/book-requests', {
        'settings': {'defaultLanguage': code},
      });
      return true;
    } catch (e) {
      debugPrint('[BookOrbit] pin request language: $e');
      return false;
    }
  }

  /// Takes back a request made only to pick its release by hand, when no
  /// release was picked: cancelled (the server deletes only settled ones),
  /// then deleted by a manager or hidden by anyone else, so nothing is left
  /// in their list. [cancelled] false: the request still stands. [gone]
  /// false: cancelled, but still listed.
  Future<({bool cancelled, bool gone})> forkDropUnpickedRequest(int id) async {
    try {
      await _boPost('/book-requests/$id/cancel', const {});
    } catch (e) {
      debugPrint('[BookOrbit] drop unpicked request $id, cancel: $e');
      return (cancelled: false, gone: false);
    }
    Future<bool> step(String what, Future<void> Function() f) async {
      try {
        await f();
        return true;
      } catch (e) {
        debugPrint('[BookOrbit] drop unpicked request $id, $what: $e');
        return false;
      }
    }

    Future<bool> hide() => step('hide', () => _boPost('/book-requests/$id/dismiss', const {}));
    final gone = await _can('manage_book_requests')
        ? await step('delete', () => _boDelete('/admin/book-requests/$id')) || await hide()
        : await hide();
    return (cancelled: true, gone: gone);
  }

  /// Searches every source for request [id]'s releases, reporting as each
  /// source answers. Falls back to one answer at the end on a server
  /// without the streamed search. Cancelling closes the connection at once,
  /// not at the next event, so a new search never waits on the old one.
  Stream<ForkReleaseProgress> forkStreamReleases(
    int id, {
    bool refresh = false,
    ({String title, String author, String? isbn})? terms,
  }) {
    String? clip(String? v, int max) {
      final s = v?.trim() ?? '';
      if (s.isEmpty) return null;
      return s.length > max ? s.substring(0, max) : s;
    }

    var cancelled = false;
    StreamSubscription<String>? lines;
    final finished = Completer<void>();
    late final StreamController<ForkReleaseProgress> out;

    Future<void> run() async {
      final base = await _fulfilBase();
      await _ensureFreshAccessToken();
      if (cancelled) return;
      final request = http.Request('POST', _boUri('$base/$id/releases/stream'))
        ..headers.addAll({..._headers, 'Accept': 'text/event-stream'})
        ..body = jsonEncode({
          if (refresh) 'refresh': true,
          if (terms != null)
            'overrides': {
              'title': ?clip(terms.title, 500),
              if (clip(terms.author, 255) != null) 'authors': [clip(terms.author, 255)],
              'isbn': clip(terms.isbn, 20),
            },
        });
      final client = _httpClient ?? http.Client();
      try {
        final response = await client.send(request).timeout(const Duration(seconds: 30));
        if (cancelled) {
          await response.stream.listen(null).cancel();
          return;
        }
        if (response.statusCode == 404) {
          // Older servers: one answer once every source has.
          await response.stream.drain<void>();
          final res = await bookRequestReleases(id, refresh: refresh, terms: terms);
          final r = res.releases;
          if (r == null) throw BookOrbitAdminError(500, res.error, null);
          if (!cancelled) out.add((releases: r, sources: _forkSourcesOf(r), done: true));
          return;
        }
        if (response.statusCode != 200) {
          final e = _BoHttpError(response.statusCode, await response.stream.bytesToString());
          throw BookOrbitAdminError(e.status, e.serverMessage, e.serverCode);
        }
        final parser = ForkSseParser();
        void fail(Object e) {
          if (!finished.isCompleted) finished.completeError(e);
        }

        // Every tracker is asked in turn; a stream quiet this long has stalled.
        lines = response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(const Duration(minutes: 3))
            .listen(
              (line) {
                final event = parser.add(line);
                if (event == null || finished.isCompleted) return;
                final data = event.data;
                if (event.event == 'error') {
                  return fail(BookOrbitAdminError(500, data is Map ? '${data['message'] ?? ''}' : null, null));
                }
                if (data is! Map<String, dynamic>) return;
                if (event.event == 'progress' || event.event == 'result') {
                  final done = event.event == 'result';
                  out.add((
                    releases: BookRequestReleases.fromJson(data),
                    sources: forkReleaseSources(data),
                    done: done,
                  ));
                  if (done) finished.complete();
                }
              },
              onError: fail,
              // Closed before its result: the search did not finish.
              onDone: () => fail(BookOrbitAdminError(500, 'The search stopped before it finished', null)),
              cancelOnError: true,
            );
        await finished.future;
      } finally {
        await lines?.cancel();
        if (_httpClient == null) client.close();
      }
    }

    out = StreamController<ForkReleaseProgress>(
      onListen: () {
        run()
            .catchError((Object e, StackTrace st) {
              if (!cancelled) out.addError(e, st);
            })
            .whenComplete(() {
              if (!out.isClosed) out.close();
            });
      },
      onCancel: () {
        cancelled = true;
        if (!finished.isCompleted) finished.complete();
        return lines?.cancel();
      },
    );
    return out.stream;
  }

  /// Sources of a one-shot answer, which carries no ids or colours.
  List<ForkReleaseSource> _forkSourcesOf(BookRequestReleases r) => [
    for (var i = 0; i < r.indexers.length; i++)
      ForkReleaseSource(
        id: -1 - i,
        name: r.indexers[i].name,
        ok: r.indexers[i].ok,
        count: r.indexers[i].count,
        failure: r.indexers[i].failure,
      ),
  ];
}
