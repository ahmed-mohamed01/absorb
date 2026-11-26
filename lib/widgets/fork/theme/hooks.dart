// Fork-owned: the theme hooks upstream files call, as extensions, so a hook
// sits on the wrapped widget's closing line and leaves its opening line as
// upstream wrote it: one changed upstream line per hook instead of two.
// Each forwards to the helper of the same purpose. See FORK_NOTES.md.
import 'package:flutter/material.dart';

import 'backdrop.dart';
import 'modal_surfaces.dart';
import 'segmented_tabs.dart';
import 'surfaces.dart';

export 'backdrop.dart';
export 'modal_surfaces.dart';
export 'segmented_tabs.dart';
export 'surfaces.dart';

extension ForkWidgetHooks on Widget {
  /// [forkCardCover]: an inset cover nested in its card's corner.
  Widget forkCover(BuildContext context) => forkCardCover(context, this);

  /// [forkBackdropBehind]: the theme's backdrop under this content.
  Widget forkBackdropUnder(BuildContext context) =>
      forkBackdropBehind(context, this);

  /// [forkSectionHeading]: this heading in the themed section style.
  Widget forkSection(
    BuildContext context, {
    required String text,
    Widget? trailing,
  }) => forkSectionHeading(context, this, text: text, trailing: trailing);

  /// [forkPageTitle]: this app bar title as the themed page title.
  Widget forkTitle(
    BuildContext context, {
    required String title,
    String? subtitle,
  }) => forkPageTitle(context, this, title: title, subtitle: subtitle);

  /// [forkAdaptiveSurface] for content that reads no theme while it is
  /// being constructed (it builds under the solid ground either way).
  Widget forkSurface(
    BuildContext context,
    Color? background, {
    bool desktop = false,
  }) => forkAdaptiveSurface(context, background, (_) => this, desktop: desktop);
}

extension ForkDecorationHooks on BoxDecoration {
  /// [forkCardDecoration]: a lifted, outlined card.
  BoxDecoration forkCard(BuildContext context) =>
      forkCardDecoration(context, this);

  /// [forkChipDecoration]: a chip at the control radius.
  BoxDecoration forkChip(BuildContext context) =>
      forkChipDecoration(context, this);
}

extension ForkShapeHooks on RoundedRectangleBorder {
  /// [forkCardShape]: the card radius and hairline border.
  RoundedRectangleBorder forkCard(BuildContext context) =>
      forkCardShape(context, this);
}

extension ForkTabBarHooks on TabBar {
  /// [forkSegmentedTabs]: these tabs as the segmented control.
  Widget forkSegmented(BuildContext context) =>
      forkSegmentedTabs(context, this);
}
