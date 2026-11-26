// Fork-owned: the Watchlist's Recent and Upcoming releases as list rows, the
// List choice of the sort sheet's View (WatchlistViewPrefs). Each row has the
// release date, the cover in its shape, title, author and one status chip per
// wanted format; a tap opens the same book sheet as a grid tile. Reached from
// library_books_tab_fork.dart. See FORK_NOTES.md.

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../services/fork/cover_cache.dart';
import '../../services/fork/cover_frame.dart';
import '../../services/fork/watchlist_info.dart';
import '../absorbing_shared.dart' show CoverPlaceholder;
import '../book_detail_sheet.dart';
import 'loading_cover.dart';
import 'watchlist_cover_badges.dart';

/// Whether [items] are Watchlist releases.
bool isWatchlistReleases(List<Map<String, dynamic>> items) =>
    items.isNotEmpty && WatchlistInfo.of(items.first) != null;

/// A Watchlist card's shape: the frame of the cover its Cover setting
/// picked, else [fallback].
double watchlistTileFrame(Map<String, dynamic> item, double fallback) =>
    forkBookFrame(item) ?? fallback;

/// Whether [items] are Watchlist releases the user wants as a list.
bool watchlistShowsList(List<Map<String, dynamic>> items) =>
    WatchlistViewPrefs.view == WatchlistView.list && isWatchlistReleases(items);

/// One [WatchlistReleaseRow] per item in [items], then [trailing] (the
/// loader or retry cell) while there is more to load. [onIndex] runs as each
/// index is built, for loading the next page ahead.
Widget watchlistReleaseList({
  required List<Map<String, dynamic>> items,
  required bool hasMore,
  required Widget Function(BuildContext context) trailing,
  required void Function(int index) onIndex,
}) => SliverList(
  delegate: SliverChildBuilderDelegate((context, index) {
    onIndex(index);
    if (index >= items.length) return trailing(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: WatchlistReleaseRow(
        key: ValueKey(items[index]['id']),
        item: items[index],
      ),
    );
  }, childCount: items.length + (hasMore ? 1 : 0)),
);

class WatchlistReleaseRow extends StatelessWidget {
  final Map<String, dynamic> item;

  const WatchlistReleaseRow({super.key, required this.item});

  static const _months = [
    'JAN',
    'FEB',
    'MAR',
    'APR',
    'MAY',
    'JUN',
    'JUL',
    'AUG',
    'SEP',
    'OCT',
    'NOV',
    'DEC',
  ];

  @override
  Widget build(BuildContext context) {
    final info = WatchlistInfo.of(item);
    if (info == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final itemId = '${item['id'] ?? ''}';
    final metadata = (item['media'] as Map?)?['metadata'] as Map?;
    final title = '${metadata?['title'] ?? ''}';
    final author = '${metadata?['authorName'] ?? ''}';
    final relative = info.cardBadge;
    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: itemId.isEmpty
            ? null
            : () => showBookDetailSheet(context, itemId),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              SizedBox(width: 36, child: _date(context, info)),
              Container(
                width: 1,
                height: 48,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: cs.outlineVariant.withValues(alpha: 0.5),
              ),
              _RowCover(
                item: item,
                itemId: itemId,
                title: title,
                author: author,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: cs.onSurface,
                      ),
                    ),
                    if (author.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final format in info.formats)
                          WatchlistStatusChip(info: info, format: format),
                        // Only the near dates, which read better as "in 7 days"; the
                        // column already shows the rest.
                        if (relative != null && relative.contains('day'))
                          Text(
                            relative,
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The day big with the month under it (and the year when it isn't this
  /// one), or as much of the date as BookOrbit knows.
  Widget _date(BuildContext context, WatchlistInfo info) {
    final cs = Theme.of(context).colorScheme;
    final date = info.cardDate;
    final big = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w700,
      height: 1.1,
      color: cs.onSurface,
    );
    final small = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.5,
      color: cs.onSurfaceVariant,
    );
    final faint = TextStyle(
      fontSize: 9.5,
      color: cs.onSurfaceVariant.withValues(alpha: 0.7),
    );
    if (date == null)
      return Text('TBA', textAlign: TextAlign.center, style: small);
    final thisYear = date.year == DateTime.now().toUtc().year;
    final month = _months[date.month - 1];
    final lines = switch (info.cardPrecision) {
      'year' => [Text('${date.year}', style: big.copyWith(fontSize: 14))],
      'month' => [
        Text(month, style: big.copyWith(fontSize: 14)),
        Text('${date.year}', style: faint),
      ],
      _ => [
        Text('${date.day}', style: big),
        Text(month, style: small),
        if (!thisYear) Text('${date.year}', style: faint),
      ],
    };
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Column(mainAxisSize: MainAxisSize.min, children: lines),
    );
  }
}

