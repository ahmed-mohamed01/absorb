import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/guide_chapters.dart';
import '../../services/fork/guide_rank.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import '../../services/fork/theme/corners.dart';
import '../stackable_sheet.dart';
import 'constellations_entity.dart';
import 'constellations_list.dart';
import 'constellations_sky.dart';
import 'constellations_story.dart';

const kConstellationsTitle = 'Constellations';
const IconData kConstellationsIcon = Icons.hub_outlined;
const _kSearchHint = 'Search names';
const _kInThisChapter = 'In this chapter';
const _kSky = 'Sky';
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

typedef ConstellationsSkyArgs = ({
  StoryGuide guide,
  ReaderCut cut,
  void Function(String entityKey) onOpenEntity,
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

Widget _skyPage(ConstellationsSkyArgs a) =>
    ConstellationsSky(guide: a.guide, cut: a.cut, onOpenEntity: a.onOpenEntity);

/// Asks before a jump from [context] (the sheet's, so the dialog sits over
/// it) and returns true once the reader is going; the sheet then closes.
typedef ConstellationsAskJump =
    Future<bool> Function(BuildContext context, GuideAnchor at);

/// Opens the Constellations sheet over the reader in the app's shared
/// stackable sheet, so it snaps, closes when dragged down, carries flings
/// into its lists and follows the Corners setting. A jump confirmed through
/// [onAskJump] closes the sheet. [theme] follows the reader's palette.
Future<void> showConstellationsSheet(
  BuildContext context, {
  required ValueListenable<GuideCut> state,
  required ConstellationsAskJump onAskJump,
  double? progress,
  DateTime? offlineSavedAt,
  ThemeData? theme,
}) {
  final sheetTheme = theme ?? Theme.of(context);
  // The shared handle strip paints in the theme the sheet route captured from
  // [context], the app's, not the reader's; the frame draws its own instead.
  return showStackableSheet<void>(
    context: context,
    initialChildSize: 0.6,
    maxChildSize: 0.9,
    builder: (ctx, scrollController) => Theme(
      data: sheetTheme,
      child: _ConstellationsFrame(
        child: ConstellationsSheet(
          state: state,
          progress: progress,
          offlineSavedAt: offlineSavedAt,
          scrollController: scrollController,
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

/// The sheet's body with its own navigator, so the character page and the
/// Sky open inside the sheet.
class ConstellationsSheet extends StatefulWidget {
  const ConstellationsSheet({
    super.key,
    required this.state,
    required this.onAskJump,
    this.progress,
    this.offlineSavedAt,
    this.scrollController,
    this.entityPageBuilder = _entityPage,
    this.skyBuilder = _skyPage,
  });

  /// The guide and its cut; a new guide arrives with its own cut.
  final ValueListenable<GuideCut> state;

  /// Every jump from the sheet, quote or section end.
  final void Function(BuildContext context, GuideAnchor at) onAskJump;
  final double? progress;
  final DateTime? offlineSavedAt;
  final ScrollController? scrollController;
  final Widget Function(ConstellationsEntityArgs) entityPageBuilder;
  final Widget Function(ConstellationsSkyArgs) skyBuilder;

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
    with SingleTickerProviderStateMixin {
  final _search = TextEditingController();
  late final _tabs = TabController(length: 4, vsync: this);

  // How many pages are open above this one in the sheet's navigator. The
  // sheet's scroll controller goes to the top page's list only: one
  // controller on several scroll views at once breaks the sheet's drag.
  final _top = ValueNotifier<int>(0);
  final _recuts = ValueNotifier<int>(0);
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
  late String _cutLabel;
  String _query = '';
  Map<GuideTab, List<GuideEntityView>> _rows = const {};
  List<(GuideRank, List<GuideEntityView>)> _people = const [];

  ConstellationsSheet get _sheet => widget.sheet;

  @override
  void initState() {
    super.initState();
    _sheet.state.addListener(_cutChanged);
    _search.addListener(_queryChanged);
    _tabs.addListener(_tabChanged);
    _top.addListener(_topChanged);
    _recut();
  }

  @override
  void dispose() {
    _sheet.state.removeListener(_cutChanged);
    _search.dispose();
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
    bool back = true,
  }) async {
    final depth = _top.value + 1;
    _top.value = depth;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _SheetPage(
          back: back,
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

  void _recut() {
    final (:guide, :cut) = _sheet.state.value;
    _guide = guide;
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
    _push(
      (controller) => _sheet.entityPageBuilder((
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
      )),
    );
  }

  void _askJump(GuideAnchor at) => _sheet.onAskJump(context, at);

  /// The Sky is a pan and zoom canvas: it takes no scroll controller, so its
  /// drags stay its own and the sheet moves from the handle.
  void _openSky() {
    _push(
      (_) => _sheet.skyBuilder((
        guide: _guide,
        cut: _cut,
        onOpenEntity: _openEntity,
      )),
      back: false,
    );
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
      child: Column(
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
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
            child: Row(
              children: [
                Icon(kConstellationsIcon, color: cs.primary, size: 22),
                const SizedBox(width: 8),
                Text(
                  kConstellationsTitle,
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600),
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
                              border: Border.all(color: cs.outlineVariant),
                              borderRadius: BorderRadius.circular(999),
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
                IconButton(
                  tooltip: _kSky,
                  onPressed: _openSky,
                  icon: const Icon(Icons.scatter_plot_outlined),
                ),
              ],
            ),
          ),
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
          if (_view.inThisSection.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _kInThisChapter,
                  style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _view.inThisSection.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final entry = _view.inThisSection[i];
                  return ActionChip(
                    label: Text(entry.displayName),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openEntity(entry.key),
                  );
                },
              ),
            ),
          ],
          TabBar(
            controller: _tabs,
            labelColor: cs.primary,
            unselectedLabelColor: cs.onSurfaceVariant,
            indicatorColor: cs.primary,
            tabs: [
              Tab(text: count(_kPeople, GuideTab.people)),
              Tab(text: count(_kPlaces, GuideTab.places)),
              Tab(text: count(_kTerms, GuideTab.terms)),
              const Tab(text: _kStory),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                for (final tab in GuideTab.values)
                  ConstellationsList(
                    entries: _rows[tab] ?? const [],
                    groups: tab == GuideTab.people ? _people : null,
                    chronicle: _chronicle,
                    view: _view,
                    newKeys: _newKeys,
                    searching: _query.isNotEmpty,
                    onOpen: _openEntity,
                    controller: _controllerFor(tab.index),
                  ),
                ConstellationsStory(
                  guide: _guide,
                  view: _view,
                  cut: _cut,
                  controller: _controllerFor(GuideTab.values.length),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A page pushed inside the sheet. The Sky brings its own back button.
class _SheetPage extends StatelessWidget {
  const _SheetPage({required this.child, this.back = true});

  final Widget child;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (!back) return Material(color: cs.surface, child: child);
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
