// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
part of '../library_provider.dart';

// Fork-owned: Home's shelves and the Library tab's items and series kept on
// disk (`ForkLibrarySnapshot`), so a cold start shows the last shelves at
// once and offline browses the whole library, not just the downloads. The
// hooks are listed in FORK_NOTES.md.

/// The Home whose shelves came from disk and have not been fetched again
/// this session. While set the header cloud is not green.
String? _forkStaleHome;

/// The Home shelves read early in a fresh account load
/// (`_forkReadShelvesEarly`), for `_forkRestoreShelves`.
Future<({int generation, String homeId, SnapshotData snap})?>? _forkEarlyHome;

/// The account each load saves for (`ForkScopeGuard`): an old account's
/// fetch landing after a switch moved the scope must not be saved under the
/// new one.
final _forkScope = ForkScopeGuard();

/// Home's last good shelves (without the downloads shelf), so a failed
/// fetch puts them straight back instead of an empty Home. One Home's
/// shelves: small, and replaced by every save.
({String homeId, List<dynamic> shelves})? _forkLastShelves;

/// When the staleness probe last ran, per account and library.
final Map<String, DateTime> _forkProbedAt = {};

/// Library snapshots being fetched, per account and library.
final Set<String> _forkRefreshing = {};

extension ForkLibrarySnapshotAccess on LibraryProvider {
  /// The snapshot is BookOrbit's alone, on phones: Audiobookshelf, desktop
  /// and web behave exactly as upstream (AGENTS.md section 2).
  bool get forkSnapshotOn =>
      !AppPlatform.lacksPhonePlugins && (_auth?.isBookOrbit ?? false);

  /// True while Home shows shelves read from disk that the server has not
  /// confirmed yet.
  bool get forkShelvesStale =>
      !isOffline &&
      forkSnapshotOn &&
      _forkStaleHome != null &&
      _forkStaleHome == _homeLibId;

  /// Checks the selected library's saved lists against the server (at most
  /// every ten minutes). Home's fetch does this too, but a Dashboard Home
  /// isn't fetched again when the Library tab switches library.
  void forkRefreshSnapshot() {
    if (!forkSnapshotOn || isOffline) return;
    final api = _api;
    final libraryId = _selectedLibraryId;
    final scope = ForkLibrarySnapshot.currentScope;
    if (api == null || libraryId == null) return;
    if (!_forkScope.allows(scope, _accountLoadGeneration)) return;
    unawaited(_forkRefreshLibrary(api, scope, libraryId));
  }

  /// A book's details as Cache Library for offline viewing saved them, for
  /// its sheet offline or when the server can't be reached; null when none
  /// were saved. Its cover version is registered, so the sheet asks for the
  /// cover the cache holds.
  Future<Map<String, dynamic>?> forkSavedDetail(String itemId) async {
    if (!forkSnapshotOn) return null;
    final scope = ForkLibrarySnapshot.currentScope;
    final item = await ForkOfflineLibraryCache.instance.read(scope, itemId);
    if (item == null || ForkLibrarySnapshot.currentScope != scope) return null;
    _forkRegisterCovers([item]);
    return item;
  }

  /// A book's sheet fetched its detail online: Cache Library for offline
  /// viewing keeps it too, when on for this account
  /// (`ForkOfflineLibraryCache.offerDetail`). Nothing is fetched. BookOrbit
  /// phones only; watchlist and Book Dock items are no books it saves.
  /// [api] is the service the sheet fetched with: one that is no longer the
  /// signed-in account's (an answer landing after an account switch) saves
  /// nothing, nor does a scope this account load isn't for.
  void forkOfferSavedDetail(ApiService api, Map<String, dynamic> item) {
    final id = item['id'];
    if (!forkSnapshotOn || id is! String || !identical(api, _api)) return;
    if (ApiService.isWatchlistItem(id) || ApiService.isBookDockItem(id)) return;
    final scope = ForkLibrarySnapshot.currentScope;
    if (!_forkScope.allows(scope, _accountLoadGeneration)) return;
    unawaited(ForkOfflineLibraryCache.instance.offerDetail(scope, item));
  }

  /// Cache Library for offline viewing was turned on: start shortly, not at
  /// the next Home load.
  void forkStartOfflineCache() =>
      _forkScheduleOfflineCache(after: const Duration(seconds: 2));

