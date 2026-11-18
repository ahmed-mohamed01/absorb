import 'package:flutter/material.dart';

// Fork-owned: the segmented control fork screens share (Stats tabs, the year
// sheet, Awards filters, match compare). A faint track with a raised selected
// segment, BookOrbit-style: rounded rectangles, no pills.

/// One segment: its [value], [label], and optionally an [icon] and a [count].
class ForkSegment<T> {
  const ForkSegment(this.value, this.label, {this.icon, this.count});

  final T value;
  final String label;
  final IconData? icon;
  final int? count;
}

class ForkSegmented<T> extends StatelessWidget {
  const ForkSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.countAbove = false,
  });

  final List<ForkSegment<T>> segments;
  final T selected;

  /// Called with a segment's value when a segment other than [selected] is tapped.
  final ValueChanged<T> onChanged;

  /// Draws each count large above its label, on two lines. Otherwise the
  /// count follows the label, lighter.
  final bool countAbove;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    Widget segment(ForkSegment<T> s) {
      final on = s.value == selected;
      final color = on ? cs.onSurface : cs.onSurfaceVariant;
      final Widget content;
      if (countAbove) {
        content = Column(
          children: [
            Text(
              '${s.count ?? ''}',
              style: tt.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: on ? cs.onSurface : cs.onSurface.withValues(alpha: 0.8),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              s.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.bodySmall?.copyWith(color: color),
            ),
          ],
        );
      } else {
        content = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (s.icon != null) ...[
              Icon(s.icon, size: 16, color: color),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: s.label),
                    if (s.count != null)
                      TextSpan(
                        text: '  ${s.count}',
                        style: const TextStyle(fontWeight: FontWeight.w400),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      }
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          child: Material(
            color: on ? cs.surfaceContainerHighest : Colors.transparent,
            elevation: on ? 1 : 0,
            borderRadius: BorderRadius.circular(6),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: on ? null : () => onChanged(s.value),
              child: Padding(
                padding: countAbove
                    ? const EdgeInsets.symmetric(vertical: 6, horizontal: 2)
                    : const EdgeInsets.symmetric(vertical: 8),
                child: content,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          for (final (i, s) in segments.indexed) ...[
            if (i > 0) const SizedBox(width: 3),
            segment(s),
          ],
        ],
      ),
    );
  }
}
