import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../services/fork/haptics.dart';

// Fork-owned: the Stats screen's All / Listening / Reading picker as a
// floating pill at the bottom, drawn like the Library's Series / Authors tabs
// (see FORK_NOTES.md).

/// Room the Stats list leaves below its last card so it scrolls clear of the pill.
const double forkStatsMediaPillClearance = 84;

class ForkStatsMediaPill extends StatelessWidget {
  const ForkStatsMediaPill({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  /// The picked option's value.
  final String value;

  /// Each option's value and label, in order.
  final List<({String value, String label})> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [for (final option in options) _pill(cs, option)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(ColorScheme cs, ({String value, String label}) option) {
    final active = option.value == value;
    return Semantics(
      button: true,
      selected: active,
      child: GestureDetector(
        onTap: active
            ? null
            : () {
                ForkHaptics.tap();
                onChanged(option.value);
              },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: active
                ? cs.primary.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            option.label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? cs.primary : cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
