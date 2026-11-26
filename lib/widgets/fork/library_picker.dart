// Fork-owned: the library picker sheet's body as redesigned in October 2026:
// a left-aligned title, one rounded row per library with the server's own
// icon (library_icon.dart) and its book count under the name, the selected
// row filled in the accent with a check, and BookOrbit's tools (Book Dock,
// Watchlist) under a divider with their own lines (files to review; followed
// authors and upcoming releases, with the needs-you pill). The Book Dock's
// counts and the upcoming count are read when the sheet opens. Book requests
// sit between the Watchlist and the Book Dock when the user may request, with
// the count of their requests under the name.
// library_picker_sheet.dart builds it through [forkLibraryPicker]. Plain
// English text. See FORK_NOTES.md.
import 'package:flutter/material.dart';
import 'theme/backdrop.dart' show forkPanelDecoration; // Fork
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../screens/book_requests_screen.dart';
import '../../services/api_service.dart';
import '../../services/fork/requests_library.dart';
import 'library_icon.dart';
import 'library_picker_model.dart';
import 'watchlist_picker_badge.dart';

/// The sheet body for `showLibraryPickerSheet`: [libraries] are the rows in
/// order. Picking one closes the sheet and switches the Library tab to it
/// the way the picker always has.
Widget forkLibraryPicker(
  BuildContext ctx,
  List<Map<String, dynamic>> libraries,
  LibraryProvider lib, {
  required AppLocalizations l,
}) {
  final auth = ctx.read<AuthProvider>();
  final api = auth.apiService;
  final account = ForkRequestsLibrary.accountOf(auth.serverUrl, auth.userId);
  final requests = ForkRequestsLibrary.instance;
  // While the Library shows Book requests, their row is the selected one.
  final inRequests = api is BookOrbitApiService && requests.showsFor(account);
  return ForkLibraryPicker(
    libraries: libraries,
    title: l.selectLibrary,
    fallbackName: l.libraryFallback,
    isSelected: (library) => !inRequests && library['id'] == lib.selectedLibraryId,
    onPick: (library, selected) {
      Navigator.pop(ctx);
      // A new library leaves the requests once it is selected (the Library
      // listens), so the old one never shows in between.
      if (library['id'] != lib.selectedLibraryId) {
        lib.selectLibrary(library['id'] as String);
      } else {
        requests.close();
      }
    },
    dockSummary: api is BookOrbitApiService ? api.forkDockSummary : null,
    watchlistUpcoming: api is BookOrbitApiService ? api.forkWatchlistUpcoming : null,
    requestsTitle: l.breqTitle,
    requestsAccount: account,
    requestsSelected: inRequests,
    canRequest: api is BookOrbitApiService
        ? () async {
            final on = await api.forkCanRequestBooks();
            // Read ahead, so the requests are ready by the time the row is tapped.
            if (on == true) forkPreloadRequests(api, account).ignore();
            return on;
          }
        : null,
    requestCount: api == null ? null : () async => (await api.bookRequests(limit: 1))?.total,
    onRequests: () {
      // The sheet's context goes away once it closes, so open from the navigator's.
      final nav = Navigator.of(ctx);
      nav.pop();
      if (!inRequests) BookRequestsScreen.open(nav.context, openList: true);
    },
  );
}

/// The picker's rows, free of providers so a test can pump it on its own.
class ForkLibraryPicker extends StatefulWidget {
  const ForkLibraryPicker({
    super.key,
    required this.libraries,
    required this.title,
    required this.isSelected,
    required this.onPick,
    this.fallbackName = 'Library',
    this.dockSummary,
    this.watchlistUpcoming,
    this.requestsTitle = 'Book requests',
    this.requestsAccount = '',
    this.requestsSelected = false,
    this.canRequest,
    this.requestCount,
    this.onRequests,
  });

  final List<Map<String, dynamic>> libraries;
  final String title;
  final String fallbackName;
  final bool Function(Map<String, dynamic> library) isSelected;

  /// Called with the tapped row and whether it was already the selected one.
  final void Function(Map<String, dynamic> library, bool selected) onPick;

  /// Reads BookOrbit's Book Dock summary for the line under its row; asked
  /// once when the sheet opens, and only when a Book Dock row is listed.
  final Future<Map<String, dynamic>?> Function()? dockSummary;

  /// Reads BookOrbit's count of upcoming Watchlist releases for the line
  /// under its row; asked once when the sheet opens, only with a Watchlist row.
  final Future<int?> Function()? watchlistUpcoming;

  /// The Book requests row's name.
  final String requestsTitle;

  /// Who is signed in, so the last answer of [canRequest] is remembered per
  /// account.
  final String requestsAccount;

