part of '../ebook_reader_view.dart';

// Keep upstream settings available for merges while using the fork UI.
bool get _forkReaderSettings => true;

const _bookHighlightKey = 'read_along_highlight';

/// Each reader's read along calm, and one monotonic clock for all of them.
final _forkCalm = Expando<ReadAlongCalm>();
final _forkCalmClock = Stopwatch()..start();

/// Keeps a settings preview paragraph short. The first of two keeps its end,
/// so it leads into the second; the second keeps its start. Either way an
/// ellipsis marks the side that was cut.
String readerPreviewClip(String text, {required bool fromEnd}) {
  const limit = 70;
  if (text.length <= limit) return text;
  if (fromEnd) {
    final cut = text.substring(text.length - limit);
    final space = cut.indexOf(' ');
    return '…${space < 0 ? cut : cut.substring(space + 1)}';
  }
  final cut = text.substring(0, limit);
  final space = cut.lastIndexOf(' ');
  return '${space < 0 ? cut : cut.substring(0, space)}…';
}

typedef _ReaderAppearance = ({
  int fontSize,
  String fontId,
  String themeId,
  bool alignLeft,
  double lineHeight,
  double paragraphSpacing,
  int marginH,
  int marginV,
  double letterSpacing,
  double wordSpacing,
  double indent,
  bool hyphenation,
  String readerDirection,
  String readerAppearance,
  int? bookHighlightColor,
  int spread,
  bool scroll,
  String turnStyle,
  bool sentenceMode,
  int sentencesAtATime,
  int sentenceWpm,
  String sentenceTransition,
});

/// Reader background/text presets (e-reader themes). Colors are hex so they
/// feed both the WebView CSS and the Flutter overlays.
class _ForkReaderPalette extends _ReaderPalette {
  final Color accent;
  final String? darkBg;
  final String? darkFg;
  const _ForkReaderPalette(
    super.id,
    super.label,
    super.bg,
    super.fg,
    this.accent, [
    this.darkBg,
    this.darkFg,
  ]);
  _ForkReaderPalette get dark => darkBg == null
      ? this
      : _ForkReaderPalette(id, label, darkBg!, darkFg!, accent);
  bool get isDark => bgColor.computeLuminance() < 0.3;

  /// This preset as shown in [brightness]: its own dark colours, or the
  /// single-mode preset paired with it (White and AMOLED, Sepia and Gray).
  _ForkReaderPalette forBrightness(Brightness brightness) {
    final wantDark = brightness == Brightness.dark;
    if (darkBg != null) return wantDark ? dark : this;
    if (isDark == wantDark) return this;
    final partner = _kPalettePartners[id];
    return _kForkReaderPalettes.firstWhere(
      (palette) => palette.id == partner,
      orElse: () => this,
    );
  }

  /// Whether this preset has a tile of its own in [brightness].
  bool shownIn(Brightness brightness) =>
      darkBg != null || isDark == (brightness == Brightness.dark);
}

const _kPalettePartners = {
  'light': 'dark',
  'dark': 'light',
  'sepia': 'gray',
  'gray': 'sepia',
};

const _kForkReaderPalettes = [
  _ForkReaderPalette('light', 'Light', '#ffffff', '#121212', Color(0xff8bc0e9)),
  _ForkReaderPalette('sepia', 'Sepia', '#f4ecd8', '#5b4636', Color(0xff68cfc8)),
  _ForkReaderPalette('gray', 'Gray', '#333537', '#e6e6e6', Color(0xffa9d1e7)),
  _ForkReaderPalette('dark', 'AMOLED', '#000000', '#ffffff', Color(0xffa8c8ee)),
  _ForkReaderPalette(
    'default',
    'Default',
    '#f9f7f1',
    '#243743',
    Color(0xff8bc0e9),
    '#202522',
    '#ebece6',
  ),
  _ForkReaderPalette(
    'crimson',
    'Crimson',
    '#faeaf0',
    '#532c42',
    Color(0xffef749b),
    '#3d2733',
    '#f8d9e6',
  ),
  _ForkReaderPalette(
    'meadow',
    'Meadow',
    '#e3e9d5',
    '#34432a',
    Color(0xffb9db6c),
    '#303827',
    '#e0e5c1',
  ),
  _ForkReaderPalette(
    'rosewood',
    'Rosewood',
    '#f2dce0',
    '#5c3340',
    Color(0xffec909a),
    '#462e33',
    '#efd0d2',
  ),
  _ForkReaderPalette(
    'azure',
    'Azure',
    '#dce9f8',
    '#263955',
    Color(0xff88a0ed),
    '#292f47',
    '#d7dffa',
  ),
  _ForkReaderPalette(
    'dawnlight',
    'Dawnlight',
    '#edf1de',
    '#28515a',
    Color(0xff71b3d6),
    '#17373f',
    '#cee2de',
  ),
  _ForkReaderPalette(
    'ember',
    'Ember',
    '#f5e7bf',
    '#574323',
    Color(0xffe3ae6c),
    '#343025',
    '#f0dcab',
  ),
  _ForkReaderPalette(
    'aurora',
    'Aurora',
    '#e5eaf5',
    '#384459',
    Color(0xff9ebad9),
    '#323645',
    '#e2e8f4',
  ),
  _ForkReaderPalette(
    'ocean',
    'Ocean',
    '#d9eff0',
    '#20545c',
    Color(0xff6bcfdf),
    '#20353c',
    '#c5e5e6',
  ),
  _ForkReaderPalette(
    'mist',
    'Mist',
    '#efe2f6',
    '#493458',
    Color(0xffbea0de),
    '#3a2d4d',
    '#ead8f4',
  ),
];

class _ReaderLayoutDraft {
  _ReaderLayoutDraft(EbookReaderViewState reader)
    : horizontalMargin = reader._marginH,
      verticalMargin = reader._marginV,
      paragraphSpacing = reader._paragraphSpacing,
      lineHeight = reader._lineHeight,
      letterSpacing = reader._letterSpacing,
      wordSpacing = reader._wordSpacing,
      indent = reader._indent;

  int horizontalMargin, verticalMargin;
  double paragraphSpacing, lineHeight, letterSpacing, wordSpacing, indent;
}

extension _EbookReaderSettings on EbookReaderViewState {
  Future<void> _forkShowSettingsSheet() async {
    if (_settingsSheetOpen) return;
    _settingsSheetOpen = true;
    _forkCalmReadAlong(_forkCalmWanted);
    try {
      await _buildSettingsSheet();
    } finally {
      _settingsSheetOpen = false;
      _forkCalmReadAlong(_forkCalmWanted);
    }
  }

  /// Whether the read along mark should jump rather than slide: the reader's
  /// menu or settings is up, or has just gone and is still animating away.
  bool get _forkCalmWanted => (_forkCalm[this] ??= ReadAlongCalm()).wanted(
    covered: _showControls || _settingsSheetOpen,
    now: _forkCalmClock.elapsed,
  );

  /// The menu was shown or hidden: the mark stops sliding at once, rather
  /// than on the next read along tick, which may be after the bar moved.
  /// Other ways the menu closes are caught on that tick, with the same settle.
  void _forkMenuToggled() => _forkCalmReadAlong(_forkCalmWanted);

  /// A moving read along mark makes the web view redraw every frame, and
  /// the reader's own animations over it stutter; it jumps from word to word
  /// meanwhile. Each read along tick also says this (forkNarrationShow), so
  /// a calm left on while narration is paused lifts with the next tick.
  void _forkCalmReadAlong(bool on) {
    final wc = _epubController?.webViewController;
    if (wc == null) return;
    unawaited(
      wc
          .evaluateJavascript(source: forkNarrationCalmSource(on))
          .catchError((Object _) => null),
    );
  }

  Future<void> _buildSettingsSheet() async {
    final localization = AppLocalizations.of(context)!;
    unawaited(
      ReaderFontService().refreshCatalog(_readingApi).catchError((
        Object error,
      ) {
        debugPrint('[EbookReader] Could not load font catalogue: $error');
      }),
    );
    final excerpt = await _readSettingsExcerpt(localization);
    if (_settingsTab == 1 && _didLoadRescue) await _readBookDirection();
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final appTheme = Theme.of(context);
    var draft = _ReaderLayoutDraft(this);
    var scopeChanging = false;
    Future<void>? scopeChange;
    var selectingLayout = false;

    void spacing(String key, double value) {
      final em = value < 0 ? -1.0 : value;
      _refreshReader(() {
        if (key == EbookReaderViewState._kLetterSpacing) _letterSpacing = em;
        if (key == EbookReaderViewState._kWordSpacing) _wordSpacing = em;
        if (key == EbookReaderViewState._kIndent) _indent = em;
      });
      _applySettings();
      unawaited(_saveAppearance(key, em));
    }

    await showAdaptiveActionMenu(
      context: context,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      isScrollControlled: true,
      desktopScrollWrap: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final l = AppLocalizations.of(ctx)!;
          final brightness = _readerBrightness(ctx);
          final readerTheme = brightness == appTheme.brightness
              ? appTheme
              : ThemeData(
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: appTheme.colorScheme.primary,
                    brightness: brightness,
                  ),
                  useMaterial3: appTheme.useMaterial3,
                );
          final cs = readerTheme.colorScheme;
          final tt = readerTheme.textTheme;
          Widget section(String title) => Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text(title, style: _readerSectionStyle(readerTheme)),
          );

          // Spacing is stored in em but shown in px at the current font size,
          // so every length in the sheet reads in one unit.
          String pxLabel(double value) {
            if (value < 0) return l.readerParagraphSpacingBook;
            final px = value * _fontSize;
            final shown = px >= 10
                ? px.roundToDouble()
                : (px * 10).round() / 10;
            return '${EbookReaderViewState._emLabel(shown)} px';
          }