/// The row's cover, in the shape the Cover setting gave it, centred in a
/// 48 x 64 slot.
class _RowCover extends StatelessWidget {
  final Map<String, dynamic> item;
  final String itemId, title, author;

  const _RowCover({
    required this.item,
    required this.itemId,
    required this.title,
    required this.author,
  });

  @override
  Widget build(BuildContext context) {
    final lib = context.read<LibraryProvider>();
    final frame = forkBookFrame(item) ?? 1.0;
    final url = lib.getCoverUrl(itemId, width: 400, coverRatio: frame);
    final height = frame < 1.0 ? 64.0 : 48.0;
    final width = height * frame;
    final placeholder = CoverPlaceholder(title: title, author: author);
    return SizedBox(
      width: 48,
      height: 64,
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            width: width,
            height: height,
            child: url == null
                ? placeholder
                : CachedNetworkImage(
                    imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                    imageUrl: url,
                    cacheKey: CoverCache.keyFor(url),
                    httpHeaders: lib.mediaHeaders,
                    fit: BoxFit.cover,
                    memCacheWidth:
                        (width * MediaQuery.devicePixelRatioOf(context))
                            .round(),
                    fadeInDuration: Duration.zero,
                    fadeOutDuration: Duration.zero,
                    placeholder: (_, __) => const ForkLoadingCover(),
                    errorWidget: (_, __, ___) => placeholder,
                  ),
          ),
        ),
      ),
    );
  }
}

/// A format's status as a small chip: its icon and a word, in the colours
/// of [WatchlistFormatTile] (dashed while it isn't here yet).
class WatchlistStatusChip extends StatelessWidget {
  final WatchlistInfo info;
  final String format;

  const WatchlistStatusChip({
    super.key,
    required this.info,
    required this.format,
  });

  @override
  Widget build(BuildContext context) {
    final audio = format == 'audiobook';
    final status = info.formatStatus(format);
    final (label, color, dashed, filled) = switch (status) {
      'owned' => (
        'Owned',
        audio ? watchlistOwnedAudio : watchlistOwnedEbook,
        false,
        true,
      ),
      'downloading' => (
        info.requestProgress(format) != null
            ? '${info.requestProgress(format)}%'
            : 'Downloading',
        watchlistUpcoming,
        false,
        false,
      ),
      'importing' => ('Importing', watchlistUpcoming, false, false),
      'queued' => ('Queued', watchlistUpcoming, false, false),
      'upcoming' => ('Upcoming', watchlistUpcoming, true, false),
      'unannounced' => ('?', Colors.white54, false, false),
      'not_watching' => ('Not watching', Colors.white54, false, false),
      'needs_choice' => ('Choose', watchlistMissing, false, false),
      'failed' => ('Failed', watchlistMissing, false, false),
      _ => ('Missing', watchlistMissing, true, false),
    };
    final fg = filled ? Colors.white : color;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            audio ? Icons.headphones_rounded : Icons.menu_book_rounded,
            size: 12,
            color: fg,
          ),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: fg,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
    if (dashed) {
      return CustomPaint(
        painter: WatchlistDashedBorder(color: color, radius: 6, strokeWidth: 1),
        child: content,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? color : null,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: filled ? color : color.withValues(alpha: 0.8),
        ),
      ),
      child: content,
    );
  }
}
