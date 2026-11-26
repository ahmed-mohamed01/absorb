import 'package:flutter/material.dart';

import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/guide_chapters.dart';
import '../../services/fork/guide_rank.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import '../../services/fork/story_guide_tie_types.dart';
import 'constellations_abilities.dart';
import 'constellations_family.dart';
import 'constellations_linked_text.dart';
import 'constellations_list.dart';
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
const _whoTheyAre = 'Who they are';
const _whatItIs = 'What it is';
const _now = 'Now';
const _lastSeenIn = 'Last seen in';
const _earlier = 'Earlier';
const _asOf = 'As of';
const _storySoFar = 'Story so far';
const _inTheStory = 'In the story';
const _familyGroup = 'family';
const _bookKnowledge = 'From Book Knowledge';
const _oftenWith = 'Often with';
const _coversUpTo = 'Book Knowledge covers up to';

/// An entity's page at the cut: kind and rank, name, other names, the intro
/// card with its "Now" line, the abilities card, the timeline, Family, ties
/// and Book Knowledge links. Every jump goes through [onAskJump].
class ConstellationsEntityPage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final entity = view.byKey[entityKey];
    if (entity == null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(_notMet, style: text.bodyMedium),
      );
    }

    final page = chronicle;
    final person = entity.kind == 'character';
    final about = page == null ? entity.latestLine?.text : page.about;
    final now = page?.now;
    final abilities = person ? page?.abilities : null;
    final timeline = page?.timeline ?? const <ChronicleEntry>[];
    final coverage = page?.coverageLabel;
    final family = [
      for (final tie in view.tiesByEntity[entityKey] ?? const <GuideTieView>[])
        if (guideTieType(tie.tie.type)?.group == _familyGroup) tie,
    ];
    final links = view.linksByEntity[entityKey] ?? const <GuideLinkView>[];
    final aliases = {
      for (final name in entity.shownNames)
        if (name.text != entity.displayName) name.text,
    };
    final kind = switch (entity.kind) {
      'character' => _character,
      'place' => _place,
      'group' => _group,
      'event' => _event,
      'object' => _object,
      'idea' => _idea,
      _ => _term,
    };
    final rankLabel = rank == null ? null : constellationsRankLabels[rank];
    final detailStyle = text.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return Material(
      color: colors.surface,
      child: CustomScrollView(
        key: ValueKey(entityKey),
        controller: controller,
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
                          if (cutLabel.isNotEmpty)
                            ConstellationsCutText(cutLabel, style: detailStyle),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        entity.displayName,
                        style: text.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (aliases.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '$_also ${aliases.join(', ')}',
                            style: text.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      if (about != null) ...[
                        const SizedBox(height: 16),
                        _intro(
                          context,
                          person ? _whoTheyAre : _whatItIs,
                          about,
                          now == about ? null : now,
                          page?.lastSeenChapter,
                          guide.chronicle == null
                              ? entity.earlierLines
                              : const [],
                        ),
                      ],
                      if (abilities != null) ...[
                        const SizedBox(height: 12),
                        ConstellationsAbilities(
                          snapshot: abilities,
                          newItems: page!.newAbilities,
                          asOf: guideChapter(guide, units, abilities.through),
                        ),
                      ],
                    ],
                  ),
                ),
                if (timeline.any((entry) => entry.note != null))
                  ConstellationsTimeline(
                    title: person ? _storySoFar : _inTheStory,
                    guide: guide,
                    view: view,
                    entityKey: entityKey,
                    timeline: timeline,
                    coverageNote: coverage == null
                        ? null
                        : '$_coversUpTo $coverage',
                    currentUnit: currentUnit,
                    onAskJump: onAskJump,
                    onOpenEntity: onOpenEntity,
                  ),
                if (family.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: ConstellationsFamily(
                        entity: entity,
                        byKey: view.byKey,
                        ties: family,
                        onOpenEntity: onOpenEntity,
                      ),
                    ),
                  ),
                ConstellationsTies(
                  guide: guide,
                  view: view,
                  entity: entity,
                  pairText: page?.pairText ?? const {},
                  units: units,
                  onAskJump: onAskJump,
                  onOpenEntity: onOpenEntity,
                ),
                if (links.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 20, bottom: 8),
                      child: Text(
                        _bookKnowledge,
                        style: text.titleMedium?.copyWith(
                          color: colors.tertiary,
                        ),
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: links.length,
                    itemBuilder: (context, index) {
                      final link = links[index];
                      final other =
                          view.byKey[link.a == entityKey ? link.b : link.a];
                      if (other == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: CustomPaint(
                          foregroundPainter: WatchlistDashedBorder(
                            color: colors.tertiary,
                          ),
                          child: ListTile(
                            title: Text('$_oftenWith ${other.displayName}'),
                            textColor: colors.tertiary,
                            iconColor: colors.tertiary,
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => onOpenEntity(other.key),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _intro(
    BuildContext context,
    String title,
    String about,
    String? now,
    String? lastSeenChapter,
    List<GuideLine> earlier,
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
            ConstellationsLinkedText(
              text: about,
              view: view,
              selfKey: entityKey,
              style: text.bodyLarge,
              onOpenEntity: onOpenEntity,
            ),
            if (lastSeenChapter != null) ...[
              const SizedBox(height: 10),
              Text('$_lastSeenIn $lastSeenChapter', style: text.bodyMedium),
            ] else if (now != null) ...[
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: colors.primary, width: 3),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _now,
                        style: text.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      ConstellationsLinkedText(
                        text: now,
                        view: view,
                        selfKey: entityKey,
                        style: text.bodyMedium,
                        onOpenEntity: onOpenEntity,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (earlier.isNotEmpty)
              ExpansionTile(
                key: ValueKey((entityKey, _earlier)),
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: Text(_earlier, style: text.labelLarge),
                children: [
                  for (final line in earlier)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (constellationsSectionLabel(guide, line.through.s)
                              case final chapter?) ...[
                            Text(
                              '$_asOf $chapter',
                              style: text.labelMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                          ],
                          Text(line.text, style: text.bodyMedium),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
