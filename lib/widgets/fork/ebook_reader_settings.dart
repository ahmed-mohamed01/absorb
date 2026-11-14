part of '../ebook_reader_view.dart';

extension _EbookReaderSettings on EbookReaderViewState {
  Brightness _readerBrightness(BuildContext context) =>
      switch (_readerAppearance) {
        'light' => Brightness.light,
        'dark' => Brightness.dark,
        'system' => MediaQuery.platformBrightnessOf(context),
        _ => Theme.of(context).brightness,
      };

  Future<Map<String, Object?>> _appearanceValues({
    bool includeBook = true,
  }) async {
    final legacyMargin =
        await ScopedPrefs.getInt(EbookReaderViewState._kMargin) ?? 16;
    final defaults = <String, Object>{
      EbookReaderViewState._kFontSize:
          await ScopedPrefs.getInt(EbookReaderViewState._kFontSize) ?? 16,
      EbookReaderViewState._kFont:
          await ScopedPrefs.getString(EbookReaderViewState._kFont) ??
          'original',
      EbookReaderViewState._kLineHeight:
          await ScopedPrefs.getDouble(EbookReaderViewState._kLineHeight) ?? 1.4,
      EbookReaderViewState._kParagraphSpacing:
          await ScopedPrefs.getDouble(
            EbookReaderViewState._kParagraphSpacing,
          ) ??
          -1.0,
      EbookReaderViewState._kAlignLeft:
          await ScopedPrefs.getBool(EbookReaderViewState._kAlignLeft) ?? false,
      EbookReaderViewState._kMarginH:
          await ScopedPrefs.getInt(EbookReaderViewState._kMarginH) ??
          legacyMargin,
      EbookReaderViewState._kMarginV:
          await ScopedPrefs.getInt(EbookReaderViewState._kMarginV) ??
          legacyMargin,
      EbookReaderViewState._kTheme:
          await ScopedPrefs.getString(EbookReaderViewState._kTheme) ?? '',
      EbookReaderViewState._kLetterSpacing:
          await ScopedPrefs.getDouble(EbookReaderViewState._kLetterSpacing) ??
          -1.0,
      EbookReaderViewState._kWordSpacing:
          await ScopedPrefs.getDouble(EbookReaderViewState._kWordSpacing) ??
          -1.0,
      EbookReaderViewState._kIndent:
          await ScopedPrefs.getDouble(EbookReaderViewState._kIndent) ?? -1.0,
      EbookReaderViewState._kHyphenation:
          await ScopedPrefs.getBool(EbookReaderViewState._kHyphenation) ??
          false,
      EbookReaderViewState._kDirection:
          await ScopedPrefs.getString(EbookReaderViewState._kDirection) ??
          'auto',
    };
    if (!includeBook) return defaults;
    return {
      for (final entry in defaults.entries)
        entry.key: switch ((_bookAppearance[entry.key], entry.value)) {
          (final num value, num _) when value.isFinite => value,
          (final String value, String _) => value,
          (final bool value, bool _) => value,
          _ => entry.value,
        },
    };
  }

  void _setAppearanceValues(Map<String, Object?> values) {
    _fontSize = (values[EbookReaderViewState._kFontSize] as num).round().clamp(
      10,
      48,
    );
    _fontId = values[EbookReaderViewState._kFont] as String;
    _themeId = values[EbookReaderViewState._kTheme] as String;
    _alignLeft = values[EbookReaderViewState._kAlignLeft] as bool;
    _lineHeight = (values[EbookReaderViewState._kLineHeight] as num)
        .toDouble()
        .clamp(1, 2.5);
    _paragraphSpacing = (values[EbookReaderViewState._kParagraphSpacing] as num)
        .toDouble();
    _marginH = (values[EbookReaderViewState._kMarginH] as num).round().clamp(
      0,
      64,
    );
    _marginV = (values[EbookReaderViewState._kMarginV] as num).round().clamp(
      0,
      64,
    );
    _letterSpacing = (values[EbookReaderViewState._kLetterSpacing] as num)
        .toDouble();
    _wordSpacing = (values[EbookReaderViewState._kWordSpacing] as num)
        .toDouble();
    _indent = (values[EbookReaderViewState._kIndent] as num).toDouble();
    _hyphenation = values[EbookReaderViewState._kHyphenation] as bool;
    final direction = values[EbookReaderViewState._kDirection];
    _readerDirection = direction == 'rtl' || direction == 'ltr'
        ? direction as String
        : 'auto';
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
    _refreshReader(() {
      final direction = _readerDirection;
      _editBookAppearance = true;
      _setAppearanceValues(values);
      if (direction != _readerDirection) _reloadDirection();
    });
    await _applyFontFace();
    if (mounted) _applySettings();
  }

