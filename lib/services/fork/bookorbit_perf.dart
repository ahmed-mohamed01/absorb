part of '../api_service.dart';

// Fork-owned: the request-level speedups for BookOrbit. The hooks in
// api_service.dart and bookorbit_api_service.dart are one line each:
// `_httpClient = _forkWatch(httpClient) ?? _forkSharedHttpClient`,
// `_boGet` -> `_forkGet`,
// `_shelfCards` -> `_forkShelfCards`, `_forkWarmItem` at the top of `_item`,
// and `_forkNarrationProgress` at the top of `_narrationProgress`.
// See FORK_NOTES.md and the perf report.

/// One connection pool for every ApiService the auth provider hands out, so
/// requests reuse TCP+TLS connections instead of opening one each. Null
/// keeps upstream's client per request.
final bool _forkShareHttpClient = true;
final http.Client? _forkSharedHttpClient = _forkShareHttpClient ? _forkWatchedClient() : null;

/// The shared client for fork code outside this library (book sharing's file
/// download), so it too reuses the pool.
http.Client forkSharedHttpClient() => _forkSharedHttpClient ?? http.Client();

/// A client handed in (tests, a caller's own), watched the same way.
http.Client? _forkWatch(http.Client? client) =>
    client == null || client is _ForkWatchingClient ? client : _ForkWatchingClient(client);

http.Client _forkWatchedClient() {
  final client = _ForkWatchingClient(newSharedHttpClient());
  ForkConnectionWarmer.client = client;
  return client;
}

/// The shared client, telling [ForkConnectionWarmer] where requests go and
/// dropping the warm responses on every write (before it, and again once it
/// has answered, in case a read started meanwhile), since they are shared
/// by every read until they expire. The joins on reads in flight stop too,
/// so a read after a write never takes an answer from before it; the reads
/// already running still answer their own callers.
class _ForkWatchingClient extends http.BaseClient {
  _ForkWatchingClient(this._inner);
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    ForkConnectionWarmer.noteRequest(request.url);
    if (request.method == 'GET' || request.method == 'HEAD') return _inner.send(request);
    _forkForgetReads();
    try {
      return await _inner.send(request);
    } finally {
      _forkForgetReads();
    }
  }

  @override
  void close() => _inner.close();
}

void _forkForgetReads() {
  _forkWarm.clear();
  _forkInFlight.clear();
  _forkJobPolls.clear();
}

/// Logs every BookOrbit GET with its time (`[BookOrbit] GET /path -> status
/// Nms bytes`) and where the sheet seed came from; flip on to measure.
final bool _forkTraceRequests = false;
bool get forkTraceRequests => _forkTraceRequests;

/// Identical GETs in flight at the same moment share one request (the sheet's
/// detail and the sync button's detail, six shelves asking for one scroller).
final InFlightJoin<String> _forkInFlight = InFlightJoin<String>();

/// A book whose manifest answered 404 (narrated EPUBs, plain ebooks) is not
/// asked for it again for half a minute, which covers one open and one Home
/// load. A detail that shows audio files drops the memo, so audio added to a
/// book is seen by the next `fresh` manifest read.
final MissMemo<String> _forkNoManifest = MissMemo<String>(const Duration(seconds: 30));
final RegExp _forkManifestPath = RegExp(r'/audiobooks/(\d+)/manifest$');
final RegExp _forkDetailPath = RegExp(r'/books/(\d+)$');

/// A read-aloud job polled by two watchers at once (the page's position sync
/// and upstream's File info panel) is asked for once: the other watcher takes
/// that answer, once, if it is under 4 s old. Both poll every 5 s or slower,
/// so neither ever gets an answer older than its own last one. Each answer
/// also goes to [ForkReadAloudJobs].
final Map<String, ({DateTime at, Future<dynamic> value})> _forkJobPolls = {};
final RegExp _forkJobPath = RegExp(r'/read-aloud-jobs/[^/]+$');
const _forkJobShareTtl = Duration(seconds: 4);

/// Scroller cards are fetched once per type at the server's maximum and cut
/// to each shelf's limit, under upstream's `personalized:` cache prefix so
/// every write that drops the shelves drops them too. The flag is a plain
/// final so the upstream body after the hook is not flagged as dead.
final bool _forkShelfCache = true;
const _forkShelfTtl = Duration(seconds: 20);
const _forkShelfMax = 50;

/// The last item map built for each book (card or full detail), so a detail
/// sheet can paint from it before its own request returns.
final BoundedMap<String, Map<String, dynamic>> _forkItems = BoundedMap(2000);

