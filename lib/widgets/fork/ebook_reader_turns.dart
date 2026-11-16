part of '../ebook_reader_view.dart';

/// The fork's page turns, font faces, settings load and highlights in place
/// of upstream's (each upstream method calls its fork copy on its first line).
bool get _forkReader => true;

/// Reader methods the fork adds, kept out of upstream's file so its merges
/// stay small. Page turns, publisher styling, font faces and narration.
extension _ForkReaderAdditions on EbookReaderViewState {
  // Fork: a word on, or back; past either end of the sentence it carries
  // into the next (or the last word of the one before).
  void _wordStep(bool forward, {bool byUser = true}) {
    if (!_word.on || _sentenceSection < 0 || _sentencesLoading) return;
    final words = _currentWords;
    final at = _word.index.clamp(0, max(0, words.length - 1)).toInt();
    if (forward ? at + 1 < words.length : at > 0) {
      _sentenceDir = forward ? 1 : -1;
      _forkSetState(() => _word.index = at + (forward ? 1 : -1));
      if (byUser) _userMoved('word');
      _armSentenceAuto();
      return;
    }
    _sentenceStep(forward, byUser: byUser);
  }

  Future<String> _readerFontFaceCss() async {
    try {
      return await ReaderFontService().fontFaceCss(_font);
    } catch (error) {
      debugPrint('[EbookReader] Could not load reader font: $error');
      return '';
    }
  }

  Map<String, Object?>? get _publisherStyleValues => _publisherStyling.values(
    fontFamily: _font.family.isEmpty
        ? null
        : (_font.downloadable ? '"${_font.family}"' : _font.family),
    lineHeight: _lineHeight,
    paragraphSpacing: _paragraphSpacing,
    verticalMargin: _marginV,
    typography: {
      ..._readerTypography(),
      if (_indent >= 0) 'text-indent': '${_indent}em',
    },
  );

  Future<void> _updatePublisherStyling(bool enabled) =>
      _publisherStyling.change(enabled, () async {
        if (_autoScroll) await _toggleAutoScroll();
        if (!mounted) return false;
        if (_readAlongOn) _stopReadAlong();
        _forkSetState(() {
          _initialCfi = _publisherStyling.anchorForReload(
            _currentCfi ?? _initialCfi,
            waitingForProgress: _pendingPercentJump != null,
          );
          _settleJumpCfi = null;
          if (_pendingPercentJump != null) _firstShownCfi = null;
          _clearSelection();
          _curlShotCfi = null;
          _remountViewer();
        });
        return true;
      });

  void _remountViewer() {
    _locationsReady = false;
    _chapterPage = 0;
    _chapterPageTotal = 0;
    _viewerKey++;
    _didLoadRescue = false;
    _didInitViewer = false;
  }

  /// What a move to a new page updates around the page: progress, the
  /// bookmark, highlights, and the saved spot.
  void _settleRelocation(EpubLocation value) {
    if (!mounted) return;
    if (_autoScroll || _readAlongOn) _publisherStyling.clearAnchor();
    if (_focusView && _sentenceSection < 0 && !_sentencesLoading) {
      unawaited(_startSentenceMode());
    }
    _queueCurlShot();
    _updateBookmarkState();
    _repaintHighlightMarks();
    // The start page shown while waiting to jump to another app's
    // saved percentage isn't the reader's spot - don't save it.
    // Turning off it (or a find / read along move) drops the jump.
    if (_pendingPercentJump != null) {
      if (value.startCfi == _firstShownCfi) return;
      _pendingPercentJump = null;
    }
    if (_locationsReady) {
      // Trust the percentage only once epub.js has built its
      // location index. Before that it reports a bogus spine
      // estimate that jumps around (e.g. 75% then 25%) — pushing
      // it would corrupt the server's percent and could even mark
      // the book finished (isFinished = progress >= 1.0).
      _forkSetState(() => _progress = value.progress);
      _syncProgress(_publisherStyling.anchor ?? value.startCfi, value.progress);
    } else {
      // Still save the fresh position, but keep the last-known-good
      // percentage so the stored progress never regresses.
      _syncProgress(_publisherStyling.anchor ?? value.startCfi, _progress);
    }
  }

