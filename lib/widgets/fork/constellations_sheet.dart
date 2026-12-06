import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/guide_chapters.dart';
import '../../services/fork/guide_rank.dart';
import '../../services/fork/page_names.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import '../../services/fork/tie_web.dart';
import '../../services/fork/theme/corners.dart';
import '../stackable_sheet.dart';
import 'constellations_entity.dart';
import 'constellations_list.dart';
import 'constellations_story.dart';
import 'constellations_tie_web.dart';

const kConstellationsTitle = 'Constellations';
const IconData kConstellationsIcon = Icons.hub_outlined;
const _kSearchHint = 'Search names';
const _kInThisChapter = 'In this chapter';
const _kOnThisPage = 'On this page';
const _kSoFar = 'THE STORY SO FAR';
const _kTies = 'Ties';
const _kPeople = 'People';
const _kPlaces = 'Places';
const _kTerms = 'Terms';
const _kStory = 'Story';

String constellationsOfflineLabel(DateTime savedAt) =>
    'Offline. Showing the guide saved on ${DateFormat.yMMMd().format(savedAt)}.';

/// The chip text: the chapter the reader is in (short, as "Ch 13", when its
/// title is numbered) and the share of the book read. Either part is left
/// out when unknown; empty when both are.
String constellationsCutLabel(
  StoryGuide guide,
  ReaderCut cut,
  double? progress,
) {
  final title = constellationsSectionLabel(guide, cut.s);
  final section = title == null ? null : constellationsChipSection(title);
  final pct = progress == null
      ? null
      : '${(progress.clamp(0.0, 1.0) * 100).round()}%';
  final parts = [?section, ?pct];
  return parts.isEmpty ? '' : 'Up to ${parts.join(' · ')}';
}

typedef ConstellationsEntityArgs = ({
  StoryGuide guide,
  GuideView view,
  String entityKey,
  String cutLabel,
  ChronicleView? chronicle,
  GuideRank? rank,
  ReaderUnit? currentUnit,
  List<GuideUnit> units,
  void Function(GuideAnchor at) onAskJump,
  void Function(String entityKey) onOpenEntity,
  ScrollController? controller,
});

Widget _entityPage(ConstellationsEntityArgs a) => ConstellationsEntityPage(
  guide: a.guide,
  view: a.view,
  entityKey: a.entityKey,
  cutLabel: a.cutLabel,
  chronicle: a.chronicle,
  rank: a.rank,
  currentUnit: a.currentUnit,
  units: a.units,
  onAskJump: a.onAskJump,
  onOpenEntity: a.onOpenEntity,
  controller: a.controller,
);

/// Asks before a jump from [context] (the sheet's, so the dialog sits over
/// it) and returns true once the reader is going; the sheet then closes.
typedef ConstellationsAskJump =
    Future<bool> Function(BuildContext context, GuideAnchor at);

/// Opens the Constellations sheet over the reader in the app's shared
/// stackable sheet, so it snaps, closes when dragged down, carries flings
/// into its lists and follows the Corners setting. A jump confirmed through
/// [onAskJump] closes the sheet. [theme] follows the reader's palette.
/// [openEntity] opens on that entry's page; leaving it closes the sheet.
Future<void> showConstellationsSheet(
  BuildContext context, {
  required ValueListenable<GuideCut> state,
  required ConstellationsAskJump onAskJump,
  double? progress,
  DateTime? offlineSavedAt,
  ThemeData? theme,
  ValueListenable<ReaderPage?>? page,
  String? openEntity,
}) {
  final sheetTheme = theme ?? Theme.of(context);
  // The shared handle strip paints in the theme the sheet route captured from
  // [context], the app's, not the reader's; the frame draws its own instead.
  return showStackableSheet<void>(
    context: context,
    // The reader Settings sheet's sizes, so the reader's sheets feel alike.
    initialChildSize: 0.85,
    maxChildSize: 0.95,
    builder: (ctx, scrollController) => Theme(
      data: sheetTheme,
      child: _ConstellationsFrame(
        child: ConstellationsSheet(
          state: state,
          page: page,
          progress: progress,
          offlineSavedAt: offlineSavedAt,
          scrollController: scrollController,
          openEntity: openEntity,
          onEntityLeft: () {
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          onAskJump: (askContext, at) async {
            final going = await onAskJump(askContext, at);
            // [ctx] sits above the sheet's own navigator, so this closes the
            // sheet route, not a page inside it.
            if (going && ctx.mounted) Navigator.of(ctx).pop();
          },
        ),
      ),
    ),
  );
}

/// The sheet's surface: the reader palette's colour, the Corners setting's
/// sheet corner and the handle, drawn as `showStackableSheet` draws its own.
class _ConstellationsFrame extends StatelessWidget {
  const _ConstellationsFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      key: kConstellationsFrameKey,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ForkCorners.sheet ?? 28),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: cs.onSurfaceVariant.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),
          // Dragged down towards closing, the sheet gets shorter than its
          // header; the content keeps a usable height and the frame clips it.
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) => OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: 0,
                maxHeight: math.max(box.maxHeight, _kMinContentHeight),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _kMinContentHeight = 320.0;

