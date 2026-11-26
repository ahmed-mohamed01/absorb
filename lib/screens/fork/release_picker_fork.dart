part of '../book_request_release_screen.dart';

// Fork: upstream's release picker, searching with BookOrbit's streamed
// release search so each source shows as a small pill under the title: a
// spinner while it is asked, then how many releases it found. Releases show
// as they come in. Extends `_BookRequestReleaseScreenState` and keeps its
// grab, terms and release rows; see FORK_NOTES.md.

class ForkReleasePickerScreen extends BookRequestReleaseScreen {
  /// Says the request goes away again without a pick.
  final bool unpickedNote;

  const ForkReleasePickerScreen({super.key, required super.api, required super.request, this.unpickedNote = false});

  /// Pops with the request once a release is grabbed, else null.
  static Future<BookRequest?> open(
    BuildContext context,
    ApiService api,
    BookRequest request, {
    bool unpickedNote = true,
  }) => Navigator.push<BookRequest>(
    context,
    MaterialPageRoute(
      builder: (_) => ForkReleasePickerScreen(api: api, request: request, unpickedNote: unpickedNote),
    ),
  );

  /// Requests whose grab is still being sent, so a picker that closed
  /// without a result is not taken for "nothing picked" while it lands.
  static final _grabbing = <int>{};

  static bool grabbing(int requestId) => _grabbing.contains(requestId);

  @override
  State<BookRequestReleaseScreen> createState() => _ForkReleasePickerState();
}

class _ForkReleasePickerState extends _BookRequestReleaseScreenState {
  StreamSubscription<ForkReleaseProgress>? _stream;
  List<ForkReleaseSource> _sourceStates = const [];
  bool _streaming = false;

  @override
  void dispose() {
    _stream?.cancel();
    super.dispose();
  }

  @override
  Future<void> _grab(BookRequestRelease release) async {
    final id = widget.request.id;
    ForkReleasePickerScreen._grabbing.add(id);
    try {
      await super._grab(release);
    } finally {
      ForkReleasePickerScreen._grabbing.remove(id);
    }
  }

  @override
  Future<void> _search({bool refresh = false, bool custom = false}) async {
    final api = widget.api;
    if (api is! BookOrbitApiService) return super._search(refresh: refresh, custom: custom);
    FocusManager.instance.primaryFocus?.unfocus();
    // Not awaited: the generation already turns the old search's events away.
    final old = _stream;
    _stream = null;
    unawaited(old?.cancel());
    final generation = ++_generation;
    // The last answer stays on screen until the new search first reports.
    setState(() {
      _loading = _result == null;
      _streaming = true;
      _failed = false;
      _error = null;
    });
    _stream = api
        .forkStreamReleases(
          widget.request.id,
          refresh: refresh,
          terms: custom
              ? (
                  title: _titleCtrl.text,
                  author: _authorCtrl.text,
                  isbn: _isbnCtrl.text.trim().isEmpty ? null : _isbnCtrl.text.trim(),
                )
              : null,
        )
        .listen(
          (p) {
            if (!mounted || generation != _generation) return;
            setState(() {
              _loading = false;
              _result = p.releases;
              _sourceStates = p.sources;
              _streaming = !p.done;
              final r = p.releases;
              if (p.done && !custom) {
                if (r.title.isNotEmpty) _titleCtrl.text = r.title;
                if (r.authors.isNotEmpty) _authorCtrl.text = r.authors.first;
                _isbnCtrl.text = r.isbn ?? '';
              }
            });
          },
          onError: (Object e) {
            debugPrint('[BookOrbit] release stream for request ${widget.request.id}: $e');
            if (!mounted || generation != _generation) return;
            setState(() {
              _loading = false;
              _streaming = false;
              _failed = _result == null;
              // Sources still asking when it broke will not answer now.
              _sourceStates = [
                for (final x in _sourceStates)
                  x.pending
                      ? ForkReleaseSource(id: x.id, name: x.name, color: x.color, ok: false, failure: 'interrupted')
                      : x,
              ];
              _error = e is BookOrbitAdminError && (e.message ?? '').isNotEmpty ? e.message : null;
            });
          },
          onDone: () {
            if (mounted && generation == _generation) setState(() => _streaming = false);
          },
          cancelOnError: true,
        );
  }

