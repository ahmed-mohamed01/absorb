import 'package:flutter/material.dart';

import '../../services/fork/story_guide_cut.dart';
import '../../services/fork/story_guide_tie_types.dart';

const _family = 'Family';

class ConstellationsFamily extends StatelessWidget {
  const ConstellationsFamily({
    super.key,
    required this.entity,
    required this.byKey,
    required this.ties,
    required this.onOpenEntity,
  });

  final GuideEntityView entity;
  final Map<String, GuideEntityView> byKey;
  final List<GuideTieView> ties;
  final void Function(String entityKey) onOpenEntity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Each relative with what they are to this person, in tiers by
    // generation; a second tie to the same person adds to its role.
    final above = <GuideEntityView, List<String>>{};
    final beside = <GuideEntityView, List<String>>{};
    final below = <GuideEntityView, List<String>>{};
    for (final tie in ties) {
      final outgoing = tie.a == entity.key;
      final other = byKey[outgoing ? tie.b : tie.a];
      if (other == null) continue;
      final tier = switch (tie.tie.type) {
        'parent_of' || 'grandparent_of' => outgoing ? below : above,
        _ => beside,
      };
      final role = familyRole(tie.tie.type, outgoing: outgoing);
      final roles = tier.putIfAbsent(other, () => []);
      if (role != null && !roles.contains(role)) roles.add(role);
    }
    Widget relatives(Map<GuideEntityView, List<String>> tier) =>
        _row([for (final e in tier.entries) _relative(theme, e.key, e.value)]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_family, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (above.isNotEmpty) ...[relatives(above), _link(theme)],
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: _row([
            Chip(
              label: Text(entity.label),
              backgroundColor: theme.colorScheme.secondaryContainer,
              labelStyle: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
            for (final e in beside.entries) _relative(theme, e.key, e.value),
          ]),
        ),
        if (below.isNotEmpty) ...[_link(theme), relatives(below)],
      ],
    );
  }

  Widget _row(Iterable<Widget> children) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: children.toList(),
  );

  /// The line between generations.
  Widget _link(ThemeData theme) => Center(
    child: Container(
      width: 1.5,
      height: 14,
      color: theme.colorScheme.outlineVariant,
    ),
  );

  Widget _relative(
    ThemeData theme,
    GuideEntityView other,
    List<String> roles,
  ) => ActionChip(
    label: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(other.label),
        if (roles.isNotEmpty)
          Text(
            roles.join(', '),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    ),
    onPressed: () => onOpenEntity(other.key),
  );
}
