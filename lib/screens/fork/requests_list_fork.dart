part of '../book_requests_screen.dart';

// Fork: the Library's "Mine" and "All" views. Upstream's request list and
// its actions, read through BookOrbit's views (Needs action, In progress,
// Finished, Closed, Hidden), sorts, search and requester filter, with a
// two-format request as one row. Tapping the shown pill again opens the
// view and sort sheet; a row opens the request's details, which step
// through the list. Extends upstream's `_RequestListState`; see
// FORK_NOTES.md.

class _ForkRequestList extends _RequestList {
  const _ForkRequestList({
    super.key,
    required super.api,
    required super.access,
    required super.all,
    required super.libraries,
    required super.defaults,
    required super.onChanged,
  });

  @override
  State<_RequestList> createState() => _ForkRequestListState();
}

class _ForkRequestListState extends _RequestListState {
  // Managers come to everyone's requests to act on them.
  late ForkRequestView _view = widget.all ? ForkRequestView.needsAction : ForkRequestView.everything;
  ForkRequestSort _sort = ForkRequestSort.requested;
  final _queryCtrl = TextEditingController();
  Timer? _queryWait;
  int? _requester;
  List<ForkRequester> _requesters = const [];
  ForkRequestViewCounts? _counts;

  BookOrbitApiService? get _bo => widget.api is BookOrbitApiService ? widget.api as BookOrbitApiService : null;

  @override
  void initState() {
    super.initState();
    final bo = _bo;
    if (widget.all && bo != null) {
      bo.forkRequesters().then((list) {
        if (mounted) setState(() => _requesters = list);
      });
    }
  }

  @override
  void dispose() {
    _queryWait?.cancel();
    _queryCtrl.dispose();
    super.dispose();
  }

  @override
  Future<void> reload({bool quiet = false}) async {
    final bo = _bo;
    if (bo == null) return super.reload(quiet: quiet);
    final generation = ++_generation;
    _showHidden = _view == ForkRequestView.hidden;
    if (!quiet) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    // A quiet refresh covers everything already loaded, in one go.
    // Whole pages only: Load more asks for the page after these by number.
    const size = _RequestListState._pageSize;
    final limit = quiet
        ? math.min(100 ~/ size * size, math.max(size, (_items.length + size - 1) ~/ size * size))
        : size;
    final answers = await Future.wait<Object?>([
      bo.forkRequestPage(
        all: widget.all,
        limit: limit,
        view: _view,
        sort: _sort,
        q: _queryCtrl.text,
        requesterUserId: _requester,
      ),
      bo.forkRequestViewCounts(all: widget.all, q: _queryCtrl.text, requesterUserId: _requester),
    ]);
    if (!mounted || generation != _generation) return;
    final page = answers[0] as ({List<BookRequest> items, int total})?;
    setState(() {
      _loading = false;
      _counts = answers[1] as ForkRequestViewCounts? ?? _counts;
      if (page == null) {
        if (!quiet) _failed = true;
      } else {
        _items = page.items;
        _total = page.total;
        _pages = (page.items.length / _RequestListState._pageSize).ceil().clamp(1, 1 << 20);
      }
    });
    _schedulePoll();
  }

  @override
  Future<void> _loadMore() async {
    final bo = _bo;
    if (bo == null) return super._loadMore();
    setState(() => _loadingMore = true);
    final generation = _generation;
    final page = await bo.forkRequestPage(
      all: widget.all,
      page: _pages + 1,
      limit: _RequestListState._pageSize,
      view: _view,
      sort: _sort,
      q: _queryCtrl.text,
      requesterUserId: _requester,
    );
    if (!mounted) return;
    // A reload started meanwhile owns the list; only drop the spinner.
    if (generation != _generation) {
      setState(() => _loadingMore = false);
      return;
    }
    setState(() {
      _loadingMore = false;
      if (page != null) {
        final seen = {for (final r in _items) r.id};
        _items = [..._items, ...page.items.where((r) => !seen.contains(r.id))];
        _total = page.total;
        _pages++;
      }
    });
  }

