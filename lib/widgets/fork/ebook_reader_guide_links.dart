part of '../ebook_reader_view.dart';

// Fork-owned: story guide links on the page, From book in Define, and the
// Appearance tab's Story guide group. See FORK_NOTES.md.

final _forkGuideLinksPusher = Expando<VoidCallback>();
final _forkGuideLinksLast = Expando<_ForkGuideLinksPushed>();
final _forkGuideLinksUnsupported = Expando<bool>();
final _forkGuideViewCache = Expando<({GuideCut at, GuideView view})>();
final _forkLinkChecked = Expando<bool>();
final _forkLinkOpenedAt = Expando<DateTime>();

/// One physical tap reaches the reader from Flutter and from the page, and
/// the page's copies can come half a second late; after a link opens they
/// are all dropped for this long.
const _forkLinkQuiet = Duration(milliseconds: 1000);

/// What the page was last given, and which web view ([viewer] is the
/// reader's `_viewerKey`) holds it.
typedef _ForkGuideLinksPushed = ({
  int viewer,
  bool on,
  String mark,
  bool every,
  String color,
  List<GuideLinkName> names,
});

bool _forkSameLinkNames(List<GuideLinkName> a, List<GuideLinkName> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

const _forkStoryGuide = 'Story guide';
const _forkLinkNames = 'Link guide names';
const _forkLinkNamesHint =
    'Characters, places and terms show as links. Tap one to open it in the '
    'guide.';
const _forkLinkMark = 'Mark';
const _forkLinkUnderline = 'Underline';
const _forkLinkTint = 'Tint';
const _forkLinkWhich = 'Link';
const _forkLinkFirst = 'First per page';
const _forkLinkEvery = 'Every mention';
const _forkDefineNote = 'Define shows From book either way.';

extension _ForkGuideLinks on EbookReaderViewState {
  /// Links are drawn on this page: the setting is on, this web view holds
  /// names it can claim, and it did not say it lacks the Highlight API. A
  /// tap then asks the page first whether it pressed one.
  bool get _forkGuideLinksOn {
    if (!ForkGuideLinkPrefs.instance.on || !_forkConstellationsShown) {
      return false;
    }
    final last = _forkGuideLinksLast[this];
    return last != null &&
        last.on &&
        last.viewer == _viewerKey &&
        _forkGuideLinksUnsupported[this] != true &&
        last.names.any((name) => name.key.isNotEmpty);
  }

  /// True once, for the tap [_forkTapPastLinks] hands back to the reader.
  bool _forkTakeLinkChecked() {
    final checked = _forkLinkChecked[this] == true;
    _forkLinkChecked[this] = null;
    return checked;
  }

  bool _forkLinkJustOpened() {
    final opened = _forkLinkOpenedAt[this];
    return opened != null && DateTime.now().difference(opened) < _forkLinkQuiet;
  }

  /// A tap while links show: the page says whether the press landed on a
  /// link (it saw the press before this tap arrived). On a link the guide
  /// opens; otherwise the tap goes on as the reader's own.
  Future<void> _forkTapPastLinks(double frac, double fy, String source) async {
    if (_forkLinkJustOpened()) return;
    final tappedAt = _lastReaderTap;
    Object? key;
    try {
      key = await _epubController?.webViewController?.evaluateJavascript(
        source: 'window.absorbGuideLinks ? absorbGuideLinks.claim() : null',
      );
    } catch (e) {
      debugPrint('[GuideLinks] claim failed: $e');
    }
    if (!mounted) return;
    if (key is String && key.isNotEmpty) {
      _forkLinkOpenedAt[this] = DateTime.now();
      unawaited(_forkShowConstellations(openEntity: key));
      return;
    }
    // Another copy of this tap, asked about while this one was in flight,
    // may have opened the link meanwhile.
    if (_forkLinkJustOpened()) return;
    // The debounce already counted this tap; let it through once, then put
    // the debounce back on the original tap. A bail-out before the tap is
    // taken (auto scroll, the tap zone editor) must not leave the pass set.
    _forkLinkChecked[this] = true;
    _lastReaderTap = DateTime.fromMillisecondsSinceEpoch(0);
    _readerTapAt(frac, fy, source);
    _forkLinkChecked[this] = null;
    _lastReaderTap = tappedAt;
  }

  /// The Constellations session started: follow its cut and the settings.
  void _forkGuideLinksStart(ConstellationsSession session) {
    // A reconnect starts a new session; drop the last one's prefs listener
    // so it does not outlive the reader on the singleton.
    _forkGuideLinksDispose();
    void push() => _forkGuideLinksPush();
    _forkGuideLinksPusher[this] = push;
    session.state.addListener(push);
    ForkGuideLinkPrefs.instance.addListener(push);
    unawaited(ForkGuideLinkPrefs.instance.load());
  }

  void _forkGuideLinksDispose() {
    final push = _forkGuideLinksPusher[this];
    if (push != null) ForkGuideLinkPrefs.instance.removeListener(push);
    _forkGuideLinksPusher[this] = null;
  }

  /// Every relocation: a remounted web view (new `_viewerKey`) has lost the
  /// names, so it gets them again at once, from the cached cut.
  void _forkGuideLinksRelocated() {
    if (_forkGuideLinksLast[this]?.viewer == _viewerKey) return;
    _forkGuideLinksPush();
  }

  /// The guide as far as the reader has read, cut once per cut.
  GuideView _forkGuideView(GuideCut at) {
    final cached = _forkGuideViewCache[this];
    if (cached != null &&
        identical(cached.at.guide, at.guide) &&
        cached.at.cut == at.cut) {
      return cached.view;
    }
    final view = cutGuide(at.guide, at.cut);
    _forkGuideViewCache[this] = (at: at, view: view);
    return view;
  }

  /// Sends the names known at the cut and the look to the page, unless the
  /// page already holds exactly that.
  void _forkGuideLinksPush() {
    if (!mounted) return;
    final session = _forkConstellations[this];
    final wc = _epubController?.webViewController;
    if (session == null || wc == null) return;
    final prefs = ForkGuideLinkPrefs.instance;
    final on = prefs.on && session.guide != null;
    final viewer = _viewerKey;
    final last = _forkGuideLinksLast[this];
    // Nothing to take down on a page that never had links.
    if (!on && (last == null || last.viewer != viewer)) return;
    final names = on
        ? guideLinkNames(_forkGuideView(session.state.value))
        : const <GuideLinkName>[];
    final sent = (
      viewer: viewer,
      on: on,
      mark: prefs.mark,
      every: prefs.every,
      color: _forkGuideLinkColor(),
      names: names,
    );
    if (last != null &&
        last.viewer == sent.viewer &&
        last.on == sent.on &&
        last.mark == sent.mark &&
        last.every == sent.every &&
        last.color == sent.color &&
        _forkSameLinkNames(last.names, sent.names)) {
      return;
    }
    _forkGuideLinksLast[this] = sent;
    final source = forkGuideLinksCall(
      on: on,
      mark: sent.mark,
      every: sent.every,
      color: sent.color,
      names: names,
    );
    unawaited(
      wc
          .evaluateJavascript(source: source)
          .then((Object? supported) {
            // The call ends with whether the page has the Highlight API;
            // only an explicit false counts.
            if (supported == false) _forkGuideLinksUnsupported[this] = true;
            if (supported == true) _forkGuideLinksUnsupported[this] = null;
          })
          .catchError((Object e) {
            debugPrint('[GuideLinks] push failed: $e');
          }),
    );
  }

  /// The reader theme's accent, as the guide sheet draws it.
  String _forkGuideLinkColor() {
    return cssHex(_forkGuideTheme().colorScheme.primary.toARGB32());
  }

  /// Define for a selection the guide knows: the in-app sheet with From book
  /// under the dictionary, instead of the platform's dictionary. Links on or
  /// off. Takes the selection before the reader cuts it to its first word,
  /// so a whole name ("Lord Ash") finds its entry. False when the guide has
  /// nothing for it, and the reader's own Define goes on.
  bool _forkDefineFromBook(String selection) {
    final session = _forkConstellations[this];
    if (session == null || session.guide == null) return false;
    final at = session.state.value;
    final view = _forkGuideView(at);
    final key = guideEntryForWord(view, selection);
    if (key == null) return false;
    // The word the dictionary looks up, cleaned as upstream's Define does.
    final word = selection
        .trim()
        .split(RegExp(r'\s+'))
        .first
        .replaceAll(RegExp(r'''^[^\w'-]+|[^\w'-]+$'''), '');
    _dismissSelection();
    if (word.isEmpty) return true;
    final chronicle = cutChronicle(at.guide, view, at.cut)[key];
    unawaited(
      showDictionarySheet(
        context,
        word,
        footer: Builder(
          builder: (sheetContext) => GuideFromBook(
            view: view,
            entityKey: key,
            chronicle: chronicle,
            onOpen: () {
              Navigator.of(sheetContext).pop();
              unawaited(_forkShowConstellations(openEntity: key));
            },
          ),
        ),
      ),
    );
    return true;
  }

  /// The Appearance tab's Story guide group, shown while the book has a
  /// guide.
  List<Widget> _forkGuideLinkControls(
    TextTheme tt,
    ColorScheme cs,
    VoidCallback changed,
  ) {
    final prefs = ForkGuideLinkPrefs.instance;
    Widget row(String label, Widget choices) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: tt.bodyMedium)),
          choices,
        ],
      ),
    );
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(_forkLinkNames, style: tt.bodyMedium),
        subtitle: Text(
          _forkLinkNamesHint,
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        value: prefs.on,
        onChanged: (value) async {
          await prefs.setOn(value);
          changed();
        },
      ),
      if (prefs.on) ...[
        row(
          _forkLinkMark,
          forkReaderChoices<String>(
            colors: cs,
            compact: true,
            selected: prefs.mark,
            choices: const [
              ('underline', _forkLinkUnderline, null),
              ('tint', _forkLinkTint, null),
            ],
            onSelected: (value) async {
              await prefs.setMark(value);
              changed();
            },
          ),
        ),
        row(
          _forkLinkWhich,
          forkReaderChoices<bool>(
            colors: cs,
            compact: true,
            selected: prefs.every,
            choices: const [
              (false, _forkLinkFirst, null),
              (true, _forkLinkEvery, null),
            ],
            onSelected: (value) async {
              await prefs.setEvery(value);
              changed();
            },
          ),
        ),
      ],
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 4),
        child: Text(
          _forkDefineNote,
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ),
    ];
  }
}
