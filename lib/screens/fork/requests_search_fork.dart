part of '../book_requests_screen.dart';

// Fork: the Library's "Request" view. Upstream's search (its stream of
// matches and the owned/requested answers) with BookOrbit's request choices
// laid out the app's way: title and author on one row, the choices as chips
// that open a settings sheet, and on each book Request and Choose release.
// Choose release makes the request only once a release is picked. Extends
// upstream's `_RequestSearchState`; see FORK_NOTES.md.

// The last choices, kept for the next visit this session, for one account:
// a library id or language means nothing on another server.
String? _forkReqAccount;
String? _forkReqKind;
bool _forkReqChoose = false;
final Map<String, int?> _forkReqLibs = {};
String? _forkReqLang;

class _ForkRequestSearch extends _RequestSearch {
  /// Bumped to open the request settings.
  final int settingsAsk;

  const _ForkRequestSearch({
    this.settingsAsk = 0,
    required super.api,
    required super.access,
    required super.libraries,
    required super.defaults,
    required super.initialQuery,
    required super.onRequested,
  });

  @override
  State<_RequestSearch> createState() => _ForkRequestSearchState();
}

class _ForkRequestSearchState extends _RequestSearchState {
  final _titleFocus = FocusNode();
  final _authorFocus = FocusNode();
  final _noteCtrl = TextEditingController();
  late bool _choose = _forkReqChoose && widget.access.selfFulfill;
  late String _lang = _forkReqLang ?? _deviceLanguage();
  String? _pinned;
  bool _pinRead = false;

  static String _deviceLanguage() {
    final code = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    return forkRequestLanguages.containsKey(code) ? code : 'en';
  }

  @override
  void initState() {
    final account = ForkRequestsLibrary.instance.account;
    if (_forkReqAccount != account) {
      _forkReqAccount = account;
      _forkReqLibs.clear();
      _forkReqLang = null;
      _forkReqChoose = false;
    }
    final kinds = widget.access.mediaKinds;
    final kept = _forkReqKind;
    _kind = kept != null && kinds.contains(kept)
        ? kept
        : kinds.contains('both')
        ? 'both'
        : kinds.contains('audiobook')
        ? 'audiobook'
        : kinds.first;
    super.initState();
    // A library picked earlier may be gone or out of reach on this account.
    _forkReqLibs.removeWhere((_, id) => id != null && !widget.libraries.any((lib) => lib.id == id));
    _titleFocus.addListener(_refocus);
    _authorFocus.addListener(_refocus);
    _titleCtrl.addListener(_refocus);
    _authorCtrl.addListener(_refocus);
    final api = widget.api;
    if (api is BookOrbitApiService) {
      api.forkPinnedRequestLanguage().then((code) {
        if (!mounted) return;
        setState(() {
          _pinRead = true;
          _pinned = code;
          if (code != null && _forkReqLang == null) _lang = code;
        });
      });
    }
  }

