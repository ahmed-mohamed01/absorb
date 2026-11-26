// Fork-owned: the sort sheet for the Watchlist's Releases grid, with the
// status filter. The server sorts releases only by date, title or author, so
// the library sort sheet's other choices would all fall back to date. The
// sort is the shown view's own; the status filter is shared by both views.
// library_screen.dart opens this instead for the Watchlist. See FORK_NOTES.md.

import 'package:flutter/material.dart';
import 'theme/backdrop.dart' show forkPanelDecoration; // Fork

import '../../screens/library_screen.dart';
import '../../services/api_service.dart';
import '../../services/fork/watchlist_view_prefs.dart';
import '../library_sort_filter_sheet.dart';
import '../tints.dart';
import 'segmented.dart';

enum WatchlistSort { date, title, author }

/// The Releases grid sort for this app session, one per view
/// ([WatchlistReleaseFilter.when]): switching views brings that view's sort
/// back. The library sort is one setting for every library, so the Watchlist
/// keeps its own and does not write over it.
class WatchlistSortChoice {
  static final _byView = {
    WatchlistWhen.upcoming: (sort: WatchlistSort.date, desc: false),
    WatchlistWhen.outNow: (sort: WatchlistSort.date, desc: true),
  };

  static WatchlistSort get sort => _byView[WatchlistReleaseFilter.when]!.sort;
  static set sort(WatchlistSort value) => _byView[WatchlistReleaseFilter.when] = (sort: value, desc: desc);

  static bool get desc => _byView[WatchlistReleaseFilter.when]!.desc;
  static set desc(bool value) => _byView[WatchlistReleaseFilter.when] = (sort: sort, desc: value);

  /// Names A to Z; dates soonest first in Upcoming, newest first in Recent.
  static bool defaultDesc(WatchlistSort sort) =>
      sort == WatchlistSort.date && WatchlistReleaseFilter.when == WatchlistWhen.outNow;

  /// The library sort that sends the matching `sort` key to the items route.
  static LibrarySort get librarySort => switch (sort) {
        WatchlistSort.date => LibrarySort.recentlyAdded,
        WatchlistSort.title => LibrarySort.alphabetical,
        WatchlistSort.author => LibrarySort.authorName,
      };

  static bool get asc => !desc;
}

/// Opens the sheet; [onChanged] runs after every change, with
/// [WatchlistSortChoice] already updated. A View or Cover change runs
/// [onLook] instead when given: it only redraws the loaded cards.
Future<void> showWatchlistSortSheet(BuildContext context, {required VoidCallback onChanged, VoidCallback? onLook}) {
  return showModalBottomSheet( // Fork
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _WatchlistSortSheet(onChanged: onChanged, onLook: onLook),
  );
}

class _WatchlistSortSheet extends StatefulWidget {
  final VoidCallback onChanged;
  final VoidCallback? onLook;

  const _WatchlistSortSheet({required this.onChanged, this.onLook});

  @override
  State<_WatchlistSortSheet> createState() => _WatchlistSortSheetState();
}

class _WatchlistSortSheetState extends State<_WatchlistSortSheet> {
  static const _options = [
    (WatchlistSort.date, 'Date', Icons.event_rounded),
    (WatchlistSort.title, 'Title', Icons.sort_by_alpha_rounded),
    (WatchlistSort.author, 'Author', Icons.person_rounded),
  ];

  static const _statusIcons = {
    'missing': Icons.remove_circle_outline_rounded,
    'upcoming': Icons.schedule_rounded,
    'in_progress': Icons.downloading_rounded,
    'needs_attention': Icons.error_outline_rounded,
    'in_library': Icons.library_books_rounded,
  };

  int _tab = 0;

  /// As the Library sheet: a new sort takes its natural direction, and the
  /// chosen one again flips it. The sheet stays open, the grid updating
  /// behind it.
  void _pick(WatchlistSort sort) {
    setState(() {
      if (sort == WatchlistSortChoice.sort) {
        WatchlistSortChoice.desc = !WatchlistSortChoice.desc;
      } else {
        WatchlistSortChoice.sort = sort;
        WatchlistSortChoice.desc = WatchlistSortChoice.defaultDesc(sort);
      }
    });
    widget.onChanged();
  }

  void _toggleStatus(String status) {
    setState(() {
      final next = {...WatchlistReleaseFilter.status};
      if (!next.remove(status)) next.add(status);
      WatchlistReleaseFilter.status = next;
    });
    widget.onChanged();
  }

