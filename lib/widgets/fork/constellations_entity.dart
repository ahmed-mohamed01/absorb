import 'package:flutter/material.dart';

import '../../services/fork/display_text.dart';
import '../../services/fork/folded_list.dart';
import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/guide_chapters.dart';
import '../../services/fork/guide_rank.dart';
import '../../services/fork/profile_card.dart';
import '../../services/fork/profile_prefs.dart';
import '../../services/fork/profile_sections.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import '../../services/fork/story_guide_tie_types.dart';
import 'constellations_family.dart';
import 'constellations_linked_text.dart';
import 'constellations_list.dart';
import 'constellations_profile.dart';
import 'constellations_ties.dart';
import 'constellations_timeline.dart';
import 'watchlist_cover_badges.dart';

const _notMet = 'Not met yet';
const _character = 'Character';
const _place = 'Place';
const _group = 'Group';
const _event = 'Event';
const _object = 'Object';
const _idea = 'Idea';
const _term = 'Term';
const _also = 'Also';
const _showFewerNames = 'Show fewer';
const _whoTheyAre = 'Who they are';
const _whatItIs = 'What it is';
const _now = 'Now';
const _lastSeenIn = 'Last seen in';
const _storySoFar = 'Story so far';
const _inTheStory = 'In the story';
const _familyGroup = 'family';
const _bookKnowledge = 'From Book Knowledge';
const _oftenWith = 'Often with';
const _coversUpTo = 'Book Knowledge covers up to';
const _traits = 'Traits';
const _details = 'Details';
const _keyPoints = 'Key points';
const _timelineTab = 'Timeline';
const _whereItComesUp = 'Where it comes up';
const _tiesTab = 'Ties';
const _related = 'Related';

String _moreInTimeline(int n) => '$n more in the timeline';

/// An entry's summary at the cut, as its page and the reader's From book
/// show it: kind label, other names, what it is, the Now line, and the
/// labelled sections an older Plus build wrote into the profile.
typedef GuideEntrySummary = ({
  String kind,
  Set<String> aliases,
  String? about,
  String? now,
  List<(String, String)> sections,
});

/// The summary of the shown entry [key], with its [chronicle] page as the
/// cut shows it; null when the cut does not show it.
GuideEntrySummary? guideEntrySummary(
  GuideView view,
  String key,
  ChronicleView? chronicle,
) {
  final entity = view.byKey[key];
  if (entity == null) return null;
  final card = view.cards[key];
  final profile = switch (chronicle == null
      ? entity.latestLine?.text
      : chronicle.about) {
    final text? => tidyLine(text),
    null => null,
  };
  // Older plus builds write Now and labelled sections into the profile
  // itself; a chronicle's own Now line wins over the inline one.
  final parts = card != null || profile == null ? null : splitProfile(profile);
  final about = switch (card?.intro) {
    final intro? => tidyLine(intro.text),
    // The card's intro has ended: the entity's own line is what the
    // server held back for it, so nothing shows.
    null when card?.hasIntro ?? false => null,
    null => parts == null || parts.intro.isEmpty ? profile : parts.intro,
  };
  return (
    kind: switch (entity.kind) {
      'character' => _character,
      'place' => _place,
      'group' => _group,
      'event' => _event,
      'object' => _object,
      'idea' => _idea,
      _ => _term,
    },
    aliases: {
      for (final name in entity.shownNames)
        if (name.text != entity.displayName) name.text,
    },
    about: about,
    now: card?.now?.text ?? chronicle?.now ?? parts?.now,
    sections: parts?.sections ?? const [],
  );
}

/// The entry page's tabs under the summary; the last one picked is kept.
enum _EntryTab { traits, timeline, ties }

/// An entity's page at the cut: kind and rank, name, other names, and the
/// summary card with its Now line; under it the Traits, Timeline and Ties
/// tabs. A Plus card fills Traits; older guides fill it from the profile's
/// labelled sections and the chronicle's abilities. Every jump goes through
/// [onAskJump].
class ConstellationsEntityPage extends StatefulWidget {
  const ConstellationsEntityPage({
    super.key,
    required this.guide,
    required this.view,
    required this.entityKey,
    required this.cutLabel,
    required this.onAskJump,
    required this.onOpenEntity,
    this.chronicle,
    this.rank,
    this.currentUnit,
    this.units = const [],
    this.controller,
  });

  final StoryGuide guide;
  final GuideView view;
  final String entityKey;
  final String cutLabel;

  /// The entity's chronicle page as the cut shows it.
  final ChronicleView? chronicle;

  /// Null outside the People tab.
  final GuideRank? rank;

  /// `readerUnit` at the cut; no "You are here" row when null.
  final ReaderUnit? currentUnit;

  /// `guideUnits` at the cut, for chapter labels.
  final List<GuideUnit> units;
  final void Function(GuideAnchor at) onAskJump;
  final void Function(String entityKey) onOpenEntity;

  /// The sheet's scroll controller while this page is on top, so a drag at
  /// the top of the page moves the sheet; null while another page covers it.
  final ScrollController? controller;

