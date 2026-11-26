import 'package:flutter/material.dart';

import '../../services/fork/story_guide_model.dart';

const _kTitle = 'Abilities and stats';
const _kAsOf = 'as of';
const _kNew = 'new';

/// Row label per ability group, in the card's order.
const _kGroups = [
  ('path', 'Path'),
  ('class', 'Class'),
  ('level', 'Level'),
  ('spell', 'Spells'),
  ('skill', 'Skills'),
  ('trait', 'Traits'),
  ('stat', 'Stats'),
  ('gear', 'Gear'),
  ('other', 'Other'),
];

/// The newest visible abilities snapshot: one row per group, a "new" chip on
/// items first stated in the snapshot's unit, and the unit it is as of.
class ConstellationsAbilities extends StatelessWidget {
  const ConstellationsAbilities({
    super.key,
    required this.snapshot,
    required this.newItems,
    required this.asOf,
  });

  final AbilitiesSnapshot snapshot;
  final Set<String> newItems;

  /// The snapshot's chapter label ("Ch 14").
  final String asOf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final byGroup = <String, List<AbilityItem>>{};
    for (final item in snapshot.items) {
      byGroup.putIfAbsent(item.group, () => []).add(item);
    }
    final rows = [
      for (final (group, label) in _kGroups)
        if (byGroup[group] case final items?) (label, items),
    ];
    final muted = text.labelMedium?.copyWith(color: colors.onSurfaceVariant);

    return Card(
      color: colors.surfaceContainer,
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(_kTitle, style: muted)),
                Text('$_kAsOf $asOf', style: muted),
              ],
            ),
            const SizedBox(height: 4),
            for (final (i, (label, items)) in rows.indexed)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(top: BorderSide(color: colors.outlineVariant)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 72,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(label, style: muted),
                        ),
                      ),
                      Expanded(child: _items(context, items)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _items(BuildContext context, List<AbilityItem> items) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Text.rich(
      TextSpan(
        children: [
          for (final (i, item) in items.indexed) ...[
            if (i > 0) const TextSpan(text: ', '),
            TextSpan(
              text: item.detail == null
                  ? item.name
                  : '${item.name} (${item.detail})',
            ),
            if (newItems.contains(item.name))
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.primary),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _kNew,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
      style: theme.textTheme.bodyMedium,
    );
  }
}