  /// Arms Cache Library for offline viewing for this account load
  /// (`ForkOfflineLibraryCache.schedule`, which waits for the app to be idle
  /// and does nothing while the setting is off). Its book lists are the
  /// library snapshot's, refreshed first when stale.
  void _forkScheduleOfflineCache({
    Duration after = ForkOfflineLibraryCache.idleDelay,
  }) {
    final api = _api;
    if (!forkSnapshotOn || isOffline || api is! BookOrbitApiService) return;
    final scope = ForkLibrarySnapshot.currentScope;
    final generation = _accountLoadGeneration;
    ForkOfflineLibraryCache.instance.schedule(
      ForkOfflineCacheHost(
        scope: scope,
        api: api,
        isCurrent: () =>
            generation == _accountLoadGeneration &&
            ForkLibrarySnapshot.currentScope == scope &&
            !isOffline &&
            forkSnapshotOn,
        libraryIds: () => [
          for (final l in _libraries)
            if (l is Map &&
                l['id'] is String &&
                l['id'] != BookOrbitApiService.dashboardLibraryId &&
                !ForkLibraryFlow.isVirtualLibrary(l['id'] as String) &&
                !isPodcastLibraryId(l['id'] as String))
              l['id'] as String,
        ],
        listOf: (libraryId) async {
          await _forkRefreshLibrary(api, scope, libraryId);
          return (await ForkLibrarySnapshot.read(scope, 'items', libraryId))
              ?.data;
        },
      ),
      after: after,
    );
  }

  /// The selected library's items as last saved, for the offline Library
  /// tab. Read from disk each time; null when none were saved.
  Future<List<Map<String, dynamic>>?> forkCachedItems() =>
      _forkCachedList('items', _selectedLibraryId);

  /// The selected library's series as last saved.
  Future<List<Map<String, dynamic>>?> forkCachedSeries() =>
      _forkCachedList('series', _selectedLibraryId);

  Future<List<Map<String, dynamic>>?> _forkCachedList(
    String kind,
    String? libraryId,
  ) async {
    if (!forkSnapshotOn ||
        libraryId == null ||
        ForkLibraryFlow.isVirtualLibrary(libraryId)) {
      return null;
    }
    final snap = await ForkLibrarySnapshot.read(
      ForkLibrarySnapshot.currentScope,
      kind,
      libraryId,
    );
    if (snap == null) return null;
    _forkRegisterCovers(snap.data);
    return snap.data.whereType<Map<String, dynamic>>().toList();
  }

  /// Cover URLs carry the item's `updatedAt`, which is otherwise only known
  /// after a fetch. Without it a cold start offline asks for other URLs than
  /// the ones the cover cache holds and every cover misses. Saved values
  /// never replace newer ones.
  void _forkRegisterCovers(Iterable<dynamic> entries) {
    final api = _api;
    if (api is BookOrbitApiService) {
      api.forkRememberCovers(_forkBooksIn(entries));
    }
    _forkRegisterTimes(entries);
  }

  /// Every book map in [entries], shelves' entities and series' books too.
  Iterable<Map<dynamic, dynamic>> _forkBooksIn(
    Iterable<dynamic> entries,
  ) sync* {
    for (final e in entries) {
      if (e is! Map) continue;
      for (final key in const ['entities', 'books']) {
        final nested = e[key];
        if (nested is List) yield* _forkBooksIn(nested);
      }
      if (e['media'] is Map) yield e;
    }
  }

  void _forkRegisterTimes(Iterable<dynamic> entries) {
    for (final e in entries) {
      if (e is! Map) continue;
      for (final key in const ['entities', 'books']) {
        final nested = e[key];
        if (nested is List) _forkRegisterTimes(nested);
      }
      final id = e['id'];
      if (id is! String || id.isEmpty || e['media'] is! Map) continue;
      // A book already known this session keeps what the fetch said.
      if (_itemUpdatedAt.containsKey(id)) continue;
      final ts = e['updatedAt'];
      if (ts is num) _itemUpdatedAt[id] = ts.toInt();
      final coverPath = (e['media'] as Map)['coverPath'];
      if (coverPath is String && coverPath.isNotEmpty) {
        _itemsWithoutCover.remove(id);
      } else if (e['media'] is Map &&
          (e['media'] as Map).containsKey('coverPath')) {
        _itemsWithoutCover.add(id);
      }
    }
  }
}