/// Responses `_forkWarmItem` started for `_item`, handed to every `_boGet`
/// of the same URL for 3 s, so the reads a book's sheet makes as it gets
/// ready and as it opens share one request. Every write clears them
/// ([_ForkWatchingClient]), so nothing read after a write is served from
/// before it.
final WarmResponses<String> _forkWarm = WarmResponses<String>(const Duration(seconds: 3));

/// A new `_item` reuses its book's warm responses younger than this (the
/// sheet getting ready, then opening) and asks again for older ones (a
/// reload once a read-aloud has finished).
const _forkWarmReuse = Duration(milliseconds: 1500);

/// Starts the requests a BookOrbit book's sheet makes, all at once, as soon
/// as the book is tapped: the sheet's own reads and its sync data then take
/// them instead of asking again one after another.
void forkWarmBookSheet(ApiService? api, String itemId) {
  if (api is! BookOrbitApiService) return;
  if (ApiService.isWatchlistItem(itemId) || ApiService.isBookDockItem(itemId)) return;
  api._forkWarmItem(itemId, withProgress: true);
}

void _forkRememberItem(Map<String, dynamic> item) {
  final id = '${item['id'] ?? ''}';
  if (id.isNotEmpty) _forkItems[id] = item;
}

/// The one slot a book with a single cover has it in, read off its
/// `coverVersion` (`face:faceStamp:otherStamp`, a missing slot stamped `-`),
/// else null (two covers, or a legacy version). BookOrbit answers a request
/// for the empty slot with the other one, so without this the same picture
/// was fetched and cached once per URL: square shelves, portrait shelves
/// and the detail page each asked for a different slot.
String? _forkOnlyCoverSlot(String? version) {
  // The stamps are ISO times, which hold colons too.
  if (version == null) return null;
  final String face;
  if (version.startsWith('audio:')) {
    face = 'audio';
  } else if (version.startsWith('ebook:')) {
    face = 'ebook';
  } else {
    return null;
  }
  final hasFace = !version.startsWith('$face:-:');
  final hasOther = !version.endsWith(':-');
  if (hasFace == hasOther) return null;
  return hasFace ? face : (face == 'audio' ? 'ebook' : 'audio');
}

/// Bumped by every cache clear, so work started before one can tell.
int _forkCacheGeneration = 0;

/// Run from `clearCaches` (sign-out, account switch) through
/// `_watchlistClearCaches`.
void _forkPerfClearCaches() {
  _forkCacheGeneration++;
  _forkInFlight.clear();
  ForkConnectionWarmer.forget();
  _forkDashboardClearCaches();
  _forkNoManifest.clear();
  _forkItems.clear();
  _forkWarm.clear();
  _forkJobPolls.clear();
  ForkCacheClears.run();
}

/// The ebook positions `_allProgress` reads one request per book (an
/// audiobook with its own ebook, a narrated EPUB), which land after it has
/// answered so the progress everything waits on isn't held up by them:
/// the books whose `ebookProgress` or `ebookLocation` changed, and whether
/// Continue Reading's extra cards changed.
final ValueNotifier<({Map<String, Map<String, dynamic>> ebook, bool cardsChanged})?> forkLateEbookProgress =
    ValueNotifier(null);

extension _ForkBookOrbitPerf on BookOrbitApiService {
  /// `/auth/me` for the permission check, shared with `_mySettings`'s read:
  /// a read up to 10 minutes old will do, as permissions are read once.
  Future<Map<String, dynamic>> _forkAccountMe() => _cached('auth-me', const Duration(minutes: 10),
      () async => await _boGet('/auth/me') as Map<String, dynamic>);

  /// `_addEbookPercents` behind `_allProgress`'s answer; it fills the same
  /// maps in, then [forkLateEbookProgress] gets the books whose ebook
  /// position it changed. Dropped when the caches were cleared meanwhile
  /// (sign-out, account switch), so one user's pages never reach another.
  void _forkAddEbookPercentsLater(Map<String, Map<String, dynamic>> byId, Map<String, Map<String, dynamic>> reading) {
    final generation = _forkCacheGeneration;
    final before = {...BookOrbitApiService._ebookReadCards.keys};
    final was = {for (final e in byId.entries) e.key: (e.value['ebookProgress'], e.value['ebookLocation'])};
    unawaited(_addEbookPercents(byId, reading).then((_) {
      if (generation != _forkCacheGeneration) return;
      final after = BookOrbitApiService._ebookReadCards.keys.toSet();
      final cardsChanged = before.length != after.length || !after.containsAll(before);
      final ebook = {
        for (final e in byId.entries)
          if (e.value['ebookProgress'] != null && (e.value['ebookProgress'], e.value['ebookLocation']) != was[e.key])
            e.key: {'ebookProgress': e.value['ebookProgress'], 'ebookLocation': ?e.value['ebookLocation']},
      };
      if (ebook.isEmpty && !cardsChanged) return;
      forkLateEbookProgress.value = (ebook: ebook, cardsChanged: cardsChanged);
    }).catchError((Object e) {
      debugPrint('[BookOrbit] Ebook positions failed: $e');
    }));
  }

