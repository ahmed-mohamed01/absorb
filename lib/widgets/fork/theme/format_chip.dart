import 'package:flutter/material.dart';

import '../../../services/fork/corner_style.dart';
import '../../../services/fork/theme/corners.dart';
import '../../../services/fork/theme/format_colors.dart';
import 'backdrop.dart';

/// A format tag keeps the caller's label and original chip in fallback modes.
Widget forkFormatChip(
  BuildContext context, {
  required String format,
  required String label,
  required Widget original,
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: 8,
    vertical: 3,
  ),
  TextStyle? style,
}) {
  if (forkBackdrop(context) == null) return original;
  final theme = Theme.of(context);
  final colors = forkFormatChipColors(
    format,
    brightness: theme.brightness,
    nostalgia: forkWatchTheme(context).prefs.isNostalgia,
  );
  return DecoratedBox(
    decoration: BoxDecoration(
      color: colors.fill,
      border: Border.all(color: colors.border),
      borderRadius: BorderRadius.circular(
        forkCornerRadii(ForkCorners.base ?? 10).control,
      ),
    ),
    child: Padding(
      padding: padding,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: (style ?? theme.textTheme.labelSmall)?.copyWith(
          color: colors.ink,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// Only the spec sourced from the file format gets the format tint.
Widget forkFileSpec(
  BuildContext context,
  String spec,
  String? format,
  bool readAlong,
  Widget original,
) {
  if (format == null || spec != format.toUpperCase()) return original;
  return forkFormatChip(
    context,
    format: readAlong && format.toLowerCase() == 'epub'
        ? 'epub:readalong'
        : format,
    label: spec,
    original: original,
  );
}

/// Keep the activity ledger's compact labels when applying the format palette.
Widget forkActivityFormatChip(
  BuildContext context,
  String format,
  Widget original,
) => forkFormatChip(
  context,
  format: format,
  label: format.toUpperCase(),
  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
  style: const TextStyle(fontSize: 9, height: 1),
  original: original,
);

/// A shared file spec gets a format colour only when every file agrees.
String? forkSharedFormat(Iterable<String?> formats) {
  final it = formats.iterator;
  if (!it.moveNext()) return null;
  final first = it.current?.toUpperCase();
  if (first == null) return null;
  while (it.moveNext()) {
    if (it.current?.toUpperCase() != first) return null;
  }
  return first;
}