const _forkPlainPercentsKey = 'fork_plain_percents';

/// The account load whose offline start put the saved ebook places and
/// percents back into the map (`_forkOverlayPlainPercents`).
int? _forkSavedCopyGeneration;

/// The account load whose `_refreshProgress` put the server's progress list
/// into the map (`_forkProgressApplied`).
int? _forkServerListGeneration;

/// The saved percents shown on the cards at an online start until the
/// server's list is in (`forkProvisionalPercent`), with the account load
/// that read them: a read landing after a switch is not the new account's.
/// BookOrbit's signed-in user carries no progress, so without them the
/// shelves read from disk showed every percent at 0 for seconds.
({int generation, Map<String, ForkProvisionalPercent> table})? _forkProvisional;

extension _ForkLibrarySnapshot on LibraryProvider {
  /// Upstream's save is held while the map may hold less than was saved
  /// (`forkHoldSpotsSave`): until this account load has the server's
  /// progress list or the saved copy. Once lifted it stays lifted for the
  /// load: a token refresh changes nothing, and a reset later is saved.
  /// Audiobookshelf is never held.
  bool get _forkHoldSpotsSave => forkHoldSpotsSave(
    bookOrbit: _auth?.isBookOrbit ?? false,
    savedCopyLoaded: _forkSavedCopyGeneration == _accountLoadGeneration,
    serverListApplied: _forkServerListGeneration == _accountLoadGeneration,
  );

  /// Hooked in `_refreshProgress` once the server's list is in the map: the
  /// provider's own read, not the Home widget's or a cached one on another
  /// service instance.
  void _forkProgressApplied() {
    _forkServerListGeneration = _accountLoadGeneration;
    // The server's list is the truth now; the saved percents are not shown
    // again this load.
    _forkProvisional = null;
  }

  /// Hooked in `getProgress` and `getEbookProgress` for a book the map has
  /// no entry for: its saved percent until this load's map is filled, else
  /// 0 as upstream. Read only, never written into the map.
  double _forkProvisionalProgress(String itemId, {bool ebook = false}) {
    final provisional = _forkProvisional;
    if (provisional == null ||
        provisional.generation != _accountLoadGeneration) {
      return 0;
    }
    return forkProvisionalPercent(
          provisional.table,
          itemId,
          reset: _resetItems,
          applied:
              _forkServerListGeneration == _accountLoadGeneration ||
              _forkSavedCopyGeneration == _accountLoadGeneration,
          ebook: ebook,
        ) ??
        0;
  }

  /// The saved ebook places and plain percents, for `_forkProvisional`. A
  /// file that can't be read is left out.
  Future<Map<String, ForkProvisionalPercent>> _forkReadProvisional() async {
    Future<Object?> read(String key) async {
      try {
        final raw = await ScopedPrefs.getString(key);
        return raw == null || raw.isEmpty ? null : jsonDecode(raw);
      } catch (e) {
        debugPrint('[Progress] saved percents unreadable: $e');
        return null;
      }
    }

    final saved = await (
      read(_CoreMixin._ebookSpotsKey),
      read(_forkPlainPercentsKey),
    ).wait;
    return forkProvisionalTable(saved.$1, saved.$2);
  }

  /// Keeps the percents BookOrbit gives without a position (a book read
  /// only as an ebook) beside upstream's saved ebook places, which leave
  /// them out. Online only: offline the map holds what was restored.
  /// Also held while the save is (an account switch during upstream's
  /// write left the new account's empty map) and while percents put back at
  /// an offline start are still in the map (they are not saved, so the file
  /// would be written nearly empty until `_refreshProgress` replaces them).
  Future<void> _forkSavePlainPercents() async {
    if (!forkSnapshotOn || isOffline) return;
    if (_forkHoldSpotsSave || forkHasOverlaid(_progressMap)) return;
    await ScopedPrefs.setString(
      _forkPlainPercentsKey,
      jsonEncode(forkPlainPercents(_progressMap)),
    );
  }

