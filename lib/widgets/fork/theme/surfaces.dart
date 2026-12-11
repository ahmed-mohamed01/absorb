import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../services/fork/corner_style.dart';
import '../../../services/fork/theme/corners.dart';
import 'backdrop.dart';

ForkCornerRadii get _radii => forkCornerRadii(ForkCorners.base ?? 10);

BoxDecoration forkCardDecoration(BuildContext context, BoxDecoration original) {
  if (forkBackdrop(context) == null) return original;
  final cs = Theme.of(context).colorScheme;
  return original.copyWith(
    color: cs.surfaceContainerHigh,
    borderRadius: BorderRadius.circular(_radii.card),
    border: Border.all(color: cs.outlineVariant),
  );
}

/// Keeps existing row ink and padding while giving it a lifted surface.
Widget forkCardContent(
  BuildContext context,
  Widget child, {
  EdgeInsetsGeometry margin = const EdgeInsets.symmetric(vertical: 3),
}) {
  if (forkBackdrop(context) == null) return child;
  final cs = Theme.of(context).colorScheme;
  return Padding(
    padding: margin,
    child: Material(
      color: cs.surfaceContainerHigh,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_radii.card),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: child,
    ),
  );
}

double forkPageToolbarHeight(
  BuildContext context, [
  double original = kToolbarHeight,
]) => forkBackdrop(context) == null ? original : 96;

Widget forkPageTitle(
  BuildContext context,
  Widget original, {
  required String title,
  String? subtitle,
}) {
  if (forkBackdrop(context) == null) return original;
  final theme = Theme.of(context);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'LECTERN',
        style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 4),
      ),
      const SizedBox(height: 3),
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      if (subtitle != null)
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
    ],
  );
}

/// A section heading as Activity and Awards draw it: the label in the accent
/// colour, then a hairline rule, then [trailing]. Keeps [original] in the
/// Absorb theme, black background and e-ink.
Widget forkSectionHeading(
  BuildContext context,
  Widget original, {
  required String text,
  Widget? trailing,
}) {
  if (forkBackdrop(context) == null) return original;
  final cs = Theme.of(context).colorScheme;
  final style = Theme.of(context).textTheme.labelLarge?.copyWith(
    color: cs.primary,
    fontWeight: FontWeight.w600,
  );
  return Row(
    children: [
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Container(height: 1, color: cs.onSurface.withValues(alpha: 0.1)),
      ),
      if (trailing != null) ...[const SizedBox(width: 10), trailing],
    ],
  );
}

/// A filter or action chip as a rounded rectangle at the control radius,
/// not a pill or a circle. Keeps [original] in the fallback modes.
BoxDecoration forkChipDecoration(BuildContext context, BoxDecoration original) {
  if (forkBackdrop(context) == null) return original;
  return original.copyWith(
    shape: BoxShape.rectangle,
    borderRadius: BorderRadius.circular(_radii.control),
  );
}

/// A list card's shape at the card radius, with the hairline border the
/// themed cards wear when [original] has no side of its own.
RoundedRectangleBorder forkCardShape(
  BuildContext context,
  RoundedRectangleBorder original,
) {
  if (forkBackdrop(context) == null) return original;
  return original.copyWith(
    borderRadius: BorderRadius.circular(_radii.card),
    side: original.side == BorderSide.none
        ? BorderSide(color: Theme.of(context).colorScheme.outlineVariant)
        : original.side,
  );
}

/// A tab bar that asks for a label-sized underline gets the full-tab box
/// when the theme draws tabs as boxes (forkSurfaceControls); a box hugging
/// the label leaves no room around the text. Otherwise keeps [original].
TabBarIndicatorSize forkTabIndicatorSize(
  BuildContext context,
  TabBarIndicatorSize original,
) => Theme.of(context).tabBarTheme.indicator is BoxDecoration
    ? TabBarIndicatorSize.tab
    : original;

/// A cover that fills a card's edge gets an inset and a corner nested inside
/// the card's own, so it sits in the card instead of hugging its border.
Widget forkCardCover(BuildContext context, Widget original) {
  if (forkBackdrop(context) == null) return original;
  const inset = 10.0;
  // Nested inside the card's corner, but never sharper than 6 px unless the
  // card itself is (Sharp corners); clamp would throw when card < 6.
  final radius = math.min(_radii.card, math.max(6.0, _radii.card - inset));
  return Padding(
    padding: const EdgeInsets.all(inset),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: original,
    ),
  );
}

/// Centres an inset cover against its card's text, so the gap above and
/// below it stays equal however tall the text makes the card.
CrossAxisAlignment forkCardRowAlignment(
  BuildContext context,
  CrossAxisAlignment original,
) => forkBackdrop(context) == null ? original : CrossAxisAlignment.center;

/// Centres a list row's inset cover against its text under every look, so
/// the gap under the cover no longer changes with the text's line count.
const kForkCentreCovers = true;