  @override
  State<ConstellationsEntityPage> createState() =>
      _ConstellationsEntityPageState();
}

class _ConstellationsEntityPageState extends State<ConstellationsEntityPage> {
  /// Every other name shows, not the first [kNamesShown].
  bool _allNames = false;

  @override
  void initState() {
    super.initState();
    ProfilePrefs.load();
  }

  String _chapterOf(int s) => guideSectionChapter(widget.guide, s);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final view = widget.view;
    final entityKey = widget.entityKey;
    final entity = view.byKey[entityKey];
    if (entity == null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(_notMet, style: text.bodyMedium),
      );
    }

    final page = widget.chronicle;
    final person = entity.kind == 'character';
    final nonfiction = widget.guide.nonfiction;
    final card = view.cards[entityKey];
    final summary = guideEntrySummary(view, entityKey, page)!;
    final about = summary.about;
    final cardNow = card?.now;
    final now = summary.now;
    final abilities = person && !_hasSkills(card) ? page?.abilities : null;
    final timeline = page?.timeline ?? const <ChronicleEntry>[];
    final coverage = page?.coverageLabel;
    final family = [
      for (final tie in view.tiesByEntity[entityKey] ?? const <GuideTieView>[])
        if (guideTieType(tie.tie.type)?.group == _familyGroup) tie,
    ];
    final ties = view.tiesByEntity[entityKey] ?? const <GuideTieView>[];
    final links = view.linksByEntity[entityKey] ?? const <GuideLinkView>[];
    final aliases = summary.aliases;
    final kind = summary.kind;
    final rankLabel = widget.rank == null
        ? null
        : constellationsRankLabels[widget.rank];
    final detailStyle = text.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final sections = [
      ...?card?.sections,
      if (abilities != null) abilitiesSection(abilities),
    ];
    final texts = <ProfileText>[
      ...?card?.texts,
      for (final (label, body) in summary.sections)
        (id: 'profile:$label', label: label, text: body, s: 0),
    ];

    final tabs = [
      if (sections.isNotEmpty || texts.isNotEmpty) _EntryTab.traits,
      if (timeline.any((entry) => entry.note != null)) _EntryTab.timeline,
      if (ties.isNotEmpty || links.isNotEmpty) _EntryTab.ties,
    ];

    String tabLabel(_EntryTab tab) => switch (tab) {
      _EntryTab.traits =>
        nonfiction
            ? _keyPoints
            : person
            ? _traits
            : _details,
      _EntryTab.timeline => nonfiction ? _whereItComesUp : _timelineTab,
      _EntryTab.ties => nonfiction ? _related : _tiesTab,
    };

    List<Widget> tabSlivers(_EntryTab tab) => switch (tab) {
      _EntryTab.traits => [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstellationsProfile(
                sections: sections,
                texts: texts,
                chapterOf: _chapterOf,
                onOpenEntity: widget.onOpenEntity,
                view: view,
                selfKey: entityKey,
                onPeek: widget.onAskJump,
              ),
            ],
          ),
        ),
      ],
      _EntryTab.timeline => [
        ConstellationsTimeline(
          title: person ? _storySoFar : _inTheStory,
          guide: widget.guide,
          view: view,
          entityKey: entityKey,
          timeline: timeline,
          coverageNote: coverage == null ? null : '$_coversUpTo $coverage',
          currentUnit: widget.currentUnit,
          onAskJump: widget.onAskJump,
          onOpenEntity: widget.onOpenEntity,
        ),
      ],
      _EntryTab.ties => [
        if (family.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 24),
              child: ConstellationsFamily(
                entity: entity,
                byKey: view.byKey,
                ties: family,
                onOpenEntity: widget.onOpenEntity,
              ),
            ),
          ),
        ConstellationsTies(
          guide: widget.guide,
          view: view,
          entity: entity,
          pairText: page?.pairText ?? const {},
          units: widget.units,
          onAskJump: widget.onAskJump,
          onOpenEntity: widget.onOpenEntity,
        ),
        if (links.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 20, bottom: 8),
              child: Text(
                _bookKnowledge,
                style: text.titleMedium?.copyWith(color: colors.tertiary),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: links.length,
            itemBuilder: (context, index) {
              final link = links[index];
              final other = view.byKey[link.a == entityKey ? link.b : link.a];
              if (other == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CustomPaint(
                  foregroundPainter: WatchlistDashedBorder(
                    color: colors.tertiary,
                  ),
                  child: ListTile(
                    title: Text('$_oftenWith ${other.label}'),
                    textColor: colors.tertiary,
                    iconColor: colors.tertiary,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => widget.onOpenEntity(other.key),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    };

    return Material(
      color: colors.surface,
      child: ValueListenableBuilder<String?>(
        valueListenable: ProfilePrefs.tab,
        builder: (context, saved, _) {
          final selected = tabs.firstWhere(
            (tab) => tab.name == saved,
            orElse: () => tabs.isEmpty ? _EntryTab.traits : tabs.first,
          );
          return CustomScrollView(
            key: ValueKey(entityKey),
            controller: widget.controller,
            primary: false,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Text(
                                rankLabel == null ? kind : '$kind · $rankLabel',
                                style: text.labelLarge?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (widget.cutLabel.isNotEmpty)
                                ConstellationsCutText(
                                  widget.cutLabel,
                                  style: detailStyle,
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            entity.label,
                            style: text.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (aliases.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: _otherNames(text, colors, aliases),
                            ),
                          if (about != null || now != null) ...[
                            const SizedBox(height: 16),
                            _intro(
                              context,
                              person ? _whoTheyAre : _whatItIs,
                              about,
                              card?.role,
                              now == about ? null : now,
                              cardNow,
                              cardNow == null ? page?.lastSeenChapter : null,
                              tabs.contains(_EntryTab.timeline),
                            ),
                          ],
                          if (tabs.length > 1)
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<_EntryTab>(
                                  showSelectedIcon: false,
                                  style: ButtonStyle(
                                    visualDensity: VisualDensity.compact,
                                    shape: WidgetStatePropertyAll(
                                      RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                  segments: [
                                    for (final tab in tabs)
                                      ButtonSegment(
                                        value: tab,
                                        label: Text(tabLabel(tab)),
                                      ),
                                  ],
                                  selected: {selected},
                                  onSelectionChanged: (v) =>
                                      ProfilePrefs.setTab(v.first.name),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (tabs.isNotEmpty) ...tabSlivers(selected),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Also and the other names, folded past [kNamesShown] behind a toggle,
  /// as BookOrbit's entry sheet does.
  Widget _otherNames(TextTheme text, ColorScheme colors, Set<String> aliases) {
    final all = aliases.toList();
    final shown = _allNames ? all : foldedList(all, kNamesShown);
    final hidden = all.length - shown.length;
    final line = Text(
      '$_also ${shown.join(', ')}',
      style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
    );
    if (hidden == 0 && !_allNames) return line;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        line,
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: () => setState(() => _allNames = !_allNames),
          child: Text(_allNames ? _showFewerNames : moreNamesLabel(hidden)),
        ),
      ],
    );
  }

  static bool _hasSkills(ProfileCard? card) =>
      card?.sections.any((s) => s.id == 'skills') ?? false;

  Widget _intro(
    BuildContext context,
    String title,
    String? about,
    String? role,
    String? now,
    ProfileNow? cardNow,
    String? lastSeenChapter,
    bool hasTimeline,
  ) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    return Card(
      color: colors.surfaceContainer,
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: text.labelMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            if (about != null)
              ConstellationsLinkedText(
                text: about,
                view: widget.view,
                selfKey: widget.entityKey,
                style: text.bodyLarge,
                onOpenEntity: widget.onOpenEntity,
              ),
            if (role != null) ...[
              const SizedBox(height: 8),
              ConstellationsLinkedText(
                text: '$_inTheStory: ${tidyLine(role)}',
                view: widget.view,
                selfKey: widget.entityKey,
                style: text.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                onOpenEntity: widget.onOpenEntity,
              ),
            ],
            if (lastSeenChapter != null) ...[
              const SizedBox(height: 10),
              Text('$_lastSeenIn $lastSeenChapter', style: text.bodyMedium),
            ] else if (now != null || cardNow != null) ...[
              if (about != null) const SizedBox(height: 12),
              _nowBlock(context, now, cardNow, hasTimeline),
            ],
          ],
        ),
      ),
    );
  }

  /// Now, inside the summary card: the latest line, then the newest events,
  /// on a faint primary tint behind the bar as BookOrbit's `bg-primary/10`.
  /// [hasTimeline]: the Timeline tab shows, so the events left out can
  /// point there.
  Widget _nowBlock(
    BuildContext context,
    String? now,
    ProfileNow? cardNow,
    bool hasTimeline,
  ) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    final events = cardNow?.events ?? const [];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.1),
        border: Border(left: BorderSide(color: colors.primary, width: 3)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                text: _now,
                children: [
                  if (cardNow != null)
                    TextSpan(
                      text: ' · ${_chapterOf(cardNow.s)}',
                      style: const TextStyle(fontWeight: FontWeight.w400),
                    ),
                ],
              ),
              style: text.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            if (now != null)
              ConstellationsLinkedText(
                text: tidyLine(now),
                view: widget.view,
                selfKey: widget.entityKey,
                style: text.bodyMedium,
                onOpenEntity: widget.onOpenEntity,
              ),
            for (final event in events)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 8),
                      child: Container(
                        width: 4,
                        height: 4,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: ConstellationsLinkedText(
                        text: tidyLine(event.text),
                        view: widget.view,
                        selfKey: widget.entityKey,
                        style: text.bodyMedium,
                        onOpenEntity: widget.onOpenEntity,
                      ),
                    ),
                  ],
                ),
              ),
            if (hasTimeline && (cardNow?.more ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _moreInTimeline(cardNow!.more),
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
