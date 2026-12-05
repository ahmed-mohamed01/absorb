part of '../ebook_reader_view.dart';

final _forkConstellations = Expando<ConstellationsSession>();
final _forkConstellationsTried = Expando<bool>();
final _forkConstellationsOpenedAt = Expando<DateTime>();
final _forkStoryGuides = StoryGuideStore.shared;

const _forkSpineHref =
    'var item = book.spine.get(s); return item ? item.href : null;';

const _forkHere = '''
  var loc = rendition.currentLocation();
  var start = loc && loc.start;
  return start ? { cfi: start.cfi, s: start.index } : null;
''';

extension _ForkConstellations on EbookReaderViewState {
  bool get _forkConstellationsShown =>
      _forkConstellations[this]?.shown ?? false;

  /// Called on every relocation; the first one starts the guide watch, so
  /// the webview exists by the time a guide arrives.
  void _forkConstellationsRelocated() {
    final offline = context.read<LibraryProvider>().isOffline;
    final session = _forkConstellations[this];
    if (_forkConstellationsTried[this] != true ||
        (session?.shouldReconnect(offline: offline) ?? false)) {
      session?.dispose();
      _forkConstellations[this] = null;
      _forkConstellationsStart(offline: offline);
    }
    _forkConstellations[this]?.relocated();
    _forkGuideLinksRelocated();
  }

