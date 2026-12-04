part of '../book_requests_screen.dart';

// Fork: the Book requests views shown in the Library (ForkRequestsLibrary)
// instead of on their own pushed screen: the fork's search and lists, built
// on upstream's (requests_search_fork.dart, requests_list_fork.dart). The
// Library's floating pills pick which one shows, so this has no tab bar and
// no close button. See FORK_NOTES.md.

// Each account's request setup, read once and kept so the next visit shows
// at once.
final _forkSetups = <String, BookRequestSetup>{};
final _forkSetupLoads = <String, Future<BookRequestSetup>>{};

/// Reads [account]'s request setup ahead of a visit (the library picker does,
/// once it shows the Book requests row), so the pills and lists are ready.
Future<BookRequestSetup> forkPreloadRequests(ApiService api, String account) {
  final have = _forkSetups[account];
  if (have != null) return Future.value(have);
  return _forkSetupLoads[account] ??= loadBookRequestSetup(api)
      .then((setup) {
        final s = (
          access: setup.access,
          libraries: setup.libraries,
          defaults: {
            for (final entry in setup.defaults.entries)
              if (!api.forkIsReadOnlyLibrary(entry.value))
                entry.key: entry.value,
          },
        );
        // An offline read says "no access" or has no libraries; keep only a
        // whole answer, so the next visit asks again.
        if (s.access.canRequest && s.libraries.isNotEmpty)
          _forkSetups[account] = s;
        return s;
      })
      .whenComplete(() {
        _forkSetupLoads.remove(account);
      });
}

/// The cached setup for [account], if it has been read.
BookRequestSetup? forkCachedRequestSetup(String account) => _forkSetups[account];

/// Room the request lists keep under their last row, clear of the Library's
/// floating pills and the mini player; 0 on upstream's own screen.
double _forkListBottom(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_ForkRequestsInset>()?.bottom ?? 0;

class _ForkRequestsInset extends InheritedWidget {
  final double bottom;

  const _ForkRequestsInset({required this.bottom, required super.child});

  @override
  bool updateShouldNotify(_ForkRequestsInset old) => bottom != old.bottom;
}

/// One request view, picked by [tab] (0 the search, 1 the user's requests,
/// 2 everyone's), with the lists kept alive once visited.
class ForkRequestsView extends StatefulWidget {
  final ApiService api;
  final String account;
  final int tab;
  final String query;
  final int queryGen;

  /// Bumped to open the shown view's settings.
  final int sheetGen;

  /// Called with the Mine and All totals whenever they are read.
  final void Function(ForkRequestTotals totals)? onTotals;

  /// Room under the lists' last rows.
  final double bottomInset;

  /// Called once the user's rights are read.
  final void Function(BookRequestAccess access)? onAccess;

  const ForkRequestsView({
    super.key,
    required this.api,
    required this.account,
    required this.tab,
    this.query = '',
    this.queryGen = 0,
    this.sheetGen = 0,
    this.onTotals,
    this.bottomInset = 0,
    this.onAccess,
  });

  @override
  State<ForkRequestsView> createState() => _ForkRequestsViewState();
}

class _ForkRequestsViewState extends State<ForkRequestsView> {
  late BookRequestSetup? _setup = forkCachedRequestSetup(widget.account);
  // Asks the search to open its settings when bumped.
  int _searchAsk = 0;
  final _mine = GlobalKey<_RequestListState>();
  final _all = GlobalKey<_RequestListState>();
  // Views built so far; the rest wait for their first visit, as a TabBarView
  // would build them.
  final Set<int> _built = {};

  @override
  void initState() {
    super.initState();
    final setup = _setup;
    if (setup != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onAccess?.call(setup.access);
      });
    } else {
      _load();
    }
    _readTotals();
  }

  Future<void> _load() async {
    final setup = await forkPreloadRequests(widget.api, widget.account);
    if (!mounted) return;
    setState(() => _setup = setup);
    widget.onAccess?.call(setup.access);
  }

  @override
  void didUpdateWidget(ForkRequestsView old) {
    super.didUpdateWidget(old);
    if (widget.sheetGen == old.sheetGen) return;
    final tab = widget.tab == 2 && _setup?.access.canManage != true ? 1 : widget.tab;
    if (tab == 0) {
      _searchAsk++;
      return;
    }
    // Not mid-build: a sheet is a new route.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shown = (tab == 1 ? _mine : _all).currentState;
      if (mounted && shown is _ForkRequestListState) shown.openViewSheet();
    });
  }

  Future<void> _readTotals() async {
    final api = widget.api;
    if (api is! BookOrbitApiService) return;
    final totals = await api.forkRequestTotals();
    if (mounted && totals != null) widget.onTotals?.call(totals);
  }

  void _changed() {
    _mine.currentState?.reload(quiet: true);
    _all.currentState?.reload(quiet: true);
    _readTotals();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    final setup = _setup;
    if (setup == null) return const Center(child: AdaptiveSpinner(strokeWidth: 2));
    final access = setup.access;
    if (!access.canRequest) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(l.breqNoAccess,
              textAlign: TextAlign.center, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ),
      );
    }
    final tab = widget.tab == 2 && !access.canManage ? 1 : widget.tab;
    _built.add(tab);
    Widget lazy(int i, Widget Function() view) => _built.contains(i) ? view() : const SizedBox.shrink();
    return _ForkRequestsInset(
      bottom: widget.bottomInset,
      child: IndexedStack(
        index: tab,
        sizing: StackFit.expand,
        children: [
          lazy(
            0,
            // A new query starts the search again.
            () => KeyedSubtree(
              key: ValueKey('fork-request-search-${widget.queryGen}'),
              child: _ForkRequestSearch(
                settingsAsk: _searchAsk,
                api: widget.api,
                access: access,
                libraries: setup.libraries,
                defaults: setup.defaults,
                initialQuery: widget.query,
                onRequested: _changed,
              ),
            ),
          ),
          lazy(
            1,
            () => _ForkRequestList(
              key: _mine,
              api: widget.api,
              access: access,
              all: false,
              libraries: setup.libraries,
              defaults: setup.defaults,
              onChanged: () {
                _all.currentState?.reload(quiet: true);
                _readTotals();
              },
            ),
          ),
          if (access.canManage)
            lazy(
              2,
              () => _ForkRequestList(
                key: _all,
                api: widget.api,
                access: access,
                all: true,
                libraries: setup.libraries,
                defaults: setup.defaults,
                onChanged: () {
                  _mine.currentState?.reload(quiet: true);
                  _readTotals();
                },
              ),
            ),
        ],
      ),
    );
  }
}
