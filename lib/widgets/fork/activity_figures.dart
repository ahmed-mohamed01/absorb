import 'package:flutter/material.dart';

// Fork-owned: the Stats screen's Activity section without a box per number:
// the streak on one centred line with its best and the last seven days as
// dots, as BookOrbit's Reading Streak card has them, then the other figures
// as plain centred numbers, four to a row (see FORK_NOTES.md).

/// One number and what it counts. [onTap] opens more about it.
typedef ForkActivityFigure = ({String value, String label, VoidCallback? onTap});

class ForkActivityFigures extends StatelessWidget {
  const ForkActivityFigures({
    super.key,
    required this.streak,
    required this.best,
    required this.lastSevenDays,
    required this.figures,
    this.footer,
  });

  /// Days in the current and the longest streak.
  final int streak;
  final int best;

  /// Whether each of the last seven days had any time, oldest first, today last.
  final List<bool> lastSevenDays;
  final List<ForkActivityFigure> figures;

  /// Shown centred under the figures, such as the time saved by speed.
  final Widget? footer;

  static const _flame = Color(0xFFE8A03A);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final bestLine = best <= streak && streak > 0
        ? 'Your longest yet'
        : 'Best: ${best == 1 ? '1 day' : '$best days'}';

    // Four to a row, centred.
    final rows = <Widget>[];
    for (var i = 0; i < figures.length; i += 4) {
      final row = figures.skip(i).take(4).toList();
      rows.add(Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
        child: Row(children: [
          for (var j = 0; j < 4; j++)
            Expanded(child: j < row.length ? _figure(context, row[j]) : const SizedBox.shrink()),
        ]),
      ));
    }

    return Column(children: [
      Semantics(
        label: '${streak == 1 ? '1 day' : '$streak days'} streak. $bestLine.',
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.local_fire_department_rounded, color: _flame, size: 30),
            const SizedBox(width: 2),
            Text('$streak',
                style: tt.displaySmall?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface, height: 1)),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('day streak', style: tt.titleMedium?.copyWith(color: cs.onSurface)),
              Text(bestLine, style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ]),
            const SizedBox(width: 16),
            for (final (i, on) in lastSevenDays.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? _flame : cs.onSurface.withValues(alpha: 0.12),
                ),
              ),
            ],
          ]),
        ),
      ),
      const SizedBox(height: 22),
      ...rows,
      if (footer != null) ...[const SizedBox(height: 8), footer!],
    ]);
  }

  Widget _figure(BuildContext context, ForkActivityFigure f) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final content = Column(mainAxisSize: MainAxisSize.min, children: [
      Text(f.value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface, height: 1.1)),
      const SizedBox(height: 2),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Flexible(
          child: Text(f.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.bodyMedium?.copyWith(color: f.onTap != null ? cs.primary : cs.onSurfaceVariant)),
        ),
        if (f.onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: cs.primary),
      ]),
    ]);
    if (f.onTap == null) return Semantics(container: true, child: content);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: f.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: content),
      ),
    );
  }
}

/// The Stats screen's book challenge bar. Past the goal it stays full and a
/// tick marks where the goal was, labelled under it, so a goal met reads as met.
class ForkGoalBar extends StatelessWidget {
  const ForkGoalBar({super.key, required this.done, required this.goal, required this.color});

  final int done;
  final int goal;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final over = goal > 0 && done > goal;
    final fill = goal <= 0 ? 0.0 : (done / goal).clamp(0.0, 1.0);
    return LayoutBuilder(builder: (context, box) {
      final x = over ? box.maxWidth * goal / done : box.maxWidth;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 14,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
            Container(
              height: 6,
              decoration: BoxDecoration(
                  color: cs.onSurface.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(3)),
            ),
            FractionallySizedBox(
              widthFactor: fill,
              child: Container(
                  height: 6, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
            ),
            if (over)
              Positioned(
                left: x - 1,
                top: 0,
                child: Container(
                  width: 2,
                  height: 14,
                  decoration: BoxDecoration(color: cs.onSurface, borderRadius: BorderRadius.circular(1)),
                ),
              ),
          ]),
        ),
        if (over)
          SizedBox(
            height: 18,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned(
                left: (x - 40).clamp(0.0, (box.maxWidth - 80).clamp(0.0, double.infinity)),
                width: 80,
                top: 3,
                child: Text('Goal $goal',
                    textAlign: TextAlign.center, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
              ),
            ]),
          ),
      ]);
    });
  }
}
