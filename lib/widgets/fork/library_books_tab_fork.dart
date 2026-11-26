part of '../library_books_tab.dart';

const bool kForkLibraryBooksTab = true;

extension _ForkLibraryBooksTab on LibraryBooksTab {
  Widget _forkBuild(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    final frames = forkGridFrames(
      items,
      coverAspectRatio,
    ); // Fork: each book's own shape
    // Watchlist releases keep square slots, so a grid of only ebook covers
    // stays as small as a mixed one rather than growing portrait cells.
    final squareSlots = isWatchlistReleases(items);
    final cellRatio = squareSlots ? forkCellRatioForSlot(1.0) : forkGridCellRatio(frames);
    double slotOf(Object? item) => squareSlots ? 1.0 : forkGridSlot(frames, item);

    final headers = <Widget>[if (headerSliver != null) headerSliver!];

    Widget body;
    if (items.isEmpty && isLoadingPage) {
      body = CustomScrollView(
        controller: scrollController,
        physics: coverGridScrollPhysics,
        slivers: [
          ...headers,
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: AdaptiveSpinner()),
          ),
        ],
      );
    } else if (items.isEmpty && !isLoadingPage && loadFailed) {
      // The first page never arrived. Say so rather than "no books", which is
      // what an empty grid otherwise claims.
      body = CustomScrollView(
        controller: scrollController,
        physics: coverGridScrollPhysics,
        slivers: [
          ...headers,
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_off_outlined,
                    size: 56,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.3),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l.failedToLoad,
                    style: tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  TextButton(onPressed: onLoadMore, child: Text(l.retry)),
                ],
              ),
            ),
          ),
        ],
      );
    } else if (items.isEmpty && !isLoadingPage) {
      final filterMsg = isPodcastLibrary && filter != LibraryFilter.none
          ? l.libraryNoItemsMatchingFilter
          : switch (filter) {
              LibraryFilter.notFinished => l.libraryNoUnfinishedBooks,
              LibraryFilter.inProgress => l.libraryNoBooksInProgress,
              LibraryFilter.finished => l.libraryNoFinishedBooks,
              LibraryFilter.notStarted => l.libraryAllBooksStarted,
              LibraryFilter.downloaded => l.libraryNoDownloadedBooks,
              LibraryFilter.subscribed => l.libraryNoItemsMatchingFilter,
              LibraryFilter.inASeries => l.libraryNoSeriesFound,
              LibraryFilter.hasEbook => l.libraryNoBooksWithEbooks,
              LibraryFilter.noEbook ||
              LibraryFilter.hasSupplementaryEbook ||
              LibraryFilter.noSupplementaryEbook ||
              LibraryFilter.series ||
              LibraryFilter.author ||
              LibraryFilter.narrator ||
              LibraryFilter.language ||
              LibraryFilter.publisher ||
              LibraryFilter.publishedDecade ||
              LibraryFilter.noTracks ||
              LibraryFilter.singleTrack ||
              LibraryFilter.multipleTracks ||
              LibraryFilter.abridged ||
              LibraryFilter.issues ||
              LibraryFilter.feedOpen ||
              LibraryFilter.explicit ||
              LibraryFilter.readStatus => l.libraryNoItemsMatchingFilter,
              LibraryFilter.missingMetadata => l.libraryNoBooksMissingMetadata,
              LibraryFilter.genre => l.libraryNoBooksInGenre(
                genreFilter ?? l.genre.toLowerCase(),
              ),
              LibraryFilter.tag => l.libraryNoBooksWithTag(
                tagFilter ?? l.tag.toLowerCase(),
              ),
              LibraryFilter.none => l.libraryNoBooks,
            };
      body = CustomScrollView(
        controller: scrollController,
        physics: coverGridScrollPhysics,
        slivers: [
          ...headers,
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.library_books_outlined,
                    size: 56,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.3),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    filterMsg,
                    style: tt.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  if (filter != LibraryFilter.none) ...[
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: onClearFilter,
                      child: Text(
                        l.libraryClearFilter,
                        style: tt.bodySmall?.copyWith(color: cs.primary),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    } else {
      // Next-page trigger, driven by what the viewport actually builds rather
      // than by scroll metrics. A sliver only re-measures when a child it has
      // already laid out changes, so after appending items beyond the fold it
      // kept quoting the old extent; an extent-based "is there less than two
      // screens left" check then read true on every rebuild and pulled the
      // whole library while the user sat at the top. A tile index can only be
      // built when it is really within a screen or so of the viewport, and
      // the loader cell itself gets built on a tall viewport a page can't
      // fill - so this covers both the scroll case and the iPad fill case.
      final cols = responsiveGridCount(context);
      final loadAheadAt = items.length - cols * LibraryBooksTab._loadAheadRows;
      // Not while a sheet is open on top: on a slow server every grid page
      // is seconds of work, queued ahead of whatever the sheet is asking for.
      final route = ModalRoute.of(context);
      void maybeLoadAhead(int index) {
        if (!hasMore || isLoadingPage || loadFailed) return;
        if (index < loadAheadAt) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (route != null && !route.isCurrent) return;
          onLoadMore();
        });
      }

      body = CustomScrollView(
        controller: scrollController,
        physics: coverGridScrollPhysics,
        cacheExtent: coverGridCacheExtent(context),
        slivers: [
          ...headers,
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              libraryGridBottomPadding(context),
            ),
            // The Watchlist's releases as list rows when its View is List.
            sliver: watchlistShowsList(items)
                ? watchlistReleaseList(
                    items: items,
                    hasMore: hasMore,
                    onIndex: maybeLoadAhead,
                    trailing: (context) => loadFailed
                        ? Center(child: TextButton(onPressed: onLoadMore, child: Text(l.retry)))
                        : const Center(
                            child: Padding(padding: EdgeInsets.all(16), child: AdaptiveSpinner(strokeWidth: 2)),
                          ),
                  )
                : SliverGrid(
              gridDelegate: isDesktopWorkspace(context)
                  ? CoverTileGridDelegate(
                      maxCrossAxisExtent: desktopMaxCrossAxisExtent,
                      coverAspectRatio: coverAspectRatio,
                      labelHeight: coverTileLabelHeight(
                        context,
                        subtitle: showSubtitles,
                      ),
                    )
                  : libraryGridDelegate(
                      context,
                      // Fork: portrait cells only when every cover is (always square for Watchlist releases)
                      childAspectRatio: cellRatio,
                      desktopMaxCrossAxisExtent: desktopMaxCrossAxisExtent,
                      crossAxisCount: cols,
                      // Subtitles add a line under every title, and how much
                      // room that needs depends on the cover size, so size
                      // the cell from the tile itself rather than from a
                      // second fixed ratio.
                      mainAxisExtent: showSubtitles
                          ? coverGridTileWidth(context) /
                                    cellRatio +
                                coverGridSubtitleHeight(context)
                          : null,
                    ),
              delegate: SliverChildBuilderDelegate((context, index) {
                maybeLoadAhead(index);
                if (index >= items.length) {
                  if (loadFailed) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            l.failedToLoad,
                            textAlign: TextAlign.center,
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          TextButton(
                            onPressed: onLoadMore,
                            child: Text(l.retry),
                          ),
                        ],
                      ),
                    );
                  }
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: AdaptiveSpinner(strokeWidth: 2),
                    ),
                  );
                }
                final item = items[index];
                if (item.containsKey('collapsedSeries')) {
                  final slot = slotOf(item);
                  return DeferredGridCell(
                    memo: (item, slot, coverGridTileSettings(context)),
                    builder: (_) => GridSeriesTile(
                      item: item,
                      coverAspectRatio: slot,
                    ), // Fork
                  );
                }
                final itemId = item['id'] as String?;
                // Fork: each book's own shape. A Watchlist card always takes
                // the shape of the cover its Cover setting picked, which
                // "own cover shapes" being off must not crop.
                final ratio = squareSlots ? watchlistTileFrame(item, frames.of(item)) : frames.of(item);
                final slot = slotOf(item);
                final selected =
                    itemId != null && selectedItemIds.contains(itemId);
                final canToggle = itemId != null && onSelectionToggle != null;
                return DeferredGridCell(
                  memo: (
                    item,
                    index,
                    ratio,
                    slot,
                    showSubtitles,
                    selectionMode,
                    selected,
                    canToggle,
                    coverGridTileSettings(context),
                  ),
                  builder: (_) => GridBookTile(
                    item: item,
                    coverAspectRatio: ratio,
                    coverSlot: slot,
                    showSubtitle: showSubtitles,
                    selectionMode: selectionMode,
                    selected: selected,
                    onSelectionToggle: canToggle
                        ? () => onSelectionToggle!(item, index)
                        : null,
                  ),
                );
              }, childCount: items.length + (hasMore ? 1 : 0)),
            ),
          ),
        ],
      );
    }

    // Paging is index-driven (maybeLoadAhead above); only the pull to
    // refresh differs, and the desktop workspace has a refresh chip instead.
    return isDesktopWorkspace(context)
        ? body
        : RefreshIndicator(onRefresh: onRefresh, child: body);
  }
}
