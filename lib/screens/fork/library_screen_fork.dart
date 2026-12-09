part of '../library_screen.dart';

const bool _kForkLibraryLayout = true;

// Room under the request lists for the floating pills, as Stats keeps.
const double _kForkRequestsPillRoom = 84;

extension _ForkLibraryWatchlist on LibraryScreenState {
  void _applyWatchlistSort() {
    _loadGeneration++;
    // ignore: invalid_use_of_protected_member
    setState(() {
      _sort = WatchlistSortChoice.librarySort;
      _sortAsc = WatchlistSortChoice.asc;
      _items.clear();
      _page = 0;
      _hasMore = true;
      _isLoadingPage = false;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _loadPage();
  }

  // After a View or Cover change: the loaded cards in their new cover shape,
  // in place. Nothing is fetched, so this works offline too.
  void _applyWatchlistLook() {
    restampWatchlistCovers(_items);
    // ignore: invalid_use_of_protected_member
    setState(() {});
  }

  // After a Watchlist write: the cards already loaded, read again and swapped
  // in without leaving the user's place.
  Future<void> _refreshWatchlistInPlace() async {
    final lib = context.read<LibraryProvider>();
    final api = context.read<AuthProvider>().apiService;
    final gen = _loadGeneration;
    final count = max(_loadedCount, 20);
    if (_isLoadingPage || api == null || lib.selectedLibraryId == null) return;
    final head = await watchlistReleasesHead(api, lib, lib.selectedLibraryId!, count);
    if (!mounted || head == null || gen != _loadGeneration || _isLoadingPage) return;
    // ignore: invalid_use_of_protected_member
    setState(() {
      _items..clear()..addAll(head.items);
      _totalItems = head.total;
      _loadedCount = head.items.length;
      _page = max(_page, 1);
      _hasMore = head.items.length == count && count < head.total;
    });
  }

  /// The podcast Shows / Episodes switcher beside Expressive's floating
  /// tab pill: frosted and marked like the book tabs' switcher, in place of
  /// upstream's `_buildPodcastViewPill` look. Taps as upstream's do.
  Widget _forkPodcastViewPill(List<String> labels) {
    final cs = Theme.of(context).colorScheme;
    return ForkFrostedPill(
      padding: const EdgeInsets.all(5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(labels.length, (i) {
          final active = _podcastView == i;
          final ink = ForkSwitcherTab.inkOf(cs, active);
          return GestureDetector(
            onTap: () {
              ForkHaptics.tap();
              if (!active) {
                // ignore: invalid_use_of_protected_member
                setState(() => _podcastView = i);
                PlayerSettings.setPodcastView(i);
              } else if (i == 0) {
                _showSortFilterSheet(context, cs, Theme.of(context).textTheme);
              }
            },
            child: ForkSwitcherTab(
              active: active,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    labels[i],
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: ink,
                    ),
                  ),
                  if (active && i == 0) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.sort_rounded, size: 14, color: ink),
                  ],
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _forkTabPillRow(ColorScheme cs, List<String> labels) {
    if (_forkRequestsOn) return _forkRequestPillRow(cs);
    final watchPills = WatchlistInfo.pills(context.read<LibraryProvider>().selectedLibraryId);
    return FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(watchPills?.length ?? labels.length, (j) {
                    final i = watchPills?[j].tab ?? j;
                    final when = watchPills?[j].when;
                    final active = _currentTab == i && (when == null || when == WatchlistReleaseFilter.when);
                    // Beside Expressive's floating tab pill, upstream's pill look.
                    final pill = NativeTabBar.floatingPill;
                    final ink = pill ? cs.onSecondaryContainer : cs.primary;
                    final barTheme = Theme.of(context).navigationBarTheme;
                    return GestureDetector(
                      onTap: () {
                        ForkHaptics.tap();
                        if (active) {
                          _showSortFilterSheet(
                            context,
                            cs,
                            Theme.of(context).textTheme,
                          );
                        } else {
                          // Recent and Upcoming are the one releases tab, shown
                          // two ways.
                          final reload = when != null && when != WatchlistReleaseFilter.when;
                          if (when != null) WatchlistReleaseFilter.when = when;
                          if (_currentTab != i) _tabController?.animateTo(i);
                          if (reload) _applyWatchlistSort();
                        }
                      },
                      // Pops like upstream's pills when Material
                      // Expressive is on; otherwise just the container.
                      child: ExpressivePop(active: active, child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeInOut,
                        padding: EdgeInsets.symmetric(
                          horizontal: active ? (pill ? 16 : 14) : 12,
                          vertical: pill ? 9 : 8,
                        ),
                        decoration: BoxDecoration(
                          color: !active
                              ? Colors.transparent
                              : (pill
                                  ? (barTheme.indicatorColor ?? cs.secondaryContainer)
                                  : cs.primary.withValues(alpha: Tints.soft)),
                          borderRadius: BorderRadius.circular(pill ? 100 : 20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              watchPills?[j].label ?? labels[i],
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: active
                                    ? ink
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                            if (active && (watchPills == null || when != null)) ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.sort_rounded,
                                size: 14,
                                color: ink,
                              ),
                            ],
                          ],
                        ),
                      )),
                    );
                  }),
                ),
    );
  }