  /// An offline start: those percents for books the phone knows nothing
  /// newer of. True when any was added. The map then holds what was saved
  /// (even when that is nothing), so the load's saves are no longer held:
  /// resetting the only restored book saves the empty map, and the old
  /// place stays gone on the next offline start.
  Future<bool> _forkOverlayPlainPercents() async {
    final generation = _accountLoadGeneration;
    try {
      return await _forkOverlayPlainPercentsRead();
    } finally {
      _forkSavedCopyGeneration = generation;
      // The map holds the saved copy now: the cards read it from there.
      if (generation == _accountLoadGeneration) _forkProvisional = null;
    }
  }

  Future<bool> _forkOverlayPlainPercentsRead() async {
    if (!forkSnapshotOn) return false;
    final raw = await ScopedPrefs.getString(_forkPlainPercentsKey);
    if (raw == null || raw.isEmpty) return false;
    try {
      final saved = jsonDecode(raw);
      if (saved is! Map<String, dynamic>) return false;
      return forkOverlayPlainPercents(
        _progressMap,
        saved,
        _resetItems,
        skip: await _forkPendingEbookIds(),
      );
    } catch (e) {
      debugPrint('[Progress] saved plain percents unreadable: $e');
      return false;
    }
  }

  /// Books with an ebook place queued offline: `_overlayPendingEbookProgress`
  /// puts that place in after the plain percents, and a percent left beside
  /// it would hide it. A failed read skips nothing.
  Future<Set<String>> _forkPendingEbookIds() async {
    try {
      return (await ProgressSyncService().getPendingEbookProgress()).keys
          .toSet();
    } catch (e) {
      debugPrint('[Progress] queued ebook places unreadable: $e');
      return const {};
    }
  }

  /// Hooked at the top of a fresh account load: starts reading the Home
  /// shelves saved last, while the rest of the account loads, and shows them
  /// as soon as the libraries say which Home it is (a cold start's shimmer
  /// otherwise lasted until the restore chain got to them, seconds on a slow
  /// phone).
  void _forkReadShelvesEarly() {
    // Another account (or none): the offline cache's run stops.
    ForkOfflineLibraryCache.instance.cancel();
    // Desktop and web keep upstream's behaviour: no snapshot at all.
    _forkStaleHome = null;
    _forkProvisional = null;
    if (!forkSnapshotOn) return;
    _forkScope.record(ForkLibrarySnapshot.currentScope, _accountLoadGeneration);
    unawaited(ForkLibrarySnapshot.pruneRemovedAccounts());
    _forkLastShelves = null;
    // Upstream keeps the shelves per library across an account switch (only
    // the Dashboard's are dropped). Offline those would be shown as this
    // account's Home, so they go with the account.
    _sectionsByLibrary.clear();
    _sectionsFetchedAt.clear();
    final generation = _accountLoadGeneration;
    final scope = ForkLibrarySnapshot.currentScope;
    // The widget strip's saved payload and the saved percents are read with
    // the shelves and land first, so all show in the same frame.
    _forkEarlyHome =
        (
          ForkLibrarySnapshot.readLastHome(scope),
          ForkSavedWidgets.readEarly(scope),
          _forkReadProvisional(),
        ).wait.then((both) {
          if (generation == _accountLoadGeneration &&
              _forkServerListGeneration != generation &&
              _forkSavedCopyGeneration != generation) {
            _forkProvisional = (generation: generation, table: both.$3);
          }
          final r = both.$1;
          if (r == null || generation != _accountLoadGeneration) return null;
          final early = (
            generation: generation,
            homeId: r.homeId,
            snap: r.snap,
          );
          // Libraries known already (a quick fetch): show them now.
          scheduleMicrotask(() {
            if (_libraries.isNotEmpty) unawaited(_forkRestoreShelves());
          });
          return early;
        });
  }

  /// True while Home shows no shelves but, at most, the downloads shelf.
  bool get _forkNoShelves => _personalizedSections.every(
    (s) => s is Map && s['id'] == 'downloaded-books',
  );