  Widget _sourcePills(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final small = tt.labelSmall?.copyWith(fontSize: 10.5, color: cs.onSurfaceVariant);
    final uncovered = forkUncoveredLine(_result?.uncoveredIndexers ?? 0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
      child: Wrap(
        spacing: 5,
        runSpacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final s in _sourceStates)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(6)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(forkIndexerColors[s.color] ?? cs.onSurfaceVariant.toARGB32()),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    s.name,
                    style: small?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(width: 5),
                  if (s.pending)
                    SizedBox(width: 9, height: 9, child: AdaptiveSpinner(strokeWidth: 1.5, color: cs.primary))
                  else
                    Text(
                      forkSourceCount(s),
                      style: small?.copyWith(
                        color: !s.ok
                            ? cs.error
                            : s.count > 0
                            ? Colors.green
                            : cs.onSurfaceVariant.withValues(alpha: 0.75),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
          if (uncovered != null)
            SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(uncovered, style: small?.copyWith(color: cs.onSurfaceVariant.withValues(alpha: 0.75))),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    final result = _result;
    final releases = result == null ? const <BookRequestRelease>[] : sortBookRequestReleases(result.releases, _sort);
    final req = widget.request;
    final sub = [req.title, if (req.authors.isNotEmpty) req.authors.first].join(' · ');
    Widget searching(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 2),
      child: Row(
        children: [
          const SizedBox(width: 16, height: 16, child: AdaptiveSpinner(strokeWidth: 2)),
          const SizedBox(width: 10),
          Text(text, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );
    final nothing = result == null
        ? ''
        : result.configuredIndexers == 0 || result.enabledIndexers == 0
        ? _emptyText(l, result)
        : 'Nothing found for ${req.title}${req.authors.isEmpty ? '' : ' ${req.authors.first}'}. '
              'Try a shorter title, or search again later.';

    // Leaving mid-grab would take the request back while the grab lands.
    return PopScope(
      canPop: _grabbing == null,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 8, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: _grabbing == null ? () => Navigator.pop(context) : null,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Pick a release', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: l.breqSearchAgain,
                      icon: Icon(Icons.refresh_rounded, color: cs.onSurfaceVariant),
                      onPressed: _loading || _streaming ? null : () => _search(refresh: true),
                    ),
                  ],
                ),
              ),
              if (_sourceStates.isNotEmpty) ...[
                _sourcePills(context),
                Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.5)),
              ],
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                  children: [
                    _terms(context),
                    const SizedBox(height: 10),
                    if (_loading)
                      searching(l.breqSearchingIndexers)
                    else if (_failed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Column(
                          children: [
                            Text(
                              _error != null ? l.breqReleasesFailedReason(_error!) : l.breqReleasesFailed,
                              textAlign: TextAlign.center,
                              style: tt.bodyMedium?.copyWith(color: cs.error),
                            ),
                            TextButton(onPressed: _search, child: Text(l.retry)),
                          ],
                        ),
                      ),
                    if (!_loading && result != null) ...[
                      if (releases.isNotEmpty) _sortRow(context),
                      for (final r in releases) _releaseRow(context, r),
                      if (_streaming)
                        searching(releases.isEmpty ? l.breqSearchingIndexers : 'Still searching…')
                      else if (releases.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 2),
                          child: Text(nothing, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                        ),
                    ],
                  ],
                ),
              ),
              if ((widget as ForkReleasePickerScreen).unpickedNote)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5))),
                  ),
                  child: Text(
                    'Nothing is requested until you pick a release. Going back leaves no request behind.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
