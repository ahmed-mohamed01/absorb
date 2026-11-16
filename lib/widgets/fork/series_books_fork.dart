part of '../series_books_sheet.dart';

// Fork-owned: the series sheet's fork parts, hooked in from
// series_books_sheet.dart. Each book is drawn in the cover shape BookOrbit
// gave it, and the series actions sit behind an overflow beside Up next
// that opens a cover-tinted menu. See FORK_NOTES.md.

/// The sheet's cover shapes, kept per list of books so a rebuild (every
/// download tick) reads them instead of going over the series again.
final _forkFramesCache = Expando<(bool, ForkShelfFrames)>();

extension _ForkSeriesBooks on _SeriesBooksSheetState {
  /// Each book in the shape BookOrbit gave it, square for audiobooks and
  /// portrait for ebooks, as on the Dashboard. A book with none takes the
  /// library's cover setting.
  ForkShelfFrames get _forkFrames {
    final hit = _forkFramesCache[_books];
    if (hit != null && hit.$1 == _rectCovers) return hit.$2;
    final frames = ForkShelfFrames(_books, _rectCovers ? forkPortraitFrame : 1.0, ownFrames: true);
    _forkFramesCache[_books] = (_rectCovers, frames);
    return frames;
  }

  /// The shape of every cover slot in the grid, as the Library grid lays
  /// them: square on a series of mixed shapes, portrait only when every
  /// cover is.
  double get _forkCellSlot =>
      forkGridTall(_forkFrames) && _books.isNotEmpty ? _forkFrames.of(_books.first) : 1.0;

  /// A grid row's height: the cover and title, plus the sub-series tiles'
  /// second line when [seriesTiles], so rows sit as close as the Library's
  /// whatever the books' shapes. The Up next jump reads it too.
  double _forkGridRowExtent({bool seriesTiles = false}) => forkTitledGridExtent(
        tileWidth: coverGridTileWidth(context),
        slot: _forkCellSlot,
        labelScale: coverGridTextScale(context),
        textScaler: MediaQuery.textScalerOf(context),
        secondLine: seriesTiles,
      );

  /// The grid's cells, each [_forkGridRowExtent] tall.
  SliverGridDelegate _forkGridDelegate({bool seriesTiles = false}) => SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: coverGridCount(context),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: _forkGridRowExtent(seriesTiles: seriesTiles),
      );

  /// [book]'s grid tile with its cover in its own shape, centred in a square
  /// slot beside covers of other shapes, as in the Library grid.
  Widget _forkGridTile(Map<String, dynamic> book) {
    final frames = _forkFrames;
    return GridBookTile(item: book, coverAspectRatio: frames.of(book), coverSlot: forkGridSlot(frames, book),
        sequenceBadge: _getSequenceString(book), showAuthor: _forkShowAuthor);
  }

  /// A sub-series tile, its stacked covers in the grid's slot. Not its first
  /// book's shape: a book that isn't loaded yet has none and would take the
  /// cover setting's, taller than the row.
  Widget _forkSeriesTile(Map<String, dynamic> series) =>
      GridSeriesTileDirect(series: series, coverAspectRatio: _forkCellSlot, parentSeriesId: widget.seriesId);

  /// [upNext] with the series actions' overflow button on its right, or
  /// the button alone on the right when nothing is up next.
  Widget _forkWithActions(Color accent, Widget? upNext) => Row(children: [
        if (upNext != null) Expanded(child: upNext) else const Spacer(),
        const SizedBox(width: 8),
        _forkActionsButton(accent),
      ]);

  /// The overflow button that opens the series actions. While a mark-all or
  /// download-all runs it shows a spinner instead.
  Widget _forkActionsButton(Color accent) {
    final busy = _isMarkingAll || _isDownloadingAll;
    return SizedBox(
      width: 44,
      height: 44,
      child: Material(
        color: accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: busy
            ? Center(child: SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: accent)))
            : InkWell(
                onTap: () => _forkShowActionsMenu(accent),
                child: Tooltip(
                  message: MaterialLocalizations.of(context).moreButtonTooltip,
                  child: Icon(Icons.more_vert_rounded, size: 22, color: accent),
                ),
              ),
      ),
    );
  }

  /// The series actions as a menu from the bottom, tinted with the cover the
  /// way this sheet is, like the book page's menus. A switched-on action
  /// (its `tint` set) is highlighted and a disabled one dimmed; tapping one
  /// closes the menu and runs it.
  Future<void> _forkShowActionsMenu(Color accent) async {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final items = _actionPills(context);
    final tint = PlayerSettings.einkMode ? null : _coverScheme?.primaryContainer;
    final picked = await showModalBottomSheet<ActionPillData>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DecoratedBox(
        decoration: forkTintedSheetDecoration(ctx, tint),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              forkSheetHandle(ctx),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(widget.seriesName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
              Flexible(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final p in items)
                  () {
                    final on = p.tint != null;
                    final fg = p.enabled ? null : cs.onSurface.withValues(alpha: 0.38);
                    return Material(
                      color: on ? accent.withValues(alpha: 0.12) : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: p.enabled ? () => Navigator.pop(ctx, p) : null,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            child: Row(children: [
                              Icon(p.icon, size: 22, color: fg ?? (on ? accent : cs.onSurfaceVariant)),
                              const SizedBox(width: 16),
                              Expanded(child: Text(p.label,
                                  style: tt.bodyLarge?.copyWith(color: fg, fontWeight: on ? FontWeight.w600 : null))),
                            ]),
                          ),
                        ),
                      ),
                    );
                  }(),
              ]))),
            ]),
          ),
        ),
      ),
    );
    if (picked != null && mounted) picked.onTap();
  }
}