  /// The last saved shelves for this Home, when it shows none: on a cold
  /// start before anything is fetched (hooked on both exits of
  /// `_restoreCachedLibraries`), and after a Home fetch that failed.
  Future<void> _forkRestoreShelves() async {
    if (!forkSnapshotOn || !_forkNoShelves) return;
    final homeId = _homeLibId;
    if (homeId == null) return;
    final generation = _accountLoadGeneration;
    final early = await _forkEarlyHome;
    final snap =
        early != null &&
            early.generation == generation &&
            early.homeId == homeId
        ? early.snap
        : await ForkLibrarySnapshot.read(
            ForkLibrarySnapshot.currentScope,
            'home',
            homeId,
            inline: true,
          );
    // The early read is used once; it isn't kept for the session.
    if (early != null) _forkEarlyHome = null;
    if (snap == null || snap.data.isEmpty) return;
    if (generation != _accountLoadGeneration ||
        !_forkNoShelves ||
        _homeLibId != homeId ||
        // A fetch that answered empty landed meanwhile (`_forkSaveShelves`).
        _forkLastShelves?.homeId == homeId) {
      return;
    }
    _personalizedSections = List<dynamic>.from(snap.data);
    _forkLastShelves = (homeId: homeId, shelves: snap.data);
    _forkRegisterCovers(snap.data);
    _injectDownloadedSection();
    _sectionsByLibrary[homeId] = _personalizedSections;
    _forkStaleHome = homeId;
    _errorMessage = null;
    _isLoading = false;
    debugPrint(
      '[Snapshot] Home $homeId: ${snap.data.length} shelves from '
      '${snap.savedAt.toIso8601String()}${identical(snap, early?.snap) ? ' (read early)' : ''}',
    );
    notifyListeners();
  }

  /// After Home's shelves were fetched: save them, and check whether the
  /// Library tab's saved list is out of date.
  void _forkSaveShelves(String homeId) {
    if (!forkSnapshotOn) return;
    final scope = ForkLibrarySnapshot.currentScope;
    if (!_forkScope.allows(scope, _accountLoadGeneration)) return;
    // Home has loaded: the offline cache may start once the app is idle.
    _forkScheduleOfflineCache();
    // A BookOrbit Home that lost a shelf to an error is shown as fetched
    // but not saved over the whole one.
    final partial = forkPartialHomes.isPartial(homeId);
    final shelves = _personalizedSections
        .where((s) => s is Map && s['id'] != 'downloaded-books')
        .map((s) => ForkLibrarySnapshot.strip(s, keep: const {'chapters'}))
        .toList();
    if (shelves.isEmpty && !partial && forkConfirmedHomes.isConfirmed(homeId)) {
      // The server answered with no shelves (a Dashboard whose configured
      // shelves are all empty): a real empty Home, saved as such, with the
      // normal cooldown and no grey cloud.
      debugPrint('[Snapshot] Home $homeId answered empty');
      _forkLastShelves = (homeId: homeId, shelves: const []);
      if (_forkStaleHome == homeId) _forkStaleHome = null;
      unawaited(ForkLibrarySnapshot.write(scope, 'home', homeId, const []));
      final api = _api;
      final libraryId = _selectedLibraryId;
      if (api != null && libraryId != null) {
        unawaited(_forkRefreshLibrary(api, scope, libraryId));
      }
      return;
    }
    if (shelves.isEmpty) {
      // `getPersonalizedView` answers null for any failure (a timeout, a
      // 5xx), which upstream shows as an empty Home, and upstream's own
      // personalized path has no success signal. Keep the saved copy on
      // disk and put the last good shelves back, marked unconfirmed, and
      // let the next load try again instead of waiting out the cooldown.
      _sectionsFetchedAt.remove(homeId);
      final last = _forkLastShelves;
      if (last != null && last.homeId == homeId) {
        _personalizedSections = List<dynamic>.from(last.shelves);
        _injectDownloadedSection();
        _sectionsByLibrary[homeId] = _personalizedSections;
        _forkStaleHome = homeId;
        unawaited(_forkConfirmEmptyHome(homeId));
      } else {
        unawaited(_forkConfirmEmptyHome(homeId, after: _forkRestoreShelves()));
      }
      return;
    }
    if (!partial) {
      _forkLastShelves = (
        homeId: homeId,
        shelves: _personalizedSections
            .where((s) => s is Map && s['id'] != 'downloaded-books')
            .toList(),
      );
    }
    if (_forkStaleHome == homeId) _forkStaleHome = null;
    if (!partial) {
      unawaited(ForkLibrarySnapshot.write(scope, 'home', homeId, shelves));
    }
    final api = _api;
    final libraryId = _selectedLibraryId;
    if (api != null && libraryId != null) {
      unawaited(_forkRefreshLibrary(api, scope, libraryId));
    }
  }

