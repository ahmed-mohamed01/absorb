import 'package:flutter/material.dart';

import '../../services/fork/story_guide_cut.dart';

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
    final above = <GuideEntityView>{};
    final beside = <GuideEntityView>{};
    final below = <GuideEntityView>{};
    for (final tie in ties) {
      final outgoing = tie.a == entity.key;
      final other = byKey[outgoing ? tie.b : tie.a];
      if (other == null) continue;
      final tier = switch (tie.tie.type) {
        'parent_of' || 'grandparent_of' => outgoing ? below : above,
        _ => beside,
      };
      tier.add(other);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_family, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (above.isNotEmpty) _row(above.map(_relative)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: _row([
            Chip(
              label: Text(entity.displayName),
              backgroundColor: theme.colorScheme.secondaryContainer,
              labelStyle: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
            ...beside.map(_relative),
          ]),
        ),
        if (below.isNotEmpty) _row(below.map(_relative)),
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

  Widget _relative(GuideEntityView other) => ActionChip(
    label: Text(other.displayName),
    onPressed: () => onOpenEntity(other.key),
  );
}