/// Whether a book's list row or grid tile names the author. It doesn't: a
/// series is one author's, and BookOrbit's app leaves it out.
bool get _forkShowAuthor => false;

/// A list row's read status on its right, as BookOrbit's app shows it: a
/// green check when finished (amber when skimmed), the percentage when
/// started, nothing before that. A book at 100% counts as finished, as it
/// does for the sheet's finished count and Up next.
Widget _forkReadStatus(ColorScheme cs, TextTheme tt, AppLocalizations l,
    {required double progress, required bool isFinished, required bool isSkimmed}) {
  Widget child = const SizedBox.shrink();
  if (isFinished || progress >= 1.0) {
    final skimmed = isFinished && isSkimmed;
    final color = skimmed ? Colors.amberAccent.shade200 : Colors.greenAccent.shade400;
    child = Semantics(
      label: skimmed ? l.readStatusSkimmed : l.finished,
      child: Container(
        width: 30, height: 30,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: const Icon(Icons.check_rounded, size: 20, color: Colors.black87),
      ),
    );
  } else if (progress > 0) {
    child = Text('${(progress * 100).clamp(1, 99).round()}%',
        style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600));
  }
  return Padding(
    padding: const EdgeInsets.only(right: 14),
    child: SizedBox(width: 40, child: Align(alignment: Alignment.centerRight, child: child)),
  );
}

/// A slim rounded bar under an unfinished, started book's details. None at
/// 100%, which [_forkReadStatus] shows as finished.
Widget _forkRowProgress(ColorScheme cs, double progress) => progress >= 1.0
    ? const SizedBox.shrink()
    : Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: progress.clamp(0.0, 1.0), minHeight: 4,
          backgroundColor: cs.onSurface.withValues(alpha: 0.12),
          valueColor: AlwaysStoppedAnimation(cs.primary)),
      ),
    );

/// The outer scroll view stays independent of download ticks; rows listen.
const _forkNeverNotifies = _ForkNeverNotifies();

