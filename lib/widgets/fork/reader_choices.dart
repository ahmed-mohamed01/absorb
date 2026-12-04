import 'package:flutter/material.dart';

import '../../services/player_settings.dart';

// Fork-owned: the segmented choice the reader's settings sheet uses (an
// outlined row, the picked segment tinted with the accent, solid on e-ink),
// shared so the text to speech voice sheet and settings look the same.
// See FORK_NOTES.md.

Widget forkReaderChoices<T>({
  required ColorScheme colors,
  required T selected,
  required List<(T, String, Widget?)> choices,
  required ValueChanged<T> onSelected,
  // Sized to its labels and a little shorter, for a row beside a label.
  bool compact = false,
}) => SegmentedButton<T>(
  expandedInsets: compact ? null : EdgeInsets.zero,
  showSelectedIcon: false,
  selected: {selected},
  onSelectionChanged: (selection) => onSelected(selection.first),
  style: SegmentedButton.styleFrom(
    padding: compact
        ? const EdgeInsets.symmetric(horizontal: 12)
        : const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
    visualDensity: compact ? const VisualDensity(vertical: -3) : null,
    tapTargetSize: MaterialTapTargetSize.padded,
    iconSize: 16,
    foregroundColor: colors.onSurface,
    selectedForegroundColor: PlayerSettings.einkMode
        ? colors.surface
        : colors.onSurface,
    selectedBackgroundColor: PlayerSettings.einkMode
        ? colors.onSurface
        : colors.primary.withValues(alpha: 0.26),
    side: BorderSide(
      color: PlayerSettings.einkMode
          ? colors.outline
          : colors.onSurface.withValues(alpha: 0.26),
    ),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
  ),
  segments: [
    for (final (value, label, icon) in choices)
      ButtonSegment(
        value: value,
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              ExcludeSemantics(child: icon),
              const SizedBox(width: 3),
            ],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
  ],
);
