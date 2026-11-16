part of '../author_books_sheet.dart';

const bool kForkAuthorBooks = true;

extension _ForkAuthorBooks on _AuthorBooksSheetState {
  Widget _forkBuild(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    final lib = context.read<LibraryProvider>();
    final auth = context.watch<AuthProvider>();
    final headers = lib.mediaHeaders;
    final canEdit =
        (auth.canUpdateMetadata || isWatchlistAuthorId(widget.authorId)) &&
        !lib.isOffline;

    if (_isLoading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(cs, tt, headers, l, canEdit: canEdit),
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }

    final bottomPad = 24 + MediaQuery.of(context).viewPadding.bottom;
    final hasDesc = _description != null && _description!.isNotEmpty;
    final sections = _buildSections(l);

    // Header + description are always at the top
    final headerWidgets = <Widget>[
      _buildHeader(cs, tt, headers, l, canEdit: canEdit),
      if (hasDesc) _buildDescription(cs, tt, l),
      if (_books.isNotEmpty) _buildViewModeBar(cs, l),
    ];

    if (_books.isEmpty) {
      return sheetEmptyBooksList(
        context,
        controller: widget.scrollController,
        headerWidgets: headerWidgets,
        bottomPad: bottomPad,
      );
    }

    if (!_gridView) {
      return _buildListView(cs, tt, lib, sections, headerWidgets, bottomPad, l);
    }
    return _buildGridView(cs, tt, lib, sections, headerWidgets, bottomPad, l);
  }

  List<dynamic> _forkBuildCollapsedItems(List<_BookSection> sections) {
    final items = <dynamic>[];
    for (final section in sections) {
      if (section.isStandalone || forkSeriesShowsAsBook(section.books.length)) {
        // Fork: one-book series as books
        forkAddSectionBooks(
          items,
          section.books,
          section.isStandalone ? null : section.label,
        );
      } else {
        items.add(section); // collapsed series
      }
    }
    return items;
  }

  Widget _forkBuildListView(
    ColorScheme cs,
    TextTheme tt,
    LibraryProvider lib,
    List<_BookSection> sections,
    List<Widget> headerWidgets,
    double bottomPad,
    AppLocalizations l,
  ) {
    final items = <Widget>[...headerWidgets];
    if (_groupBySeries) {
      // Collapsed: series as tappable rows, standalones as book tiles
      final collapsed = _buildCollapsedItems(sections);
      for (final item in collapsed) {
        if (item is _BookSection) {
          items.add(_collapsedSeriesTile(cs, tt, lib, item, l));
        } else if (item is Map<String, dynamic>) {
          items.add(
            _dismissibleBookTile(
              lib,
              cs,
              item,
              forkSeriesBookLabel(item) ?? l.standalone,
              l,
            ),
          ); // Fork: keeps its #N
        }
      }
    } else {
      for (final section in sections) {
        items.add(_sectionDivider(cs, tt, section.label));
        for (final book in section.books) {
          items.add(_dismissibleBookTile(lib, cs, book, section.label, l));
        }
      }
    }
    return ListView.builder(
      controller: widget.scrollController,
      padding: EdgeInsets.fromLTRB(0, 0, 0, bottomPad),
      itemCount: items.length,
      itemBuilder: (context, index) => items[index],
    );
  }

