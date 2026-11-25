import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// Keeps the cover colour choice available under the BookOrbit theme.
class ForkCoverColorsTile extends StatelessWidget {
  const ForkCoverColorsTile({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool? value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final onChanged = this.onChanged;
    final value = this.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.appColorLabel, style: theme.textTheme.titleSmall),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, label: Text(l.appColorSoftCover)),
                ButtonSegment(value: true, label: Text(l.appColorTrueCover)),
              ],
              emptySelectionAllowed: value == null,
              selected: {if (value != null) value},
              onSelectionChanged: onChanged == null
                  ? null
                  : (selection) => onChanged(selection.single),
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
            ),
          ),
        ],
      ),
    );
  }
}