class _ForkNeverNotifies implements Listenable {
  const _ForkNeverNotifies();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

const bool _kForkSeriesLayout = true;

extension _ForkSeriesLayout on _SeriesBooksSheetState {
  Widget _forkCoverStrip(LibraryProvider lib, Color accent, Map<String, dynamic>? nextUp) {
    // Five covers around the book to carry on with, so book 7 of 12 shows
    // its neighbours rather than the first five every time.
    final n = _books.length;
    final count = n < 5 ? n : 5;
    final nextAt = nextUp == null ? 0 : _books.indexOf(nextUp);
    final start = (nextAt - 2).clamp(0, n - count);
    final covers = _books.sublist(start, start + count);
    final strip = forkCoverStrip(covers, _forkFrames); // Fork: each cover in its own shape
    final h = strip.height;
    final width = strip.width;
    final nextId = nextUp?['id'] as String?;
    // Paint order is list order. The covers fan out from the next book:
    // the ones to its left stack towards it, the ones to its right stack
    // back towards it, and it goes last so it sits on top of both sides.
    final nextIdx = covers.indexWhere((b) => b['id'] == nextId);
    final order = <Map<String, dynamic>>[];
    if (nextIdx < 0) {
      order.addAll(covers);
    } else {
      order.addAll(covers.sublist(0, nextIdx));
      order.addAll(covers.sublist(nextIdx + 1).reversed);
      order.add(covers[nextIdx]);
    }
    return SizedBox(
      height: h + 8,
      child: Center(
        child: SizedBox(
          width: width,
          child: Stack(children: [
            for (final book in order)
              Positioned(
                left: strip.lefts[covers.indexOf(book)], // Fork
                top: book['id'] == nextId ? 0 : 6,
                // The ring is the tile's own background showing around the
                // clipped cover, so it stays clean at the corners.
                child: Container(
                  width: strip.widths[covers.indexOf(book)], // Fork
                  height: h,
                  padding: EdgeInsets.all(book['id'] == nextId ? 2 : 1),
                  decoration: BoxDecoration(
                    color: book['id'] == nextId ? accent : Colors.black.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 8, offset: const Offset(0, 3))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(book['id'] == nextId ? 8 : 9),
                    child: _coverImage(lib, book['id'] as String? ?? ''),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _forkBookCard(ColorScheme cs, TextTheme tt, LibraryProvider lib, Map<String, dynamic> book) {
    final l = AppLocalizations.of(context)!;
    final bookId = book['id'] as String? ?? '';
    final media = book['media'] as Map<String, dynamic>? ?? {};
    final metadata = media['metadata'] as Map<String, dynamic>? ?? {};
    final bookTitle = metadata['title'] as String? ?? l.unknown;
    final authorName = metadata['authorName'] as String? ?? '';
    final sequence = _getSequenceString(book);
    final duration = _lengthOf(book);

    final isExplicit = PlayerSettings.showExplicitBadge && metadata['explicit'] == true;
    final progress = lib.getProgress(bookId);
    final isFinished = lib.getProgressData(bookId)?['isFinished'] == true;
    final isSkimmed = lib.getProgressData(bookId)?['skimmed'] == true;
    final isDownloaded =
        !AppPlatform.lacksPhonePlugins && DownloadService().isDownloaded(bookId);
    final isDownloading =
        !AppPlatform.lacksPhonePlugins && DownloadService().isDownloading(bookId);
    final downloadPct = AppPlatform.lacksPhonePlugins
        ? 0
        : (DownloadService().downloadProgress(bookId) * 100)
            .clamp(0, 100)
            .round();
    final coverUrl = lib.getCoverUrl(bookId);
    final isOnAbsorbing = lib.isOnAbsorbingList(bookId);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SwipeAction(
        key: ValueKey('absorb-$bookId'),
        onStartToEnd: isOnAbsorbing || ApiService.isWatchlistItem(bookId) || forkNoNowPlaying
            ? null
            : SwipeActionSpec(
                icon: Icons.add_circle_outline_rounded,
                color: cs.primary,
                onTrigger: () async {
                  await addToAbsorbingWithPicker(context, bookId,
                      item: book,
                      addedToast: Wording.of(context).episodeListAddedToAbsorbing(bookTitle));
                },
              ),
        child: Card(
          elevation: 0,
          color: cs.surfaceContainerHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              if (bookId.isNotEmpty) {
                if (lib.isPodcastItem(book)) {
                  EpisodeListSheet.show(context, book);
                } else {
                  showBookDetailSheet(context, bookId);
                }
              }
            },
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 112,
              child: Row(children: [
                ForkShelfCover( // Fork: each book's own shape
                  frames: _forkFrames, item: book,
                  child: Stack(children: [
                    Positioned.fill(
                      child: coverUrl != null
                          ? (!AppPlatform.lacksPhonePlugins && coverUrl.startsWith('/')
                              ? Image.file(File(coverUrl), fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => _placeholder(cs))
                              : CachedNetworkImage(imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                                  imageUrl: coverUrl, fit: BoxFit.cover,
                                  httpHeaders: lib.mediaHeaders,
                                  fadeInDuration: const Duration(milliseconds: 150),
                                  fadeOutDuration: Duration.zero,
                                  placeholder: (_, __) => _placeholder(cs),
                                  errorWidget: (_, __, ___) => _placeholder(cs)))
                          : _placeholder(cs),
                    ),
                    if (sequence != null && sequence.isNotEmpty)
                      Positioned(top: 4, left: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(6)),
                          child: Text('#$sequence', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    if (isExplicit)
                      Positioned(top: 4, right: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(4)),
                          child: Text(l.seriesBooksExplicitBadge, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    if (!isDownloaded && isDownloading)
                      Positioned(top: isExplicit ? 22 : 4, right: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                          child: Text('$downloadPct%', style: TextStyle(color: cs.primary, fontSize: 10, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    if (isDownloaded) // Fork: read status sits on the row's right
                      Positioned(left: 0, right: 0, bottom: 0,
                        child: CoverStateBadges(isDownloaded: isDownloaded, isFinished: false, isSkimmed: isSkimmed),
                      ),
                  ]),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (sequence != null && sequence.isNotEmpty)
                        Text(l.bookNumber(sequence), style: tt.labelSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w600)),
                      Text(bookTitle, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface)),
                      if (authorName.isNotEmpty && _forkShowAuthor) ...[ // Fork
                        const SizedBox(height: 2),
                        Text(authorName, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                      ],
                      if (duration > 0) ...[
                        const SizedBox(height: 2),
                        Row(children: [
                          Text(formatHm(duration), style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                        ]),
                      ],
                      if (progress > 0 && !isFinished) _forkRowProgress(cs, progress), // Fork
                    ]),
                  ),
                ),
                _forkReadStatus(cs, tt, l, progress: progress, isFinished: isFinished, isSkimmed: isSkimmed), // Fork
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _forkBuildBookCard(ColorScheme cs, TextTheme tt, LibraryProvider lib, Map<String, dynamic> book,
          {bool jumpTarget = true}) =>
      _asJumpTarget(jumpTarget && book['id'] == _jumpTargetId, ListenableBuilder(
        // Only the rows show download state, so only they follow downloads.
        listenable: DownloadService(),
        builder: (context, _) => _bookCard(cs, tt, lib, book),
      ));

  double? _forkEstimateOffsetFor(String bookId) {
    double above = 0;
    for (final key in [_headerKey, _barKey]) {
      final box = key.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize) above += box.size.height;
    }
    const cardExtent = 120.0; // 112 card + 8 gap
    const groupHeaderExtent = 68.0;
    final columns = coverGridCount(context);
    final gridRowExtent = _forkGridRowExtent(seriesTiles: _collapseSeries && _subSeriesList.isNotEmpty) + 10; // Fork: the grid's own rows

    if (!_collapseSeries) {
      final index = _books.indexWhere((b) => b['id'] == bookId);
      if (index < 0) return null;
      return _gridView
          ? above + (index ~/ columns) * gridRowExtent
          : above + index * cardExtent;
    }
    final groups = _buildSubSeriesGroups();
    final standaloneAt = groups.standalone.indexWhere((b) => b['id'] == bookId);
    if (_gridView) {
      var index = groups.subSeries.indexWhere((s) => _subSeriesHolds(s, bookId));
      if (index < 0) {
        if (standaloneAt < 0) return null;
        index = groups.subSeries.length + standaloneAt;
      }
      return above + (index ~/ columns) * gridRowExtent;
    }
    var offset = above;
    for (final series in groups.subSeries) {
      final books = series['books'] as List<Map<String, dynamic>>;
      final at = books.indexWhere((b) => b['id'] == bookId);
      if (at >= 0) return offset + groupHeaderExtent + at * cardExtent;
      offset += groupHeaderExtent;
      if (_expandedSubSeries.contains(series['id'] as String? ?? '')) {
        offset += books.length * cardExtent;
      }
    }
    return standaloneAt < 0 ? null : offset + standaloneAt * cardExtent;
  }

  /// Scrolls to the up next book. Far down a long series it is not built yet,
  /// so this goes to the estimate first and then settles on the real thing.
}