  /// Saves where a turn still in play moved the page, without the rest of
  /// what settling it does.
  void _saveHeldRelocation() {
    final value = _relocatedInTurn;
    if (value == null || !mounted) return;
    if (_pendingPercentJump != null && value.startCfi == _firstShownCfi) return;
    _syncProgress(
      _publisherStyling.anchor ?? value.startCfi,
      _locationsReady ? value.progress : _progress,
    );
  }

  /// Turns the live page under a curl and, once it has landed and drawn,
  /// lets it show past the curl.
  /// [leaving] is the picture of the page turned away from, kept for a turn
  /// back to it.
  Future<void> _turnUnderLiveCurl(
    EpubController c,
    bool forward,
    int run, {
    required Duration wait,
    ui.Image? leaving,
  }) async {
    final landed = _curlLanded = Completer<bool>();
    forward ? c.next() : c.prev();
    final moved = await landed.future.timeout(wait, onTimeout: () => false);
    if (identical(_curlLanded, landed)) _curlLanded = null;
    if (run != _curlRun) return;
    final cfi = _currentCfi;
    // Let the page that landed draw before it shows.
    await WidgetsBinding.instance.endOfFrame;
    if (run != _curlRun) return;
    if (moved && forward && leaving != null && cfi != null) {
      _shotBefore.remove(cfi);
      _shotBefore[cfi] = leaving;
      while (_shotBefore.length > 3) {
        _shotBefore.remove(_shotBefore.keys.first);
      }
    }
    _curl.revealUnder();
  }

  /// Going back to a page already pictured: the curl is up with that picture,
  /// so the live page turns back behind it while the curl plays.
  Future<void> _turnBehindKept(EpubController c, int run) async {
    await WidgetsBinding.instance.endOfFrame;
    if (run != _curlRun) return;
    _curlTurning = _turnUnderCover(c, false, run);
  }

