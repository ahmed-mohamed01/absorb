import 'package:flutter/material.dart';

import '../../services/fork/guide_chapters.dart';
import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_model.dart';
import '../../services/fork/story_guide_tie_types.dart';
import 'constellations_list.dart';

const _kTies = 'Ties';
const _kReadIn = 'Read in';

/// One row per other entity an entity has shown ties with.
typedef _TieRow = ({GuideEntityView other, String labels, GuideAnchor first});

/// The tie labels in plain words, saying what the other entity is to
/// [entity]: "Teaches Viv" when the other one acts or the tie reads both
/// ways, "Owned by Viv" (the type's reverse) when the entity acts. A type
/// with no reverse phrase reads as a sentence: "Viv rides in the car".
String constellationsTieLabels(
  GuideEntityView entity,
  GuideEntityView other,
  List<GuideTieView> ties,
) {
  final labels = <String>{};
  for (final tie in ties) {
    final type = guideTieType(tie.tie.type);
    final label = type?.label ?? tie.tie.label;
    final acts = tie.a == entity.key && type?.symmetric != true;
    final reverse = type?.reverse;
    labels.add(switch ((acts, reverse)) {
      (true, final String reverse) => '$reverse ${entity.displayName}',
      (true, null) => '${entity.displayName} $label ${other.displayName}',
      (false, _) => '$label ${entity.displayName}',
    });
  }
  final joined = labels.join(' · ');
  return joined.isEmpty
      ? joined
      : joined[0].toUpperCase() + joined.substring(1);
}

/// Ties as a sliver: initials, the other entity's name as a link and the tie
/// in plain words. A tapped row opens an info box with the newest visible
/// pair description and "Read in Chapter N" to the first visible quote; one
/// box is open at a time.
class ConstellationsTies extends StatefulWidget {
  const ConstellationsTies({
    super.key,
    required this.guide,
    required this.view,
    required this.entity,
    required this.pairText,
    required this.units,
    required this.onAskJump,
    required this.onOpenEntity,
  });

  final StoryGuide guide;
  final GuideView view;
  final GuideEntityView entity;

  /// By the other entity's shown key.
  final Map<String, String> pairText;
  final List<GuideUnit> units;
  final void Function(GuideAnchor at) onAskJump;
  final void Function(String entityKey) onOpenEntity;

  @override
  State<ConstellationsTies> createState() => _ConstellationsTiesState();
}

class _ConstellationsTiesState extends State<ConstellationsTies> {
  late List<_TieRow> _rows;
  String? _open;

  @override
  void initState() {
    super.initState();
    _rows = _build();
  }

  @override
  void didUpdateWidget(ConstellationsTies old) {
    super.didUpdateWidget(old);
    if (old.view != widget.view || old.entity.key != widget.entity.key) {
      _rows = _build();
      if (!_rows.any((row) => row.other.key == _open)) _open = null;
    }
  }

  List<_TieRow> _build() {
    final key = widget.entity.key;
    final byOther = <String, List<GuideTieView>>{};
    for (final tie in widget.view.tiesByEntity[key] ?? const []) {
      byOther.putIfAbsent(tie.a == key ? tie.b : tie.a, () => []).add(tie);
    }
    final rows = <_TieRow>[];
    for (final MapEntry(key: otherKey, value: ties) in byOther.entries) {
      final other = widget.view.byKey[otherKey];
      if (other == null) continue;
      GuideAnchor? first;
      for (final tie in ties) {
        for (final quote in tie.visibleQuotes) {
          if (first == null || quote.compareTo(first) < 0) first = quote;
        }
      }
      if (first == null) continue;
      rows.add((
        other: other,
        labels: constellationsTieLabels(widget.entity, other, ties),
        first: first,
      ));
    }
    return rows..sort((x, y) => x.first.compareTo(y.first));
  }

  void _toggle(String key) => setState(() => _open = _open == key ? null : key);

  @override
  Widget build(BuildContext context) {
    if (_rows.isEmpty) return const SliverToBoxAdapter();
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 24, bottom: 4),
            child: Text(_kTies, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        SliverList.builder(
          itemCount: _rows.length,
          itemBuilder: (context, i) => _row(context, _rows[i]),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, _TieRow row) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final key = row.other.key;
    final open = _open == key;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.outlineVariant)),
          ),
          child: InkWell(
            onTap: () => _toggle(key),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: colors.secondaryContainer,
                    child: Text(
                      constellationsInitials(row.other.displayName),
                      style: text.labelLarge?.copyWith(
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          container: true,
                          button: true,
                          link: true,
                          child: GestureDetector(
                            onTap: () => widget.onOpenEntity(key),
                            child: Text(
                              row.other.displayName,
                              style: text.bodyLarge?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                                decorationColor: colors.primary.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          row.labels,
                          style: text.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    open ? Icons.expand_less : Icons.expand_more,
                    color: open ? colors.primary : colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) _info(context, row),
      ],
    );
  }

  Widget _info(BuildContext context, _TieRow row) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pair = widget.pairText[row.other.key];
    final chapter = guideChapter(
      widget.guide,
      widget.units,
      row.first,
      long: true,
    );
    return Container(
      margin: const EdgeInsets.only(left: 46, bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pair != null) Text(pair, style: theme.textTheme.bodyMedium),
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => widget.onAskJump(row.first),
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_outward, size: 16),
            label: Text('$_kReadIn $chapter'),
          ),
        ],
      ),
    );
  }
}