  void _forkConstellationsStart({required bool offline}) {
    _forkConstellationsTried[this] = true;
    _forkConstellationsOpenedAt[this] ??= DateTime.now();
    final api = _readingApi;
    final ino = widget.ebookFile['ino'];
    final fileId = ino == null ? '' : '$ino';
    if (api is! BookOrbitApiService || fileId.isEmpty) return;
    final session = ConstellationsSession(
      startedOffline: offline,
      guides: _forkStoryGuides.watch(
        api,
        _forkGuideServerKey(api),
        fileId,
        bookId: int.tryParse(widget.itemId),
        live: true,
        offline: offline,
      ),
      bridgeFor: (guide) => StoryCutBridge.withCall(guide, (body, args) async {
        final wc = _epubController?.webViewController;
        if (wc == null) throw StateError('Reader web view is unavailable');
        final result = await wc.callAsyncJavaScript(
          functionBody: body,
          arguments: args,
        );
        return result?.value;
      }),
    );
    session.addListener(() {
      if (!mounted) return;
      _forkSetState(() {});
      // The book page opened this reader to show the sheet, or to go to a
      // passage picked in its own sheet; acted on once the guide is here.
      // Checked only then, so the request waits for a slow guide.
      final ask = session.guide == null
          ? null
          : ConstellationsOpenRequest.take(fileId, bookId: widget.itemId);
      if (ask != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final at = ask.jumpTo;
          if (at == null) {
            _forkShowConstellations();
          } else {
            unawaited(_forkConstellationsJumpFromPage(at));
          }
        });
      }
    });
    _forkConstellations[this] = session;
    _forkGuideLinksStart(session);
  }

  String _forkGuideServerKey(ApiService api) =>
      '${api.baseUrl}#${context.read<AuthProvider>().userId ?? ''}';

  void _forkConstellationsDispose() {
    final ino = widget.ebookFile['ino'];
    if (ino != null) {
      ConstellationsOpenRequest.clearFor(
        '$ino',
        bookId: widget.itemId,
        openedAt: _forkConstellationsOpenedAt[this] ?? DateTime.now(),
      );
    }
    _forkGuideLinksDispose();
    _forkConstellations[this]?.dispose();
    _forkConstellations[this] = null;
  }

  /// The app theme in the reader palette's brightness, as the settings
  /// sheet builds it; the guide sheet and the page's links use it.
  ThemeData _forkGuideTheme() {
    final appTheme = Theme.of(context);
    final brightness = _readerBrightness(context);
    return brightness == appTheme.brightness
        ? appTheme
        : ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: appTheme.colorScheme.primary,
              brightness: brightness,
            ),
            useMaterial3: appTheme.useMaterial3,
          );
  }

  /// [openEntity] opens on that entry's page (a link or From book).
  Future<void> _forkShowConstellations({String? openEntity}) async {
    final session = _forkConstellations[this];
    final api = _readingApi;
    if (session == null || session.guide == null || api == null) return;
    // Set before the first await, so a double tap opens one sheet.
    return session.showOnce(() async {
      final offline = context.read<LibraryProvider>().isOffline;
      final savedAt = offline
          ? await _forkStoryGuides.savedAt(
              _forkGuideServerKey(api),
              '${widget.ebookFile['ino']}',
            )
          : null;
      await session.watchPage();
      if (!mounted || _forkConstellations[this] != session) {
        session.unwatchPage();
        return;
      }
      final theme = _forkGuideTheme();
      try {
        await showConstellationsSheet(
          context,
          state: session.state,
          page: session.page,
          progress: _progress,
          offlineSavedAt: savedAt,
          theme: theme,
          onAskJump: _forkConstellationsAskJump,
          openEntity: openEntity,
        );
      } finally {
        session.unwatchPage();
      }
    });
  }

  /// Asks over the sheet before a jump, one dialog at a time. On Go the cut
  /// freezes where the reader is, the back chip shows, and the jump starts.
  /// While a chip already shows, the dialog and the chip keep its origin.
  Future<bool> _forkConstellationsAskJump(
    BuildContext sheetContext,
    GuideAnchor at,
  ) async {
    final session = _forkConstellations[this];
    if (session == null) return false;
    return session.askOnce(() async {
      final guide = session.guide;
      if (guide == null) return false;
      final from = session.back ?? await _forkConstellationsHere(session);
      if (!mounted || !sheetContext.mounted) return false;
      if (from == null) {
        _forkConstellationsNotFound();
        return false;
      }
      final copy = constellationsJumpCopy(guide, at, from: from);
      final go = await confirmJump(
        sheetContext,
        title: copy.title,
        quote: copy.quote,
        from: copy.from,
      );
      if (!go || !mounted) return false;
      final chained = session.frozen;
      session.freeze(from);
      unawaited(_forkConstellationsJump(at, chained: chained));
      return true;
    });
  }

  /// A passage picked, and confirmed, in the book page's sheet. The reader
  /// opened at the saved spot, so that is the way back.
  Future<void> _forkConstellationsJumpFromPage(GuideAnchor at) async {
    final session = _forkConstellations[this];
    if (session == null || session.guide == null) return;
    await session.settled();
    if (!mounted) return;
    final from = await _forkConstellationsHere(session);
    if (!mounted) return;
    if (from != null) session.freeze(from);
    await _forkConstellationsJump(at);
  }

  /// The reader's page from epub.js, else the last relocation's CFI and the
  /// cut's section.
  Future<ConstellationsBack?> _forkConstellationsHere(
    ConstellationsSession session,
  ) async {
    var cfi = _currentCfi;
    int? spineIndex;
    try {
      final result = await _epubController?.webViewController
          ?.callAsyncJavaScript(functionBody: _forkHere);
      if (result?.value case {'cfi': final String c, 's': final num i}) {
        cfi = c;
        spineIndex = i.toInt();
      }
    } catch (e) {
      debugPrint('[Constellations] current location failed: $e');
    }
    if (!mounted || cfi == null || cfi.isEmpty) return null;
    return constellationsReaderOrigin(
      session,
      cfi: cfi,
      spineIndex: spineIndex,
      progress: _progress,
    );
  }

  void _forkConstellationsNotFound() => showOverlayToast(
    context,
    AppLocalizations.of(context)!.findInEbookNotFound,
    icon: Icons.search_off_rounded,
  );

  /// A quote goes through the reader's find path, which keeps the spot to go
  /// back to and flashes the passage. A section end shows the start of the
  /// next section. A jump that lands nowhere drops the back chip it made; a
  /// [chained] one leaves the first jump's chip in place.
  Future<void> _forkConstellationsJump(
    GuideAnchor at, {
    bool chained = false,
  }) async {
    final session = _forkConstellations[this];
    final index = await session?.spineIndexOf(at.s);
    if (!mounted) return;
    Object? href;
    if (index != null) {
      try {
        final result = await _epubController?.webViewController
            ?.callAsyncJavaScript(
              functionBody: _forkSpineHref,
              arguments: {'s': at is GuideSectionEnd ? index + 1 : index},
            );
        href = result?.value;
      } catch (e) {
        debugPrint('[Constellations] spine lookup failed: $e');
      }
    }
    if (!mounted) return;
    var jumped = false;
    if (href is String && href.isNotEmpty) {
      if (at is GuideQuote) {
        jumped = await _jumpToFindHit(href, at.q);
      } else {
        _userMoved('chapter');
        await _epubController?.display(cfi: href);
        jumped = true;
      }
    }
    if (!mounted || jumped) return;
    if (!chained) _forkConstellations[this]?.release();
    _forkConstellationsNotFound();
  }

  /// The back chip over the reader, below the top bar while it shows.
  Widget _forkConstellationsBackChip() {
    final session = _forkConstellations[this];
    if (session == null) return const SizedBox.shrink();
    return ConstellationsBackLayer(
      session: session,
      onBack: _forkConstellationsBack,
      top: _pinTop || _showControls ? 64 : 0,
    );
  }

  void _forkConstellationsBack(String cfi) {
    _userMoved('history');
    unawaited(_epubController?.display(cfi: cfi));
  }

  /// Table of contents navigation leaves the jump behind.
  void _forkConstellationsRelease() => _forkConstellations[this]?.release();
}
