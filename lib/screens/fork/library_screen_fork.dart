part of '../library_screen.dart';

const bool _kForkLibraryLayout = true;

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

  Widget _forkTabPillRow(ColorScheme cs, List<String> labels) {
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

}