  /// An empty Home whose libraries really hold no items (emptied on the
  /// server) is shown empty and saved, as upstream shows it, instead of
  /// the last shelves under a grey cloud and a refetch on every visit.
  Future<void> _forkConfirmEmptyHome(
    String homeId, {
    Future<void>? after,
  }) async {
    // The saved shelves being put back first, so their answer can't land
    // after this one and show them again.
    if (after != null) await after;
    final api = _api;
    if (api == null) return;
    final scope = ForkLibrarySnapshot.currentScope;
    final generation = _accountLoadGeneration;
    final ids = homeId == BookOrbitApiService.dashboardLibraryId
        ? [
            for (final l in _libraries)
              if (l is Map &&
                  l['id'] is String &&
                  !ForkLibraryFlow.isVirtualLibrary(l['id'] as String))
                l['id'] as String,
          ]
        : [homeId];
    List<Map<String, dynamic>?> answers;
    try {
      answers = await Future.wait([
        for (final id in ids) api.getLibraryItems(id, limit: 1),
      ]);
    } catch (_) {
      return;
    }
    if (!forkHomeIsEmpty(answers) ||
        generation != _accountLoadGeneration ||
        ForkLibrarySnapshot.currentScope != scope ||
        isOffline ||
        _homeLibId != homeId ||
        // A fetch that landed meanwhile showed real shelves.
        (_forkStaleHome != homeId && !_forkNoShelves)) {
      return;
    }
    debugPrint('[Snapshot] Home $homeId is empty on the server');
    _forkLastShelves = (homeId: homeId, shelves: const []);
    _forkStaleHome = null;
    _personalizedSections = [];
    _injectDownloadedSection();
    _sectionsByLibrary[homeId] = _personalizedSections;
    _sectionsFetchedAt[homeId] = DateTime.now();
    unawaited(ForkLibrarySnapshot.write(scope, 'home', homeId, const []));
    notifyListeners();
  }

  /// Offline: Home's last shelves instead of the downloads alone, with the
  /// downloads shelf added as it is online. False when there are none in
  /// memory yet (they are then read from disk and shown when they arrive).
  bool _forkOfflineShelves() {
    if (!forkSnapshotOn) return false;
    final homeId = _homeLibId;
    if (homeId == null) return false;
    // Only the downloads shelf (a failed fetch leaves that) is no shelves.
    final kept = (_sectionsByLibrary[homeId] ?? const [])
        .where((s) => s is Map && s['id'] != 'downloaded-books')
        .toList();
    if (kept.isEmpty) {
      unawaited(_forkOfflineShelvesFromDisk(homeId));
      return false;
    }
    _personalizedSections = kept;
    // Signing out drops BookOrbit's cover versions; put them back.
    _forkRegisterCovers(_personalizedSections);
    _injectDownloadedSection();
    _forkOfflineContinue();
    _errorMessage = null;
    _isLoading = false;
    return true;
  }

  /// Offline, play happens here: Continue shelves follow this phone's
  /// progress, not the server's last answer (`forkOfflineContinue`).
  void _forkOfflineContinue() {
    _personalizedSections = forkOfflineContinue(
      _personalizedSections,
      finished: (id) =>
          _resetItems.contains(id) ||
          _progressMap[id]?['isFinished'] == true ||
          getProgress(id) >= 0.999,
      // Audio progress, as upstream's offline Continue Listening reads it.
      progress: (id) => _resetItems.contains(id)
          ? 0
          : _localProgressOverrides[id] ??
                (_progressMap[id]?['progress'] as num?)?.toDouble() ??
                0,
    );
  }

  Future<void> _forkOfflineShelvesFromDisk(String homeId) async {
    final generation = _accountLoadGeneration;
    final snap = await ForkLibrarySnapshot.read(
      ForkLibrarySnapshot.currentScope,
      'home',
      homeId,
      inline: true,
    );
    if (snap == null || snap.data.isEmpty) return;
    if (generation != _accountLoadGeneration ||
        !isOffline ||
        _homeLibId != homeId ||
        (_sectionsByLibrary[homeId] ?? const []).any(
          (s) => s is Map && s['id'] != 'downloaded-books',
        )) {
      return;
    }
    _sectionsByLibrary[homeId] = List<dynamic>.from(snap.data);
    _forkStaleHome = homeId;
    _buildOfflineSections();
    notifyListeners();
  }