@visibleForTesting
const kConstellationsFrameKey = ValueKey('constellations-frame');

/// The sheet's body with its own navigator, so the character page opens
/// inside the sheet.
class ConstellationsSheet extends StatefulWidget {
  const ConstellationsSheet({
    super.key,
    required this.state,
    required this.onAskJump,
    this.page,
    this.progress,
    this.offlineSavedAt,
    this.scrollController,
    this.entityPageBuilder = _entityPage,
    this.openEntity,
    this.onEntityLeft,
  });

  /// Opens straight on this entry's page (a link tapped in the book).
  final String? openEntity;

  /// [openEntity]'s page was left; the sheet closes rather than show the
  /// guide's front page.
  final VoidCallback? onEntityLeft;

  /// The guide and its cut; a new guide arrives with its own cut.
  final ValueListenable<GuideCut> state;

  /// Every jump from the sheet, quote or section end.
  final void Function(BuildContext context, GuideAnchor at) onAskJump;

  /// The text on the reader's page, when the reader could read it; names on
  /// it show above the tabs.
  final ValueListenable<ReaderPage?>? page;
  final double? progress;
  final DateTime? offlineSavedAt;
  final ScrollController? scrollController;
  final Widget Function(ConstellationsEntityArgs) entityPageBuilder;

  @override
  State<ConstellationsSheet> createState() => _ConstellationsSheetState();
}

class _ConstellationsSheetState extends State<ConstellationsSheet> {
  final _navigator = GlobalKey<NavigatorState>();

  void _popInner(Object? _) => _navigator.currentState?.maybePop();

  @override
  Widget build(BuildContext context) {
    return NavigatorPopHandler<Object?>(
      onPopWithResult: _popInner,
      child: Navigator(
        key: _navigator,
        onGenerateInitialRoutes: (_, _) => [
          MaterialPageRoute<void>(
            builder: (_) => _ConstellationsHome(sheet: widget),
          ),
        ],
      ),
    );
  }
}

class _ConstellationsHome extends StatefulWidget {
  const _ConstellationsHome({required this.sheet});

  final ConstellationsSheet sheet;

  @override
  State<_ConstellationsHome> createState() => _ConstellationsHomeState();
}

