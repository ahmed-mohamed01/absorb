import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../services/fork/haptics.dart';
import '../../services/native_tab_bar.dart';
import '../expressive_floating_nav.dart';
import 'frosted_pill.dart';

/// Fork: `ExpressiveFloatingNav.build` returns this instead of its own pill
/// (one-line hook). A copy of upstream's build and `_tab` with three
/// differences: there is no gap over the pill, the pill is frosted glass
/// ([ForkFrostedPill]) instead of a 94% fill, and the picked tab is marked as
/// Library's switcher marks its own ([ForkSwitcherTab]) instead of with
/// `ExpressiveNavHighlight`'s rolling shape. Other sizes, shrink-on-scroll
/// and the `NativeTabBar` widths are upstream's; see FORK_NOTES.md, Copies
/// and bypasses.
Widget forkFloatingNav(BuildContext context, ExpressiveFloatingNav nav) {
  // Upstream's private sizes, copied, less its 4 dp gap above the pill: the
  // mini player's own margin is the gap there, the same as over the card.
  const tall = 64.0;
  const short = 48.0;
  const gapBelow = 8.0;
  const sidePadding = 8.0;

  final mq = MediaQuery.of(context);
  final count = nav.destinations.length;
  final available = mq.size.width - mq.padding.left - mq.padding.right - 40;
  final wide = math.min(available, 560.0);
  final narrow = math.min(wide, count * 60.0 + sidePadding * 2);
  final textScaler = mq.textScaler.clamp(maxScaleFactor: 1.15);
  NativeTabBar.pillWide = wide;
  NativeTabBar.pillNarrow = nav.compact ? wide : narrow;

  return SizedBox(
    height: (nav.compact ? short : tall) + gapBelow + mq.padding.bottom,
    child: Padding(
      padding: EdgeInsets.only(bottom: gapBelow + mq.padding.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: AnimatedBuilder(
          animation: nav.reveal,
          builder: (context, _) {
            final t = nav.compact
                ? 0.0
                : Curves.easeOut.transform(nav.reveal.value.clamp(0.0, 1.0));
            final top = lerpDouble(8, 6, t)!;
            // Not grouped: what slides away under it (the mini player, the
            // pages' switchers) shows blurred through it.
            return ForkFrostedPill(
              grouped: false,
              child: SizedBox(
                width: lerpDouble(narrow, wide, t),
                height: lerpDouble(short, tall, t),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: sidePadding),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(child: _tab(context, nav, i, t, top, textScaler)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

Widget _tab(
  BuildContext context,
  ExpressiveFloatingNav nav,
  int i,
  double t,
  double top,
  TextScaler textScaler,
) {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final barTheme = theme.navigationBarTheme;
  final d = nav.destinations[i];
  final selected = i == nav.selectedIndex;
  final states = <WidgetState>{if (selected) WidgetState.selected};
  final iconTheme = barTheme.iconTheme?.resolve(states) ??
      IconThemeData(size: 24, color: selected ? cs.primary : cs.onSurfaceVariant);
  final labelStyle = barTheme.labelTextStyle?.resolve(states) ??
      theme.textTheme.labelMedium?.copyWith(
        color: selected ? cs.onSurface : cs.onSurfaceVariant,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      );
  return Semantics(
    button: true,
    selected: selected,
    label: d.label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Upstream's pill taps silently; the fork's switchers tap back.
      onTap: () {
        ForkHaptics.tap();
        nav.onSelected(i);
      },
      onLongPress: () => nav.onLongPress(i),
      child: Column(
        children: [
          SizedBox(height: top),
          ForkSwitcherTab(
            active: selected,
            width: 56,
            height: 32,
            child: IconTheme.merge(
              data: iconTheme,
              child: selected ? (d.selectedIcon ?? d.icon) : d.icon,
            ),
          ),
          if (t > 0)
            ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: t,
                child: Opacity(
                  opacity: t,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, left: 2, right: 2),
                    child: ExcludeSemantics(
                      child: Text(
                        d.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        textScaler: textScaler,
                        style: labelStyle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
