part of '../ebook_reader_view.dart';

// Fork-owned: text to speech for an EPUB with no narration and no audiobook.
// It starts where read along starts (the read along button, or the play
// button on a selection) and follows the voice the way read along follows a
// narration: the sentence and word lit, the page turned or scrolled as the
// voice gets there, browsing away left alone until "Back to narration". The
// player bar becomes the voice's own. See FORK_NOTES.md.

class _ForkTtsReader {
  ForkTtsSession? session;
  ForkTtsChoice? choice;
  bool forBook = false;
  bool audioKnown = false;
  bool noAudio = false;
  bool watching = false;
  // Kept reading while the app is out of sight; read along comes back on
  // with the app.
  bool background = false;
  bool fellBack = false;
  // While the phone's voice stands in for BookOrbit's: the BookOrbit voice
  // to go back to, and the timer that asks the server whether it answers.
  ForkTtsChoice? serverChoice;
  bool serverForBook = false;
  BookOrbitApiService? api;
  Timer? backToServer;
  bool probing = false;
  // One engine asks each time, so its player and the clip it fetched carry
  // over to the next ask and to the hand back.
  ForkServerTts? probe;
  // The voice sheet is open: BookOrbit isn't handed back meanwhile, so the
  // voice the sheet changes is the one that ends up reading.
  bool sheetOpen = false;
  // The section that is being read, so the page script can be put back
  // after the page was remounted.
  String? href;
  // Waiting at a section's end while the reader browses elsewhere.
  Completer<void>? endHold;
  // The next section being loaded. A pause and play meanwhile asks for it
  // again; a second load found the first one's section already in and
  // stopped the reading.
  Future<bool>? nextSection;
  AppLifecycleListener? lifecycle;
  VoidCallback? playerListener;
  bool starting = false;
  // Play from a selection is finding its sentence: the voice is quiet and
  // the page stays where the reader is, not following the old sentence.
  bool jumping = false;
  (int, int, int)? pending;
  bool following = false;
  int lastI = -1;
  int lastA = -1;
  int lastB = -1;
  int wentTo = -1;
  int color = 0;
  DateTime turnAt = DateTime.fromMillisecondsSinceEpoch(0);
}

final _forkTtsOf = Expando<_ForkTtsReader>();

extension _ForkTts on EbookReaderViewState {
  _ForkTtsReader get _ftts => _forkTtsOf[this] ??= _ForkTtsReader();

  bool get _forkTtsActive => _ftts.session != null;

  /// Whether read along here would be text to speech: an EPUB with no
  /// narration and no audiobook, once both are known.
  bool get _forkTtsOffered {
    final t = _ftts;
    // The narration lookup starts once the book file is in; until then
    // nothing is known.
    if (!t.watching && _narrationLookup != null) {
      t.watching = true;
      unawaited(() async {
        final enabled = await ForkTtsSettings.enabled();
        await Future.wait([
          _narrationLookup!,
          if (_audioMetaLookup != null) _audioMetaLookup!,
        ]).timeout(const Duration(seconds: 20), onTimeout: () => const []);
        // A book lookup that never answered (offline, a server error) leaves
        // the audio unknown; a downloaded audiobook still counts.
        final audio =
            _hasAudio ||
            (_audioLibraryId == null &&
                DownloadService().isDownloaded(widget.itemId));
        t.noAudio = !audio;
        t.audioKnown = enabled;
        if (mounted && enabled) _forkSetState(() {});
      }());
    }
    return t.audioKnown &&
        t.noAudio &&
        !AppPlatform.isWeb &&
        !_useNarration &&
        !_hasAudio &&
        (t.session != null ||
            AudioPlayerService().currentItemId != widget.itemId);
  }

  /// The play button on a selection, in place of read along's.
  Widget _forkTtsSelectionButton(ColorScheme cs) => IconButton(
    icon: Icon(Icons.play_arrow_rounded, color: cs.onSurfaceVariant),
    tooltip: AppLocalizations.of(context)!.narrationPlayFromHere,
    onPressed: () {
      final cfi = _selectionCfi;
      _dismissSelection();
      if (cfi != null) unawaited(_forkTtsPlayFrom(cfi));
    },
  );

