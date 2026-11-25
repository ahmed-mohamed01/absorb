// Fork-owned: the Sheet opening choice in Settings > Appearance, and what
// widgets/stackable_sheet.dart asks of it. See FORK_NOTES.md.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/fork/fork_settings.dart';
import '../../services/fork/sheet_opening.dart';
import '../../services/player_settings.dart';
import 'motion.dart';

/// Whether the sheet about to open should grow out of what was tapped.
bool get forkSheetGrowsNow =>
    forkSheetGrows(ForkSettings.sheetOpening, eink: PlayerSettings.einkMode);

/// The Appearance row: Slide (the fork's spring) or Grow from cover.
class ForkSheetOpeningTile extends StatefulWidget {
  /// Settings' own e-ink switch, so the row follows it at once.
  final bool eink;
  const ForkSheetOpeningTile({super.key, required this.eink});

  @override
  State<ForkSheetOpeningTile> createState() => _ForkSheetOpeningTileState();
}

class _ForkSheetOpeningTileState extends State<ForkSheetOpeningTile> {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final eink = widget.eink;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sheet opening', style: tt.bodyLarge),
          const SizedBox(height: 2),
          Text(
            eink
                ? 'E-ink mode always slides sheets up'
                : 'How book and series sheets open from a cover',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ForkSheetOpening>(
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
                for (final o in ForkSheetOpening.values)
                  ButtonSegment(
                    value: o,
                    label: Text(forkSheetOpeningLabels[o]!, maxLines: 1),
                  ),
              ],
              selected: {ForkSettings.sheetOpening},
              onSelectionChanged: eink
                  ? null
                  : (v) {
                      HapticFeedback.selectionClick();
                      // Takes the choice at once; the save follows.
                      unawaited(ForkSettings.setSheetOpening(v.first));
                      setState(() {});
                    },
            ),
          ),
        ],
      ),
    );
  }
}

/// The sheet route's animation: the fork's spring, or the default for e-ink
/// and for a sheet growing out of a cover, which follows upstream's timing.
AnimationStyle? forkSheetAnimation({required bool growing}) =>
    forkSheetSprings(eink: PlayerSettings.einkMode, growing: growing)
    ? Motion.sheet
    : null;
