import 'package:flutter/material.dart';

import '../../services/fork/display_text.dart';
import '../../services/fork/chronicle_cut.dart';
import '../../services/fork/guide_chapters.dart';
import '../../services/fork/guide_rank.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';

export '../../services/fork/guide_chapters.dart' show constellationsChipSection;

const _kNewTag = 'NEW';
const _kNothingYet = 'Nothing here yet.';
const _kNoMatch = 'No names match.';

const constellationsRankLabels = {
  GuideRank.main: 'Main',
  GuideRank.supporting: 'Supporting',
  GuideRank.mentioned: 'Mentioned',
};

/// The chapter section [s] is in: the nearest title at or before it. Null
/// when no section up to [s] has one, so no chapter number is invented.
String? constellationsSectionLabel(StoryGuide guide, int s) =>
    guideChapterTitle(guide, s);

final _cutPercent = RegExp(r' · \d+%$');

/// The cut label as one line whose " · NN%" tail never gets ellipsized; only
/// the chapter part before it does.
class ConstellationsCutText extends StatelessWidget {
  const ConstellationsCutText(this.label, {super.key, this.style});

  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final tail = _cutPercent.firstMatch(label);
    if (tail == null) {
      return Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            label.substring(0, tail.start),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        Text(tail[0]!, maxLines: 1, style: style),
      ],
    );
  }
}

const _kArticles = {'the', 'a', 'an'};

/// Up to two letters for an entry's circle, skipping leading articles.
String constellationsInitials(String name) {
  final words = name
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && RegExp(r'\w').hasMatch(w[0]))
      .toList();
  while (words.length > 1 && _kArticles.contains(words.first.toLowerCase())) {
    words.removeAt(0);
  }
  if (words.isEmpty) return '?';
  return words.take(2).map((w) => w[0].toUpperCase()).join();
}

/// Whether [query] (lower case, trimmed) matches a name the cut shows.
bool constellationsNameMatches(GuideEntityView entry, String query) {
  if (query.isEmpty) return true;
  if (entry.displayName.toLowerCase().contains(query)) return true;
  return entry.shownNames.any((n) => n.text.toLowerCase().contains(query));
}

String constellationsTiesLabel(int n) => n == 1 ? '1 tie' : '$n ties';

/// One tab's rows: initials, name, NEW mark, newest line and tie count.
class ConstellationsList extends StatelessWidget {
  const ConstellationsList({
    super.key,
    required this.entries,
    required this.view,
    required this.newKeys,
    required this.searching,
    required this.onOpen,
    this.controller,
    this.groups,
    this.chronicle = const {},
  });

  /// When set, the rows come from these groups under a header each, and
  /// [entries] only says whether the tab is empty.
  final List<(GuideRank, List<GuideEntityView>)>? groups;
  final Map<String, ChronicleView> chronicle;
  final List<GuideEntityView> entries;
  final GuideView view;
  final Set<String> newKeys;
  final bool searching;
  final ValueChanged<String> onOpen;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      final cs = Theme.of(context).colorScheme;
      return ListView(
        controller: controller,
        primary: false,
        padding: const EdgeInsets.all(32),
        children: [
          Text(
            searching ? _kNoMatch : _kNothingYet,
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ],
      );
    }
    final grouped = groups;
    final items = <Object>[
      if (grouped == null || grouped.length < 2)
        ...entries
      else
        for (final (rank, rows) in grouped) ...[rank, ...rows],
    ];
    return ListView.builder(
      controller: controller,
      primary: false,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final item = items[i];
        if (item is GuideRank)
          return _RankHeader(label: constellationsRankLabels[item]!);
        final entry = item as GuideEntityView;
        return ConstellationsRow(
          entry: entry,
          isNew: newKeys.contains(entry.key),
          ties: view.tiesByEntity[entry.key]?.length ?? 0,
          about: switch (chronicle[entry.key]?.about) {
            final text? => tidyLine(text),
            null => null,
          },
          onTap: () => onOpen(entry.key),
        );
      },
    );
  }
}

class _RankHeader extends StatelessWidget {
  const _RankHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: cs.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class ConstellationsRow extends StatelessWidget {
  const ConstellationsRow({
    super.key,
    required this.entry,
    required this.isNew,
    required this.ties,
    required this.onTap,
    this.about,
  });

  /// The row's subtitle when the chronicle has one.
  final String? about;

  final GuideEntityView entry;
  final bool isNew;
  final int ties;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final line = about ?? entry.latestLine?.text;
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: cs.secondaryContainer,
        foregroundColor: cs.onSecondaryContainer,
        child: Text(
          constellationsInitials(entry.displayName),
          style: tt.labelLarge?.copyWith(color: cs.onSecondaryContainer),
        ),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              entry.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (isNew) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: cs.primary,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                _kNewTag,
                style: tt.labelSmall?.copyWith(
                  color: cs.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: line == null
          ? null
          : Text(line, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ties > 0)
            Text(
              constellationsTiesLabel(ties),
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
        ],
      ),
    );
  }
}