  /// The play row in a highlight's sheet, in place of read along's.
  Widget _forkTtsHighlightTile(BuildContext ctx, ColorScheme cs, String cfi) =>
      ListTile(
        leading: Icon(Icons.play_arrow_rounded, color: cs.onSurfaceVariant),
        title: Text(AppLocalizations.of(context)!.narrationPlayFromHere),
        onTap: () {
          Navigator.pop(ctx);
          unawaited(_forkTtsPlayFrom(cfi));
        },
      );

  Future<void> _forkTtsToggle() async {
    if (_forkTtsActive) {
      _stopReadAlong();
      return;
    }
    await _forkTtsStart(null);
  }

  /// The play button on a selection: read from the sentence it is in.
  Future<void> _forkTtsPlayFrom(String cfi) async {
    final t = _ftts;
    final s = t.session;
    if (s == null) {
      await _forkTtsStart(cfi);
      return;
    }
    if (t.jumping) return;
    t.jumping = true;
    t.pending = null;
    try {
      await s.halt();
      final at = await _forkTtsLoad(cfi, reuse: true);
      if (!mounted || !identical(t.session, s)) return;
      if (at == null) {
        showOverlayToast(
          context,
          "Couldn't find that spot to read from",
          icon: Icons.record_voice_over_rounded,
        );
        t.jumping = false;
        await s.restartSentence();
        return;
      }
      debugPrint(
        '[TTS] reading on from sentence ${at.$2} of ${at.$1.length} (a selection)',
      );
      t.href = at.$3;
      s.load(at.$1, at.$2);
      t.wentTo = -1;
      _forkSetState(() => _readAlongBrowsing = false);
      t.jumping = false;
      await s.jumpTo(at.$2);
      s.play();
    } finally {
      t.jumping = false;
    }
  }

  Future<void> _forkTtsInstall() async {
    final wc = _epubController?.webViewController;
    if (wc == null) return;
    _ftts.color = _readerHighlightColor;
    // Read along's painter goes in first: the sentences are lit with it.
    await _narrationInstall();
    await wc.evaluateJavascript(
      source: forkTtsBootstrap(
        _readerHighlightColor,
        eink: PlayerSettings.einkMode,
      ),
    );
  }

  /// The page script, put back with the section being read when a remount
  /// took it away. False when it could not be.
  Future<bool> _forkTtsEnsure() async {
    final wc = _epubController?.webViewController;
    if (wc == null) return false;
    final have = await wc.evaluateJavascript(
      source: 'window.__absorbTTS ? __absorbTTS.href : ""',
    );
    if (have is String && have.isNotEmpty) return true;
    final href = _ftts.href;
    if (href == null || href.isEmpty) return false;
    await _forkTtsInstall();
    return await wc.evaluateJavascript(
          source:
              '__absorbTTS.href = ${jsonEncode(href)}; __absorbTTS.reload()',
        ) ==
        true;
  }

  /// The sentences of the section at [cfi] (or the page in view) and the
  /// one to start on.
  /// [reuse]: while reading, the scripts already in the page are kept;
  /// putting them in again is most of the wait before the voice moves on.
  Future<(List<String>, int, String)?> _forkTtsLoad(
    String? cfi, {
    bool reuse = false,
  }) async {
    final wc = _epubController?.webViewController;
    if (wc == null) return null;
    final have =
        reuse &&
        await wc.evaluateJavascript(
              source:
                  '!!(window.__absorbTTS && window.__absorbMO && __absorbTTS.viewAt)',
            ) ==
            true;
    if (!have) await _forkTtsInstall();
    final raw = await wc.evaluateJavascript(
      source: '__absorbTTS.load(${cfi == null ? 'null' : jsonEncode(cfi)})',
    );
    return _forkTtsParse(raw);
  }