  // The setters change the choice before they save it, so the rebuild and
  // the redraw already see it.
  void _setView(WatchlistView view) {
    WatchlistViewPrefs.setView(view);
    setState(() {});
    (widget.onLook ?? widget.onChanged)();
  }

  void _setCover(WatchlistCover cover) {
    WatchlistViewPrefs.setCover(cover);
    setState(() {});
    (widget.onLook ?? widget.onChanged)();
  }

  Widget _labelled(ColorScheme cs, String label, Widget control) => Row(children: [
        SizedBox(
          width: 68,
          child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: cs.onSurface)),
        ),
        Expanded(child: control),
      ]);

  Widget _viewTab(ColorScheme cs) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _labelled(
            cs,
            'Layout',
            ForkSegmented<WatchlistView>(
              segments: const [
                ForkSegment(WatchlistView.grid, 'Grid', icon: Icons.grid_view_rounded),
                ForkSegment(WatchlistView.list, 'List', icon: Icons.view_list_rounded),
              ],
              selected: WatchlistViewPrefs.view,
              onChanged: _setView,
            ),
          ),
          const SizedBox(height: 10),
          _labelled(
            cs,
            'Cover',
            ForkSegmented<WatchlistCover>(
              segments: const [
                ForkSegment(WatchlistCover.primary, 'Primary'),
                ForkSegment(WatchlistCover.ebook, 'Ebook'),
                ForkSegment(WatchlistCover.audiobook, 'Audiobook'),
              ],
              selected: WatchlistViewPrefs.cover,
              onChanged: _setCover,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            switch (WatchlistViewPrefs.cover) {
              WatchlistCover.primary => 'The ebook cover when only the ebook is wanted, else the audiobook cover.',
              WatchlistCover.ebook => 'Every release in its ebook cover.',
              WatchlistCover.audiobook => 'Every release in its audiobook cover.',
            },
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ],
      );

  Widget _directionChip(ColorScheme cs) {
    final desc = WatchlistSortChoice.desc;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
          color: cs.primary.withValues(alpha: Tints.soft), borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(desc ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 14, color: cs.primary),
        const SizedBox(width: 4),
        Text(desc ? 'DESC' : 'ASC', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cs.primary)),
      ]),
    );
  }

  Widget _sortTab(ColorScheme cs) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (sort, label, icon) in _options)
            SheetOption(
              icon: icon,
              label: label,
              selected: sort == WatchlistSortChoice.sort,
              selectedColor: cs.primary,
              trailing: sort == WatchlistSortChoice.sort ? _directionChip(cs) : null,
              onTap: () => _pick(sort),
            ),
        ],
      );

  Widget _statusRow(ColorScheme cs, String status, String label) {
    final on = WatchlistReleaseFilter.status.contains(status);
    return GestureDetector(
      onTap: () => _toggleStatus(status),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        margin: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          color: on ? cs.primary.withValues(alpha: Tints.soft) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Icon(_statusIcons[status] ?? Icons.label_rounded, size: 20, color: on ? cs.primary : cs.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    color: on ? cs.primary : cs.onSurface)),
          ),
          Switch(value: on, onChanged: (_) => _toggleStatus(status), activeThumbColor: cs.primary),
        ]),
      ),
    );
  }

  Widget _showTab(ColorScheme cs) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (status, label) in WatchlistReleaseFilter.options) _statusRow(cs, status, label),
          const SizedBox(height: 4),
          Text(
            WatchlistReleaseFilter.status.isEmpty
                ? 'Showing everything BookOrbit watches in this window, owned books included.'
                : 'Showing only the picked kinds.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final picked = WatchlistReleaseFilter.status.length;
    return Container(
      decoration: forkPanelDecoration(context, BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      )), // Fork
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(context).viewPadding.bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 16),
            ForkSegmented<int>(
              segments: [
                const ForkSegment(0, 'Sort', icon: Icons.sort_rounded),
                ForkSegment(1, 'Show', icon: Icons.filter_list_rounded, count: picked == 0 ? null : picked),
                const ForkSegment(2, 'View', icon: Icons.view_module_rounded),
              ],
              selected: _tab,
              onChanged: (tab) => setState(() => _tab = tab),
            ),
            const SizedBox(height: 12),
            // All tabs stay laid out, so the sheet keeps the tallest one's
            // height and nothing jumps when switching.
            IndexedStack(index: _tab, sizing: StackFit.loose, children: [_sortTab(cs), _showTab(cs), _viewTab(cs)]),
          ],
        ),
      ),
    );
  }
}