  void _reloadDirection() {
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
      _currentCfi ?? _initialCfi,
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

  Future<List<String>> _readSettingsExcerpt(AppLocalizations l) async {
    final sentenceText = _shownSentences
        .map((sentence) => sentence.text.trim())
        .where((text) => text.isNotEmpty)
        .take(2)
        .toList();
    if (_sentenceMode && sentenceText.isNotEmpty) return sentenceText;
    try {
      final result = await _epubController?.webViewController
          ?.callAsyncJavaScript(
            functionBody: 'return await readerSettingsExcerpt();',
          )
          .timeout(const Duration(milliseconds: 350));
      if (result?.value case final List<dynamic> text) {
        final excerpt = text
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .take(2)
            .toList();
        if (excerpt.isNotEmpty) return excerpt;
      }
    } catch (error) {
      debugPrint('[EbookReader] Could not read settings excerpt: $error');
    }
    return [l.readerPreviewFirst, l.readerPreviewSecond];
  }

  // State mutations live on the reader. This bridge keeps the controls in a
  // separate part without exposing settings state to unrelated widgets.
  void _refreshReader(VoidCallback change) => _changeReaderSettings(change);
}

class _ReaderSettingsSlider extends StatelessWidget {
  const _ReaderSettingsSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.minimum,
    required this.maximum,
    required this.divisions,
    required this.onPreview,
    required this.onCommit,
  });

  final String label;
  final String valueLabel;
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

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
            const SizedBox(width: 8),
            Text(valueLabel, style: theme.textTheme.bodySmall),
          ],
        ),
        Row(
          children: [
            IconButton(
              tooltip: l.readerDecrease(label),
              onPressed: current <= minimum ? null : () => nudge(-1),
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: SliderTheme(
                data: theme.sliderTheme.copyWith(
                  trackHeight: 3,
                  thumbShape: const _ReaderSliderThumb(),
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                ),
                child: Slider(
                  value: current,
                  min: minimum,
                  max: maximum,
                  divisions: divisions,
                  onChanged: onPreview,
                  onChangeEnd: onCommit,
                  semanticFormatterCallback: (value) => '$label: $valueLabel',
                ),
              ),
            ),
            IconButton(
              tooltip: l.readerIncrease(label),
              onPressed: current >= maximum ? null : () => nudge(1),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ],
    );
  }
}

