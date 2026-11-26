import 'package:flutter/material.dart';

import '../segmented.dart';

// Fork-owned: draws an upstream text TabBar as the segmented control the
// Stats tabs use (ForkSegmented), under every look as Stats does. The tab
// controller still drives it, so swiping the TabBarView moves the selection.
// See FORK_NOTES.md.

/// A tab's label and icon: a text [Tab], or a [Tab] whose child is a row of
/// an [Icon] and a [Text] (the Library sort sheet's). Null for anything else.
({String label, IconData? icon})? _segmentOf(Widget tab) {
  if (tab is! Tab) return null;
  if (tab.text != null && tab.child == null) {
    return (
      label: tab.text!,
      icon: tab.icon is Icon ? (tab.icon! as Icon).icon : null,
    );
  }
  final row = tab.child;
  if (row is! Row) return null;
  final text = row.children.whereType<Text>().firstOrNull?.data;
  if (text == null) return null;
  return (label: text, icon: row.children.whereType<Icon>().firstOrNull?.icon);
}

/// [original] as a [ForkSegmented] when every tab is a text tab, with or
/// without an icon; otherwise [original] untouched. [padding] goes around
/// the control.
Widget forkSegmentedTabs(
  BuildContext context,
  TabBar original, {
  EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(16, 4, 16, 8),
}) {
  final controller = original.controller;
  final segments = [for (final tab in original.tabs) _segmentOf(tab)];
  if (controller == null || segments.contains(null)) return original;
  return Padding(
    padding: padding,
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => ForkSegmented<int>(
        segments: [
          for (final (i, s) in segments.indexed)
            ForkSegment(i, s!.label, icon: s.icon),
        ],
        selected: controller.index,
        onChanged: controller.animateTo,
      ),
    ),
  );
}