  /// Upstream looks at each row's lead request only; a paired row's other
  /// format may be the one still downloading.
  @override
  void _schedulePoll() {
    if (_bo == null) return super._schedulePoll();
    _poll?.cancel();
    if (!_items.any((r) => _halves(r).any((h) => isBookRequestWorking(h.status)))) return;
    _poll = Timer(const Duration(seconds: 8), () {
      if (mounted) reload(quiet: true);
    });
  }

  @override
  void _replace(BookRequest updated) {
    for (var i = 0; i < _items.length; i++) {
      final r = _items[i];
      if (r.id == updated.id) {
        // Keep the other format a paired row carries.
        final companion = r.raw['companion'];
        _items[i] = BookRequest({
          ...updated.raw,
          if (companion != null && updated.raw['companion'] == null) 'companion': companion,
        });
        return;
      }
      final c = _companionOf(r);
      if (c != null && c.id == updated.id) {
        _items[i] = BookRequest({...r.raw, 'companion': updated.raw});
        return;
      }
    }
  }

  @override
  Future<BookRequest?> _act(BookRequest r, BookRequestAction action) async {
    final done = await super._act(r, action);
    // Views and counts move with the request.
    if (done != null && mounted) reload(quiet: true);
    return done;
  }

  @override
  Future<void> _findRelease(BookRequest r) async {
    final updated = await ForkReleasePickerScreen.open(context, widget.api, r, unpickedNote: false);
    if (!mounted || updated == null) return;
    setState(() => _replace(updated));
    widget.onChanged();
    reload(quiet: true);
  }

  static BookRequest? _companionOf(BookRequest r) {
    final c = r.raw['companion'];
    return c is Map && c['id'] is num ? BookRequest(Map<String, dynamic>.from(c)) : null;
  }

  /// The halves of a row: one request, or a pair led by its e-book.
  List<BookRequest> _halves(BookRequest r) => [r, ?_companionOf(r)];

  void _queryChanged(String _) {
    _queryWait?.cancel();
    _queryWait = Timer(const Duration(milliseconds: 350), () {
      if (mounted) reload(quiet: true);
    });
  }

  /// Opens the view, sort and (on All) requester choices.
  Future<void> openViewSheet() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final cs = Theme.of(ctx).colorScheme;
          final tt = Theme.of(ctx).textTheme;
          void pick(VoidCallback f) {
            setState(f);
            setSheet(() {});
            reload();
          }