class _ReaderSliderThumb extends SliderComponentShape {
  const _ReaderSliderThumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(4, 22);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: 4, height: 22),
        const Radius.circular(2),
      ),
      Paint()..color = sliderTheme.thumbColor ?? Colors.transparent,
    );
  }
}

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
    await ScopedPrefs.setInt(EbookReaderViewState._kSpread, index);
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
            borderRadius: BorderRadius.circular(14),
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
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: _settingsTab == index
                              ? cs.onSurface.withValues(alpha: eink ? 1 : 0.14)
                              : Colors.transparent,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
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
    required List<(T, String, Widget)> choices,
    required ValueChanged<T> onSelected,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (index, choice) in choices.indexed) ...[
        if (index != 0) const SizedBox(width: 5),
        Expanded(
          child: Semantics(
            selected: selected == choice.$1,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
                minimumSize: const Size(0, 60),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                side: selected == choice.$1
                    ? BorderSide(color: colors.primary, width: 1.5)
                    : null,
                backgroundColor:
                    selected == choice.$1 && !PlayerSettings.einkMode
                    ? colors.secondaryContainer
                    : null,
              ),
              onPressed: () => onSelected(choice.$1),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(child: choice.$3),
                  const SizedBox(height: 4),
                  Text(choice.$2, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ],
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

  Widget _readerColorSwatch(
    Color color,
    bool selected,
    String label,
    ColorScheme cs,
    VoidCallback onTap,
  ) => Semantics(
    label: label,
    button: true,
    selected: selected,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 27,
              height: 27,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? cs.primary : Colors.transparent,
                  width: 2,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(
                    color: cs.onSurface.withValues(alpha: 0.24),
                  ),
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

  Widget _readerFontPicker(
    BuildContext context, {
    required VoidCallback onChanged,
  }) {
    final l = AppLocalizations.of(context)!;
    final fonts = ReaderFontService();
    return ListenableBuilder(
      listenable: fonts,
      builder: (menuContext, _) {
        final choices = [...kBuiltinReaderFonts, ...fonts.allDownloadable];
        return InputDecorator(
          decoration: InputDecoration(
            labelText: l.readerFont,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<ReaderFont>(
              value: _font,
              isExpanded: true,
              menuMaxHeight: 420,
              selectedItemBuilder: (context) => [
                for (final font in choices)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(font.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              items: [
                for (final font in choices)
                  DropdownMenuItem(
                    value: font,
                    enabled: !fonts.isDownloading(font.id),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            font.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (fonts.isDownloading(font.id))
                          const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else if (font.downloadable &&
                            !fonts.isInstalled(font.id))
                          Icon(
                            Icons.download_outlined,
                            size: 19,
                            semanticLabel: l.readerDownloadFont,
                          ),
                      ],
                    ),
                  ),
              ],
              onChanged: fonts.isDownloadingAny
                  ? null
                  : (font) async {
                      if (font == null) return;
                      final selection = ++_readerFontSelection;
                      final ready =
                          !font.downloadable ||
                          fonts.isInstalled(font.id) ||
                          await fonts.download(font);
                      if (!mounted ||
                          !context.mounted ||
                          selection != _readerFontSelection)
                        return;
                      if (!ready) {
                        showOverlayToast(
                          menuContext,
                          l.readerFontDownloadFailed(font.label),
                          icon: Icons.error_outline,
                        );
                        return;
                      }
                      // The service's download cache is also used by the EPUB renderer.
                      await _updateReaderFont(font.id);
                      if (context.mounted) onChanged();
                    },
            ),
          ),
        );
      },
    );
  }
}

class _ReaderAppearancePreview extends StatelessWidget {
  const _ReaderAppearancePreview({
    required this.excerpt,
    required this.maxHeight,
    required this.palette,
    required this.font,
    required this.size,
    required this.lineHeight,
    required this.paragraphSpacing,
    required this.letterSpacing,
    required this.wordSpacing,
    required this.indent,
    required this.horizontalMargin,
    required this.verticalMargin,
    required this.alignLeft,
    required this.highlight,
    required this.wordHighlight,
  });

  final List<String> excerpt;
  final double maxHeight;
  final _ReaderPalette palette;
  final ReaderFont font;
  final int size, horizontalMargin, verticalMargin;
  final double lineHeight, paragraphSpacing, letterSpacing, wordSpacing, indent;
  final bool alignLeft, wordHighlight;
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
    final marked = TextStyle(
      backgroundColor: Color.alphaBlend(highlight.withValues(alpha: .30), bg),
      decoration: TextDecoration.underline,
      decorationColor: highlight,
    );
    final count = excerpt.length;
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 4,
                width: double.infinity,
                child: ColoredBox(color: Color.lerp(bg, fg, .42)!),
              ),
              Flexible(
                child: SingleChildScrollView(
                  primary: false,
                  padding: EdgeInsets.symmetric(
                    horizontal: 6 + horizontalMargin * .7,
                    vertical: 6 + verticalMargin * .5,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, sentence) in excerpt.indexed) ...[
                        if (index > 0)
                          SizedBox(
                            height:
                                (paragraphSpacing < 0 ? .4 : paragraphSpacing) *
                                textSize,
                          ),
                        Text.rich(
                          TextSpan(
                            style: style,
                            children: [
                              if (indent > 0)
                                WidgetSpan(
                                  child: SizedBox(width: indent * textSize),
                                ),
                              if (index == 0) const TextSpan(text: '…\u00a0'),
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
                                  style: index == count - 1 ? marked : null,
                                ),
                            ],
                          ),
                          textAlign: alignLeft
                              ? TextAlign.left
                              : TextAlign.justify,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension _ReaderSettingsLabels on AppLocalizations {
  String get readerAppearance => 'Appearance';
  String get readerSystemAppearance => 'System';
  String get readerReadingMode => 'Reading Mode';
  String get readerStandardMode => 'Standard';
  String get readerSentenceLabel => 'Sentence';
  String get readerScrollLabel => 'Scroll';
  String get readerDirection => 'Reading direction';
  String get readerLeftToRight => 'Left to right';
  String get readerRightToLeft => 'Right to left';
  String get readerPageColor => 'Page color';
  String get readerHighlightColor => 'Read Along highlight';
  String get readerLayoutSettings => 'Layout';
  String get readerAdvancedTypography => 'Advanced typography';
  String get readerLetterSpacing => 'Letter spacing';
  String get readerWordSpacing => 'Word spacing';
  String get readerIndent => 'First-line indent';
  String get readerHyphenation => 'Hyphenation';
  String get readerAppliesTo => 'Applies to';
  String get readerDefaults => 'Reader defaults';
  String get readerThisBook => 'This book';
  String get readerUseDefaults => 'Use my defaults';
  String get readerDownloadFont => 'Download font';
  String get readerColorGold => 'Gold';
  String get readerColorOrange => 'Orange';
  String get readerColorRed => 'Red';
  String get readerColorPink => 'Pink';
  String get readerColorPurple => 'Purple';
  String get readerColorBlue => 'Blue';
  String get readerColorCyan => 'Cyan';
  String get readerColorGreen => 'Green';
  String get readerPreviewFirst =>
      'Somewhere behind the glass, a radio was playing.';
  String get readerPreviewSecond => 'She took the long way down to the pier.';
  String readerIncrease(String setting) => 'Increase $setting';
  String readerDecrease(String setting) => 'Decrease $setting';
}