  Widget _forkBuildGridView(
    ColorScheme cs,
    TextTheme tt,
    LibraryProvider lib,
    List<_BookSection> sections,
    List<Widget> headerWidgets,
    double bottomPad,
    AppLocalizations l,
  ) {
    // Fork: each book's own shape, sized by the tiles shown (a series by its first book)
    double cellRatio(ForkShelfFrames f) =>
        forkGridTall(f) ? f.gridCellRatio : 0.65;
    if (_groupBySeries) {
      // Collapsed: mix series tiles and standalone book tiles in a grid
      final collapsed = _buildCollapsedItems(sections);
      final frames = forkGridFrames([
        for (final c in collapsed) c is _BookSection ? c.books.firstOrNull : c,
      ], 1.0); // Fork
      return CustomScrollView(
        controller: widget.scrollController,
        slivers: [
          SliverList(delegate: SliverChildListDelegate(headerWidgets)),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
            sliver: SliverGrid(
              gridDelegate: sheetBookGridDelegate(
                context,
                childAspectRatio: cellRatio(frames),
              ),
              delegate: SliverChildBuilderDelegate((_, i) {
                final item = collapsed[i];
                if (item is _BookSection) {
                  return _forkCollapsedSeriesGridTile(
                    cs,
                    tt,
                    lib,
                    item, // Fork
                    coverAspectRatio: forkGridSlot(
                      frames,
                      item.books.firstOrNull,
                    ),
                  );
                }
                return GridBookTile(
                  item:
                      item
                          as Map<
                            String,
                            dynamic
                          >, // Fork: each book's own shape
                  coverAspectRatio: frames.of(item),
                  coverSlot: forkGridSlot(frames, item),
                );
              }, childCount: collapsed.length),
            ),
          ),
        ],
      );
    }
    // Non-collapsed grid with series dividers
    final frames = forkGridFrames([
      for (final s in sections) ...s.books,
    ], 1.0); // Fork
    return CustomScrollView(
      controller: widget.scrollController,
      slivers: [
        SliverList(delegate: SliverChildListDelegate(headerWidgets)),
        for (final section in sections) ...[
          SliverToBoxAdapter(child: _sectionDivider(cs, tt, section.label)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            sliver: SliverGrid(
              gridDelegate: sheetBookGridDelegate(
                context,
                childAspectRatio: cellRatio(frames),
              ),
              delegate: SliverChildBuilderDelegate(
                (_, i) => GridBookTile(
                  item: section.books[i],
                  sequenceBadge: _sequenceFor(
                    section.books[i],
                    section.label,
                  )?.replaceFirst('#', ''),
                  coverAspectRatio: frames.of(section.books[i]),
                  coverSlot: forkGridSlot(frames, section.books[i]),
                ), // Fork
                childCount: section.books.length,
              ),
            ),
          ),
        ],
        SliverPadding(padding: EdgeInsets.only(bottom: bottomPad)),
      ],
    );
  }

  Widget _forkCollapsedSeriesTile(
    ColorScheme cs,
    TextTheme tt,
    LibraryProvider lib,
    _BookSection section,
    AppLocalizations l,
  ) {
    final bookCount = section.books.length;
    final headers = lib.mediaHeaders;
    final coverUrls = section.books.take(3).map((b) {
      final id = b['id'] as String? ?? '';
      return id.isNotEmpty ? lib.getCoverUrl(id) : null;
    }).toList();
    final coverCount = coverUrls.length.clamp(1, 3);
    final stackWidth = 40.0 + (coverCount - 1) * 8.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openSeriesSheet(section),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: stackWidth,
                  height: 40,
                  child: Stack(
                    children: [
                      for (int i = coverCount - 1; i >= 0; i--)
                        Positioned(
                          left: i * 8.0,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              boxShadow: i > 0
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.15,
                                        ),
                                        blurRadius: 2,
                                        offset: const Offset(-1, 1),
                                      ),
                                    ]
                                  : [],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: coverUrls[i] != null
                                  ? CachedNetworkImage(
                                      imageRenderMethodForWeb:
                                          ImageRenderMethodForWeb.HttpGet,
                                      imageUrl: coverUrls[i]!,
                                      fit: BoxFit.cover,
                                      httpHeaders: headers,
                                      width: 40,
                                      height: 40,
                                      errorWidget: (_, __, ___) => Container(
                                        color: cs.surfaceContainerHighest,
                                        child: Icon(
                                          Icons.auto_stories_rounded,
                                          size: 18,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    )
                                  : Container(
                                      color: cs.surfaceContainerHighest,
                                      child: Icon(
                                        Icons.auto_stories_rounded,
                                        size: 18,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section.label,
                        style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        watchlistSeriesCount(section.seriesId, section.books) ??
                            l.authorBooksBookCount(bookCount),
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _forkCollapsedSeriesGridTile(
    ColorScheme cs,
    TextTheme tt,
    LibraryProvider lib,
    _BookSection section, {
    double coverAspectRatio = 1.0,
  }) {
    return GridSeriesTileDirect(
      series: {
        'name': section.label,
        'id': section.seriesId ?? '',
        'books': section.books,
      },
      coverAspectRatio: coverAspectRatio,
    );
  }

  Widget _forkDismissibleBookTile(
    LibraryProvider lib,
    ColorScheme cs,
    Map<String, dynamic> book,
    String sectionLabel,
    AppLocalizations l,
  ) {
    final bookId = book['id'] as String? ?? '';
    final bookTitle =
        (book['media'] as Map<String, dynamic>?)?['metadata']?['title']
            as String? ??
        l.unknown;
    final isOnAbsorbing = lib.isOnAbsorbingList(bookId);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SwipeAction(
        key: ValueKey('absorb-$bookId'),
        onStartToEnd: isOnAbsorbing || ApiService.isWatchlistItem(bookId) || forkNoNowPlaying
            ? null
            : SwipeActionSpec(
                icon: Icons.add_circle_outline_rounded,
                color: cs.primary,
                onTrigger: () async {
                  await addToAbsorbingWithPicker(
                    context,
                    bookId,
                    item: book,
                    addedToast: Wording.of(
                      context,
                    ).sectionDetailAddedToAbsorbing(bookTitle),
                  );
                },
              ),
        child: BookResultTile(
          item: book,
          serverUrl: widget.serverUrl,
          token: widget.token,
          subtitle: _sequenceFor(book, sectionLabel),
          sequenceBadge: _sequenceFor(
            book,
            sectionLabel,
          )?.replaceFirst('#', ''),
        ),
      ),
    );
  }

  Widget _forkBuildHeader(
    ColorScheme cs,
    TextTheme tt,
    Map<String, String> headers,
    AppLocalizations l, {
    bool canEdit = false,
  }) {
    return sheetPersonHeader(
      context,
      avatar: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: cs.secondaryContainer,
        ),
        clipBehavior: Clip.antiAlias,
        child: _imageUrl != null
            ? CachedNetworkImage(
                imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                imageUrl: _imageUrl!,
                fit: BoxFit.cover,
                httpHeaders: headers,
                placeholder: (_, __) => _avatarPlaceholder(cs),
                errorWidget: (_, __, ___) => _avatarPlaceholder(cs),
              )
            : _avatarPlaceholder(cs),
      ),
      title: _displayName,
      subtitle:
          watchlistAuthorSubtitle(widget.authorId, _books) ??
          (_books.isNotEmpty ? l.authorBooksBookCount(_books.length) : null),
      trailing: canEdit
          ? IconButton(
              icon: Icon(
                Icons.edit_rounded,
                size: 20,
                color: cs.onSurfaceVariant,
              ),
              tooltip: l.editAuthor,
              onPressed: _openEditAuthor,
            )
          : null,
    );
  }

  bool _forkOpenEditAuthor() {
    if (isWatchlistAuthorId(widget.authorId)) {
      showWatchlistAuthorSettingsSheet(
        context,
        authorId: widget.authorId,
        name: _displayName,
        onChanged: () {
          if (mounted) _loadAuthorAndBooks();
        },
        onUnfollowed: () {
          if (mounted) Navigator.of(context).pop();
        },
      );
      return true;
    }
    return false;
  }
}