  @override
  void didUpdateWidget(_RequestSearch old) {
    super.didUpdateWidget(old);
    final ask = (widget as _ForkRequestSearch).settingsAsk;
    if (old is _ForkRequestSearch && ask != old.settingsAsk) {
      // Not mid-build: a sheet is a new route.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openSettings();
      });
    }
  }

  @override
  void dispose() {
    _titleFocus.dispose();
    _authorFocus.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _refocus() {
    if (mounted) setState(() {});
  }

  List<String> get _kinds => _kind == 'both' ? const ['ebook', 'audiobook'] : [_kind];

  // An approved request needs a library: one made to pick a release, or by
  // someone nobody approves, needs a default or a pick.
  bool _mustPick(String kind, {required bool selfServe}) =>
      (widget.access.autoApprove || selfServe) && widget.defaults[kind] == null && _forkReqLibs[kind] == null;

  bool get _showLibrary => widget.access.autoApprove || _choose || widget.libraries.length > 1;

  String _libraryName(int? id) {
    for (final lib in widget.libraries) {
      if (lib.id == id) return lib.name;
    }
    return '';
  }

  /// Opens the request settings: format, how, library, language and note.
  Future<void> openSettings() async {
    FocusManager.instance.primaryFocus?.unfocus();
    // A pin answer can land after the sheet is closed.
    var open = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void change(VoidCallback f) {
            if (!mounted) return;
            setState(f);
            if (open) setSheet(() {});
          }

          return _settingsSheet(ctx, change);
        },
      ),
    ).whenComplete(() => open = false);
  }

  Widget _settingsSheet(BuildContext ctx, void Function(VoidCallback) change) {
    final l = AppLocalizations.of(ctx)!;
    final cs = Theme.of(ctx).colorScheme;
    final tt = Theme.of(ctx).textTheme;
    final access = widget.access;
    Widget section(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(
        text.toUpperCase(),
        style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w700, letterSpacing: 0.9),
      ),
    );
    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(text, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 20 + MediaQuery.of(ctx).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Request settings', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            section('Format'),
            ForkSegmented<String>(
              segments: [for (final k in access.mediaKinds) ForkSegment(k, _kindLabel(l, k))],
              selected: _kind,
              onChanged: (k) {
                change(() => _kind = _forkReqKind = k);
                // Ownership and earlier requests are per kind.
                if (_searched) _runSearch();
              },
            ),
            if (access.selfFulfill) ...[
              section('How'),
              ForkSegmented<bool>(
                segments: const [ForkSegment(false, 'Automatic'), ForkSegment(true, 'Choose a release')],
                selected: _choose,
                onChanged: (v) => change(() => _choose = _forkReqChoose = v),
              ),
              note(
                _choose
                    ? 'You pick the release; nothing is requested until you do.'
                    : 'BookOrbit finds and downloads the best release.',
              ),
            ],
            if (_showLibrary) ...[
              section(l.breqLibrary),
              for (final k in _kinds) ...[
                _forkDropdown<int?>(
                  ctx,
                  label: _kinds.length > 1 ? _kindLabel(l, k) : null,
                  value: _forkReqLibs[k],
                  items: [
                    if (!(access.autoApprove || _choose) || widget.defaults[k] != null)
                      (
                        value: null,
                        text: widget.defaults[k] != null
                            ? l.breqLibraryDefault(_libraryName(widget.defaults[k]))
                            : l.breqLibraryApprover,
                      ),
                    for (final lib in widget.libraries) (value: lib.id, text: lib.name),
                  ],
                  hint: l.breqLibraryChoose,
                  onChanged: (v) => change(() => _forkReqLibs[k] = v),
                ),
                const SizedBox(height: 6),
              ],
            ],
            section('Language'),
            Row(
              children: [
                Expanded(
                  child: _forkDropdown<String>(
                    ctx,
                    value: _lang,
                    items: [for (final e in forkRequestLanguages.entries) (value: e.key, text: e.value)],
                    onChanged: (v) {
                      if (v == null) return;
                      final wasPinned = _pinned != null && _pinned == _lang;
                      change(() => _lang = _forkReqLang = v);
                      if (wasPinned) _pin(v);
                    },
                  ),
                ),
                const SizedBox(width: 6),
                _pinButton(ctx, change),
              ],
            ),
            note(
              !_pinRead
                  ? ''
                  : _pinned == _lang
                  ? 'Pinned: new requests start in ${forkLanguageName(_lang)}.'
                  : 'Not pinned: only for now.',
            ),
            if (!access.autoApprove) ...[
              section(l.breqNote),
              TextField(
                controller: _noteCtrl,
                maxLength: 2000,
                minLines: 2,
                maxLines: 4,
                decoration: _forkFieldDecoration(ctx, hint: l.breqNoteHint),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pinButton(BuildContext ctx, void Function(VoidCallback) change) {
    final cs = Theme.of(ctx).colorScheme;
    final on = _pinned != null && _pinned == _lang;
    return Tooltip(
      message: on ? 'Unpin language' : 'Keep as default',
      child: Material(
        color: cs.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: on ? cs.primary : cs.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: !_pinRead
              ? null
              : () async {
                  final next = on ? null : _lang;
                  change(() => _pinned = next);
                  if (!await _pin(next) && mounted) change(() => _pinned = on ? _lang : null);
                },
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              on ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              size: 18,
              color: on ? cs.primary : cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _pin(String? code) async {
    final api = widget.api;
    if (api is! BookOrbitApiService) return false;
    final ok = await api.forkPinRequestLanguage(code);
    if (ok && mounted) setState(() => _pinned = code);
    return ok;
  }

  /// The request body for one format, with the choices from the settings.
  Map<String, dynamic> _body(BookRequestWork work, String kind, {int? targetBookId, bool selfServe = false}) => {
    ...bookRequestPayload(
      work,
      kind,
      providerLabel: _providerLabel,
      note: _noteCtrl.text,
      libraryId: _forkReqLibs[kind],
      targetBookId: targetBookId,
    ),
    'language': _lang,
    if (selfServe) 'selfServe': true,
  };

  /// Asks before a request that cannot be filed anywhere yet.
  bool _ready(List<String> kinds, {bool selfServe = false}) {
    if (!kinds.any((k) => _mustPick(k, selfServe: selfServe))) return true;
    showOverlayToast(context, 'Pick a library for this request first', icon: Icons.info_outline_rounded);
    openSettings();
    return false;
  }

  @override
  Future<void> _request(BookRequestWork work, String kind, {required bool join, int? targetBookId}) async {
    if (!join && !_ready([kind])) return;
    final l = AppLocalizations.of(context)!;
    final generation = _generation;
    setState(() => _busy.add(work.key));
    final result = await widget.api.submitBookRequest(
      join
          ? bookRequestPayload(work, kind, providerLabel: _providerLabel, targetBookId: targetBookId)
          : _body(work, kind, targetBookId: targetBookId),
    );
    if (!mounted) return;
    setState(() {
      _busy.remove(work.key);
      if (generation == _generation) _markRequested(work, kind, result.request);
    });
    if (result.ok) {
      if (!join) _noteCtrl.clear();
      widget.onRequested();
      showOverlayToast(
        context,
        result.subscribed
            ? l.breqJoined
            : targetBookId != null
            ? l.breqJoinsOwned
            : l.breqSubmitted,
        icon: Icons.check_circle_outline_rounded,
      );
    } else {
      showOverlayToast(
        context,
        result.error != null ? l.breqFailedReason(result.error!) : l.breqFailed,
        icon: Icons.error_outline_rounded,
      );
    }
  }

  Map<String, dynamic> _pairBody(BookRequestWork work, {bool selfServe = false}) => {
    ...bookRequestPairPayload(
      work,
      providerLabel: _providerLabel,
      note: _noteCtrl.text,
      ebookLibraryId: _forkReqLibs['ebook'],
      audiobookLibraryId: _forkReqLibs['audiobook'],
    ),
    'language': _lang,
    if (selfServe) 'selfServe': true,
  };

  @override
  Future<void> _requestPair(BookRequestWork work, {bool join = false}) async {
    if (!join && !_ready(const ['ebook', 'audiobook'])) return;
    final l = AppLocalizations.of(context)!;
    final generation = _generation;
    setState(() => _busy.add(work.key));
    final result = await widget.api.submitBookRequestPair(
      join ? bookRequestPairPayload(work, providerLabel: _providerLabel) : _pairBody(work),
    );
    if (!mounted) return;
    setState(() {
      _busy.remove(work.key);
      if (generation == _generation) {
        _markRequested(work, 'ebook', result.ebook.request);
        _markRequested(work, 'audiobook', result.audiobook.request);
      }
    });
    if (result.ok) {
      if (!join) _noteCtrl.clear();
      widget.onRequested();
      final joined = [result.ebook.subscribed, result.audiobook.subscribed].where((s) => s).length;
      showOverlayToast(
        context,
        joined == 2
            ? l.breqJoinedBoth
            : joined == 1
            ? l.breqPairOneJoined
            : l.breqPairSubmitted,
        icon: Icons.check_circle_outline_rounded,
      );
    } else {
      showOverlayToast(
        context,
        result.error != null ? l.breqFailedReason(result.error!) : l.breqFailed,
        icon: Icons.error_outline_rounded,
      );
    }
  }

  /// Makes a request to pick its release by hand and opens the picker; a
  /// request made here and left without a release is taken back.
  Future<void> _chooseRelease(BookRequestWork work, List<String> kinds, {int? targetBookId}) async {
    final api = widget.api;
    if (api is! BookOrbitApiService || !_ready(kinds, selfServe: true)) return;
    final l = AppLocalizations.of(context)!;
    final generation = _generation;
    final before = {
      for (final k in kinds)
        for (final r in work.records) '$k|${r.key}': _availability['$k|${r.key}'],
    };
    setState(() => _busy.add(work.key));
    final List<(String, BookRequestSubmitResult)> halves;
    String? error;
    if (kinds.length > 1) {
      final res = await api.submitBookRequestPair(_pairBody(work, selfServe: true));
      halves = [('ebook', res.ebook), ('audiobook', res.audiobook)];
      error = res.error;
    } else {
      final res = await api.submitBookRequest(_body(work, kinds.single, targetBookId: targetBookId, selfServe: true));
      halves = [(kinds.single, res)];
      error = res.error;
    }
    final made = [
      for (final h in halves)
        if (h.$2.request != null) h,
    ];
    // Requests this made that no one will pick a release for: take them back
    // even when the screen is gone, or they sit unpicked in the list.
    void dropLeft(Iterable<(String, BookRequestSubmitResult)> left) {
      for (final (_, res) in left) {
        if (!res.subscribed && canGrabBookRequest(res.request!.status)) api.forkDropUnpickedRequest(res.request!.id);
      }
    }

    if (!mounted) return dropLeft(made);
    if (made.isEmpty) {
      setState(() => _busy.remove(work.key));
      showOverlayToast(
        context,
        error != null ? l.breqFailedReason(error) : l.breqFailed,
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    // The row stays busy until every picker and take-back is done, so a
    // second tap cannot join a request about to be cancelled.
    var grabbed = 0;
    var dropped = 0;
    var stuck = 0;
    void mark(String kind, BookRequest r) {
      if (generation == _generation) setState(() => _markRequested(work, kind, r));
    }

    for (final (i, (kind, res)) in made.indexed) {
      final request = res.request!;
      // Someone else's request this joined stays theirs either way.
      final created = !res.subscribed;
      final picked = canGrabBookRequest(request.status)
          ? await ForkReleasePickerScreen.open(context, api, request, unpickedNote: created)
          : null;
      // A grab still being sent counts as picked: never take it back.
      final landing = picked == null && ForkReleasePickerScreen.grabbing(request.id);
      if (!mounted) return dropLeft(made.skip(picked == null && !landing ? i : i + 1));
      if (picked != null || landing) {
        grabbed++;
        mark(kind, picked ?? request);
      } else if (created && canGrabBookRequest(request.status)) {
        final drop = await api.forkDropUnpickedRequest(request.id);
        if (!mounted) return dropLeft(made.skip(i + 1));
        if (!drop.cancelled) {
          stuck++;
          mark(kind, request);
          continue;
        }
        dropped++;
        if (!drop.gone) stuck++;
        if (generation == _generation) {
          setState(() {
            for (final r in work.records) {
              _availability['$kind|${r.key}'] = before['$kind|${r.key}'];
            }
          });
        }
      } else {
        mark(kind, request);
      }
    }
    setState(() => _busy.remove(work.key));
    if (grabbed > 0) _noteCtrl.clear();
    widget.onRequested();
    showOverlayToast(
      context,
      stuck > 0
          ? 'Could not fully take back the unpicked request; check your requests'
          : grabbed > 0
          ? 'Requested with your release, downloading'
          : dropped > 0
          ? 'No release picked, nothing requested'
          : l.breqJoined,
      icon: stuck > 0
          ? Icons.error_outline_rounded
          : grabbed > 0
          ? Icons.download_rounded
          : Icons.info_outline_rounded,
    );
  }

  /// The two ways to ask for a book; the one the settings pick is the filled.
  /// Choose release waits until [known]: before the availability check
  /// answers, the server could hand this user someone else's request.
  Widget _askButtons(String request, VoidCallback onRequest, VoidCallback onChoose, {required bool known}) {
    if (!widget.access.selfFulfill || !known) {
      return FilledButton(style: _forkButton, onPressed: onRequest, child: Text(request));
    }
    final requestBtn = _choose
        ? OutlinedButton(style: _forkButton, onPressed: onRequest, child: Text(request))
        : FilledButton(style: _forkButton, onPressed: onRequest, child: Text(request));
    final chooseBtn = _choose
        ? FilledButton(style: _forkButton, onPressed: onChoose, child: const Text('Choose release'))
        : OutlinedButton(style: _forkButton, onPressed: onChoose, child: const Text('Choose release'));
    return Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.end, children: [chooseBtn, requestBtn]);
  }

  @override
  Widget _singleAction(AppLocalizations l, BookRequestWork work, BookRequestAvailability? a) {
    if (a?.ownedBookId != null) {
      return OutlinedButton(
        style: _forkButton,
        onPressed: () => showBookDetailSheet(context, '${a!.ownedBookId}'),
        child: Text(l.breqView),
      );
    }
    if (a?.alreadySubscribed == true) return const SizedBox.shrink();
    if (a?.existingRequestId != null) {
      return FilledButton.tonal(
        style: _forkButton,
        onPressed: () => _request(work, _kind, join: true),
        child: Text(l.breqAddMeToo),
      );
    }
    return _askButtons(
      l.breqRequest,
      () => _request(work, _kind, join: false),
      () => _chooseRelease(work, [_kind]),
      known: a != null,
    );
  }

  @override
  Widget _pairAction(AppLocalizations l, BookRequestWork work, BookRequestAvailability? e, BookRequestAvailability? a) {
    bool open(BookRequestAvailability? x) => x?.ownedBookId == null && x?.alreadySubscribed != true;
    final eOpen = open(e);
    final aOpen = open(a);
    if (!eOpen && !aOpen) {
      final owned = a?.ownedBookId ?? e?.ownedBookId;
      if (e?.ownedBookId != null && a?.ownedBookId != null && owned != null) {
        return OutlinedButton(
          style: _forkButton,
          onPressed: () => showBookDetailSheet(context, '$owned'),
          child: Text(l.breqView),
        );
      }
      return const SizedBox.shrink();
    }
    if (eOpen && aOpen) {
      final joinBoth = e?.existingRequestId != null && a?.existingRequestId != null;
      if (joinBoth) {
        return FilledButton.tonal(
          style: _forkButton,
          onPressed: () => _requestPair(work, join: true),
          child: Text(l.breqAddMeToBoth),
        );
      }
      // One half joins someone else's request: no release to choose there.
      if (e?.existingRequestId != null || a?.existingRequestId != null) {
        return FilledButton(style: _forkButton, onPressed: () => _requestPair(work), child: Text(l.breqRequestBoth));
      }
      return _askButtons(
        l.breqRequestBoth,
        () => _requestPair(work),
        () => _chooseRelease(work, const ['ebook', 'audiobook']),
        known: e != null && a != null,
      );
    }
    final kind = eOpen ? 'ebook' : 'audiobook';
    final half = eOpen ? e : a;
    final other = eOpen ? a : e;
    final join = half?.existingRequestId != null;
    final label = join
        ? (kind == 'ebook' ? l.breqAddMeEbook : l.breqAddMeAudiobook)
        : (kind == 'ebook' ? l.breqRequestEbook : l.breqRequestAudiobook);
    if (join) {
      return FilledButton.tonal(
        style: _forkButton,
        onPressed: () => _request(work, kind, join: true, targetBookId: other?.ownedBookId),
        child: Text(label),
      );
    }
    return _askButtons(
      label,
      () => _request(work, kind, join: false, targetBookId: other?.ownedBookId),
      () => _chooseRelease(work, [kind], targetBookId: other?.ownedBookId),
      known: half != null,
    );
  }

  @override
  Widget _workRow(BuildContext context, BookRequestWork work) {
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final busy = _busy.contains(work.key);
    final pair = _kind == 'both';
    final line = [
      if (work.authors.isNotEmpty) work.authors.join(', '),
      if (work.year != null) '${work.year}',
      if (work.providers.isNotEmpty) work.providers.map(_providerLabel).join(', '),
    ].join(' · ');

    final List<Widget> tags;
    final Widget action;
    if (pair) {
      final e = _availabilityOf(work, 'ebook');
      final a = _availabilityOf(work, 'audiobook');
      tags = [?_availabilityTag(l, cs, e, kind: 'ebook'), ?_availabilityTag(l, cs, a, kind: 'audiobook')];
      action = _pairAction(l, work, e, a);
    } else {
      final a = _availabilityOf(work, _kind);
      tags = [?_availabilityTag(l, cs, a)];
      action = _singleAction(l, work, a);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center, // even gaps above and below the cover
          children: [
            _cover(context, work.coverUrl, width: 58),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    work.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (line.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        line,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  if (tags.isNotEmpty) ...[const SizedBox(height: 7), Wrap(spacing: 5, runSpacing: 4, children: tags)],
                  const SizedBox(height: 9),
                  Align(
                    alignment: Alignment.centerRight,
                    child: busy
                        ? const Padding(
                            padding: EdgeInsets.all(8),
                            child: SizedBox(width: 20, height: 20, child: AdaptiveSpinner(strokeWidth: 2)),
                          )
                        : action,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchField({
    required FocusNode focus,
    required TextEditingController ctrl,
    required IconData icon,
    required String hint,
    required bool folded,
  }) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () => focus.requestFocus(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: 46,
        padding: EdgeInsets.symmetric(horizontal: folded ? 13 : 11),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: focus.hasFocus ? cs.primary : cs.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: cs.onSurfaceVariant),
            Expanded(
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: folded ? 0 : 1,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: TextField(
                    controller: ctrl,
                    focusNode: focus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _runSearch(),
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 15),
                    decoration: InputDecoration.collapsed(
                      hintText: hint,
                      hintStyle: TextStyle(color: cs.onSurfaceVariant.withValues(alpha: 0.7)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchRow() {
    final l = AppLocalizations.of(context)!;
    final shape = forkSearchRow(
      titleFocused: _titleFocus.hasFocus,
      authorFocused: _authorFocus.hasFocus,
      hasTitle: _titleCtrl.text.isNotEmpty,
      hasAuthor: _authorCtrl.text.isNotEmpty,
    );
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 8.0;
        const foldedWidth = 46.0;
        final room = box.maxWidth - gap;
        final authorW = shape.authorFolded ? foldedWidth : room * shape.author / (shape.title + shape.author);
        final titleW = room - authorW;
        const duration = Duration(milliseconds: 260);
        const curve = Cubic(0.2, 0.8, 0.2, 1);
        return Row(
          children: [
            AnimatedContainer(
              duration: duration,
              curve: curve,
              width: titleW,
              child: _searchField(
                focus: _titleFocus,
                ctrl: _titleCtrl,
                icon: Icons.search_rounded,
                hint: l.breqTitleHint,
                folded: false,
              ),
            ),
            const SizedBox(width: gap),
            AnimatedContainer(
              duration: duration,
              curve: curve,
              width: authorW,
              child: _searchField(
                focus: _authorFocus,
                ctrl: _authorCtrl,
                icon: Icons.person_outline_rounded,
                hint: l.breqAuthorHint,
                folded: shape.authorFolded,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _chips() {
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    Widget chip(List<InlineSpan> parts) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(6)),
      child: Text.rich(
        TextSpan(children: parts),
        style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontSize: 11.5),
      ),
    );
    TextSpan strong(String t) => TextSpan(
      text: t,
      style: TextStyle(color: cs.onSurface, fontWeight: FontWeight.w500),
    );
    final picked = [for (final k in _kinds) _forkReqLibs[k]];
    final library = picked.every((id) => id == null)
        ? 'Default'
        : picked.length == 1
        ? _libraryName(picked.single)
        : 'Custom';
    final pinned = _pinned != null && _pinned == _lang;
    return Semantics(
      button: true,
      label: 'Request settings',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: openSettings,
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            chip([strong(_kindLabel(l, _kind))]),
            if (widget.access.selfFulfill) chip([strong(_choose ? 'Choose a release' : 'Automatic')]),
            if (_showLibrary) chip([TextSpan(text: '${l.breqLibrary} '), strong(library)]),
            chip([
              strong(forkLanguageName(_lang)),
              if (pinned)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 3),
                    child: Icon(Icons.push_pin_rounded, size: 11, color: cs.onSurfaceVariant),
                  ),
                ),
            ]),
          ],
        ),
      ),
    );
  }

  // Replaces upstream's build, so its keep-alive step is taken here.
  @override
  // ignore: must_call_super
  Widget build(BuildContext context) {
    updateKeepAlive();
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final works = groupRequestResults(_results, _kind);
    Widget hint(String text, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 10),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: tt.bodySmall?.copyWith(color: color ?? cs.onSurfaceVariant),
      ),
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(14, 4, 14, 32 + _forkListBottom(context)),
      children: [
        _searchRow(),
        const SizedBox(height: 10),
        _chips(),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: _forkButton.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(44))),
          onPressed: _runSearch,
          icon: _streaming
              ? SizedBox(width: 16, height: 16, child: AdaptiveSpinner(strokeWidth: 2, color: cs.onPrimary))
              : const Icon(Icons.search_rounded, size: 18),
          label: Text(_streaming ? l.breqSearching : l.breqSearch),
        ),
        const SizedBox(height: 12),
        if (_failed)
          hint(l.breqSearchFailed, color: cs.error)
        else if (!_searched)
          hint(l.breqSearchPrompt)
        else if (!_streaming && works.isEmpty)
          hint(l.breqNoResults),
        for (final work in works) _workRow(context, work),
      ],
    );
  }
}

/// Buttons on the request views: rounded rectangles, compact.
final ButtonStyle _forkButton = ButtonStyle(
  shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
  minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
  visualDensity: VisualDensity.compact,
  textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
);

/// A bordered text field the request views share.
InputDecoration _forkFieldDecoration(BuildContext context, {String? hint, Widget? prefix}) {
  final cs = Theme.of(context).colorScheme;
  OutlineInputBorder border(Color c) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: c),
  );
  return InputDecoration(
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: cs.surfaceContainerLowest,
    prefixIcon: prefix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: border(cs.outlineVariant),
    enabledBorder: border(cs.outlineVariant),
    focusedBorder: border(cs.primary),
  );
}

/// A bordered dropdown the request views share, with an optional [label]
/// on its left.
Widget _forkDropdown<T>(
  BuildContext context, {
  String? label,
  required T value,
  required List<({T value, String text})> items,
  String? hint,
  required ValueChanged<T?> onChanged,
}) {
  final cs = Theme.of(context).colorScheme;
  final tt = Theme.of(context).textTheme;
  final known = items.any((i) => i.value == value);
  return Container(
    height: 44,
    padding: const EdgeInsets.only(left: 12, right: 6),
    decoration: BoxDecoration(
      color: cs.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: cs.outlineVariant),
    ),
    child: Row(
      children: [
        if (label != null)
          SizedBox(
            width: 84,
            child: Text(label, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        Expanded(
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: known ? value : null,
              isExpanded: true,
              borderRadius: BorderRadius.circular(8),
              hint: hint == null ? null : Text(hint, style: tt.bodyMedium),
              style: tt.bodyMedium,
              items: [
                for (final i in items)
                  DropdownMenuItem<T>(
                    value: i.value,
                    child: Text(i.text, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    ),
  );
}