  // The Requests pills, drawn as the library's are, with their totals.
  Widget _forkRequestPillRow(ColorScheme cs) {
    final req = ForkRequestsLibrary.instance;
    final pill = NativeTabBar.floatingPill;
    final ink = pill ? cs.onSecondaryContainer : cs.primary;
    final barTheme = Theme.of(context).navigationBarTheme;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final p in req.pills)
            Builder(builder: (context) {
              final active = req.tab == p.tab;
              return GestureDetector(
                onTap: () {
                  ForkHaptics.tap();
                  req.selectTab(p.tab);
                },
                child: ExpressivePop(
                  active: active,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    padding: EdgeInsets.symmetric(horizontal: active ? (pill ? 16 : 14) : 12, vertical: pill ? 9 : 8),
                    decoration: BoxDecoration(
                      color: !active
                          ? Colors.transparent
                          : (pill
                              ? (barTheme.indicatorColor ?? cs.secondaryContainer)
                              : cs.primary.withValues(alpha: Tints.soft)),
                      borderRadius: BorderRadius.circular(pill ? 100 : 20),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        p.label,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? ink : cs.onSurfaceVariant,
                        ),
                      ),
                      if (p.count != null) ...[
                        const SizedBox(width: 5),
                        Text(
                          '${p.count}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: (active ? ink : cs.onSurfaceVariant).withValues(alpha: 0.75),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                      // Tapped again, the shown pill opens its settings.
                      if (active) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.sort_rounded, size: 14, color: ink),
                      ],
                    ]),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

/// Fork: Book requests in the Library. The real library stays selected
/// underneath; picking any library, or another account, leaves them.
mixin _ForkRequestsMode on State<LibraryScreen> {
  LibraryProvider? _forkReqLib;
  String? _forkReqLibId;

  @override
  void initState() {
    super.initState();
    ForkRequestsLibrary.instance.addListener(_forkRequestsChanged);
    final lib = context.read<LibraryProvider>();
    _forkReqLib = lib;
    _forkReqLibId = lib.selectedLibraryId;
    lib.addListener(_forkLibraryMaybeChanged);
  }

  @override
  void dispose() {
    ForkRequestsLibrary.instance.removeListener(_forkRequestsChanged);
    _forkReqLib?.removeListener(_forkLibraryMaybeChanged);
    super.dispose();
  }

  void _forkRequestsChanged() {
    if (mounted) setState(() {});
  }

  void _forkLibraryMaybeChanged() {
    final id = _forkReqLib?.selectedLibraryId;
    if (id == _forkReqLibId) return;
    _forkReqLibId = id;
    ForkRequestsLibrary.instance.close();
  }

  /// Whether the Library shows Book requests in place of its library.
  bool get _forkRequestsOn {
    final auth = context.read<AuthProvider>();
    return auth.apiService is BookOrbitApiService &&
        ForkRequestsLibrary.instance.showsFor(ForkRequestsLibrary.accountOf(auth.serverUrl, auth.userId));
  }
}

/// Fork: shows Book requests on the Library for [serverUrl] and [userId]'s
/// account; `forkOpenRequestsInLibrary` (shell_account.dart) calls it.
void forkRequestsOpen(String? serverUrl, String? userId, {String query = '', bool openList = false}) =>
    ForkRequestsLibrary.instance.open(
      account: ForkRequestsLibrary.accountOf(serverUrl, userId),
      query: query,
      openList: openList,
    );

/// Fork: leaves Book requests for the library underneath.
void forkRequestsClose() => ForkRequestsLibrary.instance.close();

extension ForkRequestsInLibrary on LibraryScreenState {
  /// Leaves a library search for the requests (its text, if any, went to
  /// the request search) and brings the pills back.
  void forkShowRequests() {
    if (_isInSearchMode) {
      _searchController.clear();
      _onSearchChanged('');
    }
    _focusNode.unfocus();
    _revealDriver.resetToShown();
  }

  /// The Library's body while it shows Book requests: its header with the
  /// picker pill naming them, then the request view the pills pick.
  Widget _forkRequestsBody(ColorScheme cs) {
    final l = AppLocalizations.of(context)!;
    final lib = context.watch<LibraryProvider>();
    final auth = context.read<AuthProvider>();
    final api = auth.apiService!;
    final req = ForkRequestsLibrary.instance;
    final desktop = isDesktopWorkspace(context);
    final account = req.account;
    return Column(
      children: [
        AbsorbPageHeader(
          title: l.libraryTitle,
          showBranding: !desktop,
          // As the library header's: going offline stops a stream.
          trailing: OfflineStatusIcon(
            onTapWhenOnline: () {
              lib.setManualOffline(true);
              final dl = DownloadService();
              final player = AudioPlayerService();
              final itemId = player.currentItemId;
              final epId = player.currentEpisodeId;
              final dlKey = epId != null && itemId != null ? '$itemId-$epId' : itemId;
              if (dlKey == null || !dl.isDownloaded(dlKey)) player.stop();
            },
          ),
          actions: [
            GestureDetector(
              onTap: () => showLibraryPickerSheet(context, lib),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: cs.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: cs.onSurface.withValues(alpha: 0.08)),
                ),
                child: SizedBox(
                  height: 20,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.playlist_add_rounded, size: 18, color: cs.onSurfaceVariant),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
                        child: Text(
                          l.breqTitle,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.unfold_more_rounded, size: 18, color: cs.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
            // The library header's row height, so the title sits as it does there.
            const SizedBox(height: 48),
          ],
        ),
        if (desktop)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(alignment: Alignment.centerLeft, child: _buildFloatingTabBar(cs, floating: false)),
          ),
        Expanded(
          child: ForkRequestsView(
            key: ValueKey('fork-requests-$account'),
            api: api,
            account: account,
            tab: req.tab,
            query: req.query,
            queryGen: req.queryGen,
            sheetGen: req.sheetGen,
            onTotals: (t) => req.setTotals(account, t),
            bottomInset: desktop ? 0 : _kForkRequestsPillRoom + forkCardRoom(context),
            onAccess: (a) => req.setCanManage(account, a.canManage),
          ),
        ),
      ],
    );
  }
}

// Each Library screen's book totals and loaded-books count.
final _forkBookTotals = Expando<ForkBookTotals>();

/// The Books tab's count in books while series are collapsed, where upstream
/// shows the tile count. See `services/fork/library_book_count.dart`.
extension _ForkLibraryBookCount on LibraryScreenState {
  // The listing a book total belongs to, or null where upstream's count
  // stands: Audiobookshelf, series not collapsed, offline, podcasts, the Book
  // Dock and Watchlist, and listings narrowed on the phone after loading.
  String? _forkBookCountListing(LibraryProvider lib) {
    final id = lib.selectedLibraryId;
    if (!ServerBackend.active.isBookOrbit || !_collapseSeries || id == null) return null;
    if (lib.isOffline || lib.isPodcastLibrary) return null;
    if (id == ApiService.bookDockLibraryId || id == ApiService.watchlistLibraryId) return null;
    if (_hideEbookOnly || _filter == LibraryFilter.downloaded || _filter == LibraryFilter.subscribed) return null;
    final filter = buildLibraryFilterQuery(
      _filter,
      genre: _genreFilter,
      tag: _tagFilter,
      filterValue: _filterValue,
      missingMetadata: _missingMetadataFilter,
    );
    return '$id|$filter';
  }