  /// `_boGet`: a response `_forkWarmItem` started, else the joined
  /// request with the manifest-404 memo.
  Future<dynamic> _forkGet(String path, Map<String, dynamic>? query, Duration timeout) {
    if (!_inPasswordSession) {
      final warm = _forkWarm.take(_boUri(path, query).toString());
      if (warm != null) return warm;
    }
    return _forkGetRaw(path, query, timeout);
  }

  Future<dynamic> _forkGetRaw(String path, Map<String, dynamic>? query, Duration timeout) {
    final uri = _boUri(path, query);
    // A retry under password auth must use its own credentials and response.
    if (_inPasswordSession) return _authGet(uri, timeout: timeout).then(_decode);
    final key = uri.toString();
    final job = _forkJobPath.hasMatch(uri.path);
    if (job) {
      final shared = _forkJobPolls.remove(key);
      if (shared != null && DateTime.now().difference(shared.at) < _forkJobShareTtl) return shared.value;
    }
    final manifest = _forkManifestPath.hasMatch(uri.path);
    if (manifest && _forkNoManifest.contains(key)) {
      return Future.error(_BoHttpError(404, 'Book has no audiobook assets'));
    }
    final result = _forkInFlight.run(key, () async {
      final sw = _forkTraceRequests ? (Stopwatch()..start()) : null;
      try {
        // `_authGet` sends a native `/api/v1` URL straight to the base class.
        final r = await _authGet(uri, timeout: timeout);
        if (sw != null) debugPrint('[BookOrbit] GET $path -> ${r.statusCode} ${sw.elapsedMilliseconds}ms ${r.bodyBytes.length}B');
        final decoded = _decode(r);
        final detailOf = _forkDetailPath.firstMatch(uri.path)?.group(1);
        if (detailOf != null && decoded is Map<String, dynamic> && BookOrbitApiService._detailHasAudio(decoded)) {
          _forkNoManifest.remove(_boUri('/audiobooks/$detailOf/manifest').toString());
        }
        return decoded;
      } on _BoHttpError catch (e) {
        if (manifest && e.status == 404) _forkNoManifest.add(key);
        rethrow;
      }
    });
    if (!job) return result;
    _forkJobPolls[key] = (at: DateTime.now(), value: result);
    return result.then((decoded) {
      if (decoded is Map<String, dynamic>) ForkReadAloudJobs.add(decoded);
      return decoded;
    });
  }

