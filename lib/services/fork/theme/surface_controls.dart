import 'package:flutter/material.dart';

import '../corner_style.dart';

/// Material defaults shared by pages and by routes with their own builders.
/// A widget with an explicit shape or colour keeps its own presentation.
ThemeData forkSurfaceControls(ThemeData theme, double? corner) {
  final cs = theme.colorScheme;
  final radii = forkCornerRadii(corner ?? 10);
  final edge = BorderSide(color: cs.outlineVariant);
  final dialog = theme.dialogTheme.shape;
  return theme.copyWith(
    bottomSheetTheme: theme.bottomSheetTheme.copyWith(
      modalBackgroundColor: cs.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: theme.dialogTheme.copyWith(
      surfaceTintColor: Colors.transparent,
      shape: dialog is RoundedRectangleBorder
          ? dialog.copyWith(side: edge)
          : dialog,
    ),
    popupMenuTheme: theme.popupMenuTheme.copyWith(
      color: cs.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radii.card),
        side: edge,
      ),
    ),
    tabBarTheme: theme.tabBarTheme.copyWith(
      dividerHeight: 0,
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radii.control),
        border: Border.all(color: cs.outlineVariant),
      ),
    ),
    segmentedButtonTheme: theme.segmentedButtonTheme.copyWith(
      style: (theme.segmentedButtonTheme.style ?? const ButtonStyle()).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return null;
          return states.contains(WidgetState.selected)
              ? cs.surfaceContainerHighest
              : cs.surfaceContainerLow;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return null;
          return states.contains(WidgetState.selected)
              ? cs.onSurface
              : cs.onSurfaceVariant;
        }),
        side: WidgetStatePropertyAll(edge),
      ),
    ),
  );
}