  /// Fetches the library's items and series again when the saved copy is
  /// missing, older than a day, or the server's item count moved. The count
  /// comes from a one-item request at most every ten minutes. Pages are
  /// stripped as they arrive and only the file keeps them.
  Future<void> _forkRefreshLibrary(
    ApiService api,
    String scope,
    String libraryId,
  ) async {
    if (!forkSnapshotOn ||
        ForkLibraryFlow.isVirtualLibrary(libraryId) ||
        isPodcastLibraryId(libraryId)) {
      return;
    }
    final key = '$scope#$libraryId';
    if (_forkRefreshing.contains(key)) return;
    final probed = _forkProbedAt[key];
    final now = DateTime.now();
    if (probed != null &&
        now.difference(probed) < ForkLibrarySnapshot.probeEvery) {
      return;
    }
    _forkRefreshing.add(key);
    _forkProbedAt[key] = now;
    final generation = _accountLoadGeneration;
    // Set once the saved lists are known good; a failure or an abort leaves
    // the next Home load free to try again instead of waiting the window out.
    var checked = false;
    bool current() =>
        generation == _accountLoadGeneration &&
        ForkLibrarySnapshot.currentScope == scope &&
        !isOffline;
    try {
      final header = await ForkLibrarySnapshot.readHeader(
        scope,
        'items',
        libraryId,
      );
      final seriesHeader = await ForkLibrarySnapshot.readHeader(
        scope,
        'series',
        libraryId,
      );
      final probe = await api.getLibraryItems(libraryId, limit: 1);
      if (probe == null || !current()) return;
      final total = (probe['total'] as num?)?.toInt();
      if (!ForkLibrarySnapshot.isStale(seriesHeader) &&
          !ForkLibrarySnapshot.isStale(header, serverTotal: total)) {
        checked = true;
        return;
      }
      debugPrint(
        '[Snapshot] $libraryId out of date '
        '(saved ${header?.total} at ${header?.savedAt}, server $total), fetching',
      );

      final items = <dynamic>[];
      var serverTotal = 0;
      for (var page = 0; ; page++) {
        final result = await api.getLibraryItems(
          libraryId,
          page: page,
          limit: 500,
          sort: 'addedAt',
          desc: 1,
        );
        if (result == null || !current()) return;
        final results = result['results'] as List<dynamic>? ?? const [];
        serverTotal = (result['total'] as num?)?.toInt() ?? 0;
        items.addAll(results.map(ForkLibrarySnapshot.strip));
        if (results.isEmpty ||
            items.length >= serverTotal ||
            items.length >= ForkLibrarySnapshot.maxEntries) {
          break;
        }
      }
      final series = <dynamic>[];
      for (var page = 0; ; page++) {
        final result = await api.getLibrarySeries(
          libraryId,
          page: page,
          limit: 100,
          sort: 'name',
          desc: 0,
        );
        if (result == null || !current()) return;
        final results = result['results'] as List<dynamic>? ?? const [];
        final seriesTotal = (result['total'] as num?)?.toInt() ?? 0;
        series.addAll(results.map(ForkLibrarySnapshot.strip));
        if (results.isEmpty ||
            series.length >= seriesTotal ||
            series.length >= ForkLibrarySnapshot.maxEntries) {
          break;
        }
      }
      // Items last: their header (total, time) is what says the saved
      // library is current, so a series fetch that failed is tried again.
      await ForkLibrarySnapshot.write(
        scope,
        'series',
        libraryId,
        ForkLibrarySnapshot.fillSeriesCovers(series, items),
      );
      await ForkLibrarySnapshot.write(
        scope,
        'items',
        libraryId,
        items,
        total: serverTotal,
      );
      checked = true;
      debugPrint(
        '[Snapshot] $libraryId saved ${items.length} items, '
        '${series.length} series',
      );
    } catch (e) {
      debugPrint('[Snapshot] $libraryId refresh failed: $e');
    } finally {
      _forkRefreshing.remove(key);
      // A failure tries again soon, not on the next page scrolled.
      if (!checked) {
        _forkProbedAt[key] = DateTime.now().subtract(
          ForkLibrarySnapshot.probeEvery - ForkLibrarySnapshot.retryAfter,
        );
      }
    }
  }
}