  Future<List<Map<String, dynamic>>> _forkShelfCards(String type, int limit) async {
    final all = await _cached('personalized:scroller:$type', _forkShelfTtl, () async {
      final res = await _boGet('/dashboard/scrollers/$type', {'limit': _forkShelfMax}) as Map<String, dynamic>;
      return (res['books'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().toList();
    });
    return all.take(limit.clamp(1, _forkShelfMax)).toList();
  }

  /// Starts every request `_item` is about to make, together, so its serial
  /// awaits take responses already on their way. What the cached detail says
  /// the book has decides which; an unknown book asks for its manifest first.
  void _forkWarmItem(String bookId, {required bool withProgress}) {
    if (_inPasswordSession) return;
    _forkWarm.drop(bookId, olderThan: _forkWarmReuse);
    final k = _key(bookId);
    final known = BookOrbitApiService._details[k];
    final progress = withProgress &&
        (known == null || (BookOrbitMapper.item(detail: known)['media'] as Map)['ebookFile'] != null);
    final manifestAt = BookOrbitApiService._manifestAt[k];
    final manifestFresh =
        manifestAt != null && DateTime.now().difference(manifestAt) < BookOrbitApiService._manifestTtl;
    _forkPrefetch(bookId, '/books/$bookId');
    if (progress) _forkPrefetch(bookId, '/books/$bookId/progress');
    if (known == null) {
      // A 404 (no audiobook) skips the playback state.
      _forkPrefetch(bookId, '/audiobooks/$bookId/manifest').then<void>((_) {
        _forkPrefetch(bookId, '/audiobooks/$bookId/playback-state');
      }, onError: (Object _) {});
    } else if (BookOrbitApiService._detailHasAudio(known)) {
      if (!manifestFresh) _forkPrefetch(bookId, '/audiobooks/$bookId/manifest');
      _forkPrefetch(bookId, '/audiobooks/$bookId/playback-state');
    }
  }

  Future<Object?> _forkPrefetch(String bookId, String path) => _forkWarm.put(
      bookId, _boUri(path).toString(), () => _forkGetRaw(path, null, BookOrbitApiService._timeout));

  /// A narrated EPUB's shelf position from its detail (duration) and its file
  /// progress (position), instead of downloading the megabytes of media
  /// overlay timings `_narration` reads. Null when the overlay is already in
  /// memory, the detail has no duration, or there is no position, and the
  /// caller goes on as before.
  Future<Map<String, dynamic>?> _forkNarrationProgress(String id, Map<String, dynamic>? card) async {
    if (BookOrbitApiService._narrations[_key(id)] != null) return null;
    try {
      final media = BookOrbitMapper.item(detail: await _detail(id))['media'] as Map<String, dynamic>;
      final narration = media['narration'] as Map?;
      final fileId = int.tryParse('${narration?['fileId']}');
      final duration = (narration?['duration'] as num?)?.toDouble() ?? 0;
      if (fileId == null || duration <= 0) return null;
      final spot = await _narrationPosition(id, fileId);
      if (spot == null) return null;
      final finished = card?['isFinished'] == true;
      return {
        ...?card,
        'id': card?['id'] ?? 'bo-$id',
        'libraryItemId': id,
        'mediaItemId': id,
        'mediaItemType': 'book',
        'episodeId': null,
        'currentTime': spot.seconds,
        'duration': duration,
        'progress': finished ? 1.0 : (spot.seconds / duration).clamp(0.0, 1.0),
        'isFinished': finished,
        'lastUpdate': spot.updatedAt ?? card?['lastUpdate'] ?? 0,
      }..remove('positionUnknown');
    } catch (e) {
      debugPrint('[BookOrbit] cheap narration progress for $id: $e');
      return null;
    }
  }
}

extension ForkSeriesServerOrder on ApiService {
  /// Whether the server advertises contextual series units in cached app-info.
  bool get forkSeriesNeedsServerOrder {
    final api = this;
    if (api is! BookOrbitApiService) return false;
    final origin = ApiService._originOf(api._cleanBaseUrl) ?? api._cleanBaseUrl;
    return BookOrbitApiService._serverFeatures[origin]?.contains(
          'series-units',
        ) ??
        false;
  }
}

Map<String, dynamic> _forkSeriesOrderFields(
  Map<String, dynamic> card,
  int position,
) => {
  if (card.containsKey('seriesUnit')) ...{
    'forkOrder': position,
    'unit': card['seriesUnit'],
    'run': card['seriesVolumeIndex'],
  },
};

/// Whether [forkCachedBookOrbitItem] answers with the book's full detail, not
/// only a card that has no description.
bool forkHasCachedBookOrbitDetail(String itemId) => BookOrbitApiService._details.containsKey(itemId);

bool forkCachedBookOrbitDetailIsReadOnly(String? itemId) =>
    forkDetailIsReadOnly(BookOrbitApiService._details[itemId]);

// The local dispatcher uses a value that cannot be a server's HTTP status.
const forkFileDeleteReadOnlyStatus = 1000;
const _forkFileDeleteReadOnlyCode = 'LIBRARY_READ_ONLY';

extension _ForkFileDeleteRoute on BookOrbitApiService {
  Future<http.Response> _forkRouteFileDelete(
    String itemId,
    String fileId,
  ) async {
    try {
      return await _deleteFile(itemId, fileId);
    } on _BoHttpError catch (e) {
      if (e.status != 403 || e.serverCode != _forkFileDeleteReadOnlyCode)
        rethrow;
      return BookOrbitApiService._status(
        forkFileDeleteReadOnlyStatus,
        e.message,
      );
    }
  }
}

/// What a BookOrbit detail sheet can paint before its own request returns:
/// the book's full detail if it was fetched before (any Home card), else the
/// last card built for it, with the card's progress. Null on other servers.
Map<String, dynamic>? forkCachedBookOrbitItem(String itemId) {
  final card = _forkItems[itemId];
  final detail = BookOrbitApiService._details[itemId];
  if (_forkTraceRequests) {
    debugPrint('[BookOrbit] seed for $itemId: card=${card != null} detail=${detail != null} (${_forkItems.length} cards kept)');
  }
  if (detail == null) return card;
  try {
    final item = _forkWithFrame(
      BookOrbitMapper.item(detail: detail, manifest: BookOrbitApiService._manifests[itemId]),
      detail['coverAspectRatio'],
    );
    final progress = card?['userMediaProgress'];
    if (progress != null) item['userMediaProgress'] = progress;
    return item;
  } catch (_) {
    return card;
  }
}

/// Test seams for the seed caches (the maps are private to this library).
@visibleForTesting
String? forkPerfTestOnlyCoverSlot(String? version) => _forkOnlyCoverSlot(version);

@visibleForTesting
void forkPerfTestRemember(Map<String, dynamic> item) => _forkRememberItem(item);

@visibleForTesting
void forkPerfTestSeedDetail(String id, Map<String, dynamic>? detail) {
  if (detail == null) {
    BookOrbitApiService._details.remove(id);
  } else {
    BookOrbitApiService._details[id] = detail;
  }
}

@visibleForTesting
void forkPerfTestReset() {
  _forkPerfClearCaches();
  BookOrbitApiService.clearCaches();
}

/// Makes the cached answer for [key] [by] older, as if that time had passed.
@visibleForTesting
void forkPerfTestAge(String key, Duration by) {
  final hit = BookOrbitApiService._recent[key];
  if (hit != null) BookOrbitApiService._recent[key] = (at: hit.at.subtract(by), value: hit.value);
}

/// The cover version and library of books read from the library snapshot
/// (`library_snapshot.dart`), which a cover URL needs and which are otherwise
/// only learnt from a fetch. Offline after a cold start the URLs then match
/// the ones the cover cache holds. Never replaces what a fetch set.
extension ForkSnapshotCovers on BookOrbitApiService {
  void forkRememberCovers(Iterable<Map<dynamic, dynamic>> items) {
    for (final item in items) {
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      final k = _key(id);
      final bo = item['bookOrbit'];
      final cv = bo is Map ? bo['coverVersion'] : null;
      if (cv is String)
        BookOrbitApiService._coverVersions.putIfAbsent(k, () => cv);
      final lib = item['libraryId'];
      if (lib is String && lib.isNotEmpty) {
        BookOrbitApiService._bookLibrary.putIfAbsent(k, () => lib);
      }
    }
  }
}

/// BookOrbit Homes whose fetch lost a shelf to an error (`_personalized`
/// skips a failing shelf and returns the rest). The library snapshot doesn't
/// save such a Home over a whole one.
final forkPartialHomes = ForkPartialHomes();

/// BookOrbit Homes whose last whole fetch answered without an error, even
/// with no shelves (`_forkConfiguredShelves`). `getPersonalizedView` turns
/// any failure into no shelves, so only this tells a really empty Dashboard
/// from a failed one. Upstream's personalized path is not marked: its empty
/// answer still goes through `_forkConfirmEmptyHome`.
final forkConfirmedHomes = ForkConfirmedHomes();

/// Homes marked within [holdFor] of now, per library.
class ForkRecentHomes {
  ForkRecentHomes(this.holdFor);

  /// How long a mark holds.
  final Duration holdFor;

  final Map<String, DateTime> _at = {};

  /// Marks a whole-Home fetch of [libId]. A fetch of named shelves
  /// (`shelves=`, the progress refresh) says nothing about the whole Home.
  void mark(String libId, Map<String, String> query, {DateTime? now}) {
    if ((query['shelves'] ?? '').isNotEmpty) return;
    _at[libId] = now ?? DateTime.now();
  }

  /// Drops [libId]'s mark.
  void clear(String libId) => _at.remove(libId);

  /// Drops every mark (an account change).
  void clearAll() => _at.clear();

  /// Whether [libId] was marked within [holdFor].
  bool marked(String libId, {DateTime? now}) {
    final at = _at[libId];
    if (at == null) return false;
    if ((now ?? DateTime.now()).difference(at) <= holdFor) return true;
    _at.remove(libId);
    return false;
  }
}

class ForkPartialHomes extends ForkRecentHomes {
  /// A partial answer stays in the request cache for 20 s, so a Home read
  /// again within [window] may be the same partial list.
  static const window = Duration(seconds: 25);

  ForkPartialHomes() : super(window);

  bool isPartial(String libId, {DateTime? now}) => marked(libId, now: now);
}

class ForkConfirmedHomes extends ForkRecentHomes {
  /// Longer than the request cache's 20 s, which serves the same answer
  /// again unmarked, and than the provider's work between the fetch and its
  /// save. A failed batch clears the mark, so it never outlives a failure.
  static const window = Duration(seconds: 60);

  ForkConfirmedHomes() : super(window);

  bool isConfirmed(String libId, {DateTime? now}) => marked(libId, now: now);
}
