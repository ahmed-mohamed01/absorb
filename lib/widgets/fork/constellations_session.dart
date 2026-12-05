import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../services/fork/page_names.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import 'story_cut_bridge.dart';

/// Nothing is shown until the reader has said where it is.
const ReaderCut constellationsNoCut = (
  s: 0,
  o: null,
  placedQuotes: <String>{},
  matches: false,
);

final _noGuide = StoryGuide.fromJson(const {});

/// Where a confirmed jump left from: the page to show again, its chapter
/// label ("Chapter 14") and the share of the book read there.
typedef ConstellationsBack = ({String cfi, String chapter, double progress});

/// One reader's Constellations state: the guide for the open file and the
/// cut at the reader's page, published together so a sheet never pairs one
/// guide with a cut taken against another.
class ConstellationsSession extends ChangeNotifier {
  ConstellationsSession({
    required Stream<StoryGuide?> guides,
    required StoryCutBridge? Function(StoryGuide guide) bridgeFor,
    this.startedOffline = false,
    this.debounce = const Duration(milliseconds: 300),
  }) : _bridgeFor = bridgeFor {
    _guides = guides.listen(_guideChanged, onError: (Object _) {});
  }

  final StoryCutBridge? Function(StoryGuide guide) _bridgeFor;
  final Duration debounce;
  final bool startedOffline;
  late final StreamSubscription<StoryGuide?> _guides;
  final ValueNotifier<GuideCut> state = ValueNotifier((
    guide: _noGuide,
    cut: constellationsNoCut,
  ));

  /// The text on the reader's page, read with each cut while the sheet
  /// watches it ([watchPage]); null until read, or when it couldn't be.
  final ValueNotifier<ReaderPage?> page = ValueNotifier(null);
  StoryGuide? _guide;
  StoryCutBridge? _bridge;
  Timer? _timer;
  bool _disposed = false;
  int _run = 0;
  ConstellationsBack? _back;
  bool _asking = false;
  bool _showing = false;
  Future<void>? _cutting;
  int _pageWatchers = 0;

  /// [page] holds the text for the current cut.
  bool _pageRead = false;

  StoryGuide? get guide => _guide;

  /// The way back from a jump, while its chip shows.
  ConstellationsBack? get back => _back;

  /// While frozen the cut stays where the jump left from.
  bool get frozen => _back != null;

  bool shouldReconnect({required bool offline}) =>
      startedOffline && !offline && !frozen;

  bool get shown => _guide != null;

  StoryCutBridge? get _currentBridge {
    final guide = _guide;
    return guide == null ? null : _bridge ??= _bridgeFor(guide);
  }

  Future<int?> spineIndexOf(int guideS) async {
    final bridge = _currentBridge;
    final index = await bridge?.spineIndexOf(guideS);
    return !_disposed && identical(bridge, _bridge) ? index : null;
  }

  Future<int?> guideSectionAt(int spineIndex) async {
    final bridge = _currentBridge;
    final section = await bridge?.guideSectionAt(spineIndex);
    return !_disposed && identical(bridge, _bridge) ? section : null;
  }

  void _guideChanged(StoryGuide? guide) {
    if (_disposed) return;
    final sameSections = identical(_guide?.sections, guide?.sections);
    _guide = guide;
    _bridge = null;
    _run++;
    _timer?.cancel();
    // Recutting while frozen would use the jump target. A replacement
    // cannot use a cut taken against the previous guide either.
    final kept = frozen && guide != null && sameSections
        ? state.value.cut
        : null;
    state.value = (guide: guide ?? _noGuide, cut: kept ?? constellationsNoCut);
    if (kept == null) {
      page.value = null;
      _pageRead = false;
    }
    notifyListeners();
    if (guide != null && !frozen) unawaited(_cutting = _cut());
  }

  /// Waits for the cut the guide's arrival started. A jump asked for as the
  /// guide arrives freezes after it, so the cut holds the page it left from
  /// rather than nothing.
  Future<void> settled() async {
    final cutting = _cutting;
    if (cutting != null) await cutting;
  }

  /// The reader turned a page. Runs the cut once the pages stop moving,
  /// unless a jump has frozen it.
  void relocated() {
    if (_disposed || _guide == null || frozen) return;
    _timer?.cancel();
    _run++;
    _timer = Timer(debounce, () => unawaited(_cut()));
  }

  /// A confirmed jump is about to leave [back]: keeps the cut where it is
  /// until [release]. A jump made while frozen keeps the first way back, so
  /// Back and the cut both return to where the chain started.
  void freeze(ConstellationsBack back) {
    if (_disposed || frozen) return;
    _timer?.cancel();
    _run++;
    _back = back;
    notifyListeners();
  }

  /// Runs [show] unless a sheet is already opening or open: opening waits
  /// on the page's text first, so a double tap would stack two sheets.
  Future<void> showOnce(Future<void> Function() show) async {
    if (_showing) return;
    _showing = true;
    try {
      await show();
    } finally {
      _showing = false;
    }
  }

  /// Runs [ask] unless another is still pending (a double tap would stack
  /// two dialogs); the ignored one answers false.
  Future<bool> askOnce(Future<bool> Function() ask) async {
    if (_asking) return false;
    _asking = true;
    try {
      return await ask();
    } finally {
      _asking = false;
    }
  }

  /// The chip is gone (Back, its close control, or the table of contents):
  /// the cut follows the reader's page again.
  void release() {
    if (_disposed || !frozen) return;
    _back = null;
    notifyListeners();
    relocated();
  }

  Future<void> _cut() async {
    final guide = _guide;
    if (guide == null) return;
    final bridge = _currentBridge;
    final run = ++_run;
    final next = await bridge?.cut();
    if (_disposed || run != _run || frozen) return;
    state.value = (guide: guide, cut: next ?? constellationsNoCut);
    // Reading the page's text costs a pass over the chapter, so a closed
    // sheet skips it; opening reads it then.
    if (_pageWatchers == 0) {
      page.value = null;
      _pageRead = false;
      return;
    }
    await _readPage(run, bridge);
  }

  Future<void> _readPage(int run, StoryCutBridge? bridge) async {
    ReaderPage? text;
    try {
      text = await bridge?.page();
    } catch (_) {
      // Who is on the page is extra; the cut stands without it.
    }
    if (_disposed || run != _run || frozen) return;
    page.value = text;
    _pageRead = true;
  }

  /// The sheet opened: [page] follows the reader's page until
  /// [unwatchPage]. Waits up to [cap] for a first read, so the sheet opens
  /// with its names rather than adding them a moment later.
  Future<void> watchPage({
    Duration cap = const Duration(milliseconds: 400),
  }) async {
    _pageWatchers++;
    if (_disposed || _guide == null || frozen || _pageRead) return;
    final read = _readPage(_run, _currentBridge);
    await read.timeout(cap, onTimeout: () {});
  }

  void unwatchPage() {
    if (_pageWatchers > 0) _pageWatchers--;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_guides.cancel());
    state.dispose();
    page.dispose();
    super.dispose();
  }
}