  /// Asks the server how many books the listing holds as its first page
  /// loads: one item of the same listing with series not collapsed, whose
  /// total is the books. A failed ask leaves the count as it was.
  void _forkAskBookTotal(LibraryProvider lib, ApiService api, String? filter) {
    final listing = _forkBookCountListing(lib);
    final id = lib.selectedLibraryId;
    if (listing == null || id == null || _items.isNotEmpty) return;
    (_forkBookTotals[this] ??= ForkBookTotals()).refresh(listing, () async {
      final total = (await api.getLibraryItems(id, limit: 1, filter: filter))?['total'];
      return total is int ? total : null;
    }).then((changed) {
      // ignore: invalid_use_of_protected_member
      if (changed && mounted) setState(() {});
    });
  }

  /// The count in books, or null to keep upstream's text.
  String? _forkBooksCountText(AppLocalizations l, LibraryProvider lib) {
    final listing = _forkBookCountListing(lib);
    if (listing == null) return null;
    final totals = _forkBookTotals[this] ??= ForkBookTotals();
    final count = forkCollapsedBookCount(
      bookTotal: totals[listing],
      tileTotal: _totalItems,
      loadedBooks: totals.loadedBooks(_items, _loadGeneration),
      hasMore: _hasMore,
    );
    return count == null ? null : l.libraryBooksCount(count.loaded, count.total);
  }
}

extension _ForkBatchDelete on LibraryScreenState {
  bool _forkCanDeleteSelected(
    AuthProvider auth,
    LibraryProvider library,
    List<Map<String, dynamic>> selectable,
  ) => auth.forkCanDeleteIn(library.libraries, [
    for (final book in selectable)
      if (_selectedItemIds.contains(book['id'])) book['libraryId'],
  ]);
}
