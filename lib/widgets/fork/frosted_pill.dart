import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../expressive.dart';

/// Fork: the frosted glass the floating bars wear with Material Expressive
/// on (the tab pill, Library's and Stats' switchers), in place of upstream's
/// near-solid fill: the page blurred behind a translucent tint, with a faint
/// edge.
///
/// The switchers' and the mini player's blurs are [grouped]: under the
/// shell's [BackdropGroup] they blur one shared copy of the page instead of
/// each taking its own. The tab pill is not, so the card and switchers that
/// slide away under it show blurred through it rather than vanishing.
class ForkFrostedPill extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool grouped;

  const ForkFrostedPill({
    super.key,
    this.padding = EdgeInsets.zero,
    this.grouped = true,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filter = ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20);
    final glass = DecoratedBox(
      decoration: ShapeDecoration(
        color: cs.surface.withValues(alpha: 0.6),
        shape: StadiumBorder(
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.35)),
        ),
      ),
      child: Padding(padding: padding, child: child),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(100),
      child: grouped
          ? BackdropFilter.grouped(filter: filter, child: glass)
          : BackdropFilter(filter: filter, child: glass),
    );
  }
}

/// Fork: one tab of a [ForkFrostedPill] bar, marked as Library's switcher
/// marks its picked tab: the indicator colour fading in over 200 ms with
/// [ExpressivePop]'s pop. With [width] and [height] it is a fixed box
/// (the tab pill's icons); without, it pads a label.
class ForkSwitcherTab extends StatelessWidget {
  final bool active;
  final Widget child;
  final double? width;
  final double? height;

  const ForkSwitcherTab({
    super.key,
    required this.active,
    required this.child,
    this.width,
    this.height,
  });

  /// The colour of a tab's label or icon.
  static Color inkOf(ColorScheme cs, bool active) =>
      active ? cs.onSecondaryContainer : cs.onSurfaceVariant;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mark = Theme.of(context).navigationBarTheme.indicatorColor ??
        cs.secondaryContainer;
    final sized = width != null || height != null;
    return ExpressivePop(
      active: active,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        width: width,
        height: height,
        alignment: sized ? Alignment.center : null,
        padding: sized
            ? null
            : EdgeInsets.symmetric(horizontal: active ? 16 : 12, vertical: 9),
        decoration: BoxDecoration(
          // Fades from the same colour, not through black.
          color: mark.withValues(alpha: active ? null : 0),
          borderRadius: BorderRadius.circular(100),
        ),
        child: child,
      ),
    );
  }
}