  (List<String>, int, String)? _forkTtsParse(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      final d = jsonDecode(raw) as Map<String, dynamic>;
      final texts = (d['texts'] as List).map((e) => '$e').toList();
      if (texts.isEmpty) return null;
      return (texts, (d['start'] as num?)?.toInt() ?? 0, '${d['href'] ?? ''}');
    } catch (e) {
      debugPrint('[TTS] page answer not read: $e');
      return null;
    }
  }

  Future<void> _forkTtsStart(String? cfi) async {
    final t = _ftts;
    if (t.starting) return;
    t.starting = true;
    try {
      final auth = context.read<AuthProvider>();
      final api = auth.apiService;
      final player = AudioPlayerService();
      if (_autoScroll) {
        await _epubController?.autoScrollStop();
        if (mounted) {
          _forkSetState(() {
            _autoScroll = false;
            _autoScrollPaused = false;
          });
        }
      }
      final at = await _forkTtsLoad(cfi);
      if (!mounted) return;
      if (at == null) {
        showOverlayToast(
          context,
          'Nothing to read here',
          icon: Icons.record_voice_over_rounded,
        );
        return;
      }
      // Pause the book only once there is text to read, so a page with
      // nothing to read leaves it playing.
      if (player.isPlaying) await player.pause();
      if (!mounted) return;
      final saved = await ForkTtsSettings.forBook(
        widget.itemId,
        bookOrbit: auth.isBookOrbit && !_otherAccount,
      );
      t.forBook = await ForkTtsSettings.hasBookChoice(widget.itemId);
      final serverSpeed =
          !t.forBook && !await ForkTtsSettings.hasDefaultSpeed();
      final (engine, choice) = await forkTtsPrepare(
        saved,
        _otherAccount ? null : api,
        serverSpeed: serverSpeed,
      );
      if (!mounted) {
        unawaited(engine.dispose());
        return;
      }
      if (saved.engine == ForkTtsEngineKind.server &&
          choice.engine == ForkTtsEngineKind.device) {
        showOverlayToast(
          context,
          'BookOrbit has no voices, reading with the phone',
          icon: Icons.record_voice_over_rounded,
        );
      }
      t.choice = choice;
      final heard = choice.voice;
      if (heard != null)
        unawaited(ForkTtsSettings.noteVoice(choice.engine, heard.id));
      final session = ForkTtsSession(
        engine: engine,
        onMark: _forkTtsMark,
        onSectionEnd: _forkTtsNextSection,
        onError: _forkTtsError,
      )..load(at.$1, at.$2);
      t.session = session;
      t.href = at.$3;
      t.wentTo = -1;
      t.lastI = -1;
      t.background = false;
      t.fellBack = false;
      t.api = _otherAccount || api is! BookOrbitApiService ? null : api;
      t.lifecycle = AppLifecycleListener(onResume: _forkTtsResumed);
      // The book's own player starting (a headset, the notification) means
      // the voice gives way.
      t.playerListener = () {
        final s = _ftts.session;
        if (s != null && s.playing && AudioPlayerService().isPlaying)
          unawaited(s.pause());
      };
      player.addListener(t.playerListener!);
      _forkSetState(() {
        _readAlongOn = true;
        _readAlongBrowsing = false;
      });
      _syncScreenWake();
      debugPrint(
        '[TTS] reading ${widget.itemId} with the ${choice.engine.name} voice '
        '${choice.voice?.label ?? '(default)'} from sentence ${at.$2} of ${at.$1.length}',
      );
      ForkTtsMediaBridge.attach(
        session,
        itemId: widget.itemId,
        title: widget.title,
      );
      session.play();
    } catch (e) {
      debugPrint('[TTS] start failed: $e');
      if (mounted) {
        showOverlayToast(
          context,
          'Text to speech could not start',
          icon: Icons.error_outline_rounded,
        );
      }
    } finally {
      t.starting = false;
    }
  }

  /// Read along stopping, from anywhere: the voice stops with it. Going to
  /// the background is the one stop it outlives, the way a narration's
  /// audio does: read along comes back on with the app.
  void _forkTtsStop() {
    final t = _ftts;
    final s = t.session;
    if (s == null) return;
    if (!_readerActive && _readAlongResume && _readAlongOn && !t.background) {
      debugPrint('[TTS] app backgrounded - the voice reads on');
      t.background = true;
      return;
    }
    t.session = null;
    t.pending = null;
    t.nextSection = null;
    t.background = false;
    t.backToServer?.cancel();
    t.backToServer = null;
    t.serverChoice = null;
    unawaited(t.probe?.dispose());
    t.probe = null;
    t.lifecycle?.dispose();
    t.lifecycle = null;
    final l = t.playerListener;
    if (l != null) AudioPlayerService().removeListener(l);
    t.playerListener = null;
    final hold = t.endHold;
    t.endHold = null;
    if (hold != null && !hold.isCompleted) hold.complete();
    ForkTtsMediaBridge.detach(s);
    s.dispose();
    try {
      _epubController?.webViewController
          ?.evaluateJavascript(
            source: 'window.__absorbTTS && __absorbTTS.clear()',
          )
          .catchError((_) => null);
    } catch (_) {}
  }

  /// Back in the foreground: read along is on again and the page goes to
  /// the sentence the voice reached meanwhile.
  void _forkTtsResumed() {
    final t = _ftts;
    final s = t.session;
    if (s == null || !t.background || !mounted) return;
    t.background = false;
    _forkSetState(() {
      _readAlongOn = true;
      _readAlongBrowsing = false;
    });
    _syncScreenWake();
    // After the reader has put its own page back.
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted && identical(_ftts.session, s)) unawaited(_forkTtsBack());
    });
  }

  /// The voice could not read. A BookOrbit voice falls back to the phone's
  /// once, and reading goes on; anything else is said and reading stops.
  Future<void> _forkTtsError(String message) async {
    final t = _ftts;
    final s = t.session;
    if (!mounted || s == null) return;
    // Paused while BookOrbit was waited for: the phone takes over, silent
    // until play.
    final wanted = !s.held;
    if (s.engine is ForkServerTts && !t.fellBack) {
      t.fellBack = true;
      t.serverChoice = t.choice;
      t.serverForBook = t.forBook;
      final c = await forkTtsDeviceChoice(t.choice?.speed ?? 1.0);
      final dev = ForkDeviceTts();
      await dev.setVoice(c.voice);
      await dev.setSpeed(c.speed);
      if (!mounted || !identical(t.session, s)) {
        unawaited(dev.dispose());
        return;
      }
      t.choice = c;
      t.forBook = false;
      await s.swapEngine(dev);
      if (wanted) s.play();
      t.backToServer?.cancel();
      t.backToServer = Timer.periodic(
        kForkTtsServerRecheck,
        (_) => _forkTtsTryServer(),
      );
      if (mounted) {
        showOverlayToast(
          context,
          "BookOrbit's voice isn't answering, reading with the phone for now",
          icon: Icons.record_voice_over_rounded,
        );
      }
      return;
    }
    showOverlayToast(context, message, icon: Icons.error_outline_rounded);
  }

  /// While the phone stands in: BookOrbit is asked for the sentence after
  /// the one being read, and once it answers its voice takes over again
  /// from that sentence, already fetched.
  Future<void> _forkTtsTryServer() async {
    final t = _ftts;
    final s = t.session;
    final c = t.serverChoice;
    final api = t.api;
    if (s == null || c == null || api == null) {
      t.backToServer?.cancel();
      t.backToServer = null;
      unawaited(t.probe?.dispose());
      t.probe = null;
      return;
    }
    if (t.probing ||
        t.sheetOpen ||
        !s.playing ||
        s.engine is ForkServerTts ||
        s.sentences.isEmpty)
      return;
    // At a section's last sentence there is no next one in hand to ask for.
    if (s.index + 1 >= s.sentences.length) return;
    t.probing = true;
    final server = t.probe ??= ForkServerTts(api);
    try {
      await server.setVoice(c.voice);
      await server.setSpeed(c.speed);
      final next = s.sentences[s.index + 1];
      final ok = await server
          .ready(next)
          .timeout(const Duration(seconds: 12), onTimeout: () => false);
      if (!ok ||
          !mounted ||
          !identical(t.session, s) ||
          // A voice picked while it was asked: the next ask uses it.
          !identical(t.serverChoice, c) ||
          t.sheetOpen ||
          s.engine is ForkServerTts)
        return;
      t.backToServer?.cancel();
      t.backToServer = null;
      t.choice = c;
      t.forBook = t.serverForBook;
      t.serverChoice = null;
      t.fellBack = false;
      t.probe = null;
      s.handOver(server);
      debugPrint('[TTS] BookOrbit answers again - back to its voice');
      if (mounted) {
        showOverlayToast(
          context,
          "Back to BookOrbit's voice",
          icon: Icons.record_voice_over_rounded,
        );
      }
    } catch (e) {
      debugPrint('[TTS] BookOrbit still not answering: $e');
    } finally {
      t.probing = false;
    }
  }

  void _forkTtsMark(int i, int a, int b) {
    final t = _ftts;
    if (t.jumping) return;
    t.pending = (i, a, b);
    if (!t.following) unawaited(_forkTtsFollow());
  }

  Future<void> _forkTtsFollow() async {
    final t = _ftts;
    t.following = true;
    try {
      while (t.pending != null) {
        final (i, a, b) = t.pending!;
        t.pending = null;
        await _forkTtsShow(i, a, b);
      }
    } catch (e) {
      debugPrint('[TTS] follow failed: $e');
    } finally {
      t.following = false;
    }
  }

  Future<void> _forkTtsShow(int i, int a, int b, {bool force = false}) async {
    final t = _ftts;
    final wc = _epubController?.webViewController;
    if (!mounted || t.session == null || wc == null) return;
    // The page is a page ahead while the next one is pictured.
    if (_peeking != null && !force) return;
    t.lastI = i;
    t.lastA = a;
    t.lastB = b;
    // Out of sight the page is left alone; it catches up on the way back.
    if (!_readerActive && !force) return;
    if (t.color != _readerHighlightColor) {
      t.color = _readerHighlightColor;
      final hex = cssHex(t.color);
      await wc.evaluateJavascript(
        source:
            'window.__absorbTTS && __absorbTTS.setColor("$hex"); '
            'window.__absorbMO && __absorbMO.setColor("$hex")',
      );
    }
    // Painted as read along paints: its style, motion and word or sentence
    // setting, so there is one look to set for both.
    final s = t.session!;
    final show = forkTtsShowSource(
      i,
      a,
      b,
      style: ForkReadAlongStyle.current,
      byWord: _readAlongWordMode,
      pace: s.playing ? s.engine.pace : 0,
      calm: _forkCalmWanted,
    );
    var where = await wc.evaluateJavascript(source: show);
    if (where == '' || where == null) {
      // A layout change remounts the page and its script goes with it.
      if (await _forkTtsEnsure())
        where = await wc.evaluateJavascript(source: show);
    } else if (where == 'missing') {
      // The section was laid out again: the same sentences, new ranges.
      if (await wc.evaluateJavascript(source: '__absorbTTS.reload()') == true) {
        where = await wc.evaluateJavascript(source: show);
      }
    }
    // A selection was played from meanwhile: the page is left for it.
    if (!mounted || where is! String || (t.jumping && !force)) return;
    final now = DateTime.now();
    if (_readAlongBrowsing && !force) {
      if ((where == 'on' || where == 'low') &&
          now.difference(_readAlongBrowseAt) > const Duration(seconds: 2)) {
        _forkSetState(() => _readAlongBrowsing = false);
      }
      return;
    }
    // A finger on the page is turning it; the page is the reader's until
    // they let go.
    if (!force && _curlPointer != null) return;
    if (!force && now.difference(t.turnAt) < const Duration(milliseconds: 700))
      return;
    if (_scroll && (where == 'after' || where == 'before' || where == 'low')) {
      t.turnAt = now;
      await wc.evaluateJavascript(source: '__absorbTTS.reveal($i, $a, $b)');
    } else if (where == 'far-after' ||
        where == 'far-before' ||
        (force && (where == 'after' || where == 'before'))) {
      t.turnAt = now;
      _readAlongTurnPending = now;
      await wc.evaluateJavascript(source: '__absorbTTS.go($i)');
    } else if (where == 'after' || where == 'before') {
      t.turnAt = now;
      _readAlongTurnPending = now;
      unawaited(_turnPage(where == 'after', fresh: true));
    } else if (where == 'missing' && (t.wentTo != i || force)) {
      t.wentTo = i;
      t.turnAt = now;
      _readAlongTurnPending = now;
      await wc.evaluateJavascript(source: '__absorbTTS.go($i)');
    }
  }

  /// The section ran out: on to the next one, once it is on screen. While
  /// the reader is browsing, the page stays theirs: the voice waits at the
  /// section's end until "Back to narration".
  Future<bool> _forkTtsNextSection() {
    final t = _ftts;
    final had = t.nextSection;
    if (had != null) return had;
    late final Future<bool> f;
    f = t.nextSection = _forkTtsLoadNextSection().whenComplete(() {
      if (identical(t.nextSection, f)) t.nextSection = null;
    });
    return f;
  }

  Future<bool> _forkTtsLoadNextSection() async {
    final t = _ftts;
    final wc = _epubController?.webViewController;
    final s = t.session;
    if (wc == null || s == null) return false;
    if (_readAlongBrowsing) {
      final hold = t.endHold = Completer<void>();
      await hold.future;
      if (!mounted || !identical(t.session, s)) return false;
    }
    await _forkTtsEnsure();
    for (var hops = 0; hops < 5; hops++) {
      _readAlongTurnPending = DateTime.now();
      final href = await wc.evaluateJavascript(
        source: 'window.__absorbTTS ? __absorbTTS.next() : ""',
      );
      if (href is! String || href.isEmpty) return false;
      (List<String>, int, String)? at;
      for (var tries = 0; tries < 40 && at == null; tries++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (!mounted || !identical(_ftts.session, s)) return false;
        final raw = await wc.evaluateJavascript(
          source:
              'window.__absorbTTS ? __absorbTTS.loadSection(${jsonEncode(href)}) : ""',
        );
        if (raw is String && raw.isNotEmpty) {
          at = _forkTtsParse(raw);
          if (at == null) break; // a section with nothing to read
        }
      }
      if (at != null) {
        // A skip back meanwhile is reading the old section again.
        if (s.index < s.sentences.length) return false;
        debugPrint('[TTS] on to $href (${at.$1.length} sentences)');
        _ftts.wentTo = -1;
        _ftts.href = at.$3;
        s.load(at.$1, 0);
        return true;
      }
    }
    return false;
  }

  /// "Back to narration": show the sentence being read.
  Future<void> _forkTtsBack() async {
    final t = _ftts;
    final s = t.session;
    if (s == null) return;
    final hold = t.endHold;
    if (hold != null) {
      // Waiting at a section's end: going on is going back.
      t.endHold = null;
      if (!hold.isCompleted) hold.complete();
      if (s.index >= s.sentences.length) return;
    }
    t.wentTo = -1;
    t.turnAt = DateTime.fromMillisecondsSinceEpoch(0);
    final a = t.lastI == s.index ? t.lastA : -1;
    final b = t.lastI == s.index ? t.lastB : -1;
    await _forkTtsShow(s.index, a, b, force: true);
    // Paused, no word comes along to light the sentence once its section is
    // back on screen, so it is lit here.
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (mounted && identical(_ftts.session, s) && !s.playing) {
      await _forkTtsShow(s.index, a, b, force: true);
    }
  }

  Future<void> _forkTtsVoiceSheet() async {
    final t = _ftts;
    final s = t.session;
    final current = t.choice;
    if (s == null || current == null) return;
    final sample = s.index < s.sentences.length
        ? s.sentences[s.index]
        : kForkTtsSample;
    // While the phone stands in, the sheet is BookOrbit's: its voices, and a
    // change saved as the BookOrbit voice to go back to.
    final api = t.api;
    final standIn = t.fellBack && api != null ? t.serverChoice : null;
    final (c, sheetForBook) = forkTtsSheetChoice(
      current: current,
      forBook: t.forBook,
      standingInFor: standIn,
      serverForBook: t.serverForBook,
    );
    final ForkTtsEngine engine;
    if (standIn != null) {
      final probe = engine = t.probe ??= ForkServerTts(api!);
      // Samples in the voice and at the speed the sheet shows.
      await probe.setVoice(standIn.voice);
      await probe.setSpeed(standIn.speed);
    } else {
      engine = s.engine;
    }
    ForkTtsChoice? picked;
    var pickedForBook = sheetForBook;
    t.sheetOpen = true;
    try {
      await showForkTtsVoiceSheet(
        context,
        engine: engine,
        choice: c,
        itemId: widget.itemId,
        forBook: sheetForBook,
        sample: sample.length > 160 ? kForkTtsSample : sample,
        beforePreview: s.pause,
        onChanged: (choice, forBook) async {
          picked = choice;
          pickedForBook = forBook;
          if (forBook) {
            await ForkTtsSettings.setForBook(widget.itemId, choice);
          } else {
            await ForkTtsSettings.setForAll(widget.itemId, choice);
          }
        },
      );
    } finally {
      t.sheetOpen = false;
    }
    final now = picked;
    if (now == null || !identical(t.session, s)) return;
    // A sample on BookOrbit's engine would talk over the phone.
    if (!identical(engine, s.engine)) await engine.stop();
    final out = forkTtsSheetOutcome(
      fellBack: t.fellBack,
      opened: c,
      picked: now,
    );
    if (out.toServer) {
      t.serverChoice = now;
      t.serverForBook = pickedForBook;
      final phone = t.choice!;
      t.choice = phone.copyWith(speed: now.speed);
      if (out.restart) {
        await s.engine.setSpeed(now.speed);
        await s.restartSentence();
      }
      // Asked now if reading, else at the next tick after play.
      unawaited(_forkTtsTryServer());
      return;
    }
    t.choice = now;
    t.forBook = pickedForBook;
    if (!out.restart) return;
    await s.engine.setVoice(now.voice);
    await s.engine.setSpeed(now.speed);
    await s.restartSentence();
  }

  Widget _forkTtsMediaBar(Color fg, Color accent) {
    final s = _ftts.session!;
    return ListenableBuilder(
      listenable: Listenable.merge([s, expressiveNotifier]),
      builder: (context, _) {
        final expressive = expressiveNotifier.value;
        final playing = s.playing;
        Widget skipShape(Widget button) => expressive
            ? ExpressiveControlBox(
                soft: true,
                width: 46,
                height: 46,
                color: fg.withValues(alpha: 0.08),
                child: Center(child: button),
              )
            : button;
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    icon: Icon(Icons.record_voice_over_rounded, color: fg),
                    tooltip: 'Voice',
                    onPressed: _forkTtsVoiceSheet,
                  ),
                ),
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    skipShape(
                      IconButton(
                        icon: Icon(Icons.skip_previous_rounded, color: fg),
                        tooltip: 'Previous sentence',
                        iconSize: expressive ? 26 : 30,
                        onPressed: () => s.skip(-1),
                      ),
                    ),
                    if (expressive) const SizedBox(width: 6),
                    IconButton(
                      icon: expressive
                          ? ExpressivePlayShape(
                              size: 46,
                              playing: playing,
                              color: accent,
                              child: Icon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 26,
                                color:
                                    ThemeData.estimateBrightnessForColor(
                                          accent,
                                        ) ==
                                        Brightness.dark
                                    ? Colors.white
                                    : Colors.black,
                              ),
                            )
                          : Icon(
                              playing
                                  ? Icons.pause_circle_filled_rounded
                                  : Icons.play_circle_filled_rounded,
                              color: accent,
                            ),
                      iconSize: 48,
                      onPressed: () {
                        // One voice at a time: the book's player gives way.
                        final player = AudioPlayerService();
                        if (!s.playing && player.isPlaying)
                          unawaited(player.pause());
                        s.toggle();
                      },
                    ),
                    if (expressive) const SizedBox(width: 6),
                    skipShape(
                      IconButton(
                        icon: Icon(Icons.skip_next_rounded, color: fg),
                        tooltip: 'Next sentence',
                        iconSize: expressive ? 26 : 30,
                        onPressed: () => s.skip(1),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 64,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    icon: Icon(Icons.keyboard_arrow_up_rounded, color: fg),
                    tooltip: AppLocalizations.of(context)!.readerMoreControls,
                    onPressed: _showReaderControls,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// In place of read along's sync pill: a quiet word while the voice is
  /// on its way, nothing otherwise.
  Widget _forkTtsPill(Color fg) {
    final s = _ftts.session!;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => AnimatedOpacity(
        opacity: s.playing && s.waiting ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: fg.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Getting the voice ready',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: fg.withValues(alpha: 0.75),
            ),
          ),
        ),
      ),
    );
  }
}