          Widget section(String text, {double top = 14}) => Padding(
            padding: EdgeInsets.only(top: top, bottom: 6, left: 2),
            child: Text(
              text.toUpperCase(),
              style: tt.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
              ),
            ),
          );
          Widget option(String label, {String? trailing, required bool on, required VoidCallback onTap}) => Material(
            color: on ? cs.surfaceContainerHigh : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: on ? null : onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                child: Row(
                  children: [
                    Expanded(child: Text(label, style: tt.bodyMedium)),
                    if (trailing != null)
                      Text(
                        trailing,
                        style: tt.labelSmall?.copyWith(
                          color: on ? cs.primary : cs.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    if (on) ...[const SizedBox(width: 8), Icon(Icons.check_rounded, size: 16, color: cs.primary)],
                  ],
                ),
              ),
            ),
          );
          return Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  section('Show', top: 0),
                  for (final v in ForkRequestView.values)
                    option(
                      v.label,
                      trailing: _counts == null ? null : '${_counts!.of(v)}',
                      on: _view == v,
                      onTap: () => pick(() => _view = v),
                    ),
                  section('Sort'),
                  for (final s in ForkRequestSort.values)
                    option(
                      s.label,
                      trailing: _sort == s ? s.line : null,
                      on: _sort == s,
                      onTap: () => pick(() => _sort = s),
                    ),
                  if (widget.all && _requesters.isNotEmpty) ...[
                    section('Requester'),
                    _forkDropdown<int?>(
                      ctx,
                      value: _requester,
                      items: [
                        (value: null, text: 'Everyone'),
                        for (final r in _requesters) (value: r.id, text: r.name),
                      ],
                      onChanged: (v) => pick(() => _requester = v),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Replaces upstream's build, so its keep-alive step is taken here.
  @override
  Widget build(BuildContext context) {
    if (_bo == null) return super.build(context);
    updateKeepAlive();
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final head = <Widget>[
      TextField(
        controller: _queryCtrl,
        onChanged: _queryChanged,
        textInputAction: TextInputAction.search,
        decoration: _forkFieldDecoration(
          context,
          hint: 'Search requests',
          prefix: Icon(Icons.search_rounded, size: 18, color: cs.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 10),
      Semantics(
        button: true,
        label: 'View and sort',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: openViewSheet,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 9),
            child: Row(
              children: [
                Expanded(
                  child: Text('${_view.label} · $_total', style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                ),
                Text(_sort.line, style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    ];

    Widget body;
    if (_loading) {
      body = const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: AdaptiveSpinner(strokeWidth: 2)),
      );
    } else if (_failed) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            Text(l.breqLoadFailed, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            TextButton(onPressed: reload, child: Text(l.retry)),
          ],
        ),
      );
    } else if (_items.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text(
          _view == ForkRequestView.everything && _queryCtrl.text.trim().isEmpty
              ? (widget.all ? l.breqAllEmpty : l.breqMineEmpty)
              : 'Nothing in this view.',
          textAlign: TextAlign.center,
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      );
    } else {
      body = Column(
        children: [
          for (var i = 0; i < _items.length; i++) _forkRow(context, i),
          if (_items.length < _total)
            Center(
              child: _loadingMore
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 22, height: 22, child: AdaptiveSpinner(strokeWidth: 2)),
                    )
                  : TextButton(onPressed: _loadMore, child: Text(l.breqLoadMore)),
            ),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: () => reload(quiet: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(14, 4, 14, 32 + _forkListBottom(context)),
        children: [...head, body],
      ),
    );
  }

  /// A half's state as a tag; [kind] names the format on a paired row.
  Widget _halfTag(AppLocalizations l, ColorScheme cs, BookRequest r, {bool named = false}) {
    final kind = _kindLabel(l, r.mediaKind);
    final String text;
    if (r.status == 'available') {
      text = named ? '$kind ✓' : _statusLabel(l, r.status);
    } else if (r.status == 'downloading' && r.download != null) {
      text = '${named ? '$kind ' : ''}${r.download!.progressPercent.round()}%';
    } else {
      text = named ? '$kind · ${_statusLabel(l, r.status)}' : _statusLabel(l, r.status);
    }
    return _tag(text, _statusColor(cs, r.status));
  }

  /// The one next step a row offers, or null.
  Widget? _nextStep(AppLocalizations l, BookRequest row) {
    for (final r in _halves(row)) {
      if (_busy.contains(r.id)) {
        return const Padding(
          padding: EdgeInsets.all(6),
          child: SizedBox(width: 20, height: 20, child: AdaptiveSpinner(strokeWidth: 2)),
        );
      }
    }
    for (final r in _halves(row)) {
      if (widget.all && widget.access.canManage && r.status == 'pending') {
        return FilledButton(
          style: _forkButton,
          onPressed: () => _act(r, BookRequestAction.approve),
          child: Text(l.breqApprove),
        );
      }
      if (_canFulfil(r) && r.status == 'needs_review') {
        return FilledButton.tonal(style: _forkButton, onPressed: () => _review(r), child: Text(l.breqReviewButton));
      }
      if (_canFulfil(r) && canGrabBookRequest(r.status)) {
        return FilledButton.tonal(
          style: _forkButton,
          onPressed: () => _findRelease(r),
          child: Text(r.status == 'failed' ? l.breqTryAnotherRelease : l.breqFindRelease),
        );
      }
    }
    final done = _halves(row).where((r) => r.status == 'available' && r.matchedBookId != null).firstOrNull;
    if (done != null) {
      return OutlinedButton(
        style: _forkButton,
        onPressed: () => showBookDetailSheet(context, '${done.matchedBookId}'),
        child: Text(l.breqOpenBook),
      );
    }
    return null;
  }

  Widget _rowCover(BuildContext context, BookRequest r, {double width = 48}) {
    final c = _companionOf(r);
    if (c == null || c.coverUrl == null || c.coverUrl == r.coverUrl) return _cover(context, r.coverUrl, width: width);
    // A pair shows both covers, one above the other.
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: width,
        height: width * 1.45,
        child: Column(
          children: [
            Expanded(child: _halfCover(context, r.coverUrl, width)),
            Expanded(child: _halfCover(context, c.coverUrl, width)),
          ],
        ),
      ),
    );
  }

  Widget _halfCover(BuildContext context, String? url, double width) {
    final box = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const SizedBox.expand(),
    );
    if (url == null || url.isEmpty) return box;
    return CachedNetworkImage(
      imageUrl: url,
      width: width,
      fit: BoxFit.cover,
      placeholder: (_, __) => box,
      errorWidget: (_, __, ___) => box,
    );
  }

  Widget _forkRow(BuildContext context, int index) {
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final r = _items[index];
    final halves = _halves(r);
    final pair = halves.length > 1;
    final downloading = halves.where((h) => h.status == 'downloading' && h.download != null).firstOrNull;
    final failed = halves.where((h) => h.status == 'failed').firstOrNull;
    final sub = [
      if (r.authors.isNotEmpty) r.authors.join(', '),
      pair ? _kindLabel(l, 'both') : _kindLabel(l, r.mediaKind),
      _age(l, r.createdAt),
      if (widget.all && r.requester.isNotEmpty) r.requester,
    ].where((s) => s.isNotEmpty).join(' · ');
    final next = _nextStep(l, r);

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openDetailAt(index),
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center, // even gaps above and below the cover
              children: [
                _rowCover(context, r),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final h in halves) _halfTag(l, cs, h, named: pair),
                          if (r.dismissed) _tag(l.breqHidden, cs.onSurfaceVariant),
                        ],
                      ),
                      if (failed != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            _outcome(l, failed),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodySmall?.copyWith(color: cs.error),
                          ),
                        ),
                      if (downloading != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: LinearProgressIndicator(
                            value: downloading.download!.progressPercent / 100,
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      if (next != null) ...[
                        const SizedBox(height: 9),
                        Align(alignment: Alignment.centerRight, child: next),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void _openDetail(BookRequest r) {
    final i = _items.indexWhere((x) => x.id == r.id);
    if (i >= 0) _openDetailAt(i);
  }

  /// Approves or rejects [r] with the manager's [note] for the requester.
  Future<bool> _decide(BookRequest r, {required bool approve, String? note}) async {
    final l = AppLocalizations.of(context)!;
    int? libraryId;
    if (approve && r.targetLibraryId == null && !widget.defaults.containsKey(r.mediaKind)) {
      libraryId = await _pickLibrary(r);
      if (libraryId == null) return false;
    }
    if (!mounted) return false;
    setState(() => _busy.add(r.id));
    final res = await widget.api.bookRequestAction(
      r.id,
      approve ? BookRequestAction.approve : BookRequestAction.reject,
      note: note,
      libraryId: libraryId,
    );
    if (!mounted) return false;
    setState(() {
      _busy.remove(r.id);
      if (res.ok && res.request != null) _replace(res.request!);
    });
    showOverlayToast(
      context,
      res.ok
          ? (approve ? l.breqApprovedToast : l.breqRejectedToast)
          : (res.error != null ? l.breqActionFailedReason(res.error!) : l.breqActionFailed),
      icon: res.ok ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
    );
    if (res.ok) {
      widget.onChanged();
      reload(quiet: true);
    }
    return res.ok;
  }

  /// Rebuilds the open detail sheet, which lives on its own route and so
  /// misses the list's rebuilds: busy marks, quiet reloads, moved rows.
  VoidCallback? _sheetRefresh;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _sheetRefresh?.call();
  }

  void _openDetailAt(int start) {
    // Follow the request by id: a quiet reload can move or drop rows.
    var id = _items[start].id;
    var pos = start;
    var audio = false;
    var alive = true;
    final noteCtrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          _sheetRefresh = () {
            if (alive) setSheet(() {});
          };
          if (_items.isEmpty) return const SizedBox(height: 120);
          final found = _items.indexWhere((x) => x.id == id);
          // A row that left the list: the one after it now sits where it was.
          pos = found >= 0 ? found : pos.clamp(0, _items.length - 1);
          final row = _items[pos];
          id = row.id;
          final halves = _halves(row);
          final r = audio && halves.length > 1 ? halves[1] : halves.first;
          void show(int next) => setSheet(() {
            pos = next;
            id = _items[next].id;
            audio = false;
            noteCtrl.clear();
          });
          void step(int by) {
            if (!alive) return;
            final cur = _items.indexWhere((x) => x.id == id);
            final next = cur >= 0 ? cur + by : (by > 0 ? pos : pos - 1);
            if (next < 0) return;
            if (next < _items.length) return show(next);
            // Past the loaded rows: load the next page, then step on.
            if (_items.length < _total && !_loadingMore) {
              final had = _items.length;
              _loadMore().then((_) {
                if (alive && mounted && _items.length > had && next < _items.length) show(next);
              });
            }
          }

          /// Runs a sheet action; once it worked the note is spent, and with
          /// [advance] the sheet moves to the row that followed this one.
          Future<void> run(Future<Object?> Function() f, {bool advance = false}) async {
            final cur = _items.indexWhere((x) => x.id == id);
            final nextId = cur >= 0 && cur + 1 < _items.length ? _items[cur + 1].id : null;
            final res = await f();
            final ok = res == true || res is BookRequest;
            if (!mounted || !alive) return;
            setSheet(() {
              if (!ok) return;
              noteCtrl.clear();
              if (advance && nextId != null && _items.any((x) => x.id == nextId)) {
                id = nextId;
                audio = false;
              }
            });
          }

          return _detailSheet(
            ctx,
            row: row,
            r: r,
            pos: pos,
            audio: audio,
            noteCtrl: noteCtrl,
            onStep: step,
            onFormat: (a) => setSheet(() {
              audio = a;
              noteCtrl.clear();
            }),
            run: run,
            close: () => Navigator.pop(ctx),
          );
        },
      ),
    ).whenComplete(() {
      alive = false;
      _sheetRefresh = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => noteCtrl.dispose());
    });
  }

  Widget _detailSheet(
    BuildContext ctx, {
    required BookRequest row,
    required BookRequest r,
    required int pos,
    required bool audio,
    required TextEditingController noteCtrl,
    required void Function(int by) onStep,
    required ValueChanged<bool> onFormat,
    required Future<void> Function(Future<Object?> Function(), {bool advance}) run,
    required VoidCallback close,
  }) {
    final l = AppLocalizations.of(ctx)!;
    final cs = Theme.of(ctx).colorScheme;
    final tt = Theme.of(ctx).textTheme;
    final halves = _halves(row);
    final mine = _isMine(r);
    final manage = widget.access.canManage;
    final busy = halves.any((h) => _busy.contains(h.id));
    final steps = forkRequestSteps(r.status);

    // The quieter actions, under the more button.
    final more = <({String label, VoidCallback run, bool danger})>[
      if (!widget.all && isSettledBookRequest(r.status))
        r.dismissed
            ? (label: l.breqUnhide, run: () => run(() => _act(r, BookRequestAction.restore)), danger: false)
            : (label: l.breqHide, run: () => run(() => _act(r, BookRequestAction.dismiss)), danger: false),
      if (!mine && _following(r))
        (label: l.breqLeave, run: () => run(() => _act(r, BookRequestAction.leave)), danger: false),
      if (canCancelBookRequest(r.status) && (mine || manage))
        (label: l.breqCancel, run: () => run(() => _act(r, BookRequestAction.cancel)), danger: true),
      if (manage && isSettledBookRequest(r.status))
        (label: l.breqDelete, run: () => run(() => _act(r, BookRequestAction.delete)), danger: true),
    ];

    final pendingHalves = [
      for (final h in halves)
        if (h.status == 'pending') h,
    ];
    final List<Widget> foot;
    if (manage && r.status == 'pending') {
      foot = [
        OutlinedButton(
          style: _forkButton,
          onPressed: busy ? null : () => run(() => _decide(r, approve: false, note: noteCtrl.text)),
          child: Text(l.breqReject),
        ),
        if (pendingHalves.length > 1)
          FilledButton.tonal(
            style: _forkButton,
            onPressed: busy
                ? null
                : () {
                    // Read now: the field may change while the first half is sent.
                    final note = noteCtrl.text;
                    run(advance: true, () async {
                      for (final h in pendingHalves) {
                        if (!await _decide(h, approve: true, note: note)) return false;
                      }
                      return true;
                    });
                  },
            child: const Text('Approve both'),
          ),
        FilledButton(
          style: _forkButton,
          onPressed: busy ? null : () => run(advance: true, () => _decide(r, approve: true, note: noteCtrl.text)),
          child: Text(l.breqApprove),
        ),
      ];
    } else if (r.status == 'available' && r.matchedBookId != null) {
      foot = [
        FilledButton(
          style: _forkButton,
          onPressed: () {
            close();
            showBookDetailSheet(context, '${r.matchedBookId}');
          },
          child: Text(l.breqOpenBook),
        ),
      ];
    } else if (_canFulfil(r) && r.status == 'needs_review') {
      foot = [
        FilledButton(
          style: _forkButton,
          onPressed: busy ? null : () => run(() => _review(r)),
          child: Text(l.breqReviewButton),
        ),
      ];
    } else if (_canFulfil(r) && canGrabBookRequest(r.status)) {
      foot = [
        FilledButton(
          style: _forkButton,
          onPressed: busy ? null : () => run(() => _findRelease(r)),
          child: Text(r.status == 'failed' ? l.breqTryAnotherRelease : l.breqFindRelease),
        ),
      ];
    } else if ((mine || _canFulfil(r)) &&
        (r.status == 'grabbed' || r.status == 'downloading') &&
        r.download?.id != null) {
      foot = [
        OutlinedButton(
          style: _forkButton,
          onPressed: busy ? null : () => run(() => _act(r, BookRequestAction.stopDownload)),
          child: Text(l.breqStopDownload),
        ),
      ];
    } else {
      foot = const [];
    }

    final others = [
      for (final s in r.subscribers)
        if (s.userId != r.userId && s.name.isNotEmpty) s.name,
    ];
    final series = r.seriesName == null
        ? null
        : r.seriesIndex == null
        ? r.seriesName
        : '${r.seriesName} #${r.seriesIndex}';
    final language = r.raw['language'] is String ? forkLanguageName(r.raw['language'] as String) : null;
    final facts = <(String, String?)>[
      (l.breqFactRequestedBy, [r.requester, _age(l, r.createdAt)].where((s) => s.isNotEmpty).join(' · ')),
      ('Language', language),
      (l.isbnLabel, r.isbn),
      (l.breqFactDecidedBy, r.decidedBy),
      (l.breqFactLibrary, r.targetLibraryName),
      (l.seriesLabel, series),
      (l.breqFactAlsoWanted, others.isEmpty ? null : others.join(', ')),
    ].where((f) => f.$2 != null && f.$2!.isNotEmpty).toList();
    Widget section(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w700, letterSpacing: 0.9),
      ),
    );
    Widget quote(String label, String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(text, style: tt.bodyMedium),
        ],
      ),
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: MaterialLocalizations.of(ctx).closeButtonTooltip,
                icon: const Icon(Icons.close_rounded),
                onPressed: close,
              ),
              const Spacer(),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: cs.outlineVariant),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Previous',
                      icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
                      onPressed: pos > 0 ? () => onStep(-1) : null,
                    ),
                    Text(
                      '${pos + 1} of $_total',
                      style: tt.labelMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Next',
                      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                      onPressed: pos < math.max(_items.length, _total) - 1 ? () => onStep(1) : null,
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (more.isEmpty)
                const SizedBox(width: 48)
              else
                PopupMenuButton<int>(
                  tooltip: 'More',
                  icon: const Icon(Icons.more_horiz_rounded),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  onSelected: (i) => more[i].run(),
                  itemBuilder: (_) => [
                    for (var i = 0; i < more.length; i++)
                      PopupMenuItem<int>(
                        value: i,
                        child: Text(more[i].label, style: TextStyle(color: more[i].danger ? cs.error : null)),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (halves.length > 1) ...[
            ForkSegmented<bool>(
              segments: [
                ForkSegment(false, _kindLabel(l, halves[0].mediaKind)),
                ForkSegment(true, _kindLabel(l, halves[1].mediaKind)),
              ],
              selected: audio,
              onChanged: onFormat,
            ),
            const SizedBox(height: 12),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cover(ctx, r.coverUrl ?? row.coverUrl, width: 64),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.title, style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    if (r.authors.isNotEmpty)
                      Text(r.authors.join(', '), style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        _tag(_kindLabel(l, r.mediaKind), cs.onSurfaceVariant),
                        if (r.targetLibraryName != null) _tag(r.targetLibraryName!, cs.onSurfaceVariant),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _outcome(l, r),
                  style: tt.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: r.status == 'failed' ? cs.error : cs.onSurface,
                  ),
                ),
                if (r.requester.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Asked by ${r.requester} ${_age(l, r.createdAt)}',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var n = 0; n < forkRequestStepLabels.length; n++) ...[
                      if (n > 0) const SizedBox(width: 4),
                      Expanded(
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(2),
                            color: n < steps.done
                                ? Colors.green
                                : n == steps.active
                                ? (steps.failed ? cs.error : cs.primary)
                                : n == steps.done && steps.failed
                                ? cs.error
                                : cs.onSurface.withValues(alpha: 0.1),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final s in forkRequestStepLabels)
                      Text(s, style: tt.labelSmall?.copyWith(fontSize: 10, color: cs.onSurfaceVariant)),
                  ],
                ),
                if (r.status == 'downloading' && r.download != null) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: r.download!.progressPercent / 100,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ],
              ],
            ),
          ),
          section('Request'),
          LayoutBuilder(
            builder: (ctx, box) {
              final w = (box.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final f in facts)
                    SizedBox(
                      width: w,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(f.$1, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                          const SizedBox(height: 1),
                          Text(f.$2!, style: tt.bodySmall?.copyWith(color: cs.onSurface)),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          if (r.note != null) quote(l.breqFactNote, r.note!),
          if (r.decisionNote != null) quote(l.breqFactDecisionNote, r.decisionNote!),
          if (manage && r.status == 'pending') ...[
            section(r.requester.isEmpty ? 'Note' : 'Note to ${r.requester}'),
            TextField(
              controller: noteCtrl,
              maxLength: 2000,
              minLines: 2,
              maxLines: 4,
              decoration: _forkFieldDecoration(ctx, hint: 'Optional, sent with your decision'),
            ),
          ],
          if (foot.isNotEmpty) ...[
            const SizedBox(height: 16),
            if (busy)
              const Center(child: SizedBox(width: 22, height: 22, child: AdaptiveSpinner(strokeWidth: 2)))
            else
              Row(
                children: [
                  for (var i = 0; i < foot.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: foot[i]),
                  ],
                ],
              ),
          ],
        ],
      ),
    );
  }
}