  /// True when a picture of a page came out all but black. A dark page is
  /// mostly black anyway, so there it must be black through and through: a
  /// page with any text on it never is, and laid over the page, a blank
  /// picture hid the text for a fifth of a second.
  Future<bool> _pictureIsBlank(Uint8List bytes) async {
    if (!mounted) return false;
    final darkPage =
        _resolvePalette(context).bgColor.computeLuminance() < 0.02;
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 24);
    final small = (await codec.getNextFrame()).image;
    final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
    final total = small.width * small.height;
    small.dispose();
    if (data == null || total == 0) return false;
    var black = 0;
    for (var i = 0; i < total; i++) {
      final o = i * 4;
      if (data.getUint8(o) + data.getUint8(o + 1) + data.getUint8(o + 2) < 30)
        black++;
    }
    return black > total * (darkPage ? 0.99 : 0.9);
  }

  /// Pictures the page after this one without turning to it: with the page
  /// covered by [cover], a picture of itself, the next page is shown for a
  /// moment, pictured, and the page put back. Nothing changes on screen.
  /// [back] pictures the page before instead, for a turn back.
  Future<void> _pictureNextPage(
    String cfi,
    ui.Image cover,
    int looks, {
    bool back = false,
  }) async {
    final wc = _epubController?.webViewController;
    if (wc == null) return;
    _curl.show(cover);
    var peeked = false;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _curling || _currentCfi != cfi) return;
      final moves = _relocations;
      peeked =
          await wc.evaluateJavascript(
            source: back ? 'absorbPeekPrev()' : 'absorbPeekNext()',
          ) ==
          true;
      if (!peeked || !mounted) return;
      // Let the next page paint before it is pictured.
      await WidgetsBinding.instance.endOfFrame;
      await Future.delayed(const Duration(milliseconds: 40));
      if (!mounted) return;
      final next = await _pictureOfPage();
      // A turn has started: put the page back now rather than keep it
      // waiting on the check below.
      if (_curling) return;
      // Kept only if the page stayed a page ahead the whole time: a jump, a
      // resize or a look change meanwhile makes it a picture of something
      // else.
      final held =
          await wc.evaluateJavascript(source: 'absorbPeekHeld()') == true;
      if (next != null &&
          held &&
          _currentCfi == cfi &&
          moves == _relocations &&
          looks == _shotLooks) {
        if (back) {
          _shotBefore.remove(cfi);
          _shotBefore[cfi] = next;
          while (_shotBefore.length > 3) {
            _shotBefore.remove(_shotBefore.keys.first);
          }
        } else {
          _nextShot = next;
          _nextShotCfi = cfi;
        }
      }
    } catch (e) {
      debugPrint('[PageCurl] could not picture the next page: $e');
    } finally {
      if (peeked) {
        try {
          await wc.evaluateJavascript(source: 'absorbPeekBack()');
          // The cover stays until the page is back.
          await WidgetsBinding.instance.endOfFrame;
          await Future.delayed(const Duration(milliseconds: 40));
        } catch (_) {}
      }
      if (mounted && !_curling) _curl.hide();
    }
  }

  /// Puts the narration script in the page. Fork: with where its sentences
  /// sit, for a book following a timing index.
  Future<void> _narrationInstall() async {
    final wc = _epubController?.webViewController;
    if (wc == null) return;
    await forkNarrationInstall(
      (s) => wc.evaluateJavascript(source: s),
      _narrationBootstrapSource(),
      _narration,
    );
  }

  /// Fork: the page isn't the text this book's timing index was made from.
  /// The book is followed by transcribing from here on, as one with no index.
  void _narrationDrop() {
    if (_narration == null || !mounted) return;
    debugPrint(
      '[ReadAlong] ${widget.itemId}: this page is not the text its timing index was made from',
    );
    final following = _narrationReadAlong;
    if (following) _stopReadAlong();
    _forkSetState(() {
      _narration = null;
      if (following) _readAlongOn = false;
    });
    if (following) unawaited(_toggleReadAlong());
  }

  Future<void> _forkLoadSettings() async {
    await _publisherStyling.load();
    await _loadReaderAppearance();
    // Resolve saved BookOrbit font IDs before the initial theme is built.
    try {
      await ReaderFontService().load();
    } catch (error) {
      debugPrint('[EbookReader] Could not read cached fonts: $error');
    }
    final prefs = await SharedPreferences.getInstance();
    _controlsHideAfter = prefs.getInt(EbookReaderViewState._kControlsHide) ?? 5;
    _tapZones = await ReaderTapZones.load();
    _pinTop = await ScopedPrefs.getBool(EbookReaderViewState._kPinTop) ?? false;
    await _word.load();
    final barProgress = await ScopedPrefs.getString(
      EbookReaderViewState._kTopBarProgress,
    );
    if (barProgress == 'chapter' || barProgress == 'both')
      _topBarProgress = barProgress!;
    _keepAwake =
        await ScopedPrefs.getBool(EbookReaderViewState._kKeepAwake) ?? true;
    _barAction =
        await ScopedPrefs.getString(EbookReaderViewState._kBarAction) ??
        'speed';
    if (mounted) _syncScreenWake();
    _volumeNavMode = await PlayerSettings.getEreaderVolumeNav();
    _volumeNavWhilePlaying =
        await PlayerSettings.getEreaderVolumeNavWhilePlaying();
    _translateWith = await PlayerSettings.getEreaderTranslateWith();
    _translators = await TranslateService.available();
    _autoScrollWpm = (await PlayerSettings.getEreaderAutoScrollWpm())
        .clamp(
          EbookReaderViewState._autoScrollMin,
          EbookReaderViewState._autoScrollMax,
        )
        .toDouble();
    if (mounted) _forkSetState(() {});
  }

  /// Turns the page the way the reader has chosen. The slide plays inside
  /// the page itself; the curl is drawn here, over pictures of the page.
  /// [fresh] pictures the page as it is right now rather than trusting the
  /// one taken when it came up (read along recolors it as it goes).
  Future<void> _forkTurnPage(bool forward, {bool fresh = false}) async {
    final c = _epubController;
    if (c == null) return;
    if (_curlOn && _curling && _curlDragForward == null && !_curlDragReady) {
      // Quick taps each get their own turn: this one hurries along, and the
      // next plays right after it rather than jumping the page.
      if (_pendingTurns.length < 3) _pendingTurns.add(forward);
      _curl.hurry();
      return;
    }
    if (!_curlOn || _curling) {
      // A turn in the middle of a drag stops it and turns at once.
      if (_curling) _stopCurl();
      forward ? c.next() : c.prev();
      return;
    }
    final run = ++_curlRun;
    _curling = true;
    try {
      await _peeking;
      if (run != _curlRun) return;
      final shot = (fresh ? null : _readyCurlShot) ?? await _pictureOfPage();
      if (run != _curlRun) return;
      if (shot == null) {
        forward ? c.next() : c.prev();
        return;
      }
      final origin = _turnOrigin(forward);
      // A turn asked for fresh (read along, with its highlight just moved)
      // doesn't use a picture of the next page taken before.
      final next = forward && !fresh ? _readyNextShot : null;
      if (next != null) {
        // The next page is pictured already: it shows past the turning page
        // from the start, and the live page turns under them both.
        _curl.show(shot, under: next, origin: origin, grabY: origin.dy);
        await WidgetsBinding.instance.endOfFrame;
        if (run != _curlRun) return;
        _curlTurning = _turnUnderLiveCurl(
          c,
          true,
          run,
          wait: const Duration(milliseconds: 700),
          leaving: shot,
        );
        await _settleCurl(away: true);
        await _curlTurning;
      } else if (forward || _revealsUnder) {
        final curl = _rolls;
        _curl.show(shot, origin: origin, grabY: origin.dy, blankUnder: curl);
        final w = _curl.size.width;
        if (curl) {
          // The page underneath takes a fifth of a second or so to turn, and
          // until it has only plain paper can show past the turning page. So
          // the page only stirs while it does, showing next to none of it,
          // and turns over at speed once the next page is there to see.
          _curl.follow(Offset(w * 0.97, origin.dy));
          _curl.creep(
            Offset(w * 0.9, origin.dy),
            const Duration(milliseconds: 300),
          );
        }
        await WidgetsBinding.instance.endOfFrame;
        if (run != _curlRun) return;
        await _turnUnderLiveCurl(
          c,
          forward,
          run,
          wait: const Duration(milliseconds: 350),
          leaving: shot,
        );
        if (run != _curlRun) return;
        await _settleCurl(away: true);
      } else {
        final kept = _shotBefore[_currentCfi];
        if (kept == null) {
          // The page before has to be turned to and pictured first.
          _curl.show(shot);
          _curl.stirBack();
        }
        final prev =
            kept ??
            await _turnUnderCurl(c, forward: false, cover: shot, run: run);
        if (prev == null || run != _curlRun) return;
        _curl.show(
          prev,
          under: shot,
          away: 1,
          origin: origin,
          grabY: origin.dy,
        );
        if (kept != null) await _turnBehindKept(c, run);
        if (run != _curlRun) return;
        await _settleCurl(away: false, laying: true);
        await _curlTurning;
      }
    } finally {
      if (run == _curlRun) _endCurl();
    }
  }

  /// Turns the real page while a picture covers it, and waits for it to land.
  Future<bool> _forkTurnUnderCover(
    EpubController c,
    bool forward,
    int run,
  ) async {
    final landed = _curlLanded = Completer<bool>();
    forward ? c.next() : c.prev();
    final moved = await landed.future.timeout(
      const Duration(milliseconds: 700),
      onTimeout: () => false,
    );
    if (identical(_curlLanded, landed)) _curlLanded = null;
    if (!moved || run != _curlRun) return false;
    // Let the page paint before it is pictured.
    await Future.delayed(const Duration(milliseconds: 40));
    return run == _curlRun;
  }

  /// Pictures the page once it has settled, so the next curl starts at once.
  void _forkQueueCurlShot() {
    if (!_curlOn) return;
    _curlShotTimer?.cancel();
    _curlShotTimer = Timer(const Duration(milliseconds: 300), () async {
      // One picturing at a time: while the next page is pictured, the page
      // is a page ahead, and a picture taken then would be of that page.
      if (_shooting) {
        _queueCurlShot();
        return;
      }
      if (!mounted || _curling || !_curlOn) return;
      _shooting = true;
      try {
        final cfi = _currentCfi;
        final looks = _shotLooks;
        final shot = await _pictureOfPage();
        if (shot == null ||
            !mounted ||
            _curling ||
            _currentCfi != cfi ||
            looks != _shotLooks)
          return;
        _curlShot = shot;
        _curlShotCfi = cfi;
        if (_picturesAhead && cfi != null && _nextShotCfi != cfi) {
          final peek = _peeking = _pictureNextPage(cfi, shot, looks);
          await peek;
          if (identical(_peeking, peek)) _peeking = null;
        }
        // A turn back shows the page before at once too, rather than
        // turning to it and picturing it while the finger waits.
        if (_picturesAhead &&
            cfi != null &&
            !_curling &&
            _currentCfi == cfi &&
            looks == _shotLooks &&
            _shotBefore[cfi] == null) {
          final peek = _peeking = _pictureNextPage(
            cfi,
            shot,
            looks,
            back: true,
          );
          await peek;
          if (identical(_peeking, peek)) _peeking = null;
        }
      } finally {
        _shooting = false;
      }
    });
  }

  Future<void> _forkStartCurlDrag(bool forward, Offset start) async {
    final c = _epubController;
    if (c == null) return;
    final run = ++_curlRun;
    _curling = true;
    _curlDragReady = false;
    await _peeking;
    if (run != _curlRun) return;
    final shot = _readyCurlShot ?? await _pictureOfPage();
    if (run != _curlRun) return;
    if (shot == null) {
      _endCurl();
      forward ? c.next() : c.prev();
      return;
    }
    if (forward || _revealsUnder) {
      // Plain paper shows past the curl until the page underneath has
      // turned, rather than this page again.
      final next = forward ? _readyNextShot : null;
      _curl.show(
        shot,
        under: next,
        grabY: start.dy,
        origin: start,
        blankUnder: _rolls && next == null,
      );
      await WidgetsBinding.instance.endOfFrame;
      if (run != _curlRun) return;
      _curlTurning = _turnUnderLiveCurl(
        c,
        forward,
        run,
        wait: const Duration(milliseconds: 700),
        leaving: shot,
      );
    } else {
      final kept = _shotBefore[_currentCfi];
      if (kept == null) {
        // The page before has to be turned to and pictured first.
        _curl.show(shot);
        _curl.stirBack();
      }
      final prev =
          kept ??
          await _turnUnderCurl(c, forward: false, cover: shot, run: run);
      if (run != _curlRun) return;
      if (prev == null) {
        _endCurl();
        return;
      }
      _curl.show(prev, under: shot, away: 1, grabY: start.dy, origin: start);
      if (kept != null) {
        await _turnBehindKept(c, run);
        if (run != _curlRun) return;
      }
    }
    _curlDragReady = true;
    final decided = _curlDragDecision;
    if (decided != null) {
      unawaited(_endCurlDrag(forward, decided, run));
    } else {
      _curl.follow(_curlDragPoint(forward, _curlDragLast));
    }
  }

  /// A finger held long enough to select a word is not a tap. Its copies
  /// from the page's own touch events are dropped too, by the tap debounce.
  bool _forkHeldUp() {
    final now = DateTime.now();
    if (!forkIsLongPress(_curlDownTime, now)) return false;
    _lastReaderTap = now;
    return true;
  }

  /// Pulling back, the fold follows the finger rather than the page's edge,
  /// so the page comes in from the left instead of half of it at once. The
  /// other drawn turns go by how far across the page the finger has come.
  Offset _forkCurlDragPoint(bool forward, Offset at) {
    final w = _curl.size.width;
    if (_turnNow == 'curl') {
      final x = _readerRtl ? w - at.dx : at.dx;
      return Offset(forward ? x : 2 * x - w, at.dy);
    }
    final movement = _curlDragStart.dx - at.dx;
    final moved = forward != _readerRtl ? movement : -movement;
    // A flip turns as far as the finger has moved, as Play Books does: it
    // has gone once the finger has come 0.84 of the way across.
    if (_turnNow == 'flip') {
      final share = moved / (w * 0.84);
      final away = (forward ? share : 1 - share).clamp(0.0, 1.0);
      return Offset(w - 2 * w * away, at.dy);
    }
    final away = (moved / (w * 0.8)).clamp(0.0, 1.0);
    return Offset(w - 2 * w * away, at.dy);
  }

  void _forkCurlDragMove(PointerMoveEvent e) {
    final down = _curlDownAt;
    if (down == null || e.pointer != _curlPointer) return;
    final d = e.localPosition - down;
    final at = e.localPosition + _curlInset.topLeft;
    if (_curlDragForward == null) {
      // From near a side the page can be taken by its corner and flipped up
      // on a slant; elsewhere only a sideways drag turns it.
      final w = _curl.size.width;
      final nearSide = w > 0 && (down.dx < w * 0.3 || down.dx > w * 0.7);
      // Judged once the finger has come a little way, by which way it went.
      if (d.distance < 14) return;
      if (d.dx.abs() < d.dy.abs() * (nearSide ? 0.5 : 1.2)) {
        _curlDownAt = null;
        return;
      }
      // A finger that rested before moving was pressing to select text.
      if (_selectionText != null ||
          DateTime.now().difference(_curlDownTime) >
              const Duration(milliseconds: 400)) {
        _curlDownAt = null;
        return;
      }
      _curlDragForward = (d.dx < 0) != _readerRtl;
      // The real page turns as the drag starts, long before the finger
      // lifts; read along has to know now, or it pulls the page back to the
      // narration mid turn.
      _userMoved('swipe');
      _curlDragLast = at;
      _curlDragStart = down + _curlInset.topLeft;
      unawaited(_startCurlDrag(_curlDragForward!, down + _curlInset.topLeft));
    }
    _curlDragLast = at;
    _curlDragTrack.add((e.timeStamp, at.dx));
    if (_curlDragTrack.length > 6) _curlDragTrack.removeAt(0);
    if (_curlDragReady) _curl.follow(_curlDragPoint(_curlDragForward!, at));
  }

  /// Whether the page and the audio may move each other. A book with its own
  /// audiobook beside a read along EPUB does that only with Sync reading and
  /// listening on, as any book with both does.
  Future<bool> _forkNarrationMovesSpots() async {
    await _audioMetaLookup;
    if (!_hasAudio || _audioIsNarration) return true;
    return PlayerSettings.getSyncReadingListening();
  }

  void _forkRestoreHighlights() {
    _epubController?.webViewController?.addJavaScriptHandler(
      handlerName: 'absorbCfiText',
      callback: (args) {
        final cfi = args.isNotEmpty ? '${args[0]}' : '';
        final resolved = args.length > 1 ? '${args[1]}' : '';
        String? stored;
        for (final x in _annotations) {
          if (x.cfi == cfi) {
            stored = x.selectedText;
            break;
          }
        }
        String cut(String? s) {
          final t = (s ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
          return t.length <= 60 ? t : '${t.substring(0, 60)}...';
        }

        debugPrint(
          '[Highlight] cfi check stored="${cut(stored)}" '
          'resolves="${cut(resolved)}" cfi=$cfi',
        );
      },
    );
    for (final a in _annotations) {
      if (a.type == AnnotationType.highlight && a.color != null) {
        _paintHighlight(a.cfi, a.color!);
        _probeHighlightCfi(a.cfi);
      }
    }
    // The layout is still settling when these first draw (load-rescue and
    // settle re-displays, font apply), and the boxes don't follow the text
    // when it moves - repaint once things calm down.
    // The pictures taken for page turns show the boxes where they were, so
    // they are taken again too.
    Future.delayed(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      _repaintHighlightMarks();
      _refreshCurlShot();
    });
    Future.delayed(const Duration(milliseconds: 2600), () {
      if (!mounted) return;
      _repaintHighlightMarks();
      _refreshCurlShot();
    });
  }

  Future<ui.Image?> _forkPictureOfPage() async {
    final wc = _epubController?.webViewController;
    if (wc == null) return null;
    try {
      // The web view sometimes hands back a black picture while it is still
      // drawing; turned over the page, that blacks the screen out. Try again
      // once it has drawn, and turn without the curl if it is still black.
      for (var attempt = 0; attempt < 2; attempt++) {
        if (attempt > 0) {
          await WidgetsBinding.instance.endOfFrame;
          await Future.delayed(const Duration(milliseconds: 60));
          if (!mounted) return null;
        }
        final bytes = await wc.takeScreenshot(
          screenshotConfiguration: ScreenshotConfiguration(
            compressFormat: CompressFormat.JPEG,
            quality: 92,
          ),
        );
        if (bytes == null || bytes.isEmpty) return null;
        if (!mounted) return null;
        if (await _pictureIsBlank(bytes)) {
          debugPrint(
            '[PageCurl] the picture of the page came back black (try ${attempt + 1})',
          );
          continue;
        }
        final codec = await ui.instantiateImageCodec(bytes);
        final image = (await codec.getNextFrame()).image;
        return image;
      }
      return null;
    } catch (e) {
      debugPrint('[PageCurl] could not picture the page: $e');
      return null;
    }
  }

  /// The reader moved to a new page. Mid-turn, the rest waits for the turn
  /// to finish: it rebuilds the reader, which held the turn still for a
  /// tenth of a second or more and made it jump to the end.
  void _forkRelocated(EpubLocation value) {
    if (_curling) {
      // Turning off the start page drops a jump still waiting for its saved
      // percentage, now, as it would have.
      if (value.startCfi != _firstShownCfi) _pendingPercentJump = null;
      _relocatedInTurn = value;
      return;
    }
    _settleRelocation(value);
  }
}
