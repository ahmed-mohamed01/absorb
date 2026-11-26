import 'package:flutter/material.dart';

import 'backdrop.dart';
import 'route_backdrop.dart';

/// Shared adaptive chrome. Explicitly transparent routes own their surface,
/// for example when a sheet body floats inside a fullscreen gesture target.
Widget forkAdaptiveSurface(
  BuildContext context,
  Color? background,
  WidgetBuilder builder, {
  bool desktop = false,
}) => forkWithSolidGround(context, (context) {
  final child = builder(context);
  if (background == Colors.transparent) return child;
  return desktop
      ? forkBackdropBehind(context, child)
      : forkSheetBackdropBehind(context, child);
});