  /// Whether the Library is showing Book requests, so their row is the
  /// selected one.
  final bool requestsSelected;

  /// Whether the user may request books; asked once when the sheet opens.
  /// The Book requests row shows only while this is true. Null means it could
  /// not be told (offline), and the last answer for the account stands.
  final Future<bool?> Function()? canRequest;

  /// Reads how many requests the user has made, for the line under the Book
  /// requests row; asked once the user is known to be able to request. Null
  /// when it could not be read, leaving the row without a line.
  final Future<int?> Function()? requestCount;

  /// Called when the Book requests row is tapped.
  final VoidCallback? onRequests;

  @override
  State<ForkLibraryPicker> createState() => _ForkLibraryPickerState();
}

class _ForkLibraryPickerState extends State<ForkLibraryPicker> {
  Map<String, dynamic>? _dock;
  int? _upcoming;
  // The last answer of canRequest for each account, kept between openings so
  // the row is there from the first frame instead of pushing the Book Dock down.
  static final _canRequestByAccount = <String, bool>{};
  late bool _requests = _canRequestByAccount[widget.requestsAccount] == true &&
      widget.canRequest != null &&
      widget.onRequests != null;
  int? _requestCount;

  @override
  void initState() {
    super.initState();
    final dock = widget.dockSummary;
    if (dock != null && widget.libraries.any((l) => l['bookDock'] == true)) {
      dock().then((summary) {
        if (mounted && summary != null) setState(() => _dock = summary);
      });
    }
    final upcoming = widget.watchlistUpcoming;
    if (upcoming != null && widget.libraries.any((l) => l['watchlist'] == true)) {
      upcoming().then((n) {
        if (mounted && n != null) setState(() => _upcoming = n);
      });
    }
    final canRequest = widget.canRequest;
    if (canRequest != null && widget.onRequests != null) {
      canRequest().then((answer) {
        if (answer == null) return;
        final on = answer;
        _canRequestByAccount[widget.requestsAccount] = on;
        if (mounted && on != _requests) setState(() => _requests = on);
        if (!on) return;
        widget.requestCount?.call().then((n) {
          if (mounted && n != null) setState(() => _requestCount = n);
        }, onError: (_) {});
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final groups = libraryPickerGroups(widget.libraries);
    // The tools keep the server's order, with Book requests slotted in
    // between the Watchlist and the Book Dock (after the first of them).
    final tools = <Widget>[for (final library in groups.tools) _row(context, library)];
    if (_requests) {
      final at = groups.tools.indexWhere((l) => l['watchlist'] == true || l['bookDock'] == true);
      tools.insert(at < 0 ? tools.length : at + 1, _requestsRow(context));
    }
    final bottomPad = MediaQuery.of(context).viewPadding.bottom;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
      decoration: forkPanelDecoration(context, BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      )), // Fork
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: cs.onSurfaceVariant.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(widget.title, style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(12, 0, 12, bottomPad + 16),
              children: [
                for (final library in groups.libraries) _row(context, library),
                if (tools.isNotEmpty) ...[
                  Padding(
                    key: const ValueKey('fork-picker-divider'),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Divider(height: 1, thickness: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
                  ),
                  ...tools,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _requestsRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _tile(
      context,
      key: const ValueKey('fork-picker-requests'),
      icon: Icon(Icons.playlist_add_rounded, size: 24, color: cs.primary),
      title: Text(widget.requestsTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: bookRequestsSubtitle(_requestCount),
      selected: widget.requestsSelected,
      onTap: widget.onRequests!,
    );
  }

  Widget _row(BuildContext context, Map<String, dynamic> library) {
    final cs = Theme.of(context).colorScheme;
    final name = library['name'] as String? ?? widget.fallbackName;
    final selected = widget.isSelected(library);
    return _tile(
      context,
      icon: ForkLibraryIcon(library: library, size: 24, color: cs.primary),
      title: watchlistPickerTitle(library, name) ?? Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: libraryPickerSubtitle(library, dockSummary: _dock, watchlistUpcoming: _upcoming),
      selected: selected,
      onTap: () => widget.onPick(library, selected),
    );
  }

  /// One picker row: [icon], [title] with an optional [subtitle] under it,
  /// filled in the accent with a check when [selected].
  Widget _tile(
    BuildContext context, {
    Key? key,
    required Widget icon,
    required Widget title,
    String? subtitle,
    bool selected = false,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? cs.primary.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                SizedBox(width: 28, height: 28, child: Center(child: icon)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DefaultTextStyle.merge(
                        style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface),
                        child: title,
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 12),
                  Icon(Icons.check_rounded, color: cs.primary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