          Widget slider(
            String label,
            String Function(double) formatValue,
            double value,
            double min,
            double max,
            int divisions,
            ValueChanged<double> preview,
            ValueChanged<double> commit,
          ) => _ReaderSettingsSlider(
            label: label,
            formatValue: formatValue,
            value: value,
            minimum: min,
            maximum: max,
            divisions: divisions,
            onPreview: (value) => setSheetState(() => preview(value)),
            onCommit: commit,
          );
          // Each group is an outlined box holding its header and its rows.
          Widget expandable(String key, String title, List<Widget> children) =>
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: PlayerSettings.einkMode
                          ? cs.outline
                          : cs.onSurface.withValues(alpha: 0.26),
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ExpansionTile(
                    key: PageStorageKey(key),
                    tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                    childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: Text(title, style: _readerSectionStyle(readerTheme)),
                    children: children,
                  ),
                ),
              );
          Future<void> switchScope(bool forBook, {bool reset = false}) async {
            if (scopeChanging) return;
            setSheetState(() => scopeChanging = true);
            try {
              await _appearanceWrites;
              if (reset) {
                await _queueAppearanceWrite(
                  () => ScopedPrefs.remove(_bookAppearanceKey),
                );
                _bookAppearance.clear();
              }
              final values = await _appearanceValues(includeBook: forBook);
              if (!mounted) return;
              await _applyAppearanceScope(values, forBook: forBook);
              if (ctx.mounted)
                setSheetState(() => draft = _ReaderLayoutDraft(this));
              await _applyFontFace();
              if (mounted) _applySettings();
            } catch (error) {
              debugPrint(
                '[EbookReader] Could not change settings scope: $error',
              );
            } finally {
              if (ctx.mounted) setSheetState(() => scopeChanging = false);
            }
          }

          final narrationStyle = _useNarration && !PlayerSettings.einkMode
              ? ForkReadAlongStyle.current
              : null;

          Widget buildPreview(double maxHeight) => _ReaderAppearancePreview(
            maxHeight: maxHeight,
            excerpt: excerpt.sentences,
            language: excerpt.language,
            hyphenation: _hyphenation,
            palette: _forkResolvePalette(ctx),
            font: _font,
            readPublisherFont: _readPublisherPreviewFont,
            size: _fontSize,
            lineHeight: draft.lineHeight,
            paragraphSpacing: draft.paragraphSpacing,
            letterSpacing: draft.letterSpacing,
            wordSpacing: draft.wordSpacing,
            indent: draft.indent,
            horizontalMargin: draft.horizontalMargin,
            verticalMargin: draft.verticalMargin,
            alignLeft: _alignLeft,
            rightToLeft: _readerRtl,
            highlight: Color(_readerHighlightColor),
            narrationStyle: narrationStyle,
            wordHighlight: narrationStyle == null
                ? LyricsService.instance.readAlongMode == 'word' &&
                      !_useNarration
                : ForkReadAlongStyle.followsWords(
                    narrationStyle,
                    LyricsService.instance.readAlongMode == 'word',
                  ),
          );

          final header = Column(
            children: [
              Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cs.onSurface.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l.readerSettings,
                      style: tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(l.done),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _readerSettingsTabs(readerTheme, [
                (l.readerAppearance, Icons.palette_outlined),
                (l.readerReadingMode, Icons.auto_stories_outlined),
                (l.readerSectionScreen, Icons.smartphone),
              ], (tab) => _showSettingsTab(tab, setSheetState)),
              const SizedBox(height: 4),
            ],
          );
          final tabContent = _settingsTabSwitcher(
            Column(
              key: ValueKey(_settingsTab),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_settingsTab == 0) ...[
                  const SizedBox(height: 8),
                  _readerFontControls(
                    ctx,
                    readerTheme,
                    buildPreview: buildPreview,
                    onChanged: () {
                      if (ctx.mounted) setSheetState(() {});
                    },
                  ),
                  section(l.readerAppearance),
                  _readerSettingChoices<String>(
                    colors: cs,
                    selected: _readerAppearance == 'app'
                        ? 'system'
                        : _readerAppearance,
                    choices: [
                      (
                        'system',
                        l.readerSystemAppearance,
                        const Icon(Icons.brightness_auto_outlined),
                      ),
                      (
                        'light',
                        l.themeLight,
                        const Icon(Icons.light_mode_outlined),
                      ),
                      (
                        'dark',
                        l.themeDark,
                        const Icon(Icons.dark_mode_outlined),
                      ),
                    ],
                    onSelected: (appearance) {
                      _refreshReader(() => _readerAppearance = appearance);
                      unawaited(
                        _saveAppearance(
                          EbookReaderViewState._kAppearance,
                          appearance,
                        ),
                      );
                      _applySettings();
                      if (PlayerSettings.einkMode) _redrawHighlights();
                      setSheetState(() {});
                    },
                  ),
                  section(l.readerPageColor),
                  _readerPaletteGrid([
                    for (final p in _kForkReaderPalettes.where(
                      (p) => p.shownIn(brightness),
                    ))
                      _readerColorSwatch(
                        background: p.forBrightness(brightness).bgColor,
                        foreground: p.forBrightness(brightness).fgColor,
                        strip: p.accent,
                        selected: p.id == _forkResolvePalette(ctx).id,
                        label: p.label,
                        colors: cs,
                        onTap: () {
                          _updateReaderTheme(p.id);
                          setSheetState(() {});
                        },
                      ),
                  ]),
                  ForkReadAlongSettings(
                    narrated: _useNarration,
                    eink: PlayerSettings.einkMode,
                    colors: cs,
                    page: _forkResolvePalette(ctx).bgColor,
                    ink: _forkResolvePalette(ctx).fgColor,
                    accent: Color(_readerHighlightColor),
                    section: section,
                    onChanged: () => setSheetState(() {}),
                  ),
                  section(l.readAlongColor),
                  _readerPaletteGrid([
                    for (final (index, color)
                        in PlayerSettings.readAlongPalette.indexed)
                      _readerColorSwatch(
                        background: _forkResolvePalette(ctx).bgColor,
                        foreground: _forkResolvePalette(ctx).fgColor,
                        strip: Color(color),
                        highlight: true,
                        selected: _readerHighlightColor == color,
                        label: _readerHighlightLabel(l, index),
                        colors: cs,
                        onTap: () async {
                          if (_editBookAppearance) {
                            _refreshReader(() => _bookHighlightColor = color);
                            setSheetState(() {});
                            await _saveAppearance(_bookHighlightKey, color);
                          } else {
                            await _queueAppearanceWrite(() async {
                              await PlayerSettings.setReadAlongColor(color);
                              await LyricsService.instance.reloadDisplayPrefs();
                            });
                            if (ctx.mounted) setSheetState(() {});
                          }
                        },
                      ),
                  ]),
                  if (!_focusView && !_scroll) ...[
                    section('Page turn animation'),
                    ForkCardChoices<String>(
                      colors: cs,
                      selected: _turnStyle,
                      cards: [
                        for (final (id, title, hint) in [
                          (
                            'none',
                            l.readerPageTurnNone,
                            'Shows the next page at once',
                          ),
                          (
                            'slide',
                            l.readerPageTurnSlide,
                            'Slides the next page in',
                          ),
                          (
                            'curl',
                            l.readerPageTurnCurl,
                            'Curls the page from its corner',
                          ),
                          ('flip', 'Flip', 'Turns the page over at the spine'),
                          (
                            'ripple',
                            l.readerPageTurnRipple,
                            'Ripples into the next page',
                          ),
                        ])
                          if (!AppPlatform.isTv ||
                              !kDrawnTurnStyles.contains(id))
                            ForkCard(
                              value: id,
                              title: title,
                              hint: hint,
                              painter: ForkPageTurnPainter(
                                kind: id,
                                page: _forkResolvePalette(ctx).bgColor,
                                ink: _forkResolvePalette(ctx).fgColor,
                              ),
                            ),
                      ],
                      onSelected: (value) {
                        _updateTurnStyle(value);
                        setSheetState(() {});
                      },
                    ),
                  ],
                  expandable('reader-layout-settings', l.readerLayoutSettings, [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(l.readerTextAlignment, style: tt.bodyMedium),
                    ),
                    const SizedBox(height: 8),
                    _readerSettingChoices<bool>(
                      colors: cs,
                      selected: _alignLeft,
                      choices: [
                        (
                          false,
                          l.readerAlignJustified,
                          const Icon(Icons.format_align_justify),
                        ),
                        (
                          true,
                          l.readerAlignLeft,
                          const Icon(Icons.format_align_left),
                        ),
                      ],
                      onSelected: (value) {
                        _updateAlignLeft(value);
                        setSheetState(() {});
                      },
                    ),
                    const SizedBox(height: 8),
                    slider(
                      l.readerLineSpacingLabel,
                      (value) => '${value.toStringAsFixed(1)}×',
                      draft.lineHeight,
                      1,
                      2.5,
                      15,
                      (v) => draft.lineHeight = v,
                      _updateLineHeight,
                    ),
                    slider(
                      l.readerParagraphSpacing,
                      pxLabel,
                      draft.paragraphSpacing,
                      -0.25,
                      2,
                      9,
                      (v) => draft.paragraphSpacing = v,
                      (v) => _updateParagraphSpacing(v < 0 ? -1 : v),
                    ),
                    slider(
                      l.readerSideMargins,
                      (value) => '${value.round()} px',
                      draft.horizontalMargin.toDouble(),
                      0,
                      64,
                      16,
                      (v) => draft.horizontalMargin = v.round(),
                      (v) => _updateMarginH(v.round()),
                    ),
                    slider(
                      l.readerTopBottom,
                      (value) => '${value.round()} px',
                      draft.verticalMargin.toDouble(),
                      0,
                      64,
                      16,
                      (v) => draft.verticalMargin = v.round(),
                      (v) => _updateMarginV(v.round()),
                    ),
                    _publisherStyling.switchTile(tt, cs, (value) async {
                      await _updatePublisherStyling(value);
                      if (ctx.mounted) setSheetState(() {});
                    }),
                  ]),
                  expandable(
                    'reader-advanced-typography',
                    l.readerAdvancedTypography,
                    [
                      slider(
                        l.readerLetterSpacing,
                        pxLabel,
                        draft.letterSpacing,
                        -0.05,
                        0.3,
                        7,
                        (v) => draft.letterSpacing = v,
                        (v) => spacing(EbookReaderViewState._kLetterSpacing, v),
                      ),
                      slider(
                        l.readerWordSpacing,
                        pxLabel,
                        draft.wordSpacing,
                        -0.05,
                        1,
                        21,
                        (v) => draft.wordSpacing = v,
                        (v) => spacing(EbookReaderViewState._kWordSpacing, v),
                      ),
                      slider(
                        l.readerIndent,
                        pxLabel,
                        draft.indent,
                        -0.05,
                        3,
                        61,
                        (v) => draft.indent = v,
                        (v) => spacing(EbookReaderViewState._kIndent, v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l.readerHyphenation, style: tt.bodyMedium),
                        value: _hyphenation,
                        onChanged: (value) {
                          _refreshReader(() => _hyphenation = value);
                          _applySettings();
                          unawaited(
                            _saveAppearance(
                              EbookReaderViewState._kHyphenation,
                              value,
                            ),
                          );
                          setSheetState(() {});
                        },
                      ),
                    ],
                  ),
                ],

                if (_settingsTab == 1) ...[
                  section(l.readerReadingMode),
                  _readerSettingChoices<String>(
                    colors: cs,
                    selected: _sentenceMode
                        ? 'sentence'
                        : _word.on
                        ? 'word'
                        : 'none',
                    choices: [
                      (
                        'none',
                        l.readerStandardMode,
                        const Icon(Icons.auto_stories_outlined),
                      ),
                      (
                        'sentence',
                        l.readerSentenceLabel,
                        const Icon(Icons.short_text),
                      ),
                      ('word', 'Word', const Icon(Icons.speed)),
                    ],
                    onSelected: (mode) async {
                      await _updateSentenceMode(
                        mode != 'none',
                        word: mode == 'word',
                      );
                      if (ctx.mounted) setSheetState(() {});
                    },
                  ),
                  if (_focusView)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _word.on ? ForkWordText.hint : l.readerSentenceModeHint,
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (!_focusView) ...[
                    section(l.readerPageLayout),
                    _readerSettingChoices<int>(
                      colors: cs,
                      selected: _scroll
                          ? 3
                          : EbookReaderViewState._spreadModes.indexOf(_spread),
                      choices: [
                        (
                          0,
                          l.readerLayoutAuto,
                          const Stack(
                            alignment: Alignment.center,
                            children: [
                              Icon(Icons.menu_book_outlined),
                              Positioned(
                                left: 3,
                                child: Text(
                                  'A',
                                  style: TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        (
                          1,
                          l.readerLayoutSingle,
                          const Icon(Icons.description_outlined),
                        ),
                        (
                          2,
                          l.readerLayoutTwoPage,
                          const Icon(Icons.view_column_outlined),
                        ),
                        if (!AppPlatform.isTv)
                          (3, l.readerScrollLabel, const Icon(Icons.swap_vert)),
                      ],
                      onSelected: (value) async {
                        if (selectingLayout) return;
                        selectingLayout = true;
                        try {
                          await _updatePageLayout(value);
                        } finally {
                          selectingLayout = false;
                          if (ctx.mounted) setSheetState(() {});
                        }
                      },
                    ),
                    if (!_scroll) ...[
                      section(l.readerDirection),
                      _readerSettingChoices<String>(
                        colors: cs,
                        selected: _readerDirection,
                        choices: [
                          (
                            'auto',
                            l.readerLayoutAuto,
                            _directionCue(_bookDirection),
                          ),
                          ('ltr', l.readerLeftToRight, null),
                          ('rtl', l.readerRightToLeft, null),
                        ],
                        onSelected: (value) {
                          if (_readerDirection == value) return;
                          _refreshReader(() {
                            _readerDirection = value;
                            _reloadDirection();
                          });
                          unawaited(
                            _saveAppearance(
                              EbookReaderViewState._kDirection,
                              value,
                            ),
                          );
                          setSheetState(() {});
                        },
                      ),
                    ],
                  ],
                  if (_sentenceMode) ...[
                    section(l.readerSentencesAtATime),
                    _readerSettingChoices<int>(
                      colors: cs,
                      selected: _sentencesAtATime,
                      choices: [
                        for (final count in const [1, 2, 3, 5])
                          (count, '$count', null),
                      ],
                      onSelected: (value) {
                        _updateSentencesAtATime(value);
                        setSheetState(() {});
                      },
                    ),
                    section(l.readerSentenceTransition),
                    _readerSettingChoices<String>(
                      colors: cs,
                      selected: _sentenceTransition,
                      choices: [
                        (
                          'none',
                          l.readerPageTurnNone,
                          const Icon(Icons.bolt_outlined),
                        ),
                        (
                          'fade',
                          l.readerSentenceTransitionFade,
                          const Icon(Icons.blur_on),
                        ),
                        (
                          'slide',
                          l.readerPageTurnSlide,
                          const Icon(Icons.swap_horiz),
                        ),
                        (
                          'burst',
                          l.readerSentenceTransitionBurst,
                          const Icon(Icons.auto_awesome_outlined),
                        ),
                      ],
                      onSelected: (value) {
                        _updateSentenceTransition(value);
                        setSheetState(() {});
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        l.readerSentenceAutoAdvance,
                        style: tt.bodyMedium,
                      ),
                      value: _sentenceAuto,
                      onChanged: (v) {
                        setSheetState(() {});
                        _setSentenceAuto(v);
                      },
                    ),
                    Row(
                      children: [
                        Text(l.readerSentenceSpeed, style: tt.bodyMedium),
                        const Spacer(),
                        Text(
                          l.readerSentenceWpmValue(_sentenceWpm),
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _sentenceWpm.toDouble(),
                      min: 100,
                      max: 600,
                      divisions: 20,
                      onChanged: (v) {
                        setSheetState(() {});
                        _updateSentenceWpm(v.round());
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_word.on)
                    _word.settings(
                      context: ctx,
                      section: section,
                      segments: (options, selected, onPick) =>
                          _readerSettingChoices<String>(
                            colors: cs,
                            selected: selected,
                            choices: [
                              for (final e in options.entries)
                                (e.key, e.value, null),
                            ],
                            onSelected: onPick,
                          ),
                      pageBg: _forkResolvePalette(ctx).bgColor,
                      pageFg: _forkResolvePalette(ctx).fgColor,
                      themes: [
                        for (final p in _kForkReaderPalettes.where(
                          (p) => p.shownIn(brightness),
                        ))
                          (
                            id: p.id,
                            label: p.label,
                            bg: p.forBrightness(brightness).bgColor,
                            fg: p.forBrightness(brightness).fgColor,
                          ),
                      ],
                      pickedTheme: _forkResolvePalette(ctx).id,
                      onTheme: _updateReaderTheme,
                      onWpm: _armSentenceAuto,
                      onLook: () {
                        if (mounted) _refreshReader(() {});
                      },
                      refresh: () => setSheetState(() {}),
                    ),
                ],

                if (_settingsTab == 2) ...[
                  section(l.readerSectionTopBar),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l.readerPinTopBar, style: tt.bodyMedium),
                    subtitle: Text(
                      l.readerPinTopBarHint,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    value: _pinTop,
                    onChanged: (v) {
                      setSheetState(() {});
                      _updatePinTop(v);
                    },
                  ),
                  section(l.readerTopBarProgress),
                  _readerSettingChoices<String>(
                    colors: cs,
                    selected: _topBarProgress,
                    choices: [
                      (
                        'book',
                        l.readerTopBarProgressBook,
                        const Icon(Icons.menu_book_outlined),
                      ),
                      (
                        'chapter',
                        l.readerTopBarProgressChapter,
                        const Icon(Icons.format_list_bulleted_rounded),
                      ),
                      (
                        'both',
                        l.readerTopBarProgressBoth,
                        const Icon(Icons.stacked_bar_chart_rounded),
                      ),
                    ],
                    onSelected: (value) {
                      _updateTopBarProgress(value);
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l.readerKeepAwake, style: tt.bodyMedium),
                    subtitle: Text(
                      l.readerKeepAwakeHint,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    value: _keepAwake,
                    onChanged: (v) {
                      setSheetState(() {});
                      _updateKeepAwake(v);
                    },
                  ),
                  section(l.readerHideControls),
                  _readerSettingChoices<int>(
                    colors: cs,
                    selected: _controlsHideAfter,
                    choices: [
                      (
                        0,
                        l.readerHideControlsNever,
                        const Icon(Icons.timer_off_outlined),
                      ),
                      for (final secs in const [3, 5, 10])
                        (
                          secs,
                          l.readerHideControlsAfter(secs),
                          const Icon(Icons.timer_outlined),
                        ),
                    ],
                    onSelected: (value) {
                      if (_controlsHideAfter == value) return;
                      _updateControlsHideAfter(value);
                      setSheetState(() {});
                    },
                  ),

                  section(l.readerSectionControls),
                  if (!AppPlatform.isTv) // A remote has no tap zones, as upstream hides them
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l.readerTapZones, style: tt.bodyMedium),
                    trailing: const Icon(Icons.chevron_right),
                    enabled: !_scroll,
                    onTap: _scroll
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            _editTapZones();
                          },
                  ),

                  section(l.readerVolumeNav),
                  _readerSettingChoices<String>(
                    colors: cs,
                    selected: _volumeNavMode,
                    choices: [
                      (
                        'off',
                        l.readerVolumeNavOff,
                        const Icon(Icons.volume_off_outlined),
                      ),
                      (
                        'normal',
                        l.readerVolumeNavNormal,
                        const Icon(Icons.swap_vert_rounded),
                      ),
                      (
                        'mirrored',
                        l.readerVolumeNavMirrored,
                        const Icon(Icons.swap_vert_circle_outlined),
                      ),
                    ],
                    onSelected: (value) {
                      if (_volumeNavMode == value) return;
                      _refreshReader(() => _volumeNavMode = value);
                      PlayerSettings.setEreaderVolumeNav(value);
                      setSheetState(() {});
                    },
                  ),
                  if (_volumeNavMode != 'off')
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        l.readerVolumeNavWhilePlaying,
                        style: tt.bodyMedium,
                      ),
                      value: _volumeNavWhilePlaying,
                      onChanged: (v) {
                        setSheetState(() {});
                        _refreshReader(() => _volumeNavWhilePlaying = v);
                        PlayerSettings.setEreaderVolumeNavWhilePlaying(v);
                      },
                    ),
                  if (_translators.isNotEmpty)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(l.readerTranslateWith, style: tt.bodyMedium),
                      subtitle: Text(
                        TranslateService.pick(
                          _translators,
                          _translateWith,
                        ).label,
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await _showTranslatorSheet();
                        if (ctx.mounted) setSheetState(() {});
                      },
                    ),
                ],

                if (_settingsTab == 2 && _readingApi?.isBookOrbit != true) ...[
                  section(l.readerSectionStats),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l.readerLogReading, style: tt.bodyMedium),
                    subtitle: Text(
                      l.readerLogReadingHint,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    value: _logReading,
                    onChanged: (v) {
                      _setLogReading(v);
                      setSheetState(() {});
                    },
                  ),
                ],
              ],
            ),
          );
          // A Wrap, so a long label, large text or the Use defaults button
          // moves to the next line instead of overflowing the row.
          final scope = Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(l.readerAppliesTo, style: tt.labelMedium),
              _readerSettingChoices<bool>(
                compact: true,
                colors: cs,
                selected: _editBookAppearance,
                choices: [
                  (false, l.readerDefaults, null),
                  (true, l.readerThisBook, null),
                ],
                onSelected: (value) {
                  if (!scopeChanging && value != _editBookAppearance) {
                    scopeChange = switchScope(value);
                  }
                },
              ),
              if (_editBookAppearance && _bookAppearance.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(textStyle: tt.labelMedium),
                  onPressed: scopeChanging
                      ? null
                      : () {
                          scopeChange = switchScope(true, reset: true);
                        },
                  child: Text(l.readerUseDefaults),
                ),
            ],
          );
          return SafeArea(
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.85,
              minChildSize: 0.4,
              maxChildSize: 0.95,
              builder: (context, scrollController) => GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (_) => _settingsSwipe = 0,
                onHorizontalDragUpdate: (details) =>
                    _settingsSwipe += details.delta.dx,
                onHorizontalDragEnd: (details) =>
                    _forkSettingsSwiped(details, setSheetState),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final previewBox = ColoredBox(
                      color: cs.surface,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.readerPreview,
                              style: _readerSectionStyle(readerTheme),
                            ),
                            const SizedBox(height: 8),
                            buildPreview(
                              (constraints.maxHeight * .26).clamp(100.0, 150.0),
                            ),
                          ],
                        ),
                      ),
                    );
                    return Theme(
                      data: readerTheme,
                      child: Material(
                        color: cs.surface,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(20),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            Expanded(
                              child: NotificationListener<ScrollNotification>(
                                onNotification: (n) {
                                  // Only movement, not the end of one, so the
                                  // preview plays again once things settle.
                                  if (n is! ScrollEndNotification) {
                                    ForkPreviewMotion.poke();
                                  }
                                  return false;
                                },
                                child: CustomScrollView(
                                  controller: scrollController,
                                  slivers: [
                                    SliverPadding(
                                      padding: const EdgeInsets.fromLTRB(
                                        20,
                                        12,
                                        20,
                                        4,
                                      ),
                                      sliver: SliverToBoxAdapter(child: header),
                                    ),
                                    if (_settingsTab == 0)
                                      if (constraints.maxHeight >= 440)
                                        PinnedHeaderSliver(child: previewBox)
                                      else
                                        SliverToBoxAdapter(child: previewBox),
                                    SliverPadding(
                                      padding: const EdgeInsets.fromLTRB(
                                        20,
                                        0,
                                        20,
                                        12,
                                      ),
                                      sliver: SliverToBoxAdapter(
                                        child: IgnorePointer(
                                          ignoring: scopeChanging,
                                          child: tabContent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_settingsTab != 2)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                ),
                                child: scope,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(_refreshCurlShot);
    try {
      await scopeChange;
      await _appearanceWrites;
    } catch (error) {
      debugPrint('[EbookReader] Could not save reader settings: $error');
    }
    if (mounted && !_editBookAppearance && _bookAppearance.isNotEmpty) {
      await _restoreActiveAppearance();
    }
  }

  /// A drag of a few dozen px counts, as does a quick flick that covered
  /// less. Left goes to the next tab, right to the one before.
  void _forkSettingsSwiped(
    DragEndDetails d,
    void Function(void Function()) setSheetState,
  ) {
    final dx = _settingsSwipe;
    final v = d.primaryVelocity ?? 0;
    final dir = dx.abs() >= 48
        ? (dx < 0 ? 1 : -1)
        : v.abs() >= 150
        ? (v < 0 ? 1 : -1)
        : 0;
    if (dir == 0) return;
    _showSettingsTab((_settingsTab + dir).clamp(0, 2), setSheetState);
  }

  Brightness _readerBrightness(BuildContext context) =>
      switch (_readerAppearance) {
        'light' => Brightness.light,
        'dark' => Brightness.dark,
        _ => Theme.of(context).brightness,
      };

  int get _readerHighlightColor =>
      _bookHighlightColor ?? LyricsService.instance.readAlongColor;

  void _syncReaderBrightness() {
    final brightness = _readerBrightness(context);
    final previous = _lastReaderBrightness;
    _lastReaderBrightness = brightness;
    if (previous == null || previous == brightness) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _applySettings();
      if (PlayerSettings.einkMode) _redrawHighlights();
    });
  }

  // Resolve the active palette; empty selection follows the app's brightness.
  _ForkReaderPalette _forkResolvePalette(BuildContext context) {
    for (final p in _kForkReaderPalettes) {
      if (p.id == _themeId) return p.forBrightness(_readerBrightness(context));
    }
    // 'app' and 'system' are both shown as Auto, so they agree.
    if (_readerAppearance == 'app' || _readerAppearance == 'system') {
      return _readerBrightness(context) == Brightness.dark
          ? _kForkReaderPalettes[3]
          : _kForkReaderPalettes[0];
    }
    final palette = _kForkReaderPalettes.firstWhere(
      (palette) => palette.id == 'default',
    );
    return _readerBrightness(context) == Brightness.dark
        ? palette.dark
        : palette;
  }

  Map<String, String> _readerTypography({bool important = false}) {
    final priority = important ? ' !important' : '';
    return {
      if (_letterSpacing >= 0) 'letter-spacing': '${_letterSpacing}em$priority',
      if (_wordSpacing >= 0) 'word-spacing': '${_wordSpacing}em$priority',
      if (_hyphenation) 'hyphens': 'auto$priority',
      if (_hyphenation) '-webkit-hyphens': 'auto$priority',
    };
  }

  Future<void> _loadReaderAppearance() async {
    final stored = await ScopedPrefs.getString(_bookAppearanceKey);
    if (stored != null) {
      try {
        _bookAppearance = Map<String, Object?>.from(jsonDecode(stored) as Map);
      } on FormatException {
        _bookAppearance = {};
      } on TypeError {
        _bookAppearance = {};
      }
    }
    _editBookAppearance = _bookAppearance.isNotEmpty;
    final values = await _appearanceValues();
    _setAppearanceValues(values);
    _sentenceMode = values.sentenceMode;
  }

  Future<_ReaderAppearance> _appearanceValues({bool includeBook = true}) async {
    final overrides = includeBook ? _bookAppearance : const <String, Object?>{};
    final legacyMargin =
        await ScopedPrefs.getInt(EbookReaderViewState._kMargin) ?? 16;

    Future<T> read<T>(
      String key,
      Future<T?> Function(String) defaults,
      T fallback,
    ) async {
      final value = overrides[key];
      return value is T ? value : await defaults(key) ?? fallback;
    }

    Future<num> number(
      String key,
      Future<num?> Function(String) defaults,
      num fallback,
    ) async {
      final override = overrides[key];
      if (override is num && override.isFinite) return override;
      final value = await defaults(key);
      return value != null && value.isFinite ? value : fallback;
    }

    final fontSize = await number(
      EbookReaderViewState._kFontSize,
      ScopedPrefs.getInt,
      16,
    ).then((value) => value.round().clamp(10, 48));
    final fontId = await read(
      EbookReaderViewState._kFont,
      ScopedPrefs.getString,
      'original',
    );
    final themeId = await read(
      EbookReaderViewState._kTheme,
      ScopedPrefs.getString,
      '',
    );
    final alignLeft = await read(
      EbookReaderViewState._kAlignLeft,
      ScopedPrefs.getBool,
      false,
    );
    final lineHeight = await number(
      EbookReaderViewState._kLineHeight,
      ScopedPrefs.getDouble,
      1.4,
    ).then((value) => value.toDouble().clamp(1.0, 2.5));
    final paragraphSpacing = await number(
      EbookReaderViewState._kParagraphSpacing,
      ScopedPrefs.getDouble,
      -1.0,
    ).then((value) => _spacingValue(value, 2));
    final marginH = await number(
      EbookReaderViewState._kMarginH,
      ScopedPrefs.getInt,
      legacyMargin,
    ).then((value) => value.round().clamp(0, 64));
    final marginV = await number(
      EbookReaderViewState._kMarginV,
      ScopedPrefs.getInt,
      legacyMargin,
    ).then((value) => value.round().clamp(0, 64));
    final letterSpacing = await number(
      EbookReaderViewState._kLetterSpacing,
      ScopedPrefs.getDouble,
      -1.0,
    ).then((value) => _spacingValue(value, 0.3));
    final wordSpacing = await number(
      EbookReaderViewState._kWordSpacing,
      ScopedPrefs.getDouble,
      -1.0,
    ).then((value) => _spacingValue(value, 1));
    final indent = await number(
      EbookReaderViewState._kIndent,
      ScopedPrefs.getDouble,
      -1.0,
    ).then((value) => _spacingValue(value, 3));
    final hyphenation = await read(
      EbookReaderViewState._kHyphenation,
      ScopedPrefs.getBool,
      false,
    );
    final readerDirection =
        await read(
          EbookReaderViewState._kDirection,
          ScopedPrefs.getString,
          'auto',
        ).then(
          (value) => switch (value) {
            'ltr' || 'rtl' => value,
            _ => 'auto',
          },
        );
    final readerAppearance =
        await read(
          EbookReaderViewState._kAppearance,
          ScopedPrefs.getString,
          'app',
        ).then(
          (value) => switch (value) {
            'system' || 'light' || 'dark' => value,
            _ => 'app',
          },
        );
    final prefs = await SharedPreferences.getInstance();
    final highlight = overrides[_bookHighlightKey];
    final savedTurn =
        overrides[EbookReaderViewState._kTurnStyle] ??
        prefs.getString(EbookReaderViewState._kTurnStyle);
    final transition = await read(
      EbookReaderViewState._kSentenceTransition,
      ScopedPrefs.getString,
      'none',
    );
    final scrollOverride = overrides[EbookReaderViewState._kScroll];
    return (
      spread: (await number(
        EbookReaderViewState._kSpread,
        ScopedPrefs.getInt,
        0,
      )).round().clamp(0, 2),
      scroll:
          !AppPlatform.isTv &&
          (scrollOverride is bool
              ? scrollOverride
              : prefs.getBool(EbookReaderViewState._kScroll) ?? false),
      turnStyle:
          savedTurn is String &&
              (savedTurn == 'none' ||
                  savedTurn == 'slide' ||
                  (!AppPlatform.isTv && kDrawnTurnStyles.contains(savedTurn)))
          ? savedTurn
          : 'slide',
      sentenceMode: await read(
        EbookReaderViewState._kSentenceMode,
        ScopedPrefs.getBool,
        false,
      ),
      sentencesAtATime: (await number(
        EbookReaderViewState._kSentencesAtATime,
        ScopedPrefs.getInt,
        1,
      )).round().clamp(1, 5),
      sentenceWpm: (await number(
        EbookReaderViewState._kSentenceWpm,
        ScopedPrefs.getInt,
        250,
      )).round().clamp(100, 600),
      sentenceTransition: const ['fade', 'slide', 'burst'].contains(transition)
          ? transition
          : 'none',
      fontSize: fontSize,
      fontId: fontId,
      themeId: themeId,
      alignLeft: alignLeft,
      lineHeight: lineHeight,
      paragraphSpacing: paragraphSpacing,
      marginH: marginH,
      marginV: marginV,
      letterSpacing: letterSpacing,
      wordSpacing: wordSpacing,
      indent: indent,
      hyphenation: hyphenation,
      readerDirection: readerDirection,
      readerAppearance: readerAppearance,
      bookHighlightColor:
          highlight is int &&
              PlayerSettings.readAlongPalette.contains(highlight)
          ? highlight
          : null,
    );
  }

  double _spacingValue(num value, double maximum) =>
      value < 0 ? -1 : value.toDouble().clamp(0, maximum);

  void _setAppearanceValues(_ReaderAppearance values) {
    _fontSize = values.fontSize;
    _fontId = values.fontId;
    _themeId = values.themeId;
    _alignLeft = values.alignLeft;
    _lineHeight = values.lineHeight;
    _paragraphSpacing = values.paragraphSpacing;
    _marginH = values.marginH;
    _marginV = values.marginV;
    _letterSpacing = values.letterSpacing;
    _wordSpacing = values.wordSpacing;
    _indent = values.indent;
    _hyphenation = values.hyphenation;
    _readerDirection = values.readerDirection;
    _readerAppearance = values.readerAppearance;
    _bookHighlightColor = values.bookHighlightColor;
    _spread = EbookReaderViewState._spreadModes[values.spread];
    _scroll = values.scroll;
    _turnStyle = values.turnStyle;
    _sentencesAtATime = values.sentencesAtATime;
    _sentenceWpm = values.sentenceWpm;
    _sentenceTransition = values.sentenceTransition;
  }

  Future<void> _saveAppearance(String key, Object value) async {
    if (_editBookAppearance) {
      _bookAppearance[key] = value;
      final encoded = jsonEncode(_bookAppearance);
      await _queueAppearanceWrite(
        () => ScopedPrefs.setString(_bookAppearanceKey, encoded),
      );
      return;
    }
    await _queueAppearanceWrite(() => _saveReaderDefault(key, value));
  }

  Future<void> _queueAppearanceWrite(Future<void> Function() write) {
    final previous = _appearanceWrites;
    return _appearanceWrites = () async {
      try {
        await previous;
      } catch (_) {
        // A later change can still be persisted after an earlier failure.
      }
      await write();
    }();
  }

  Future<void> _saveReaderDefault(String key, Object value) async {
    if (key == EbookReaderViewState._kScroll) {
      await (await SharedPreferences.getInstance()).setBool(key, value as bool);
      return;
    }
    if (key == EbookReaderViewState._kTurnStyle) {
      await (await SharedPreferences.getInstance()).setString(
        key,
        value as String,
      );
      return;
    }
    switch (value) {
      case String value:
        await ScopedPrefs.setString(key, value);
      case int value:
        await ScopedPrefs.setInt(key, value);
      case double value:
        await ScopedPrefs.setDouble(key, value);
      case bool value:
        await ScopedPrefs.setBool(key, value);
    }
  }

  Future<void> _restoreActiveAppearance() async {
    final values = await _appearanceValues();
    if (!mounted) return;
    await _applyAppearanceScope(values, forBook: true);
    await _applyFontFace();
    if (mounted) _applySettings();
  }

  Future<void> _applyAppearanceScope(
    _ReaderAppearance values, {
    required bool forBook,
  }) async {
    final reload =
        _readerDirection != values.readerDirection ||
        _scroll != values.scroll ||
        _spread != EbookReaderViewState._spreadModes[values.spread];
    final sentence = _currentSentence?.cfi;
    if (_sentenceMode && !values.sentenceMode) {
      await _updateSentenceMode(false, persist: false);
    }
    if (!mounted) return;
    _refreshReader(() {
      _editBookAppearance = forBook;
      _setAppearanceValues(values);
      if (reload) _reloadDirection(anchor: sentence);
    });
    if (!reload) {
      _applyTurnStyle();
      _refreshCurlShot();
    }
    if (values.sentenceMode) {
      await _updateSentenceMode(true, persist: false, start: !reload);
      _armSentenceAuto();
    }
  }

  void _reloadDirection({String? anchor}) {
    _stopCurl();
    if (_readAlongOn) _stopReadAlong();
    if (_autoScroll) {
      unawaited(_epubController?.autoScrollStop());
      _cancelAutoScrollSleep();
      _autoScroll = false;
      _autoScrollPaused = false;
      _syncScreenWake();
    }
    _initialCfi = _publisherStyling.anchorForReload(
      anchor ?? _currentCfi ?? _initialCfi,
      waitingForProgress: _pendingPercentJump != null,
    );
    _clearSelection();
    _curlShotCfi = null;
    _remountViewer();
  }

  Future<void> _readBookDirection() async {
    final controller = _epubController?.webViewController;
    final key = _viewerKey;
    try {
      final direction = await controller
          ?.evaluateJavascript(source: 'readerBookDirection()')
          .timeout(const Duration(milliseconds: 250));
      if (!mounted || key != _viewerKey) return;
      final bookDirection = direction == 'rtl' ? 'rtl' : 'ltr';
      if (_bookDirection != bookDirection) {
        _refreshReader(() => _bookDirection = bookDirection);
      }
    } catch (error) {
      debugPrint('[EbookReader] Could not resolve book direction: $error');
    }
  }

  Future<({List<String> sentences, String language})> _readSettingsExcerpt(
    AppLocalizations l,
  ) async {
    final visibleSentences = _shownSentences
        .map((sentence) => sentence.text.trim())
        .where((text) => text.isNotEmpty)
        .take(2)
        .toList();
    var sentences = _sentenceMode ? visibleSentences : <String>[];
    var language = Localizations.localeOf(context).toLanguageTag();
    try {
      final result = await _epubController?.webViewController
          ?.callAsyncJavaScript(
            functionBody: 'return await readerSettingsExcerpt(includeText);',
            arguments: {'includeText': sentences.isEmpty},
          )
          .timeout(const Duration(milliseconds: 350));
      if (result?.value case final Map<dynamic, dynamic> preview) {
        if (preview['language'] case final String lang when lang.isNotEmpty) {
          language = lang;
        }
        if (sentences.isEmpty && preview['sentences'] is List) {
          sentences = (preview['sentences'] as List)
              .whereType<String>()
              .where((text) => text.isNotEmpty)
              .take(2)
              .toList();
        }
      }
    } catch (error) {
      debugPrint('[EbookReader] Could not read settings excerpt: $error');
    }
    return (
      sentences: sentences.isEmpty
          ? [l.readerPreviewFirst, l.readerPreviewSecond]
          : [
              for (final (i, text) in sentences.indexed)
                readerPreviewClip(
                  text,
                  fromEnd: i == 0 && sentences.length > 1,
                ),
            ],
      language: language,
    );
  }

  Future<({String family, String css})?> _readPublisherPreviewFont() async {
    try {
      final result = await _epubController?.webViewController
          ?.callAsyncJavaScript(
            functionBody: 'return await readerPreviewBookFont();',
          )
          .timeout(const Duration(milliseconds: 900));
      if (result?.value case {
        'font': final String family,
        'css': final String css,
      }) {
        return (family: family, css: css);
      }
    } catch (error) {
      debugPrint(
        '[EbookReader] Could not resolve the EPUB preview font: $error',
      );
    }
    return null;
  }

  // State mutations live on the reader. This bridge keeps the controls in a
  // separate part without exposing settings state to unrelated widgets.
  void _refreshReader(VoidCallback change) => _forkSetState(change);
}

class _ReaderSettingsSlider extends StatelessWidget {
  const _ReaderSettingsSlider({
    required this.label,
    required this.formatValue,
    required this.value,
    required this.minimum,
    required this.maximum,
    required this.divisions,
    required this.onPreview,
    required this.onCommit,
  });

  final String label;
  final String Function(double) formatValue;
  final double value;
  final double minimum;
  final double maximum;
  final int divisions;
  final ValueChanged<double> onPreview;
  final ValueChanged<double> onCommit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context)!;
    final current = value.clamp(minimum, maximum);
    final step = (maximum - minimum) / divisions;
    void nudge(int direction) {
      final next =
          (minimum + (((current - minimum) / step).round() + direction) * step)
              .clamp(minimum, maximum);
      onPreview(next);
      onCommit(next);
    }

    // Laid out like the Settings screen's Default speed: the value in the
    // accent color, circled -/+ and the range under the track.
    final cs = theme.colorScheme;
    final eink = PlayerSettings.einkMode;
    Widget nudgeButton(int direction) => IconButton(
      tooltip: direction < 0
          ? l.readerDecrease(label)
          : l.readerIncrease(label),
      onPressed: direction < 0
          ? (current <= minimum ? null : () => nudge(-1))
          : (current >= maximum ? null : () => nudge(1)),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(36),
        minimumSize: const Size.square(36),
        padding: EdgeInsets.zero,
        backgroundColor: eink ? null : cs.onSurface.withValues(alpha: 0.08),
        disabledBackgroundColor: eink
            ? null
            : cs.onSurface.withValues(alpha: 0.08),
        disabledForegroundColor: cs.onSurface.withValues(alpha: 0.25),
        side: eink ? BorderSide(color: cs.outline) : null,
        foregroundColor: cs.onSurface.withValues(alpha: 0.7),
      ),
      iconSize: 20,
      icon: Icon(direction < 0 ? Icons.remove_rounded : Icons.add_rounded),
    );
    final ends = TextStyle(
      color: cs.onSurface.withValues(alpha: 0.3),
      fontSize: 11,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
              const SizedBox(width: 8),
              Text(
                formatValue(value),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              ),
            ],
          ),
          Row(
            children: [
              nudgeButton(-1),
              Expanded(
                child: AbsorbSlider(
                  value: current,
                  min: minimum,
                  max: maximum,
                  divisions: divisions,
                  onChanged: onPreview,
                  onChangeEnd: onCommit,
                  semanticFormatterCallback: (value) =>
                      '$label: ${formatValue(value)}',
                ),
              ),
              nudgeButton(1),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 52),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(formatValue(minimum), style: ends),
                Text(formatValue(maximum), style: ends),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one header style the reader settings use for every section.
TextStyle? _readerSectionStyle(ThemeData theme) => theme.textTheme.labelLarge
    ?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600);

extension _ReaderSettingsControls on EbookReaderViewState {
  Future<void> _updatePageLayout(int index) async {
    if (index == 3) {
      await _updateScroll(true);
      return;
    }
    if (!_scroll) {
      await _updateSpread(index);
      return;
    }
    // Switch the spread and flow together, so there is only one EPUB reload.
    _spread = EbookReaderViewState._spreadModes[index];
    final scroll = _updateScroll(false);
    await _saveAppearance(EbookReaderViewState._kSpread, index);
    await scroll;
  }

  Widget _readerSettingsTabs(
    ThemeData theme,
    List<(String, IconData)> tabs,
    ValueChanged<int> onSelected,
  ) {
    final cs = theme.colorScheme;
    final eink = PlayerSettings.einkMode;
    return LayoutBuilder(
      builder: (context, box) {
        final showIcons =
            box.maxWidth / tabs.length >= 110 &&
            MediaQuery.textScalerOf(context).scale(1) <= 1.15;
        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: cs.onSurface.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              for (final (index, tab) in tabs.indexed)
                Expanded(
                  child: Semantics(
                    selected: _settingsTab == index,
                    button: true,
                    child: Material(
                      color: _settingsTab == index && !eink
                          ? Color.alphaBlend(
                              cs.onSurface.withValues(alpha: 0.08),
                              cs.surface,
                            )
                          : Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(
                          color: _settingsTab == index
                              ? cs.onSurface.withValues(alpha: eink ? 1 : 0.14)
                              : Colors.transparent,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onSelected(index),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 7,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (showIcons) ...[
                                  Icon(tab.$2, size: 16),
                                  const SizedBox(width: 4),
                                ],
                                Flexible(
                                  child: Text(
                                    tab.$1,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.labelMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _readerSettingChoices<T>({
    required ColorScheme colors,
    required T selected,
    required List<(T, String, Widget?)> choices,
    required ValueChanged<T> onSelected,
    // Sized to its labels and a little shorter, for a row beside a label.
    bool compact = false,
  }) => SegmentedButton<T>(
    expandedInsets: compact ? null : EdgeInsets.zero,
    showSelectedIcon: false,
    selected: {selected},
    onSelectionChanged: (selection) => onSelected(selection.first),
    style: SegmentedButton.styleFrom(
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 12)
          : const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      visualDensity: compact ? const VisualDensity(vertical: -3) : null,
      tapTargetSize: MaterialTapTargetSize.padded,
      iconSize: 16,
      foregroundColor: colors.onSurface,
      selectedForegroundColor: PlayerSettings.einkMode
          ? colors.surface
          : colors.onSurface,
      selectedBackgroundColor: PlayerSettings.einkMode
          ? colors.onSurface
          : colors.primary.withValues(alpha: 0.26),
      side: BorderSide(
        color: PlayerSettings.einkMode
            ? colors.outline
            : colors.onSurface.withValues(alpha: 0.26),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    segments: [
      for (final (value, label, icon) in choices)
        ButtonSegment(
          value: value,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                ExcludeSemantics(child: icon),
                const SizedBox(width: 3),
              ],
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
    ],
  );

  Widget _directionCue(String direction) => Directionality(
    textDirection: TextDirection.ltr,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: direction == 'rtl'
          ? const [
              Icon(Icons.arrow_back, size: 15),
              SizedBox(width: 3),
              Text('文'),
            ]
          : const [
              Text('Aa'),
              SizedBox(width: 3),
              Icon(Icons.arrow_forward, size: 15),
            ],
    ),
  );

  Widget _readerPaletteGrid(List<Widget> swatches) => LayoutBuilder(
    builder: (context, constraints) {
      // Eight across, so the eight highlight colors sit on one line and the
      // page colors use the same size. Height follows width, keeping the shape.
      const gap = 6.0;
      // Capped, so on a tablet or in landscape the row ends early instead of
      // the swatches growing tall.
      const maxSize = 52.0;
      final columns = ((constraints.maxWidth + gap) / 42).floor().clamp(1, 8);
      final width = min(
        maxSize,
        (constraints.maxWidth - gap * (columns - 1)) / columns,
      );
      return Wrap(
        textDirection: TextDirection.ltr,
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final swatch in swatches)
            SizedBox(width: width, height: width + 6, child: swatch),
        ],
      );
    },
  );

  Widget _readerColorSwatch({
    required Color background,
    required Color foreground,
    required Color strip,
    bool highlight = false,
    required bool selected,
    required String label,
    required ColorScheme colors,
    required VoidCallback onTap,
  }) => Semantics(
    label: label,
    button: true,
    selected: selected,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 61,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? colors.primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: colors.onSurface.withValues(alpha: 0.22),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: background,
                child: Column(
                  children: [
                    SizedBox(
                      height: 5,
                      width: double.infinity,
                      child: ColoredBox(color: strip),
                    ),
                    Expanded(
                      child: Center(
                        child: ExcludeSemantics(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Aa',
                                  style: TextStyle(
                                    color: foreground,
                                    fontFamily: 'serif',
                                    fontSize: 18,
                                    height: 1.1,
                                    backgroundColor: highlight
                                        ? Color.alphaBlend(
                                            strip.withValues(alpha: .3),
                                            background,
                                          )
                                        : null,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                for (final width in [20.0, 14.0])
                                  Container(
                                    width: width,
                                    height: 1,
                                    margin: const EdgeInsets.only(bottom: 2),
                                    color: foreground.withValues(alpha: .38),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  String _readerHighlightLabel(AppLocalizations l, int index) => [
    l.readerColorGold,
    l.readerColorOrange,
    l.readerColorRed,
    l.readerColorPink,
    l.readerColorPurple,
    l.readerColorBlue,
    l.readerColorCyan,
    l.readerColorGreen,
  ][index];

  Future<Uint8List?> _renderFontLabel(
    ReaderFont font,
    String text,
    TextStyle style,
  ) async {
    final controller = _epubController?.webViewController;
    if (controller == null) return null;
    try {
      final css = await ReaderFontService().fontFaceCss(font);
      if (css.isEmpty) return null;
      final result = await controller
          .callAsyncJavaScript(
            functionBody: 'return await readerFontLabel(options);',
            arguments: {
              'options': {
                'css': css,
                'family': readerFontCssFamily(font),
                'text': text,
                'size': style.fontSize ?? 16,
                'weight': (style.fontWeight?.index ?? 3) * 100 + 100,
                'color': cssHex((style.color ?? Colors.black).toARGB32()),
              },
            },
          )
          .timeout(const Duration(seconds: 2));
      final png = result?.value;
      return png is String ? base64Decode(png) : null;
    } catch (error) {
      debugPrint('[EbookReader] Could not render font label: $error');
      return null;
    }
  }

  Widget _readerFontControls(
    BuildContext context,
    ThemeData theme, {
    required Widget Function(double maxHeight) buildPreview,
    required VoidCallback onChanged,
  }) {
    final l = AppLocalizations.of(context)!;
    final colors = theme.colorScheme;
    final label = theme.textTheme.labelMedium;
    final header = _readerSectionStyle(theme);
    final value = (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      color: colors.onSurface,
    );
    // Same height as the choice rows below, so the controls line up.
    const controlHeight = 40.0;

    final picker = ListenableBuilder(
      listenable: ReaderFontService(),
      builder: (context, _) => _ReaderPickerSurface(
        colors: colors,
        child: InkWell(
          onTap: () => showForkFontSheet(
            context,
            api: _readingApi,
            theme: theme,
            renderLabel: _renderFontLabel,
            buildPreview: buildPreview,
            selectedId: () => _fontId,
            onSelect: (id) async {
              if (!mounted) return;
              if (id != _fontId) {
                await _updateReaderFont(id);
              } else {
                // A re-downloaded font needs its faces sent to the page again.
                await _applyFontFace();
                if (mounted) await _applySettings();
              }
              onChanged();
            },
          ),
          child: Container(
            constraints: const BoxConstraints(minHeight: controlHeight),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: ForkReaderFontLabel(
                    font: _font,
                    text: _font.label,
                    style: value.copyWith(fontFamily: _font.previewFamily),
                    render: _renderFontLabel,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_drop_down_rounded),
              ],
            ),
          ),
        ),
      ),
    );

    Widget sizeButton(int delta) {
      final next = _fontSize + delta;
      return IconButton(
        tooltip: delta < 0
            ? l.readerDecrease(l.readerFontSize)
            : l.readerIncrease(l.readerFontSize),
        onPressed: next < 10 || next > 48
            ? null
            : () {
                _updateFontSize(next);
                onChanged();
              },
        style: IconButton.styleFrom(
          fixedSize: const Size.square(32),
          minimumSize: const Size.square(32),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: PlayerSettings.einkMode
              ? null
              : colors.onSurface.withValues(alpha: 0.08),
          disabledBackgroundColor: PlayerSettings.einkMode
              ? null
              : colors.onSurface.withValues(alpha: 0.08),
          disabledForegroundColor: colors.onSurface.withValues(alpha: 0.25),
          side: PlayerSettings.einkMode
              ? BorderSide(color: colors.outline)
              : null,
          foregroundColor: colors.onSurface.withValues(alpha: 0.75),
        ),
        iconSize: 18,
        icon: Icon(delta < 0 ? Icons.remove_rounded : Icons.add_rounded),
      );
    }

    final stepper = _ReaderPickerSurface(
      colors: colors,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: controlHeight),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            sizeButton(-1),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Semantics(
                liveRegion: true,
                child: Text.rich(
                  TextSpan(
                    text: '$_fontSize',
                    style: value.copyWith(fontWeight: FontWeight.w700),
                    children: [
                      TextSpan(
                        text: ' px',
                        style: label?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            sizeButton(1),
          ],
        ),
      ),
    );

    Widget labeled(String title, Widget control) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: header),
        const SizedBox(height: 8),
        control,
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final fontControl = labeled(l.readerFont, picker);
        final sizeControl = labeled(l.readerFontSizeLabel, stepper);
        if (constraints.maxWidth < 185 + 105 * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [fontControl, const SizedBox(height: 10), sizeControl],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: fontControl),
            const SizedBox(width: 12),
            IntrinsicWidth(child: sizeControl),
          ],
        );
      },
    );
  }
}

class _ReaderPickerSurface extends StatelessWidget {
  const _ReaderPickerSurface({required this.colors, required this.child});

  final ColorScheme colors;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: colors.surfaceContainerHighest,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(8),
    child: Ink(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outline, width: 2)),
      ),
      child: child,
    ),
  );
}

class _ReaderAppearancePreview extends StatelessWidget {
  const _ReaderAppearancePreview({
    required this.excerpt,
    required this.language,
    required this.hyphenation,
    required this.maxHeight,
    required this.palette,
    required this.font,
    required this.readPublisherFont,
    required this.size,
    required this.lineHeight,
    required this.paragraphSpacing,
    required this.letterSpacing,
    required this.wordSpacing,
    required this.indent,
    required this.horizontalMargin,
    required this.verticalMargin,
    required this.alignLeft,
    required this.rightToLeft,
    required this.highlight,
    required this.wordHighlight,
    required this.narrationStyle,
  });

  final List<String> excerpt;
  final String language;
  final bool hyphenation;
  final double maxHeight;
  final _ForkReaderPalette palette;
  final ReaderFont font;
  final Future<({String family, String css})?> Function() readPublisherFont;
  final int size, horizontalMargin, verticalMargin;
  final double lineHeight, paragraphSpacing, letterSpacing, wordSpacing, indent;
  final bool alignLeft, rightToLeft, wordHighlight;
  final String? narrationStyle;
  final Color highlight;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ReaderFontService(),
    builder: (context, _) => _buildExcerpt(context),
  );

  Widget _buildExcerpt(BuildContext context) {
    final fg = palette.fgColor;
    final bg = palette.bgColor;
    final textSize = size.toDouble();
    final style = TextStyle(
      color: fg,
      fontFamily: font.previewFamily ?? 'serif',
      fontSize: textSize,
      height: lineHeight,
      letterSpacing: letterSpacing >= 0 ? letterSpacing * textSize : null,
      wordSpacing: wordSpacing >= 0 ? wordSpacing * textSize : null,
    );
    final marked = PlayerSettings.einkMode
        ? const TextStyle(
            decoration: TextDecoration.underline,
            decorationThickness: 2,
          )
        : TextStyle(color: highlight);
    final count = excerpt.length;
    final demoStyle = narrationStyle;
    final useWebPreview =
        font.id == 'original' ||
        hyphenation ||
        ReaderFontService().needsWebPreview(font);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 430, maxHeight: maxHeight),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: bg,
            border: Border.all(color: Color.lerp(bg, fg, .25)!),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          // Inside the 1 px border: the accent strip and the overflow fade
          // would otherwise paint over its corners.
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 4,
                width: double.infinity,
                child: ColoredBox(color: palette.accent),
              ),
              if (useWebPreview)
                Flexible(child: _ReaderWebPreview(preview: this))
              else
                Flexible(
                  // The page itself ignores system text size, so the preview
                  // does too.
                  child: _ReaderPreviewFade(
                    color: bg,
                    child: SingleChildScrollView(
                      primary: false,
                      padding: EdgeInsets.symmetric(
                        horizontal: 6 + horizontalMargin * .7,
                        vertical: 6 + verticalMargin * .5,
                      ),
                      child: demoStyle == null
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (index, sentence)
                                    in excerpt.indexed) ...[
                                  if (index > 0)
                                    SizedBox(
                                      height:
                                          (paragraphSpacing < 0
                                              ? .4
                                              : paragraphSpacing) *
                                          textSize,
                                    ),
                                  Text.rich(
                                    TextSpan(
                                      style: style,
                                      children: [
                                        if (indent > 0)
                                          WidgetSpan(
                                            child: SizedBox(
                                              width: indent * textSize,
                                            ),
                                          ),
                                        if (index == 0)
                                          const TextSpan(text: '…\u00a0'),
                                        if (index == count - 1 &&
                                            wordHighlight &&
                                            sentence.contains(' ')) ...[
                                          TextSpan(
                                            text: sentence.substring(
                                              0,
                                              sentence.indexOf(' '),
                                            ),
                                            style: marked,
                                          ),
                                          TextSpan(
                                            text: sentence.substring(
                                              sentence.indexOf(' '),
                                            ),
                                          ),
                                        ] else
                                          TextSpan(
                                            text: sentence,
                                            style: index == count - 1
                                                ? marked
                                                : null,
                                          ),
                                      ],
                                    ),
                                    textAlign: alignLeft
                                        ? TextAlign.left
                                        : TextAlign.justify,
                                    textDirection: rightToLeft
                                        ? TextDirection.rtl
                                        : TextDirection.ltr,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ],
                            )
                          : ForkReadAlongDemo(
                              sentences: excerpt,
                              style: demoStyle,
                              byWord: wordHighlight,
                              textStyle: style,
                              ink: fg,
                              accent: highlight,
                              indent: indent > 0 ? indent * textSize : 0,
                              gap:
                                  (paragraphSpacing < 0
                                      ? .4
                                      : paragraphSpacing) *
                                  textSize,
                              textAlign: alignLeft
                                  ? TextAlign.left
                                  : TextAlign.justify,
                              textDirection: rightToLeft
                                  ? TextDirection.rtl
                                  : TextDirection.ltr,
                            ),
                    ),
                  ),
                ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}

/// Fades the bottom of a scrolling preview when its text runs past the box,
/// so it never ends on a line cut in half.
class _ReaderPreviewFade extends StatefulWidget {
  const _ReaderPreviewFade({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  State<_ReaderPreviewFade> createState() => _ReaderPreviewFadeState();
}

class _ReaderPreviewFadeState extends State<_ReaderPreviewFade> {
  bool _overflowing = false;

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          final overflowing = notification.metrics.maxScrollExtent > 0;
          if (overflowing != _overflowing) {
            setState(() => _overflowing = overflowing);
          }
          return false;
        },
        child: Stack(
          children: [
            MediaQuery.withNoTextScaling(child: widget.child),
            if (_overflowing)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 28,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          widget.color.withValues(alpha: 0),
                          widget.color,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Uses browser typography for hyphenation and fonts unavailable to Flutter.
class _ReaderWebPreview extends StatefulWidget {
  const _ReaderWebPreview({required this.preview});

  final _ReaderAppearancePreview preview;

  @override
  State<_ReaderWebPreview> createState() => _ReaderWebPreviewState();
}

class _ReaderWebPreviewState extends State<_ReaderWebPreview> {
  InAppWebViewController? _controller;
  String? _fontId;
  late Future<({String family, String css})> _font;
  String? _appliedFontCss;
  (String, String)? _renderedKey;
  int _revision = 0;
  double? _contentHeight;

  // The last measured text height, so the box opens at its real size
  // instead of starting tall and shrinking once the page loads.
  static double? _lastContentHeight;

  @override
  void initState() {
    super.initState();
    ForkPreviewMotion.busy.addListener(_syncDemo);
    ForkPreviewMotion.poke();
  }

  @override
  void dispose() {
    ForkPreviewMotion.busy.removeListener(_syncDemo);
    super.dispose();
  }

  void _syncDemo() {
    final paused = jsonEncode(ForkPreviewMotion.busy.value);
    unawaited(
      _controller
          ?.evaluateJavascript(source: 'setDemoPaused($paused)')
          .catchError((_) => null),
    );
  }

  Future<({String family, String css})> _resolveFont(
    _ReaderAppearancePreview preview,
  ) async {
    final font = preview.font;
    if (font.id == 'original') {
      final read = await preview.readPublisherFont();
      if (read != null) return read;
      // Not cached: the book may answer on the next render.
      _fontId = null;
      return (family: 'serif', css: '');
    }
    return (
      family: readerFontCssFamily(font),
      css: await ReaderFontService().fontFaceCss(font),
    );
  }

  @override
  void didUpdateWidget(_ReaderWebPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    unawaited(_render());
  }

  Future<void> _render() async {
    final controller = _controller;
    if (controller == null) return;
    final preview = widget.preview;
    final revision = ++_revision;
    try {
      final fontKey =
          '${preview.font.id}:${ReaderFontService().isInstalled(preview.font.id)}';
      if (_fontId != fontKey) {
        _fontId = fontKey;
        _font = _resolveFont(preview);
      }
      final ({String family, String css}) font;
      try {
        font = await _font;
      } catch (_) {
        _fontId = null;
        rethrow;
      }
      if (!mounted || revision != _revision) return;
      final palette = preview.palette;
      final data = {
        'sentences': preview.excerpt,
        'language': preview.language,
        'font': font.family,
        'size': '${preview.size}px',
        'background': palette.bg,
        'foreground': palette.fg,
        'highlight': cssHex(preview.highlight.toARGB32()),
        'eink': PlayerSettings.einkMode,
        'lineHeight': '${preview.lineHeight}',
        'paragraphSpacing':
            '${preview.paragraphSpacing < 0 ? .4 : preview.paragraphSpacing}em',
        'letterSpacing': preview.letterSpacing < 0
            ? null
            : '${preview.letterSpacing.clamp(0, .3)}em',
        'wordSpacing': preview.wordSpacing < 0
            ? null
            : '${preview.wordSpacing.clamp(0, 1)}em',
        'indent': preview.indent < 0 ? null : '${preview.indent.clamp(0, 3)}em',
        'padding':
            '${6 + preview.verticalMargin * .5}px ${6 + preview.horizontalMargin * .7}px',
        'alignment': preview.alignLeft ? 'left' : 'justify',
        'direction': preview.rightToLeft ? 'rtl' : 'ltr',
        'hyphens': preview.hyphenation ? 'auto' : 'none',
        'wordHighlight': preview.wordHighlight,
        'animateReadAlong': preview.narrationStyle != null,
      };
      final style = preview.narrationStyle;
      final key = (jsonEncode([data, style]), font.css);
      if (_renderedKey == key) return;

      // A render can change the page before its fonts finish loading.
      // Clear the cache now so a request back to the old options re-renders.
      _renderedKey = null;
      final css = _appliedFontCss == font.css ? null : font.css;
      _appliedFontCss = null;
      final color = preview.highlight.toARGB32();
      final startDemo = style == null
          ? ''
          : 'if (!window.__absorbMO) { $_previewRendition '
                '${narrationBootstrap(color)} } '
                'else __absorbMO.setColor(${jsonEncode(cssHex(color))}); '
                'setDemoPaused(${jsonEncode(ForkPreviewMotion.busy.value)}); '
                'startDemo(${jsonEncode(style)}, options.wordHighlight, key); ';
      final result = await controller.callAsyncJavaScript(
        functionBody:
            'renderPreview(options, key); await document.fonts.ready; '
            'if (previewKey !== key) return null; '
            '$startDemo'
            'return Math.ceil(document.body.getBoundingClientRect().height);',
        arguments: {
          'options': {...data, 'css': css},
          'key': revision,
        },
      );
      if (!mounted || revision != _revision) return;
      if (result?.error case final String error) throw StateError(error);
      if (result?.value case final num height when height >= 0) {
        _appliedFontCss = font.css;
        _renderedKey = key;
        if (height > 0) {
          final pixels = height.toDouble();
          _lastContentHeight = pixels;
          if (_contentHeight != pixels) setState(() => _contentHeight = pixels);
        }
      }
    } catch (error) {
      debugPrint('[EbookReader] Could not render settings preview: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final limit = widget.preview.maxHeight - 6;
    final overflowing = (_contentHeight ?? 0) > limit;
    final page = widget.preview.palette.bgColor;
    final height = (_contentHeight ?? _lastContentHeight ?? limit).clamp(
      1.0,
      limit.clamp(1.0, double.infinity),
    );
    return SizedBox(
      // Fits the text, up to the cap, so short excerpts leave no empty space.
      height: height,
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(child: _webView()),
          // Text that runs past the box fades out instead of ending mid-line.
          if (overflowing)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 28,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [page.withValues(alpha: 0), page],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _webView() => InAppWebView(
    initialData: InAppWebViewInitialData(data: _readerPreviewHtml),
    onLoadStop: (controller, _) {
      _controller = controller;
      _appliedFontCss = null;
      _renderedKey = null;
      unawaited(_render());
    },
    initialSettings: InAppWebViewSettings(
      transparentBackground: true,
      disallowOverScroll: true,
      supportZoom: false,
      disableContextMenu: true,
    ),
  );
}

/// The one view the reader's narration script looks for: the preview page.
const _previewRendition =
    'window.rendition = { manager: { views: { all: function() { return [{ '
    'section: { href: "p" }, contents: { document: document } }]; } } } };';

const _readerPreviewHtml =
    '''
<!doctype html>
<html>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style id="font-face"></style>
<style>
  body { margin: 0; overflow-wrap: break-word; }
  p { margin: 0; display: -webkit-box; -webkit-box-orient: vertical;
      -webkit-line-clamp: 4; overflow: hidden; }
  mark { color: inherit; background: transparent; }
</style>
<body></body>
<script>
function renderPreview(options, key) {
  const { body, documentElement } = document;
  documentElement.lang = options.language;
  documentElement.dir = options.direction;
  if (options.css !== null) document.getElementById("font-face").textContent = options.css;
  Object.assign(body.style, {
    color: options.foreground,
    backgroundColor: options.background,
    fontFamily: options.font,
    fontSize: options.size,
    lineHeight: options.lineHeight,
    letterSpacing: options.letterSpacing,
    wordSpacing: options.wordSpacing,
    textIndent: options.indent,
    textAlign: options.alignment,
    padding: options.padding,
    hyphens: options.hyphens,
    webkitHyphens: options.hyphens,
  });
  clearInterval(demoTimer);
  demoTimer = null;
  demoKey = null;
  window.__absorbMO?.clear();
  body.replaceChildren(...options.sentences.map((sentence, index) => {
    const paragraph = document.createElement("p");
    if (index > 0) paragraph.style.marginTop = options.paragraphSpacing;
    if (index === 0) paragraph.append("… ");
    if (options.animateReadAlong) {
      const span = document.createElement("span");
      span.id = "s" + index;
      span.textContent = sentence;
      paragraph.append(span);
      return paragraph;
    }
    if (index !== options.sentences.length - 1) {
      paragraph.append(sentence);
      return paragraph;
    }
    const firstSpace = sentence.indexOf(" ");
    const end = options.wordHighlight && firstSpace > 0 ? firstSpace : sentence.length;
    const mark = document.createElement("mark");
    if (options.eink) {
      mark.style.textDecoration = "underline";
      mark.style.textDecorationThickness = "2px";
      mark.style.textUnderlineOffset = "3px";
    } else {
      mark.style.color = options.highlight;
    }
    mark.textContent = sentence.slice(0, end);
    paragraph.append(mark, sentence.slice(end));
    return paragraph;
  }));
  previewKey = key;
}

// Reads the excerpt aloud in the chosen style: each sentence in turn at the
// reader's 150 ms tick, a pause on the last, then round again.
// While the sheet scrolls the demo holds its place (the word glide stops
// on its own within one tick), then carries on from there.
let previewKey = null, demoKey = null, demoTimer = null, demoTick = null;
let demoPaused = false, demoPausedAt = 0, demoStart = 0;
function startDemo(style, byWord, key) {
  if (key !== previewKey || key === demoKey) return;
  const spans = [...document.querySelectorAll("span[id^=s]")];
  clearInterval(demoTimer);
  demoTimer = demoTick = null;
  __absorbMO.clear();
  if (!spans.length) return;
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const lengths = spans.map(s => byWord ? Math.min(4.5, Math.max(1.6, s.textContent.length / 15)) : 1.8);
  const hold = 1.1, total = lengths.reduce((a, b) => a + b, 0) + hold;
  demoStart = demoPausedAt = performance.now();
  const tick = () => {
    let t = still ? total - hold - lengths[lengths.length - 1] * (1 - $forkReadAlongStillProgress) : ((performance.now() - demoStart) / 1000) % total;
    let i = 0;
    while (i < lengths.length - 1 && t >= lengths[i]) { t -= lengths[i]; i++; }
    const f = Math.min(1, t / lengths[i]);
    __absorbMO.showWords("p", "s" + i, byWord ? f : -1, style, !still && !demoPaused && byWord && f < 1 ? 1 / lengths[i] : 0);
  };
  tick();
  demoKey = key;
  if (!still) {
    demoTick = tick;
    if (!demoPaused) demoTimer = setInterval(tick, 150);
  }
}
function setDemoPaused(paused) {
  if (paused === demoPaused) return;
  demoPaused = paused;
  if (paused) {
    demoPausedAt = performance.now();
    clearInterval(demoTimer);
    demoTimer = null;
    if (demoTick) demoTick();
  } else if (demoTick) {
    demoStart += performance.now() - demoPausedAt;
    demoTimer = setInterval(demoTick, 150);
  }
}
</script>
</html>
''';

extension _ReaderSettingsLabels on AppLocalizations {
  String get readerAppearance => 'Appearance';
  String get readerSystemAppearance => 'Auto';
  String get readerReadingMode => 'Reading Mode';
  String get readerStandardMode => 'Standard';
  String get readerSentenceLabel => 'Sentence';
  String get readerScrollLabel => 'Scroll';
  String get readerDirection => 'Reading direction';
  String get readerLeftToRight => 'Left to right';
  String get readerRightToLeft => 'Right to left';
  String get readerPageColor => 'Page color';
  String get readerLayoutSettings => 'Layout';
  String get readerFontSizeLabel => 'Font size';
  String get readerLineSpacingLabel => 'Line spacing';
  String get readerAdvancedTypography => 'Advanced typography';
  String get readerLetterSpacing => 'Letter spacing';
  String get readerWordSpacing => 'Word spacing';
  String get readerIndent => 'First-line indent';
  String get readerHyphenation => 'Hyphenation';
  String get readerAppliesTo => 'Applies to';
  String get readerDefaults => 'All books';
  String get readerThisBook => 'This book';
  String get readerUseDefaults => 'Use my defaults';
  String get readerColorGold => 'Gold';
  String get readerColorOrange => 'Orange';
  String get readerColorRed => 'Red';
  String get readerColorPink => 'Pink';
  String get readerColorPurple => 'Purple';
  String get readerColorBlue => 'Blue';
  String get readerColorCyan => 'Cyan';
  String get readerColorGreen => 'Green';
  String get readerPreview => 'Preview';
  String get readerPreviewFirst =>
      'Somewhere behind the glass, a radio was playing.';
  String get readerPreviewSecond => 'She took the long way down to the pier.';
  String readerIncrease(String setting) => 'Increase $setting';
  String readerDecrease(String setting) => 'Decrease $setting';
}