class _ConstellationsHomeState extends State<_ConstellationsHome>
    with TickerProviderStateMixin {
  final _search = TextEditingController();
  TabController? _tabController;
  TabController get _tabs => _tabController!;
  bool _showStory = false;
  bool _showTies = false;
  int get _storyTab => _showStory ? 0 : -1;
  int get _tiesTab => _showTies ? _tabOf(GuideTab.terms) + 1 : -1;
  int _tabOf(GuideTab tab) => tab.index + (_showStory ? 1 : 0);

  void _setGuideTabs(StoryGuide guide) {
    final full = guide.provenance == null;
    final story = full || guide.summaries.isNotEmpty;
    final ties = full || guide.ties.any((tie) => tie.until != null);
    if (_tabController != null && story == _showStory && ties == _showTies)
      return;
    final wasStory = _tab == _storyTab;
    final wasTies = _tab == _tiesTab;
    final previous = _tab - (_showStory ? 1 : 0);
    _showStory = story;
    _showTies = ties;
    if (_tabController == null || (wasStory && story)) {
      _tab = 0;
    } else if (wasTies && ties) {
      _tab = _tiesTab;
    } else {
      _tab = previous.clamp(0, GuideTab.values.length - 1) + (story ? 1 : 0);
    }
    _tabController?.dispose();
    _tabController = TabController(
      length: GuideTab.values.length + (story ? 1 : 0) + (ties ? 1 : 0),
      initialIndex: _tab,
      vsync: this,
    )..addListener(_tabChanged);
  }

  // How many pages are open above this one in the sheet's navigator. The
  // sheet's scroll controller goes to the top page's list only: one
  // controller on several scroll views at once breaks the sheet's drag.
  final _top = ValueNotifier<int>(0);
  final _recuts = ValueNotifier<int>(0);

  /// A name chip tapped while on Ties: the map picks it instead of opening
  /// its page. The time makes a second tap on the same name count.
  final _tiesFocus = ValueNotifier<TiesFocus?>(null);
  late final _pageUpdates = Listenable.merge([_top, _recuts]);
  int _tab = 0;
  late StoryGuide _guide;
  late ReaderCut _cut;
  late GuideView _view;
  late Map<String, ChronicleView> _chronicle;
  ReaderUnit? _currentUnit;
  late List<GuideUnit> _units;
  late List<(GuideRank, List<GuideEntityView>)> _ranked;
  late Map<String, GuideRank> _rankOf;
  late Set<String> _newKeys;
  PageNames? _pageNames;
  List<GuideEntityView> _tieCentres = const [];
  late String _cutLabel;
  String _query = '';
  Map<GuideTab, List<GuideEntityView>> _rows = const {};
  List<(GuideRank, List<GuideEntityView>)> _people = const [];

  ConstellationsSheet get _sheet => widget.sheet;

  @override
  void initState() {
    super.initState();
    _sheet.state.addListener(_cutChanged);
    _sheet.page?.addListener(_pageChanged);
    _search.addListener(_queryChanged);
    _top.addListener(_topChanged);
    _recut();
    final open = _sheet.openEntity;
    if (open != null && _view.byKey.containsKey(open)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openFirst(open));
      });
    }
  }

  /// The entry a link opened, shown without a slide, as the sheet's page.
  /// Back from it closes the sheet, never showing the front page on the way.
  Future<void> _openFirst(String key) => _push(
    (controller) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _sheet.onEntityLeft?.call();
      },
      child: _entityPageFor(key, controller),
    ),
    instant: true,
  );

  @override
  void dispose() {
    _sheet.state.removeListener(_cutChanged);
    _sheet.page?.removeListener(_pageChanged);
    _search.dispose();
    _tiesFocus.dispose();
    _tabs.dispose();
    _top.dispose();
    _recuts.dispose();
    super.dispose();
  }

  void _tabChanged() {
    if (_tabs.index != _tab) setState(() => _tab = _tabs.index);
  }

  void _topChanged() => setState(() {});

  /// The sheet's controller for tab [i], while no page covers the tabs.
  ScrollController? _controllerFor(int i) =>
      _top.value == 0 && i == _tab ? _sheet.scrollController : null;

  /// Pushes a page into the sheet; [page] gets the sheet's controller while
  /// it is the top page.
  Future<void> _push(
    Widget Function(ScrollController? controller) page, {
    bool instant = false,
  }) async {
    final depth = _top.value + 1;
    _top.value = depth;
    await Navigator.of(context).push(
      (instant ? _InstantRoute<void>.new : MaterialPageRoute<void>.new)(
        builder: (_) => _SheetPage(
          child: ListenableBuilder(
            listenable: _pageUpdates,
            builder: (_, _) =>
                page(_top.value == depth ? _sheet.scrollController : null),
          ),
        ),
      ),
    );
    if (mounted) _top.value = depth - 1;
  }

  void _cutChanged() => setState(_recut);

  void _pageChanged() => setState(_readPage);

  /// Names on the reader's page, only while the page is in the cut's
  /// chapter: a page from before a jump would name the wrong people.
  void _readPage() {
    final page = _sheet.page?.value;
    _pageNames = page == null || page.s != _cut.s
        ? null
        : pageNames(_view, page: page.page, before: page.before);
    _tieCentres = tieCentres(
      _view,
      onPage: _pageNames?.onPage ?? const [],
      chapter: _view.inThisSection,
      ranked: [for (final (_, rows) in _ranked) ...rows],
    );
  }

  void _recut() {
    final (:guide, :cut) = _sheet.state.value;
    _guide = guide;
    _setGuideTabs(guide);
    _cut = cut;
    final cutViews = cutAll((guide: guide, cut: cut));
    _view = cutViews.view;
    _chronicle = cutViews.chronicle;
    _currentUnit = cutViews.currentUnit;
    _units = guideUnits(guide, _chronicle);
    _ranked = rankPeople(
      _view.entitiesByTab[GuideTab.people] ?? const [],
      _chronicle,
      _view.tiesByEntity,
    );
    _rankOf = {
      for (final (rank, rows) in _ranked)
        for (final row in rows) row.key: rank,
    };
    _newKeys = {for (final e in _view.newInThisSection) e.key};
    _cutLabel = constellationsCutLabel(guide, cut, _sheet.progress);
    _readPage();
    _filter();
    _recuts.value++;
  }

  void _queryChanged() {
    final query = _search.text.trim().toLowerCase();
    if (query == _query) return;
    setState(() {
      _query = query;
      _filter();
    });
    // Names are found in the lists, not in the Story.
    if (query.isNotEmpty &&
        (_tabs.index == _storyTab || _tabs.index == _tiesTab)) {
      _tabs.animateTo(_tabOf(GuideTab.people));
    }
  }

  void _filter() {
    final matching = <GuideTab, List<GuideEntityView>>{
      for (final tab in GuideTab.values)
        tab: [
          for (final entry
              in _view.entitiesByTab[tab] ?? const <GuideEntityView>[])
            if (constellationsNameMatches(entry, _query)) entry,
        ],
    };
    final people = matching[GuideTab.people]!.toSet();
    _people = [
      for (final (rank, rows) in _ranked)
        if ([
              for (final row in rows)
                if (people.contains(row)) row,
            ]
            case final shown when shown.isNotEmpty)
          (rank, shown),
    ];
    _rows = {
      for (final MapEntry(:key, :value) in matching.entries)
        key: key == GuideTab.people
            ? [for (final (_, rows) in _people) ...rows]
            : orderByWeight(value, _chronicle, _view.tiesByEntity),
    };
  }

  void _openEntity(String key) {
    _push((controller) => _entityPageFor(key, controller));
  }

  Widget _entityPageFor(String key, ScrollController? controller) =>
      _sheet.entityPageBuilder((
        guide: _guide,
        view: _view,
        entityKey: key,
        cutLabel: _cutLabel,
        chronicle: _chronicle[key],
        rank: _rankOf[key],
        currentUnit: _currentUnit,
        units: _units,
        onAskJump: _askJump,
        onOpenEntity: _openEntity,
        controller: controller,
      ));

  void _askJump(GuideAnchor at) => _sheet.onAskJump(context, at);

  /// The guide's newest line on the whole story behind the cut.
  Widget _soFarBox(ColorScheme cs, TextTheme tt, String text) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _kSoFar,
            style: tt.labelSmall?.copyWith(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            text,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: tt.bodyMedium?.copyWith(height: 1.45),
          ),
        ],
      ),
    );
  }

  /// Who the reader can see now, always under "In this chapter": the
  /// page's names first, filled and marked "On this page", then the
  /// chapter's earlier ones; the whole chapter when the page is unknown.
  List<Widget> _nameRows(ColorScheme cs, TextTheme tt) {
    final names = _pageNames;
    final onPage = names?.onPage ?? const <GuideEntityView>[];
    final entries = names == null
        ? _view.inThisSection
        : [...onPage, ...names.earlier];
    if (entries.isEmpty) return const [];
    final muted = tt.labelMedium?.copyWith(color: cs.onSurfaceVariant);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Row(
          children: [
            Expanded(child: Text(_kInThisChapter, style: muted)),
            if (onPage.isNotEmpty) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: cs.secondaryContainer,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                _kOnThisPage,
                style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
      SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final entry = entries[i];
            final filled = i < onPage.length;
            return ActionChip(
              label: Text(entry.label),
              visualDensity: VisualDensity.compact,
              backgroundColor: filled ? cs.secondaryContainer : null,
              side: filled ? BorderSide.none : null,
              onPressed: () => _tab == _tiesTab
                  ? _tiesFocus.value = (key: entry.key, at: DateTime.now())
                  : _openEntity(entry.key),
            );
          },
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final savedAt = _sheet.offlineSavedAt;
    String count(String label, GuideTab tab) =>
        '$label ${_rows[tab]?.length ?? 0}';
    return Material(
      color: cs.surface,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            // Landscape with large text: the header takes at most half the
            // sheet, scrolling inside, so the tabs keep the rest.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: box.maxHeight / 2),
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (savedAt != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: Row(
                          children: [
                            Icon(
                              Icons.cloud_off_rounded,
                              size: 16,
                              color: cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                constellationsOfflineLabel(savedAt),
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
                      child: Row(
                        children: [
                          Icon(
                            kConstellationsIcon,
                            color: cs.primary,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            kConstellationsTitle,
                            style: tt.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _cutLabel.isEmpty
                                  ? null
                                  : Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: cs.outlineVariant,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: ConstellationsCutText(
                                        _cutLabel,
                                        style: tt.labelSmall?.copyWith(
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // The map needs the room on Ties, and search lists rows elsewhere.
                    if (_tab != _tiesTab)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: TextField(
                          controller: _search,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: _kSearchHint,
                            prefixIcon: const Icon(Icons.search_rounded),
                            isDense: true,
                            filled: true,
                            fillColor: cs.surfaceContainerHighest,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    if (_guide.provenance case final provenance?)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(provenance, style: tt.bodySmall),
                      ),
                    if (_view.soFar case final soFar?) _soFarBox(cs, tt, soFar),
                    ..._nameRows(cs, tt),
                  ],
                ),
              ),
            ),
            TabBar(
              controller: _tabs,
              // Five tabs fit a phone only with less room around each.
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              labelColor: cs.primary,
              unselectedLabelColor: cs.onSurfaceVariant,
              indicatorColor: cs.primary,
              tabs: [
                if (_showStory) const Tab(text: _kStory),
                Tab(text: count(_kPeople, GuideTab.people)),
                Tab(text: count(_kPlaces, GuideTab.places)),
                Tab(text: count(_kTerms, GuideTab.terms)),
                if (_showTies) const Tab(text: _kTies),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                // The Ties map pans with a drag; a swipe there must not turn
                // the tab. The tab bar still moves between tabs.
                physics: _tab == _tiesTab
                    ? const NeverScrollableScrollPhysics()
                    : null,
                children: [
                  if (_showStory)
                    ConstellationsStory(guide: _guide, view: _view, cut: _cut),
                  for (final tab in GuideTab.values)
                    ConstellationsList(
                      entries: _rows[tab] ?? const [],
                      groups: tab == GuideTab.people ? _people : null,
                      chronicle: _chronicle,
                      view: _view,
                      newKeys: _newKeys,
                      searching: _query.isNotEmpty,
                      onOpen: _openEntity,
                      controller: _controllerFor(_tabOf(tab)),
                    ),
                  if (_showTies)
                    ConstellationsTiesTab(
                      focus: _tiesFocus,
                      guide: _guide,
                      view: _view,
                      centres: _tieCentres,
                      chronicle: _chronicle,
                      units: _units,
                      onAskJump: _askJump,
                      onOpenEntity: _openEntity,
                      controller: _controllerFor(_tiesTab),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A page pushed inside the sheet, under a back button.
/// A page pushed without a slide: the entry a link opened is the sheet's
/// first page, not a step into it.
class _InstantRoute<T> extends MaterialPageRoute<T> {
  _InstantRoute({required super.builder});

  @override
  Duration get transitionDuration => Duration.zero;
}

class _SheetPage extends StatelessWidget {
  const _SheetPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
